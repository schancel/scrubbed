/// Experimental source-owned structural evidence. A GFM rendering is not a
/// representation of the source grid: merged cells have one source anchor.
/// This module projects evidence only from an already selected region; it
/// never chooses ownership, appends editorial text, or changes legacy output.
module effects.html_ownership_projection;

import effects.html_source_image_reference : SourceLazyImageReference, sourceOwnedLazyImageFromFacts;
import effects.html_tree : HtmlTree, HtmlNodeKind, maxNodes;
import effects.html_tree_walk : attribute;
import effects.html_semantic_features : SemanticAnalysis, SemanticNodeFlag, analyzeSemanticHtml, semanticNoNode;
import effects.html_semantic_blocks : SemanticRegion, SemanticRegionKind;
import effects.html_metadata : MetadataField, extractHtmlMetadata, explicitOwnedArticleModificationDate;
import domain.document_metadata : maxStructuredSectionPayloadBytes;
import std.array : appender;
import std.conv : to;
import std.utf : validate, UTFException;

/// Additive experimental structured section; all indices are original
/// parsed preorder node ordinals, never durable publisher identifiers.
enum ownershipRegionSectionV1 = "ownership-region:v1";
enum ProjectionStatus : ubyte { projected, invalidSourceMap, limitExceeded }
struct ProjectionEvidence {
    ProjectionStatus status = ProjectionStatus.invalidSourceMap;
    string json;
}
private enum none = size_t.max;
private enum size_t maxGridColumns = 4096;
private enum size_t maxGridSlots = 262_144;
private enum size_t maxProjectedAnchors = 8192;
private enum size_t maxProjectedBlocks = 8192;
private enum size_t maxProjectedTables = 256;
private enum size_t maxAnchorTextBytes = 64 * 1024;

/// A region map is a source-ordered physical projection, not a set of
/// approximate or synthesized matches. Validate the complete mapped node
/// payload and direct parent edge, not just source indices.
private bool validMap(const ref HtmlTree source, const ref SemanticAnalysis facts,
        const ref SemanticRegion region, ref size_t[] retained) pure {
    if (!facts.valid || facts.nodes.length != source.nodes.length ||
            source.nodes.length > maxNodes ||
            region.tree.nodes.length != region.sourceNodes.length ||
            !region.sourceNodes.length || region.sourceRoot >= source.nodes.length ||
            region.sourceNodes[0] != region.sourceRoot)
        return false;
    // Facts are borrowed from the exact source tree. Check their range/
    // ancestry shape before any traversal to fail closed on invalid input.
    foreach (i, ref const f; facts.nodes) {
        if (f.subtreeEnd <= i || f.subtreeEnd > source.nodes.length) return false;
        auto p = source.nodes[i].parentIndex;
        if (p != none && (p >= i || facts.nodes[p].subtreeEnd < f.subtreeEnd)) return false;
    }
    if (source.nodes[region.sourceRoot].kind != HtmlNodeKind.element ||
            facts.nodes[region.sourceRoot].has(SemanticNodeFlag.hidden)) return false;
    retained = new size_t[source.nodes.length];
    retained[] = none;
    foreach (i, src; region.sourceNodes) {
        if (src >= source.nodes.length || (i && src <= region.sourceNodes[i-1])) return false;
        const ref a = source.nodes[src];
        const ref b = region.tree.nodes[i];
        if (a.kind != b.kind || a.name != b.name || a.text != b.text || a.attributes != b.attributes)
            return false;
        if (!i) {
            if (b.parentIndex != none) return false;
        } else if (b.parentIndex >= i || region.sourceNodes[b.parentIndex] != a.parentIndex)
            return false;
        retained[src] = i;
    }
    return true;
}

private string structureRole(string name) pure {
    switch (name) {
        case "p": return "paragraph";
        case "h1": case "h2": case "h3": case "h4": case "h5": case "h6": return "heading";
        case "ul": case "ol": case "dl": return "list";
        case "li": case "dt": case "dd": return "list-item";
        case "blockquote": case "q": return "quotation";
        case "pre": case "code": return "code";
        case "figure": return "figure";
        case "figcaption": case "caption": return "caption";
        case "img": return "image";
        case "table": return "table";
        default: return null;
    }
}

private struct Anchor {
    size_t node;
    size_t rowNode;
    size_t groupNode;
    size_t row = none;
    size_t column = none;
    size_t rowSpan = 1;
    size_t columnSpan = 1;
    size_t effectiveRows = none;
    bool header;
    bool textComplete = true;
    string text;
}
private struct SourceRow {
    size_t node;
    size_t group = none;
    size_t[] anchors;
}
private struct Grid {
    string status = "complete";
    size_t root;
    size_t[] captions;
    size_t rows;
    size_t columns;
    Anchor[] anchors;
}

private bool space(char c) pure nothrow @nogc {
    return c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f';
}
// Declare only valid, explicitly bounded numerals. The HTML renderer's
// forgiving fallback is useful for Markdown; it is not evidence of a valid
// source geometry, so malformed spans leave the geometry unknown here.
private bool span(string raw, bool present, size_t maximum, bool allowZero, ref size_t value) pure {
    if (!present) { value = 1; return true; }
    while (raw.length && space(raw[0])) raw = raw[1..$];
    while (raw.length && space(raw[$-1])) raw = raw[0..$-1];
    if (!raw.length) return false;
    if (raw[0] == '+') raw = raw[1..$];
    if (!raw.length) return false;
    size_t result;
    foreach (char c; raw) {
        if (c < '0' || c > '9') return false;
        auto digit = cast(size_t)(c-'0');
        if (result > (maximum-digit)/10) return false;
        result = result*10+digit;
    }
    if (!allowZero && !result) return false;
    value = result;
    return true;
}

