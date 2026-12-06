/// General-purpose, deterministic structured field extraction over a bounded
/// `HtmlTree` (works with both `parseHtml` and zero-copy `withParsedHtml`).
///
/// Layered precedence (highest-confidence first; lower layers never overwrite
/// a field already populated by a higher layer):
///   1. `json_ld`     -- Schema.org JSON-LD (`<script type="application/ld+json">`,
///                       `@graph`, nested objects, multi-type `@type`)
///   2. `microdata`   -- HTML Microdata (`itemscope`/`itemtype`/`itemprop`)
///   3. `meta_tag`    -- OpenGraph / product `<meta>` tags
///   4. `heuristic`   -- Deterministic text/HTML fallback (money/compensation
///                       ranges, employment type, remote policy, posting/closing
///                       dates; English & Spanish)
///   5. `custom_spec` -- Caller-supplied declarative CSS selector + regex/type
///                       field specs
module effects.html_structured_extract;

import effects.html_tree : HtmlAttribute, HtmlNode, HtmlNodeKind, HtmlTree;
import effects.html_tree_walk : endOf, hiddenTag;
import std.algorithm.searching : canFind, startsWith;
import std.array : appender, split;
import std.ascii : isAlpha, isAlphaNum, isDigit, isWhite, toLower;
import std.conv : to;
import std.exception : enforce;
import std.json : JSONOptions, JSONType, JSONValue, parseJSON;
import std.math : isFinite;
import std.regex : matchFirst, regex;
import std.string : indexOf, strip;
import std.utf : validate, UTFException;

enum structuredFieldsSchemaV1 = "structured-fields:v1";
enum size_t maxStructuredLdJsonScripts = 32;
enum size_t maxStructuredLdJsonBytes = 512 * 1024;
enum size_t maxStructuredLdJsonDepth = 16;
enum size_t maxStructuredFieldValueBytes = 1024;
enum size_t maxStructuredCustomSpecs = 32;
enum size_t maxStructuredCustomSpecJsonBytes = 32 * 1024;
enum size_t maxStructuredOutputBytes = 256 * 1024;
enum size_t maxHeuristicScanBytes = 256 * 1024;

final class StructuredExtractOutputLimit : Exception {
    this(string message) pure @safe nothrow {
        super(message);
    }
}

enum FieldSource : ubyte {
    none = 0,
    heuristic = 1,
    metaTag = 2,
    microdata = 3,
    jsonLd = 4,
    customSpec = 5,
}

string fieldSourceName(FieldSource source) pure @safe nothrow {
    final switch (source) {
        case FieldSource.none: return "none";
        case FieldSource.heuristic: return "heuristic";
        case FieldSource.metaTag: return "meta_tag";
        case FieldSource.microdata: return "microdata";
        case FieldSource.jsonLd: return "json_ld";
        case FieldSource.customSpec: return "custom_spec";
    }
}

enum FieldConfidence : ubyte {
    low = 0,
    medium = 1,
    high = 2,
}

string fieldConfidenceName(FieldConfidence conf) pure @safe nothrow {
    final switch (conf) {
        case FieldConfidence.low: return "low";
        case FieldConfidence.medium: return "medium";
        case FieldConfidence.high: return "high";
    }
}

enum CustomFieldType : ubyte {
    text,
    number,
    money,
    date,
    url,
    boolean,
}

/// Caller-supplied declarative field extraction spec.
struct CustomFieldSpec {
    string name;
    string selector;
    string attr;
    string regexPattern;
    CustomFieldType type = CustomFieldType.text;
}

struct StructuredExtractOptions {
    bool enableHeuristics = true;
    const(CustomFieldSpec)[] customSpecs;
}

/// Parse and validate a JSON array of declarative field specs.
/// Example: `[{"name":"lot_id","selector":"span.lot","regex":"Lot #(\\d+)","type":"text"}]`
immutable(CustomFieldSpec)[] parseCustomFieldSpecs(string jsonText) {
    if (jsonText.length == 0) return null;
    enforce(jsonText.length <= maxStructuredCustomSpecJsonBytes,
        "html-structured-extract: field-specs exceeds byte cap");
    JSONValue root;
    try root = parseJSON(jsonText, 8, JSONOptions.strictParsing);
    catch (Exception) {
        throw new Exception("html-structured-extract: invalid field-specs JSON");
    }
    enforce(root.type == JSONType.array,
        "html-structured-extract: field-specs must be a JSON array");
    enforce(root.array.length <= maxStructuredCustomSpecs,
        "html-structured-extract: too many field-specs");

    CustomFieldSpec[] specs;
    specs.reserve(root.array.length);
    string[] seenNames;
    foreach (ref const entry; root.array) {
        enforce(entry.type == JSONType.object,
            "html-structured-extract: each field spec must be a JSON object");
        auto namePtr = "name" in entry.object;
        enforce(namePtr !is null && namePtr.type == JSONType.string &&
            namePtr.str.length > 0 && namePtr.str.length <= 64,
            "html-structured-extract: field spec requires non-empty name (<=64 bytes)");
        auto name = namePtr.str.idup;
        foreach (c; name)
            enforce(isAlphaNum(c) || c == '_' || c == '-',
                "html-structured-extract: field spec name must be [A-Za-z0-9_-]");
        enforce(!seenNames.canFind(name),
            "html-structured-extract: duplicate field spec name");
        seenNames ~= name;

        string selector;
        if (auto selPtr = "selector" in entry.object) {
            enforce(selPtr.type == JSONType.string && selPtr.str.length <= 256,
                "html-structured-extract: field spec selector must be a string (<=256 bytes)");
            selector = selPtr.str.strip().idup;
        }
        string attr;
        if (auto attrPtr = "attr" in entry.object) {
            enforce(attrPtr.type == JSONType.string && attrPtr.str.length <= 64,
                "html-structured-extract: field spec attr must be a string (<=64 bytes)");
            attr = asciiLower(attrPtr.str.strip());
        }
        string regexPattern;
        if (auto rePtr = "regex" in entry.object) {
            enforce(rePtr.type == JSONType.string && rePtr.str.length <= 256,
                "html-structured-extract: field spec regex must be a string (<=256 bytes)");
            regexPattern = rePtr.str.idup;
            // Validate regex compilation eagerly at stage configuration time.
            if (regexPattern.length > 0) {
                try cast(void) regex(regexPattern);
                catch (Exception) {
                    throw new Exception("html-structured-extract: invalid field spec regex");
                }
            }
        }
        enforce(selector.length > 0 || regexPattern.length > 0,
            "html-structured-extract: field spec requires selector or regex");

        CustomFieldType ftype = CustomFieldType.text;
        if (auto typePtr = "type" in entry.object) {
            enforce(typePtr.type == JSONType.string,
                "html-structured-extract: field spec type must be a string");
            switch (typePtr.str) {
                case "text": ftype = CustomFieldType.text; break;
                case "number": ftype = CustomFieldType.number; break;
                case "money": ftype = CustomFieldType.money; break;
                case "date": ftype = CustomFieldType.date; break;
                case "url": ftype = CustomFieldType.url; break;
                case "bool":
                case "boolean": ftype = CustomFieldType.boolean; break;
                default:
                    throw new Exception("html-structured-extract: unsupported field spec type");
            }
        }
        specs ~= CustomFieldSpec(name, selector, attr, regexPattern, ftype);
    }
    return cast(immutable(CustomFieldSpec)[]) specs;
}

/// One extracted field value with deterministic provenance.
struct ProvenanceField {
    bool present;
    FieldSource source;
    FieldConfidence confidence;
    JSONValue value;
}

/// Collection of named fields within a logical section (`job_posting`,
/// `event`, `product`, `custom`).
struct FieldBag {
    string[] order;
    ProvenanceField[string] entries;

    void set(string key, JSONValue value, FieldSource source, FieldConfidence confidence) {
        if (key.length == 0) return;
        auto existing = key in entries;
        if (existing !is null && existing.present && existing.source >= source)
            return;
        if (existing is null) order ~= key;
        entries[key] = ProvenanceField(true, source, confidence, value);
    }

    bool has(string key) const {
        auto p = key in entries;
        return p !is null && p.present;
    }

    bool empty() const { return order.length == 0; }

    JSONValue toJson() const {
        JSONValue obj = JSONValue.emptyObject;
        foreach (k; order) {
            auto p = k in entries;
            if (p is null || !p.present) continue;
            JSONValue item = JSONValue.emptyObject;
            item["value"] = p.value;
            item["source"] = JSONValue(fieldSourceName(p.source));
            item["confidence"] = JSONValue(fieldConfidenceName(p.confidence));
            obj[k] = item;
        }
        return obj;
    }
}

struct StructuredExtractResult {
    string detectedType; // "job_posting" | "event" | "product" | "general"
    FieldBag jobPosting;
    FieldBag event;
    FieldBag product;
    FieldBag custom;

    bool hasAnyFields() const {
        return !jobPosting.empty || !event.empty || !product.empty || !custom.empty;
    }

    /// Build the canonical JSON object (used in both `document-metadata:v2`
    /// structured sections and `--jsonl-meta-field` inline `fields`).
    JSONValue toJson() const {
        JSONValue root = JSONValue.emptyObject;
        root["schema"] = JSONValue(structuredFieldsSchemaV1);
        root["detected_type"] = JSONValue(detectedType.length ? detectedType : "general");
        if (!jobPosting.empty) root["job_posting"] = jobPosting.toJson();
        if (!event.empty) root["event"] = event.toJson();
        if (!product.empty) root["product"] = product.toJson();
        if (!custom.empty) root["custom"] = custom.toJson();
        return root;
    }

    /// Encode as bounded canonical UTF-8 JSON bytes.
    immutable(ubyte)[] encode() const {
        auto encoded = toJson().toString();
        if (encoded.length > maxStructuredOutputBytes)
            throw new StructuredExtractOutputLimit(
                "structured-fields payload exceeds byte cap");
        return cast(immutable(ubyte)[]) encoded.idup;
    }
}

