/// Deterministic, bounded evidence from the selected HTML tree.
module effects.html_metadata;

import domain.document : DocumentId;
import effects.html_tree : HtmlNode, HtmlNodeKind, HtmlTree;
import effects.html_tree_walk : endOf, hiddenTag;
import std.array : join;
import std.conv : to;
import std.json : JSONOptions, JSONType, JSONValue, parseJSON;
import std.string : indexOf;
import std.uni : isWhite;
import std.utf : decode, replacementDchar, UseReplacementDchar;

/// Aggregate ld+json bytes scanned per document, and JSON parse depth cap,
/// for the typed article JSON-LD signals below -- the same bound shape (and same
/// values) `effects.topical_tags_extract_stage`'s own ld+json handling
/// already established as this codebase's precedent for bounding untrusted
/// per-document JSON-LD parsing.
enum size_t maxAuthorLdJsonAggregateBytes = 128 * 1024;
enum int maxAuthorLdJsonParseDepth = 32;

enum size_t maxMetadataCandidates = 16;
enum size_t maxMetadataValueBytes = 512;
enum size_t maxMetadataJsonBytes = 32 * 1024;

struct MetadataCandidate {
    string value;
    string rule;
    size_t node;
    int priority;
}

struct MetadataField {
    string status; // selected, absent, invalid, ambiguous
    string value;
    string rule;
    size_t node;
    bool conflict;
    bool invalidEvidence;
    bool overflow;
    // Internal bound witness: lowest (strongest) priority omitted because
    // the fixed candidate array was full. Not an extra serialized field.
    int strongestDroppedPriority = int.max;
    MetadataCandidate[] candidates;
}

struct HtmlMetadata {
    MetadataField title, author, date, url, rights, siteName, description;
    // Internal provenance only. The standalone metadata-json:v2 encoder
    // deliberately retains its seven frozen keys.
    MetadataField modifiedDate;
    // Explicit source declarations are separate from the site display name
    // and inferred language. They are not added to the frozen v2 wire.
    MetadataField publisherName, declaredLanguage;
}

private string normalized(string input) pure {
    string result;
    size_t outputLength, runStart;
    bool whitespace;
    size_t at;
    while (at < input.length) {
        auto start = at;
        auto ch = decode!(UseReplacementDchar.yes)(input, at);
        if (isWhite(ch)) {
            if (!whitespace && runStart < start) result ~= input[runStart .. start];
            whitespace = true;
            continue;
        }
        if (whitespace) {
            if (outputLength) {
                ++outputLength;
                if (outputLength <= maxMetadataValueBytes) result ~= " ";
            }
            whitespace = false;
            runStart = start;
        }
        auto width = ch <= 0x7f ? 1 : ch <= 0x7ff ? 2 : ch <= 0xffff ? 3 : 4;
        outputLength += width;
        if (outputLength > maxMetadataValueBytes) return null;
        if (ch == replacementDchar && input[start .. at] != "�") {
            if (runStart < start) result ~= input[runStart .. start];
            result ~= "�";
            runStart = at;
        }
    }
    if (!whitespace && runStart < input.length) result ~= input[runStart .. $];
    return result;
}

unittest {
    import std.array : replicate;

    assert(normalized("") is null);
    assert(normalized(" \t\r\n\f") is null);
    assert(normalized("  alpha \t β\n gamma  ") == "alpha β gamma");
    auto exact = replicate("a", maxMetadataValueBytes);
    assert(normalized(exact) == exact);
    assert(normalized(exact ~ "b") is null);
    auto spacedExact = replicate("a", maxMetadataValueBytes - 2) ~ " b";
    assert(normalized(spacedExact) == spacedExact);
    assert(normalized(replicate("a", maxMetadataValueBytes - 1) ~ " b") is null);
    auto utf8Exact = replicate("a", maxMetadataValueBytes - 2) ~ "é";
    assert(normalized(utf8Exact) == utf8Exact);
    auto malformed = cast(string) [cast(char) 0xff];
    assert(normalized(malformed) == "�");
    assert(normalized("a" ~ malformed ~ " b") == "a�b");
    assert(normalized(replicate("a", maxMetadataValueBytes - 3) ~ malformed) ==
        replicate("a", maxMetadataValueBytes - 3) ~ "�");
    assert(normalized(replicate("a", maxMetadataValueBytes - 2) ~ malformed) is null);
}

private string attribute(const ref HtmlNode node, string name) pure {
    foreach (a; node.attributes) if (a.name == name) return a.value;
    return null;
}

/// Concatenates every text-node descendant of `nodeIndex` (any depth).
/// `endOf` bounds the scan to the node's contiguous subtree in the flat
/// pre-order tree, preserving document order without visiting later nodes.
private string descendantText(const ref HtmlTree tree, size_t nodeIndex) pure {
    string result;
    const end = endOf(tree, nodeIndex);
    foreach (node; tree.nodes[nodeIndex + 1 .. end])
        if (node.kind == HtmlNodeKind.text) result ~= node.text;
    return result;
}

/// Direct (non-recursive) child text, for `<script>` bodies -- the same
/// helper shape `effects.topical_tags_extract_stage`'s own `directChildText`
/// already established.
private string directChildText(const ref HtmlTree tree, size_t nodeIndex) pure {
    string result;
    const end = endOf(tree, nodeIndex);
    foreach (node; tree.nodes[nodeIndex + 1 .. end])
        if (node.parentIndex == nodeIndex && node.kind == HtmlNodeKind.text)
            result ~= node.text;
    return result;
}

private bool isAsciiWhitespace(char c) pure {
    return c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f';
}

/// Real whitespace-tokenized `class` attribute matching: splits on ASCII
/// whitespace (the HTML spec's own definition of a "set of space-separated
/// tokens") and compares each token for exact equality, never a substring
/// check. A page with, e.g., `class="post-authorized-badge"` does NOT match
/// token `"author"` under this function -- a real false positive a naive
/// `indexOf` substring check was confirmed (during this ticket's own
/// investigation) to produce.
private bool hasClassToken(string classValue, string token) pure {
    size_t at;
    while (at < classValue.length) {
        while (at < classValue.length && isAsciiWhitespace(classValue[at])) ++at;
        auto start = at;
        while (at < classValue.length && !isAsciiWhitespace(classValue[at])) ++at;
        if (at > start && classValue[start .. at] == token) return true;
    }
    return false;
}

unittest {
    assert(hasClassToken("author", "author"));
    assert(hasClassToken("vcard author", "author"));
    assert(hasClassToken("  vcard   author  ", "author"));
    assert(hasClassToken("author\tvcard", "author"));
    assert(!hasClassToken("post-authorized-badge", "author"));
    assert(!hasClassToken("authors-list", "author"));
    assert(!hasClassToken("", "author"));
    assert(!hasClassToken("vcard", "author"));
}

// ---------------------------------------------------------------------------
// JSON-LD `Article`/`NewsArticle` `author` extraction. Owned locally (not
// imported from `effects.topical_tags_extract_stage`, which owns its own
// ld+json parsing for a different field per that stage's own scope note) --
// mirrors that module's established `@graph`/`@id` back-reference resolution
// approach (the Yoast SEO split-node pattern: a `Person` node with its own
// `@id` living alongside the `Article`/`NewsArticle` node in one `@graph`
// array, with the article's own `author` field being only `{"@id": "..."}`)
// for a different field (`author` instead of `keywords`/`about`).
// ---------------------------------------------------------------------------

// Explicit editorial article subtypes, not an unrestricted CreativeWork
// match. DiscussionForumPosting and other reply/comment objects are excluded.
private bool isEditorialArticleType(string name) pure {
    switch (name) {
        case "Article": case "NewsArticle": case "BlogPosting":
        case "LiveBlogPosting": case "TechArticle": case "ScholarlyArticle":
        case "ReportageNewsArticle": case "AnalysisNewsArticle":
        case "OpinionNewsArticle": case "ReviewNewsArticle":
        case "BackgroundNewsArticle": case "AskPublicNewsArticle":
            return true;
        default: return false;
    }
}

// JSON-LD short terms and explicit schema.org IRIs are equivalent here.
// Foreign or mixed-role type declarations are not editorial authority.
private string jsonSchemaType(string name) pure {
    foreach (prefix; ["https://schema.org/", "http://schema.org/"])
        if (name.length > prefix.length && name[0 .. prefix.length] == prefix)
            return name[prefix.length .. $];
    return name;
}

private enum ActorKind : ubyte { invalid, untyped, person, organization }

private ActorKind bylineTypeKind(string name) pure {
    // Some publishers spell the explicit actor type "person".
    switch (asciiMetadataKey(name)) {
        case "person": return ActorKind.person;
        case "organization": case "newsmediaorganization":
        case "corporation": case "governmentorganization":
        case "educationalorganization": case "ngo":
        case "researchorganization": case "onlinebusiness":
        case "consortium": case "fundingscheme":
        case "sportsorganization": case "workersunion":
        case "mediaorganization": case "librarysystem":
            return ActorKind.organization;
        default: return ActorKind.invalid;
    }
}

private ActorKind actorKind(JSONValue entry) pure {
    if (entry.type != JSONType.object) return ActorKind.invalid;
    auto type = "@type" in entry.object;
    if (type is null) return ActorKind.untyped;
    if (type.type == JSONType.string) return bylineTypeKind(jsonSchemaType(type.str));
    if (type.type != JSONType.array || !type.array.length) return ActorKind.invalid;
    ActorKind result = ActorKind.untyped;
    foreach (item; type.array) {
        if (item.type != JSONType.string) return ActorKind.invalid;
        auto kind = bylineTypeKind(jsonSchemaType(item.str));
        if (kind == ActorKind.invalid || (result != ActorKind.untyped && result != kind))
            return ActorKind.invalid;
        result = kind;
    }
    return result;
}

private bool validTypedObject(JSONValue entry, bool function(string) pure predicate,
        bool allowUntyped = false) pure {
    if (entry.type != JSONType.object) return false;
    auto typeField = "@type" in entry.object;
    if (typeField is null) return allowUntyped;
    if (typeField.type == JSONType.string)
        return predicate(jsonSchemaType(typeField.str));
    if (typeField.type != JSONType.array || !typeField.array.length) return false;
    foreach (item; typeField.array)
        if (item.type != JSONType.string || !predicate(jsonSchemaType(item.str))) return false;
    return true;
}

// Report is a normative Schema.org Article subtype for organizational
// publications, including civic/statistical reports. Keep the broader
// subtype authority experimental until independently validated.
private bool isGeneralizedEditorialType(string name) pure {
    return isEditorialArticleType(name) || name == "Report";
}

private bool isArticleAuthorType(JSONValue entry, bool reconcileSourceEvidence = false) pure {
    if (validTypedObject(entry, reconcileSourceEvidence ? &isGeneralizedEditorialType : &isEditorialArticleType)) return true;
    if (entry.type != JSONType.object) return false;
    auto types = "@type" in entry.object;
    if (types is null || types.type != JSONType.array) return false;
    bool editorial;
    foreach (item; types.array) {
        if (item.type != JSONType.string) return false;
        auto name = jsonSchemaType(item.str);
        if (isEditorialArticleType(name) || (reconcileSourceEvidence && name == "Report")) editorial = true;
        else if (name != "Thing" && name != "CreativeWork") return false;
    }
    return editorial;
}

private bool graphContainerType(string name) pure {
    return name == "WebPage";
}

// An explicitly declared actor identity URL/fragment is not its display
// name. Keep this distinction without guessing a name from slugs or links.
// JSON-LD local contexts establish vocabulary semantics. Do not fetch
// unknown remote contexts or interpret an explicitly remapped author/title
// term as Schema.org. Omitted contexts preserve the prior implicit-schema
// convention; this is a bounded authority guard, not an RDF expansion engine.
private bool schemaContextUri(string value, bool vocabulary = false) pure {
    foreach (origin; ["https://schema.org", "http://schema.org",
            "https://www.schema.org", "http://www.schema.org"]) {
        // A small historical publisher cohort uses the bare schema.org
        // origin as @vocab without the slash. Honor this exact lexical
        // schema declaration for compatibility; never treat an arbitrary
        // same-host path/query or foreign namespace as equivalent.
        if (value == origin || value == origin ~ "/") return true;
        if (!vocabulary && value == origin ~ "/docs/jsonldcontext.json") return true;
    }
    return false;
}

private bool metadataContextTerm(string key) pure {
    if (isGeneralizedEditorialType(key) || bylineTypeKind(key) != ActorKind.invalid ||
            graphContainerType(key)) return true;
    foreach (term; ["headline", "name", "author", "publisher", "datePublished",
            "dateModified", "mainEntityOfPage", "url", "inLanguage", "Thing", "CreativeWork"])
        if (key == term) return true;
    return false;
}

private bool compatibleSchemaContextValue(const ref JSONValue value, ref bool established) pure {
    if (value.type == JSONType.string) {
        if (!schemaContextUri(value.str)) return false;
        established = true;
        return true;
    }
    if (value.type != JSONType.object) return false;
    foreach (key, ref const declaration; value.object) {
        switch (key) {
            case "@base": case "@import": case "@propagate":
                // No alternate base, fetched context or nonpropagating
                // scope is interpreted by this deliberately small parser.
                return false;
            case "@vocab":
                if (declaration.type != JSONType.string ||
                        !schemaContextUri(declaration.str, true)) return false;
                established = true;
                continue;
            default: break;
        }
        if (!metadataContextTerm(key)) continue;
        if (declaration.type != JSONType.string) return false;
        bool compatible;
        foreach (prefix; ["https://schema.org/", "http://schema.org/",
                "https://www.schema.org/", "http://www.schema.org/"]) {
            if (declaration.str.length <= prefix.length || declaration.str[0 .. prefix.length] != prefix)
                continue;
            auto term = declaration.str[prefix.length .. $];
            compatible = term == key;
            if (bylineTypeKind(key) != ActorKind.invalid)
                compatible |= bylineTypeKind(term) == bylineTypeKind(key);
            break;
        }
        if (!compatible) return false;
    }
    return true;
}

private bool compatibleMetadataContext(const ref JSONValue entry, bool inheritedSchema = false) pure {
    if (entry.type != JSONType.object) return true;
    auto context = "@context" in entry.object;
    if (context is null) return true;
    bool established = inheritedSchema;
    if (context.type == JSONType.array) {
        if (!context.array.length) return false;
        foreach (ref const item; context.array)
            if (!compatibleSchemaContextValue(item, established)) return false;
    } else if (!compatibleSchemaContextValue(*context, established)) return false;
    return established;
}

private string personDisplayName(string input) pure {
    auto value = normalized(input);
    if (!value.length || value[0] == '/' || value[0] == '#') return null;
    foreach (prefix; ["https:", "http:", "ftp:", "ftps:", "file:", "mailto:", "tel:",
            "urn:", "doi:", "did:", "data:", "blob:", "ipfs:", "ipns:"])
        if (value.length >= prefix.length && asciiMetadataKey(value[0 .. prefix.length]) == prefix)
            return null;
    auto schemeEnd = value.indexOf("://");
    if (schemeEnd > 0) {
        bool uriScheme = true;
        foreach (i, c; value[0 .. schemeEnd])
            uriScheme &= ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
                (i > 0 && ((c >= '0' && c <= '9') || c == '+' || c == '-' || c == '.')));
        if (uriScheme) return null;
    }
    return value;
}

/// `@id` -> `name` for every object in `entries` that carries both a string
/// `@id` and a string `name` -- built once per ld+json document (which may
/// be a bare `{...}` object, an `@graph` array, or a top-level array of
/// nodes) and consulted when an `author` field is itself only `{"@id":
/// "..."}`, the Yoast-style split-node back-reference.
private struct ActorIdentity {
    string name;
    ActorKind kind = ActorKind.untyped;
    bool invalid;
}

private ActorIdentity[string] ldJsonIdMap(JSONValue[] entries) pure {
    ActorIdentity[string] map;
    foreach (entry; entries) {
        if (entry.type != JSONType.object) continue;
        auto idField = "@id" in entry.object;
        auto nameField = "name" in entry.object;
        if (idField is null || idField.type != JSONType.string || !idField.str.length)
            continue;
        auto kind = actorKind(entry);
        // Bare references do not contradict a definition. Explicit actor
        // kinds and names must remain consistent across repeated IDs.
        if (nameField is null && kind == ActorKind.untyped) continue;
        string name;
        if (nameField !is null && nameField.type == JSONType.string)
            name = personDisplayName(nameField.str);
        bool invalid = kind == ActorKind.invalid || (nameField !is null && !name.length);
        auto existing = idField.str in map;
        if (existing is null) {
            map[idField.str] = ActorIdentity(name, kind, invalid);
            continue;
        }
        if (invalid || (existing.kind != ActorKind.untyped && kind != ActorKind.untyped &&
                existing.kind != kind) || (name.length && existing.name.length && name != existing.name))
            existing.invalid = true;
        if (!existing.name.length) existing.name = name;
        if (existing.kind == ActorKind.untyped) existing.kind = kind;
    }
    return map;
}

/// Resolve only unambiguous actor display evidence; an identity alone is
/// never a name, even if other typed information is available.
private string resolvePersonName(JSONValue entry, const ActorIdentity[string] idMap,
        bool reconcileSourceEvidence = false) pure {
    if (reconcileSourceEvidence && !compatibleMetadataContext(entry, true)) return null;
    if (entry.type == JSONType.string) return personDisplayName(entry.str);
    auto kind = actorKind(entry);
    if (kind == ActorKind.invalid) return null;
    auto nameField = "name" in entry.object;
    string name;
    if (nameField !is null) {
        if (nameField.type != JSONType.string || !(name = personDisplayName(nameField.str)).length)
            return null;
    }
    auto idField = "@id" in entry.object;
    if (idField !is null && idField.type == JSONType.string) {
        auto resolved = idField.str in idMap;
        if (resolved !is null) {
            if (resolved.invalid || (kind != ActorKind.untyped && resolved.kind != ActorKind.untyped &&
                    kind != resolved.kind) || (name.length && resolved.name.length && name != resolved.name))
                return null;
            if (resolved.name.length) return resolved.name;
        }
    }
    return name;
}

/// Resolves an `author` field's full value -- a plain string, a single
/// `Person`-shaped object, or an array of either -- to one display string.
/// Multiple resolved names (a genuine multi-byline array) are joined with
/// `"; "`, matching trafilatura's own `tests/eval_authors.py` multi-author
/// join convention that this ticket's own held-out scoring already mirrors
/// (see `experiments/metadata/fetch_held_out.sh`'s driver), so a correctly
/// extracted multi-author byline can still exact-match that convention's
/// gold value.
private string ldJsonAuthorValue(JSONValue authorField, const ActorIdentity[string] idMap,
        bool reconcileSourceEvidence = false) pure {
    if (authorField.type == JSONType.array) {
        string[] names;
        foreach (entry; authorField.array) {
            auto name = resolvePersonName(entry, idMap, reconcileSourceEvidence);
            if (!name.length) return null;
            names ~= name;
        }
        return names.length ? names.join("; ") : null;
    }
    return resolvePersonName(authorField, idMap, reconcileSourceEvidence);
}

/// `twitter:site` is conventionally a "@handle", not a display name (e.g.
/// `@nytimes`); the leading `@`, if present, is stripped before the value is
/// considered as site-name evidence at all, matching trafilatura==2.2.0's
/// own `metadata.sitename.lstrip("@")` normalization.
private string stripLeadingAt(string value) pure {
    return value.length && value[0] == '@' ? value[1 .. $] : value;
}

private bool validDate(string value) pure {
    if (value.length < 10 || (value.length != 10 &&
        (value.length < 20 || value[10] != 'T')) ||
        value[4] != '-' || value[7] != '-') return false;
    foreach (i; [0, 1, 2, 3, 5, 6, 8, 9])
        if (value[i] < '0' || value[i] > '9') return false;
    auto year = to!int(value[0 .. 4]);
    auto month = to!int(value[5 .. 7]);
    auto day = to!int(value[8 .. 10]);
    if (year == 0 || month < 1 || month > 12) return false;
    int[] days = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
    if (month == 2 && year % 4 == 0 && (year % 100 != 0 || year % 400 == 0))
        days[1] = 29;
    if (day < 1 || day > days[month - 1]) return false;
    if (value.length > 10) {
        foreach (i; [11, 12, 14, 15, 17, 18])
            if (value[i] < '0' || value[i] > '9') return false;
        if (value[13] != ':' || value[16] != ':' ||
            to!int(value[11 .. 13]) > 23 || to!int(value[14 .. 16]) > 59 ||
            to!int(value[17 .. 19]) > 59) return false;
        size_t zone = 19;
        // ISO-style timestamps can include fractional seconds. The field
        // stores a calendar date, so validate but do not convert the fraction.
        if (value[zone] == '.') {
            auto start = ++zone;
            while (zone < value.length && value[zone] >= '0' && value[zone] <= '9')
                ++zone;
            if (zone == start || zone == value.length) return false;
        }
        if (value.length == zone + 1) return value[zone] == 'Z';
        if (value[zone] != '+' && value[zone] != '-') return false;
        // Accept both explicit HH:MM and compact HHMM offsets.
        auto remaining = value.length - zone;
        if (remaining != 5 && remaining != 6) return false;
        auto minute = zone + 3;
        if (remaining == 6 && value[minute++] != ':') return false;
        foreach (i; [zone + 1, zone + 2, minute, minute + 1])
            if (value[i] < '0' || value[i] > '9') return false;
        return to!int(value[zone + 1 .. zone + 3]) <= 23 &&
            to!int(value[minute .. minute + 2]) <= 59;
    }
    return true;
}