// Row groups are direct table children (Lexbor inserts tbody for implied
// rows); nested table rows are a separate grid. Unknown markup is not
// promoted into a row group solely because it encloses a tr.
private bool rowGroup(const ref HtmlTree source, size_t table, size_t row,
        ref size_t group) pure {
    size_t parent = source.nodes[row].parentIndex;
    if (parent == table) { group = table; return true; }
    if (parent == none || parent >= row) return false;
    auto tag = source.nodes[parent].name;
    if ((tag == "thead" || tag == "tbody" || tag == "tfoot") &&
        source.nodes[parent].parentIndex == table) { group = parent; return true; }
    return false;
}

private bool textBlock(string name) pure {
    switch (name) {
        case "p": case "div": case "li": case "dt": case "dd":
        case "blockquote": case "h1": case "h2": case "h3": case "h4":
        case "h5": case "h6": case "pre": case "section": case "article":
        case "figure": case "figcaption": case "address": return true;
        default: return false;
    }
}
private bool captureText(const ref HtmlTree source, const ref SemanticAnalysis facts,
        const size_t[] retained, ref Anchor a) pure {
    auto bytes = appender!string;
    size_t priorBlock = none;
    bool pendingSeparator;
    for (size_t i = a.node+1; i < facts.nodes[a.node].subtreeEnd;) {
        const ref node = source.nodes[i];
        if (facts.nodes[i].has(SemanticNodeFlag.hidden)) {
            i = facts.nodes[i].subtreeEnd;
            continue;
        }
        if (node.name == "table") {
            // A nested grid owns its own anchors. Preserve the explicit
            // block boundary without borrowing nested table text.
            pendingSeparator = true;
            i = facts.nodes[i].subtreeEnd;
            continue;
        }
        if (node.name == "br" || node.name == "hr") {
            if (retained[i] != none) pendingSeparator = true;
            else a.textComplete = false;
        }
        if (node.kind == HtmlNodeKind.text) {
            if (retained[i] == none) a.textComplete = false;
            else if (node.text.length) {
                size_t block = a.node;
                for (size_t p = node.parentIndex; p != a.node; p = source.nodes[p].parentIndex)
                    if (textBlock(source.nodes[p].name)) { block = p; break; }
                bool separated = bytes.data.length && (pendingSeparator || priorBlock != block) &&
                    !space(bytes.data[$-1]) && !space(node.text[0]);
                if (node.text.length + (separated ? 1 : 0) > maxAnchorTextBytes-bytes.data.length) return false;
                if (separated) bytes.put(' ');
                bytes.put(node.text);
                priorBlock = block;
                pendingSeparator = false;
            }
        }
        ++i;
    }
    a.text = bytes.data;
    return true;
}

private bool grid(const ref HtmlTree source, const ref SemanticAnalysis facts,
        const size_t[] retained, size_t root, ref Grid result, ref size_t anchorCount,
        bool geometryOnly = false) pure {
    result.root = root;
    SourceRow[] rows;
    bool incomplete;
    bool malformed;
    for (size_t i = root+1; i < facts.nodes[root].subtreeEnd;) {
        const ref node = source.nodes[i];
        if (node.name == "table") { i = facts.nodes[i].subtreeEnd; continue; }
        if (node.kind != HtmlNodeKind.element) { ++i; continue; }
        if (node.name == "caption" && node.parentIndex == root) {
            if (!geometryOnly && retained[i] != none && !facts.nodes[i].has(SemanticNodeFlag.hidden)) result.captions ~= i;
        }
        if (node.name != "tr") { ++i; continue; }
        SourceRow row;
        row.node = i;
        if (!rowGroup(source, root, i, row.group)) malformed = true;
        if ((!geometryOnly && retained[i] == none) || facts.nodes[i].has(SemanticNodeFlag.hidden)) incomplete = true;
        for (size_t j = i+1; j < facts.nodes[i].subtreeEnd; j = facts.nodes[j].subtreeEnd) {
            const ref cell = source.nodes[j];
            if (cell.parentIndex != i || (cell.name != "td" && cell.name != "th")) continue;
            if ((!geometryOnly && retained[j] == none) || facts.nodes[j].has(SemanticNodeFlag.hidden)) { incomplete = true; continue; }
            if (++anchorCount > maxProjectedAnchors) return false;
            Anchor a;
            a.node = j; a.rowNode = i; a.groupNode = row.group;
            a.header = cell.name == "th";
            bool rowSpanPresent, colSpanPresent;
            foreach (ref const attr; cell.attributes) {
                rowSpanPresent |= attr.name == "rowspan";
                colSpanPresent |= attr.name == "colspan";
            }
            if (!span(attribute(cell, "rowspan"), rowSpanPresent, 65534, true, a.rowSpan)) {
                a.rowSpan = none; malformed = true;
            }
            if (!span(attribute(cell, "colspan"), colSpanPresent, 1000, false, a.columnSpan)) {
                a.columnSpan = none; malformed = true;
            }
            if (!geometryOnly && !captureText(source, facts, retained, a)) return false;
            row.anchors ~= result.anchors.length;
            result.anchors ~= a;
        }
        rows ~= row;
        i = facts.nodes[i].subtreeEnd;
    }
    if (incomplete || malformed) {
        result.status = malformed ? "ambiguous" : "incomplete";
        return true;
    }
    result.rows = rows.length;
    size_t[] occupiedUntil;
    size_t groupEnd;
    foreach (r, row; rows) {
        if (r == groupEnd) {
            groupEnd = r+1;
            while (groupEnd < rows.length && rows[groupEnd].group == row.group) ++groupEnd;
        }
        size_t col;
        foreach (index; row.anchors) {
            ref a = result.anchors[index];
            while (col < occupiedUntil.length && occupiedUntil[col] > r) ++col;
            if (col > maxGridColumns || a.columnSpan > maxGridColumns-col ||
                col+a.columnSpan > maxGridSlots/rows.length) {
                result.status = "bounded";
                break;
            }
            auto finish = col+a.columnSpan;
            if (finish > occupiedUntil.length) occupiedUntil.length = finish;
            auto available = groupEnd-r;
            auto extent = !a.rowSpan || a.rowSpan > available ? available : a.rowSpan;
            foreach (slot; col..finish) {
                if (occupiedUntil[slot] > r) { result.status = "ambiguous"; break; }
                occupiedUntil[slot] = r+extent;
            }
            if (result.status != "complete") break;
            a.row = r; a.column = col; a.effectiveRows = extent;
            if (finish > result.columns) result.columns = finish;
            col = finish;
        }
        if (result.status != "complete") break;
    }
    // Never serialize a partial grid as complete geometry. Preserve source
    // anchors and text even if the grid is malformed or exceeds bounds.
    if (result.status != "complete") {
        result.rows = result.columns = 0;
        foreach (ref a; result.anchors) a.row = a.column = a.effectiveRows = none;
    }
    return true;
}