/// Extract structured fields from a parsed `HtmlTree` (safe for both GC-owned
/// `parseHtml` trees and scoped `withParsedHtml` Lexbor-borrowed trees; all
/// returned strings are owned).
StructuredExtractResult extractStructuredFields(const ref HtmlTree tree,
        StructuredExtractOptions options = StructuredExtractOptions.init) {
    StructuredExtractResult result;

    // Layer 1A: Schema.org JSON-LD
    extractJsonLd(tree, result);

    // Layer 1B: HTML Microdata
    extractMicrodata(tree, result);

    // Layer 1C: Meta tags
    extractMetaTags(tree, result);

    // Layer 2A: Deterministic text/HTML heuristic fallback
    string bodyText;
    if (options.enableHeuristics || options.customSpecs.length > 0)
        bodyText = collectVisibleBodyText(tree);

    if (options.enableHeuristics)
        extractHeuristics(tree, bodyText, result);

    // Layer 2B: Declarative caller-supplied field specs
    if (options.customSpecs.length > 0)
        extractCustomSpecs(tree, bodyText, options.customSpecs, result);

    // Finalize detectedType by highest-signal populated section.
    if (!result.jobPosting.empty) result.detectedType = "job_posting";
    else if (!result.event.empty) result.detectedType = "event";
    else if (!result.product.empty) result.detectedType = "product";
    else result.detectedType = "general";

    return result;
}

// ===========================================================================
// String & HtmlTree helpers (all returned strings owned via `.idup` / appender)
// ===========================================================================

private string asciiLower(const(char)[] text) pure {
    auto outBuf = appender!string();
    outBuf.reserve(text.length);
    foreach (char c; text)
        outBuf.put(cast(char) toLower(c));
    return outBuf.data;
}

private string normalizedOwned(const(char)[] raw, size_t maxBytes = maxStructuredFieldValueBytes) pure {
    auto outBuf = appender!string();
    bool needSpace;
    foreach (char c; raw) {
        if (c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f' || c == '\v') {
            if (outBuf.data.length > 0) needSpace = true;
            continue;
        }
        if (needSpace) {
            if (outBuf.data.length + 1 > maxBytes) break;
            outBuf.put(' ');
            needSpace = false;
        }
        if (outBuf.data.length + 1 > maxBytes) break;
        outBuf.put(c);
    }
    return outBuf.data;
}

private const(char)[] attrOf(const ref HtmlNode node, string name) pure nothrow {
    foreach (ref const a; node.attributes)
        if (a.name == name) return a.value;
    return null;
}

private bool hasAttr(const ref HtmlNode node, string name) pure nothrow {
    foreach (ref const a; node.attributes)
        if (a.name == name) return true;
    return false;
}

private bool hasClassToken(const(char)[] classAttr, string token) pure nothrow {
    size_t i = 0;
    while (i < classAttr.length) {
        while (i < classAttr.length && isWhite(classAttr[i])) ++i;
        size_t start = i;
        while (i < classAttr.length && !isWhite(classAttr[i])) ++i;
        if (i > start && classAttr[start .. i] == token) return true;
    }
    return false;
}

private string directChildText(const ref HtmlTree tree, size_t nodeIdx) pure {
    auto outBuf = appender!string();
    const limit = endOf(tree, nodeIdx);
    for (size_t i = nodeIdx + 1; i < limit; ++i) {
        if (tree.nodes[i].parentIndex == nodeIdx && tree.nodes[i].kind == HtmlNodeKind.text)
            outBuf.put(tree.nodes[i].text);
    }
    return outBuf.data;
}

private string descendantText(const ref HtmlTree tree, size_t nodeIdx,
        size_t maxBytes = maxStructuredFieldValueBytes) pure {
    auto outBuf = appender!string();
    const limit = endOf(tree, nodeIdx);
    size_t i = nodeIdx + 1;
    while (i < limit) {
        const ref node = tree.nodes[i];
        if (node.kind == HtmlNodeKind.element && hiddenTag(node.name)) {
            i = endOf(tree, i);
            continue;
        }
        if (node.kind == HtmlNodeKind.text) {
            if (outBuf.data.length > 0 && outBuf.data[$ - 1] != ' ')
                outBuf.put(' ');
            foreach (char c; node.text) {
                if (outBuf.data.length >= maxBytes) return normalizedOwned(outBuf.data, maxBytes);
                outBuf.put(c);
            }
        }
        ++i;
    }
    return normalizedOwned(outBuf.data, maxBytes);
}

private bool isLdJsonMediaType(const(char)[] raw) pure {
    auto semi = raw.indexOf(';');
    auto media = semi >= 0 ? raw[0 .. semi] : raw;
    return asciiLower(normalizedOwned(media, 128)) == "application/ld+json";
}

private string stripSchemaPrefix(string typeName) pure {
    auto trimmed = typeName.strip();
    foreach (prefix; ["https://schema.org/", "http://schema.org/", "schema:"]) {
        if (trimmed.length > prefix.length &&
            asciiLower(trimmed[0 .. prefix.length]) == prefix)
            return trimmed[prefix.length .. $];
    }
    return trimmed;
}

private bool isEventSchemaType(string t) pure {
    switch (t) {
        case "Event":
        case "BusinessEvent":
        case "ChildrensEvent":
        case "ComedyEvent":
        case "CourseInstance":
        case "DanceEvent":
        case "DeliveryEvent":
        case "EducationEvent":
        case "EventSeries":
        case "ExhibitionEvent":
        case "Festival":
        case "FoodEvent":
        case "Hackathon":
        case "LiteraryEvent":
        case "MusicEvent":
        case "PublicationEvent":
        case "SaleEvent":
        case "ScreeningEvent":
        case "SocialEvent":
        case "SportsEvent":
        case "TheaterEvent":
        case "VisualArtsEvent":
            return true;
        default:
            return false;
    }
}

private bool isProductSchemaType(string t) pure {
    switch (t) {
        case "Product":
        case "IndividualProduct":
        case "ProductModel":
        case "Vehicle":
        case "Car":
        case "Offer":
            return true;
        default:
            return false;
    }
}

// ===========================================================================
// Layer 1A: Schema.org JSON-LD
// ===========================================================================

private void extractJsonLd(const ref HtmlTree tree, ref StructuredExtractResult result) {
    size_t scriptCount;
    size_t totalBytes;
    foreach (idx, ref const node; tree.nodes) {
        if (node.kind != HtmlNodeKind.element || node.name != "script") continue;
        if (!isLdJsonMediaType(attrOf(node, "type"))) continue;
        if (scriptCount >= maxStructuredLdJsonScripts) break;
        auto scriptText = directChildText(tree, idx).strip();
        if (scriptText.length == 0) continue;
        if (totalBytes + scriptText.length > maxStructuredLdJsonBytes) continue;
        totalBytes += scriptText.length;
        ++scriptCount;

        JSONValue root;
        try root = parseJSON(scriptText, maxStructuredLdJsonDepth, JSONOptions.strictParsing);
        catch (Exception) continue;

        walkJsonLd(root, result, 0);
    }
}

private void walkJsonLd(const ref JSONValue node, ref StructuredExtractResult result, size_t depth) {
    if (depth > maxStructuredLdJsonDepth) return;
    if (node.type == JSONType.array) {
        foreach (ref const item; node.array)
            walkJsonLd(item, result, depth + 1);
        return;
    }
    if (node.type != JSONType.object) return;

    if (auto graph = "@graph" in node.object)
        walkJsonLd(*graph, result, depth + 1);

    auto types = jsonLdTypes(node);
    foreach (t; types) {
        if (t == "JobPosting")
            ingestJsonLdJobPosting(node, result.jobPosting);
        else if (isEventSchemaType(t))
            ingestJsonLdEvent(node, result.event);
        else if (isProductSchemaType(t))
            ingestJsonLdProduct(node, result.product, t == "Offer");
    }

    // Walk nested objects (e.g., `mainEntity`, `itemListElement`) without
    // re-ingesting `@graph` which was already walked.
    foreach (k, ref const v; node.object) {
        if (k == "@graph" || k == "@context" || k == "@type") continue;
        if (v.type == JSONType.object || v.type == JSONType.array)
            walkJsonLd(v, result, depth + 1);
    }
}

private string[] jsonLdTypes(const ref JSONValue obj) {
    string[] types;
    auto tPtr = "@type" in obj.object;
    if (tPtr is null) return types;
    if (tPtr.type == JSONType.string) {
        auto s = stripSchemaPrefix(tPtr.str);
        if (s.length) types ~= s.idup;
    } else if (tPtr.type == JSONType.array) {
        foreach (ref const elem; tPtr.array) {
            if (elem.type == JSONType.string) {
                auto s = stripSchemaPrefix(elem.str);
                if (s.length) types ~= s.idup;
            }
        }
    }
    return types;
}

private string jsonString(const ref JSONValue v) {
    if (v.type == JSONType.string) return normalizedOwned(v.str);
    return null;
}

private string jsonNameOrString(const ref JSONValue v) {
    if (v.type == JSONType.string) return normalizedOwned(v.str);
    if (v.type == JSONType.object) {
        if (auto n = "name" in v.object) return jsonString(*n);
        if (auto l = "legalName" in v.object) return jsonString(*l);
    }
    if (v.type == JSONType.array) {
        foreach (ref const item; v.array) {
            auto s = jsonNameOrString(item);
            if (s.length) return s;
        }
    }
    return null;
}

private bool jsonNumber(const ref JSONValue v, out double result) {
    if (v.type == JSONType.integer) { result = cast(double) v.integer; return true; }
    if (v.type == JSONType.uinteger) { result = cast(double) v.uinteger; return true; }
    if (v.type == JSONType.float_) {
        if (!isFinite(v.floating)) return false;
        result = v.floating;
        return true;
    }
    if (v.type == JSONType.string) return parsePlainNumber(v.str, result);
    return false;
}

private bool parsePlainNumber(const(char)[] raw, out double result) pure {
    auto s = raw.strip();
    if (s.length == 0 || s.length > 24) return false;
    auto cleaned = appender!string();
    bool seenDot;
    size_t digits;
    foreach (i, char c; s) {
        if (c == ',' && digits > 0) continue;
        if (c == '.' && !seenDot) { seenDot = true; cleaned.put(c); continue; }
        if (isDigit(c)) { ++digits; cleaned.put(c); continue; }
        return false;
    }
    if (digits == 0 || digits > 12) return false;
    try {
        result = to!double(cleaned.data);
        return isFinite(result);
    } catch (Exception) {
        return false;
    }
}