// Calendar date of an explicitly named publication timestamp. Local
// date-times do not identify an instant; only the written date is retained.
// Generic date evidence and modification date keep the stricter validator.
private bool validLocalPublicationDate(string value) pure {
    if (value.length < 16 || !validDate(value[0 .. 10]) ||
        (value[10] != 'T' && value[10] != ' ') || value[13] != ':')
        return false;
    foreach (i; [11, 12, 14, 15])
        if (value[i] < '0' || value[i] > '9') return false;
    if (to!int(value[11 .. 13]) > 23 || to!int(value[14 .. 16]) > 59)
        return false;
    if (value.length == 16) return true;
    if (value.length < 19 || value[16] != ':') return false;
    foreach (i; [17, 18])
        if (value[i] < '0' || value[i] > '9') return false;
    if (to!int(value[17 .. 19]) > 59) return false;
    if (value.length == 19) return true;
    if (value[19] != '.' || value.length == 20) return false;
    foreach (c; value[20 .. $])
        if (c < '0' || c > '9') return false;
    return true;
}

private bool validUrl(string value) pure {
    size_t start;
    if (value.length > 8 && value[0 .. 8] == "https://") start = 8;
    else if (value.length > 7 && value[0 .. 7] == "http://") start = 7;
    else return false;
    size_t end = start;
    while (end < value.length && value[end] != '/' && value[end] != '?' && value[end] != '#') ++end;
    if (end == start) return false;
    auto authority = value[start .. end];
    if (authority.indexOf('@') >= 0) return false;
    // IP-literal validation is deliberately out of scope for this slice.
    if (authority.indexOf('[') >= 0 || authority.indexOf(']') >= 0) return false;
    auto colon = authority.indexOf(':');
    auto host = colon < 0 ? authority : authority[0 .. colon];
    auto port = colon < 0 ? "" : authority[colon + 1 .. $];
    foreach (c; host) if (!((c >= '0' && c <= '9') ||
        (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
        c == '.' || c == '-')) return false;
    if (!host.length) return false;
    if (authority[$ - 1] == ':') return false;
    if (port.length) {
        if (port.length > 5) return false;
        foreach (c; port) if (c < '0' || c > '9') return false;
        auto number = to!int(port);
        if (number < 1 || number > 65535) return false;
    }
    foreach (c; value) if (cast(ubyte)c <= 0x20 || c == '\\' || c == '"') return false;
    return true;
}

private bool validUrlEscapes(string value) pure {
    import std.ascii : isHexDigit;
    for (size_t i = 0; i < value.length; ++i) {
        if (value[i] != '%') continue;
        if (value.length - i < 3 || !isHexDigit(value[i + 1]) || !isHexDigit(value[i + 2]))
            return false;
        i += 2;
    }
    return true;
}

// The trusted source record is context for resolving an explicit relative
// link, never itself a canonical URL candidate. Restrict this pure path to
// same-origin root-relative references; do not infer base directories.
private string urlOrigin(string url) pure {
    if (url.length > maxMetadataValueBytes || !validUrl(url) || !validUrlEscapes(url)) return null;
    auto begin = url[4] == 's' ? 8 : 7;
    size_t end = begin;
    while (end < url.length && url[end] != '/' && url[end] != '?' && url[end] != '#') ++end;
    auto authority = url[begin .. end];
    auto colon = authority.indexOf(':');
    auto host = colon < 0 ? authority : authority[0 .. colon];
    if (host.length > 253) return null;
    bool allNumeric = true;
    size_t labels;
    bool ipv4Valid = true;
    size_t start;
    for (size_t i = 0; i <= host.length; ++i) {
        if (i != host.length && host[i] != '.') continue;
        auto label = host[start .. i];
        if (!label.length || label.length > 63 || label[0] == '-' || label[$ - 1] == '-')
            return null;
        bool numeric = true;
        foreach (c; label) numeric &= c >= '0' && c <= '9';
        allNumeric &= numeric;
        // A terminal hexadecimal or numeric label can trigger WHATWG
        // noncanonical IPv4 interpretation; reject rather than reinterpret.
        if (i == host.length && ((numeric && !allNumeric) ||
                (label.length >= 2 && label[0] == '0' && (label[1] == 'x' || label[1] == 'X'))))
            return null;
        if (numeric && (label.length > 3 || (label.length > 1 && label[0] == '0') ||
                to!int(label) > 255)) ipv4Valid = false;
        ++labels;
        start = i + 1;
    }
    // Do not reinterpret a noncanonical numeric hostname as an IPv4 address.
    if (allNumeric && (labels != 4 || !ipv4Valid)) return null;
    return url[0 .. end];
}

private bool cleanRootPath(string href) pure {
    if (!href.length || href[0] != '/' || (href.length > 1 && href[1] == '/') ||
            href.indexOf('#') >= 0) return false;
    auto question = href.indexOf('?');
    auto path = question < 0 ? href : href[0 .. question];
    size_t start = 1;
    for (size_t i = 1; i <= path.length; ++i) {
        if (i != path.length && path[i] != '/') continue;
        auto segment = path[start .. i];
        if (segment == "." || segment == ".." || segment.indexOf("%2e") >= 0 ||
                segment.indexOf("%2E") >= 0) return false;
        start = i + 1;
    }
    return true;
}

private string resolveRootCanonical(string href, string origin,
        bool baseTrusted) pure {
    if (!origin.length || !baseTrusted || href.length > maxMetadataValueBytes - origin.length ||
            !cleanRootPath(href)) return null;
    auto url = origin ~ href;
    return validUrl(url) && validUrlEscapes(url) ? url : null;
}

private string mainEntityPageUrl(JSONValue entry, bool reconcileSourceEvidence = false) pure {
    if (reconcileSourceEvidence && !compatibleMetadataContext(entry, true)) return null;
    if (entry.type == JSONType.string) return entry.str;
    if (!validTypedObject(entry, &graphContainerType, true)) return null;
    auto id = "@id" in entry.object;
    auto url = "url" in entry.object;
    if (id !is null && id.type != JSONType.string) return null;
    if (url !is null && url.type != JSONType.string) return null;
    if (id !is null && url !is null && id.str != url.str) return null;
    return id !is null ? id.str : (url !is null ? url.str : null);
}

// Explicit mainEntityOfPage may identify the captured document, not an
// unrelated article or remote entity. Require the exact source locator or
// its literal query/fragment-free document path; do not guess aliases.
private bool sourceDocumentUrl(string candidate, string source, string origin) pure {
    if (!candidate.length || !origin.length || urlOrigin(candidate) != origin ||
            candidate.indexOf('#') >= 0) return false;
    if (candidate == source) return true;
    size_t end;
    while (end < source.length && source[end] != '?' && source[end] != '#') ++end;
    return candidate == source[0 .. end];
}

// A typed article with an explicit, different document locator is not
// metadata authority for the captured source. A unique same-origin canonical
// link is an independent explicit alias, never an inferred URL. Missing
// locators leave the existing typed-entry evidence intact.
private string explicitCanonicalAlias(const ref MetadataField field, string origin) pure {
    string canonical;
    foreach (ref const candidate; field.candidates) {
        if (candidate.rule != "link:canonical" && candidate.rule != "link:canonical:source-origin")
            continue;
        if (!origin.length || urlOrigin(candidate.value) != origin || candidate.value.indexOf("#") >= 0) return null;
        if (canonical.length && canonical != candidate.value) return null;
        canonical = candidate.value;
    }
    return field.invalidEvidence || field.overflow ? null : canonical;
}

private string resolveStructuredLocator(string raw, string origin, bool baseTrusted) pure {
    auto rooted = resolveRootCanonical(raw, origin, baseTrusted);
    return rooted.length ? rooted : (urlOrigin(raw) == origin ? raw : null);
}

// mainEntityOfPage denotes the document on which this article is
// represented; Article.url names the work itself and can point to a
// different exposed representation. Prefer the former role when present.
// A fragment-bearing document identity is corroboration only: never
// publish that inferred fragment-free URL as a canonical candidate.
private bool corroboratedArticleLocator(const ref JSONValue entry, string source, string origin,
        bool baseTrusted, string canonicalAlias, out string identified) pure {
    if (!origin.length) return false;
    auto field = "mainEntityOfPage" in entry.object;
    const bool pageRole = field !is null;
    if (field is null) field = "url" in entry.object;
    if (field is null) return false;
    auto raw = pageRole ? mainEntityPageUrl(*field, true) :
        (field.type == JSONType.string ? field.str : null);
    auto fragment = raw.indexOf("#");
    auto documentPart = fragment >= 0 && pageRole ? raw[0 .. fragment] : raw;
    auto url = resolveStructuredLocator(documentPart, origin, baseTrusted);
    if (!sourceDocumentUrl(url, source, origin) && !(url.length && url == canonicalAlias))
        return false;
    if (fragment < 0) identified = url;
    return true;
}

// A conservative BCP47 syntax validator for declared language tags. No
// translation of natural-language names or guessing from locale/publisher.
private string declaredLanguageTag(string raw) pure {
    auto value = asciiMetadataKey(normalized(raw));
    if (!value.length || value.length > 128) return null;
    import std.string : split;
    bool letters(string s) pure {
        if (!s.length) return false;
        foreach (c; s) if (c < 'a' || c > 'z') return false;
        return true;
    }
    bool digits(string s) pure {
        if (!s.length) return false;
        foreach (c; s) if (c < '0' || c > '9') return false;
        return true;
    }
    bool alnum(string s) pure {
        if (!s.length || s.length > 8) return false;
        foreach (c; s) if (!((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9'))) return false;
        return true;
    }
    // Normalize common POSIX/underscore BCP 47 primary[-script][-region] forms
    // (e.g. de_DE -> de-de, zh_Hant_TW -> zh-hant-tw) while rejecting mixed
    // separators, empty subtags, extensions, or private-use underscore tags.
    if (value.indexOf('_') >= 0) {
        if (value.indexOf('-') >= 0) return null;
        auto uparts = value.split("_");
        if (uparts.length < 2 || uparts.length > 3) return null;
        if (uparts[0].length < 2 || uparts[0].length > 3 || !letters(uparts[0])) return null;
        size_t ui = 1;
        if (ui < uparts.length && uparts[ui].length == 4 && letters(uparts[ui])) ++ui;
        if (ui < uparts.length && ((uparts[ui].length == 2 && letters(uparts[ui])) ||
                (uparts[ui].length == 3 && digits(uparts[ui])))) ++ui;
        return ui == uparts.length ? uparts.join("-") : null;
    }
    auto parts = value.split("-");
    if (!parts.length) return null;
    if (parts[0] == "x") {
        if (parts.length == 1) return null;
        foreach (p; parts[1 .. $]) if (!alnum(p)) return null;
        return value;
    }
    if (parts[0].length < 2 || parts[0].length > 3 || !letters(parts[0])) return null;
    size_t i = 1;
    foreach (_; 0 .. 3) {
        if (i >= parts.length || parts[i].length != 3 || !letters(parts[i])) break;
        ++i;
    }
    if (i < parts.length && parts[i].length == 4 && letters(parts[i])) ++i;
    if (i < parts.length && ((parts[i].length == 2 && letters(parts[i])) ||
            (parts[i].length == 3 && digits(parts[i])))) ++i;
    bool[string] variants;
    while (i < parts.length && alnum(parts[i]) && (parts[i].length >= 5 ||
            (parts[i].length == 4 && parts[i][0] >= '0' && parts[i][0] <= '9'))) {
        if (parts[i] in variants) return null;
        variants[parts[i++]] = true;
    }
    bool[string] extensions;
    while (i < parts.length && parts[i].length == 1 && alnum(parts[i]) && parts[i] != "x") {
        if (parts[i] in extensions) return null;
        extensions[parts[i++]] = true;
        auto start = i;
        while (i < parts.length && parts[i].length >= 2 && alnum(parts[i])) ++i;
        if (i == start) return null;
    }
    if (i < parts.length && parts[i] == "x") {
        if (++i == parts.length) return null;
        while (i < parts.length && alnum(parts[i])) ++i;
    }
    return i == parts.length ? value : null;
}

private void offer(ref MetadataField field, string raw, string rule,
    size_t node, int priority, bool isDate = false, bool isUrl = false,
    bool allowLocalPublicationDate = false) pure {
    auto value = normalized(raw);
    if (value.length == 0 || (isDate && !validDate(value) &&
        !(allowLocalPublicationDate && validLocalPublicationDate(value))) ||
        (isUrl && !validUrl(value))) {
        if (raw.length) field.invalidEvidence = true;
        return;
    }
    if (isDate) value = value[0 .. 10];
    if (field.candidates.length < maxMetadataCandidates)
        field.candidates ~= MetadataCandidate(value, rule, node, priority);
    else {
        field.overflow = true;
        if (priority < field.strongestDroppedPriority) field.strongestDroppedPriority = priority;
    }
}

private void offerAuthor(ref MetadataField field, string raw, string rule,
        size_t node, int priority) pure {
    auto name = personDisplayName(raw);
    if (!name.length) {
        if (raw.length) field.invalidEvidence = true;
        return;
    }
    offer(field, name, rule, node, priority);
}

private void offerDeclaredLanguage(ref MetadataField field, string raw, string rule,
        size_t node) pure {
    auto value = declaredLanguageTag(raw);
    if (!value.length) {
        if (raw.length) field.invalidEvidence = true;
        return;
    }
    offer(field, value, rule, node, 0);
}

private void decide(ref MetadataField field, bool preserveHigherEvidence = false) pure {
    if (!field.candidates.length) {
        field.status = field.invalidEvidence ? "invalid" : "absent";
        return;
    }
    int best = int.max;
    foreach (candidate; field.candidates) if (candidate.priority < best) best = candidate.priority;
    if (field.overflow && (!preserveHigherEvidence || field.strongestDroppedPriority <= best)) {
        field.status = "overflow";
        return;
    }
    string winner;
    bool tie;
    foreach (candidate; field.candidates) if (candidate.priority == best) {
        if (winner.length == 0) winner = candidate.value;
        else if (winner != candidate.value) tie = true;
    }
    // Selected from a complete stronger tier, but the omitted weaker
    // evidence can still disagree; never claim complete agreement.
    field.conflict = tie || field.overflow;
    foreach (candidate; field.candidates) if (candidate.value != winner) field.conflict = true;
    if (tie) { field.status = "ambiguous"; return; }
    field.status = "selected";
    foreach (candidate; field.candidates) if (candidate.priority == best) {
        field.value = candidate.value;
        field.rule = candidate.rule;
        field.node = candidate.node;
        break;
    }
}

// Excess low-priority byline markup must not suppress a completely
// observed explicit direct-head author declaration. Restrict this recovery
// to the highest existing author tier; preserve overflow and conflict.
// Do not restore a weaker tier, a malformed/mixed-role author tag, or an
// author whose equally strong evidence was omitted.
private bool completeHeadAuthorTier(const ref MetadataField field, const ref HtmlTree tree,
        size_t head) pure {
    if (!field.overflow || field.strongestDroppedPriority <= 0 || head == size_t.max)
        return false;
    string winner;
    foreach (ref const candidate; field.candidates) {
        if (candidate.priority != 0) continue;
        if (candidate.rule != "author" || candidate.node >= tree.nodes.length ||
                tree.nodes[candidate.node].parentIndex != head) return false;
        if (winner.length && candidate.value != winner) return false;
        winner = candidate.value;
    }
    if (!winner.length) return false;
    foreach (ref const node; tree.nodes[head + 1 .. endOf(tree, head)]) {
        if (node.kind != HtmlNodeKind.element || node.name != "meta" ||
                asciiMetadataKey(normalized(attribute(node, "name"))) != "author") continue;
        if (node.parentIndex != head || attribute(node, "http-equiv").length) return false;
        auto property = asciiMetadataKey(normalized(attribute(node, "property")));
        auto itemprop = asciiMetadataKey(normalized(attribute(node, "itemprop")));
        if ((attribute(node, "property").length && property != "author" && property != "article:author") ||
                (attribute(node, "itemprop").length && itemprop != "author")) return false;
        if (personDisplayName(attribute(node, "content")) != winner) return false;
    }
    return true;
}

// Reconcile an already selected, unambiguous title against the sole
// heading and independently selected site name. No inferred text: the
// replacement must be an exact observed heading and the entire suffix
// must match publisher-supplied site metadata.
private void reconcileSiteTitle(ref HtmlMetadata result, const ref HtmlTree tree) pure {
    if (result.title.status != "selected" || result.siteName.status != "selected" ||
        result.siteName.conflict || result.title.candidates.length == maxMetadataCandidates)
        return;
    size_t headingNode = size_t.max;
    foreach (i, node; tree.nodes) {
        if (node.kind != HtmlNodeKind.element || node.name != "h1" ||
                foreignMetadataContext(tree, i, false)) continue;
        if (headingNode != size_t.max) return;
        headingNode = i;
    }
    if (headingNode == size_t.max) return;
    auto heading = normalized(ownedAuthorText(tree, headingNode));
    if (!heading.length) return;
    foreach (separator; [" | ", " - ", " – ", " — ", ": ", " » ", " :: ", " • "]) {
        if (result.title.value != heading ~ separator ~ result.siteName.value) continue;
        offer(result.title, heading, "h1:site-title-confirmed", headingNode, -1);
        decide(result.title);
        return;
    }
}

// The document title and a unique visible editorial H1 are separately
// supplied document-level text. When both say exactly the same thing, a
// decorated OpenGraph headline may not replace them just because its
// transport priority is higher. Preserve the competing candidate and its
// conflict flag; do not create a heading-derived title without corroboration.
// A heading or self-link may appear in inert template/control content,
// native hidden regions, inaccessible reader/foreign scopes, or CSS hidden
// markup. Use literal visibility declarations only; no CSS cascade engine.
private bool titleWitnessNode(const ref HtmlNode node) pure {
    if (node.kind != HtmlNodeKind.element) return true;
    if (foreignMetadataNode(node, false) || hiddenTag(node.name)) return false;
    switch (node.name) {
        case "nav": case "footer": case "aside": case "form": case "menu":
        case "dialog": case "summary": case "select": case "option":
        case "button": case "input": case "textarea": case "label":
        case "iframe": case "object": case "canvas": case "svg": case "noscript":
        case "audio": case "video": return false;
        default: break;
    }
    bool open;
    foreach (ref const a; node.attributes) {
        if (a.name == "open") open = true;
        if (a.name == "hidden" || a.name == "inert" ||
                (a.name == "aria-hidden" && asciiMetadataKey(normalized(a.value)) == "true"))
            return false;
    }
    if (node.name == "details" && !open) return false;
    foreach (role; ["dialog", "alertdialog", "menu", "navigation", "button",
            "tab", "tooltip", "complementary", "listbox", "option"])
        if (foldedToken(attribute(node, "role"), role)) return false;
    import std.string : split;
    foreach (declaration; attribute(node, "style").split(";")) {
        auto colon = declaration.indexOf(":");
        if (colon <= 0) continue;
        auto property = asciiMetadataKey(normalized(declaration[0 .. colon]));
        auto value = asciiMetadataKey(normalized(declaration[colon + 1 .. $]));
        auto bang = value.indexOf("!");
        if (bang >= 0 && normalized(value[bang + 1 .. $]) == "important")
            value = normalized(value[0 .. bang]);
        if ((property == "display" && value == "none") ||
                (property == "visibility" && (value == "hidden" || value == "collapse")) ||
                (property == "content-visibility" && value == "hidden"))
            return false;
    }
    return true;
}

private bool headingContext(const ref HtmlTree tree, size_t index) pure {
    bool header, primary;
    for (auto p = index; p != size_t.max; p = tree.nodes[p].parentIndex) {
        const ref node = tree.nodes[p];
        if (!titleWitnessNode(node)) return false;
        header |= node.name == "header";
        primary |= node.name == "main" || node.name == "article" ||
            foldedToken(attribute(node, "role"), "main");
    }
    return !header || primary; // global masthead is not editorial authority
}

private bool eligibleWitnessSubtree(const ref HtmlTree tree, size_t index) pure {
    if (!headingContext(tree, index)) return false;
    foreach (ref const node; tree.nodes[index + 1 .. endOf(tree, index)])
        if (!titleWitnessNode(node)) return false;
    return true;
}

private bool primaryHeadlineLandmark(const ref HtmlTree tree, size_t index) pure {
    for (auto p = index; p != size_t.max; p = tree.nodes[p].parentIndex) {
        const ref node = tree.nodes[p];
        if (node.name == "main" || node.name == "article" ||
                foldedToken(attribute(node, "role"), "main")) return true;
    }
    return false;
}

// A new title corroborator must not derive authority from a tag that
// simultaneously declares a conflicting semantic role.
private bool titleRoleCompatible(const ref HtmlNode node) pure {
    if (attribute(node, "http-equiv").length) return false;
    foreach (attr; ["name", "property", "itemprop"]) {
        auto raw = attribute(node, attr);
        if (!raw.length) continue;
        auto key = asciiMetadataKey(normalized(raw));
        if (key != "title" && key != "headline" && key != "og:title" && key != "twitter:title")
            return false;
    }
    return true;
}

private bool explicitHeadTitleWitness(const ref HtmlTree tree, size_t head, size_t index) pure {
    if (head == size_t.max || index >= tree.nodes.length) return false;
    const ref node = tree.nodes[index];
    return node.parentIndex == head && titleRoleCompatible(node) &&
        (node.name == "title" || node.name == "meta");
}

// Some publisher integrations use name=og:title rather than property=
// og:title; Twitter Cards uses name=twitter:title. Retain explicit title
// declarations only when they jointly corroborate one visible primary H1.
// A conflicting alias is never silently resolved by source order.
private string explicitSocialTitleAlias(const ref HtmlTree tree, size_t head) pure {
    if (head == size_t.max) return null;
    string title;
    foreach (ref const node; tree.nodes[head + 1 .. endOf(tree, head)]) {
        if (node.kind != HtmlNodeKind.element || node.name != "meta" || node.parentIndex != head)
            continue;
        auto name = asciiMetadataKey(normalized(attribute(node, "name")));
        if (name != "og:title" && name != "twitter:title") continue;
        if (!titleRoleCompatible(node)) return null;
        auto property = asciiMetadataKey(normalized(attribute(node, "property")));
        if (property.length && property != name) return null;
        auto content = normalized(attribute(node, "content"));
        if (!content.length || (title.length && title != content)) return null;
        title = content;
    }
    return title;
}

private bool explicitDescriptionWitness(const ref HtmlTree tree, size_t head,
        const ref MetadataField field) pure {
    if (field.status != "selected" || field.conflict || field.node >= tree.nodes.length) return false;
    const ref node = tree.nodes[field.node];
    if (head == size_t.max || node.parentIndex != head || attribute(node, "http-equiv").length)
        return false;
    foreach (attr; ["name", "property", "itemprop"]) {
        auto raw = attribute(node, attr);
        if (!raw.length) continue;
        auto key = asciiMetadataKey(normalized(raw));
        if (key != "description" && key != "og:description" && key != "twitter:description")
            return false;
    }
    return true;
}

private void reconcileDocumentTitle(ref HtmlMetadata result, const ref HtmlTree tree,
        size_t head, string trustedSource, string origin, bool baseTrusted) pure {
    const selected = result.title.status == "selected";
    if ((selected && ((result.title.rule != "og:title" && result.title.rule != "title") ||
                !explicitHeadTitleWitness(tree, head, result.title.node))) ||
            (!selected && result.title.status != "absent" && result.title.status != "ambiguous") ||
            result.title.candidates.length == maxMetadataCandidates)
        return;
    size_t headingNode = size_t.max;
    foreach (i, ref const node; tree.nodes) {
        if (node.kind != HtmlNodeKind.element || node.name != "h1" || !headingContext(tree, i))
            continue;
        if (headingNode != size_t.max) return;
        headingNode = i;
    }
    if (headingNode == size_t.max) return;
    // A hidden or foreign descendant does not provide editorial headline
    // authority through the parent heading.
    if (!eligibleWitnessSubtree(tree, headingNode)) return;
    auto heading = normalized(ownedAuthorText(tree, headingNode));
    if (!heading.length || heading == result.title.value) return;
    const primary = primaryHeadlineLandmark(tree, headingNode);
    auto socialAlias = primary ? explicitSocialTitleAlias(tree, head) : null;
    if (!selected) {
        if (result.title.status == "absent" && primary && socialAlias == heading) {
            offer(result.title, heading, "h1:explicit-social-title-confirmed", headingNode, -1);
            decide(result.title);
        } else if (result.title.status == "ambiguous" && primary) {
            int best = int.max;
            foreach (ref const candidate; result.title.candidates)
                if (candidate.priority < best) best = candidate.priority;
            bool matching;
            foreach (ref const candidate; result.title.candidates) {
                if (candidate.priority != best) continue;
                if ((candidate.rule != "title" && candidate.rule != "og:title") ||
                        !explicitHeadTitleWitness(tree, head, candidate.node)) return;
                matching |= candidate.value == heading;
            }
            if (matching) {
                offer(result.title, heading, "h1:ambiguous-title-confirmed", headingNode, -1);
                decide(result.title);
            }
        }
        return;
    }
    string headTitle;
    bool headTitlesAgree = true;
    foreach (ref const candidate; result.title.candidates) {
        if (candidate.rule != "title") continue;
        if (!explicitHeadTitleWitness(tree, head, candidate.node)) {
            headTitlesAgree = false;
            continue;
        }
        if (headTitle.length && candidate.value != headTitle) headTitlesAgree = false;
        headTitle = candidate.value;
    }
    bool corroborated = result.title.rule == "og:title" && headTitlesAgree && headTitle == heading;
    string rule = "h1:document-title-confirmed";
    if (!corroborated && primary && socialAlias == heading) {
        corroborated = true;
        rule = "h1:explicit-social-title-confirmed";
    }
    if (!corroborated && origin.length && baseTrusted) {
        // A literal same-document link explicitly names the captured
        // document, even when the browser title has breadcrumbs/branding.
        // Do not treat a link to a related story as title authority.
        foreach (i, ref const node; tree.nodes) {
            if (node.kind != HtmlNodeKind.element || node.name != "a") continue;
            auto href = attribute(node, "href");
            auto url = resolveRootCanonical(href, origin, baseTrusted);
            if (!url.length) url = href;
            if (!sourceDocumentUrl(url, trustedSource, origin)) continue;
            // Link and heading must be disjoint source text witnesses, not
            // two views of the same DOM subtree.
            if ((i <= headingNode && headingNode < endOf(tree, i)) ||
                    (headingNode <= i && i < endOf(tree, headingNode))) continue;
            if (eligibleWitnessSubtree(tree, i) && normalized(ownedAuthorText(tree, i)) == heading) {
                corroborated = true;
                rule = "h1:self-link-title-confirmed";
                break;
            }
        }
    }
    if (!corroborated && explicitDescriptionWitness(tree, head, result.description) &&
            result.description.value == heading) {
        // An explicit primary-content landmark and duplicated literal head
        // description establish a second source witness for the H1. Limit
        // this rule to a heading-prefix browser/social title with a
        // conventional branding delimiter; other title text may be editorial.
        if (primary && result.title.value.length > heading.length) {
            foreach (separator; [" | ", " - ", " – ", " — ", " » ", " :: ", " • "]) {
                auto prefix = heading ~ separator;
                if (result.title.value.length > prefix.length &&
                        result.title.value[0 .. prefix.length] == prefix) {
                    corroborated = true;
                    rule = "h1:primary-description-confirmed";
                    break;
                }
            }
        }
    }
    if (!corroborated) return;
    auto at = result.title.value.indexOf(heading);
    if (at < 0) return;
    // Require complete whitespace-delimited heading text, not a word
    // substring or unrelated social title. Never strip arbitrary suffixes.
    auto end = cast(size_t) at + heading.length;
    if ((at > 0 && result.title.value[at - 1] != ' ') ||
            (end < result.title.value.length && result.title.value[end] != ' '))
        return;
    offer(result.title, heading, rule, headingNode, -1);
    decide(result.title);
}

// A visible H1 carrying the headline property of the unique primary
// typed Article is not a guessed title. Recover its exact declared value
// when the head title only decorates it, or when no document title was
// supplied. Never borrow a related article, reader scope or foreign itemid.
private void reconcileOwnedMicrodataHeadline(ref HtmlMetadata result, const ref HtmlTree tree,
        size_t head, string source, string origin, bool baseTrusted, string canonicalAlias) pure {
    const selected = result.title.status == "selected";
    if ((selected && ((result.title.rule != "og:title" && result.title.rule != "title") ||
                      !explicitHeadTitleWitness(tree, head, result.title.node))) ||
            (!selected && result.title.status != "absent") ||
            result.title.candidates.length == maxMetadataCandidates)
        return;
    size_t headingNode = size_t.max;
    foreach (i, ref const node; tree.nodes) {
        if (node.kind != HtmlNodeKind.element || node.name != "h1" || !headingContext(tree, i)) continue;
        if (headingNode != size_t.max) return;
        headingNode = i;
    }
    if (headingNode == size_t.max || hasItemScope(tree.nodes[headingNode]) ||
            !titleRoleCompatible(tree.nodes[headingNode]) ||
            !eligibleWitnessSubtree(tree, headingNode) || !primaryHeadlineLandmark(tree, headingNode))
        return;
    const owner = nearestItemScope(tree, headingNode);
    if (owner == size_t.max || !isEditorialArticleType(schemaItemType(tree.nodes[owner])) ||
            !headingContext(tree, owner) || !primaryHeadlineLandmark(tree, owner))
        return;
    // Primary article ownership must be unique; no source-order choice.
    foreach (i, ref const node; tree.nodes) {
        if (i == owner || node.kind != HtmlNodeKind.element || !hasItemScope(node) ||
                !isEditorialArticleType(schemaItemType(node))) continue;
        if (headingContext(tree, i) && primaryHeadlineLandmark(tree, i)) return;
    }
    const ref item = tree.nodes[owner];
    auto itemRole = attribute(item, "itemprop");
    if (itemRole.length && itemRole != "mainEntity" && itemRole != "mainEntityOfPage") return;
    auto identity = attribute(item, "itemid");
    if (identity.length) {
        if (!origin.length || !baseTrusted) return;
        auto fragment = identity.indexOf("#");
        auto documentPart = fragment >= 0 ? identity[0 .. fragment] : identity;
        auto url = resolveStructuredLocator(documentPart, origin, baseTrusted);
        if (!sourceDocumentUrl(url, source, origin) && !(url.length && url == canonicalAlias)) return;
    }
    auto heading = normalized(ownedAuthorText(tree, headingNode));
    if (!heading.length || (selected && heading == result.title.value)) return;
    size_t witness = size_t.max;
    foreach (i; owner + 1 .. endOf(tree, owner)) {
        const ref node = tree.nodes[i];
        if (node.kind != HtmlNodeKind.element || attribute(node, "itemprop") != "headline" ||
                hasItemScope(node) || nearestItemScope(tree, i) != owner) continue;
        if (!titleRoleCompatible(node) || !eligibleWitnessSubtree(tree, i)) return;
        auto value = normalized(node.name == "meta" ? attribute(node, "content") : ownedAuthorText(tree, i));
        if (value != heading) return; // conflicting explicit source headline
        if (witness == size_t.max) witness = i;
    }
    if (witness == size_t.max) return;
    if (selected) {
        auto at = result.title.value.indexOf(heading);
        if (at < 0) return;
        auto end = cast(size_t)at + heading.length;
        if ((at > 0 && result.title.value[at - 1] != ' ') ||
                (end < result.title.value.length && result.title.value[end] != ' ')) return;
    }
    offer(result.title, heading, "microdata:owned-headline-confirmed", witness, -1);
    decide(result.title);
}

private bool hasItemScope(const ref HtmlNode node) pure {
    foreach (a; node.attributes)
        if (a.name == "itemscope") return true;
    return false;
}

private size_t nearestItemScope(const ref HtmlTree tree, size_t nodeIndex) pure {
    size_t parent = tree.nodes[nodeIndex].parentIndex;
    while (parent != size_t.max && parent < nodeIndex) {
        if (hasItemScope(tree.nodes[parent])) return parent;
        parent = tree.nodes[parent].parentIndex;
    }
    return size_t.max;
}

private string schemaItemType(const ref HtmlNode node) pure {
    auto type = attribute(node, "itemtype");
    foreach (prefix; ["https://schema.org/", "http://schema.org/"])
        if (type.length > prefix.length && type[0 .. prefix.length] == prefix)
            return type[prefix.length .. $];
    return null;
}

// Explicit foreign ownership is a veto on document-level editorial
// attribution even when the nested markup looks exactly like an author or
// article. Do not let an edited reader byline alter the article metadata.
// An explicit typed non-editorial ancestor vetoes body-level metadata.
// WebSite, WebPage and Blog may be editorial page shells; the development
// corpus contains legitimate NewsArticle items inside a WebSite scope.
private bool editorialMetadataType(const ref HtmlNode node, bool allowActor) pure {
    auto raw = attribute(node, "itemtype");
    if (!raw.length) return true;
    import std.string : split;
    auto tokens = raw.split();
    if (!tokens.length) return false;
    ActorKind actor = ActorKind.untyped;
    bool editorial;
    foreach (token; tokens) {
        auto type = jsonSchemaType(token);
        if (type == token) return false; // microdata itemtype is an explicit schema URL
        if (isEditorialArticleType(type) || type == "WebPage" || type == "WebSite" || type == "Blog") {
            editorial = true;
            continue;
        }
        auto kind = bylineTypeKind(type);
        if (allowActor && kind != ActorKind.invalid &&
                (hasClassToken(attribute(node, "itemprop"), "author") ||
                 hasClassToken(attribute(node, "class"), "author"))) {
            if (actor != ActorKind.untyped && actor != kind) return false;
            actor = kind;
            continue;
        }
        return false;
    }
    return !editorial || actor == ActorKind.untyped;
}

private bool foldedDiscussionMarker(string raw) pure {
    import std.string : split;
    foreach (token; raw.split()) {
        switch (asciiMetadataKey(token)) {
            case "comment": case "comments": case "comment-list": case "comments-list":
            case "commentlist": case "comment-reply": case "reply": case "comment-item":
            case "comment-entry": case "reply-item": case "forum": case "forum-post":
            case "discussion": case "comment-thread": case "discussion-thread": case "forum-thread":
            case "replies": case "thread-replies": case "wp-block-comments":
            case "wp-block-comment-template": case "message-list": case "messagelist":
                return true;
            default: break;
        }
    }
    return false;
}

private bool foldedToken(string raw, string expected) pure {
    import std.string : split;
    foreach (token; raw.split()) if (asciiMetadataKey(token) == expected) return true;
    return false;
}

private bool foreignMetadataNode(const ref HtmlNode node, bool allowActor = true) pure {
    if (node.kind != HtmlNodeKind.element) return false;
    if (!editorialMetadataType(node, allowActor)) return true;
    auto property = attribute(node, "itemprop");
    foreach (marker; ["comment", "comments", "reply"])
        if (hasClassToken(property, marker)) return true;
    switch (node.name) {
        case "blockquote": case "q": case "figcaption": return true;
        default: break;
    }
    auto cls = attribute(node, "class");
    auto id = attribute(node, "id");
    // Exact folded marker tokens match the recognized discussion vocabulary;
    // substring aliases such as no-comments are never treated as readers.
    if (foldedDiscussionMarker(cls) || foldedDiscussionMarker(id)) return true;
    return (foldedToken(id, "responses") || foldedToken(cls, "responses")) &&
        foldedToken(attribute(node, "role"), "region");
}

private bool foreignMetadataContext(const ref HtmlTree tree, size_t node, bool allowActor = true) pure {
    for (auto p = node; p != size_t.max; p = tree.nodes[p].parentIndex)
        if (foreignMetadataNode(tree.nodes[p], allowActor)) return true;
    return false;
}

// Do not take the concatenated text of a mixed byline containing a foreign
// nested author. Abstention is preferable to inventing a clean author name.
private string ownedAuthorText(const ref HtmlTree tree, size_t node) pure {
    if (foreignMetadataContext(tree, node)) return null;
    foreach (ref const child; tree.nodes[node + 1 .. endOf(tree, node)])
        if (foreignMetadataNode(child)) return null;
    return descendantText(tree, node);
}

/// Opt-in evidence helper for a caller-owned article subtree. Deliberately
/// not called by extractHtmlMetadata or the existing default stages.
string explicitOwnedArticleModificationDate(const ref HtmlTree tree, size_t i) pure {
    if (!tree.nodes.length || i >= tree.nodes.length) return null;
    const ref node = tree.nodes[i];
    if (node.kind != HtmlNodeKind.element || node.name != "time" ||
        attribute(node, "itemprop") != "dateModified" || hasItemScope(node))
        return null;
    if (nearestItemScope(tree, i) != 0 || !hasItemScope(tree.nodes[0]) ||
        !isEditorialArticleType(schemaItemType(tree.nodes[0]))) return null;
    auto raw = attribute(node, "datetime");
    if (raw.length > maxMetadataValueBytes) return null;
    auto value = normalized(raw);
    return validDate(value) ? value[0 .. 10] : null;
}

// Missing-byline fallback from explicit local microdata. The name belongs
// to the nearest Person/Organization item, which is itself an author of the
// nearest editorial Article item. Nested comments and employer items cannot
// supply a name for the enclosing article author.
private void offerMicrodataAuthor(ref MetadataField field, const ref HtmlTree tree) pure {
    if (field.candidates.length) return;
    foreach (i, node; tree.nodes) {
        if (node.kind != HtmlNodeKind.element || attribute(node, "itemprop") != "name" ||
            hasItemScope(node) || foreignMetadataContext(tree, i))
            continue;
        auto author = nearestItemScope(tree, i);
        if (author == size_t.max || attribute(tree.nodes[author], "itemprop") != "author")
            continue;
        auto authorType = schemaItemType(tree.nodes[author]);
        if (authorType != "Person" && authorType != "Organization") continue;
        auto article = nearestItemScope(tree, author);
        if (article == size_t.max || !isEditorialArticleType(schemaItemType(tree.nodes[article])))
            continue;
        auto name = node.name == "meta" ? attribute(node, "content") : ownedAuthorText(tree, i);
        offerAuthor(field, name, "microdata:author-name", i, 5);
        if (field.overflow) return;
    }
}

// Publication date is a separate, explicit property of the nearest
// editorial article scope. Never use a comment/event date or dateModified.
private void offerMicrodataPublicationDate(ref MetadataField field, const ref HtmlTree tree,
    size_t head, bool owned = false) pure {
    if (field.candidates.length) return;
    const headEnd = head == size_t.max ? 0 : endOf(tree, head);
    foreach (i, node; tree.nodes) {
        if (node.kind != HtmlNodeKind.element ||
            (node.name != "meta" && node.name != "time") ||
            attribute(node, "itemprop") != "datePublished" || hasItemScope(node) ||
            conflictingDateRoles(node, owned) || foreignMetadataContext(tree, i, false))
            continue;
        auto article = nearestItemScope(tree, i);
        // Explicit document-level head metadata may omit the microdata
        // scope. Unscoped body dates and any non-editorial scope abstain.
        bool headMetadata = article == size_t.max && node.name == "meta" &&
            head != size_t.max && i > head && i < headEnd;
        if (!headMetadata &&
            (article == size_t.max || !isEditorialArticleType(schemaItemType(tree.nodes[article]))))
            continue;
        auto value = attribute(node, node.name == "meta" ? "content" : "datetime");
        offer(field, value, headMetadata ? "head:datePublished" : "microdata:datePublished",
            i, 3, true, false, true);
        if (field.overflow) return;
    }
}

// A single tag declaring both publication and modification roles is
// contradictory evidence even if its date string is syntactically valid.
private enum ExplicitDateRole : ubyte { none, publication, modification }

private ExplicitDateRole explicitDateRole(string key) pure {
    switch (asciiMetadataKey(key)) {
        case "date": case "datepublished": case "article:published_time": case "pubdate":
        case "publishdate": case "publicationdate": case "citation_publication_date":
        case "date-published": case "published_date": case "firstpublishedtime":
        case "mediator_published_time": return ExplicitDateRole.publication;
        case "datemodified": case "article:modified_time": case "lastmodifiedtime":
        case "last-modified": case "modified_date": return ExplicitDateRole.modification;
        default: return ExplicitDateRole.none;
    }
}

private enum DublinCoreRole : ubyte { none, publisher, publication, modification, language }

// Dublin Core literal resource metadata is distinct from inferred site or
// article identity. Only the explicitly qualified issuance/modification
// date roles are publication/modified evidence; generic DC.date is not.
private DublinCoreRole dublinCoreRole(string raw) pure {
    auto key = asciiMetadataKey(normalized(raw));
    switch (key) {
        case "dc.publisher": case "dcterms.publisher":
        case "http://purl.org/dc/elements/1.1/publisher": case "https://purl.org/dc/elements/1.1/publisher":
        case "http://purl.org/dc/terms/publisher": case "https://purl.org/dc/terms/publisher":
            return DublinCoreRole.publisher;
        case "dc.date.issued": case "dcterms.issued":
        case "http://purl.org/dc/terms/issued": case "https://purl.org/dc/terms/issued":
            return DublinCoreRole.publication;
        case "dc.date.modified": case "dcterms.modified":
        case "http://purl.org/dc/terms/modified": case "https://purl.org/dc/terms/modified":
            return DublinCoreRole.modification;
        case "dc.language": case "dcterms.language":
        case "http://purl.org/dc/elements/1.1/language": case "https://purl.org/dc/elements/1.1/language":
        case "http://purl.org/dc/terms/language": case "https://purl.org/dc/terms/language":
            return DublinCoreRole.language;
        default: return DublinCoreRole.none;
    }
}

private ExplicitDateRole explicitDateRoleIncludingOwned(string raw, bool owned) pure {
    auto role = explicitDateRole(raw);
    if (role != ExplicitDateRole.none || !owned) return role;
    auto dc = dublinCoreRole(raw);
    if (dc == DublinCoreRole.publication) return ExplicitDateRole.publication;
    if (dc == DublinCoreRole.modification) return ExplicitDateRole.modification;
    return ExplicitDateRole.none;
}

private bool conflictingDateRoles(const ref HtmlNode node, bool owned = false) pure {
    bool publication, modification;
    foreach (attr; ["name", "property"]) {
        auto role = explicitDateRoleIncludingOwned(attribute(node, attr), owned);
        publication |= role == ExplicitDateRole.publication;
        modification |= role == ExplicitDateRole.modification;
    }
    import std.string : split;
    foreach (property; attribute(node, "itemprop").split()) {
        auto role = explicitDateRoleIncludingOwned(property, owned);
        publication |= role == ExplicitDateRole.publication;
        modification |= role == ExplicitDateRole.modification;
    }
    return publication && modification;
}

// Explicit, publication-specific head aliases used by interoperable
// crawlers and CMSes. Do not promote observation, creation, modification,
// HTTP headers, or inline event dates to publication evidence.
private string asciiMetadataKey(string input) pure {
    import std.ascii : toLower;
    foreach (ubyte c; cast(const(ubyte)[])input) if (c >= 0x80) return null;
    import std.algorithm.iteration : map;
    import std.array : array;
    return cast(string)input.map!(c => cast(char)toLower(c)).array;
}

private void offerHeadDateAliases(ref HtmlMetadata result, const ref HtmlTree tree,
        size_t head, bool owned = false) pure {
    if (head == size_t.max) return;
    const wantPublished = !result.date.candidates.length;
    const wantModified = !result.modifiedDate.candidates.length;
    if (!wantPublished && !wantModified) return;
    foreach (i, ref const node; tree.nodes[head .. endOf(tree, head)]) {
        i += head;
        if (node.kind != HtmlNodeKind.element || node.name != "meta" || conflictingDateRoles(node, owned)) continue;
        auto name = attribute(node, "name");
        auto property = attribute(node, "property");
        // A meta element declaring conflicting roles is not supplemental
        // evidence. Do not truncate Unicode characters into ASCII tokens.
        auto key = asciiMetadataKey(name.length ? name : property);
        if (!key.length || (name.length && property.length &&
                key != asciiMetadataKey(property))) continue;
        auto value = normalized(attribute(node, "content"));
        // One explicit CMS convention uses a hyphen between the date and
        // local time. Normalize only that field-specific separator, then
        // use the existing complete Gregorian/time validator.
        if ((key == "firstpublishedtime" || key == "lastmodifiedtime") &&
                value.length == 19 && value[10] == '-')
            value = value[0 .. 10] ~ "T" ~ value[11 .. $];
        if (wantPublished) switch (key) {
            case "article:published_time": case "datepublished": case "pubdate":
            case "publishdate": case "publicationdate": case "citation_publication_date":
            case "date-published": case "published_date": case "firstpublishedtime":
            case "mediator_published_time":
                offer(result.date, value, "meta:" ~ key, i, 4, true, false, true);
                break;
            default: break;
        }
        if (wantModified) switch (key) {
            case "article:modified_time":
                // This existing convention keeps its stricter offset/date contract.
                if (name.length)
                    offer(result.modifiedDate, value, "meta:" ~ key, i, 3, true);
                break;
            case "datemodified": case "lastmodifiedtime":
                offer(result.modifiedDate, value, "meta:" ~ key, i, 3, true, false, true);
                break;
            default: break;
        }
    }
}

private DublinCoreRole compatibleDublinCoreMetaRole(const ref HtmlNode node) pure {
    if (node.kind != HtmlNodeKind.element || node.name != "meta" ||
            attribute(node, "http-equiv").length || hasItemScope(node)) return DublinCoreRole.none;
    auto name = attribute(node, "name");
    auto property = attribute(node, "property");
    auto role = dublinCoreRole(name.length ? name : property);
    if (role == DublinCoreRole.none) return role;
    if (name.length && property.length && dublinCoreRole(property) != role)
        return DublinCoreRole.none;
    auto itemprop = attribute(node, "itemprop");
    if (itemprop.length) {
        auto key = asciiMetadataKey(normalized(itemprop));
        final switch (role) {
            case DublinCoreRole.publisher: if (key != "publisher") return DublinCoreRole.none; break;
            case DublinCoreRole.publication: if (key != "datepublished") return DublinCoreRole.none; break;
            case DublinCoreRole.modification: if (key != "datemodified") return DublinCoreRole.none; break;
            case DublinCoreRole.language: if (key != "inlanguage") return DublinCoreRole.none; break;
            case DublinCoreRole.none: return DublinCoreRole.none;
        }
    }
    return role;
}

// A document-scoped literal DCMI field can fill an unclaimed source role.
// Do not turn a page publisher into a site display name, derive an author
// from generic creator, or reinterpret an earlier ambiguous typed role.
private void offerDublinCoreMetadata(ref HtmlMetadata result, const ref HtmlTree tree,
        size_t head) pure {
    if (head == size_t.max) return;
    const wantPublisher = !result.publisherName.candidates.length && !result.publisherName.invalidEvidence;
    const wantDate = !result.date.candidates.length && !result.date.invalidEvidence;
    const wantModified = !result.modifiedDate.candidates.length && !result.modifiedDate.invalidEvidence;
    const wantLanguage = !result.declaredLanguage.candidates.length && !result.declaredLanguage.invalidEvidence;
    if (!wantPublisher && !wantDate && !wantModified && !wantLanguage) return;
    foreach (i; head + 1 .. endOf(tree, head)) {
        const ref node = tree.nodes[i];
        if (node.parentIndex != head) continue;
        auto role = compatibleDublinCoreMetaRole(node);
        auto content = attribute(node, "content");
        final switch (role) {
            case DublinCoreRole.none: break;
            case DublinCoreRole.publisher:
                if (wantPublisher) offerAuthor(result.publisherName, content, "dc:publisher", i, 1);
                break;
            case DublinCoreRole.publication:
                if (wantDate) offer(result.date, content, "dc:issued", i, 4, true, false, true);
                break;
            case DublinCoreRole.modification:
                if (wantModified) offer(result.modifiedDate, content, "dc:modified", i, 3, true, false, true);
                break;
            case DublinCoreRole.language:
                if (wantLanguage) offerDeclaredLanguage(result.declaredLanguage, content, "dc:language", i);
                break;
        }
    }
}

private bool isLdJsonScriptType(string raw) pure {
    if (!raw.length) return false;
    auto semi = raw.indexOf(';');
    auto media = semi >= 0 ? raw[0 .. semi] : raw;
    return asciiMetadataKey(normalized(media)) == "application/ld+json";
}

// Preserve the same context-filtered bounded entry rules for both the
// historical per-script traversal and the new complete direct-head snapshot.
private JSONValue[] structuredEntries(JSONValue root, bool reconcileSourceEvidence) pure {
    if (reconcileSourceEvidence && !compatibleMetadataContext(root)) return null;
    JSONValue[] entries;
    if (root.type == JSONType.array) entries = root.array;
    else if (root.type == JSONType.object) {
        auto graphField = "@graph" in root.object;
        if (graphField !is null && graphField.type == JSONType.array &&
                validTypedObject(root, &graphContainerType, true)) {
            entries = graphField.array;
        } else {
            entries = [root];
            auto mainEntity = "mainEntity" in root.object;
            if (mainEntity !is null && validTypedObject(root, &graphContainerType, false)) {
                if (mainEntity.type == JSONType.object) entries ~= *mainEntity;
                else if (mainEntity.type == JSONType.array) entries ~= mainEntity.array;
            }
        }
    }
    if (!reconcileSourceEvidence) return entries;
    const rootContext = root.type == JSONType.object && ("@context" in root.object) !is null;
    JSONValue[] compatibleEntries;
    foreach (entry; entries)
        if (compatibleMetadataContext(entry, rootContext)) compatibleEntries ~= entry;
    return compatibleEntries;
}

private struct HeadStructuredSnapshot {
    JSONValue[][size_t] blocks;
    JSONValue[] entries;
    size_t bytesScanned;
    size_t editorialEntries;
    bool complete = true;
}

private bool multipleHeadStructuredBlocks(const ref HtmlTree tree, size_t head) pure {
    if (head == size_t.max) return false;
    size_t count;
    foreach (ref const node; tree.nodes[head + 1 .. endOf(tree, head)]) {
        if (node.kind != HtmlNodeKind.element || node.parentIndex != head ||
                node.name != "script" || !isLdJsonScriptType(attribute(node, "type")))
            continue;
        if (++count == 2) return true;
    }
    return false;
}

// JSON-LD node IDs have document scope; two direct-head scripts may describe
// the same actor. Never borrow body/comment identities or fetch IDs remotely.
// Keep the original overall JSON byte/parse-depth budget and parse each head
// script once. Incomplete snapshots cannot establish cross-script authority.
private HeadStructuredSnapshot snapshotHeadStructured(const ref HtmlTree tree,
        size_t head) pure {
    HeadStructuredSnapshot result;
    if (head == size_t.max) return result;
    foreach (i; head + 1 .. endOf(tree, head)) {
        const ref node = tree.nodes[i];
        if (node.kind != HtmlNodeKind.element || node.parentIndex != head ||
                node.name != "script" || !isLdJsonScriptType(attribute(node, "type")))
            continue;
        auto scriptText = directChildText(tree, i);
        if (!scriptText.length) continue;
        if (scriptText.length > maxAuthorLdJsonAggregateBytes - result.bytesScanned) {
            result.complete = false;
            continue;
        }
        result.bytesScanned += scriptText.length;
        JSONValue root;
        try root = parseJSON(scriptText, maxAuthorLdJsonParseDepth, JSONOptions.strictParsing);
        catch (Exception) {
            result.complete = false;
            continue;
        }
        auto entries = structuredEntries(root, true);
        if (!entries.length) continue;
        result.blocks[i] = entries;
        result.entries ~= entries;
        foreach (entry; entries)
            if (isArticleAuthorType(entry, true)) ++result.editorialEntries;
    }
    return result;
}

/// Head evidence is eligible for every field except a few narrow,
/// specifically-scoped exceptions (see the second pass below): a body
/// `<a rel="license" href>` license link, and three author signals --
/// `rel="author"` link text, JSON-LD `Article`/`NewsArticle` fields, and
/// hCard/hAtom `class`-based author markup -- any of which may legitimately
/// appear in `<head>` or `<body>` alike, so all are scanned document-wide
/// rather than being restricted to one or the other. The same typed JSON-LD
/// entries provide lower-priority headline and datePublished evidence. Node ordinals refer to
/// HtmlTree pre-order.
HtmlMetadata extractHtmlMetadata(const ref HtmlTree tree, string trustedSourceUrl = null,
        bool reconcileSourceEvidence = false, bool reconcileOwnedMetadata = false) pure {
    HtmlMetadata result;
    reconcileOwnedMetadata &= reconcileSourceEvidence;
    size_t head = size_t.max;
    foreach (i, node; tree.nodes) if (node.kind == HtmlNodeKind.element && node.name == "head") {
        head = i;
        break;
    }
    foreach (i, ref const node; tree.nodes) {
        if (node.kind != HtmlNodeKind.element || node.name != "html" || node.parentIndex != size_t.max)
            continue;
        offerDeclaredLanguage(result.declaredLanguage, attribute(node, "lang"), "html:lang", i);
        offerDeclaredLanguage(result.declaredLanguage, attribute(node, "xml:lang"), "html:xml-lang", i);
        break;
    }
    auto origin = urlOrigin(trustedSourceUrl);
    bool baseTrusted = true;
    size_t baseCount;
    if (origin.length && head != size_t.max)
        foreach (ref const node; tree.nodes[head .. endOf(tree, head)]) {
            if (node.kind != HtmlNodeKind.element || node.name != "base") continue;
            auto base = attribute(node, "href");
            if (!base.length) continue;
            if (++baseCount > 1 || urlOrigin(base) != origin) baseTrusted = false;
        }
    if (head != size_t.max) foreach (i, node; tree.nodes[head .. endOf(tree, head)]) {
        i += head;
        if (node.kind != HtmlNodeKind.element) continue;
        if (node.name == "title") {
            string title;
            foreach (child; tree.nodes) if (child.parentIndex == i && child.kind == HtmlNodeKind.text)
                title ~= child.text;
            offer(result.title, title, "title", i, 1);
        } else if (node.name == "link") {
            auto rel = attribute(node, "rel");
            if (rel == "canonical") {
                auto href = attribute(node, "href");
                auto resolved = resolveRootCanonical(href, origin, baseTrusted);
                if (resolved.length)
                    offer(result.url, resolved, "link:canonical:source-origin", i, 0, false, true);
                else offer(result.url, href, "link:canonical", i, 0, false, true);
            }
            if (rel == "license")
                offer(result.rights, attribute(node, "href"), "link:license", i, 0, false, true);
        } else if (node.name == "meta") {
            auto property = attribute(node, "property");
            auto name = attribute(node, "name");
            auto content = attribute(node, "content");
            if (property == "og:title") offer(result.title, content, "og:title", i, 0);
            if (name == "author") offerAuthor(result.author, content, "author", i, 0);
            if (property == "article:author")
                offerAuthor(result.author, content, "article:author", i, 1);
            if (conflictingDateRoles(node, reconcileOwnedMetadata)) {
                result.date.invalidEvidence = true;
                result.modifiedDate.invalidEvidence = true;
            } else {
                if (property == "article:published_time")
                    offer(result.date, content, "article:published_time", i, 0, true, false, true);
                if (name == "date") offer(result.date, content, "date", i, 1, true);
                if (property == "article:modified_time")
                    offer(result.modifiedDate, content, "article:modified_time", i, 0, true);
            }
            if (property == "og:url")
                offer(result.url, content, "og:url", i, 1, false, true);
            if (name == "dc.rights") offer(result.rights, content, "dc.rights", i, 1);
            if (name == "copyright") offer(result.rights, content, "copyright", i, 2);
            // Site name: `og:site_name` (OpenGraph, https://ogp.me/) is the
            // primary, most specific signal. `publisher`/`article:publisher`
            // are trafilatura==2.2.0's own next-priority `METANAME_PUBLISHER`
            // signals -- confirmed present on a real held-out corpus page
            // (18.html's `<meta name="publisher" content="Pronats">`, where
            // trafilatura resolves `sitename` from exactly this tag; see this
            // ticket's PR description for the full comparison run).
            // `application-name` (a plain HTML5 meta name; not one of
            // trafilatura's own signals, but a real, spec-defined site-name
            // fallback) comes next. `twitter:site` (Twitter Cards) is the
            // weakest signal -- it is a "@handle", not a display name, so its
            // leading '@' is stripped before consideration, matching how
            // real pages actually populate it.
            if (property == "og:site_name")
                offer(result.siteName, content, "og:site_name", i, 0);
            if (name == "publisher") {
                offer(result.siteName, content, "publisher", i, 1);
                offerAuthor(result.publisherName, content, "meta:publisher", i, 0);
            }
            if (property == "article:publisher") {
                offer(result.siteName, content, "article:publisher", i, 1);
                offerAuthor(result.publisherName, content, "meta:article-publisher", i, 0);
            }
            if (name == "application-name")
                offer(result.siteName, content, "application-name", i, 2);
            if (name == "twitter:site")
                offer(result.siteName, stripLeadingAt(content), "twitter:site", i, 3);
            // Description: `og:description` (OpenGraph) is the primary
            // signal; the plain `description` meta name is the ordinary
            // HTML fallback; `twitter:description` (Twitter Cards) is last.
            // Matches trafilatura==2.2.0's own `METANAME_DESCRIPTION`
            // survey order (OpenGraph first via `examine_meta`'s
            // `extract_opengraph` bootstrap, then the `description`/
            // `twitter:description` meta names).
            if (property == "og:description")
                offer(result.description, content, "og:description", i, 0);
            if (name == "description")
                offer(result.description, content, "description", i, 1);
            if (name == "twitter:description")
                offer(result.description, content, "twitter:description", i, 2);
        }
    }
    // License, second pass: a real-corpus survey of held-out pages (this
    // ticket's PR description has the actual fixtures/URLs) found that real
    // Creative Commons license badges are overwhelmingly `<a rel="license"
    // href>` links placed in body content (a footer/sidebar widget), never
    // `<link rel="license">` in `<head>` -- trafilatura==2.2.0's own
    // `extract_license` checks exactly this `.//a[@rel="license"][@href]`
    // xpath (anywhere in the document) as its primary rule, before a
    // separate, stricter footer-CC-text fallback this slice does not adopt.
    // This is a narrow, specifically-scoped exception to this function's
    // otherwise-uniform "only head evidence is eligible" rule: it looks only
    // for this one exact `rel="license"` signal, at the same priority as the
    // head-scoped `link:license` rule above (both are the identical
    // `rel="license"` semantic, just on a different element), not a general
    // body-wide walk for any other field.
    foreach (i, node; tree.nodes) {
        if (node.kind != HtmlNodeKind.element || node.name != "a") continue;
        if (attribute(node, "rel") == "license")
            offer(result.rights, attribute(node, "href"), "a:rel-license", i, 0, false, true);
    }
    // Author, second pass (issue #525): three additional, deterministic,
    // bounded signals, all lower priority than the head-scoped
    // `meta[name=author]`/`meta[property=article:author]` signals above
    // (priority 0/1), in real-world-reliability order:
    //   - JSON-LD `Article`/`NewsArticle` `author` (priority 2) is explicit
    //     structured data, the same general precedent
    //     `effects.topical_tags_extract_stage`'s own JSON-LD handling
    //     already established for a different field (see the JSON-LD
    //     helpers above), including `@graph`/`@id` back-reference
    //     resolution for the real Yoast-SEO split-node pattern.
    //   - hCard/hAtom `class`-based author markup (priority 3) is explicit,
    //     deliberate author markup, but slightly weaker: a real held-out
    //     page's `class="post-authorized-badge"` would be a false positive
    //     under a naive substring check, which real whitespace-tokenized
    //     `class` matching (`hasClassToken`) correctly excludes.
    //   - `<a rel="author">`/`<link rel="author">` link text (priority 4)
    //     is this section's lowest-priority, weakest tier, checked last: a
    //     `rel="author"` link's visible text is frequently a bio-page label
    //     ("About the author") rather than the author's actual name, unlike
    //     `rel="license"`'s href (used at the same priority as the
    //     head-scoped `link:license` rule, since it is the identical
    //     `rel="license"` semantic on a different element) -- this is the
    //     one signal here that actually mirrors the license second pass's
    //     narrow "eligible anywhere in the document" exception shape, just
    //     scored as the weakest of the four author signals rather than
    //     tied with an existing head rule.
    // All three are scanned in one combined forward pass alongside the
    // existing license pass above, since they are likewise narrow,
    // specifically-scoped exceptions to this function's otherwise-uniform
    // "only head evidence is eligible" rule -- not a general body-wide walk
    // for any other field.
    size_t ldJsonBytesScanned;
    string entityPage;
    size_t entityNode = size_t.max;
    MetadataField structuredPublisher, structuredLanguage;
    size_t headEditorialEntries;
    bool headJsonComplete = true;
    auto canonicalAlias = reconcileSourceEvidence ? explicitCanonicalAlias(result.url, origin) : null;
    HeadStructuredSnapshot headSnapshot;
    ActorIdentity[string] ownedHeadActorMap;
    bool useOwnedHeadActorMap;
    const useHeadSnapshot = reconcileOwnedMetadata && multipleHeadStructuredBlocks(tree, head);
    if (useHeadSnapshot) {
        headSnapshot = snapshotHeadStructured(tree, head);
        ldJsonBytesScanned = headSnapshot.bytesScanned;
        headJsonComplete = headSnapshot.complete;
        useOwnedHeadActorMap = headSnapshot.complete && headSnapshot.editorialEntries == 1;
        if (useOwnedHeadActorMap) ownedHeadActorMap = ldJsonIdMap(headSnapshot.entries);
    }
    foreach (i, node; tree.nodes) {
        if (node.kind != HtmlNodeKind.element) continue;
        if (node.name == "script" && isLdJsonScriptType(attribute(node, "type"))) {
            const inHead = head != size_t.max && node.parentIndex == head;
            if (!inHead && foreignMetadataContext(tree, i, false)) continue;
            JSONValue[] entries;
            if (useHeadSnapshot && inHead) {
                auto block = i in headSnapshot.blocks;
                if (block is null) continue;
                entries = *block;
            } else {
                auto scriptText = directChildText(tree, i);
                if (scriptText.length == 0) continue;
                if (ldJsonBytesScanned + scriptText.length > maxAuthorLdJsonAggregateBytes) {
                    if (inHead) headJsonComplete = false;
                    continue;
                }
                ldJsonBytesScanned += scriptText.length;
                JSONValue root;
                try root = parseJSON(scriptText, maxAuthorLdJsonParseDepth, JSONOptions.strictParsing);
                catch (Exception) {
                    if (inHead) headJsonComplete = false;
                    continue; // invalid JSON syntax: skip this block only
                }
                entries = structuredEntries(root, reconcileSourceEvidence);
            }
            if (entries.length == 0) continue;
            auto idMap = ldJsonIdMap(entries);
            // A sole mismatching locator may be an unproven canonical
            // alias, not proof of unrelated editorial ownership. Restrict
            // exclusion to a competing typed entity in the same graph
            // when exactly one independently corroborated owner exists.
            size_t corroboratedOwners;
            if (reconcileSourceEvidence && origin.length) {
                foreach (ref const candidate; entries) {
                    if (!isArticleAuthorType(candidate, reconcileSourceEvidence)) continue;
                    string ignored;
                    if (corroboratedArticleLocator(candidate, trustedSourceUrl, origin,
                            baseTrusted, canonicalAlias, ignored)) ++corroboratedOwners;
                }
            }
            foreach (entry; entries) {
                if (!isArticleAuthorType(entry, reconcileSourceEvidence)) continue;
                string structuredLocator;
                const bool corroborated = reconcileSourceEvidence && corroboratedOwners &&
                    corroboratedArticleLocator(entry, trustedSourceUrl, origin, baseTrusted,
                        canonicalAlias, structuredLocator);
                if (reconcileSourceEvidence && corroboratedOwners == 1 && !corroborated &&
                        (("mainEntityOfPage" in entry.object) !is null ||
                         ("url" in entry.object) !is null)) {
                    // Record rejected field evidence without borrowing its
                    // names/dates/text into the source candidates.
                    result.title.invalidEvidence |= ("headline" in entry.object) !is null;
                    result.author.invalidEvidence |= ("author" in entry.object) !is null;
                    result.date.invalidEvidence |= ("datePublished" in entry.object) !is null;
                    result.modifiedDate.invalidEvidence |= ("dateModified" in entry.object) !is null;
                    if (inHead) {
                        structuredPublisher.invalidEvidence |= ("publisher" in entry.object) !is null;
                        structuredLanguage.invalidEvidence |= ("inLanguage" in entry.object) !is null;
                    }
                    continue;
                }
                if (inHead) {
                    ++headEditorialEntries;
                    auto entity = "mainEntityOfPage" in entry.object;
                    if (origin.length && entity !is null) {
                        auto candidate = mainEntityPageUrl(*entity, reconcileSourceEvidence);
                        if (sourceDocumentUrl(candidate, trustedSourceUrl, origin)) {
                            entityPage = candidate;
                            entityNode = i;
                        }
                    }
                    if (reconcileSourceEvidence && !entityPage.length && structuredLocator.length) {
                        entityPage = structuredLocator;
                        entityNode = i;
                    }
                    auto publisher = "publisher" in entry.object;
                    if (publisher !is null) {
                        auto value = ldJsonAuthorValue(*publisher, idMap, reconcileSourceEvidence);
                        // Complete head evidence can resolve an otherwise
                        // unavailable identity, never replace an existing
                        // local article-role display value.
                        if (!value.length && useOwnedHeadActorMap)
                            value = ldJsonAuthorValue(*publisher, ownedHeadActorMap, true);
                        if (value.length) offerAuthor(structuredPublisher, value, "ldjson:publisher", i, 0);
                        else structuredPublisher.invalidEvidence = true;
                    }
                    auto language = "inLanguage" in entry.object;
                    if (language !is null && language.type == JSONType.string)
                        offerDeclaredLanguage(structuredLanguage, language.str, "ldjson:inLanguage", i);
                }
                auto authorField = "author" in entry.object;
                if (authorField !is null) {
                    auto name = ldJsonAuthorValue(*authorField, idMap, reconcileSourceEvidence);
                    if (!name.length && inHead && useOwnedHeadActorMap)
                        name = ldJsonAuthorValue(*authorField, ownedHeadActorMap, true);
                    if (!name.length) result.author.invalidEvidence = true;
                    else offer(result.author, name, "ldjson:author", i, 2);
                }
                // Reuse the bounded typed article traversal. Existing explicit
                // head evidence remains higher priority for each field.
                auto headline = "headline" in entry.object;
                if (headline !is null && headline.type == JSONType.string)
                    offer(result.title, headline.str, "ldjson:headline", i, 2);
                auto published = "datePublished" in entry.object;
                if (published !is null && published.type == JSONType.string)
                    offer(result.date, published.str, "ldjson:datePublished", i, 2, true, false, true);
                auto modified = "dateModified" in entry.object;
                if (modified !is null && modified.type == JSONType.string)
                    offer(result.modifiedDate, modified.str, "ldjson:dateModified", i, 1, true);
            }
            continue;
        }
        if ((node.name == "a" || node.name == "link") && attribute(node, "rel") == "author") {
            offerAuthor(result.author, ownedAuthorText(tree, i), "a:rel-author", i, 4);
            continue;
        }
        auto classValue = attribute(node, "class");
        if (classValue.length == 0 || !hasClassToken(classValue, "author") ||
                foreignMetadataContext(tree, i)) continue;
        size_t fnNode = size_t.max;
        const authorEnd = endOf(tree, i);
        foreach (j, candidate; tree.nodes[i + 1 .. authorEnd]) {
            j += i + 1;
            if (fnNode != size_t.max || candidate.kind != HtmlNodeKind.element) continue;
            auto candidateClass = attribute(candidate, "class");
            if (candidateClass.length && hasClassToken(candidateClass, "fn") &&
                    !foreignMetadataContext(tree, j)) fnNode = j;
        }
        auto name = fnNode != size_t.max ?
            ownedAuthorText(tree, fnNode) : ownedAuthorText(tree, i);
        offerAuthor(result.author, name, fnNode != size_t.max ? "hcard:fn" : "hcard:author", i, 3);
    }
    if (headJsonComplete && headEditorialEntries == 1) {
        if (entityPage.length && !result.url.candidates.length && !result.url.invalidEvidence)
            offer(result.url, entityPage, "ldjson:mainEntityOfPage:source", entityNode, 2, false, true);
        foreach (ref const candidate; structuredPublisher.candidates)
            offerAuthor(result.publisherName, candidate.value, candidate.rule, candidate.node, 0);
        foreach (ref const candidate; structuredLanguage.candidates)
            offerDeclaredLanguage(result.declaredLanguage, candidate.value, candidate.rule, candidate.node);
        result.publisherName.invalidEvidence |= structuredPublisher.invalidEvidence;
        result.declaredLanguage.invalidEvidence |= structuredLanguage.invalidEvidence;
    }
    offerMicrodataAuthor(result.author, tree);
    offerMicrodataPublicationDate(result.date, tree, head, reconcileOwnedMetadata);
    offerHeadDateAliases(result, tree, head, reconcileOwnedMetadata);
    if (reconcileOwnedMetadata) offerDublinCoreMetadata(result, tree, head);
    decide(result.title);
    decide(result.author, reconcileOwnedMetadata && completeHeadAuthorTier(result.author, tree, head));
    decide(result.date); decide(result.url);
    decide(result.rights); decide(result.siteName); decide(result.description);
    decide(result.modifiedDate);
    decide(result.publisherName); decide(result.declaredLanguage);
    reconcileSiteTitle(result, tree);
    if (reconcileSourceEvidence) reconcileDocumentTitle(result, tree, head, trustedSourceUrl, origin, baseTrusted);
    if (reconcileOwnedMetadata) reconcileOwnedMicrodataHeadline(result, tree, head,
        trustedSourceUrl, origin, baseTrusted, canonicalAlias);
    return result;
}

// ---------------------------------------------------------------------------
// `siteName`/`description` fixtures. Each uses a real, independently
// documented markup pattern (OpenGraph https://ogp.me/, HTML5
// `application-name`, Twitter Cards https://developer.x.com/en/docs/x-for-websites/cards/overview/markup)
// rather than a synthetic invented shape, and is cross-checked against
// trafilatura==2.2.0's own extraction of the same fixture -- see this
// ticket's PR description for the actual pinned-comparison run.
// ---------------------------------------------------------------------------

version (unittest) private HtmlMetadata extractFromHtml(string html, bool reconcileSourceEvidence = false) {
    import effects.html_tree : parseHtml;

    auto outcome = parseHtml(cast(const(ubyte)[]) html);
    assert(outcome.isParsed, "fixture HTML must parse");
    return extractHtmlMetadata(outcome.tree, null, reconcileSourceEvidence);
}

// Fixture: og:site_name wins over a present application-name fallback (real
// OpenGraph markup, as commonly emitted by, e.g., WordPress/Yoast SEO).
unittest {
    auto html = `<html><head>` ~
        `<meta property="og:site_name" content="The Daily Example">` ~
        `<meta name="application-name" content="Daily Example App">` ~
        `</head><body><p>Body text.</p></body></html>`;
    auto metadata = extractFromHtml(html);
    assert(metadata.siteName.status == "selected");
    assert(metadata.siteName.value == "The Daily Example");
    assert(metadata.siteName.rule == "og:site_name");
}

// Fixture: `<meta name="publisher">` only -- the exact real-world shape
// found on this ticket's held-out corpus fixture 18.html
// (`<meta name="publisher" content="Pronats">`), which trafilatura==2.2.0
// itself resolves `sitename` from via its own `METANAME_PUBLISHER` set.
unittest {
    auto html = `<html><head><meta name="publisher" content="Pronats">` ~
        `</head><body><p>Body text.</p></body></html>`;
    auto metadata = extractFromHtml(html);
    assert(metadata.siteName.status == "selected");
    assert(metadata.siteName.value == "Pronats");
    assert(metadata.siteName.rule == "publisher");
}

// Fixture: no og:site_name/publisher present -- application-name is the
// real fallback (a plain HTML5 meta name, independent of OpenGraph).
unittest {
    auto html = `<html><head><meta name="application-name" content="Example App">` ~
        `</head><body><p>Body text.</p></body></html>`;
    auto metadata = extractFromHtml(html);
    assert(metadata.siteName.status == "selected");
    assert(metadata.siteName.value == "Example App");
    assert(metadata.siteName.rule == "application-name");
}

// Fixture: only a Twitter Cards `twitter:site` handle is present -- the
// weakest signal, used last, with its leading '@' stripped (real Twitter
// Cards markup is always a "@handle", e.g. "@nytimes").
unittest {
    auto html = `<html><head><meta name="twitter:site" content="@exampledaily">` ~
        `</head><body><p>Body text.</p></body></html>`;
    auto metadata = extractFromHtml(html);
    assert(metadata.siteName.status == "selected");
    assert(metadata.siteName.value == "exampledaily");
    assert(metadata.siteName.rule == "twitter:site");
}

// Fixture: og:description wins over a present plain description and
// twitter:description (real, common three-way duplication on modern pages).
unittest {
    auto html = `<html><head>` ~
        `<meta property="og:description" content="OpenGraph summary of the article.">` ~
        `<meta name="description" content="Plain meta description of the article.">` ~
        `<meta name="twitter:description" content="Twitter card summary.">` ~
        `</head><body><p>Body text.</p></body></html>`;
    auto metadata = extractFromHtml(html);
    assert(metadata.description.status == "selected");
    assert(metadata.description.value == "OpenGraph summary of the article.");
    assert(metadata.description.rule == "og:description");
}

// Fixture: only the plain `description` meta name is present (the ordinary,
// most common HTML fallback absent any OpenGraph/Twitter markup at all).
unittest {
    auto html = `<html><head>` ~
        `<meta name="description" content="A plain HTML meta description.">` ~
        `</head><body><p>Body text.</p></body></html>`;
    auto metadata = extractFromHtml(html);
    assert(metadata.description.status == "selected");
    assert(metadata.description.value == "A plain HTML meta description.");
    assert(metadata.description.rule == "description");
}

// Fixture: both fields absent entirely -- resolves to "absent", not a crash
// or spurious selection, and does not disturb unrelated existing fields.
unittest {
    auto html = `<html><head><title>Plain Page</title></head>` ~
        `<body><p>No site name or description evidence at all.</p></body></html>`;
    auto metadata = extractFromHtml(html);
    assert(metadata.siteName.status == "absent");
    assert(metadata.description.status == "absent");
    assert(metadata.title.status == "selected" && metadata.title.value == "Plain Page");
}

// Fixture: conflicting same-priority evidence resolves to "ambiguous",
// matching every other field's existing tie-handling behavior exactly.
unittest {
    auto html = `<html><head>` ~
        `<meta property="og:site_name" content="Example One">` ~
        `<meta property="og:site_name" content="Example Two">` ~
        `</head><body><p>Body text.</p></body></html>`;
    auto metadata = extractFromHtml(html);
    assert(metadata.siteName.status == "ambiguous");
    assert(metadata.siteName.conflict);
}

// `serializeHtmlMetadata` carries the two new fields additively: the
// existing title/author/date/url/rights shape is completely unchanged, and
// "siteName"/"description" simply follow "rights" in the fixed key order.
unittest {
    import domain.document : SourceLocator;
    import std.json : parseJSON;

    auto html = `<html><head><title>T</title>` ~
        `<meta property="og:site_name" content="Example Site">` ~
        `<meta name="description" content="Example description.">` ~
        `</head><body><p>Body.</p></body></html>`;
    auto metadata = extractFromHtml(html);
    auto id = DocumentId.from(SourceLocator("ns", "src", "rec"));
    auto wire = serializeHtmlMetadata(id, metadata);
    auto parsed = parseJSON(wire);
    assert(parsed["version"].str == "metadata-json:v2",
        "additive fields must not require a wire version bump");
    assert(parsed["fields"]["title"]["value"].str == "T",
        "pre-existing fields must be completely unaffected");
    assert(parsed["fields"]["siteName"]["status"].str == "selected");
    assert(parsed["fields"]["siteName"]["value"].str == "Example Site");
    assert(parsed["fields"]["description"]["status"].str == "selected");
    assert(parsed["fields"]["description"]["value"].str == "Example description.");
}

// Fixture: a real-world Creative Commons license badge pattern -- `<a
// rel="license" href>` inside a body footer widget (this exact shape, not a
// synthetic invented one, was found via a real held-out-corpus survey; see
// this ticket's PR description) -- is extracted even though it is not in
// `<head>`, the one narrow exception to this module's head-only rule.
unittest {
    auto html = `<html><head><title>Licensed Page</title></head>` ~
        `<body><div class="footer-widget"><a rel="license" ` ~
        `href="https://creativecommons.org/licenses/by-nc/3.0/de/">CC BY-NC</a></div>` ~
        `<p>Body text.</p></body></html>`;
    auto metadata = extractFromHtml(html);
    assert(metadata.rights.status == "selected");
    assert(metadata.rights.value == "https://creativecommons.org/licenses/by-nc/3.0/de/");
    assert(metadata.rights.rule == "a:rel-license");
}

// A head `<link rel="license">` and a body `<a rel="license">` pointing at
// the same URL do not conflict (same priority tier, same value); at
// different URLs, this correctly surfaces as "ambiguous" rather than
// silently picking one, matching this field's existing conflict handling.
unittest {
    auto agreeing = `<html><head><link rel="license" ` ~
        `href="https://creativecommons.org/licenses/by/4.0/"></head>` ~
        `<body><a rel="license" href="https://creativecommons.org/licenses/by/4.0/">CC</a>` ~
        `<p>Body.</p></body></html>`;
    auto agreeingMetadata = extractFromHtml(agreeing);
    assert(agreeingMetadata.rights.status == "selected");
    assert(!agreeingMetadata.rights.conflict);

    auto disagreeing = `<html><head><link rel="license" ` ~
        `href="https://creativecommons.org/licenses/by/4.0/"></head>` ~
        `<body><a rel="license" href="https://creativecommons.org/licenses/by-nc/4.0/">CC</a>` ~
        `<p>Body.</p></body></html>`;
    auto disagreeingMetadata = extractFromHtml(disagreeing);
    assert(disagreeingMetadata.rights.status == "ambiguous");
}

// ---------------------------------------------------------------------------
// Issue #525: three additional author signals -- `rel="author"` link text,
// JSON-LD `Article`/`NewsArticle` `author` (including `@graph`/`@id`
// back-reference resolution), and hCard/hAtom `class`-based author markup.
// ---------------------------------------------------------------------------

// Fixture: a head `meta[name=author]` still wins over all three new,
// lower-priority body signals -- meta tags remain highest priority.
unittest {
    auto html = `<html><head><meta name="author" content="Meta Author"></head>` ~
        `<body>` ~
        `<div class="author"><span class="fn">HCard Author</span></div>` ~
        `<script type="application/ld+json">{"@type":"Article","author":"JsonLd Author"}</script>` ~
        `<a rel="author" href="/authors/x">Rel Author</a>` ~
        `<p>Body text.</p></body></html>`;
    auto metadata = extractFromHtml(html);
    assert(metadata.author.status == "selected");
    assert(metadata.author.value == "Meta Author");
    assert(metadata.author.rule == "author");
}

// Fixture: real-world `<a rel="author">` byline link, body-positioned (the
// same narrow "eligible anywhere in the document" exception shape as the
// existing `rel="license"` precedent), no other author evidence present.
unittest {
    auto html = `<html><head><title>A Post</title></head>` ~
        `<body><p class="byline">By <a rel="author" href="/authors/jane-doe">` ~
        `Jane Doe</a></p><p>Body text.</p></body></html>`;
    auto metadata = extractFromHtml(html);
    assert(metadata.author.status == "selected");
    assert(metadata.author.value == "Jane Doe");
    assert(metadata.author.rule == "a:rel-author");
}

// Fixture: `<link rel="author">` (a void element -- no possible link text)
// contributes no candidate at all, rather than a spurious empty match.
unittest {
    auto html = `<html><head><link rel="author" href="mailto:jane@example.com"></head>` ~
        `<body><p>Body text with no other author evidence.</p></body></html>`;
    auto metadata = extractFromHtml(html);
    assert(metadata.author.status == "absent");
}

// Fixture: JSON-LD `Article.author` as a plain string -- the simplest real
// shape.
unittest {
    auto html = `<html><head><script type="application/ld+json">` ~
        `{"@context":"https://schema.org","@type":"Article","author":"Jane Doe"}` ~
        `</script></head><body><p>Body text.</p></body></html>`;
    auto metadata = extractFromHtml(html);
    assert(metadata.author.status == "selected");
    assert(metadata.author.value == "Jane Doe");
    assert(metadata.author.rule == "ldjson:author");
}

// Fixture: JSON-LD `NewsArticle.author` as a `Person` object with a `name`
// field (no `@graph`/`@id` indirection) -- also proves `NewsArticle`, not
// just `Article`, is recognized.
unittest {
    auto html = `<html><head><script type="application/ld+json">` ~
        `{"@type":"NewsArticle","author":{"@type":"Person","name":"Jane Doe"}}` ~
        `</script></head><body><p>Body text.</p></body></html>`;
    auto metadata = extractFromHtml(html);
    assert(metadata.author.status == "selected");
    assert(metadata.author.value == "Jane Doe");
    assert(metadata.author.rule == "ldjson:author");
}

// Fixture: JSON-LD `author` as an array of `Person` objects/strings -- a
// genuine multi-byline page -- joined with "; ", matching trafilatura's own
// `tests/eval_authors.py` multi-author join convention (the same convention
// `experiments/metadata/fetch_held_out.sh`'s own driver already scores
// against).
unittest {
    auto html = `<html><head><script type="application/ld+json">` ~
        `{"@type":"Article","author":[{"@type":"Person","name":"Jane Doe"},"John Smith"]}` ~
        `</script></head><body><p>Body text.</p></body></html>`;
    auto metadata = extractFromHtml(html);
    assert(metadata.author.status == "selected");
    assert(metadata.author.value == "Jane Doe; John Smith");
}

// Fixture: the real Yoast-SEO `@graph`/`@id` split-node pattern -- the
// `Article` node's own `author` field is only `{"@id": "..."}`, and the
// actual `Person` node with a `name` lives elsewhere in the same `@graph`
// array, identified by a matching `@id`.
unittest {
    auto html = `<html><head><script type="application/ld+json">` ~
        `{"@context":"https://schema.org","@graph":[` ~
        `{"@type":"Person","@id":"https://example.com/#/schema/person/abc123",` ~
        `"name":"Jane Doe"},` ~
        `{"@type":"Article","@id":"https://example.com/#article",` ~
        `"author":{"@id":"https://example.com/#/schema/person/abc123"},` ~
        `"headline":"A Post"}` ~
        `]}</script></head><body><p>Body text.</p></body></html>`;
    auto metadata = extractFromHtml(html);
    assert(metadata.author.status == "selected");
    assert(metadata.author.value == "Jane Doe");
    assert(metadata.author.rule == "ldjson:author");
}

// Fixture: malformed JSON-LD (invalid syntax, and a `Comment` `@type`
// this slice does not recognize) does not quarantine and does not produce a
// spurious author candidate.
unittest {
    auto html = `<html><head>` ~
        `<script type="application/ld+json">{not valid json at all</script>` ~
        `<script type="application/ld+json">{"@type":"Comment","author":"Nobody"}</script>` ~
        `</head><body><p>Body text.</p></body></html>`;
    auto metadata = extractFromHtml(html);
    assert(metadata.author.status == "absent");
}

// Fixture: hCard/hAtom `class="vcard author"` container with a nested
// `class="fn"` descendant (itself wrapped in an `<a>`, the common real
// shape) -- name is read from the `.fn` descendant's own text, not the
// whole container's text.
unittest {
    auto html = `<html><head><title>A Post</title></head>` ~
        `<body><div class="vcard author">By <a class="url fn" ` ~
        `href="/authors/jane-doe">Jane Doe</a>, staff writer</div>` ~
        `<p>Body text.</p></body></html>`;
    auto metadata = extractFromHtml(html);
    assert(metadata.author.status == "selected");
    assert(metadata.author.value == "Jane Doe");
    assert(metadata.author.rule == "hcard:fn");
}

// Fixture: hCard-style `class="author"` container with no `.fn` descendant
// at all -- falls back to the container's own (full descendant) text.
unittest {
    auto html = `<html><head><title>A Post</title></head>` ~
        `<body><span class="author">Jane Doe</span>` ~
        `<p>Body text.</p></body></html>`;
    auto metadata = extractFromHtml(html);
    assert(metadata.author.status == "selected");
    assert(metadata.author.value == "Jane Doe");
    assert(metadata.author.rule == "hcard:author");
}

// Fixture: the real false positive a naive `class` substring check (e.g.
// `indexOf("author") >= 0`) would produce, confirmed during this ticket's
// own investigation -- `class="post-authorized-badge"` contains the
// substring "author" but is NOT the whitespace-tokenized class token
// "author", so real tokenized matching correctly excludes it and no author
// candidate is produced at all.
unittest {
    auto html = `<html><head><title>A Post</title></head>` ~
        `<body><span class="post-authorized-badge">Verified</span>` ~
        `<p>Body text with no real author markup at all.</p></body></html>`;
    auto metadata = extractFromHtml(html);
    assert(metadata.author.status == "absent");
}

// Fixture: `class="authors-list"` (a distinct, longer token, not the exact
// token "author") is likewise correctly excluded by real tokenized
// matching.
unittest {
    auto html = `<html><body><div class="authors-list">Our Team</div>` ~
        `<p>Body text.</p></body></html>`;
    auto metadata = extractFromHtml(html);
    assert(metadata.author.status == "absent");
}

// Fixture: priority ordering among the three new signals themselves (all
// lower priority than meta tags, per the earlier fixture above) --
// JSON-LD (2) beats hCard (3) beats `rel="author"` (4) when more than one
// is present on the same page with no meta-tag evidence at all.
unittest {
    auto html = `<html><head><title>A Post</title>` ~
        `<script type="application/ld+json">{"@type":"Article","author":"JsonLd Author"}</script>` ~
        `</head><body>` ~
        `<div class="author"><span class="fn">HCard Author</span></div>` ~
        `<a rel="author" href="/authors/x">Rel Author</a>` ~
        `<p>Body text.</p></body></html>`;
    auto metadata = extractFromHtml(html);
    assert(metadata.author.status == "selected");
    assert(metadata.author.value == "JsonLd Author");
    assert(metadata.author.rule == "ldjson:author");

    auto htmlNoJsonLd = `<html><head><title>A Post</title></head><body>` ~
        `<div class="author"><span class="fn">HCard Author</span></div>` ~
        `<a rel="author" href="/authors/x">Rel Author</a>` ~
        `<p>Body text.</p></body></html>`;
    auto metadataNoJsonLd = extractFromHtml(htmlNoJsonLd);
    assert(metadataNoJsonLd.author.status == "selected");
    assert(metadataNoJsonLd.author.value == "HCard Author");
    assert(metadataNoJsonLd.author.rule == "hcard:fn");
}

class HtmlMetadataOutputLimit : Exception {
    this() pure { super("metadata output limit"); }
}

private struct Writer {
    char[] bytes;
    version (unittest) size_t putCalls;
    version (unittest) size_t lastPutLength;

    void put(scope const(char)[] value) pure {
        if (value.length > maxMetadataJsonBytes - bytes.length)
            throw new HtmlMetadataOutputLimit;
        version (unittest) {
            ++putCalls;
            lastPutLength = value.length;
        }
        bytes ~= value;
    }

    void putDecimal(size_t value) pure {
        char[size_t.sizeof * 3] digits;
        size_t start = digits.length;
        do {
            digits[--start] = cast(char)('0' + value % 10);
            value /= 10;
        } while (value);
        put(digits[start .. $]);
    }

    void quoted(string value) pure {
        enum hex = "0123456789abcdef";
        put("\"");
        size_t runStart;
        foreach (i, c; value) {
            if (cast(ubyte)c >= 0x20 && c != '"' && c != '\\') continue;
            if (runStart < i) put(value[runStart .. i]);
            switch (c) {
                case '"': put(`\"`); break;
                case '\\': put(`\\`); break;
                case '\b': put(`\b`); break;
                case '\f': put(`\f`); break;
                case '\n': put(`\n`); break;
                case '\r': put(`\r`); break;
                case '\t': put(`\t`); break;
                default:
                    auto byteValue = cast(ubyte)c;
                    char[6] escaped = ['\\', 'u', '0', '0',
                        hex[byteValue >> 4], hex[byteValue & 0xf]];
                    put(escaped[]);
            }
            runStart = i + 1;
        }
        if (runStart < value.length) put(value[runStart .. $]);
        put("\"");
    }
}

unittest {
    Writer writer;
    writer.quoted("");
    assert(writer.bytes == `""`);
    writer.bytes.length = 0;
    writer.quoted("plain/é");
    assert(writer.bytes == `"plain/é"`);
    writer.bytes.length = 0;
    writer.quoted("\"\\\b\f\n\r\t\0\x1f");
    assert(writer.bytes == `"\"\\\b\f\n\r\t\u0000\u001f"`);

    foreach (value; [size_t(0), 9, 10, 99, 100, size_t.max]) {
        Writer decimal;
        decimal.putDecimal(value);
        assert(decimal.bytes == value.to!string);
        assert(decimal.putCalls == 1 && decimal.lastPutLength == decimal.bytes.length);
    }
    Writer exactFit;
    exactFit.bytes.length = maxMetadataJsonBytes - 3;
    exactFit.putDecimal(100);
    assert(exactFit.bytes.length == maxMetadataJsonBytes);
    Writer oneOver;
    oneOver.bytes.length = maxMetadataJsonBytes - 2;
    import std.exception : assertThrown;
    assertThrown!HtmlMetadataOutputLimit(oneOver.putDecimal(100));
}

private void putField(ref Writer writer, const ref MetadataField field) pure {
    writer.put(`{"status":`);
    writer.quoted(field.status);
    writer.put(`,"value":`);
    if (field.status == "selected") writer.quoted(field.value);
    else writer.put("null");
    writer.put(`,"rule":`);
    if (field.status == "selected") writer.quoted(field.rule);
    else writer.put("null");
    writer.put(`,"node":`);
    if (field.status == "selected") writer.putDecimal(field.node);
    else writer.put("null");
    writer.put(`,"conflict":`);
    writer.put(field.conflict ? "true" : "false");
    writer.put(`,"invalidEvidence":`);
    writer.put(field.invalidEvidence ? "true" : "false");
    writer.put(`,"overflow":`);
    writer.put(field.overflow ? "true" : "false");
    writer.put(`,"candidates":[`);
    foreach (i, candidate; field.candidates) {
        if (i) writer.put(",");
        writer.put(`{"value":`);
        writer.quoted(candidate.value);
        writer.put(`,"rule":`);
        writer.quoted(candidate.rule);
        writer.put(`,"node":`);
        writer.putDecimal(candidate.node);
        writer.put("}");
    }
    writer.put("]}");
}

/// Fixed key order and one LF are metadata-json:v2's canonical wire.
string serializeHtmlMetadata(DocumentId id, const HtmlMetadata metadata) pure {
    Writer writer;
    writer.put(`{"version":"metadata-json:v2","documentId":`);
    writer.quoted(id.text);
    writer.put(`,"fields":{"title":`);
    writer.putField(metadata.title);
    writer.put(`,"author":`);
    writer.putField(metadata.author);
    writer.put(`,"date":`);
    writer.putField(metadata.date);
    writer.put(`,"url":`);
    writer.putField(metadata.url);
    writer.put(`,"rights":`);
    writer.putField(metadata.rights);
    writer.put(`,"siteName":`);
    writer.putField(metadata.siteName);
    writer.put(`,"description":`);
    writer.putField(metadata.description);
    writer.put("}}\n");
    return writer.bytes.idup;
}

// An article headline and publication date may be published only as structured
// evidence. Modification time is not evidence of original publication.
unittest {
    auto metadata = extractFromHtml(`<script type="application/ld+json">{"@type":"NewsArticle","headline":"A local report","datePublished":"2024-04-03T09:00:00Z","dateModified":"2024-04-04"}</script>`);
    assert(metadata.title.value == "A local report");
    assert(metadata.title.rule == "ldjson:headline");
    assert(metadata.date.value == "2024-04-03");
    assert(metadata.date.rule == "ldjson:datePublished");
}

unittest {
    auto missing = extractFromHtml(`<script type="application/ld+json">{"@type":"Article","dateModified":"2024-04-04"}</script>`);
    assert(missing.date.status == "absent");
    auto unrelated = extractFromHtml(`<script type="application/ld+json">{"@type":"Product","headline":"Unrelated","datePublished":"2024-04-03"}</script>`);
    assert(unrelated.title.status == "absent" && unrelated.date.status == "absent");
}

unittest {
    auto metadata = extractFromHtml(`<meta property="og:title" content="Trusted title"><meta property="article:published_time" content="2024-04-02"><script type="application/ld+json">{"@graph":[{"@type":"NewsArticle","headline":"Alternative title","datePublished":"2024-04-03"}]}</script>`);
    assert(metadata.title.value == "Trusted title" && metadata.title.conflict);
    assert(metadata.date.value == "2024-04-02" && metadata.date.conflict);
    auto ambiguous = extractFromHtml(`<script type="application/ld+json">[{"@type":"Article","headline":"First","datePublished":"2024-04-03"},{"@type":"Article","headline":"Second","datePublished":"2024-04-04"}]</script>`);
    assert(ambiguous.title.status == "ambiguous" && ambiguous.date.status == "ambiguous");
}

// Explicit timestamps may carry fractional seconds or a compact numeric
// offset. Retain the written date without projecting into another timezone.
unittest {
    auto metadata = extractFromHtml(`<meta property="article:published_time" content="2024-02-29T23:59:59.125-0800">`);
    assert(metadata.date.value == "2024-02-29");
    foreach (v; ["2024-02-29T23:59:59.0Z", "2024-02-29T23:59:59+0130",
        "2024-02-29T23:59:59.123+01:30", "2024-02-29T23:59:59.123456789Z"])
        assert(validDate(v), v);
    foreach (v; ["2023-02-29T23:59:59.0Z", "2024-02-29T25:59:59.0Z",
        "2024-02-29T23:59:59.Z", "2024-02-29T23:59:59.125",
        "2024-02-29T23:59:59+0160", "2024-02-29T23:59:59+2400",
        "2024-02-29T23:59:59+010", "2024-02-29T23:59:59+01:x0",
        "2024-02-29T23:59:59.125Zx", "2024-02-29T23:59:59+01:00Z"])
        assert(!validDate(v), v);
}

// Explicit editorial schema.org subtypes are article evidence too. Do not
// generalize from all creative works or discussion replies.
unittest {
    auto blog = extractFromHtml(`<script type="application/ld+json">{"@type":"BlogPosting","author":{"@type":"Person","name":"Local Reporter"},"headline":"Council report","datePublished":"2024-04-03"}</script>`);
    assert(blog.author.value == "Local Reporter");
    assert(blog.title.value == "Council report");
    assert(blog.date.value == "2024-04-03");
    auto news = extractFromHtml(`<script type="application/ld+json">{"@type":["CreativeWork","ReportageNewsArticle"],"author":"City Reporter"}</script>`);
    assert(news.author.value == "City Reporter");
    auto unrelated = extractFromHtml(`<script type="application/ld+json">[{"@type":"DiscussionForumPosting","author":"Commenter"},{"@type":"WebPage","author":"Site owner"},{"@type":"NotAnArticle","author":"Unrelated"}]</script>`);
    assert(unrelated.author.status == "absent");
    auto preferred = extractFromHtml(`<meta name="author" content="Named Author"><script type="application/ld+json">{"@type":"TechArticle","author":"Other Author"}</script>`);
    assert(preferred.author.value == "Named Author" && preferred.author.conflict);
}

// Choose the observed heading, rather than inventing a shortened title,
// only when its suffix is separately verified by explicit site metadata.
unittest {
    auto metadata = extractFromHtml(`<meta property="og:title" content="Council report | Local Gazette"><meta property="og:site_name" content="Local Gazette"><h1>Council report</h1>`);
    assert(metadata.title.value == "Council report");
    assert(metadata.title.rule == "h1:site-title-confirmed");
    assert(metadata.title.conflict);
    assert(metadata.title.candidates.length == 2);
    auto subtitle = extractFromHtml(`<meta property="og:title" content="Council report | Important context"><meta property="og:site_name" content="Local Gazette"><h1>Council report</h1>`);
    assert(subtitle.title.value == "Council report | Important context");
    auto noHeading = extractFromHtml(`<title>Council report | Local Gazette</title><meta property="og:site_name" content="Local Gazette">`);
    assert(noHeading.title.value == "Council report | Local Gazette");
    auto ambiguous = extractFromHtml(`<meta property="og:title" content="Council report | Local Gazette"><meta property="og:site_name" content="Local Gazette"><h1>Council report</h1><h1>Unrelated</h1>`);
    assert(ambiguous.title.value == "Council report | Local Gazette");
    auto conflicting = extractFromHtml(`<meta property="og:title" content="Council report | Local Gazette"><meta property="og:title" content="Other report"><meta property="og:site_name" content="Local Gazette"><h1>Council report</h1>`);
    assert(conflicting.title.status == "ambiguous");
}

// Scoped microdata is explicit evidence, but a commenter or nested
// unrelated Person must not become the article writer.
unittest {
    auto article = extractFromHtml(`<article itemscope itemtype="https://schema.org/NewsArticle"><span itemprop="author" itemscope itemtype="https://schema.org/Person"><meta itemprop="name" content="Local Writer"></span><div itemscope itemtype="https://schema.org/Comment"><span itemprop="author" itemscope itemtype="https://schema.org/Person"><span itemprop="name">Reader</span></span></div></article>`);
    assert(article.author.value == "Local Writer");
    assert(article.author.rule == "microdata:author-name");
    auto noArticle = extractFromHtml(`<div itemscope itemtype="http://schema.org/Comment"><span itemprop="author" itemscope itemtype="http://schema.org/Person"><span itemprop="name">Reader</span></span></div>`);
    assert(noArticle.author.status == "absent");
    auto nested = extractFromHtml(`<article itemscope itemtype="https://schema.org/Article"><span itemprop="author" itemscope itemtype="https://schema.org/Person"><span itemprop="name">Writer</span><span itemprop="worksFor" itemscope itemtype="https://schema.org/Organization"><span itemprop="name">Employer</span></span></span></article>`);
    assert(nested.author.value == "Writer");
    auto primary = extractFromHtml(`<meta name="author" content="Primary"><article itemscope itemtype="https://schema.org/Article"><span itemprop="author" itemscope itemtype="https://schema.org/Person"><span itemprop="name">Different</span></span></article>`);
    assert(primary.author.value == "Primary");
}

unittest {
    auto itemValuedName = extractFromHtml(`<article itemscope itemtype="https://schema.org/Article"><span itemprop="author" itemscope itemtype="https://schema.org/Person"><span itemprop="name" itemscope itemtype="https://schema.org/Organization">Employer name</span></span></article>`);
    assert(itemValuedName.author.status == "absent");
}

unittest {
    auto modified = extractFromHtml(`<meta property="article:published_time" content="2024-04-03"><meta property="article:modified_time" content="2024-04-05T11:03:01Z"><script type="application/ld+json">{"@type":"Article","dateModified":"2024-04-04"}</script>`);
    assert(modified.date.value == "2024-04-03");
    assert(modified.modifiedDate.value == "2024-04-05");
    assert(modified.modifiedDate.rule == "article:modified_time");
    assert(modified.modifiedDate.conflict);
    auto modifiedOnly = extractFromHtml(`<script type="application/ld+json">{"@type":"NewsArticle","dateModified":"2024-04-05"}</script>`);
    assert(modifiedOnly.date.status == "absent");
    assert(modifiedOnly.modifiedDate.value == "2024-04-05");
    assert(modifiedOnly.modifiedDate.rule == "ldjson:dateModified");
    auto unrelated = extractFromHtml(`<script type="application/ld+json">{"@type":"Comment","dateModified":"2024-04-05"}</script>`);
    assert(unrelated.modifiedDate.status == "absent");
    auto invalid = extractFromHtml(`<meta property="article:modified_time" content="2023-02-29">`);
    assert(invalid.modifiedDate.status == "invalid");
    string many = `<meta property="article:published_time" content="2024-04-03">`;
    foreach (_; 0 .. maxMetadataCandidates + 1)
        many ~= `<meta property="article:modified_time" content="2024-04-05">`;
    auto capped = extractFromHtml(many);
    assert(capped.modifiedDate.status == "overflow");
    assert(capped.modifiedDate.candidates.length == maxMetadataCandidates);
    assert(capped.date.value == "2024-04-03");
}

// The internal field must not leak into the frozen standalone v2 schema.
unittest {
    import domain.document : SourceLocator;
    auto id = DocumentId.from(SourceLocator("fixture:v1", "/tmp", "record"));
    auto before = extractFromHtml(`<head><meta property="article:published_time" content="2024-04-03"></head>`);
    auto after = extractFromHtml(`<head><meta property="article:published_time" content="2024-04-03"><meta property="article:modified_time" content="2024-04-05"></head>`);
    assert(after.modifiedDate.status == "selected");
    assert(serializeHtmlMetadata(id, before) == serializeHtmlMetadata(id, after));
}

// Explicit date properties in an editorial item are valid publication
// evidence when no head or JSON-LD publication date is available.
unittest {
    auto article = extractFromHtml(`<article itemscope itemtype="https://schema.org/NewsArticle"><meta itemprop="datePublished" content="2024-04-03T12:00:00+03:00"><meta itemprop="dateModified" content="2024-04-04"><div itemscope itemtype="https://schema.org/Comment"><time datetime="2024-04-05" itemprop="datePublished">5 April</time></div></article>`);
    assert(article.date.value == "2024-04-03");
    assert(article.date.rule == "microdata:datePublished");
    auto time = extractFromHtml(`<article itemscope itemtype="http://schema.org/Article"><time itemprop="datePublished" datetime="2024-04-05">Published</time></article>`);
    assert(time.date.value == "2024-04-05");
    auto nested = extractFromHtml(`<article itemscope itemtype="https://schema.org/Article"><div itemscope itemtype="https://schema.org/Comment"><meta itemprop="datePublished" content="2024-04-05"></div></article>`);
    assert(nested.date.status == "absent");
    auto itemValued = extractFromHtml(`<article itemscope itemtype="https://schema.org/Article"><meta itemscope itemtype="https://schema.org/Event" itemprop="datePublished" content="2024-04-05"></article>`);
    assert(itemValued.date.status == "absent");
    auto modifiedOnly = extractFromHtml(`<article itemscope itemtype="https://schema.org/Article"><meta itemprop="dateModified" content="2024-04-05"></article>`);
    assert(modifiedOnly.date.status == "absent");
    auto primary = extractFromHtml(`<meta property="article:published_time" content="2024-04-03"><article itemscope itemtype="https://schema.org/Article"><meta itemprop="datePublished" content="2024-04-05"></article>`);
    assert(primary.date.value == "2024-04-03");
}

// Explicitly published local date-times retain their written date. The
// general date key and modification fields still require a date or offset.
unittest {
    auto published = extractFromHtml(`<meta property="article:published_time" content="2024-02-29 23:59:59"><meta name="date" content="2024-03-01T12:00:00"><meta property="article:modified_time" content="2024-03-02 10:00:00">`);
    assert(published.date.value == "2024-02-29");
    assert(published.modifiedDate.status == "invalid");
    auto generic = extractFromHtml(`<meta name="date" content="2024-03-01T12:00:00">`);
    assert(generic.date.status == "invalid");
    auto ld = extractFromHtml(`<script type="application/ld+json">{"@type":"NewsArticle","datePublished":"2024-02-29T13:42","dateModified":"2024-03-02"}</script>`);
    assert(ld.date.value == "2024-02-29");
    assert(ld.modifiedDate.value == "2024-03-02");
    auto scoped = extractFromHtml(`<article itemscope itemtype="https://schema.org/Article"><time itemprop="datePublished" datetime="2024-02-29T13:42:30.1">Written date</time></article>`);
    assert(scoped.date.value == "2024-02-29");
    auto malformed = extractFromHtml(`<meta property="article:published_time" content="2024-02-30 25:00:00">`);
    assert(malformed.date.status == "invalid");
    foreach (invalid; ["2024-02-29T23:60", "2024-02-29T24:00", "2024-02-29T10:05:60",
        "2024-02-29T10:05.", "2024-02-29T10:05:00.", "2024-02-29T10:05:00.1x",
        "2024-02-29T10:05:00Z", "2024-02-29T10:05:00+01:00", "2024-02-29T10"])
        assert(!validLocalPublicationDate(invalid), invalid);
}

// Some publishers emit an explicitly named publication field in the
// document head without a surrounding microdata itemscope. Treat that
// narrow document-level metadata form as distinct from unscoped body dates.
unittest {
    auto head = extractFromHtml(`<head><meta itemprop="datePublished" content="2024-04-03T12:34:00Z"></head><body></body>`);
    assert(head.date.value == "2024-04-03");
    assert(head.date.rule == "head:datePublished");
    auto body = extractFromHtml(`<head></head><body><meta itemprop="datePublished" content="2024-04-03"></body>`);
    assert(body.date.status == "absent");
    auto comment = extractFromHtml(`<head></head><body><div itemscope itemtype="https://schema.org/Comment"><meta itemprop="datePublished" content="2024-04-03"></div></body>`);
    assert(comment.date.status == "absent");
    auto primary = extractFromHtml(`<head><meta itemprop="datePublished" content="2024-04-03"><meta property="article:published_time" content="2024-04-04"></head>`);
    assert(primary.date.value == "2024-04-04");
    auto conflict = extractFromHtml(`<head><meta itemprop="datePublished" content="2024-04-03"><meta itemprop="datePublished" content="2024-04-04"></head>`);
    assert(conflict.date.status == "ambiguous");
}

// An author reference names exactly the intended schema identity, never
// whichever conflicting definition happened to be last in the graph.
unittest {
    auto m = extractFromHtml(`<script type="application/ld+json">{"@graph":[` ~
        `{"@type":"NewsArticle","author":{"@id":"#a"}},` ~
        `{"@type":"Person","@id":"#a","name":"First Person"},` ~
        `{"@type":"Person","@id":"#a","name":"Other Person"}]}</script>`);
    assert(m.author.value.length == 0);
    m = extractFromHtml(`<script type="application/ld+json">{"@type":"NewsArticle",` ~
        `"author":[{"@type":"Person","name":"First Person"},{"@id":"#missing"}]}</script>`);
    assert(m.author.value.length == 0);
    m = extractFromHtml(`<script type="application/ld+json">{"@type":"NewsArticle",` ~
        `"author":{"@type":"Place","name":"Example City"}}</script>`);
    assert(m.author.value.length == 0);
    m = extractFromHtml(`<script type="application/ld+json">{"@type":"Comment","@graph":[` ~
        `{"@type":"NewsArticle","author":"Reader Name","headline":"Related story",` ~
        `"datePublished":"2025-01-01"}]}</script>`);
    assert(m.author.value.length == 0 && m.title.value.length == 0 && m.date.value.length == 0);
    m = extractFromHtml(`<script type="application/ld+json">{"@type":["NewsArticle","Comment"],` ~
        `"author":"Reader Name","headline":"Reader title"}</script>`);
    assert(m.author.value.length == 0 && m.title.value.length == 0);
}

// Explicit head metadata may use publication-specific aliases. The
// modification counterpart is a distinct field, never publication fallback.
unittest {
    auto m = extractFromHtml(`<meta name="FirstPublishedTime" content="2024-02-29-09:05:00">` ~
        `<meta name="LastModifiedTime" content="2024-03-02-10:06:00">`);
    assert(m.date.value == "2024-02-29" && m.modifiedDate.value == "2024-03-02");
    assert(m.date.rule == "meta:firstpublishedtime" && m.modifiedDate.rule == "meta:lastmodifiedtime");
    m = extractFromHtml(`<meta name="PubDate" content="2024-04-03">`);
    assert(m.date.value == "2024-04-03");
    m = extractFromHtml(`<meta name="dateModified" content="2024-04-04">`);
    assert(!m.date.value.length && m.modifiedDate.value == "2024-04-04");
    m = extractFromHtml(`<meta name="datePublished" content="2024-04-03">` ~
        `<meta name="publicationdate" content="2024-04-04">`);
    assert(m.date.status == "ambiguous" && !m.date.value.length);
    m = extractFromHtml(`<meta name="firstpublishedtime" content="2023-02-29-09:05:00">`);
    assert(!m.date.value.length);
    m = extractFromHtml(`<body><meta name="pubdate" content="2024-04-03"></body>`);
    assert(!m.date.value.length);
    m = extractFromHtml(`<meta name="pubdate" property="dateModified" content="2024-04-03">`);
    assert(!m.date.value.length && !m.modifiedDate.value.length);
    m = extractFromHtml(`<meta name="Űubdate" content="2024-04-03">`);
    assert(!m.date.value.length);
}

// OpenGraph article:author and JSON-LD identifiers may be profile links;
// the display-name field must not present an identifier as a person name.
unittest {
    auto m = extractFromHtml(`<meta property="article:author" content="https://example.invalid/author/one">`);
    assert(!m.author.value.length && m.author.invalidEvidence);
    m = extractFromHtml(`<meta property="article:author" content="https://example.invalid/author/one">` ~
        `<script type="application/ld+json">{"@type":"NewsArticle","author":{"@type":"Person","name":"Named Reporter"}}</script>`);
    assert(m.author.value == "Named Reporter" && m.author.rule == "ldjson:author");
    m = extractFromHtml(`<meta name="author" content="mailto:writer@example.invalid">`);
    assert(!m.author.value.length);
    m = extractFromHtml(`<script type="application/ld+json">{"@type":"NewsArticle","author":"#anonymous"}</script>`);
    assert(!m.author.value.length);
    m = extractFromHtml(`<meta property="article:author" content="Newsroom Team">`);
    assert(m.author.value == "Newsroom Team");
}

// Relative canonical links require explicit trusted source context. A source
// locator alone is not canonical evidence, and foreign/ambiguous bases or
// duplicate conflicting canonical links abstain.
unittest {
    enum source = "https://example.invalid:8443/archive/article?observed=1";
    import effects.html_tree : parseHtml;
    HtmlMetadata extract(string html, string url) {
        auto p = parseHtml(cast(const(ubyte)[])html);
        assert(p.isParsed);
        return extractHtmlMetadata(p.tree, url);
    }
    enum relative = `<link rel="canonical" href="/published/story?x=1">`;
    assert(extract(relative, source).url.value == "https://example.invalid:8443/published/story?x=1");
    assert(!extract(relative, "not-a-source").url.value.length);
    assert(!extract(relative, "https://name@example.invalid/").url.value.length);
    assert(!extract(relative, "https://[::1]/").url.value.length);
    assert(!extract(relative, "https://example.invalid:65536/").url.value.length);
    assert(!extract(relative, "https://example..invalid/").url.value.length);
    assert(!extract(relative, "https://-example.invalid/").url.value.length);
    assert(!extract(relative, "https://999.1.1.1/").url.value.length);
    assert(!extract(relative, "https://0x7f000001/").url.value.length);
    assert(!extract(relative, "https://0x7f.0.0.1/").url.value.length);
    assert(!extract(relative, "https://example.invalid/%zz").url.value.length);
    assert(extract(relative, "https://192.0.2.1:8443/").url.value ==
        "https://192.0.2.1:8443/published/story?x=1");
    assert(!extract(`<p>Unrelated</p>`, source).url.value.length);
    assert(!extract(`<link rel="canonical" href="//remote.invalid/a">`, source).url.value.length);
    assert(!extract(`<link rel="canonical" href="/path/../other">`, source).url.value.length);
    assert(!extract(`<link rel="canonical" href="/path/%2e%2E/other">`, source).url.value.length);
    assert(!extract(`<link rel="canonical" href="/a#section">`, source).url.value.length);
    assert(!extract(`<base href="https://remote.invalid/">` ~ relative, source).url.value.length);
    assert(!extract(`<base href="/directory/">` ~ relative, source).url.value.length);
    assert(extract(`<base href="https://example.invalid:8443/">` ~ relative, source).url.value ==
        "https://example.invalid:8443/published/story?x=1");
    assert(extract(relative ~ `<link rel="canonical" href="/different">`, source).url.status == "ambiguous");
}

// Structured page identity must identify the trusted captured document,
// with exactly one editorial entry in admitted head JSON-LD.
unittest {
    import effects.html_tree : parseHtml;
    enum source = "https://example.invalid/story?tracking=1";
    HtmlMetadata extract(string html) {
        auto p = parseHtml(cast(const(ubyte)[])html);
        return extractHtmlMetadata(p.tree, source);
    }
    enum trusted = `<script type="application/ld+json">{"@type":"NewsArticle","mainEntityOfPage":{"@type":"WebPage","@id":"https://example.invalid/story"}}</script>`;
    assert(extract(trusted).url.value == "https://example.invalid/story");
    foreach (html; [
        `<script type="application/ld+json">{"@type":"NewsArticle","mainEntityOfPage":"https://example.invalid/other"}</script>`,
        `<script type="application/ld+json">{"@type":"NewsArticle","mainEntityOfPage":"https://remote.invalid/story"}</script>`,
        `<script type="application/ld+json">{"@type":"Comment","@graph":[{"@type":"NewsArticle","mainEntityOfPage":"https://example.invalid/story"}]}</script>`,
        `<script type="application/ld+json">[{"@type":"NewsArticle","mainEntityOfPage":"https://example.invalid/story"},{"@type":"NewsArticle"}]</script>`,
        `<body>` ~ trusted ~ `</body>`,
        `<link rel="canonical" href="//remote.invalid/path">` ~ trusted])
        assert(!extract(html).url.value.length);
    assert(!extractFromHtml(trusted).url.value.length);
}

// Publisher and declared language are separate explicit metadata fields.
unittest {
    auto m = extractFromHtml(`<html lang="ar-SA"><head><meta property="og:site_name" content="Community Site">` ~
        `<meta name="publisher" content="Independent Publisher">` ~
        `<script type="application/ld+json">{"@type":"NewsArticle","inLanguage":"ar-sa",` ~
        `"publisher":{"@type":"Organization","name":"Independent Publisher"}}</script></head></html>`);
    assert(m.siteName.value == "Community Site" && m.publisherName.value == "Independent Publisher");
    assert(m.declaredLanguage.value == "ar-sa" && !m.declaredLanguage.conflict);
    m = extractFromHtml(`<html lang="en"><head><script type="application/ld+json">{"@type":"NewsArticle","inLanguage":"fr"}</script></head></html>`);
    assert(!m.declaredLanguage.value.length && m.declaredLanguage.conflict);
    m = extractFromHtml(`<meta property="article:publisher" content="https://example.invalid/publisher"><meta property="og:locale" content="ar_AR">`);
    assert(!m.publisherName.value.length && !m.declaredLanguage.value.length);
    m = extractFromHtml(`<script type="application/ld+json">{"@type":"NewsArticle","inLanguage":"Arabic","publisher":{"@type":"Place","name":"City"}}</script>`);
    assert(!m.publisherName.value.length && !m.declaredLanguage.value.length);
    m = extractFromHtml(`<body><script type="application/ld+json">{"@type":"NewsArticle","publisher":"Reader Publisher","inLanguage":"en"}</script></body>`);
    assert(!m.publisherName.value.length && !m.declaredLanguage.value.length);
    foreach (tag; ["ar", "zh-Hant-TW", "sr-Latn", "en-US-u-ca-gregory", "x-private", "en_US", "de_DE"])
        assert(declaredLanguageTag(tag).length);
    foreach (tag; ["Arabic", "en__US", "en--US", "en-x", "en-u", "en-07", "en-US-US"])
        assert(!declaredLanguageTag(tag).length);
}

unittest {
    import domain.document : SourceLocator;
    auto id = DocumentId.from(SourceLocator("fixture:v1", "source", "record"));
    auto metadata = extractFromHtml(`<html lang="en"><head><title>Title</title><meta name="publisher" content="Example Publisher"></head></html>`);
    auto wire = serializeHtmlMetadata(id, metadata);
    metadata.publisherName = MetadataField.init;
    metadata.declaredLanguage = MetadataField.init;
    assert(serializeHtmlMetadata(id, metadata) == wire);
}

// Reader-scoped author links/h-cards and nested editorial-shaped scripts
// inside an explicitly foreign discussion region are not article metadata.
unittest {
    enum article = `<article><p>Editorial body.</p>`;
    enum reader = `<span class="author"><span class="fn">Reader Name</span></span>` ~
        `<a rel="author" href="/reader">Reader Name</a>` ~
        `<script type="application/ld+json">{"@type":"NewsArticle","author":"Reader Name",` ~
        `"headline":"Reader Title","datePublished":"2024-04-02"}</script>`;
    foreach (scopeOpen; [`<section itemscope itemtype="https://schema.org/Comment">`,
            `<section itemscope itemtype="https://schema.org/Article https://schema.org/Comment">`,
            `<section class="comments">`, `<section id="comments">`]) {
        auto m = extractFromHtml(article ~ scopeOpen ~ reader ~ `</section></article>`);
        assert(!m.author.value.length && !m.title.value.length && !m.date.value.length);
    }
    auto m = extractFromHtml(article ~ `<span class="author"><span class="fn">Editorial Writer</span></span>` ~
        `<section class="comments">` ~ reader ~ `</section></article>`);
    assert(m.author.value == "Editorial Writer");
    m = extractFromHtml(`<section itemscope itemtype="https://schema.org/Comment"><article itemscope itemtype="https://schema.org/Article">` ~
        `<span itemprop="author" itemscope itemtype="https://schema.org/Person"><meta itemprop="name" content="Reader"/></span>` ~
        `<time itemprop="datePublished" datetime="2024-01-02"></time></article></section>`);
    assert(!m.author.value.length && !m.date.value.length);
}

// Independent review: explicit reader containers, non-editorial typed
// owners, and contradictory date roles must not perturb article authority.
unittest {
    enum reader = `<a rel="author" href="/reader">Reader</a><span class="author">Reader</span>`;
    foreach (opening; [`<div class="forum-thread">`, `<div class="forum">`, `<div class="wp-block-comments">`,
            `<div itemscope itemtype="https://schema.org/QAPage">`,
            `<div itemscope itemtype="https://schema.org/Question">`,
            `<div itemscope itemtype="https://schema.org/Product">`]) {
        auto m = extractFromHtml(`<body>` ~ opening ~ reader ~
            `<script type="application/ld+json">{"@type":"NewsArticle","author":"Reader","headline":"Reader Title","datePublished":"2024-04-01"}</script>` ~
            `</div></body>`);
        assert(!m.author.value.length && !m.title.value.length && !m.date.value.length);
    }
    enum editorial = `<title>Editorial Headline | Example Site</title><meta property="og:site_name" content="Example Site"><article><h1>Editorial Headline</h1>`;
    auto base = extractFromHtml(editorial ~ `</article>`);
    auto changed = extractFromHtml(editorial ~ `<section class="forum-thread"><h1>Reader Topic</h1></section></article>`);
    assert(base.title.value == "Editorial Headline" && changed.title.value == base.title.value);
    auto readerOnly = extractFromHtml(`<title>Reader Topic | Example Site</title><meta property="og:site_name" content="Example Site"><div class="forum"><h1>Reader Topic</h1></div>`);
    assert(readerOnly.title.value == "Reader Topic | Example Site");
    foreach (html; [
        `<meta name="datePublished" property="article:modified_time" content="2024-04-01">`,
        `<meta property="article:published_time" name="dateModified" content="2024-04-01">`,
        `<meta itemprop="datePublished" property="article:modified_time" content="2024-04-01">`,
        `<meta itemprop="datePublished dateModified" property="article:published_time" content="2024-04-01">`,
        `<meta name="date" property="article:modified_time" content="2024-04-01">`]) {
        auto m = extractFromHtml(html);
        assert(!m.date.value.length && !m.modifiedDate.value.length);
    }
    auto m = extractFromHtml(`<meta name="author" content="ftp://example.invalid/author">`);
    assert(!m.author.value.length);
}

// Fold exact reader markers (not substrings) and preserve type-compatible
// actor identity; a mixed Person/Organization is not a resolvable byline.
unittest {
    foreach (marker; ["COMMENTS", "commentlist", "messageList", "comments-list", "MESSAGE-LIST"]) {
        auto m = extractFromHtml(`<section class="` ~ marker ~ `"><span class="author">Reader</span></section>`);
        assert(!m.author.value.length);
    }
    auto m = extractFromHtml(`<div class="no-comments"><span class="author">Editorial Name</span></div>`);
    assert(m.author.value == "Editorial Name");
    m = extractFromHtml(`<script type="application/ld+json">{"@type":"NewsArticle","author":{"@type":["Person","Organization"],"name":"Conflicting Actor"}}</script>`);
    assert(!m.author.value.length);
    m = extractFromHtml(`<script type="application/ld+json">{"@type":"NewsArticle","author":{"@type":["Organization","NewsMediaOrganization"],"name":"Newsroom"}}</script>`);
    assert(m.author.value == "Newsroom");
    m = extractFromHtml(`<script type="application/ld+json">{"@graph":[{"@type":"NewsArticle","author":{"@id":"#a"}},` ~
        `{"@id":"#a","@type":"Person","name":"Same Name"},{"@id":"#a","@type":"Organization","name":"Same Name"}]}</script>`);
    assert(!m.author.value.length);
}

// The prior priority treats OpenGraph as the winner even when two independent
// literal source declarations agree. This opt-in changes only corroborated,
// bounded decoration cases and preserves the conflicting evidence.
unittest {
    enum head = `<head><title>Water services schedule</title><meta property="og:title" content="Utilities Water services schedule - Civic Information Portal"></head>`;
    enum body = `<main><h1>Water services schedule</h1><p>A source notice gives maintenance and affected communities.</p></main>`;
    auto prior = extractFromHtml(head ~ body);
    assert(prior.title.value == "Utilities Water services schedule - Civic Information Portal");
    auto revised = extractFromHtml(head ~ body, true);
    assert(revised.title.value == "Water services schedule");
    assert(revised.title.rule == "h1:document-title-confirmed" && revised.title.conflict);
    assert(revised.title.candidates.length == 3);
    foreach (negative; [
        `<h1>Different heading</h1>`,
        `<h1>Water services schedule</h1><h1>Another heading</h1>`,
        `<nav><h1>Water services schedule</h1></nav>`,
        `<div hidden><h1>Water services schedule</h1></div>`,
        `<div aria-hidden="true"><h1>Water services schedule</h1></div>`,
        `<div style="margin:0; display: none"><h1>Water services schedule</h1></div>`,
        `<div style="display:none ! important"><h1>Water services schedule</h1></div>`,
        `<div style="visibility: hidden!important"><h1>Water services schedule</h1></div>`,
        `<div style="margin:0; content-visibility: hidden !important"><h1>Water services schedule</h1></div>`,
        `<dialog><h1>Water services schedule</h1></dialog>`,
        `<details><h1>Water services schedule</h1></details>`,
        `<header><h1>Water services schedule</h1></header>`,
        `<div inert><h1>Water services schedule</h1></div>`,
        `<div role="dialog"><h1>Water services schedule</h1></div>`,
        `<div class="comments"><h1>Water services schedule</h1></div>`,
        `<h1>Water <span hidden>services</span> schedule</h1>`]) {
        auto m = extractFromHtml(head ~ negative, true);
        assert(m.title.value == prior.title.value);
    }
    auto unrelated = extractFromHtml(`<title>Water services schedule</title><meta property="og:title" content="Unrelated news"><h1>Water services schedule</h1>`, true);
    assert(unrelated.title.value == "Unrelated news");
}

unittest {
    import effects.html_tree : parseHtml;
    enum head = `<title>Civic schedule - Council services portal</title>`;
    foreach (href; ["/notice", "https://example.invalid/notice"]) {
        auto fixture = head ~ `<div><a href="` ~ href ~ `">Civic schedule</a></div><main><h1>Civic schedule</h1></main>`;
        auto parsed = parseHtml(cast(const(ubyte)[]) fixture);
        assert(parsed.isParsed);
        auto m = extractHtmlMetadata(parsed.tree, "https://example.invalid/notice", true);
        assert(m.title.value == "Civic schedule" && m.title.rule == "h1:self-link-title-confirmed");
        auto off = extractHtmlMetadata(parsed.tree, "https://example.invalid/notice");
        assert(off.title.value == "Civic schedule - Council services portal");
        auto noContext = extractHtmlMetadata(parsed.tree, null, true);
        assert(noContext.title.value == off.title.value);
    }
    foreach (sameWitness; [
        `<main><h1><a href="/notice">Civic schedule</a></h1></main>`,
        `<main><a href="/notice"><h1>Civic schedule</h1></a></main>`]) {
        auto parsed = parseHtml(cast(const(ubyte)[]) (head ~ sameWitness));
        assert(parsed.isParsed);
        auto m = extractHtmlMetadata(parsed.tree, "https://example.invalid/notice", true);
        assert(m.title.value == "Civic schedule - Council services portal");
    }
    foreach (negative; [
        `<a href="/related">Civic schedule</a>`,
        `<a href="https://elsewhere.invalid/notice">Civic schedule</a>`,
        `<div class="comments"><a href="/notice">Civic schedule</a></div>`,
        `<span hidden><a href="/notice">Civic schedule</a></span>`,
        `<a href="/notice">Civic <span hidden>schedule</span></a>`,
        `<a href="/notice">Unrelated label</a>`]) {
        auto fixture = head ~ negative ~ `<main><h1>Civic schedule</h1></main>`;
        auto parsed = parseHtml(cast(const(ubyte)[]) fixture);
        assert(parsed.isParsed);
        auto m = extractHtmlMetadata(parsed.tree, "https://example.invalid/notice", true);
        assert(m.title.value == "Civic schedule - Council services portal");
    }
}

// Explicit other-document identity cannot confer editorial metadata authority.
unittest {
    import effects.html_tree : parseHtml;
    enum head = `<head><title>Captured local report</title><script type="application/ld+json">`;
    enum tail = `</script></head><body><p>Captured substantive report.</p></body>`;
    enum foreign = `{"@type":"NewsArticle","mainEntityOfPage":"https://example.invalid/other","headline":"Other title","author":"Other writer","datePublished":"2026-01-01","dateModified":"2026-01-03","publisher":{"@type":"Organization","name":"Other publisher"},"inLanguage":"fa"}`;
    enum own = `{"@type":"NewsArticle","url":"https://example.invalid/capture","author":"Local writer","datePublished":"2026-02-01","dateModified":"2026-02-03","publisher":{"@type":"Organization","name":"Local publisher"},"inLanguage":"ar"}`;
    auto parsed = parseHtml(cast(const(ubyte)[])(head ~ "[" ~ foreign ~ "," ~ own ~ "]" ~ tail));
    auto old = extractHtmlMetadata(parsed.tree, "https://example.invalid/capture");
    auto m = extractHtmlMetadata(parsed.tree, "https://example.invalid/capture", true);
    assert(old.author.status == "ambiguous");
    assert(m.title.value == "Captured local report");
    assert(m.author.value == "Local writer" && m.date.value == "2026-02-01");
    assert(m.modifiedDate.value == "2026-02-03");
    assert(m.publisherName.value == "Local publisher" && m.declaredLanguage.value == "ar");
    assert(m.url.value == "https://example.invalid/capture");
    auto onlyForeign = parseHtml(cast(const(ubyte)[])(head ~ foreign ~ tail));
    // A lone mismatching locator is not definitive foreign ownership; the
    // capture and canonical identities may be alternate aliases. Preserve
    // prior explicit typed metadata rather than dropping known-correct fields.
    auto unresolved = extractHtmlMetadata(onlyForeign.tree, "https://example.invalid/capture", true);
    assert(unresolved.author.value == "Other writer");
    auto noContext = extractHtmlMetadata(onlyForeign.tree, null, true);
    assert(noContext.author.value == "Other writer"); // context omitted, no capture assertion

    enum aliasHtml = `<head><link rel="canonical" href="/canonical"><script type="application/ld+json">{"@type":"Article","mainEntityOfPage":"https://example.invalid/canonical","author":"Alias writer"}</script></head>`;
    auto aliasParsed = parseHtml(cast(const(ubyte)[])aliasHtml);
    auto knownAlias = extractHtmlMetadata(aliasParsed.tree, "https://example.invalid/capture", true);
    assert(knownAlias.author.value == "Alias writer" && knownAlias.url.value == "https://example.invalid/canonical");
    foreach (locators; [
        `"url":"https://remote.invalid/capture"`,
        `"mainEntityOfPage":{"@type":"Comment","@id":"https://example.invalid/capture"}`,
        `"url":"https://example.invalid/capture","mainEntityOfPage":"https://example.invalid/other"`]) {
        auto bad = parseHtml(cast(const(ubyte)[])(head ~ "[" ~ own ~ "," ~ `{"@type":"Article","author":"Foreign writer",` ~ locators ~ "}]" ~ tail));
        assert(extractHtmlMetadata(bad.tree, "https://example.invalid/capture", true).author.value == "Local writer");
    }
}

unittest {
    enum head = `<head><title>برنامج المياه | بوابة المدينة</title><meta name="description" content="برنامج المياه"></head>`;
    enum heading = `<h1>برنامج المياه</h1>`;
    auto old = extractFromHtml(head ~ "<main>" ~ heading ~ "</main>");
    auto m = extractFromHtml(head ~ "<main>" ~ heading ~ "</main>", true);
    assert(old.title.value == "برنامج المياه | بوابة المدينة");
    assert(m.title.value == "برنامج المياه" && m.title.rule == "h1:primary-description-confirmed");
    assert(m.title.conflict);
    foreach (negative; [
        head ~ "<div>" ~ heading ~ "</div>",
        `<title>برنامج المياه | بوابة المدينة</title>` ~ "<main>" ~ heading ~ "</main>",
        `<title>عنوان مختلف</title><meta name="description" content="برنامج المياه">` ~ "<main>" ~ heading ~ "</main>",
        head ~ `<main><div class="comments">` ~ heading ~ "</div></main>",
        head ~ "<main>" ~ heading ~ "<h1>Other heading</h1></main>",
        head ~ `<main style="display:none">` ~ heading ~ "</main>",
        `<title>برنامج المياه | بوابة المدينة</title><meta name="description" content="برنامج المياه"><meta name="description" content="Second description">` ~ "<main>" ~ heading ~ "</main>"
    ]) {
        auto prev = extractFromHtml(negative);
        auto revised = extractFromHtml(negative, true);
        assert(prev.title.value == revised.title.value);
    }
}

unittest {
    import effects.html_tree : parseHtml;
    enum head = `<head><link rel="canonical" href="/canon"><script type="application/ld+json">`;
    enum tail = `</script></head>`;
    enum main = `{"@type":"NewsArticle","mainEntityOfPage":{"@type":"WebPage","@id":"https://example.invalid/canon#webpage"},"url":"https://example.invalid/alternate-path","author":"Current writer"}`;
    enum other = `{"@type":"NewsArticle","mainEntityOfPage":"https://example.invalid/another","author":"Foreign writer"}`;
    auto parsed = parseHtml(cast(const(ubyte)[])(head ~ "[" ~ main ~ "," ~ other ~ "]" ~ tail));
    auto m = extractHtmlMetadata(parsed.tree, "https://example.invalid/capture", true);
    assert(m.author.value == "Current writer");
    assert(m.url.value == "https://example.invalid/canon");
    auto onlyFragment = parseHtml(cast(const(ubyte)[])`<script type="application/ld+json">{"@type":"NewsArticle","mainEntityOfPage":{"@id":"https://example.invalid/capture#webpage"},"author":"Current writer"}</script>`);
    auto fragment = extractHtmlMetadata(onlyFragment.tree, "https://example.invalid/capture", true);
    assert(fragment.author.value == "Current writer" && !fragment.url.value.length);
}

// A Report is an explicit Article subtype, unlike arbitrary CreativeWork
// or Event. Accept the structured role, never infer author/date from the
// government organization or the event itself.
unittest {
    enum report = `<script type="application/ld+json">{"@type":["Article","Report"],"headline":"城市水务报告","author":{"name":"撰写人"},"datePublished":"2025-04-03T11:30:00+08:00","dateModified":"2025-04-04T11:30:00+08:00","publisher":{"@type":"Organization","name":"Civic publisher"}}</script>`;
    auto old = extractFromHtml(report);
    auto m = extractFromHtml(report, true);
    assert(!old.author.value.length && !old.date.value.length);
    assert(m.title.value == "城市水务报告" && m.author.value == "撰写人");
    assert(m.date.value == "2025-04-03" && m.modifiedDate.value == "2025-04-04");
    assert(m.publisherName.value == "Civic publisher");
    foreach (type; [`"Event"`, `["Report","Comment"]`, `["Article","Report","Event"]`]) {
        auto negative = extractFromHtml(`<script type="application/ld+json">{"@type":` ~ type ~ `,"headline":"Foreign","author":"Other","datePublished":"2025-04-03"}</script>`, true);
        assert(!negative.author.value.length && !negative.date.value.length && !negative.title.value.length);
    }
}

unittest {
    enum heading = `<main><h1>تقرير المدينة</h1></main>`;
    enum head = `<head><title>تقرير المدينة | بوابة الأخبار</title><meta name="og:title" content="تقرير المدينة"></head>`;
    auto old = extractFromHtml(head ~ heading);
    auto newTitle = extractFromHtml(head ~ heading, true);
    assert(old.title.value == "تقرير المدينة | بوابة الأخبار");
    assert(newTitle.title.value == "تقرير المدينة" && newTitle.title.rule == "h1:explicit-social-title-confirmed");
    auto absent = extractFromHtml(`<meta name="twitter:title" content="تقرير المدينة">` ~ heading, true);
    assert(absent.title.value == "تقرير المدينة");
    auto ambiguous = extractFromHtml(`<meta property="og:title" content="تقرير المدينة"><meta property="og:title" content="Competing title">` ~ heading);
    assert(ambiguous.title.status == "ambiguous");
    auto resolved = extractFromHtml(`<meta property="og:title" content="تقرير المدينة"><meta property="og:title" content="Competing title">` ~ heading, true);
    assert(resolved.title.value == "تقرير المدينة" && resolved.title.conflict);
    foreach (negative; [
        head ~ `<div><h1>تقرير المدينة</h1></div>`,
        `<title>Unrelated title</title><meta name="og:title" content="تقرير المدينة">` ~ heading,
        `<title>تقرير المدينة | portal</title><meta name="og:title" content="تقرير المدينة"><meta name="twitter:title" content="Different title">` ~ heading,
        `<title>تقرير المدينة | portal</title><meta name="og:title" property="og:description" content="تقرير المدينة">` ~ heading,
        `<title>تقرير المدينة | portal</title><meta name="og:title" itemprop="author" content="تقرير المدينة">` ~ heading,
        `<title>تقرير المدينة | portal</title><meta name="og:title" http-equiv="refresh" content="تقرير المدينة">` ~ heading,
        `<title>تقرير المدينة | portal</title><meta name="description" itemprop="author" content="تقرير المدينة">` ~ heading,
        `<title>تقرير المدينة | portal</title><meta name="description" http-equiv="refresh" content="تقرير المدينة">` ~ heading,
        `<meta property="og:title" content="تقرير المدينة" itemprop="datePublished"><meta property="og:title" content="Competing title">` ~ heading,
        `<meta property="og:title" content="تقرير المدينة"><meta property="og:title" content="Competing title"><main><h1>تقرير المدينة</h1><h1>Second heading</h1></main>`
    ]) {
        assert(extractFromHtml(negative).title.value == extractFromHtml(negative, true).title.value);
    }
}

unittest {
    enum own = `"@type":"NewsArticle","headline":"Local report","author":{"@type":"Person","name":"Local writer"},"datePublished":"2026-02-01"`;
    foreach (context; [`"https://schema.org"`, `"http://www.schema.org/"`,
            `{"@vocab":"https://schema.org/","headline":"https://schema.org/headline"}`,
            `{"@vocab":"http://schema.org"}`,
            `["https://schema.org",{"custom":"https://example.invalid/extension"}]`]) {
        auto m = extractFromHtml(`<script type="application/ld+json">{"@context":` ~ context ~ "," ~ own ~ "}</script>", true);
        assert(m.author.value == "Local writer" && m.title.value == "Local report" && m.date.value == "2026-02-01");
    }
    foreach (context; [`"https://foreign.invalid/vocabulary"`, `null`,
            `["https://schema.org","https://foreign.invalid/vocabulary"]`,
            `{"@vocab":"https://foreign.invalid/"}`,
            `{"@vocab":"https://schema.org/unrelated"}`,
            `{"@vocab":"https://schema.org/","author":"https://foreign.invalid/actor"}`,
            `{"@vocab":"https://schema.org/","NewsArticle":"https://foreign.invalid/claim"}`,
            `["https://schema.org",{"@base":"https://foreign.invalid/"}]`,
            `["https://schema.org",{"@import":"https://foreign.invalid/context"}]`]) {
        auto fixture = `<script type="application/ld+json">{"@context":` ~ context ~ "," ~ own ~ "}</script>";
        assert(extractFromHtml(fixture).author.value == "Local writer");
        auto m = extractFromHtml(fixture, true);
        assert(!m.author.value.length && !m.title.value.length && !m.date.value.length);
    }
    auto graph = extractFromHtml(`<script type="application/ld+json">{"@context":"https://schema.org","@graph":[{"@type":"Article","author":{"@id":"person"}},{"@context":"https://foreign.invalid/","@type":"Person","@id":"person","name":"Foreign actor"}]}</script>`, true);
    assert(!graph.author.value.length);
    auto nested = extractFromHtml(`<script type="application/ld+json">{"@context":"https://schema.org","@type":"Article","author":{"@context":"https://foreign.invalid/","@type":"Person","name":"Foreign actor"},"headline":"Local report"}</script>`, true);
    assert(!nested.author.value.length && nested.title.value == "Local report");
    auto separate = extractFromHtml(`<script type="application/ld+json">{"@context":"https://foreign.invalid/","@type":"Article","publisher":"Other"}</script><script type="application/ld+json">{"@context":"https://schema.org","@type":"Article","publisher":{"@type":"Organization","name":"Local publisher"}}</script>`, true);
    assert(separate.publisherName.value == "Local publisher");
}

// A direct-head, unique article may reference a typed actor in another
// direct-head JSON-LD block. Identity alone never becomes a display name.
unittest {
    import effects.html_tree : parseHtml;
    enum article = `<script type="application/ld+json">{"@context":"https://schema.org","@type":"NewsArticle","headline":"Report title","author":{"@id":"#person"},"publisher":{"@id":"#organization"}}</script>`;
    enum actors = `<script type="application/ld+json">{"@context":"https://schema.org","@graph":[{"@type":"Person","@id":"#person","name":"Local writer"},{"@type":"Organization","@id":"#organization","name":"Independent publisher"}]}</script>`;
    auto tree = parseHtml(cast(const(ubyte)[]) ("<head>" ~ article ~ actors ~ "</head>")).tree;
    auto prior = extractHtmlMetadata(tree, null, true);
    assert(!prior.author.value.length && !prior.publisherName.value.length);
    auto candidate = extractHtmlMetadata(tree, null, true, true);
    assert(candidate.author.value == "Local writer" && candidate.publisherName.value == "Independent publisher");
    assert(candidate.author.rule == "ldjson:author" && candidate.publisherName.rule == "ldjson:publisher");
    foreach (body; [
        "<head>" ~ article ~ "</head><body>" ~ actors ~ "</body>",
        "<head>" ~ article ~ `<script type="application/ld+json">{"@context":"https://foreign.invalid","@type":"Person","@id":"#person","name":"Foreign writer"}</script>` ~ "</head>",
        "<head>" ~ article ~ actors ~ `<script type="application/ld+json">{malformed</script>` ~ "</head>",
        "<head>" ~ article ~ actors ~ `<script type="application/ld+json">{"@type":"Article","headline":"Other article"}</script>` ~ "</head>",
        "<head>" ~ article ~ actors ~ `<script type="application/ld+json">{"@type":"Person","@id":"#person","name":"Conflicting writer"}</script>` ~ "</head>"
    ]) {
        auto negative = parseHtml(cast(const(ubyte)[]) body).tree;
        auto m = extractHtmlMetadata(negative, null, true, true);
        assert(!m.author.value.length);
    }
    auto gated = extractHtmlMetadata(tree, null, false, true);
    assert(!gated.author.value.length && !gated.publisherName.value.length);
    enum localActor = `<head><script type="application/ld+json">{"@graph":[{"@type":"Article","publisher":{"@id":"#org"}},{"@type":"Organization","@id":"#org","name":"Local article publisher"}]}</script><script type="application/ld+json">{"@type":"Organization","@id":"#org","name":"Other display"}</script></head>`;
    auto localTree = parseHtml(cast(const(ubyte)[])localActor).tree;
    assert(extractHtmlMetadata(localTree, null, true, true).publisherName.value == "Local article publisher");
}

// The fixed evidence budget still bounds work and storage, but a fully
// observed explicit author tier survives unrelated weaker body overflow.
unittest {
    import effects.html_tree : parseHtml;
    string noise;
    foreach (i; 0 .. maxMetadataCandidates + 10)
        noise ~= `<span class="author">Other writer ` ~ i.to!string ~ "</span>";
    enum head = `<head><meta name="author" content="Local writer"></head>`;
    auto tree = parseHtml(cast(const(ubyte)[]) (head ~ "<body>" ~ noise ~ "</body>")).tree;
    auto prior = extractHtmlMetadata(tree, null, true);
    auto m = extractHtmlMetadata(tree, null, true, true);
    assert(prior.author.status == "overflow" && !prior.author.value.length);
    assert(m.author.status == "selected" && m.author.value == "Local writer");
    assert(m.author.rule == "author" && m.author.overflow && m.author.conflict);
    assert(m.author.candidates.length == maxMetadataCandidates);
    foreach (badHead; [
        `<head><meta name="author" itemprop="datePublished" content="Local writer"></head>`,
        `<head><meta name="author" http-equiv="refresh" content="Local writer"></head>`,
        `<head><meta name="author" content="Local writer"><meta name="Author" content="Other head writer"></head>`,
        `<head><meta name="author" content="Local writer"><meta name="author" content="/invalid-id"></head>`,
        `<head><meta name="author" content="Local writer"><meta name="author" content="Another writer"></head>`,
        "<head></head>"
    ]) {
        auto bad = parseHtml(cast(const(ubyte)[]) (badHead ~ "<body>" ~ noise ~ "</body>")).tree;
        assert(!extractHtmlMetadata(bad, null, true, true).author.value.length);
    }
    string saturatedHead;
    foreach (i; 0 .. maxMetadataCandidates + 1)
        saturatedHead ~= `<meta name="author" content="Head writer ` ~ i.to!string ~ `">`;
    auto saturated = parseHtml(cast(const(ubyte)[]) ("<head>" ~ saturatedHead ~ "</head>")).tree;
    auto overflow = extractHtmlMetadata(saturated, null, true, true);
    assert(overflow.author.status == "overflow" && !overflow.author.value.length);
}

// Explicit document-scoped Dublin Core roles cover civic/resource pages
// without confusing publisher/site, creator/author, or generic/event dates.
unittest {
    import effects.html_tree : parseHtml;
    enum source = `<head><title>Civic notice</title><meta name="DC.publisher" content="Civic authority"><meta property="og:site_name" content="Portal display"><meta name="dcterms.issued" content="2026-01-02T10:30:00+00:00"><meta name="DC.date.modified" content="2026-01-03"><meta name="DC.language" content="en-GB"><meta name="DC.creator" content="Resource creator"><meta name="DC.date" content="1999-01-01"></head>`;
    auto tree = parseHtml(cast(const(ubyte)[])source).tree;
    auto prior = extractHtmlMetadata(tree, null, true);
    assert(!prior.publisherName.value.length && !prior.date.value.length && !prior.modifiedDate.value.length);
    auto m = extractHtmlMetadata(tree, null, true, true);
    assert(m.publisherName.value == "Civic authority" && m.publisherName.rule == "dc:publisher");
    assert(m.siteName.value == "Portal display" && !m.author.value.length);
    assert(m.date.value == "2026-01-02" && m.modifiedDate.value == "2026-01-03");
    assert(m.declaredLanguage.value == "en-gb");
    foreach (bad; [
        `<meta name="DC.publisher" itemprop="author" content="Borrowed writer">`,
        `<meta name="DC.publisher" http-equiv="refresh" content="Unknown">`,
        `<meta name="DC.publisher" property="og:title" content="Another title">`,
        `<meta name="DC.publisher" content="/actor-id">`,
        `<meta name="dc.publisher" content="First"><meta name="dcterms.publisher" content="Second">`
    ]) {
        auto badTree = parseHtml(cast(const(ubyte)[])("<head>" ~ bad ~ "</head>")).tree;
        assert(!extractHtmlMetadata(badTree, null, true, true).publisherName.value.length);
    }
    auto contradictory = parseHtml(cast(const(ubyte)[])`<meta name="dcterms.issued" property="article:modified_time" content="2026-01-01">`).tree;
    auto rejected = extractHtmlMetadata(contradictory, null, true, true);
    assert(!rejected.date.value.length && !rejected.modifiedDate.value.length);
    auto conflictingMicrodata = parseHtml(cast(const(ubyte)[])`<meta name="DC.date.modified" itemprop="datePublished" content="2026-01-01">`).tree;
    auto rejectedMicrodata = extractHtmlMetadata(conflictingMicrodata, null, true, true);
    assert(!rejectedMicrodata.date.value.length && !rejectedMicrodata.modifiedDate.value.length);
    auto explicitPublisher = parseHtml(cast(const(ubyte)[])`<meta name="publisher" content="Article Publisher"><meta name="DC.publisher" content="Different Resource Publisher">`).tree;
    assert(extractHtmlMetadata(explicitPublisher, null, true, true).publisherName.value == "Article Publisher");
}

// Explicit scoped Article headline, not CSS or a publisher-specific title
// heuristic. Maintain prior/default profile and reject competing ownership.
unittest {
    import effects.html_tree : parseHtml;
    enum head = `<head><title>Local services update | Portal name</title></head>`;
    enum owned = `<main><article itemscope itemtype="https://schema.org/NewsArticle"><h1 itemprop="headline">Local services update</h1><p>Substantive source text.</p></article></main>`;
    auto parsed = parseHtml(cast(const(ubyte)[]) (head ~ owned)).tree;
    auto prior = extractHtmlMetadata(parsed, null, true);
    auto m = extractHtmlMetadata(parsed, null, true, true);
    assert(prior.title.value == "Local services update | Portal name");
    assert(m.title.value == "Local services update" && m.title.rule == "microdata:owned-headline-confirmed");
    assert(m.title.conflict);
    auto absent = parseHtml(cast(const(ubyte)[]) owned).tree;
    assert(extractHtmlMetadata(absent, null, true, true).title.value == "Local services update");
    foreach (bad; [
        `<aside><article itemscope itemtype="https://schema.org/NewsArticle"><h1 itemprop="headline">Local services update</h1></article></aside>`,
        `<main><h1>Local services update</h1><article itemscope itemtype="https://schema.org/NewsArticle"><meta itemprop="headline" content="Local services update"></article></main>`,
        `<main><article itemscope itemtype="https://schema.org/NewsArticle"><h1 itemprop="headline">Local services update</h1><meta itemprop="headline" content="Different title"></article></main>`,
        `<main><article itemscope itemtype="https://schema.org/NewsArticle"><h1 itemprop="author">Local services update</h1><meta itemprop="headline" content="Local services update"></article></main>`,
        `<main><article itemscope itemtype="https://schema.org/NewsArticle"><h1 itemprop="publisher">Local services update</h1><meta itemprop="headline" content="Local services update"></article></main>`,
        `<main><article itemscope itemtype="https://schema.org/NewsArticle"><h1 property="article:published_time">Local services update</h1><meta itemprop="headline" content="Local services update"></article></main>`,
        `<main><article itemscope itemtype="https://schema.org/NewsArticle"><h1>Local services update</h1><span hidden itemprop="headline">Local services update</span></article></main>`,
        `<main><article itemscope itemtype="https://schema.org/Product"><h1 itemprop="headline">Local services update</h1></article></main>`,
        `<main><article itemscope itemtype="https://schema.org/NewsArticle" itemprop="relatedLink"><h1 itemprop="headline">Local services update</h1></article></main>`,
        `<main><article itemscope itemtype="https://schema.org/NewsArticle" itemid="https://example.invalid/related"><h1 itemprop="headline">Local services update</h1></article></main>`,
        owned ~ `<main><article itemscope itemtype="https://schema.org/Article"><p>Competing source item</p></article></main>`
    ]) {
        auto negative = parseHtml(cast(const(ubyte)[]) (head ~ bad)).tree;
        auto no = extractHtmlMetadata(negative, "https://example.invalid/notice", true, true);
        assert(no.title.value == prior.title.value);
    }
}

// #685: Underscore BCP 47 language tags (e.g. de_DE -> de-de) and inline
// JSON-LD publisher extraction (WebPage.mainEntity, Organization subtypes,
// application/ld+json with charset parameter).
unittest {
    // Underscore language tag normalization
    auto m = extractFromHtml(`<html lang="de_DE"><head><title>Ferry</title></head></html>`);
    assert(m.declaredLanguage.value == "de-de" && !m.declaredLanguage.conflict);
    auto agree = extractFromHtml(`<html lang="de_DE"><head><script type="application/ld+json">` ~
        `{"@context":"https://schema.org","@type":"NewsArticle","inLanguage":"de-DE"}` ~
        `</script></head></html>`);
    assert(agree.declaredLanguage.value == "de-de" && !agree.declaredLanguage.conflict);
    assert(declaredLanguageTag("zh_Hant_TW") == "zh-hant-tw");
    assert(declaredLanguageTag("sr_Latn") == "sr-latn");
    assert(declaredLanguageTag("es_419") == "es-419");
    foreach (bad; ["en__US", "en_US-foo", "en-US_foo", "_en", "en_", "en_07", "en_US_US", "x_private", "en_u_ca_gregory"])
        assert(!declaredLanguageTag(bad).length, bad);

    // Inline JSON-LD Article.publisher.name via WebPage.mainEntity, Organization subtype, and parameterized type
    auto webPage = extractFromHtml(`<head><script type="application/ld+json">` ~
        `{"@context":"https://schema.org","@type":"WebPage","mainEntity":{"@type":"Article","publisher":{"@type":"Organization","name":"Harbor Gazette"}}}` ~
        `</script></head>`, true);
    assert(webPage.publisherName.value == "Harbor Gazette");

    auto govOrg = extractFromHtml(`<head><script type="application/ld+json; charset=utf-8">` ~
        `{"@context":"https://schema.org","@type":"Article","publisher":{"@type":"GovernmentOrganization","name":"Maritime Authority"}}` ~
        `</script></head>`, true);
    assert(govOrg.publisherName.value == "Maritime Authority");
}