/// Trusted source-owned geometry witness for a narrow missing native
/// scope=col header repair. This computes physical source geometry only;
/// it is not an emitted grid, does not expand the selected map, and never
/// licenses a header solely because some unrelated cell was retained.
/// A malformed, hidden, bounded or incomplete source grid earns no scope
/// witness. The caller independently proves each retained body cell's path
/// and each candidate header's source ownership and visibility.
package bool sourceTableColumnWitnessesFromFacts(const ref HtmlTree source,
        const ref SemanticAnalysis facts, size_t table,
        scope const(bool)[] retainedData, scope bool[] witnessedHeaders) pure {
    if (!facts.valid || source.nodes.length != facts.nodes.length ||
            source.nodes.length != retainedData.length || source.nodes.length != witnessedHeaders.length ||
            table >= source.nodes.length || source.nodes[table].name != "table" ||
            source.nodes[table].kind != HtmlNodeKind.element ||
            facts.nodes[table].has(SemanticNodeFlag.hidden) ||
            facts.nodes[table].subtreeEnd <= table || facts.nodes[table].subtreeEnd > source.nodes.length)
        return false;
    Grid structure;
    size_t anchors;
    if (!grid(source,facts,null,table,structure,anchors,true) || structure.status != "complete") return false;
    auto covered = new bool[structure.columns];
    foreach (const ref a; structure.anchors) {
        if (!retainedData[a.node]) continue;
        if (a.header && (a.groupNode == none || source.nodes[a.groupNode].name != "tbody" ||
                attribute(source.nodes[a.node],"scope") != "row")) continue;
        covered[a.column .. a.column+a.columnSpan] = true;
    }
    foreach (const ref a; structure.anchors)
        if (a.header && a.columnSpan == 1 && covered[a.column]) witnessedHeaders[a.node] = true;
    return true;
}

/// Explicit source geometry proof for a native table whose first physical
/// tbody row is its column header row rather than a separate thead. This
/// says nothing about page/region ownership; the caller must independently
/// establish the same source document and exact safe retained map.
///
/// Every substantive body anchor occupies a declared column; empty trailing
/// physical padding cells are preserved, never promoted into labelled
/// columns. A blank native corner is permitted only when every body row
/// supplies a visible explicit same-row source header in that column.
package bool sourceTableScopedHeaderRowFromFacts(const ref HtmlTree source,
        const ref SemanticAnalysis facts, size_t table) pure {
    if (!facts.valid || source.nodes.length != facts.nodes.length ||
            table >= source.nodes.length || source.nodes[table].name != "table" ||
            source.nodes[table].kind != HtmlNodeKind.element ||
            facts.nodes[table].has(SemanticNodeFlag.hidden) ||
            facts.nodes[table].subtreeEnd <= table || facts.nodes[table].subtreeEnd > source.nodes.length)
        return false;
    // Geometry only: no selected-output score is awarded until the caller
    // actually retains every source anchor and the exact map is emitted.
    Grid structure;
    size_t anchors;
    if (!grid(source,facts,null,table,structure,anchors,true) ||
            structure.status!="complete" || structure.rows<2 || structure.columns<2) return false;
    bool meaningful(size_t root) pure {
        import std.uni : isWhite;
        foreach (i;root+1 .. facts.nodes[root].subtreeEnd) {
            if (facts.nodes[i].has(SemanticNodeFlag.hidden)) continue;
            const ref node=source.nodes[i];
            if (node.kind==HtmlNodeKind.text) {
                try {
                    foreach (dchar c;node.text) if (!isWhite(c)) return true;
                } catch (UTFException) { return true; }
            } else {
                // An image, embedded expression or linked nontext item
                // is not independently proven empty padding.
                foreach (tag;["img","picture","svg","math","object","embed","iframe","canvas",
                             "video","audio","input","button","table"])
                    if (node.name==tag) return true;
                if (node.name=="a" && attribute(node,"href").length) return true;
            }
        }
        return false;
    }
    // Header values are source attributes, not inferred by cell position.
    bool scopeMatches(string value,string expected) pure nothrow @nogc {
        if (value.length!=expected.length) return false;
        foreach(i,c;value) {
            char lower=c>='A' && c<='Z'?cast(char)(c+('a'-'A')):c;
            if (lower!=expected[i]) return false;
        }
        return true;
    }
    size_t headerWidth, labels;
    bool corner;
    foreach (const ref a;structure.anchors) {
        if (a.row!=0) break;
        if (!a.header || a.groupNode==none || source.nodes[a.groupNode].name!="tbody" ||
                !scopeMatches(attribute(source.nodes[a.node],"scope"),"col") ||
                a.rowSpan!=1 || a.columnSpan!=1 || a.column!=headerWidth) return false;
        bool substantive=meaningful(a.node);
        if (!substantive) {
            if (a.column!=0 || corner) return false;
            corner=true;
        } else ++labels;
        ++headerWidth;
    }
    if (headerWidth<2 || labels<2) return false;
    auto covered=new bool[headerWidth];
    auto rowData=new bool[structure.rows];
    auto rowLabels=new bool[structure.rows];
    foreach (const ref a;structure.anchors) {
        if (!a.row) continue;
        if (a.groupNode==none || source.nodes[a.groupNode].name!="tbody") return false;
        const content=meaningful(a.node);
        const finish=a.column+a.columnSpan;
        if (finish>headerWidth) {
            // Native ragged tables can have source-authored blank padding
            // beyond the last explicit header. Do not infer its meaning,
            // and do not admit meaningful or spanning unlabelled cells.
            if (content || a.header || a.column<headerWidth ||
                    a.columnSpan!=1 || a.rowSpan!=1) return false;
            continue;
        }
        if (a.header) {
            if (!scopeMatches(attribute(source.nodes[a.node],"scope"),"row") ||
                    a.column!=0 || a.columnSpan!=1 || a.rowSpan!=1 || !content) return false;
            rowLabels[a.row]=true;
        } else {
            if (corner && a.column==0) return false;
            if (content) rowData[a.row]=true;
        }
        covered[a.column..finish]=true;
    }
    foreach (v;covered) if (!v) return false;
    foreach (row;1..structure.rows)
        if (!rowData[row] || (corner && !rowLabels[row])) return false;
    return true;
}