private JSONValue numberJson(double v) {
    if (v == cast(long) v && v >= -9_000_000_000_000.0 && v <= 9_000_000_000_000.0)
        return JSONValue(cast(long) v);
    return JSONValue(v);
}

private string normalizeEmploymentType(const(char)[] raw) pure {
    auto s = asciiLower(normalizedOwned(raw, 128));
    if (s.length == 0) return null;
    if (s.canFind("full_time") || s.canFind("full-time") || s.canFind("full time") ||
        s == "fulltime" || s.canFind("tiempo completo") || s.canFind("jornada completa"))
        return "full_time";
    if (s.canFind("part_time") || s.canFind("part-time") || s.canFind("part time") ||
        s == "parttime" || s.canFind("medio tiempo") || s.canFind("tiempo parcial"))
        return "part_time";
    if (s.canFind("intern") || s.canFind("pasant") || s.canFind("práctic") || s.canFind("practic"))
        return "internship";
    if (s.canFind("contract") || s.canFind("freelance") || s.canFind("contrato"))
        return "contract";
    if (s.canFind("temp") || s.canFind("seasonal"))
        return "temporary";
    return null;
}

private string normalizePeriod(const(char)[] raw) pure {
    auto s = asciiLower(normalizedOwned(raw, 64));
    if (s.length == 0) return null;
    if (s == "year" || s == "yr" || s == "yearly" || s == "annual" || s == "annually" ||
        s == "per year" || s == "anual" || s == "anuales")
        return "year";
    if (s == "hour" || s == "hr" || s == "hourly" || s == "per hour" || s == "por hora")
        return "hour";
    if (s == "month" || s == "mo" || s == "monthly" || s == "per month" || s == "mensual")
        return "month";
    return null;
}

private string normalizeCondition(const(char)[] raw) pure {
    auto s = asciiLower(stripSchemaPrefix(normalizedOwned(raw, 128)));
    if (s.length == 0) return null;
    if (s.canFind("new")) return "new";
    if (s.canFind("refurbish")) return "refurbished";
    if (s.canFind("damage")) return "damaged";
    if (s.canFind("used") || s.canFind("preowned") || s.canFind("pre-owned")) return "used";
    return null;
}

private string normalizeAvailability(const(char)[] raw) pure {
    auto s = asciiLower(stripSchemaPrefix(normalizedOwned(raw, 128)));
    if (s.length == 0) return null;
    if (s.canFind("instock") || s.canFind("in_stock") || s.canFind("in stock")) return "in_stock";
    if (s.canFind("outofstock") || s.canFind("out_of_stock") || s.canFind("out of stock")) return "out_of_stock";
    if (s.canFind("soldout") || s.canFind("sold_out") || s.canFind("sold out")) return "sold_out";
    if (s.canFind("preorder") || s.canFind("pre_order") || s.canFind("pre-order")) return "pre_order";
    if (s.canFind("limited")) return "limited_availability";
    if (s.canFind("discontinued")) return "discontinued";
    return null;
}

private JSONValue extractPostalAddressJson(const ref JSONValue node) {
    if (node.type == JSONType.array) {
        foreach (ref const item; node.array) {
            auto loc = extractPostalAddressJson(item);
            if (loc.type == JSONType.object && loc.object.length > 0) return loc;
        }
        return JSONValue(null);
    }
    if (node.type == JSONType.string) {
        auto s = normalizedOwned(node.str);
        if (s.length) {
            JSONValue o = JSONValue.emptyObject;
            o["name"] = JSONValue(s);
            return o;
        }
        return JSONValue(null);
    }
    if (node.type != JSONType.object) return JSONValue(null);

    JSONValue loc = JSONValue.emptyObject;
    if (auto n = "name" in node.object) {
        auto s = jsonString(*n);
        if (s.length) loc["name"] = JSONValue(s);
    }
    const(JSONValue)* addrPtr = "address" in node.object;
    const(JSONValue)* src = (addrPtr !is null && addrPtr.type == JSONType.object) ? addrPtr : &node;
    if (addrPtr !is null && addrPtr.type == JSONType.string) {
        auto s = normalizedOwned(addrPtr.str);
        if (s.length && ("name" !in loc.object)) loc["name"] = JSONValue(s);
    }
    if (auto c = "addressLocality" in src.object) {
        auto s = jsonString(*c);
        if (s.length) loc["city"] = JSONValue(s);
    }
    if (auto r = "addressRegion" in src.object) {
        auto s = jsonString(*r);
        if (s.length) loc["region"] = JSONValue(s);
    }
    if (auto co = "addressCountry" in src.object) {
        auto s = jsonNameOrString(*co);
        if (s.length) loc["country"] = JSONValue(s);
    }
    if (auto pc = "postalCode" in src.object) {
        auto s = jsonString(*pc);
        if (s.length) loc["postal_code"] = JSONValue(s);
    }
    return loc.object.length > 0 ? loc : JSONValue(null);
}

private JSONValue extractMonetaryJson(const ref JSONValue node) {
    if (node.type == JSONType.array) {
        foreach (ref const item; node.array) {
            auto m = extractMonetaryJson(item);
            if (m.type == JSONType.object && m.object.length > 0) return m;
        }
        return JSONValue(null);
    }
    if (node.type != JSONType.object) return JSONValue(null);

    string currency;
    if (auto c = "currency" in node.object) currency = jsonString(*c);
    if (!currency.length) {
        if (auto c = "priceCurrency" in node.object) currency = jsonString(*c);
    }

    bool hasMin, hasMax;
    double minVal = 0, maxVal = 0;
    string period;

    void readQuant(const ref JSONValue q) {
        if (q.type != JSONType.object) return;
        double v;
        if (auto lo = "minValue" in q.object) {
            if (jsonNumber(*lo, v)) { minVal = v; hasMin = true; }
        }
        if (auto hi = "maxValue" in q.object) {
            if (jsonNumber(*hi, v)) { maxVal = v; hasMax = true; }
        }
        if (auto eq = "value" in q.object) {
            if (eq.type == JSONType.object) readQuant(*eq);
            else if (jsonNumber(*eq, v)) {
                if (!hasMin) { minVal = v; hasMin = true; }
                if (!hasMax) { maxVal = v; hasMax = true; }
            }
        }
        if (auto pr = "price" in q.object) {
            if (jsonNumber(*pr, v)) {
                if (!hasMin) { minVal = v; hasMin = true; }
                if (!hasMax) { maxVal = v; hasMax = true; }
            }
        }
        if (auto lp = "lowPrice" in q.object) {
            if (jsonNumber(*lp, v)) { minVal = v; hasMin = true; }
        }
        if (auto hp = "highPrice" in q.object) {
            if (jsonNumber(*hp, v)) { maxVal = v; hasMax = true; }
        }
        if (!currency.length) {
            if (auto c = "currency" in q.object) currency = jsonString(*c);
            else if (auto pc = "priceCurrency" in q.object) currency = jsonString(*pc);
        }
        if (!period.length) {
            if (auto u = "unitText" in q.object) period = normalizePeriod(jsonString(*u));
        }
    }

    readQuant(node);
    if (!hasMin && !hasMax) return JSONValue(null);
    if (hasMin && !hasMax) { maxVal = minVal; hasMax = true; }
    if (hasMax && !hasMin) { minVal = maxVal; hasMin = true; }

    JSONValue comp = JSONValue.emptyObject;
    comp["min"] = numberJson(minVal);
    comp["max"] = numberJson(maxVal);
    if (currency.length) comp["currency"] = JSONValue(currency);
    if (period.length) comp["period"] = JSONValue(period);
    return comp;
}

private void ingestJsonLdJobPosting(const ref JSONValue node, ref FieldBag bag) {
    if (auto t = "title" in node.object) {
        auto s = jsonString(*t);
        if (s.length) bag.set("title", JSONValue(s), FieldSource.jsonLd, FieldConfidence.high);
    } else if (auto n = "name" in node.object) {
        auto s = jsonString(*n);
        if (s.length) bag.set("title", JSONValue(s), FieldSource.jsonLd, FieldConfidence.high);
    }
    if (auto org = "hiringOrganization" in node.object) {
        auto s = jsonNameOrString(*org);
        if (s.length) bag.set("hiring_organization", JSONValue(s), FieldSource.jsonLd, FieldConfidence.high);
    }
    if (auto et = "employmentType" in node.object) {
        string norm;
        if (et.type == JSONType.string) norm = normalizeEmploymentType(et.str);
        else if (et.type == JSONType.array) {
            foreach (ref const item; et.array) {
                if (item.type == JSONType.string) {
                    norm = normalizeEmploymentType(item.str);
                    if (norm.length) break;
                }
            }
        }
        if (norm.length) bag.set("employment_type", JSONValue(norm), FieldSource.jsonLd, FieldConfidence.high);
    }
    if (auto jlt = "jobLocationType" in node.object) {
        auto s = asciiLower(jsonString(*jlt));
        if (s == "telecommute" || s.canFind("remote"))
            bag.set("remote_policy", JSONValue("remote"), FieldSource.jsonLd, FieldConfidence.high);
        else if (s.canFind("hybrid"))
            bag.set("remote_policy", JSONValue("hybrid"), FieldSource.jsonLd, FieldConfidence.high);
    }
    if (auto loc = "jobLocation" in node.object) {
        auto addr = extractPostalAddressJson(*loc);
        if (addr.type == JSONType.object)
            bag.set("location", addr, FieldSource.jsonLd, FieldConfidence.high);
    }
    foreach (salKey; ["baseSalary", "estimatedSalary"]) {
        if (auto sal = salKey in node.object) {
            auto comp = extractMonetaryJson(*sal);
            if (comp.type == JSONType.object) {
                bag.set("compensation", comp, FieldSource.jsonLd, FieldConfidence.high);
                break;
            }
        }
    }
    if (auto dp = "datePosted" in node.object) {
        auto s = jsonString(*dp);
        if (s.length) bag.set("date_posted", JSONValue(s), FieldSource.jsonLd, FieldConfidence.high);
    }
    if (auto vt = "validThrough" in node.object) {
        auto s = jsonString(*vt);
        if (s.length) bag.set("valid_through", JSONValue(s), FieldSource.jsonLd, FieldConfidence.high);
    }
    if (auto u = "url" in node.object) {
        auto s = jsonString(*u);
        if (s.length) bag.set("apply_url", JSONValue(s), FieldSource.jsonLd, FieldConfidence.high);
    } else if (auto ac = "applicationContact" in node.object) {
        if (ac.type == JSONType.object) {
            if (auto acu = "url" in ac.object) {
                auto s = jsonString(*acu);
                if (s.length) bag.set("apply_url", JSONValue(s), FieldSource.jsonLd, FieldConfidence.high);
            }
        }
    }
}