private struct JsonBuffer {
    string value;
    bool over;
    void put(string s) pure {
        if (over) return;
        if (s.length > maxStructuredSectionPayloadBytes-value.length) { over = true; return; }
        value ~= s;
    }
    void number(size_t n) pure { put(n == none ? "null" : n.to!string); }
    void boolean(bool b) pure { put(b ? "true" : "false"); }
    void quoted(string s) pure {
        // The native source decoder owns valid UTF-8. Reject inconsistent
        // library inputs rather than emitting invalid JSON or invented text.
        try validate(s); catch (UTFException) { over = true; return; }
        put("\"");
        size_t start;
        immutable hex = "0123456789abcdef";
        foreach (i, char c; s) {
            if (c != '"' && c != '\\' && cast(ubyte)c >= 0x20) continue;
            put(s[start..i]);
            if (c == '"') put("\\\"");
            else if (c == '\\') put("\\\\");
            else put("\\u00"~hex[(cast(ubyte)c)>>4]~hex[(cast(ubyte)c)&15]);
            start = i+1;
        }
        put(s[start..$]); put("\"");
    }
    void field(string key) pure { quoted(key); put(":"); }
}
private void gridJson(ref JsonBuffer outbuf, const ref Grid g) pure {
    outbuf.put(`{"tableNode":`); outbuf.number(g.root);
    outbuf.put(`,"status":`); outbuf.quoted(g.status);
    outbuf.put(`,"rows":`); outbuf.number(g.status == "complete" ? g.rows : none);
    outbuf.put(`,"columns":`); outbuf.number(g.status == "complete" ? g.columns : none);
    outbuf.put(`,"captionNodes":[`);
    foreach (i, n; g.captions) { if (i) outbuf.put(","); outbuf.number(n); }
    outbuf.put(`],"anchors":[`);
    foreach (i, ref const a; g.anchors) {
        if (i) outbuf.put(",");
        outbuf.put(`{"cellNode":`); outbuf.number(a.node);
        outbuf.put(`,"rowNode":`); outbuf.number(a.rowNode);
        outbuf.put(`,"rowGroupNode":`); outbuf.number(a.groupNode);
        outbuf.put(`,"row":`); outbuf.number(a.row);
        outbuf.put(`,"column":`); outbuf.number(a.column);
        outbuf.put(`,"declaredRowSpan":`); outbuf.number(a.rowSpan);
        outbuf.put(`,"declaredColumnSpan":`); outbuf.number(a.columnSpan);
        outbuf.put(`,"effectiveRowSpan":`); outbuf.number(a.effectiveRows);
        outbuf.put(`,"header":`); outbuf.boolean(a.header);
        outbuf.put(`,"ownedTextComplete":`); outbuf.boolean(a.textComplete);
        outbuf.put(`,"text":`); outbuf.quoted(a.text); outbuf.put("}");
        if (outbuf.over) break;
    }
    outbuf.put("]}");
}

// Region-level metadata is *not* the parent document's source metadata.
// Require owned typed article properties, and reuse the existing strict
// metadata extractor and role guards. A region without explicit authority
// keeps null rather than inheriting reader/contextual/foreign evidence.
private bool typedArticle(const ref HtmlTree tree) pure {
    if (!tree.nodes.length || tree.nodes[0].name != "article") return false;
    auto item = attribute(tree.nodes[0], "itemtype");
    return item == "https://schema.org/NewsArticle" || item == "https://schema.org/Article" ||
        item == "http://schema.org/NewsArticle" || item == "http://schema.org/Article";
}
private bool hasScope(const ref HtmlTree tree, size_t i) pure {
    foreach (ref const attr; tree.nodes[i].attributes) if (attr.name == "itemscope") return true;
    return false;
}
private bool sourceArticleAuthority(const ref HtmlTree source, const ref SemanticAnalysis facts,
        size_t root) pure {
    if (facts.nodes[root].nearestDiscussion != semanticNoNode ||
            facts.nodes[root].nearestReply != semanticNoNode) return false;
    for (size_t p = source.nodes[root].parentIndex; p != none; p = source.nodes[p].parentIndex) {
        auto name = source.nodes[p].name;
        if (name == "article" || name == "aside" || name == "nav" || name == "blockquote" ||
                name == "li" || name == "td" || name == "th" || name == "q") return false;
        if (hasScope(source,p)) {
            auto typ = attribute(source.nodes[p],"itemtype");
            if (typ != "https://schema.org/WebPage" && typ != "http://schema.org/WebPage" &&
                    typ != "https://schema.org/WebSite" && typ != "http://schema.org/WebSite") return false;
        }
    }
    return true;
}
private bool localContext(const ref HtmlTree tree, size_t i, bool author) pure {
    if (i >= tree.nodes.length) return false;
    for (size_t p = i; p != none; p = tree.nodes[p].parentIndex) {
        auto name = tree.nodes[p].name;
        if (name == "p" || name == "blockquote" || name == "q" || name == "li" ||
            name == "caption" || name == "figcaption" || name == "aside" || name == "td" ||
            name == "th" || name == "nav" || (p && name == "article")) return false;
        if (p && hasScope(tree,p) && !(author && attribute(tree.nodes[p],"itemprop") == "author"))
            return false;
    }
    return true;
}
private void localField(ref JsonBuffer outbuf, const ref SemanticRegion region,
        const ref SemanticAnalysis facts, const size_t[] retained, const ref MetadataField f, string requiredRule, bool author=false) pure {
    if (f.status != "selected" || f.conflict || f.invalidEvidence || f.overflow ||
            f.rule != requiredRule || !f.value.length || !localContext(region.tree, f.node, author) ||
            facts.nodes[region.sourceNodes[f.node]].has(SemanticNodeFlag.hidden)) {
        outbuf.put("null"); return;
    }
    if (author) {
        auto origin = region.sourceNodes[f.node];
        // A visible name whose retained text may depend on hidden or
        // pruned descendants is not independently established here.
        for (size_t i=origin+1; i<facts.nodes[origin].subtreeEnd; ++i) {
            if (facts.nodes[i].has(SemanticNodeFlag.hidden) || retained[i] == none) { outbuf.put("null"); return; }
        }
    }
    outbuf.put(`{"value":`); outbuf.quoted(f.value);
    outbuf.put(`,"rule":`); outbuf.quoted(f.rule);
    outbuf.put(`,"sourceNode":`); outbuf.number(region.sourceNodes[f.node]); outbuf.put("}");
}

// Trusted effects-only seam: facts must have been computed from this exact
// immutable source. External consumers use the recomputing public overload.
package ProjectionEvidence projectRegionEvidenceFromFacts(const ref HtmlTree source, const ref SemanticAnalysis facts,
        const ref SemanticRegion region, scope const(SourceLazyImageReference)[] lazyImages = null) pure {
    size_t[] retained;
    if (!validMap(source, facts, region, retained)) return ProjectionEvidence.init;
    JsonBuffer outbuf;
    outbuf.put(`{"version":"`~ownershipRegionSectionV1~`","role":`);
    outbuf.quoted(region.kind.to!string);
    outbuf.put(`,"ownerRoot":`); outbuf.number(region.sourceRoot);
    outbuf.put(`,"selection":`); outbuf.quoted(region.compatibilityFallback ? "compatibility-fallback" : "owned-region");
    outbuf.put(`,"structuralNodes":[`);
    size_t blocks;
    foreach (i; region.sourceNodes) {
        auto role = structureRole(source.nodes[i].name);
        if (!role.length || source.nodes[i].kind != HtmlNodeKind.element ||
                facts.nodes[i].has(SemanticNodeFlag.hidden)) continue;
        if (++blocks > maxProjectedBlocks) return ProjectionEvidence(ProjectionStatus.limitExceeded);
        if (blocks > 1) outbuf.put(",");
        outbuf.put(`{"node":`); outbuf.number(i); outbuf.put(`,"role":`); outbuf.quoted(role);
        outbuf.put(`,"sourceTag":`); outbuf.quoted(source.nodes[i].name); outbuf.put("}");
    }
    outbuf.put(`],"tables":[`);
    size_t tables, anchors;
    foreach (i; region.sourceNodes) {
        if (source.nodes[i].name != "table" || source.nodes[i].kind != HtmlNodeKind.element ||
                facts.nodes[i].has(SemanticNodeFlag.hidden)) continue;
        if (++tables > maxProjectedTables) return ProjectionEvidence(ProjectionStatus.limitExceeded);
        Grid g;
        if (!grid(source, facts, retained, i, g, anchors)) return ProjectionEvidence(ProjectionStatus.limitExceeded);
        if (tables > 1) outbuf.put(",");
        gridJson(outbuf, g);
        if (outbuf.over) return ProjectionEvidence(ProjectionStatus.limitExceeded);
    }
    outbuf.put(`],"regionMetadata":{"author":`);
    if (region.kind == SemanticRegionKind.article && !region.compatibilityFallback &&
        typedArticle(region.tree) && hasScope(region.tree,0) &&
        sourceArticleAuthority(source, facts, region.sourceRoot)) {
        auto meta = extractHtmlMetadata(region.tree);
        localField(outbuf, region, facts, retained, meta.author, "microdata:author-name", true);
        outbuf.put(`,"publishedDate":`); localField(outbuf, region, facts, retained, meta.date, "microdata:datePublished");
        outbuf.put(`,"modifiedDate":`);
        // Explicit typed modification time is independently checked by the
        // existing metadata authority helper. Conflicting candidates abstain.
        string value; size_t node = none; bool conflict;
        foreach (i, ref const n; region.tree.nodes) {
            if (n.name != "time" || attribute(n,"itemprop") != "dateModified" || !localContext(region.tree,i,false) ||
                facts.nodes[region.sourceNodes[i]].has(SemanticNodeFlag.hidden)) continue;
            auto v = explicitOwnedArticleModificationDate(region.tree,i);
            if (!v.length || (value.length && value != v)) conflict = true;
            else if (!value.length) { value = v; node = i; }
        }
        if (conflict || !value.length || (meta.modifiedDate.status != "absent" &&
            (meta.modifiedDate.status != "selected" || meta.modifiedDate.value != value || meta.modifiedDate.conflict || meta.modifiedDate.invalidEvidence || meta.modifiedDate.overflow)))
            outbuf.put("null");
        else {
            outbuf.put(`{"value":`); outbuf.quoted(value);
            outbuf.put(`,"rule":"microdata:dateModified","sourceNode":`);
            outbuf.number(region.sourceNodes[node]); outbuf.put("}");
        }
    } else outbuf.put(`null,"publishedDate":null,"modifiedDate":null`);
    outbuf.put("}");
    if (lazyImages.length) {
        if (lazyImages.length > 64) return ProjectionEvidence(ProjectionStatus.limitExceeded);
        outbuf.put(`,"lazyImageReferences":[`);
        size_t previous;
        foreach (i, ref const image; lazyImages) {
            if (image.node >= retained.length || image.figure >= retained.length ||
                retained[image.node] == none || retained[image.figure] == none ||
                (i && image.node <= previous) ||
                sourceOwnedLazyImageFromFacts(source,facts,region.sourceRoot,image.node) != image)
                return ProjectionEvidence.init;
            previous = image.node;
            if (i) outbuf.put(",");
            outbuf.put(`{"node":`); outbuf.number(image.node);
            outbuf.put(`,"figureNode":`); outbuf.number(image.figure);
            outbuf.put(`,"articleOwnerNode":`); outbuf.number(image.articleOwner);
            outbuf.put(`,"placeholder":`); outbuf.quoted(image.placeholder);
            outbuf.put(`,"selectedAttribute":"data-src","target":`); outbuf.quoted(image.target);
            outbuf.put(`,"matchedWidth":`); outbuf.number(image.matchedWidth);
            outbuf.put("}");
        }
        outbuf.put("]");
    }
    outbuf.put("}");
    return outbuf.over ? ProjectionEvidence(ProjectionStatus.limitExceeded) :
        ProjectionEvidence(ProjectionStatus.projected, outbuf.value);
}