private void ingestJsonLdEvent(const ref JSONValue node, ref FieldBag bag) {
    if (auto n = "name" in node.object) {
        auto s = jsonString(*n);
        if (s.length) bag.set("name", JSONValue(s), FieldSource.jsonLd, FieldConfidence.high);
    }
    if (auto sd = "startDate" in node.object) {
        auto s = jsonString(*sd);
        if (s.length) bag.set("start_date", JSONValue(s), FieldSource.jsonLd, FieldConfidence.high);
    }
    if (auto ed = "endDate" in node.object) {
        auto s = jsonString(*ed);
        if (s.length) bag.set("end_date", JSONValue(s), FieldSource.jsonLd, FieldConfidence.high);
    }
    if (auto loc = "location" in node.object) {
        auto addr = extractPostalAddressJson(*loc);
        if (addr.type == JSONType.object)
            bag.set("location", addr, FieldSource.jsonLd, FieldConfidence.high);
    }
    if (auto org = "organizer" in node.object) {
        auto s = jsonNameOrString(*org);
        if (s.length) bag.set("organizer", JSONValue(s), FieldSource.jsonLd, FieldConfidence.high);
    }
    if (auto freePtr = "isAccessibleForFree" in node.object) {
        if (freePtr.type == JSONType.true_)
            bag.set("is_free", JSONValue(true), FieldSource.jsonLd, FieldConfidence.high);
        else if (freePtr.type == JSONType.false_)
            bag.set("is_free", JSONValue(false), FieldSource.jsonLd, FieldConfidence.high);
        else if (freePtr.type == JSONType.string) {
            auto lv = asciiLower(freePtr.str.strip());
            if (lv == "true") bag.set("is_free", JSONValue(true), FieldSource.jsonLd, FieldConfidence.high);
            else if (lv == "false") bag.set("is_free", JSONValue(false), FieldSource.jsonLd, FieldConfidence.high);
        }
    }
    if (auto offers = "offers" in node.object) {
        auto priceObj = extractMonetaryJson(*offers);
        if (priceObj.type == JSONType.object) {
            bag.set("price", priceObj, FieldSource.jsonLd, FieldConfidence.high);
            if (!bag.has("is_free")) {
                auto lo = "min" in priceObj.object;
                auto hi = "max" in priceObj.object;
                double loVal = 0, hiVal = 0;
                if (lo !is null && hi !is null && jsonNumber(*lo, loVal) &&
                    jsonNumber(*hi, hiVal) && loVal == 0 && hiVal == 0)
                    bag.set("is_free", JSONValue(true), FieldSource.jsonLd, FieldConfidence.high);
            }
        }
    }
    if (auto u = "url" in node.object) {
        auto s = jsonString(*u);
        if (s.length) bag.set("url", JSONValue(s), FieldSource.jsonLd, FieldConfidence.high);
    }
}

private void ingestJsonLdOfferFields(const ref JSONValue offer, ref FieldBag bag) {
    if (offer.type == JSONType.array) {
        foreach (ref const item; offer.array)
            ingestJsonLdOfferFields(item, bag);
        return;
    }
    if (offer.type != JSONType.object) return;

    double pv;
    foreach (k; ["price", "lowPrice"]) {
        if (auto p = k in offer.object) {
            if (jsonNumber(*p, pv)) {
                bag.set("price", numberJson(pv), FieldSource.jsonLd, FieldConfidence.high);
                break;
            }
        }
    }
    if (!bag.has("price")) {
        if (auto ps = "priceSpecification" in offer.object) {
            if (ps.type == JSONType.object) {
                if (auto p = "price" in ps.object) {
                    if (jsonNumber(*p, pv))
                        bag.set("price", numberJson(pv), FieldSource.jsonLd, FieldConfidence.high);
                }
            }
        }
    }
    if (auto pc = "priceCurrency" in offer.object) {
        auto s = jsonString(*pc);
        if (s.length) bag.set("currency", JSONValue(s), FieldSource.jsonLd, FieldConfidence.high);
    }
    if (auto ic = "itemCondition" in offer.object) {
        auto s = normalizeCondition(jsonString(*ic));
        if (s.length) bag.set("condition", JSONValue(s), FieldSource.jsonLd, FieldConfidence.high);
    }
    if (auto av = "availability" in offer.object) {
        auto s = normalizeAvailability(jsonString(*av));
        if (s.length) bag.set("availability", JSONValue(s), FieldSource.jsonLd, FieldConfidence.high);
    }
    if (auto sel = "seller" in offer.object) {
        auto s = jsonNameOrString(*sel);
        if (s.length) bag.set("seller", JSONValue(s), FieldSource.jsonLd, FieldConfidence.high);
    }
}

private void ingestJsonLdProduct(const ref JSONValue node, ref FieldBag bag, bool isOfferOnly) {
    if (auto n = "name" in node.object) {
        auto s = jsonString(*n);
        if (s.length) bag.set("name", JSONValue(s), FieldSource.jsonLd, FieldConfidence.high);
    }
    if (auto b = "brand" in node.object) {
        auto s = jsonNameOrString(*b);
        if (s.length) bag.set("brand", JSONValue(s), FieldSource.jsonLd, FieldConfidence.high);
    }
    if (auto sku = "sku" in node.object) {
        auto s = jsonString(*sku);
        if (s.length) bag.set("sku", JSONValue(s), FieldSource.jsonLd, FieldConfidence.high);
    }
    if (auto mpn = "mpn" in node.object) {
        auto s = jsonString(*mpn);
        if (s.length) bag.set("mpn", JSONValue(s), FieldSource.jsonLd, FieldConfidence.high);
    }
    foreach (gk; ["gtin", "gtin13", "gtin12", "gtin14", "gtin8"]) {
        if (auto g = gk in node.object) {
            auto s = jsonString(*g);
            if (s.length) {
                bag.set("gtin", JSONValue(s), FieldSource.jsonLd, FieldConfidence.high);
                break;
            }
        }
    }
    if (auto ic = "itemCondition" in node.object) {
        auto s = normalizeCondition(jsonString(*ic));
        if (s.length) bag.set("condition", JSONValue(s), FieldSource.jsonLd, FieldConfidence.high);
    }
    if (isOfferOnly) {
        ingestJsonLdOfferFields(node, bag);
    } else if (auto offers = "offers" in node.object) {
        ingestJsonLdOfferFields(*offers, bag);
    }
}

// ===========================================================================
// Layer 1B: HTML Microdata (`itemscope` / `itemtype` / `itemprop`)
// ===========================================================================

private string microdataValue(const ref HtmlTree tree, size_t idx) pure {
    const ref node = tree.nodes[idx];
    if (node.name == "meta") return normalizedOwned(attrOf(node, "content"));
    if (node.name == "time") {
        auto dt = normalizedOwned(attrOf(node, "datetime"));
        return dt.length ? dt : descendantText(tree, idx);
    }
    if (node.name == "a" || node.name == "area" || node.name == "link") {
        auto href = normalizedOwned(attrOf(node, "href"));
        return href.length ? href : descendantText(tree, idx);
    }
    if (node.name == "data" || node.name == "meter") {
        auto v = normalizedOwned(attrOf(node, "value"));
        return v.length ? v : descendantText(tree, idx);
    }
    auto content = normalizedOwned(attrOf(node, "content"));
    if (content.length) return content;
    return descendantText(tree, idx);
}

/// Collect direct `itemprop` values belonging to the `itemscope` at `scopeIdx`
/// (nested `itemscope` elements are surfaced by their index rather than
/// descending into their own children).
private void collectMicrodataProps(const ref HtmlTree tree, size_t scopeIdx,
        ref string[string] scalars, ref size_t[string] nestedScopes) pure {
    const limit = endOf(tree, scopeIdx);
    size_t i = scopeIdx + 1;
    while (i < limit) {
        const ref node = tree.nodes[i];
        if (node.kind == HtmlNodeKind.element) {
            const isNestedScope = hasAttr(node, "itemscope");
            auto propAttr = attrOf(node, "itemprop");
            if (propAttr.length) {
                foreach (tok; propAttr.split()) {
                    auto key = tok.idup;
                    if (isNestedScope) {
                        if (key !in nestedScopes) nestedScopes[key] = i;
                    } else if (key !in scalars) {
                        auto v = microdataValue(tree, i);
                        if (v.length) scalars[key] = v;
                    }
                }
            }
            if (isNestedScope) {
                i = endOf(tree, i);
                continue;
            }
        }
        ++i;
    }
}

private JSONValue microdataLocationJson(const ref HtmlTree tree, size_t scopeIdx) {
    string[string] sc;
    size_t[string] ns;
    collectMicrodataProps(tree, scopeIdx, sc, ns);
    if (auto addrIdx = "address" in ns) {
        string[string] addrSc;
        size_t[string] addrNs;
        collectMicrodataProps(tree, *addrIdx, addrSc, addrNs);
        foreach (k, v; addrSc) if (k !in sc) sc[k] = v;
    }
    JSONValue loc = JSONValue.emptyObject;
    if (auto n = "name" in sc) loc["name"] = JSONValue(*n);
    if (auto c = "addressLocality" in sc) loc["city"] = JSONValue(*c);
    if (auto r = "addressRegion" in sc) loc["region"] = JSONValue(*r);
    if (auto co = "addressCountry" in sc) loc["country"] = JSONValue(*co);
    if (auto pc = "postalCode" in sc) loc["postal_code"] = JSONValue(*pc);
    return loc.object.length > 0 ? loc : JSONValue(null);
}

private string microdataNestedName(const ref HtmlTree tree, size_t scopeIdx) pure {
    string[string] sc;
    size_t[string] ns;
    collectMicrodataProps(tree, scopeIdx, sc, ns);
    if (auto n = "name" in sc) return *n;
    return descendantText(tree, scopeIdx);
}

private void extractMicrodata(const ref HtmlTree tree, ref StructuredExtractResult result) {
    foreach (idx, ref const node; tree.nodes) {
        if (node.kind != HtmlNodeKind.element) continue;
        if (!hasAttr(node, "itemscope")) continue;
        auto rawType = attrOf(node, "itemtype");
        if (rawType.length == 0) continue;
        auto schemaType = stripSchemaPrefix(normalizedOwned(rawType, 256));

        if (schemaType == "JobPosting") {
            string[string] sc;
            size_t[string] ns;
            collectMicrodataProps(tree, idx, sc, ns);
            if (auto t = "title" in sc)
                result.jobPosting.set("title", JSONValue(*t), FieldSource.microdata, FieldConfidence.high);
            if (auto org = "hiringOrganization" in sc)
                result.jobPosting.set("hiring_organization", JSONValue(*org), FieldSource.microdata, FieldConfidence.high);
            else if (auto orgIdx = "hiringOrganization" in ns) {
                auto n = microdataNestedName(tree, *orgIdx);
                if (n.length) result.jobPosting.set("hiring_organization", JSONValue(n), FieldSource.microdata, FieldConfidence.high);
            }
            if (auto et = "employmentType" in sc) {
                auto norm = normalizeEmploymentType(*et);
                if (norm.length) result.jobPosting.set("employment_type", JSONValue(norm), FieldSource.microdata, FieldConfidence.high);
            }
            if (auto jlt = "jobLocationType" in sc) {
                auto lv = asciiLower(*jlt);
                if (lv == "telecommute" || lv.canFind("remote"))
                    result.jobPosting.set("remote_policy", JSONValue("remote"), FieldSource.microdata, FieldConfidence.high);
            }
            if (auto locIdx = "jobLocation" in ns) {
                auto loc = microdataLocationJson(tree, *locIdx);
                if (loc.type == JSONType.object)
                    result.jobPosting.set("location", loc, FieldSource.microdata, FieldConfidence.high);
            }
            if (auto dp = "datePosted" in sc)
                result.jobPosting.set("date_posted", JSONValue(*dp), FieldSource.microdata, FieldConfidence.high);
            if (auto vt = "validThrough" in sc)
                result.jobPosting.set("valid_through", JSONValue(*vt), FieldSource.microdata, FieldConfidence.high);
            if (auto u = "url" in sc)
                result.jobPosting.set("apply_url", JSONValue(*u), FieldSource.microdata, FieldConfidence.high);
        } else if (isEventSchemaType(schemaType)) {
            string[string] sc;
            size_t[string] ns;
            collectMicrodataProps(tree, idx, sc, ns);
            if (auto n = "name" in sc)
                result.event.set("name", JSONValue(*n), FieldSource.microdata, FieldConfidence.high);
            if (auto sd = "startDate" in sc)
                result.event.set("start_date", JSONValue(*sd), FieldSource.microdata, FieldConfidence.high);
            if (auto ed = "endDate" in sc)
                result.event.set("end_date", JSONValue(*ed), FieldSource.microdata, FieldConfidence.high);
            if (auto locIdx = "location" in ns) {
                auto loc = microdataLocationJson(tree, *locIdx);
                if (loc.type == JSONType.object)
                    result.event.set("location", loc, FieldSource.microdata, FieldConfidence.high);
            }
            if (auto org = "organizer" in sc)
                result.event.set("organizer", JSONValue(*org), FieldSource.microdata, FieldConfidence.high);
            else if (auto orgIdx = "organizer" in ns) {
                auto n = microdataNestedName(tree, *orgIdx);
                if (n.length) result.event.set("organizer", JSONValue(n), FieldSource.microdata, FieldConfidence.high);
            }
            if (auto u = "url" in sc)
                result.event.set("url", JSONValue(*u), FieldSource.microdata, FieldConfidence.high);
        } else if (isProductSchemaType(schemaType)) {
            string[string] sc;
            size_t[string] ns;
            collectMicrodataProps(tree, idx, sc, ns);
            if (auto n = "name" in sc)
                result.product.set("name", JSONValue(*n), FieldSource.microdata, FieldConfidence.high);
            if (auto b = "brand" in sc)
                result.product.set("brand", JSONValue(*b), FieldSource.microdata, FieldConfidence.high);
            else if (auto bIdx = "brand" in ns) {
                auto n = microdataNestedName(tree, *bIdx);
                if (n.length) result.product.set("brand", JSONValue(n), FieldSource.microdata, FieldConfidence.high);
            }
            if (auto sku = "sku" in sc)
                result.product.set("sku", JSONValue(*sku), FieldSource.microdata, FieldConfidence.high);
            if (auto mpn = "mpn" in sc)
                result.product.set("mpn", JSONValue(*mpn), FieldSource.microdata, FieldConfidence.high);
            foreach (gk; ["gtin", "gtin13", "gtin12", "gtin14", "gtin8"]) {
                if (auto g = gk in sc) {
                    result.product.set("gtin", JSONValue(*g), FieldSource.microdata, FieldConfidence.high);
                    break;
                }
            }
            if (auto offerIdx = "offers" in ns) {
                string[string] osc;
                size_t[string] ons;
                collectMicrodataProps(tree, *offerIdx, osc, ons);
                foreach (k, v; osc) if (k !in sc) sc[k] = v;
                if (auto selIdx = "seller" in ons) {
                    auto n = microdataNestedName(tree, *selIdx);
                    if (n.length) result.product.set("seller", JSONValue(n), FieldSource.microdata, FieldConfidence.high);
                }
            }
            if (auto p = "price" in sc) {
                double pv;
                if (parsePlainNumber(*p, pv))
                    result.product.set("price", numberJson(pv), FieldSource.microdata, FieldConfidence.high);
            }
            if (auto pc = "priceCurrency" in sc)
                result.product.set("currency", JSONValue(*pc), FieldSource.microdata, FieldConfidence.high);
            if (auto ic = "itemCondition" in sc) {
                auto norm = normalizeCondition(*ic);
                if (norm.length) result.product.set("condition", JSONValue(norm), FieldSource.microdata, FieldConfidence.high);
            }
            if (auto av = "availability" in sc) {
                auto norm = normalizeAvailability(*av);
                if (norm.length) result.product.set("availability", JSONValue(norm), FieldSource.microdata, FieldConfidence.high);
            }
            if (auto sel = "seller" in sc)
                result.product.set("seller", JSONValue(*sel), FieldSource.microdata, FieldConfidence.high);
        }
    }
}

// ===========================================================================
// Layer 1C: Meta tags (`product:*`, `og:title`, etc.)
// ===========================================================================

private void extractMetaTags(const ref HtmlTree tree, ref StructuredExtractResult result) {
    string ogTitle;
    string ogType;
    string ogUrl;
    foreach (ref const node; tree.nodes) {
        if (node.kind != HtmlNodeKind.element || node.name != "meta") continue;
        auto content = normalizedOwned(attrOf(node, "content"));
        if (content.length == 0) continue;
        auto key = asciiLower(normalizedOwned(attrOf(node, "property"), 128));
        if (key.length == 0)
            key = asciiLower(normalizedOwned(attrOf(node, "name"), 128));
        if (key.length == 0) continue;

        switch (key) {
            case "og:title": ogTitle = content; break;
            case "og:type": ogType = asciiLower(content); break;
            case "og:url": ogUrl = content; break;
            case "product:price:amount":
                double pv;
                if (parsePlainNumber(content, pv))
                    result.product.set("price", numberJson(pv), FieldSource.metaTag, FieldConfidence.medium);
                break;
            case "product:price:currency":
                result.product.set("currency", JSONValue(content), FieldSource.metaTag, FieldConfidence.medium);
                break;
            case "product:brand":
                result.product.set("brand", JSONValue(content), FieldSource.metaTag, FieldConfidence.medium);
                break;
            case "product:condition":
                auto cond = normalizeCondition(content);
                if (cond.length) result.product.set("condition", JSONValue(cond), FieldSource.metaTag, FieldConfidence.medium);
                break;
            case "product:availability":
                auto avail = normalizeAvailability(content);
                if (avail.length) result.product.set("availability", JSONValue(avail), FieldSource.metaTag, FieldConfidence.medium);
                break;
            default: break;
        }
    }
    if (ogTitle.length) {
        if (!result.product.empty || ogType == "product")
            result.product.set("name", JSONValue(ogTitle), FieldSource.metaTag, FieldConfidence.medium);
        else if (!result.jobPosting.empty)
            result.jobPosting.set("title", JSONValue(ogTitle), FieldSource.metaTag, FieldConfidence.medium);
        else if (!result.event.empty)
            result.event.set("name", JSONValue(ogTitle), FieldSource.metaTag, FieldConfidence.medium);
    }
    if (ogUrl.length) {
        if (!result.event.empty)
            result.event.set("url", JSONValue(ogUrl), FieldSource.metaTag, FieldConfidence.medium);
        else if (!result.jobPosting.empty)
            result.jobPosting.set("apply_url", JSONValue(ogUrl), FieldSource.metaTag, FieldConfidence.medium);
    }
}

// ===========================================================================
// Layer 2A: Deterministic Text / HTML Heuristic Fallback
// ===========================================================================