ProjectionEvidence projectRegionEvidence(const ref HtmlTree source, const ref SemanticRegion region) pure {
    auto facts = analyzeSemanticHtml(source);
    return projectRegionEvidenceFromFacts(source, facts, region);
}

version(unittest) private SemanticRegion fixtureRegion(const ref HtmlTree tree,
        const ref SemanticAnalysis facts, string rootTag = "article", size_t omit = none) pure {
    SemanticRegion r;
    r.kind = SemanticRegionKind.article;
    size_t root = none;
    foreach (i, ref const n; tree.nodes) if (n.name == rootTag) { root = i; break; }
    assert(root != none);
    r.sourceRoot = root;
    size_t[] remap = new size_t[tree.nodes.length]; remap[] = none;
    for (size_t i = root; i < facts.nodes[root].subtreeEnd;) {
        if (i == omit || facts.nodes[i].has(SemanticNodeFlag.hidden)) {
            i = facts.nodes[i].subtreeEnd; continue;
        }
        auto p = i == root ? none : remap[tree.nodes[i].parentIndex];
        import effects.html_tree : HtmlNode;
        remap[i] = r.tree.nodes.length;
        const ref n = tree.nodes[i];
        r.tree.nodes ~= HtmlNode(n.kind,p,n.name,n.text,n.attributes.dup);
        r.sourceNodes ~= i;
        ++i;
    }
    return r;
}