private bool isChromeContainer(const ref HtmlNode node) pure {
    if (node.name == "nav" || node.name == "header" || node.name == "footer" || node.name == "aside")
        return true;
    auto role = asciiLower(attrOf(node, "role"));
    if (role == "navigation" || role == "banner" || role == "contentinfo" || role == "complementary")
        return true;
    auto cls = asciiLower(attrOf(node, "class"));
    auto id = asciiLower(attrOf(node, "id"));
    foreach (needle; ["cookie", "consent", "similar-jobs", "related-jobs", "recommended-jobs",
            "job-recommendations", "breadcrumb", "sidebar", "footer", "navbar"]) {
        if (cls.canFind(needle) || id.canFind(needle)) return true;
    }
    return false;
}

private string collectVisibleBodyText(const ref HtmlTree tree) pure {
    auto outBuf = appender!string();
    size_t i = 0;
    while (i < tree.nodes.length) {
        const ref node = tree.nodes[i];
        if (node.kind == HtmlNodeKind.element) {
            if (hiddenTag(node.name) || node.name == "head" || isChromeContainer(node)) {
                i = endOf(tree, i);
                continue;
            }
            if (node.name == "p" || node.name == "div" || node.name == "li" ||
                node.name == "tr" || node.name == "br" || node.name == "h1" ||
                node.name == "h2" || node.name == "h3" || node.name == "h4" ||
                node.name == "section" || node.name == "article" || node.name == "dt" ||
                node.name == "dd") {
                if (outBuf.data.length > 0 && outBuf.data[$ - 1] != '\n')
                    outBuf.put('\n');
            }
        } else if (node.kind == HtmlNodeKind.text) {
            foreach (char c; node.text) {
                if (outBuf.data.length >= maxHeuristicScanBytes) return outBuf.data;
                outBuf.put(c);
            }
        }
        ++i;
    }
    return outBuf.data;
}

private string firstHeadingText(const ref HtmlTree tree) pure {
    size_t i = 0;
    while (i < tree.nodes.length) {
        const ref node = tree.nodes[i];
        if (node.kind == HtmlNodeKind.element) {
            if (hiddenTag(node.name) || node.name == "head" || isChromeContainer(node)) {
                i = endOf(tree, i);
                continue;
            }
            if (node.name == "h1") {
                auto t = descendantText(tree, i, 256);
                if (t.length >= 3) return t;
            }
        }
        ++i;
    }
    return null;
}

struct ParsedMoneyRange {
    bool found;
    double minVal;
    double maxVal;
    string currency;
    string period; // "year" | "hour" | "month" | ""
}

/// Deterministic, non-backtracking money/compensation range scanner.
/// Requires an explicit currency symbol or ISO code so phone numbers, ZIP
/// codes, dates, and bare numeric IDs can never false-match.
ParsedMoneyRange scanMoneyRange(const(char)[] text) pure {
    ParsedMoneyRange best;
    size_t i = 0;
    while (i < text.length) {
        string currency;
        size_t afterCur = i;
        if (!matchCurrencyAt(text, i, currency, afterCur)) {
            ++i;
            continue;
        }
        // Skip at most 2 spaces after currency token.
        size_t p = afterCur;
        size_t sp = 0;
        while (p < text.length && text[p] == ' ' && sp < 2) { ++p; ++sp; }

        double lo = 0;
        size_t afterLo = p;
        bool loHasK = false;
        if (!parseAmountAt(text, p, lo, afterLo, loHasK)) {
            i = afterCur;
            continue;
        }

        double hi = lo;
        size_t afterHi = afterLo;
        bool hiHasK = loHasK;
        bool isRange = false;

        // Check for range separator: `-`, `–` (\u2013), `—` (\u2014), `to`, `a`, `hasta`
        size_t sepPos = afterLo;
        while (sepPos < text.length && text[sepPos] == ' ') ++sepPos;
        size_t afterSep = sepPos;
        bool hasSep = false;
        if (sepPos < text.length && text[sepPos] == '-') {
            hasSep = true;
            afterSep = sepPos + 1;
        } else if (sepPos + 3 <= text.length &&
                (text[sepPos .. sepPos + 3] == "\u2013" || text[sepPos .. sepPos + 3] == "\u2014")) {
            hasSep = true;
            afterSep = sepPos + 3;
        } else if (matchWordCI(text, sepPos, "to", afterSep) ||
                matchWordCI(text, sepPos, "hasta", afterSep)) {
            hasSep = true;
        }
        if (hasSep) {
            while (afterSep < text.length && text[afterSep] == ' ') ++afterSep;
            string cur2;
            size_t afterCur2 = afterSep;
            if (matchCurrencyAt(text, afterSep, cur2, afterCur2)) {
                afterSep = afterCur2;
                while (afterSep < text.length && text[afterSep] == ' ') ++afterSep;
            }
            double candHi = 0;
            size_t candAfterHi = afterSep;
            bool candK = false;
            if (parseAmountAt(text, afterSep, candHi, candAfterHi, candK)) {
                // Handle shorthand like "$135 - $162k" where only the upper bound has `k`.
                if (candK && !loHasK && lo < 1000 && candHi >= 1000)
                    lo *= 1000.0;
                if (candHi >= lo) {
                    hi = candHi;
                    afterHi = candAfterHi;
                    hiHasK = candK || loHasK;
                    isRange = true;
                }
            }
        }

        string period = matchPeriodAfter(text, afterHi);
        if (!period.length && (loHasK || hiHasK) && lo >= 15_000.0)
            period = "year";

        // Prefer ranges and matches with explicit period over bare single amounts.
        const int candRank = (isRange ? 4 : 0) + (period.length ? 2 : 0) + 1;
        const int bestRank = best.found ? ((best.maxVal > best.minVal ? 4 : 0) +
            (best.period.length ? 2 : 0) + 1) : 0;
        if (candRank > bestRank) {
            best = ParsedMoneyRange(true, lo, hi, currency, period);
            if (isRange && period.length) return best; // strong match; stop early
        }
        i = afterHi > i ? afterHi : i + 1;
    }
    return best;
}

private bool matchCurrencyAt(const(char)[] text, size_t pos, out string currency, out size_t nextPos) pure {
    if (pos >= text.length) return false;
    // Preceding char must not be alphanumeric (prevents matching inside identifiers/URLs).
    if (pos > 0 && isAlphaNum(text[pos - 1])) return false;

    if (text[pos] == '$') {
        currency = "USD";
        nextPos = pos + 1;
        return true;
    }
    if (pos + 3 <= text.length && text[pos .. pos + 3] == "€") {
        currency = "EUR";
        nextPos = pos + 3;
        return true;
    }
    if (pos + 2 <= text.length && text[pos .. pos + 2] == "£") {
        currency = "GBP";
        nextPos = pos + 2;
        return true;
    }
    static immutable string[2][7] codes = [
        ["US$", "USD"],
        ["CA$", "CAD"],
        ["USD", "USD"],
        ["EUR", "EUR"],
        ["GBP", "GBP"],
        ["CAD", "CAD"],
        ["AUD", "AUD"],
    ];
    foreach (pair; codes) {
        const tok = pair[0];
        if (pos + tok.length <= text.length && text[pos .. pos + tok.length] == tok) {
            const after = pos + tok.length;
            if (tok[$ - 1] != '$' && after < text.length && isAlpha(text[after]))
                continue;
            currency = pair[1];
            nextPos = after;
            return true;
        }
    }
    return false;
}

private bool parseAmountAt(const(char)[] text, size_t pos, out double value,
        out size_t nextPos, out bool hasK) pure {
    if (pos >= text.length || !isDigit(text[pos])) return false;
    size_t i = pos;
    auto digitsBuf = appender!string();
    size_t intDigits = 0;
    bool hasComma = false;
    size_t groupLen = 0;

    while (i < text.length && (isDigit(text[i]) || text[i] == ',')) {
        if (text[i] == ',') {
            if (intDigits == 0) return false;
            if (hasComma && groupLen != 3) return false;
            hasComma = true;
            groupLen = 0;
            ++i;
            continue;
        }
        if (intDigits >= 9) return false;
        digitsBuf.put(text[i]);
        ++intDigits;
        ++groupLen;
        ++i;
    }
    if (hasComma && groupLen != 3) return false;
    if (intDigits == 0) return false;

    if (i < text.length && text[i] == '.') {
        if (i + 1 < text.length && isDigit(text[i + 1])) {
            digitsBuf.put('.');
            ++i;
            size_t fracDigits = 0;
            while (i < text.length && isDigit(text[i]) && fracDigits < 4) {
                digitsBuf.put(text[i]);
                ++fracDigits;
                ++i;
            }
        }
    }

    hasK = false;
    if (i < text.length && (text[i] == 'k' || text[i] == 'K')) {
        if (i + 1 >= text.length || !isAlphaNum(text[i + 1])) {
            hasK = true;
            ++i;
        }
    }
    // Reject if immediately followed by a letter (e.g. "$10px") except `/` or space/punct.
    if (!hasK && i < text.length && isAlpha(text[i])) return false;

    try {
        value = to!double(digitsBuf.data);
        if (hasK) value *= 1000.0;
        if (!isFinite(value) || value <= 0.0) return false;
    } catch (Exception) {
        return false;
    }
    nextPos = i;
    return true;
}

private bool matchWordCI(const(char)[] text, size_t pos, string word, out size_t nextPos) pure {
    if (pos + word.length > text.length) return false;
    if (pos > 0 && isAlphaNum(text[pos - 1])) return false;
    foreach (j; 0 .. word.length) {
        if (toLower(text[pos + j]) != toLower(word[j])) return false;
    }
    const end = pos + word.length;
    if (end < text.length && isAlphaNum(text[end])) return false;
    nextPos = end;
    return true;
}

private string matchPeriodAfter(const(char)[] text, size_t pos) pure {
    size_t i = pos;
    while (i < text.length && text[i] == ' ') ++i;
    if (i >= text.length) return null;

    if (text[i] == '/') {
        ++i;
        while (i < text.length && text[i] == ' ') ++i;
    }
    size_t ignored;
    foreach (tok; ["yr", "year", "annually", "annual", "yearly", "per year", "a year", "anual", "anuales", "p.a."]) {
        if (matchPrefixCI(text, i, tok)) return "year";
    }
    foreach (tok; ["hr", "hour", "hourly", "per hour", "an hour", "por hora"]) {
        if (matchPrefixCI(text, i, tok)) return "hour";
    }
    foreach (tok; ["mo", "month", "monthly", "per month", "a month", "mensual", "al mes"]) {
        if (matchPrefixCI(text, i, tok)) return "month";
    }
    cast(void) ignored;
    return null;
}

private bool matchPrefixCI(const(char)[] text, size_t pos, string tok) pure {
    if (pos + tok.length > text.length) return false;
    foreach (j; 0 .. tok.length)
        if (toLower(text[pos + j]) != toLower(tok[j])) return false;
    const end = pos + tok.length;
    if (end < text.length && isAlpha(text[end])) return false;
    return true;
}

private string detectHeuristicEmploymentType(const(char)[] lowerText) pure {
    if (containsPhrase(lowerText, "full-time") || containsPhrase(lowerText, "full time") ||
        containsPhrase(lowerText, "tiempo completo") || containsPhrase(lowerText, "jornada completa"))
        return "full_time";
    if (containsPhrase(lowerText, "part-time") || containsPhrase(lowerText, "part time") ||
        containsPhrase(lowerText, "medio tiempo") || containsPhrase(lowerText, "tiempo parcial"))
        return "part_time";
    if (containsPhrase(lowerText, "internship") || containsPhrase(lowerText, "pasantía") ||
        containsPhrase(lowerText, "pasantia") || containsPhrase(lowerText, "prácticas"))
        return "internship";
    if (containsPhrase(lowerText, "contract") || containsPhrase(lowerText, "contractor") ||
        containsPhrase(lowerText, "contrato") || containsPhrase(lowerText, "freelance"))
        return "contract";
    if (containsPhrase(lowerText, "temporary") || containsPhrase(lowerText, "seasonal") ||
        containsPhrase(lowerText, "temporal"))
        return "temporary";
    return null;
}

private string detectHeuristicRemotePolicy(const(char)[] lowerText) pure {
    // Check `hybrid` before `remote` so phrases like "Hybrid (2 days remote)"
    // classify as hybrid rather than remote.
    if (containsPhrase(lowerText, "hybrid") || containsPhrase(lowerText, "híbrido") ||
        containsPhrase(lowerText, "hibrido"))
        return "hybrid";
    if (containsPhrase(lowerText, "fully remote") || containsPhrase(lowerText, "100% remote") ||
        containsPhrase(lowerText, "work from home") || containsPhrase(lowerText, "teletrabajo") ||
        containsPhrase(lowerText, "trabajo remoto") || containsPhrase(lowerText, "remoto") ||
        containsPhrase(lowerText, "remote"))
        return "remote";
    if (containsPhrase(lowerText, "on-site") || containsPhrase(lowerText, "onsite") ||
        containsPhrase(lowerText, "in-person") || containsPhrase(lowerText, "presencial") ||
        containsPhrase(lowerText, "in office"))
        return "onsite";
    return null;
}

private bool containsPhrase(const(char)[] haystack, string needle) pure {
    size_t start = 0;
    while (start < haystack.length) {
        auto idx = haystack[start .. $].indexOf(needle);
        if (idx < 0) return false;
        const at = start + cast(size_t) idx;
        const end = at + needle.length;
        const leftOk = at == 0 || !isAlphaNum(haystack[at - 1]);
        const rightOk = end >= haystack.length || !isAlphaNum(haystack[end]);
        if (leftOk && rightOk) return true;
        start = at + 1;
    }
    return false;
}

private string findLabeledDate(const(char)[] text, const string[] labels) pure {
    auto lower = asciiLower(text);
    foreach (label; labels) {
        size_t start = 0;
        while (start < lower.length) {
            auto idx = lower[start .. $].indexOf(label);
            if (idx < 0) break;
            const at = start + cast(size_t) idx;
            const leftOk = at == 0 || !isAlphaNum(lower[at - 1]);
            size_t after = at + label.length;
            if (leftOk) {
                while (after < text.length && (text[after] == ':' || text[after] == ' ' ||
                        text[after] == '-' || text[after] == '\t')) ++after;
                auto iso = parseDateAt(text, after);
                if (iso.length) return iso;
            }
            start = at + 1;
        }
    }
    return null;
}

private string parseDateAt(const(char)[] text, size_t pos) pure {
    if (pos >= text.length) return null;
    // 1. ISO YYYY-MM-DD
    if (pos + 10 <= text.length &&
        isDigit(text[pos]) && isDigit(text[pos + 1]) && isDigit(text[pos + 2]) && isDigit(text[pos + 3]) &&
        text[pos + 4] == '-' && isDigit(text[pos + 5]) && isDigit(text[pos + 6]) &&
        text[pos + 7] == '-' && isDigit(text[pos + 8]) && isDigit(text[pos + 9])) {
        auto y = to!int(text[pos .. pos + 4]);
        auto m = to!int(text[pos + 5 .. pos + 7]);
        auto d = to!int(text[pos + 8 .. pos + 10]);
        if (y >= 1990 && y <= 2100 && m >= 1 && m <= 12 && d >= 1 && d <= 31)
            return formatIsoDate(y, m, d);
    }
    // 2. US MM/DD/YYYY
    size_t i = pos;
    if (isDigit(text[i])) {
        size_t mStart = i;
        while (i < text.length && isDigit(text[i]) && i - mStart < 2) ++i;
        if (i < text.length && text[i] == '/') {
            const m = to!int(text[mStart .. i]);
            ++i;
            size_t dStart = i;
            while (i < text.length && isDigit(text[i]) && i - dStart < 2) ++i;
            if (i > dStart && i < text.length && text[i] == '/') {
                const d = to!int(text[dStart .. i]);
                ++i;
                if (i + 4 <= text.length && isDigit(text[i]) && isDigit(text[i + 1]) &&
                    isDigit(text[i + 2]) && isDigit(text[i + 3])) {
                    const y = to!int(text[i .. i + 4]);
                    if (y >= 1990 && y <= 2100 && m >= 1 && m <= 12 && d >= 1 && d <= 31)
                        return formatIsoDate(y, m, d);
                }
            }
        }
    }
    // 3. English "Dec 4, 2026" / "December 4, 2026"
    i = pos;
    size_t wStart = i;
    while (i < text.length && isAlpha(text[i]) && i - wStart < 12) ++i;
    if (i > wStart) {
        int m = monthNumber(text[wStart .. i]);
        if (m > 0) {
            if (i < text.length && text[i] == '.') ++i;
            while (i < text.length && text[i] == ' ') ++i;
            size_t dStart = i;
            while (i < text.length && isDigit(text[i]) && i - dStart < 2) ++i;
            if (i > dStart) {
                const d = to!int(text[dStart .. i]);
                if (i < text.length && text[i] == ',') ++i;
                while (i < text.length && text[i] == ' ') ++i;
                if (i + 4 <= text.length && isDigit(text[i]) && isDigit(text[i + 1]) &&
                    isDigit(text[i + 2]) && isDigit(text[i + 3])) {
                    const y = to!int(text[i .. i + 4]);
                    if (y >= 1990 && y <= 2100 && d >= 1 && d <= 31)
                        return formatIsoDate(y, m, d);
                }
            }
        }
    }
    // 4. Spanish / DMY "4 de diciembre de 2026" or "4 Dec 2026"
    i = pos;
    size_t dStart = i;
    while (i < text.length && isDigit(text[i]) && i - dStart < 2) ++i;
    if (i > dStart && i < text.length && text[i] == ' ') {
        const d = to!int(text[dStart .. i]);
        while (i < text.length && text[i] == ' ') ++i;
        size_t afterDe;
        if (matchWordCI(text, i, "de", afterDe)) {
            i = afterDe;
            while (i < text.length && text[i] == ' ') ++i;
        }
        size_t mwStart = i;
        while (i < text.length && isAlpha(text[i]) && i - mwStart < 12) ++i;
        int m = monthNumber(text[mwStart .. i]);
        if (m > 0) {
            while (i < text.length && (text[i] == ' ' || text[i] == ',')) ++i;
            if (matchWordCI(text, i, "de", afterDe)) {
                i = afterDe;
                while (i < text.length && text[i] == ' ') ++i;
            }
            if (i + 4 <= text.length && isDigit(text[i]) && isDigit(text[i + 1]) &&
                isDigit(text[i + 2]) && isDigit(text[i + 3])) {
                const y = to!int(text[i .. i + 4]);
                if (y >= 1990 && y <= 2100 && d >= 1 && d <= 31)
                    return formatIsoDate(y, m, d);
            }
        }
    }
    return null;
}

private int monthNumber(const(char)[] raw) pure {
    auto m = asciiLower(raw);
    switch (m) {
        case "jan": case "january": case "ene": case "enero": return 1;
        case "feb": case "february": case "febrero": return 2;
        case "mar": case "march": case "marzo": return 3;
        case "apr": case "april": case "abr": case "abril": return 4;
        case "may": case "mayo": return 5;
        case "jun": case "june": case "junio": return 6;
        case "jul": case "july": case "julio": return 7;
        case "aug": case "august": case "ago": case "agosto": return 8;
        case "sep": case "sept": case "september": case "septiembre": return 9;
        case "oct": case "october": case "octubre": return 10;
        case "nov": case "november": case "noviembre": return 11;
        case "dec": case "december": case "dic": case "diciembre": return 12;
        default: return 0;
    }
}

private string formatIsoDate(int y, int m, int d) pure {
    char[10] buf;
    buf[0] = cast(char) ('0' + (y / 1000) % 10);
    buf[1] = cast(char) ('0' + (y / 100) % 10);
    buf[2] = cast(char) ('0' + (y / 10) % 10);
    buf[3] = cast(char) ('0' + y % 10);
    buf[4] = '-';
    buf[5] = cast(char) ('0' + (m / 10) % 10);
    buf[6] = cast(char) ('0' + m % 10);
    buf[7] = '-';
    buf[8] = cast(char) ('0' + (d / 10) % 10);
    buf[9] = cast(char) ('0' + d % 10);
    return buf.idup;
}