unittest {
    import effects.html_tree : parseHtml;
    import std.json : parseJSON, JSONType;
    auto parsed = parseHtml(cast(const(ubyte)[])`<article><h1>Report</h1><p>Residents will discuss the findings.</p><table><caption>Schedule</caption><thead><tr><th rowspan="2">Office</th><th colspan="2">Hours</th></tr><tr><th>Open</th><th>Close</th></tr></thead><tbody><tr><td rowspan="0">A</td><td>08:00</td><td>16:00</td></tr><tr><td>09:00</td><td>15:00</td></tr></tbody><tbody><tr><td>B</td><td></td><td><table><tr><td>Nested</td></tr></table>Other</td></tr></tbody></table><figure><img alt="Map"><figcaption>Map caption</figcaption></figure></article>`);
    assert(parsed.isParsed);
    auto facts = analyzeSemanticHtml(parsed.tree);
    auto r = fixtureRegion(parsed.tree,facts);
    auto evidence = projectRegionEvidenceFromFacts(parsed.tree,facts,r);
    assert(evidence.status == ProjectionStatus.projected);
    assert(projectRegionEvidence(parsed.tree,r).json == evidence.json);
    auto j = parseJSON(evidence.json);
    assert(j["ownerRoot"].integer == r.sourceRoot && j["role"].str == "article");
    assert(j["tables"].array.length == 2);
    auto outer = j["tables"].array[0];
    assert(outer["status"].str == "complete" && outer["rows"].integer == 5 && outer["columns"].integer == 3);
    assert(outer["captionNodes"].array.length == 1);
    auto a = outer["anchors"].array;
    assert(a.length == 12);
    assert(a[0]["text"].str == "Office" && a[0]["effectiveRowSpan"].integer == 2);
    assert(a[1]["column"].integer == 1 && a[1]["declaredColumnSpan"].integer == 2);
    assert(a[2]["row"].integer == 1 && a[2]["column"].integer == 1);
    assert(a[4]["declaredRowSpan"].integer == 0 && a[4]["effectiveRowSpan"].integer == 2);
    assert(a[7]["row"].integer == 3 && a[7]["column"].integer == 1);
    assert(a[9]["row"].integer == 4 && a[9]["column"].integer == 0);
    assert(a[$-1]["text"].str == "Other");
    auto nested = j["tables"].array[1];
    assert(nested["anchors"].array.length == 1 && nested["anchors"].array[0]["text"].str == "Nested");
    // Header/paragraph/figure/caption/image nodes are independently mapped.
    bool paragraph, heading, image, caption;
    foreach (n; j["structuralNodes"].array) {
        auto sourceNode = cast(size_t)n["node"].integer;
        assert(parsed.tree.nodes[sourceNode].name == n["sourceTag"].str);
        paragraph |= n["role"].str == "paragraph";
        heading |= n["role"].str == "heading";
        image |= n["role"].str == "image";
        caption |= n["role"].str == "caption";
    }
    assert(paragraph && heading && image && caption);
    // A deliberately pruned anchor has no invented coordinates in an
    // "incomplete" table, but the remaining owned anchor is not discarded.
    auto pruned = fixtureRegion(parsed.tree,facts,"article",cast(size_t)a[2]["cellNode"].integer);
    auto partial = parseJSON(projectRegionEvidenceFromFacts(parsed.tree,facts,pruned).json)["tables"].array[0];
    assert(partial["status"].str == "incomplete");
    assert(partial["rows"].type == JSONType.null_ && partial["anchors"].array.length == a.length-1);
    foreach (x; partial["anchors"].array) assert(x["row"].type == JSONType.null_ && x["column"].type == JSONType.null_);
    // Source payload and source-map mismatches must not project evidence.
    auto bad = r;
    bad.tree.nodes = bad.tree.nodes.dup;
    bad.tree.nodes[1].name = "invented";
    assert(projectRegionEvidenceFromFacts(parsed.tree,facts,bad).status == ProjectionStatus.invalidSourceMap);
    bad = r; bad.sourceNodes = bad.sourceNodes.dup;
    bad.sourceNodes[1] = bad.sourceNodes[0];
    assert(projectRegionEvidenceFromFacts(parsed.tree,facts,bad).status == ProjectionStatus.invalidSourceMap);
}

unittest {
    import effects.html_tree : parseHtml;
    import std.json : parseJSON, JSONType;
    auto parsed = parseHtml(cast(const(ubyte)[])`<article><table><tr><td rowspan="2">A</td><td>B</td><td rowspan="2">C</td></tr><tr><td colspan="2">Collision</td></tr></table><table><tr><td colspan="1001">Overspan</td></tr></table><table><tr><td hidden>Hidden</td><td>Kept</td></tr></table></article>`);
    auto facts = analyzeSemanticHtml(parsed.tree);
    auto r = fixtureRegion(parsed.tree,facts); auto evidence = projectRegionEvidenceFromFacts(parsed.tree,facts,r);
    assert(evidence.status == ProjectionStatus.projected);
    auto tables = parseJSON(evidence.json)["tables"].array;
    assert(tables.length == 3);
    assert(tables[0]["status"].str == "ambiguous" && tables[1]["status"].str == "ambiguous");
    assert(tables[2]["status"].str == "incomplete" && tables[2]["anchors"].array.length == 1);
    assert(tables[2]["anchors"].array[0]["text"].str == "Kept");
    foreach (t; tables) foreach (a; t["anchors"].array) assert(a["row"].type == JSONType.null_);
}

unittest {
    import effects.html_tree : parseHtml;
    import std.json : parseJSON, JSONType;
    auto parsed = parseHtml(cast(const(ubyte)[])`<article itemscope itemtype="https://schema.org/NewsArticle"><h1>Editorial</h1><div itemprop="author" itemscope itemtype="https://schema.org/Person"><span itemprop="name">Owned Writer</span></div><time itemprop="datePublished" datetime="2026-01-02">January 2</time><time itemprop="dateModified" datetime="2026-01-03">January 3</time><p>Observed event <time itemprop="datePublished" datetime="2024-02-02">February 2</time>.</p><section class="comments" itemscope itemtype="https://schema.org/Comment"><div itemprop="author" itemscope itemtype="https://schema.org/Person"><span itemprop="name">Foreign Reader</span></div><time itemprop="datePublished" datetime="2026-02-03">Reader Date</time></section></article>`);
    auto facts = analyzeSemanticHtml(parsed.tree);
    auto r = fixtureRegion(parsed.tree,facts);
    auto md = parseJSON(projectRegionEvidenceFromFacts(parsed.tree,facts,r).json)["regionMetadata"];
    assert(md["author"]["value"].str == "Owned Writer");
    // Conflicting owned explicit date inside prose must abstain, not silently
    // select a different candidate; modified date remains independent.
    assert(md["publishedDate"].type == JSONType.null_);
    assert(md["modifiedDate"]["value"].str == "2026-01-03");
    r.kind = SemanticRegionKind.discussion;
    auto other = parseJSON(projectRegionEvidenceFromFacts(parsed.tree,facts,r).json)["regionMetadata"];
    assert(other["author"].type == JSONType.null_ && other["modifiedDate"].type == JSONType.null_);
}

unittest {
    import effects.html_tree : parseHtml;
    import std.json : parseJSON, JSONType;
    auto parsed = parseHtml(cast(const(ubyte)[])`<article><table><tr><td><p>First</p><p>Second<br>Third</p>Tail<span>Inline</span></td></tr></table><table><tr><td rowspan=" ">Malformed</td></tr></table></article>`);
    auto facts = analyzeSemanticHtml(parsed.tree);
    auto r = fixtureRegion(parsed.tree,facts);
    auto evidence = projectRegionEvidence(parsed.tree,r);
    assert(evidence.status == ProjectionStatus.projected);
    auto grids = parseJSON(evidence.json)["tables"].array;
    assert(grids[0]["anchors"].array[0]["text"].str == "First Second Third TailInline");
    assert(grids[1]["status"].str == "ambiguous");
    assert(grids[1]["anchors"].array[0]["declaredRowSpan"].type == JSONType.null_);
}

unittest {
    import effects.html_tree : parseHtml, HtmlNode;
    import std.json : parseJSON;
    auto parsed = parseHtml(cast(const(ubyte)[])`<article><p>Visible evidence</p><table><tr><td>A</td><td><span hidden>Secret hidden witness</span>B</td></tr></table><table style="display:none"><tr><td>Hidden grid</td></tr></table></article>`);
    auto facts = analyzeSemanticHtml(parsed.tree);
    auto root = fixtureRegion(parsed.tree,facts).sourceRoot;
    // Simulate a legacy retained subtree which includes exact but hidden
    // source nodes. Identity is valid, but visibility must be rechecked.
    SemanticRegion r;
    r.kind = SemanticRegionKind.other; r.compatibilityFallback = true; r.sourceRoot = root;
    for (size_t i=root; i<facts.nodes[root].subtreeEnd; ++i) {
        const ref n = parsed.tree.nodes[i];
        r.tree.nodes ~= HtmlNode(n.kind,i==root?none:n.parentIndex-root,n.name,n.text,n.attributes.dup);
        r.sourceNodes ~= i;
    }
    auto e = projectRegionEvidence(parsed.tree,r);
    assert(e.status == ProjectionStatus.projected);
    auto tables = parseJSON(e.json)["tables"].array;
    assert(tables.length == 1);
    assert(tables[0]["anchors"].array[1]["text"].str == "B");
    import std.algorithm.searching : canFind;
    assert(!e.json.canFind("Secret hidden witness") && !e.json.canFind("Hidden grid"));
}

unittest {
    import effects.html_tree : parseHtml;
    import std.json : JSONType, parseJSON;
    auto parsed = parseHtml(cast(const(ubyte)[])`<article><table><tr><td>Before<table><tr><td>Nested</td></tr></table>After<hr>End</td></tr></table></article>`);
    auto facts=analyzeSemanticHtml(parsed.tree);
    auto r=fixtureRegion(parsed.tree,facts);
    auto e=projectRegionEvidence(parsed.tree,r);
    auto tables=parseJSON(e.json)["tables"].array;
    assert(tables[0]["anchors"].array[0]["text"].str=="Before After End");
    assert(tables[1]["anchors"].array[0]["text"].str=="Nested");

    // Empty table cells emit "" (string, not null) with ownedTextComplete=true,
    // matching columnar_transport.d's strict string invariant for anchor text.
    auto emptyCell = parseHtml(cast(const(ubyte)[])`<article><table><tr><th>Label</th><td></td></tr></table></article>`);
    assert(emptyCell.isParsed);
    auto emptyFacts = analyzeSemanticHtml(emptyCell.tree);
    auto emptyRegion = fixtureRegion(emptyCell.tree, emptyFacts);
    auto emptyEvidence = projectRegionEvidence(emptyCell.tree, emptyRegion);
    assert(emptyEvidence.status == ProjectionStatus.projected);
    auto emptyAnchors = parseJSON(emptyEvidence.json)["tables"].array[0]["anchors"].array;
    assert(emptyAnchors.length == 2);
    assert(emptyAnchors[1]["text"].type == JSONType.string && emptyAnchors[1]["text"].str == "");
    assert(emptyAnchors[1]["ownedTextComplete"].type == JSONType.true_);
}

unittest {
    import effects.html_tree : parseHtml;
    import std.array : replace;
    enum header="<tr><th scope='col'>&nbsp;</th><th scope='col'>Depth</th><th scope='col'>Count</th></tr>";
    enum first="<tr><th scope='row'>North</th><td>14</td><td>18</td><td></td></tr>";
    enum second="<tr><th scope='row'>South</th><td>17</td><td>21</td></tr>";
    enum table="<table><tbody>"~header~first~second~"</tbody></table>";
    bool proof(string markup) {
        auto parsed=parseHtml(cast(const(ubyte)[])markup);
        assert(parsed.isParsed);
        const facts=analyzeSemanticHtml(parsed.tree);
        foreach(i,ref const node;parsed.tree.nodes)
            if(node.name=="table") return sourceTableScopedHeaderRowFromFacts(parsed.tree,facts,i);
        return false;
    }
    assert(proof(table));
    assert(proof(table.replace("&nbsp;","Site")));
    assert(proof(table.replace("scope='col'","scope='COL'")));
    foreach (negative; [
        table.replace("<th scope='row'>North</th>","<td>North</td>"),
        table.replace("<th scope='row'>North</th>","<th>North</th>"),
        table.replace("<td></td>","<td>Unlabelled substantive data</td>"),
        table.replace("<td></td>","<td><img src='other.png'></td>"),
        table.replace("<td></td>","<td colspan='2'></td>"),
        table.replace("<td>18</td>","<td hidden>18</td>"),
        table.replace("scope='col'","scope='colgroup'"),
        table.replace("<th scope='col'>Count</th>","<th scope='col' colspan='2'>Count</th>"),
        table.replace("<th scope='col'>Depth</th>","<th>Depth</th>"),
        table.replace("<th scope='col'>Depth</th>","<td>Depth</td>"),
        table.replace("<td>14</td><td>18</td>","<td></td><td></td>"),
        table.replace("<td>14</td>","<td colspan='bad'>14</td>")
    ]) assert(!proof(negative));
}