private void extractHeuristics(const ref HtmlTree tree, string bodyText,
        ref StructuredExtractResult result) {
    if (bodyText.length == 0) return;
    auto lower = asciiLower(bodyText);

    auto empType = detectHeuristicEmploymentType(lower);
    auto remotePol = detectHeuristicRemotePolicy(lower);
    auto money = scanMoneyRange(bodyText);
    auto datePosted = findLabeledDate(bodyText,
        ["date posted", "posted", "published", "publicado", "fecha de publicación", "fecha de publicacion"]);
    auto validThrough = findLabeledDate(bodyText,
        ["closing date", "closes", "deadline", "apply by", "valid through", "fecha límite", "fecha limite", "cierra"]);

    const bool hasJobSignal = !result.jobPosting.empty ||
        empType.length > 0 || remotePol.length > 0 ||
        (money.found && money.period.length > 0);
    const bool hasProductSignal = !result.product.empty ||
        (!hasJobSignal && result.event.empty && money.found && money.period.length == 0);

    if (hasJobSignal) {
        if (!result.jobPosting.has("title")) {
            auto h1 = firstHeadingText(tree);
            if (h1.length)
                result.jobPosting.set("title", JSONValue(h1), FieldSource.heuristic, FieldConfidence.medium);
        }
        if (empType.length)
            result.jobPosting.set("employment_type", JSONValue(empType), FieldSource.heuristic, FieldConfidence.medium);
        if (remotePol.length)
            result.jobPosting.set("remote_policy", JSONValue(remotePol), FieldSource.heuristic, FieldConfidence.medium);
        if (money.found) {
            JSONValue comp = JSONValue.emptyObject;
            comp["min"] = numberJson(money.minVal);
            comp["max"] = numberJson(money.maxVal);
            comp["currency"] = JSONValue(money.currency);
            if (money.period.length) comp["period"] = JSONValue(money.period);
            result.jobPosting.set("compensation", comp, FieldSource.heuristic,
                money.period.length ? FieldConfidence.medium : FieldConfidence.low);
        }
        if (datePosted.length)
            result.jobPosting.set("date_posted", JSONValue(datePosted), FieldSource.heuristic, FieldConfidence.medium);
        if (validThrough.length)
            result.jobPosting.set("valid_through", JSONValue(validThrough), FieldSource.heuristic, FieldConfidence.medium);
    } else if (hasProductSignal) {
        if (!result.product.has("name")) {
            auto h1 = firstHeadingText(tree);
            if (h1.length)
                result.product.set("name", JSONValue(h1), FieldSource.heuristic, FieldConfidence.medium);
        }
        if (money.found) {
            result.product.set("price", numberJson(money.minVal), FieldSource.heuristic, FieldConfidence.medium);
            result.product.set("currency", JSONValue(money.currency), FieldSource.heuristic, FieldConfidence.medium);
        }
    }
}

// ===========================================================================
// Layer 2B: Declarative Custom Field Specs (CSS selector + regex + type)
// ===========================================================================

private struct SimpleSelector {
    string tag;
    string id;
    string[] classes;
    string attrName;
    string attrValue;
    bool hasAttrCheck;
    bool hasAttrValueCheck;
    bool directChild; // preceded by '>'
}

private SimpleSelector[] parseSelectorChain(string selector) pure {
    SimpleSelector[] chain;
    bool nextDirect = false;
    size_t i = 0;
    while (i < selector.length) {
        while (i < selector.length && isWhite(selector[i])) ++i;
        if (i >= selector.length) break;
        if (selector[i] == '>') {
            nextDirect = true;
            ++i;
            continue;
        }
        SimpleSelector s;
        s.directChild = nextDirect;
        nextDirect = false;
        while (i < selector.length && !isWhite(selector[i]) && selector[i] != '>') {
            if (selector[i] == '#') {
                ++i;
                size_t start = i;
                while (i < selector.length && !isWhite(selector[i]) &&
                       selector[i] != '.' && selector[i] != '#' &&
                       selector[i] != '[' && selector[i] != '>') ++i;
                s.id = selector[start .. i];
            } else if (selector[i] == '.') {
                ++i;
                size_t start = i;
                while (i < selector.length && !isWhite(selector[i]) &&
                       selector[i] != '.' && selector[i] != '#' &&
                       selector[i] != '[' && selector[i] != '>') ++i;
                if (i > start) s.classes ~= selector[start .. i];
            } else if (selector[i] == '[') {
                ++i;
                size_t kStart = i;
                while (i < selector.length && selector[i] != '=' && selector[i] != ']') ++i;
                s.attrName = asciiLower(selector[kStart .. i].strip());
                s.hasAttrCheck = s.attrName.length > 0;
                if (i < selector.length && selector[i] == '=') {
                    ++i;
                    if (i < selector.length && (selector[i] == '"' || selector[i] == '\'')) {
                        const q = selector[i++];
                        size_t vStart = i;
                        while (i < selector.length && selector[i] != q) ++i;
                        s.attrValue = selector[vStart .. i];
                        if (i < selector.length && selector[i] == q) ++i;
                    } else {
                        size_t vStart = i;
                        while (i < selector.length && selector[i] != ']') ++i;
                        s.attrValue = selector[vStart .. i].strip();
                    }
                    s.hasAttrValueCheck = true;
                }
                if (i < selector.length && selector[i] == ']') ++i;
            } else {
                size_t start = i;
                while (i < selector.length && !isWhite(selector[i]) &&
                       selector[i] != '.' && selector[i] != '#' &&
                       selector[i] != '[' && selector[i] != '>') ++i;
                auto t = asciiLower(selector[start .. i]);
                if (t != "*") s.tag = t;
            }
        }
        chain ~= s;
    }
    return chain;
}

private bool matchesSimple(const ref HtmlNode node, const ref SimpleSelector s) pure {
    if (node.kind != HtmlNodeKind.element) return false;
    if (s.tag.length && node.name != s.tag) return false;
    if (s.id.length && attrOf(node, "id") != s.id) return false;
    if (s.classes.length) {
        auto cls = attrOf(node, "class");
        foreach (c; s.classes)
            if (!hasClassToken(cls, c)) return false;
    }
    if (s.hasAttrCheck) {
        if (!hasAttr(node, s.attrName)) return false;
        if (s.hasAttrValueCheck && attrOf(node, s.attrName) != s.attrValue) return false;
    }
    return true;
}

private bool matchesChain(const ref HtmlTree tree, size_t nodeIdx, const(SimpleSelector)[] chain) pure {
    if (chain.length == 0) return false;
    if (!matchesSimple(tree.nodes[nodeIdx], chain[$ - 1])) return false;
    if (chain.length == 1) return true;

    size_t cur = nodeIdx;
    for (ptrdiff_t ci = cast(ptrdiff_t) chain.length - 2; ci >= 0; --ci) {
        const needDirect = chain[ci + 1].directChild;
        size_t parent = tree.nodes[cur].parentIndex;
        if (parent == size_t.max) return false;
        if (needDirect) {
            if (!matchesSimple(tree.nodes[parent], chain[ci])) return false;
            cur = parent;
        } else {
            bool matched = false;
            while (parent != size_t.max) {
                if (matchesSimple(tree.nodes[parent], chain[ci])) {
                    cur = parent;
                    matched = true;
                    break;
                }
                parent = tree.nodes[parent].parentIndex;
            }
            if (!matched) return false;
        }
    }
    return true;
}

private string selectFirstValue(const ref HtmlTree tree, string selectorList, string attr) pure {
    foreach (part; selectorList.split(',')) {
        auto chain = parseSelectorChain(part.strip());
        if (chain.length == 0) continue;
        foreach (idx, ref const node; tree.nodes) {
            if (node.kind != HtmlNodeKind.element) continue;
            if (!matchesChain(tree, idx, chain)) continue;
            auto val = attr.length ? normalizedOwned(attrOf(node, attr)) : descendantText(tree, idx);
            if (val.length) return val;
        }
    }
    return null;
}

private void extractCustomSpecs(const ref HtmlTree tree, string bodyText,
        const(CustomFieldSpec)[] specs, ref StructuredExtractResult result) {
    foreach (ref const spec; specs) {
        string raw = spec.selector.length
            ? selectFirstValue(tree, spec.selector, spec.attr)
            : bodyText;
        if (raw.length == 0) continue;

        if (spec.regexPattern.length > 0) {
            auto re = regex(spec.regexPattern);
            auto m = matchFirst(raw, re);
            if (m.empty) continue;
            raw = normalizedOwned(m.length > 1 ? m[1] : m[0]);
            if (raw.length == 0) continue;
        }

        final switch (spec.type) {
            case CustomFieldType.text:
            case CustomFieldType.url:
                result.custom.set(spec.name, JSONValue(raw),
                    FieldSource.customSpec, FieldConfidence.high);
                break;
            case CustomFieldType.number:
                double nv;
                if (parsePlainNumber(raw, nv))
                    result.custom.set(spec.name, numberJson(nv),
                        FieldSource.customSpec, FieldConfidence.high);
                break;
            case CustomFieldType.money:
                auto mr = scanMoneyRange(raw);
                if (mr.found) {
                    JSONValue mv = JSONValue.emptyObject;
                    mv["min"] = numberJson(mr.minVal);
                    mv["max"] = numberJson(mr.maxVal);
                    mv["currency"] = JSONValue(mr.currency);
                    if (mr.period.length) mv["period"] = JSONValue(mr.period);
                    result.custom.set(spec.name, mv, FieldSource.customSpec, FieldConfidence.high);
                }
                break;
            case CustomFieldType.date:
                auto iso = parseDateAt(raw, 0);
                if (iso.length)
                    result.custom.set(spec.name, JSONValue(iso),
                        FieldSource.customSpec, FieldConfidence.high);
                break;
            case CustomFieldType.boolean:
                auto lv = asciiLower(raw);
                if (lv == "true" || lv == "yes" || lv == "1")
                    result.custom.set(spec.name, JSONValue(true),
                        FieldSource.customSpec, FieldConfidence.high);
                else if (lv == "false" || lv == "no" || lv == "0")
                    result.custom.set(spec.name, JSONValue(false),
                        FieldSource.customSpec, FieldConfidence.high);
                break;
        }
    }
}
