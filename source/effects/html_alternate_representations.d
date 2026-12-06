/// Experimental, additive alternate source evidence. Never replaces or
/// removes content from the existing editorial selector. Original payload
/// remains an inert string; matches are observations, not ownership.
module effects.html_alternate_representations;

import effects.html_tree : HtmlTree, HtmlNode, HtmlNodeKind, maxNodes, maxDepth;
import effects.html_tree_walk : attribute, asciiEqualIgnoreCase, hiddenTag;
import effects.html_semantic_features : SemanticAnalysis, SemanticNodeFlag, analyzeSemanticHtml;
import std.array : appender;
import std.conv : to;
import std.json : JSONType, JSONValue, JSONOptions, parseJSON;
import std.uni : isWhite;
import std.utf : validate, UTFException;

enum string alternateRepresentationSectionV1 = "alternate-representations:v1";
enum size_t maxAlternateRepresentations = 16;
enum size_t maxAlternatePayloadBytes = 128 * 1024;
enum size_t maxAlternateAggregateBytes = 192 * 1024;
enum size_t maxAlternateParagraphs = 128;
enum size_t maxAlternateWitnesses = 256;
enum size_t maxAlternateEditorialRoots = 16;

enum AlternateRepresentationKind : ubyte { republishControl, structuredNewsBody }
/// Exact *text coverage* is not equivalence of document structure or ownership.
enum AlternateRelation : ubyte { unresolved, partialParagraphText, exactParagraphText }

struct AlternateTextSpan {
    size_t begin; // UTF-8 byte offset in retained payload, inclusive
    size_t end;   // exclusive
    size_t witnessNode = size_t.max; // independently visible source paragraph, when matched
}

struct AlternateTypedTextSpan {
    size_t begin, end, witnessNode;
    string sourceBlockKind, payloadBlockKind;
}

struct AlternatePayloadRange {
    size_t begin;
    size_t end;
}

struct AlternateEvidence {
    size_t sourceNode;
    size_t evidenceRoot; // explicit republish role node or JSON-LD script
    size_t objectOrdinal; // preorder accepted articleBody ordinal per script
    AlternateRepresentationKind kind;
    AlternateRelation relation;
    size_t comparedRoot = size_t.max; // sole comparison witness root, not an owner claim
    size_t sourceArticleRoot = size_t.max; // separate independently declared source owner, never similarity derived
    string payload; // verbatim parser-observed control value / articleBody string; inert
    AlternateTextSpan[] paragraphSpans; // unmatched and matched spans, never deletion directives
    AlternateTypedTextSpan[] typedTextSpans; // observations only; do not remove from paragraph residual
    AlternatePayloadRange[] uncorroboratedRanges; // complete complement of matched byte ranges
    bool projectionIncomplete; // opaque/unparsed markup or uncovered text
    bool presentationHidden; // explicitly identified alternate UI, never visible witness
    bool protectedRoutingEligible; // internal: only previously reviewed enclosing widget may affect primary routing
    bool declaredPostIdentifier; // independently bound by exact source declaration, not proximity/similarity
    bool plainTextPayload; // declared plain text control; never interpret literal markup
    size_t sourcePageCanonicalNode = size_t.max; // self-declared page identity, not trusted URL or DOM ownership
    string sourceObjectType; // explicit typed schema object for additional canonical-bound bodies
    bool decodedSerializedComparison; // exact raw-span textual witness only; not source markup equivalence
    size_t sourceControlModuleNode = size_t.max; // independently declared UI relation, no article-owner inference
    size_t sourceControlTriggerNode = size_t.max;
    size_t sourceControlContainerNode = size_t.max;
}

struct AlternateEvidenceResult {
    bool valid;
    bool limitExceeded;
    AlternateEvidence[] records;
}

private bool asciiWhite(char c) pure nothrow @nogc {
    return c == ' ' || c == '\t' || c == '\r' || c == '\n' || c == '\f';
}

private bool token(string value, string wanted) pure nothrow @nogc {
    size_t i;
    while (i < value.length) {
        while (i < value.length && asciiWhite(value[i])) ++i;
        size_t end = i;
        while (end < value.length && !asciiWhite(value[end])) ++end;
        if (asciiEqualIgnoreCase(value[i .. end], wanted)) return true;
        i = end;
    }
    return false;
}
private bool marker(const ref HtmlNode n, string wanted) pure {
    return token(attribute(n, "class"), wanted) || token(attribute(n, "id"), wanted);
}

private bool hasAttribute(const ref HtmlNode n, string name) pure {
    foreach (ref const a; n.attributes) if (a.name == name) return true;
    return false;
}

/// A block namespace whose explicit full role is republish-link. Do not
/// match arbitrary substrings/negated class names or use a site/domain.
private string republishBlockNamespace(const ref HtmlNode n) pure {
    import std.algorithm.searching : startsWith, endsWith;
    auto classes = attribute(n,"class");
    size_t i;
    while (i < classes.length) {
        while (i < classes.length && asciiWhite(classes[i])) ++i;
        size_t e = i;
        while (e < classes.length && !asciiWhite(classes[e])) ++e;
        const value = classes[i .. e];
        if (value.startsWith("wp-block-") && value.endsWith("-republish-link") &&
                value.length > "wp-block--republish-link".length && value.length < 96) {
            bool valid = true;
            foreach (c; value["wp-block-".length .. $ - "-republish-link".length])
                if (!((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-')) valid = false;
            if (valid) return value;
        }
        i = e;
    }
    return null;
}

private bool republishRole(const ref HtmlNode n) pure {
    if (republishBlockNamespace(n).length) return true;
    foreach (name; ["republish", "republish-popup", "republish-article", "republish-content",
            "republish-dialog", "republish-code", "republish-text", "article-republish"])
        if (marker(n, name) || asciiEqualIgnoreCase(attribute(n, "name"), name)) return true;
    return false;
}

private bool allowedArticleType(string t) pure {
    foreach (prefix; ["https://schema.org/", "http://schema.org/"])
        if (t.length > prefix.length && t[0 .. prefix.length] == prefix) {
            t = t[prefix.length .. $]; break;
        }
    foreach (name; ["NewsArticle", "AnalysisNewsArticle", "AskPublicNewsArticle",
            "BackgroundNewsArticle", "OpinionNewsArticle", "ReportageNewsArticle",
            "ReviewNewsArticle"])
        if (t == name) return true;
    return false;
}

private bool allowedContainerType(string t) pure {
    foreach (prefix; ["https://schema.org/", "http://schema.org/"])
        if (t.length > prefix.length && t[0 .. prefix.length] == prefix) {
            t = t[prefix.length .. $]; break;
        }
    return t == "WebPage" || t == "Article" || t == "CreativeWork" || t == "Thing";
}

private bool foreignScope(const ref HtmlNode n) pure {
    if (!hasAttribute(n, "itemscope")) return false;
    auto t = attribute(n, "itemtype");
    size_t i;
    bool seen;
    while (i < t.length) {
        while (i < t.length && asciiWhite(t[i])) ++i;
        size_t e = i;
        while (e < t.length && !asciiWhite(t[e])) ++e;
        if (e == i) break;
        auto value = t[i .. e];
        if (!(allowedArticleType(value) || allowedContainerType(value))) return true;
        seen = true;
        i = e;
    }
    return !seen;
}

private bool foreignNode(const ref HtmlNode n, bool permittedDialog = false, bool permittedHeader = false,
        bool permittedDocumentEnvelope = false, bool permittedSidebar = false) pure {
    if (n.kind != HtmlNodeKind.element) return false;
    if (foreignScope(n) && !permittedDocumentEnvelope) return true;
    foreach (name; ["nav","aside","footer","header","button","pre","code","select","template","style"])
        if (n.name == name && !(permittedHeader && name == "header") &&
                !(permittedSidebar && name == "aside")) return true;
    foreach (role; ["navigation","complementary","contentinfo","banner","dialog"])
        if (asciiEqualIgnoreCase(attribute(n, "role"), role) && !(permittedDialog && role == "dialog") &&
                !(permittedSidebar && role == "complementary")) return true;
    foreach (name; ["comment","comments","commentlist","wp-block-comments","discussion",
            "comment-thread","discussion-thread","forum-thread","forum","replies","reply",
            "messagelist","message-list","recommendations","related","sidebar","ads","ad",
            "advertisement","cookie-banner","cookie-consent-dialog"])
        if (marker(n, name) && !(permittedSidebar && name == "sidebar")) return true;
    return false;
}

private bool styleHidden(string style) pure {
    // Only independent "display:none" / "visibility:hidden" declarations;
    // broad substring matching could suppress meaningful styled content.
    size_t i;
    while (i < style.length) {
        size_t e = i;
        while (e < style.length && style[e] != ';') ++e;
        const part = style[i .. e];
        size_t colon;
        while (colon < part.length && part[colon] != ':') ++colon;
        if (colon < part.length) {
            auto k = part[0 .. colon], v = part[colon + 1 .. $];
            while (k.length && asciiWhite(k[0])) k = k[1 .. $];
            while (k.length && asciiWhite(k[$-1])) k = k[0 .. $-1];
            while (v.length && asciiWhite(v[0])) v = v[1 .. $];
            while (v.length && asciiWhite(v[$-1])) v = v[0 .. $-1];
            if (v.length >= 10 && asciiEqualIgnoreCase(v[$-10 .. $], "!important")) {
                v = v[0 .. $-10];
                while (v.length && asciiWhite(v[$-1])) v = v[0 .. $-1];
            }
            if ((asciiEqualIgnoreCase(k,"display") && asciiEqualIgnoreCase(v,"none")) ||
                    (asciiEqualIgnoreCase(k,"visibility") && asciiEqualIgnoreCase(v,"hidden"))) return true;
        }
        i = e == style.length ? e : e + 1;
    }
    return false;
}

private bool explicitHidden(const ref HtmlNode n) pure {
    return hasAttribute(n,"hidden") || hasAttribute(n,"inert") || asciiEqualIgnoreCase(attribute(n,"aria-hidden"),"true") ||
        styleHidden(attribute(n,"style"));
}

private bool dependentReaderProperty(const ref HtmlNode n) pure {
    const propName=attribute(n,"itemprop");
    foreach (prop; ["comment","commentText","review","reviewBody","suggestedAnswer","acceptedAnswer","discussionUrl"])
        if (token(propName,prop) || token(propName,"https://schema.org/"~prop) ||
                token(propName,"http://schema.org/"~prop)) return true;
    return false;
}

/// Source and all ancestors must be visible and independently scoped.
/// JSON script/head are normally invisible; explicit hidden attributes and
/// foreign scopes still veto an independently claimed structured body.
private bool ownedPath(const ref HtmlTree tree, const ref SemanticAnalysis a, size_t at,
        bool jsonSource = false, bool trackerEnvelope = false, bool strictWitness = false) pure {
    size_t depth;
    for (size_t p = at; p != size_t.max; p = tree.nodes[p].parentIndex) {
        if (p >= tree.nodes.length || ++depth > maxDepth+1) return false;
        const ref n = tree.nodes[p];
        if ((strictWitness && dependentReaderProperty(n)) || explicitHidden(n) || (trackerEnvelope ? trackerForeign(n) :
                foreignNode(n) || (strictWitness && trackerForeign(n)))) return false;
        if (a.nodes[p].has(SemanticNodeFlag.discussion) ||
                a.nodes[p].has(SemanticNodeFlag.reply) ||
                a.nodes[p].has(SemanticNodeFlag.nav)) return false;
        if (!jsonSource && (a.nodes[p].has(SemanticNodeFlag.hidden) || hiddenTag(n.name))) return false;
        if (jsonSource && p != at && (n.name == "script" || n.name == "textarea")) return false;
        if (n.name != "html" && n.name != "body" && a.nodes[p].has(SemanticNodeFlag.chrome)) return false;
        if (n.parentIndex != size_t.max && n.parentIndex >= p) return false;
    }
    return true;
}

private size_t roleRoot(const ref HtmlTree tree, size_t at) pure {
    size_t role = size_t.max;
    for (size_t p = at; p != size_t.max; p = tree.nodes[p].parentIndex) {
        const ref n = tree.nodes[p];
        if (n.name == "html" || n.name == "body") break;
        if (republishRole(n)) { role = p; break; }
    }
    return role;
}

/// A declared, non-visible republish dialog may contain source-provided
/// alternate content; presentation visibility is distinct from source-data
/// availability. A hidden ordinary/editorial/foreign subtree is never
/// admitted by this route. Require explicit matching widget namespace AND
/// a source-owned article outside the widget.
private bool republishSourcePath(const ref HtmlTree tree, const ref SemanticAnalysis a,
        size_t at, size_t role, out bool presentationHidden) pure {
    if (ownedPath(tree,a,at)) return true;
    auto ns = republishBlockNamespace(tree.nodes[role]);
    if (!ns.length || !hasAttribute(tree.nodes[at],"readonly")) return false;
    bool passedRole, modal, articleOwner;
    size_t depth;
    for (size_t p = at; p != size_t.max; p = tree.nodes[p].parentIndex) {
        if (p >= tree.nodes.length || ++depth > maxDepth+1) return false;
        const ref n = tree.nodes[p];
        bool inWidget = !passedRole;
        bool ownModal = inWidget && token(attribute(n,"class"),ns ~ "__modal") &&
            asciiEqualIgnoreCase(attribute(n,"role"),"dialog");
        if (ownModal) modal = true;
        if (foreignNode(n,ownModal) || a.nodes[p].has(SemanticNodeFlag.discussion) ||
                a.nodes[p].has(SemanticNodeFlag.reply) || a.nodes[p].has(SemanticNodeFlag.nav))
            return false;
        if (explicitHidden(n)) {
            if (!ownModal || !asciiEqualIgnoreCase(attribute(n,"aria-hidden"),"true") ||
                    hasAttribute(n,"hidden") || hasAttribute(n,"inert") || styleHidden(attribute(n,"style"))) return false;
            presentationHidden = true;
        }
        if (!inWidget && (a.nodes[p].has(SemanticNodeFlag.article) ||
                a.nodes[p].has(SemanticNodeFlag.articleBody))) articleOwner = true;
        if (p == role) passedRole = true;
        if (n.name != "html" && n.name != "body" && a.nodes[p].has(SemanticNodeFlag.chrome))
            return false;
        if (n.parentIndex != size_t.max && n.parentIndex >= p) return false;
    }
    return passedRole && modal && articleOwner;
}

private size_t enclosingSourceArticle(const ref HtmlTree tree, const ref SemanticAnalysis a, size_t role) pure {
    for (size_t p = tree.nodes[role].parentIndex; p != size_t.max; p = tree.nodes[p].parentIndex) {
        const ref n = tree.nodes[p];
        if (n.name == "article" || asciiEqualIgnoreCase(attribute(n,"role"),"article") ||
                a.nodes[p].has(SemanticNodeFlag.article)) {
            // The caller already verified the complete source path against
            // foreign, hidden and conflicting scopes, except the separately
            // authorized republish presentation modal.
            return p;
        }
    }
    return size_t.max;
}

/// Source-declared Republication Tracker Tool widget protocol. Unlike
/// a publisher selector, the portable widget supplies identifiers tying
/// readonly payload fields and its modal to the exact post. Unknown
/// versions/shape, duplicate identities and foreign paths abstain.
private enum trackerPrefix = "republication-tracker-tool-";
private enum trackerHtmlId = trackerPrefix ~ "shareable-content";
private enum trackerPlainId = trackerPrefix ~ "plain-text-content";
private enum trackerModalId = trackerPrefix ~ "modal";
private enum trackerContentId = trackerPrefix ~ "modal-content";
private enum trackerLabelId = "republish-modal-label";

private struct TrackerScope {
    size_t modal = size_t.max, content = size_t.max, label = size_t.max;
    size_t html = size_t.max, plainText = size_t.max, owner = size_t.max, sidebar = size_t.max;
    bool valid;
}

private bool inside(const ref SemanticAnalysis a, size_t node, size_t root) pure {
    return root != size_t.max && node > root && node < a.nodes[root].subtreeEnd;
}

private bool independentArticle(const ref HtmlTree tree, const ref SemanticAnalysis a, size_t at) pure {
    return tree.nodes[at].name == "article" ||
        asciiEqualIgnoreCase(attribute(tree.nodes[at],"role"),"article") ||
        a.nodes[at].has(SemanticNodeFlag.article);
}

private size_t nearestMain(const ref HtmlTree tree, const ref SemanticAnalysis a, size_t at) pure {
    for (size_t p = at; p != size_t.max; p = tree.nodes[p].parentIndex)
        if (a.nodes[p].has(SemanticNodeFlag.main)) return p;
    return size_t.max;
}

private bool publicationEnvelope(const ref HtmlNode n) pure {
    // Blog is an independently typed publication container, not a post.
    // Only an explicit outer document envelope (not a nested typed work,
    // mixed type or dependent property) is compatible with the exact
    // same-post identity proof. The previous path and foreign-scope policy
    // remain unchanged outside this tracker-specific authority.
    const type = attribute(n,"itemtype");
    return (n.name == "body" || n.name == "html") && hasAttribute(n,"itemscope") &&
        (type == "https://schema.org/Blog" || type == "http://schema.org/Blog") &&
        !hasAttribute(n,"itemprop");
}

private bool trackerForeign(const ref HtmlNode n, bool ownModal = false, bool header = false,
        bool sidebar = false) pure {
    if (foreignNode(n,ownModal,header,publicationEnvelope(n),sidebar) || marker(n,"advertising")) return true;
    if (n.name == "dialog" || (n.name == "details" && !hasAttribute(n,"open")))
        return true; // only reviewed div widget may be a modal exception
    if (hiddenTag(n.name)) return true;
    foreach (nonSource; ["form","fieldset","legend","summary","noscript","iframe","object"])
        if (n.name == nonSource) return true;
    const role = attribute(n,"role");
    foreach (r; ["alertdialog","navigation","complementary","contentinfo","banner"])
        if (token(role,r) && !(sidebar && r == "complementary")) return true;
    if (!ownModal && token(role,"dialog")) return true;
    return false;
}

private bool trackerScopePath(const ref HtmlTree tree, const ref SemanticAnalysis a,
        size_t at, const ref TrackerScope scope_, out bool hidden) pure {
    bool passedModal, seenHeader;
    for (size_t p = at; p != size_t.max; p = tree.nodes[p].parentIndex) {
        const ref n = tree.nodes[p];
        bool modal = p == scope_.modal;
        bool content = p == scope_.content;
        bool header = passedModal && !seenHeader && n.name == "header" &&
            nearestMain(tree,a,p) != size_t.max &&
            nearestMain(tree,a,p) == nearestMain(tree,a,scope_.owner);
        if (header) seenHeader = true;
        // A reviewed per-post complementary sidebar can be presentation
        // only after independently proving its exact enclosing article.
        // Only the unique aside and exact sidebar div wrappers between
        // that aside and its modal are exempted, never arbitrary chrome.
        bool sidebar = passedModal && scope_.sidebar != size_t.max &&
            (p == scope_.sidebar || (n.name == "div" && inside(a,p,scope_.sidebar) &&
                marker(n,"sidebar") && !attribute(n,"role").length));
        // No part of the exact UI shell may simultaneously claim a
        // separately typed/dependent Microdata object. This includes an
        // intervening ordinary wrapper inside the admitted aside, not
        // merely the nodes whose complementary/sidebar flag is waived.
        const widgetInterior = modal || inside(a,p,scope_.modal);
        const sidebarInterior = passedModal && scope_.sidebar != size_t.max &&
            (p == scope_.sidebar || inside(a,p,scope_.sidebar));
        if ((widgetInterior || sidebarInterior) &&
                (hasAttribute(n,"itemscope") || hasAttribute(n,"itemtype") ||
                hasAttribute(n,"itemprop"))) return false;
        if (trackerForeign(n,modal,header,sidebar) || a.nodes[p].has(SemanticNodeFlag.discussion) ||
                a.nodes[p].has(SemanticNodeFlag.reply) || a.nodes[p].has(SemanticNodeFlag.nav) ||
                (n.name != "html" && n.name != "body" && a.nodes[p].has(SemanticNodeFlag.chrome) && !sidebar) ||
                (p != at && n.name == "textarea") || n.name == "form") return false;
        if (p != scope_.owner && (independentArticle(tree,a,p) ||
                (a.nodes[p].has(SemanticNodeFlag.articleBody) && !inside(a,p,scope_.owner)))) return false;
        if (explicitHidden(n)) {
            if ((!modal && !content) || hasAttribute(n,"inert")) return false;
            hidden = true;
        }
        if (modal) passedModal = true;
    }
    return passedModal;
}

private TrackerScope trackerScope(const ref HtmlTree tree, const ref SemanticAnalysis a) pure {
    TrackerScope r;
    // One scan of the bounded tree; malformed duplicate identities cannot
    // make per-control quadratic scans or borrow a different source.
    bool seenEnvelope;
    foreach (i, ref const n; tree.nodes) {
        if (n.kind != HtmlNodeKind.element) continue;
        if (publicationEnvelope(n)) { if (seenEnvelope) return r; seenEnvelope = true; }
        size_t* field;
        switch (attribute(n,"id")) {
            case trackerModalId: field = &r.modal; break;
            case trackerContentId: field = &r.content; break;
            case trackerLabelId: field = &r.label; break;
            case trackerHtmlId: field = &r.html; break;
            case trackerPlainId: field = &r.plainText; break;
            default: break;
        }
        if (field !is null) { if (*field != size_t.max) return r; *field = i; }
    }
    if (r.modal == size_t.max || r.content == size_t.max || r.label == size_t.max ||
            !inside(a,r.content,r.modal) || !inside(a,r.label,r.content)) return r;
    const ref modal = tree.nodes[r.modal];
    if (modal.name != "div" || !asciiEqualIgnoreCase(attribute(modal,"role"),"dialog") ||
            !asciiEqualIgnoreCase(attribute(modal,"aria-modal"),"true") ||
            attribute(modal,"aria-labelledby") != trackerLabelId) return r;
    const post = attribute(modal,"data-postid");
    if (!post.length || post.length > 20 || post[0] == '0') return r;
    foreach (c; post) if (c < '0' || c > '9') return r;
    const ownerId = "post-" ~ post;
    foreach (i, ref const n; tree.nodes) {
        if (n.kind != HtmlNodeKind.element || attribute(n,"id") != ownerId) continue;
        if (r.owner != size_t.max) return r;
        r.owner = i;
    }
    if (r.owner == size_t.max || !independentArticle(tree,a,r.owner) ||
            !ownedPath(tree,a,r.owner,false,true) || inside(a,r.owner,r.modal)) return r;
    for (size_t p = r.owner; p != size_t.max; p = tree.nodes[p].parentIndex) {
        if (trackerForeign(tree.nodes[p]) || tree.nodes[p].name == "form" || (p != r.owner &&
                (independentArticle(tree,a,p) || a.nodes[p].has(SemanticNodeFlag.articleBody)))) return r;
    }
    // If the modal is attached outside its owner (a common editorial
    // masthead placement), require the same independently declared main
    // region rather than borrowing the first article from a page.
    if (!inside(a,r.modal,r.owner)) {
        const main = nearestMain(tree,a,r.owner);
        if (main == size_t.max || nearestMain(tree,a,r.modal) != main) return r;
    }
    // The declared widget supports per-post sidebars. A complementary
    // aside outside the exact article, nested asides or other role
    // conflicts remain foreign; this does not widen ordinary selectors.
    if (inside(a,r.modal,r.owner)) {
        for (size_t p = tree.nodes[r.modal].parentIndex; p != r.owner; p = tree.nodes[p].parentIndex) {
            const ref n = tree.nodes[p];
            if (n.name != "aside") continue;
            if (r.sidebar != size_t.max || !asciiEqualIgnoreCase(attribute(n,"role"),"complementary")) return r;
            r.sidebar = p;
        }
    }
    // An ID alone cannot lend semantic authority from an unrelated hidden
    // label in the modal. Require an explicit heading and the same complete
    // scoped path as the payload, without arbitrary hidden/foreign wrappers.
    const ref label = tree.nodes[r.label];
    if (!a.nodes[r.label].has(SemanticNodeFlag.heading)) return r;
    bool labelHidden;
    if (!trackerScopePath(tree,a,r.label,r,labelHidden)) return r;
    bool nonempty;
    size_t labelBytes;
    if (a.nodes[r.label].subtreeEnd-r.label > 128) return r;
    for (size_t i = r.label+1; i < a.nodes[r.label].subtreeEnd; ++i) {
        const ref child = tree.nodes[i];
        if (child.kind == HtmlNodeKind.element) {
            // Hidden labels or nested foreign controls are not source proof.
            if (!trackerScopePath(tree,a,i,r,labelHidden) || child.name == "textarea" || hiddenTag(child.name)) return r;
        } else {
            if (child.text.length > 4096-labelBytes) return r;
            labelBytes += child.text.length;
            // Labels carry source declaration, so format/control/whitespace
            // or isolated combining marks cannot establish their presence.
            // This does not normalize or mutate any retained payload bytes.
            import std.uni : isAlpha, isMark, isNumber;
            try {
                foreach (dchar c; child.text)
                    if ((isAlpha(c) && !isMark(c)) || isNumber(c)) { nonempty = true; break; }
            } catch (UTFException) return r;
        }
    }
    if (!nonempty) return r;
    r.valid = true;
    return r;
}

private bool trackerPath(const ref HtmlTree tree, const ref SemanticAnalysis a,
        size_t at, const ref TrackerScope scope_, out bool hidden) pure {
    if (!scope_.valid || (at != scope_.html && at != scope_.plainText) ||
            !inside(a,at,scope_.content) || !hasAttribute(tree.nodes[at],"readonly") ||
            asciiEqualIgnoreCase(attribute(tree.nodes[at],"aria-readonly"),"false")) return false;
    return trackerScopePath(tree,a,at,scope_,hidden);
}

/// Exact linked UI protocol, separately from article ownership. Beaver
/// Button's source module identifies the trigger and inline lightbox using
/// a common module token. Class names alone never authorize this record:
/// require explicit interactive/ARIA semantics and a unique physical
/// source relation. This does not authorize primary rerouting.
private struct UiControlProof {
    size_t moduleNode = size_t.max, triggerNode = size_t.max, containerNode = size_t.max;
    size_t evidenceRoot = size_t.max;
    bool valid;
}

private bool exactClassToken(const ref HtmlNode n, string wanted) pure {
    auto value = attribute(n,"class");
    size_t i;
    while (i < value.length) {
        while (i < value.length && asciiWhite(value[i])) ++i;
        size_t end=i;
        while (end < value.length && !asciiWhite(value[end])) ++end;
        if (value[i .. end]==wanted) return true;
        i=end;
    }
    return false;
}

private string buttonModuleToken(const ref HtmlNode n) pure {
    import std.algorithm.searching : startsWith;
    auto value=attribute(n,"class");
    string result;
    size_t i;
    while (i<value.length) {
        while (i<value.length && asciiWhite(value[i])) ++i;
        size_t end=i;
        while (end<value.length && !asciiWhite(value[end])) ++end;
        auto part=value[i .. end];
        if (part.startsWith("fl-node-")) {
            if (result.length || part.length < 14 || part.length > 72) return null;
            foreach (c; part[8 .. $])
                if (!((c>='a'&&c<='z')||(c>='0'&&c<='9'))) return null;
            result=part;
        }
        i=end;
    }
    return result;
}

private bool typedUiMarkup(const ref HtmlNode n) pure {
    return hasAttribute(n,"itemscope") || hasAttribute(n,"itemtype") ||
        hasAttribute(n,"itemprop") || hasAttribute(n,"contenteditable") ||
        hasAttribute(n,"form");
}

private UiControlProof linkedUiControl(const ref HtmlTree tree, const ref SemanticAnalysis a,
        size_t at, ref size_t checks) pure {
    UiControlProof proof;
    const ref control=tree.nodes[at];
    if (control.name!="textarea" || typedUiMarkup(control) ||
            hasAttribute(control,"name") || hasAttribute(control,"required") ||
            hasAttribute(control,"disabled") ||
            (hasAttribute(control,"aria-disabled") && !asciiEqualIgnoreCase(attribute(control,"aria-disabled"),"false"))) return proof;
    // Find one enclosing module and one enclosing declared inline content
    // shell; the inner republish role must be inside that shell.
    for (size_t p=tree.nodes[at].parentIndex; p!=size_t.max; p=tree.nodes[p].parentIndex) {
        const ref n=tree.nodes[p];
        if (exactClassToken(n,"republish-popup") && proof.evidenceRoot==size_t.max)
            proof.evidenceRoot=p;
        if (exactClassToken(n,"fl-button-lightbox-content")) {
            if (proof.containerNode!=size_t.max) return proof;
            proof.containerNode=p;
        }
        if (exactClassToken(n,"fl-module-button")) {
            if (proof.moduleNode!=size_t.max) return proof;
            proof.moduleNode=p;
        }
    }
    if (proof.moduleNode==size_t.max || proof.containerNode==size_t.max ||
            proof.evidenceRoot==size_t.max ||
            !inside(a,proof.containerNode,proof.moduleNode) ||
            !inside(a,proof.evidenceRoot,proof.containerNode)) return proof;
    const ref mod=tree.nodes[proof.moduleNode];
    const ref box=tree.nodes[proof.containerNode];
    if (mod.name!="div" || box.name!="div" || !exactClassToken(mod,"fl-module") ||
            !exactClassToken(mod,"republish-popup") || !exactClassToken(box,"mfp-hide") ||
            typedUiMarkup(mod) || typedUiMarkup(box) ||
            attribute(box,"style").length || hasAttribute(box,"inert")) return proof;
    const ariaHidden=attribute(box,"aria-hidden");
    if (hasAttribute(box,"aria-hidden") && !asciiEqualIgnoreCase(ariaHidden,"true")) return proof;
    const id=buttonModuleToken(mod);
    if (!id.length || buttonModuleToken(box)!=id) return proof;
    if (enclosingSourceArticle(tree,a,proof.moduleNode)!=size_t.max ||
            independentArticle(tree,a,proof.moduleNode) ||
            !ownedPath(tree,a,proof.moduleNode,false,false,true)) return proof;
    // An explicit dependent reader/review property on an otherwise
    // ordinary source ancestor also defeats UI/editorial provenance.
    for (size_t p=tree.nodes[proof.moduleNode].parentIndex; p!=size_t.max; p=tree.nodes[p].parentIndex)
        if (dependentReaderProperty(tree.nodes[p])) return proof;
    // The exact source path, including its module's ancestors, may not
    // be a reader, foreign object or separate active form. Only the
    // identified inactive lightbox shell may claim native hidden state.
    for (size_t p=at; p!=proof.moduleNode; p=tree.nodes[p].parentIndex) {
        const ref n=tree.nodes[p];
        if (typedUiMarkup(n) || trackerForeign(n) ||
                a.nodes[p].has(SemanticNodeFlag.discussion) ||
                a.nodes[p].has(SemanticNodeFlag.reply) ||
                a.nodes[p].has(SemanticNodeFlag.nav) ||
                a.nodes[p].has(SemanticNodeFlag.chrome) ||
                (explicitHidden(n) && p!=proof.containerNode) ||
                independentArticle(tree,a,p) ||
                (p!=at && n.name=="textarea")) return proof;
    }
    // Limit expensive global token checks across documents with many
    // plausible malformed widgets. Optional proof abstains, not raw
    // evidence truncation or a stronger route.
    if (checks>=maxAlternateRepresentations) return proof;
    ++checks;
    size_t occurrences;
    foreach (i,ref const n; tree.nodes) {
        if (n.kind!=HtmlNodeKind.element || !exactClassToken(n,id)) continue;
        if (++occurrences>3) return proof;
        if (i==proof.moduleNode || i==proof.containerNode) continue;
        if (proof.triggerNode!=size_t.max || !inside(a,i,proof.moduleNode) ||
                inside(a,i,proof.containerNode) || !exactClassToken(n,"fl-button-lightbox") ||
                buttonModuleToken(n)!=id || typedUiMarkup(n) || explicitHidden(n) ||
                a.nodes[i].has(SemanticNodeFlag.discussion) || a.nodes[i].has(SemanticNodeFlag.reply) ||
                a.nodes[i].has(SemanticNodeFlag.nav) || a.nodes[i].has(SemanticNodeFlag.chrome) ||
                marker(n,"advertising") || marker(n,"commentlist") || marker(n,"related") ||
                hasAttribute(n,"aria-controls") || hasAttribute(n,"data-target") ||
                hasAttribute(n,"data-mfp-src") || attribute(n,"href").length || hasAttribute(n,"disabled") ||
                (hasAttribute(n,"aria-disabled") && !asciiEqualIgnoreCase(attribute(n,"aria-disabled"),"false")) ||
                (hasAttribute(n,"aria-hidden") && !asciiEqualIgnoreCase(attribute(n,"aria-hidden"),"false")) ||
                !asciiEqualIgnoreCase(attribute(n,"aria-haspopup"),"dialog")) return proof;
        import std.algorithm.searching : startsWith;
        foreach (ref const att; n.attributes)
            if (att.name.startsWith("on")) return proof; // a conflicting explicit event target is not this protocol
        const expanded=attribute(n,"aria-expanded");
        if (hasAttribute(n,"aria-expanded") && !asciiEqualIgnoreCase(expanded,"false")) return proof;
        bool button=(n.name=="a" && asciiEqualIgnoreCase(attribute(n,"role"),"button") &&
                     attribute(n,"tabindex")=="0") ||
                    (n.name=="button" && asciiEqualIgnoreCase(attribute(n,"type"),"button") &&
                     (!attribute(n,"role").length || asciiEqualIgnoreCase(attribute(n,"role"),"button")));
        if (!button) return proof;
        for (size_t p=n.parentIndex; p!=proof.moduleNode; p=tree.nodes[p].parentIndex)
            if (typedUiMarkup(tree.nodes[p]) || trackerForeign(tree.nodes[p]) ||
                    explicitHidden(tree.nodes[p]) || a.nodes[p].has(SemanticNodeFlag.discussion) ||
                    a.nodes[p].has(SemanticNodeFlag.reply) || a.nodes[p].has(SemanticNodeFlag.nav) ||
                    a.nodes[p].has(SemanticNodeFlag.chrome) || independentArticle(tree,a,p)) return proof;
        proof.triggerNode=i;
    }
    if (occurrences!=3 || proof.triggerNode==size_t.max) return proof;
    // Distinct raw fields or other active edit/form controls are not the
    // reviewed one-field copy popup source protocol.
    foreach (i; proof.containerNode+1 .. a.nodes[proof.containerNode].subtreeEnd) {
        const ref n=tree.nodes[i];
        if (n.kind==HtmlNodeKind.element &&
                ((n.name=="textarea" && i!=at) || n.name=="form" || n.name=="input" || n.name=="select" ||
                 hasAttribute(n,"contenteditable") || hasAttribute(n,"form") ||
                 (n.name=="button" && !asciiEqualIgnoreCase(attribute(n,"type"),"button"))))
            return proof;
    }
    proof.valid=true;
    return proof;
}

/// Normalize whitespace only, without case folding, Unicode format control
/// stripping, punctuation removal, or transliteration.
private string normalize(string value) pure {
    auto outp = appender!string;
    bool pending;
    try {
        foreach (dchar c; value) {
            if (isWhite(c)) { pending = outp.data.length != 0; continue; }
            if (pending) outp.put(' ');
            pending = false;
            outp.put(c);
        }
    } catch (UTFException) return null;
    return outp.data;
}

private struct Paragraph {
    string text;
    size_t begin, end;
    string kind = "p";
}

private struct Projection {
    Paragraph[] paragraphs;
    bool incomplete;
    size_t observedParagraphs, observedTextBytes;
}

/// Deliberately narrow authoring-grammar proof, not a replacement HTML
/// parser. Unknown attributes or parse-error forms stay opaque. Attribute
/// values are inert and never interpreted as code, URLs or ownership.
private struct SerializedAttribute {
    string name, value;
    bool hasValue;
}

private bool serializedAttributeTokens(string attrs, string tag, bool closing,
        ref SerializedAttribute[] outp) pure {
    size_t i;
    bool voidTag = false;
    foreach (n; ["br","hr","img","input","meta","link","source","wbr"])
        if (asciiEqualIgnoreCase(tag,n)) voidTag = true;
    while (i < attrs.length) {
        const before = i;
        while (i < attrs.length && asciiWhite(attrs[i])) ++i;
        if (i == attrs.length) return true;
        if (attrs[i] == '/') return !closing && voidTag && i+1==attrs.length;
        if (closing || i == before) return false;
        const start = i;
        while (i < attrs.length && ((attrs[i] >= 'a' && attrs[i] <= 'z') ||
               (attrs[i] >= 'A' && attrs[i] <= 'Z') || (attrs[i] >= '0' && attrs[i] <= '9') ||
               attrs[i] == '-')) ++i;
        if (i == start) return false;
        auto key=attrs[start .. i];
        foreach (ref const prior; outp)
            if (asciiEqualIgnoreCase(key,prior.name)) return false;
        if (outp.length>=16) return false;
        const afterName=i;
        while (i < attrs.length && asciiWhite(attrs[i])) ++i;
        if (i == attrs.length || attrs[i]!='=') {
            outp ~= SerializedAttribute(key,"",false);
            i=afterName; // retain delimiter for next token
            continue;
        }
        ++i;
        while (i < attrs.length && asciiWhite(attrs[i])) ++i;
        if (i == attrs.length) return false;
        size_t valueStart, valueEnd;
        if (attrs[i] == '"' || attrs[i] == '\'') {
            const quote=attrs[i++];
            valueStart=i;
            while (i < attrs.length && attrs[i] != quote) {
                if (attrs[i] == '\0') return false;
                ++i;
            }
            if (i == attrs.length) return false;
            valueEnd=i++;
        } else {
            valueStart=i;
            while (i < attrs.length && !asciiWhite(attrs[i])) {
                const c=attrs[i];
                if (c=='"' || c=='\'' || c=='<' || c=='>' || c=='=' || c==96 || c=='\0') return false;
                ++i;
            }
            if (i==valueStart) return false;
            valueEnd=i;
        }
        outp ~= SerializedAttribute(key,attrs[valueStart .. valueEnd],true);
    }
    return true;
}

private bool transparentSerializedAttributes(string attrs, string tag, bool closing) pure {
    SerializedAttribute[] tokens;
    if (!serializedAttributeTokens(attrs,tag,closing,tokens) || tokens.length>8) return false;
    foreach (ref const att; tokens) {
        if (!att.hasValue) return false;
        bool allowed;
        foreach (common; ["lang","dir","title"])
            if (asciiEqualIgnoreCase(att.name,common)) allowed=true;
        if (asciiEqualIgnoreCase(tag,"a"))
            foreach (a; ["href","rel","target","hreflang"])
                if (asciiEqualIgnoreCase(att.name,a)) allowed=true;
        if (!allowed) return false;
    }
    return true;
}

/// The UI shape gate counts source paragraphs only under an independently
/// declared, nonopaque payload shape; ordinary class/id wrappers or exact
/// direction/alignment presentation are tolerated, but hidden/typed/active
/// declarations cannot be shape evidence. CSS is never executed.
private bool safeShapeStyle(string style) pure {
    static string trim(string value) pure {
        while (value.length && asciiWhite(value[0])) value=value[1 .. $];
        while (value.length && asciiWhite(value[$-1])) value=value[0 .. $-1];
        return value;
    }
    bool direction, aligned;
    size_t i;
    while (i<style.length) {
        size_t end=i;
        while (end<style.length && style[end]!=';') ++end;
        auto declaration=trim(style[i .. end]);
        i=end==style.length ? end : end+1;
        if (!declaration.length) continue;
        size_t colon;
        while (colon<declaration.length && declaration[colon]!=':') ++colon;
        if (colon==declaration.length) return false;
        auto key=trim(declaration[0 .. colon]), value=trim(declaration[colon+1 .. $]);
        if (asciiEqualIgnoreCase(key,"direction")) {
            if (direction || !(asciiEqualIgnoreCase(value,"ltr") || asciiEqualIgnoreCase(value,"rtl"))) return false;
            direction=true;
        } else if (asciiEqualIgnoreCase(key,"text-align")) {
            if (aligned) return false;
            bool known;
            foreach (v; ["start","end","left","right","center","justify"])
                if (asciiEqualIgnoreCase(value,v)) known=true;
            if (!known) return false;
            aligned=true;
        } else return false;
    }
    return true;
}

private bool safeShapeAttributes(string attrs, string tag, bool closing) pure {
    SerializedAttribute[] tokens;
    if (!serializedAttributeTokens(attrs,tag,closing,tokens)) return false;
    foreach (ref const att; tokens) {
        if (!att.hasValue) return false;
        if (asciiEqualIgnoreCase(att.name,"style")) {
            if (!safeShapeStyle(att.value)) return false;
            continue;
        }
        if (asciiEqualIgnoreCase(att.name,"aria-hidden")) {
            if (!asciiEqualIgnoreCase(att.value,"false")) return false;
            continue;
        }
        if (asciiEqualIgnoreCase(att.name,"class") || asciiEqualIgnoreCase(att.name,"id")) {
            import std.algorithm.searching : canFind;
            if (att.value.canFind('&')) return false; // encoded role tokens must not bypass the source-shape veto
            foreach (foreign; ["hidden","hide","mfp-hide","sr-only","visually-hidden","comment","comments",
                    "commentlist","discussion","reply","replies","related","recommendations","sidebar","ads","ad",
                    "advertisement","advertising"])
                if (token(att.value,foreign)) return false;
            continue;
        }
        bool known;
        foreach (common; ["lang","dir","title","aria-label","data-node","href","rel","target","hreflang",
                "src","alt","width","height"])
            if (asciiEqualIgnoreCase(att.name,common)) known=true;
        if (!known) return false;
    }
    return true;
}

/// Common explicit semicolon-terminated HTML named references. Follow the
/// WHATWG mapping, never case-fold or decode unknown/legacy parse-error
/// references. Unknown forms preserve the original byte range as opaque.
private dchar strictNamedEntity(string name) pure nothrow @nogc {
    switch (name) {
        case "amp": case "AMP": return '&';
        case "lt": case "LT": return '<';
        case "gt": case "GT": return '>';
        case "quot": case "QUOT": return 0x22;
        case "apos": return 0x27;
        case "nbsp": return 0xA0;
        case "ensp": return 0x2002;
        case "emsp": return 0x2003;
        case "thinsp": return 0x2009;
        case "zwnj": return 0x200C;
        case "zwj": return 0x200D;
        case "lrm": return 0x200E;
        case "rlm": return 0x200F;
        case "ndash": return 0x2013;
        case "mdash": return 0x2014;
        case "lsquo": return 0x2018;
        case "rsquo": return 0x2019;
        case "ldquo": return 0x201C;
        case "rdquo": return 0x201D;
        case "hellip": return 0x2026;
        case "bull": return 0x2022;
        case "laquo": return 0xAB;
        case "raquo": return 0xBB;
        case "copy": return 0xA9;
        case "reg": return 0xAE;
        case "trade": return 0x2122;
        default: return 0;
    }
}

private dchar strictNumericEntity(string name) pure nothrow @nogc {
    if (!name.length || name[0] != '#') return 0;
    size_t i=1;
    uint base=10, value;
    if (i < name.length && (name[i] == 'x' || name[i] == 'X')) { base=16; ++i; }
    if (i == name.length) return 0;
    for (; i < name.length; ++i) {
        int digit = hexDigit(name[i]);
        if (digit < 0 || digit >= base || value > (0x10FFFF-cast(uint)digit)/base) return 0;
        value = value*base+cast(uint)digit;
    }
    // HTML has replacement/remapping behavior for parse-error values.
    // Abstain instead of guessing those characters.
    if (!value || (value >= 0xD800 && value <= 0xDFFF) ||
            (value < 0x20 && value != 9 && value != 10 && value != 13) ||
            (value >= 0x7F && value <= 0x9F) || (value >= 0xFDD0 && value <= 0xFDEF) ||
            (value & 0xFFFF) >= 0xFFFE) return 0;
    return cast(dchar)value;
}

private bool appendStrictSerializedText(T)(ref T output, string raw) pure {
    size_t i;
    while (i < raw.length) {
        if (raw[i] != '&') {
            size_t end = i+1;
            while (end < raw.length && raw[end] != '&') ++end;
            output.put(raw[i .. end]);
            i = end;
            continue;
        }
        if (i+1 == raw.length) { output.put('&'); return true; }
        const next = raw[i+1];
        const entityLike = next == '#' || (next >= 'a' && next <= 'z') || (next >= 'A' && next <= 'Z');
        if (!entityLike) { output.put('&'); ++i; continue; }
        size_t end = i+1;
        while (end < raw.length && raw[end] != ';' && end-i <= 32 &&
                ((raw[end]>='a' && raw[end]<='z') || (raw[end]>='A' && raw[end]<='Z') ||
                 (raw[end]>='0' && raw[end]<='9') || raw[end]=='#')) ++end;
        if (end >= raw.length || raw[end] != ';' || end-i > 32) return false;
        auto name = raw[i+1 .. end];
        const decoded = next == '#' ? strictNumericEntity(name) : strictNamedEntity(name);
        if (!decoded) return false;
        output.put(decoded);
        i = end+1;
    }
    return true;
}

/// Recognise a narrow serialized p/inline-tag grammar. Opaque markup,
/// attributes carrying hidden/foreign context, malformed tags, or text
/// outside recognized paragraphs are not counted as matching evidence.
/// The verbatim source payload remains intact regardless.
private Projection paragraphProjection(string payload, bool decodedMarkup = false, bool observeShape = false, bool typedBlocks = false) pure {
    Projection outp;
    auto text = appender!string;
    auto shapeText = appender!string;
    string[] stack, shapeStack;
    struct Outer { string name; bool opaque, shapeForbidden; }
    Outer[] outer;
    size_t opaqueOuter, forbiddenOuter;
    size_t begin;
    string blockKind;
    bool inParagraph, paragraphOpaque, paragraphNested, paragraphShapeUnsafe;
    size_t p;
    static bool knownInline(string name) pure {
        foreach (n; ["a","span","em","strong","b","i","u","s","small","sub","sup","mark","abbr","cite","q"])
            if (asciiEqualIgnoreCase(name,n)) return true;
        return false;
    }
    while (p < payload.length) {
        if (payload[p] != '<') {
            size_t e = p;
            while (e < payload.length && payload[e] != '<') ++e;
            if (inParagraph) {
                if (decodedMarkup) { if (!appendStrictSerializedText(text,payload[p .. e])) paragraphOpaque = true; }
                else text.put(payload[p .. e]);
                if (observeShape && !appendStrictSerializedText(shapeText,payload[p .. e])) paragraphShapeUnsafe=true;
            }
            else if (normalize(payload[p .. e]).length) outp.incomplete = true;
            p = e;
            continue;
        }
        const tagStart = p++;
        bool closing;
        if (p < payload.length && payload[p] == '/') { closing = true; ++p; }
        const nameStart = p;
        while (p < payload.length && ((payload[p] >= 'a' && payload[p] <= 'z') ||
                (payload[p] >= 'A' && payload[p] <= 'Z') ||
                (payload[p] >= '0' && payload[p] <= '9') || payload[p] == '-')) ++p;
        auto name = payload[nameStart .. p];
        // A quoted > belongs to an attribute, not the tag boundary.
        size_t attrStart = p;
        char quote = 0;
        while (p < payload.length) {
            auto c = payload[p];
            if (quote) {
                if (c == quote) quote = 0;
            } else if (c == '"' || c == '\'') quote = c;
            else if (c == '>') break;
            ++p;
        }
        if (p == payload.length || quote || !name.length) {
            outp.incomplete = true;
            break;
        }
        auto attrs = payload[attrStart .. p++];
        bool suspiciousAttributes;
        // Allow known ordinary inline attributes without reading them as
        // editorial evidence. Hidden/style/foreign attributes cannot prove
        // a matching visible paragraph. Do not decode unknown attributes.
        if (typedBlocks) suspiciousAttributes = !safeShapeAttributes(attrs,name,closing);
        else if (decodedMarkup) suspiciousAttributes = !transparentSerializedAttributes(attrs,name,closing);
        else {
            import std.ascii : toLower;
            auto folded = attrs.dup;
            foreach (ref c; folded) c = toLower(c);
            import std.algorithm.searching : canFind;
            foreach (bad; ["hidden","style","itemscope","itemtype","class","id","role"])
                if (folded.canFind(bad)) suspiciousAttributes = true;
        }
        const unsafeShapeAttrs=observeShape && !safeShapeAttributes(attrs,name,closing);
        if (observeShape && inParagraph) {
            if (unsafeShapeAttrs) paragraphShapeUnsafe=true;
            if (!asciiEqualIgnoreCase(name,"p")) {
                if (knownInline(name)) {
                    if (!closing) {
                        bool nestedAnchor;
                        if (asciiEqualIgnoreCase(name,"a"))
                            foreach (ancestor; shapeStack)
                                if (asciiEqualIgnoreCase(ancestor,"a")) nestedAnchor=true;
                        if (nestedAnchor || shapeStack.length>=maxDepth) paragraphShapeUnsafe=true;
                        else shapeStack~=name;
                    } else if (!shapeStack.length || !asciiEqualIgnoreCase(shapeStack[$-1],name))
                        paragraphShapeUnsafe=true;
                    else shapeStack.length--;
                } else if (closing || !(asciiEqualIgnoreCase(name,"br") || asciiEqualIgnoreCase(name,"img")))
                    paragraphShapeUnsafe=true;
            }
        }
        const typedHeading=typedBlocks && name.length==2 && (name[0]=='h' || name[0]=='H') && name[1]>='1' && name[1]<='6';
        const typedCaption=typedBlocks && asciiEqualIgnoreCase(name,"figcaption");
        if (asciiEqualIgnoreCase(name,"p") || typedHeading || typedCaption) {
            if (!closing) {
                if (inParagraph) { outp.incomplete = true; paragraphOpaque = true; paragraphNested=true; }
                else {
                    paragraphNested=false; paragraphShapeUnsafe=forbiddenOuter!=0 || unsafeShapeAttrs; shapeStack.length=0;
                    inParagraph = true; begin = tagStart; text = appender!string;
                    if (observeShape) shapeText=appender!string;
                    blockKind=name;
                    paragraphOpaque = suspiciousAttributes || opaqueOuter || (typedCaption && (!outer.length || !asciiEqualIgnoreCase(outer[$-1].name,"figure"))); stack.length = 0;
                }
            } else {
                if (!inParagraph) { outp.incomplete = true; continue; }
                if (decodedMarkup && suspiciousAttributes || (typedBlocks && !asciiEqualIgnoreCase(blockKind,name))) paragraphOpaque = true;
                auto normalized = normalize(text.data);
                if (observeShape && !paragraphNested && !paragraphShapeUnsafe && !shapeStack.length &&
                        outp.observedParagraphs < maxAlternateParagraphs) {
                    import std.uni : isAlpha, isMark, isNumber;
                    size_t meaningfulBytes;
                    auto decodedShape=normalize(shapeText.data);
                    foreach (dchar c; decodedShape)
                        if ((isAlpha(c) && !isMark(c)) || isNumber(c))
                            meaningfulBytes += c<0x80 ? 1 : c<0x800 ? 2 : c<0x10000 ? 3 : 4;
                    if (meaningfulBytes) {
                        ++outp.observedParagraphs;
                        outp.observedTextBytes += meaningfulBytes;
                    }
                }
                if (paragraphOpaque || stack.length) outp.incomplete = true;
                if (normalized.length && !paragraphOpaque && !stack.length) {
                    if (outp.paragraphs.length >= maxAlternateParagraphs) { outp.incomplete = true; break; }
                    outp.paragraphs ~= Paragraph(normalized, begin, p, typedBlocks ? blockKind : "p");
                }
                inParagraph = false;
            }
        } else if (inParagraph && asciiEqualIgnoreCase(name,"br") && !closing && !suspiciousAttributes) {
            text.put(' ');
        } else if (inParagraph && knownInline(name) && !suspiciousAttributes) {
            if (!closing) {
                bool nestedAnchor;
                if (decodedMarkup && asciiEqualIgnoreCase(name,"a"))
                    foreach (ancestor; stack) if (asciiEqualIgnoreCase(ancestor,"a")) nestedAnchor = true;
                if (stack.length >= maxDepth || nestedAnchor) paragraphOpaque = true;
                else stack ~= name;
            } else if (!stack.length || !asciiEqualIgnoreCase(stack[$-1],name)) paragraphOpaque = true;
            else stack.length--;
        } else {
            bool rawText = !closing && (asciiEqualIgnoreCase(name,"script") || asciiEqualIgnoreCase(name,"style") ||
                asciiEqualIgnoreCase(name,"template"));
            if (inParagraph) {
                outp.incomplete = true; paragraphOpaque = true;
            } else if (!rawText) {
                // Exact paragraph matching is only available through known
                // transparent wrappers. Unknown/hidden outer scopes are
                // recorded as opaque and cannot lend paragraph witnesses.
                bool transparent;
                foreach (wrapper; ["html","body","article","main","section","div"])
                    if (asciiEqualIgnoreCase(name,wrapper)) transparent = true;
                if (typedBlocks && asciiEqualIgnoreCase(name,"figure")) transparent=true;
                bool voidTag;
                foreach (tag; ["br","hr","img","input","meta","link","source","wbr"])
                    if (asciiEqualIgnoreCase(name,tag)) voidTag = true;
                if (!closing && !voidTag) {
                    if (outer.length >= maxDepth) { outp.incomplete = true; break; }
                    bool opaque = !transparent || suspiciousAttributes;
                    const shapeForbidden=observeShape && (!transparent || unsafeShapeAttrs);
                    outer ~= Outer(name,opaque,shapeForbidden);
                    if (shapeForbidden) ++forbiddenOuter;
                    if (opaque) { ++opaqueOuter; outp.incomplete = true; }
                } else if (closing) {
                    if (!outer.length || !asciiEqualIgnoreCase(outer[$-1].name,name) ||
                            (decodedMarkup && suspiciousAttributes)) {
                        outp.incomplete = true; break;
                    }
                    if (outer[$-1].opaque) --opaqueOuter;
                    if (outer[$-1].shapeForbidden) --forbiddenOuter;
                    outer.length--;
                } else outp.incomplete = true;
            } else outp.incomplete = true;
            // Do not parse fake paragraph markup inside opaque raw-text
            // script/style/template content as candidate prose.
            if (!closing && asciiEqualIgnoreCase(name,"template")) break; // nested template semantics are opaque
            if (!closing && (asciiEqualIgnoreCase(name,"script") || asciiEqualIgnoreCase(name,"style"))) {
                size_t e = p;
                while (e < payload.length) {
                    if (payload[e] == '<' && e + name.length + 2 < payload.length &&
                            payload[e+1] == '/' &&
                            asciiEqualIgnoreCase(payload[e+2 .. e+2+name.length],name) &&
                            (asciiWhite(payload[e+2+name.length]) || payload[e+2+name.length] == '>')) {
                        while (e < payload.length && payload[e] != '>') ++e;
                        if (e < payload.length) ++e;
                        break;
                    }
                    ++e;
                }
                p = e;
            }
        }
    }
    if (inParagraph || outer.length) {
        outp.incomplete = true;
        if (typedBlocks) outp.paragraphs=null; // no typed proof from unclosed enclosing grammar
    }
    return outp;
}

private bool substantialUiPayload(string raw) pure {
    if (raw.length<256) return false;
    auto shape=paragraphProjection(raw,false,true);
    return shape.observedParagraphs>=2 && shape.observedTextBytes>=200;
}

/// For plain articleBody values only, preserve original payload ranges.
/// Newlines mark paragraph evidence; unknown HTML uses serialized path.
private Projection plainProjection(string payload) pure {
    Projection outp;
    size_t i;
    while (i < payload.length) {
        size_t e = i;
        while (e < payload.length && payload[e] != '\n') ++e;
        auto value = normalize(payload[i .. e]);
        if (value.length) {
            if (outp.paragraphs.length >= maxAlternateParagraphs) { outp.incomplete = true; break; }
            outp.paragraphs ~= Paragraph(value,i,e);
        }
        i = e == payload.length ? e : e+1;
    }
    return outp;
}

private Projection bodyProjection(string payload) pure {
    import std.algorithm.searching : canFind;
    return payload.canFind('<') ? paragraphProjection(payload) : plainProjection(payload);
}

private struct Witness {
    size_t ordinal;
    string text;
}

private bool witnessPath(const ref HtmlTree tree, const ref SemanticAnalysis a,
        size_t at, size_t root, bool trackerEnvelope = false, bool strictWitness = false) pure {
    if (!ownedPath(tree,a,at,false,trackerEnvelope,strictWitness)) return false;
    for (size_t p = at; p != size_t.max; p = tree.nodes[p].parentIndex) {
        if (republishRole(tree.nodes[p]) || tree.nodes[p].name == "textarea" || tree.nodes[p].name == "form")
            return false;
        if (p == root) return true;
        // Distinct nested article roots cannot be borrowed from an enclosing
        // root to corroborate a representation. An articleBody within the
        // same explicitly selected article remains a dependent region.
        if (a.nodes[p].has(SemanticNodeFlag.article) || tree.nodes[p].name == "article" ||
                asciiEqualIgnoreCase(attribute(tree.nodes[p],"role"),"article")) return false;
    }
    return false;
}

private Witness[] witnesses(const ref HtmlTree tree, const ref SemanticAnalysis a, size_t root,
        out bool incomplete, bool trackerEnvelope = false, bool strictWitness = false) pure {
    Witness[] outp;
    if (root >= tree.nodes.length || tree.nodes[root].kind != HtmlNodeKind.element ||
            !ownedPath(tree,a,root,false,trackerEnvelope,strictWitness)) { incomplete = true; return outp; }
    const end = a.nodes[root].subtreeEnd;
    if (end <= root || end > tree.nodes.length) { incomplete = true; return outp; }
    for (size_t i = root; i < end; ++i) {
        const ref n = tree.nodes[i];
        if (n.name != "p" || n.kind != HtmlNodeKind.element || !witnessPath(tree,a,i,root,trackerEnvelope,strictWitness)) continue;
        const paragraphRoot = i;
        auto pEnd = a.nodes[i].subtreeEnd;
        if (pEnd <= i || pEnd > end) { incomplete = true; return outp; }
        bool unsafe;
        auto b = appender!string;
        for (size_t j = i+1; j < pEnd; ++j) {
            const ref child = tree.nodes[j];
            if (!witnessPath(tree,a,j,root,trackerEnvelope,strictWitness)) { unsafe = true; break; }
            if (child.kind == HtmlNodeKind.text) b.put(child.text);
            else if (child.name == "br") b.put(' ');
        }
        i = pEnd-1;
        if (unsafe) continue;
        auto value = normalize(b.data);
        if (!value.length) continue;
        if (outp.length >= maxAlternateWitnesses) { incomplete = true; return outp; }
        outp ~= Witness(paragraphRoot,value);
    }
    return outp;
}

private struct WitnessGroup {
    size_t root;
    Witness[] paragraphs;
    bool incomplete;
}

private void compareProjection(ref AlternateEvidence rec, scope const WitnessGroup[] groups,
        const ref Projection projection) pure {
    rec.projectionIncomplete = projection.incomplete;
    foreach (ref const p; projection.paragraphs) rec.paragraphSpans ~= AlternateTextSpan(p.begin,p.end);
    if (!projection.paragraphs.length) return;
    // Evaluate independent roots separately. Do not stitch two unrelated
    // editorial owners together to manufacture a match.
    size_t bestCount;
    bool ambiguous;
    size_t[] best;
    size_t bestWitnessCount;
    bool bestIncomplete;
    foreach (ref const group; groups) {
        const root = group.root;
        const seen = group.paragraphs;
        if (!seen.length) continue;
        size_t cursor, matched;
        size_t[] positions = new size_t[projection.paragraphs.length];
        positions[] = size_t.max;
        foreach (j, ref const p; projection.paragraphs) {
            size_t k = cursor;
            while (k < seen.length && seen[k].text != p.text) ++k;
            if (k == seen.length) continue;
            positions[j] = seen[k].ordinal;
            cursor = k+1;
            ++matched;
        }
        if (matched && matched == bestCount) ambiguous = true;
        if (matched <= bestCount) continue;
        bestCount = matched; best = positions;
        bestWitnessCount = seen.length;
        bestIncomplete = group.incomplete;
        rec.comparedRoot = root;
        ambiguous = false;
    }
    // No exact ownership claim from a match, including one generic paragraph.
    if (ambiguous || !bestCount || (bestCount < 2 && bestCount != projection.paragraphs.length)) {
        rec.comparedRoot = size_t.max;
        return;
    }
    foreach (i, value; best) rec.paragraphSpans[i].witnessNode = value;
    if (!projection.incomplete && !bestIncomplete && bestCount == projection.paragraphs.length &&
            bestCount == bestWitnessCount)
        rec.relation = AlternateRelation.exactParagraphText;
    else rec.relation = AlternateRelation.partialParagraphText;
}

private void comparePayload(ref AlternateEvidence rec, scope const WitnessGroup[] groups) pure {
    auto projection = rec.plainTextPayload ? plainProjection(rec.payload) :
        (rec.kind == AlternateRepresentationKind.structuredNewsBody ?
            bodyProjection(rec.payload) : paragraphProjection(rec.payload));
    compareProjection(rec,groups,projection);
}

private bool sameProof(const ref AlternateTextSpan lhs, const ref AlternateTextSpan rhs) pure {
    return lhs.begin==rhs.begin && lhs.end==rhs.end && lhs.witnessNode==rhs.witnessNode;
}

/// Add an independently exact text witness, preserving all old proofs.
/// Only explicitly serialized republish fields, never inferred plain
/// structured articleBody format. The raw payload is unmodified.
private bool candidateDecodedMarkup(const ref AlternateEvidence rec) pure {
    import std.algorithm.searching : canFind;
    return rec.kind == AlternateRepresentationKind.republishControl && !rec.plainTextPayload &&
        (rec.payload.canFind('&') || rec.payload.canFind('='));
}

private void compareDecodedMarkup(ref AlternateEvidence rec, scope const WitnessGroup[] strictGroups) pure {
    if (!candidateDecodedMarkup(rec)) return;
    auto projection = paragraphProjection(rec.payload,true);
    AlternateEvidence next = rec;
    next.paragraphSpans = null;
    next.comparedRoot = size_t.max;
    next.relation = AlternateRelation.unresolved;
    compareProjection(next,strictGroups,projection);
    if (next.comparedRoot == size_t.max || (rec.comparedRoot != size_t.max &&
            rec.comparedRoot != next.comparedRoot)) return;
    size_t priorCount, newCount;
    foreach (ref const old; rec.paragraphSpans) {
        if (old.witnessNode == size_t.max) continue;
        ++priorCount;
        bool retained;
        foreach (ref const span; next.paragraphSpans)
            if (sameProof(old,span)) { retained = true; break; }
        if (!retained) return;
    }
    foreach (ref const span; next.paragraphSpans) {
        if (span.witnessNode == size_t.max) continue;
        ++newCount;
        bool inherited;
        foreach (ref const old; rec.paragraphSpans)
            if (sameProof(old,span)) { inherited = true; break; }
        if (inherited) continue;
        string text;
        foreach (ref const p; projection.paragraphs)
            if (p.begin==span.begin && p.end==span.end) { text=p.text; break; }
        if (!text.length) return;
        size_t sourceOccurrences, payloadOccurrences;
        foreach (ref const p; projection.paragraphs) if (p.text==text) ++payloadOccurrences;
        foreach (ref const group; strictGroups)
            if (group.root==next.comparedRoot)
                foreach (ref const w; group.paragraphs) if (w.text==text) ++sourceOccurrences;
        if (payloadOccurrences!=1 || sourceOccurrences!=1) return;
    }
    if (newCount <= priorCount || newCount < 2) return;
    rec.paragraphSpans=next.paragraphSpans;
    rec.comparedRoot=next.comparedRoot;
    rec.relation=next.relation;
    rec.projectionIncomplete=next.projectionIncomplete;
    rec.decodedSerializedComparison=true;
}

/// Exact cross-structure observations only within an independently declared
/// editorial owner. A native heading/caption is not a paragraph, so keep
/// its raw bytes in the paragraph residual and never adjust relation/routing.
private void compareTypedSourceBlocks(ref AlternateEvidence rec, const ref HtmlTree tree,
        const ref SemanticAnalysis a, size_t root) pure {
    if (!rec.declaredPostIdentifier || rec.sourceArticleRoot!=root ||
            rec.comparedRoot!=root || rec.kind!=AlternateRepresentationKind.republishControl || rec.plainTextPayload) return;
    size_t oldProofs;
    foreach (ref const p; rec.paragraphSpans) oldProofs+=p.witnessNode!=size_t.max;
    if (oldProofs<2) return;
    auto projection=paragraphProjection(rec.payload,true,false,true);
    bool incomplete;
    auto sourceParagraphs=witnesses(tree,a,root,incomplete,true,true);
    if (incomplete || root>=tree.nodes.length) return;
    struct TypedWitness { size_t node; string kind,text; }
    TypedWitness[] typed;
    bool typedPath(size_t at) pure {
        if (!witnessPath(tree,a,at,root,true,true)) return false;
        bool ownerReached;
        for (size_t p=at; p!=size_t.max; p=tree.nodes[p].parentIndex) {
            if (p==root) ownerReached=true;
            const ref n=tree.nodes[p];
            if (n.kind!=HtmlNodeKind.element) continue;
            foreach (opaque; ["canvas","svg","math","iframe","noscript","xmp","textarea","script","template","object","embed"])
                if (n.name==opaque) return false;
            foreach (hiddenMarker; ["hidden","hide","mfp-hide","sr-only","visually-hidden","screen-reader-text"])
                if (marker(n,hiddenMarker)) return false;
            if (!ownerReached && (hasAttribute(n,"itemscope") || hasAttribute(n,"itemtype") || hasAttribute(n,"itemprop") ||
                    hasAttribute(n,"role") || hasAttribute(n,"contenteditable"))) return false;
        }
        return true;
    }
    const end=a.nodes[root].subtreeEnd;
    for (size_t i=root+1; i<end; ++i) {
        const ref n=tree.nodes[i];
        if (n.kind!=HtmlNodeKind.element) continue;
        const caption=n.name=="figcaption";
        const heading=n.name.length==2 && n.name[0]=='h' && n.name[1]>='1' && n.name[1]<='6';
        if (!caption && !heading) continue;
        if (caption && (n.parentIndex>=i || tree.nodes[n.parentIndex].name!="figure" ||
                !typedPath(n.parentIndex))) continue;
        if (!typedPath(i)) continue;
        const blockRoot=i;
        const blockEnd=a.nodes[i].subtreeEnd;
        if (blockEnd<=i || blockEnd>end) return;
        bool safe=true; auto text=appender!string;
        for (size_t j=i+1; j<blockEnd; ++j) {
            const ref child=tree.nodes[j];
            if (!typedPath(j)) { safe=false; break; }
            if (child.kind==HtmlNodeKind.text) { text.put(child.text); continue; }
            if (child.name=="br") { text.put(' '); continue; }
            bool inlineNode;
            foreach (name; ["a","span","em","strong","b","i","u","s","small","sub","sup","mark","abbr","cite","q"])
                if (child.name==name) inlineNode=true;
            if (!inlineNode || hasAttribute(child,"role")) { safe=false; break; }
        }
        i=blockEnd-1;
        if (!safe) continue;
        auto value=normalize(text.data);
        if (!value.length) continue;
        if (typed.length>=maxAlternateWitnesses) return;
        typed~=TypedWitness(blockRoot,n.name,value);
    }
    foreach (ref const p; projection.paragraphs) {
        bool inherited;
        foreach (ref const old; rec.paragraphSpans)
            if (old.witnessNode!=size_t.max && old.begin==p.begin && old.end==p.end) inherited=true;
        if (inherited) continue;
        size_t payloadCount, sourceCount;
        foreach (ref const q; projection.paragraphs) if (q.text==p.text) ++payloadCount;
        foreach (ref const q; sourceParagraphs) if (q.text==p.text) ++sourceCount;
        if (payloadCount!=1 || sourceCount) continue;
        size_t matching=size_t.max;
        foreach (j, ref const q; typed) if (q.text==p.text) { ++sourceCount; matching=j; }
        if (sourceCount!=1) continue;
        const ref q=typed[matching];
        if (!asciiEqualIgnoreCase(p.kind,"p") && !asciiEqualIgnoreCase(p.kind,q.kind)) continue;
        rec.typedTextSpans~=AlternateTypedTextSpan(p.begin,p.end,q.node,q.kind,p.kind);
    }
}

/// Retain the byte complement of matched paragraph spans, not a claim
/// of byte-level corroboration of matched markup. This includes
/// wrappers, opaque markup and unmatched substantive text, so the ranges
/// are not classified as unique editorial content or authorized attribution.
private void locateUncorroborated(ref AlternateEvidence rec) pure {
    size_t cursor;
    foreach (ref const p; rec.paragraphSpans) {
        if (p.witnessNode == size_t.max) continue;
        if (p.begin > cursor) rec.uncorroboratedRanges ~= AlternatePayloadRange(cursor,p.begin);
        cursor = p.end;
    }
    if (cursor < rec.payload.length)
        rec.uncorroboratedRanges ~= AlternatePayloadRange(cursor,rec.payload.length);
}

private bool schemaContext(string value) pure {
    return value == "https://schema.org" || value == "https://schema.org/" ||
        value == "http://schema.org" || value == "http://schema.org/";
}

private bool schemaTerm(string value, bool compact) pure {
    import std.algorithm.searching : startsWith;
    return compact || value.startsWith("https://schema.org/") ||
        value.startsWith("http://schema.org/");
}

private bool exactNewsObject(const ref JSONValue node, bool compact) pure {
    auto type = "@type" in node.object;
    if (type is null) return false;
    bool article;
    if (type.type == JSONType.string) return schemaTerm(type.str,compact) && allowedArticleType(type.str);
    if (type.type != JSONType.array) return false;
    foreach (ref const value; type.array) {
        if (value.type != JSONType.string || !schemaTerm(value.str,compact)) return false;
        if (allowedArticleType(value.str)) article = true;
        else if (!allowedContainerType(value.str) || value.str == "WebPage" ||
                value.str == "https://schema.org/WebPage" || value.str == "http://schema.org/WebPage") return false;
    }
    return article;
}

private bool graphContainer(const ref JSONValue node, bool compact) pure {
    auto type = "@type" in node.object;
    if (type is null) return true;
    return type.type == JSONType.string && schemaTerm(type.str,compact) && (type.str == "WebPage" ||
        type.str == "https://schema.org/WebPage" || type.str == "http://schema.org/WebPage");
}

/// Exact declared page identity, never a trusted origin/network address.
private struct CanonicalPage {
    size_t node = size_t.max;
    string url;
}

private int hexDigit(char c) pure nothrow @nogc {
    if (c >= '0' && c <= '9') return c-'0';
    if (c >= 'a' && c <= 'f') return c-'a'+10;
    if (c >= 'A' && c <= 'F') return c-'A'+10;
    return -1;
}

private bool uriSyntax(string value) pure {
    import core.exception : UnicodeException;
    import std.uni : isControl, isFormat;
    try {
        foreach (dchar c; value) {
            if (isWhite(c) || isControl(c) || isFormat(c) || c == '#' || c == '\\' ||
                    c == '<' || c == '>' || c == '"' || c == '{' || c == '}' ||
                    c == '|' || c == '^' || c == 96) return false;
        }
    } catch (UnicodeException) return false;
    for (size_t i=0; i<value.length; ++i) {
        if (value[i] != '%') continue;
        if (i+2 >= value.length || hexDigit(value[i+1]) < 0 || hexDigit(value[i+2]) < 0) return false;
        i += 2;
    }
    return true;
}

private bool meaningfulUriFragment(string source) pure {
    if (!uriSyntax(source)) return false;
    auto decoded = appender!string;
    for (size_t i=0; i<source.length; ++i) {
        if (source[i] != '%') { decoded.put(source[i]); continue; }
        decoded.put(cast(char)(16*hexDigit(source[i+1])+hexDigit(source[i+2])));
        i += 2;
    }
    import core.exception : UnicodeException;
    import std.uni : isAlpha, isMark, isNumber, isControl, isFormat;
    bool meaningful;
    try {
        validate(decoded.data);
        foreach (dchar c; decoded.data) {
            if (isControl(c) || isFormat(c)) return false;
            meaningful |= (isAlpha(c) && !isMark(c)) || isNumber(c);
        }
    } catch (UnicodeException) return false;
    return meaningful;
}

private bool canonicalUrl(string value) pure {
    import std.algorithm.searching : startsWith;
    size_t start;
    if (value.startsWith("https://")) start = 8;
    else if (value.startsWith("http://")) start = 7;
    else return false;
    if (value.length > 4096 || value.length <= start) return false;
    if (!uriSyntax(value)) return false;
    size_t end = start;
    while (end < value.length && value[end] != '/' && value[end] != '?') ++end;
    if (end == start) return false;
    // Restrict this evidence path to ordinary unambiguous ASCII hostnames
    // with an optional decimal port; unsupported authority syntax abstains.
    auto authority = value[start .. end];
    size_t hostEnd;
    bool hostCharacter;
    for (; hostEnd < authority.length && authority[hostEnd] != ':'; ++hostEnd) {
        char c = authority[hostEnd];
        bool alnum = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9');
        if (!alnum && c != '-' && c != '.') return false;
        if (hostEnd && ((c == '-' && authority[hostEnd-1] == '.') ||
                (c == '.' && (authority[hostEnd-1] == '-' || authority[hostEnd-1] == '.')))) return false;
        hostCharacter |= alnum;
    }
    if (!hostCharacter || authority[0] == '.' || authority[0] == '-' ||
            authority[hostEnd-1] == '.' || authority[hostEnd-1] == '-') return false;
    if (hostEnd == authority.length) return true;
    if (++hostEnd == authority.length) return false;
    uint port;
    for (; hostEnd < authority.length; ++hostEnd) {
        auto c = authority[hostEnd];
        if (c < '0' || c > '9') return false;
        port = port*10 + (c-'0');
        if (port > 65535) return false;
    }
    return port > 0;
}

private bool directDocumentHead(const ref HtmlTree tree, size_t at) pure {
    const parent = tree.nodes[at].parentIndex;
    if (parent == size_t.max || tree.nodes[parent].name != "head") return false;
    const html = tree.nodes[parent].parentIndex;
    return html != size_t.max && tree.nodes[html].name == "html" &&
        tree.nodes[html].parentIndex == size_t.max;
}

private CanonicalPage canonicalPage(const ref HtmlTree tree, const ref SemanticAnalysis a) pure {
    CanonicalPage result;
    foreach (i, ref const n; tree.nodes) {
        if (n.kind != HtmlNodeKind.element || n.name != "link" ||
                !token(attribute(n,"rel"),"canonical")) continue;
        // Conflicting or even duplicated canonical claims, body lookalikes
        // and invalid paths are not independent identity authority.
        if (result.node != size_t.max || !directDocumentHead(tree,i) || !ownedPath(tree,a,i,true) ||
                !asciiEqualIgnoreCase(normalize(attribute(n,"rel")),"canonical") ||
                hasAttribute(n,"itemprop") || hasAttribute(n,"itemscope"))
            return CanonicalPage.init;
        const url = attribute(n,"href");
        if (!canonicalUrl(url)) return CanonicalPage.init;
        result = CanonicalPage(i,url);
    }
    return result;
}

private string schemaName(string type) pure {
    foreach (prefix; ["https://schema.org/","http://schema.org/"])
        if (type.length > prefix.length && type[0 .. prefix.length] == prefix)
            return type[prefix.length .. $];
    return type;
}

/// Generic typed article evidence requires independent page identity, unlike
/// the previously reviewed narrowly typed NewsArticle route.
private string genericArticleType(const ref JSONValue node, bool compact) pure {
    auto type = "@type" in node.object;
    if (type is null) return null;
    string article;
    bool check(string value) pure {
        if (!schemaTerm(value,compact)) return false;
        auto name = schemaName(value);
        if (name == "BlogPosting") article = name;
        else if (name == "Article") { if (!article.length) article = name; }
        else if (name != "CreativeWork" && name != "Thing") return false;
        return true;
    }
    if (type.type == JSONType.string) return check(type.str) ? article : null;
    if (type.type != JSONType.array) return null;
    foreach (ref const value; type.array)
        if (value.type != JSONType.string || !check(value.str)) return null;
    return article;
}

private const(JSONValue)* declaredProperty(const ref JSONValue node, string name, bool compact,
        out bool conflict) pure {
    const(JSONValue)* result;
    foreach (key; [name,"https://schema.org/" ~ name,"http://schema.org/" ~ name]) {
        if (key == name && !compact) continue;
        auto value = key in node.object;
        if (value is null) continue;
        if (result !is null) { conflict = true; return null; }
        result = value;
    }
    return result;
}

private bool pageEntityReference(const ref JSONValue value, string page, bool compact) pure {
    if (value.type == JSONType.string) return value.str == page;
    if (value.type != JSONType.object) return false;
    auto ctx = "@context" in value.object;
    if (ctx !is null) {
        if (ctx.type != JSONType.string || !schemaContext(ctx.str)) return false;
        compact = true;
    }
    if (!compact && ("url" in value.object) !is null) return false;
    auto type = "@type" in value.object;
    if (type !is null && (type.type != JSONType.string || !schemaTerm(type.str,compact) ||
            schemaName(type.str) != "WebPage")) return false;
    auto id = "@id" in value.object;
    if (id is null || id.type != JSONType.string || id.str != page) return false;
    bool conflict;
    auto url = declaredProperty(value,"url",compact,conflict);
    if (conflict || (url !is null && (url.type != JSONType.string || url.str != page))) return false;
    foreach (key; value.object.keys)
        if (key != "@id" && key != "@type" && key != "@context" && key != "url" &&
                key != "https://schema.org/url" && key != "http://schema.org/url") return false;
    return true;
}

private bool articleIdentifier(string id, string page) pure {
    if (id == page) return true;
    if (id.length <= page.length+1 || id.length > page.length+257 || id[0 .. page.length] != page ||
            id[page.length] != '#') return false;
    return meaningfulUriFragment(id[page.length+1 .. $]);
}

private bool exactCanonicalBinding(const ref JSONValue node, bool compact, string page,
        bool requireIdentity = true) pure {
    if (!page.length) return false;
    // Unmapped compact claims are not schema terms, but also cannot lend
    // authority under the stricter generalized identity proof.
    if (!compact && (("url" in node.object) !is null || ("mainEntityOfPage" in node.object) !is null)) return false;
    bool conflict, any;
    auto url = declaredProperty(node,"url",compact,conflict);
    if (conflict) return false;
    if (url !is null) {
        if (url.type != JSONType.string || url.str != page) return false;
        any = true;
    }
    auto main = declaredProperty(node,"mainEntityOfPage",compact,conflict);
    if (conflict) return false;
    if (main !is null) {
        if (!pageEntityReference(*main,page,compact)) return false;
        any = true;
    }
    auto id = "@id" in node.object;
    if (id !is null) {
        if (id.type != JSONType.string || !articleIdentifier(id.str,page)) return false;
        any = true;
    }
    return any || !requireIdentity;
}

private struct StructuredBody {
    string raw;
    string type; // empty for existing NewsArticle route
}

private void collectBodies(ref const JSONValue node, ref StructuredBody[] bodies,
        bool compact = false, string canonical = null) pure {
    if (bodies.length > maxAlternateRepresentations) return;
    if (node.type == JSONType.array) {
        foreach (ref const child; node.array) collectBodies(child,bodies,compact,canonical);
    } else if (node.type == JSONType.object) {
        auto ctx = "@context" in node.object;
        if (ctx !is null) {
            // Do not resolve remote contexts, custom aliases, term remappings
            // or multiple conflicting contexts in this bounded projection.
            if (ctx.type != JSONType.string || !schemaContext(ctx.str)) return;
            compact = true;
        }
        bool news = exactNewsObject(node,compact);
        string generic;
        if (!news && canonical.length) {
            generic = genericArticleType(node,compact);
            if (generic.length && (!exactCanonicalBinding(node,compact,canonical) ||
                    (!compact && ("articleBody" in node.object) !is null))) generic = null;
        }
        if (news || generic.length) {
            bool conflict;
            auto value = declaredProperty(node,"articleBody",compact,conflict);
            if (conflict) return;
            if (value !is null && value.type == JSONType.string && value.str.length)
                bodies ~= StructuredBody(value.str,generic);
        }
        if (graphContainer(node,compact)) {
            string childCanonical = canonical;
            if (childCanonical.length) {
                bool mainConflict;
                auto ignoredMain = declaredProperty(node,"mainEntity",compact,mainConflict);
                if (!exactCanonicalBinding(node,compact,canonical,false) || mainConflict ||
                        (!compact && ("mainEntity" in node.object) !is null)) childCanonical = null;
            }
            foreach (key; ["@graph","mainEntity","https://schema.org/mainEntity","http://schema.org/mainEntity"]) {
                if (key == "mainEntity" && !compact) continue;
                auto child = key in node.object;
                if (child !is null) collectBodies(*child,bodies,compact,childCanonical);
            }
        }
    }
}

/// JSON was already admitted by the strict parser. Reject duplicate member
/// names (including escaped spellings) before interpreting its object array.
private bool duplicateKeys(string raw) pure {
    bool[string][] scopes;
    size_t i;
    while (i < raw.length) {
        const c = raw[i++];
        if (c == '{') scopes ~= cast(bool[string])null;
        else if (c == '}') { if (!scopes.length) return true; scopes.length--; }
        else if (c == '"') {
            const start = i-1;
            while (i < raw.length) {
                const cc = raw[i++];
                if (cc == '\\') { if (i == raw.length) return true; ++i; }
                else if (cc == '"') break;
            }
            size_t next = i;
            while (next < raw.length && asciiWhite(raw[next])) ++next;
            if (next < raw.length && raw[next] == ':') {
                if (!scopes.length) return true;
                string key;
                try key = parseJSON(raw[start .. i], 2, JSONOptions.strictParsing).str;
                catch (Exception) return true;
                if ((key in scopes[$-1]) !is null) return true;
                scopes[$-1][key] = true;
            }
        }
    }
    return scopes.length != 0;
}

private bool compatibleFacts(const ref HtmlTree source, const ref SemanticAnalysis analysis) pure {
    const n = source.nodes.length;
    if (!analysis.valid || analysis.nodes.length != n || n > maxNodes) return false;
    size_t[maxDepth+1] stack;
    size_t depth;
    foreach (i, ref const node; source.nodes) {
        while (depth && analysis.nodes[stack[depth-1]].subtreeEnd == i) --depth;
        const parent = depth ? stack[depth-1] : size_t.max;
        if (node.parentIndex != parent || analysis.nodes[i].subtreeEnd <= i ||
                analysis.nodes[i].subtreeEnd > n) return false;
        if (depth && analysis.nodes[i].subtreeEnd > analysis.nodes[parent].subtreeEnd) return false;
        if (depth && source.nodes[parent].kind != HtmlNodeKind.element) return false;
        if (node.kind == HtmlNodeKind.text) {
            if (analysis.nodes[i].subtreeEnd != i+1 || !analysis.nodes[i].has(SemanticNodeFlag.text))
                return false;
        } else if (!analysis.nodes[i].has(SemanticNodeFlag.element)) return false;
        if (depth >= stack.length) return false;
        stack[depth++] = i;
    }
    while (depth && analysis.nodes[stack[depth-1]].subtreeEnd == n) --depth;
    return depth == 0;
}

package AlternateEvidenceResult collectAlternateRepresentationsTrusted(const ref HtmlTree source,
        const ref SemanticAnalysis analysis, scope const size_t[] editorialRoots,
        bool generalizeDeclaredControls = false, bool generalizeStructuredBodies = false,
        bool corroborateMarkupEntities = false, bool generalizeUiControls = false, bool corroborateTypedBlocks = false) pure {
    AlternateEvidenceResult result;
    if (!compatibleFacts(source,analysis)) return result;
    if (editorialRoots.length > maxAlternateEditorialRoots) { result.limitExceeded = true; return result; }
    result.valid = true;
    size_t total, jsonScanned, uiChecks;
    WitnessGroup[] groups, strictGroups;
    bool compared, strictCompared, trackerScanned, canonicalScanned;
    TrackerScope tracker;
    CanonicalPage page;
    bool add(AlternateRepresentationKind kind, size_t node, size_t role, size_t ordinal, string raw,
            bool presentationHidden = false, bool protectedRoute = false,
            size_t declaredOwner = size_t.max, bool plainText = false,
            size_t canonicalNode = size_t.max, string objectType = null,
            UiControlProof ui = UiControlProof.init) pure {
        if (!raw.length) return true;
        if (raw.length > maxAlternatePayloadBytes || raw.length > maxAlternateAggregateBytes-total ||
                result.records.length >= maxAlternateRepresentations) return false;
        try validate(raw); catch (UTFException) { return true; }
        total += raw.length;
        AlternateEvidence rec;
        rec.kind = kind; rec.sourceNode = node; rec.evidenceRoot = role;
        rec.objectOrdinal = ordinal; rec.payload = raw.idup; rec.presentationHidden = presentationHidden;
        rec.protectedRoutingEligible = protectedRoute;
        rec.declaredPostIdentifier = declaredOwner != size_t.max;
        rec.plainTextPayload = plainText;
        rec.sourcePageCanonicalNode = canonicalNode;
        rec.sourceObjectType = objectType;
        if (ui.valid) {
            rec.sourceControlModuleNode=ui.moduleNode;
            rec.sourceControlTriggerNode=ui.triggerNode;
            rec.sourceControlContainerNode=ui.containerNode;
        }
        rec.sourceArticleRoot = rec.declaredPostIdentifier ? declaredOwner :
            (canonicalNode != size_t.max || ui.valid) ? size_t.max : enclosingSourceArticle(source,analysis,role);
        if (rec.declaredPostIdentifier) {
            // Exact owner is already known by a source declaration. Do not
            // lend a different selected editorial root even as comparison.
            bool incomplete;
            auto visible = witnesses(source,analysis,declaredOwner,incomplete,true);
            auto ownerGroup = [WitnessGroup(declaredOwner,visible,incomplete)];
            comparePayload(rec,ownerGroup);
            if (corroborateMarkupEntities && candidateDecodedMarkup(rec)) {
                bool strictIncomplete;
                auto strictVisible=witnesses(source,analysis,declaredOwner,strictIncomplete,true,true);
                compareDecodedMarkup(rec,[WitnessGroup(declaredOwner,strictVisible,strictIncomplete)]);
            }
        } else {
            if (!compared) {
                foreach (root; editorialRoots) {
                    bool incomplete;
                    auto visible = witnesses(source,analysis,root,incomplete);
                    groups ~= WitnessGroup(root,visible,incomplete);
                }
                compared = true;
            }
            comparePayload(rec,groups);
            if (corroborateMarkupEntities && candidateDecodedMarkup(rec)) {
                if (!strictCompared) {
                    foreach (root; editorialRoots) {
                        bool incomplete;
                        auto visible = witnesses(source,analysis,root,incomplete,false,true);
                        strictGroups ~= WitnessGroup(root,visible,incomplete);
                    }
                    strictCompared=true;
                }
                compareDecodedMarkup(rec,strictGroups);
            }
        }
        if (corroborateTypedBlocks && rec.declaredPostIdentifier)
            compareTypedSourceBlocks(rec,source,analysis,declaredOwner);
        locateUncorroborated(rec);
        result.records ~= rec;
        return true;
    }
    foreach (at, ref const n; source.nodes) {
        if (n.kind != HtmlNodeKind.element || (n.name != "textarea" && n.name != "script")) continue;
        const end = analysis.nodes[at].subtreeEnd;
        if (end <= at || end > source.nodes.length) { result = AlternateEvidenceResult.init; return result; }
        if (n.name == "textarea") {
            auto id = attribute(n,"id");
            bool trackerClaim = generalizeDeclaredControls && (id == trackerHtmlId || id == trackerPlainId);
            auto role = size_t.max;
            bool presentationHidden, protectedRoute, plainText;
            size_t declaredOwner = size_t.max;
            UiControlProof ui;
            bool legacySource;
            if (trackerClaim) {
                if (!trackerScanned) { tracker = trackerScope(source,analysis); trackerScanned = true; }
                if (!trackerPath(source,analysis,at,tracker,presentationHidden)) continue;
                role = tracker.modal; declaredOwner = tracker.owner; plainText = at == tracker.plainText;
            } else {
                role = roleRoot(source,at);
                legacySource = role != size_t.max &&
                    republishSourcePath(source,analysis,at,role,presentationHidden);
                protectedRoute = presentationHidden; // old reviewed path exclusively
                if (generalizeUiControls) ui=linkedUiControl(source,analysis,at,uiChecks);
                if (!legacySource && !ui.valid) continue;
            }
            auto raw = appender!string;
            bool plain = true;
            for (size_t j = at+1; j < end; ++j) {
                const ref text = source.nodes[j];
                if (text.kind != HtmlNodeKind.text || text.parentIndex != at) { plain = false; break; }
                if (text.text.length > maxAlternatePayloadBytes - raw.data.length) {
                    result.limitExceeded = true; result.records = null; return result;
                }
                raw.put(text.text);
            }
            if (!plain) continue;
            import std.algorithm.searching : canFind;
            if (!plainText && (!raw.data.canFind('<') || !raw.data.canFind('>'))) continue; // no serialized representation claim
            if (ui.valid) {
                if (substantialUiPayload(raw.data)) {
                    role=ui.evidenceRoot;
                    presentationHidden=true;
                    protectedRoute=false;
                } else {
                    ui=UiControlProof.init;
                    if (!legacySource) continue;
                }
            }
            if (!add(AlternateRepresentationKind.republishControl,at,role,0,raw.data,presentationHidden,
                    protectedRoute,declaredOwner,plainText,size_t.max,null,ui)) {
                result.limitExceeded = true; result.records = null; return result;
            }
        } else {
            if (attribute(n,"type") != "application/ld+json" || !ownedPath(source,analysis,at,true)) continue;
            auto raw = appender!string;
            bool plain = true;
            for (size_t j = at+1; j < end; ++j) {
                const ref text = source.nodes[j];
                if (text.kind != HtmlNodeKind.text || text.parentIndex != at) { plain = false; break; }
                if (text.text.length > maxAlternatePayloadBytes - raw.data.length) {
                    result.limitExceeded = true; result.records = null; return result;
                }
                raw.put(text.text);
            }
            if (!plain || !raw.data.length) continue;
            if (raw.data.length > maxAlternateAggregateBytes-jsonScanned) {
                result.limitExceeded = true; result.records = null; return result;
            }
            jsonScanned += raw.data.length;
            JSONValue root;
            try root = parseJSON(raw.data,32,JSONOptions.strictParsing);
            catch (Exception) continue;
            if (duplicateKeys(raw.data)) continue;
            StructuredBody[] bodies;
            string canonical;
            if (generalizeStructuredBodies && directDocumentHead(source,at) &&
                    !hasAttribute(n,"itemprop") && !hasAttribute(n,"itemscope")) {
                if (!canonicalScanned) { page = canonicalPage(source,analysis); canonicalScanned = true; }
                canonical = page.url;
            }
            collectBodies(root,bodies,false,canonical);
            foreach (ordinal,body; bodies)
                if (!add(AlternateRepresentationKind.structuredNewsBody,at,at,ordinal,body.raw,
                        false,false,size_t.max,false,
                        body.type.length ? page.node : size_t.max,body.type)) {
                    result.limitExceeded = true; result.records = null; return result;
                }
        }
    }
    return result;
}

/// Public library boundary obtains facts from the actual supplied tree.
/// Internal effects stage may share its verified same-parse facts.
AlternateEvidenceResult collectAlternateRepresentations(const ref HtmlTree source,
        scope const size_t[] editorialRoots, bool generalizeDeclaredControls = false, bool generalizeStructuredBodies = false,
        bool corroborateMarkupEntities = false, bool generalizeUiControls = false, bool corroborateTypedBlocks = false) pure {
    auto analysis = analyzeSemanticHtml(source);
    return collectAlternateRepresentationsTrusted(source,analysis,editorialRoots,generalizeDeclaredControls,generalizeStructuredBodies,corroborateMarkupEntities,generalizeUiControls,corroborateTypedBlocks);
}

private string quoted(string value) pure {
    auto outp = appender!string;
    outp.put('"');
    immutable hex = "0123456789abcdef";
    foreach (ubyte b; cast(const(ubyte)[])value) {
        if (b == '"' || b == '\\') {
            outp.put('\\'); outp.put(cast(char)b);
        } else if (b < 0x20) {
            outp.put("\\u00"); outp.put(hex[b >> 4]); outp.put(hex[b & 15]);
        } else outp.put(cast(char)b);
    }
    outp.put('"');
    return outp.data;
}

/// Additive deterministic evidence payload. Contains inert raw strings only;
/// readers must not render or execute payload markup. No output on a limit
/// failure; callers may explicitly quarantine rather than silently truncate.
string encodeAlternateRepresentationEvidence(const ref AlternateEvidenceResult result) pure {
    if (!result.valid || result.limitExceeded) return null;
    auto b = appender!string;
    b.put("{\"version\":1,\"representations\":[");
    foreach (i, ref const r; result.records) {
        if (i) b.put(',');
        b.put("{\"sourceNode\":"); b.put(to!string(r.sourceNode));
        b.put(",\"evidenceRoot\":"); b.put(to!string(r.evidenceRoot));
        b.put(",\"objectOrdinal\":"); b.put(to!string(r.objectOrdinal));
        b.put(",\"kind\":"); b.put(quoted(to!string(r.kind)));
        b.put(",\"relation\":"); b.put(quoted(to!string(r.relation)));
        b.put(",\"comparedRoot\":"); b.put(r.comparedRoot == size_t.max ? "null" : to!string(r.comparedRoot));
        b.put(",\"sourceArticleRoot\":"); b.put(r.sourceArticleRoot == size_t.max ? "null" : to!string(r.sourceArticleRoot));
        if (r.declaredPostIdentifier) b.put(",\"sourceOwnerEvidence\":\"declaredPostIdentifier\"");
        if (r.sourcePageCanonicalNode != size_t.max) {
            b.put(",\"sourceOwnerEvidence\":\"declaredCanonicalPage\",\"sourcePageCanonicalNode\":");
            b.put(to!string(r.sourcePageCanonicalNode));
            b.put(",\"sourceObjectType\":"); b.put(quoted(r.sourceObjectType));
        }
        if (r.plainTextPayload) b.put(",\"payloadFormat\":\"plainText\"");
        if (r.decodedSerializedComparison) b.put(",\"comparisonMethod\":\"decodedSerializedText\"");
        if (r.sourceControlModuleNode!=size_t.max) {
            b.put(",\"sourceControlEvidence\":\"declaredUiControl\",\"sourceControlModuleNode\":");
            b.put(to!string(r.sourceControlModuleNode));
            b.put(",\"sourceControlTriggerNode\":"); b.put(to!string(r.sourceControlTriggerNode));
            b.put(",\"sourceControlContainerNode\":"); b.put(to!string(r.sourceControlContainerNode));
        }
        if (r.typedTextSpans.length) {
            b.put(",\"typedTextSpans\":[");
            foreach (j, ref const p; r.typedTextSpans) {
                if (j) b.put(',');
                b.put("{\"begin\":"); b.put(to!string(p.begin));
                b.put(",\"end\":"); b.put(to!string(p.end));
                b.put(",\"witnessNode\":"); b.put(to!string(p.witnessNode));
                b.put(",\"sourceBlockKind\":"); b.put(quoted(p.sourceBlockKind));
                b.put(",\"payloadBlockKind\":"); b.put(quoted(p.payloadBlockKind)); b.put('}');
            }
            b.put(']');
        }
        b.put(",\"projectionIncomplete\":"); b.put(r.projectionIncomplete ? "true" : "false");
        b.put(",\"presentationHidden\":"); b.put(r.presentationHidden ? "true" : "false");
        b.put(",\"payload\":"); b.put(quoted(r.payload));
        b.put(",\"paragraphSpans\":[");
        foreach (j, ref const p; r.paragraphSpans) {
            if (j) b.put(',');
            b.put("{\"begin\":"); b.put(to!string(p.begin));
            b.put(",\"end\":"); b.put(to!string(p.end));
            b.put(",\"witnessNode\":"); b.put(p.witnessNode == size_t.max ? "null" : to!string(p.witnessNode));
            b.put('}');
        }
        b.put("],\"uncorroboratedRanges\":[");
        foreach (j, ref const range; r.uncorroboratedRanges) {
            if (j) b.put(',');
            b.put("{\"begin\":"); b.put(to!string(range.begin));
            b.put(",\"end\":"); b.put(to!string(range.end)); b.put('}');
        }
        b.put("]}");
    }
    b.put("]}");
    import domain.document_metadata : maxStructuredSectionPayloadBytes;
    return b.data.length <= maxStructuredSectionPayloadBytes ? b.data : null;
}

unittest {
    import effects.html_tree : parseHtml;
    import std.algorithm.searching : canFind;
    auto parsed = parseHtml(cast(const(ubyte)[])(
        "<article><p>Published source paragraph one.</p><p>Published source paragraph two.</p></article>" ~
        "<div class='republish-popup'><textarea>&lt;p&gt;Published source paragraph one.&lt;/p&gt;" ~
        "&lt;p&gt;Published source paragraph two.&lt;/p&gt;&lt;p&gt;Unique correction retained.&lt;/p&gt;" ~
        "&lt;script&gt;opaque string&lt;/script&gt;</textarea></div>"));
    assert(parsed.isParsed);
    auto a = analyzeSemanticHtml(parsed.tree);
    size_t owner;
    foreach (i, ref const n; parsed.tree.nodes) if (n.name == "article") owner = i;
    auto result = collectAlternateRepresentationsTrusted(parsed.tree,a,[owner]);
    assert(result.valid && !result.limitExceeded && result.records.length == 1);
    assert(normalize("Published source paragraph one.") == "Published source paragraph one.", normalize("Published source paragraph one."));
    auto proj = paragraphProjection(result.records[0].payload);
    assert(proj.paragraphs.length == 3, to!string(proj));
    const ref r = result.records[0];
    assert(r.kind == AlternateRepresentationKind.republishControl && r.sourceArticleRoot == size_t.max);
    assert(r.relation == AlternateRelation.partialParagraphText && r.comparedRoot == owner);
    assert(r.paragraphSpans.length == 3 && r.paragraphSpans[0].witnessNode != size_t.max &&
        r.paragraphSpans[1].witnessNode != size_t.max && r.paragraphSpans[2].witnessNode == size_t.max);
    assert(r.payload[r.paragraphSpans[2].begin .. r.paragraphSpans[2].end].canFind("Unique correction"));
    assert(r.payload.canFind("<script>opaque string</script>") && r.projectionIncomplete);
    assert(r.uncorroboratedRanges.length == 1 &&
        r.payload[r.uncorroboratedRanges[0].begin .. r.uncorroboratedRanges[0].end] ==
            "<p>Unique correction retained.</p><script>opaque string</script>");
    assert(parsed.tree.nodes[r.paragraphSpans[0].witnessNode].name == "p");
    auto wire = encodeAlternateRepresentationEvidence(result);
    auto decoded = parseJSON(wire);
    assert(decoded["representations"].array[0]["payload"].str == r.payload);
    assert(wire == encodeAlternateRepresentationEvidence(result));
    auto publicResult = collectAlternateRepresentations(parsed.tree,[owner]);
    assert(wire == encodeAlternateRepresentationEvidence(publicResult));
}

unittest {
    import effects.html_tree : parseHtml;
    auto check(string article, string payload, AlternateRelation want) {
        auto p = parseHtml(cast(const(ubyte)[])("<article>" ~ article ~ "</article><div class='republish'>" ~
            "<textarea>" ~ payload ~ "</textarea></div>"));
        assert(p.isParsed);
        auto a = analyzeSemanticHtml(p.tree);
        size_t[] roots;
        foreach (i, ref const n; p.tree.nodes)
            if (n.name == "article") roots ~= i;
        auto r = collectAlternateRepresentationsTrusted(p.tree,a,roots);
        assert(r.records.length == 1 && r.records[0].relation == want);
        return r;
    }
    enum sample = "&lt;p&gt;Matching source one.&lt;/p&gt;&lt;p&gt;Matching source two.&lt;/p&gt;";
    enum two = "<p>Matching source one.</p><p>Matching source two.</p>";
    auto equal = check(two,sample,AlternateRelation.exactParagraphText);
    assert(equal.records[0].paragraphSpans.length == 2 && !equal.records[0].uncorroboratedRanges.length);
    check("<aside>" ~ two ~ "</aside>",sample,AlternateRelation.unresolved);
    check("<p><span hidden>Matching source one.</span></p><p><span aria-hidden=true>Matching source two.</span></p>",
        sample,AlternateRelation.unresolved);
    check("<form>" ~ two ~ "</form>",sample,AlternateRelation.unresolved);
    check("<div class='commentlist'>" ~ two ~ "</div>",sample,AlternateRelation.unresolved);
    check(two ~ "<article>" ~ two ~ "</article>",sample,AlternateRelation.unresolved);
    check(two,"&lt;div hidden&gt;" ~ sample ~ "&lt;/div&gt;",AlternateRelation.unresolved);
    check(two,"&lt;script&gt;" ~ sample ~ "&lt;/script&gt;",AlternateRelation.unresolved);
    check(two,sample ~ "Unparsed residual text",AlternateRelation.partialParagraphText);
}

unittest {
    import effects.html_tree : parseHtml;
    enum body = "{\"@context\":\"https://schema.org\",\"@type\":\"NewsArticle\",\"articleBody\":\"Visible paragraph.\"}";
    string article = "<article><p>Visible paragraph.</p></article>";
    auto check(string structured, string suffix = "", bool hidden = false) {
        auto p = parseHtml(cast(const(ubyte)[])("<html><head><script type='application/ld+json'" ~
            (hidden ? " hidden" : "") ~ ">" ~ structured ~ "</script></head><body>" ~ article ~ suffix ~ "</body></html>"));
        assert(p.isParsed);
        auto a = analyzeSemanticHtml(p.tree);
        size_t root;
        foreach (i, ref const n; p.tree.nodes) if (n.name == "article") root = i;
        return collectAlternateRepresentationsTrusted(p.tree,a,[root]);
    }
    auto r = check(body);
    assert(r.records.length == 1 && r.records[0].kind == AlternateRepresentationKind.structuredNewsBody);
    assert(r.records[0].relation == AlternateRelation.exactParagraphText);
    assert(check("{\"@graph\":[" ~ body ~ "]}").records.length == 1);
    assert(check("{\"@type\":\"Comment\",\"@graph\":[" ~ body ~ "]}").records.length == 0);
    assert(check("{\"@type\":[\"NewsArticle\",\"Product\"],\"articleBody\":\"Foreign\"}").records.length == 0);
    assert(check("{\"@type\":\"NewsArticle\",\"@type\":\"Comment\",\"articleBody\":\"Conflict\"}").records.length == 0);
    assert(check("{\"@type\":\"Comment\",\"\\u0040type\":\"NewsArticle\",\"articleBody\":\"Conflict\"}").records.length == 0);
    assert(check(body,"",true).records.length == 0);
    assert(check("{\"@type\":\"NewsArticle\",\"articleBody\":\"No context\"}").records.length == 0);
    assert(check("{\"@context\":\"https://foreign.invalid/\",\"@type\":\"NewsArticle\",\"articleBody\":\"Foreign meaning\"}").records.length == 0);
    assert(check("{\"@context\":{\"NewsArticle\":\"https://foreign.invalid/Comment\"},\"@type\":\"NewsArticle\",\"articleBody\":\"Remapped type\"}").records.length == 0);
    assert(check("{\"@context\":[\"https://schema.org\",{\"articleBody\":\"https://foreign.invalid/description\"}],\"@type\":\"NewsArticle\",\"articleBody\":\"Remapped property\"}").records.length == 0);
    assert(check("{\"@type\":\"https://schema.org/NewsArticle\",\"https://schema.org/articleBody\":\"Explicit expanded value\"}").records.length == 1);
    assert(check("{\"@context\":\"https://schema.org\",\"@graph\":[{\"@type\":\"NewsArticle\",\"articleBody\":\"Inherited context\"}]}").records.length == 1);
    foreach (tag; ["html","body"]) {
        auto p = parseHtml(cast(const(ubyte)[])("<" ~ tag ~ " itemscope itemtype='https://schema.org/Product'><textarea class='republish'>&lt;p&gt;Foreign typed scope&lt;/p&gt;</textarea></" ~ tag ~ ">"));
        assert(p.isParsed && collectAlternateRepresentations(p.tree,cast(size_t[])[]).records.length == 0);
    }
    assert(check("{}","<div class='messageList'><textarea class='republish'>&lt;p&gt;Foreign thread&lt;/p&gt;</textarea></div>").records.length == 0);
    assert(check("{}","<div itemscope itemtype='https://schema.org/Product'><script type='application/ld+json'>" ~
        body ~ "</script></div>").records.length == 0);
    assert(check("{}","<div class='comments'><textarea class='republish'>&lt;p&gt;reader&lt;/p&gt;</textarea></div>").records.length == 0);
    assert(check("{}","<textarea class='not-republish'>&lt;p&gt;ordinary editor&lt;/p&gt;</textarea>").records.length == 0);
    assert(check("{}","<pre><textarea class='republish'>&lt;p&gt;example code&lt;/p&gt;</textarea></pre>").records.length == 0);
}

unittest {
    import effects.html_tree : parseHtml;
    import std.array : replicate;
    string value = "x".replicate(maxAlternatePayloadBytes+1);
    auto p = parseHtml(cast(const(ubyte)[])("<textarea class='republish'>&lt;p&gt;" ~ value ~ "&lt;/p&gt;</textarea>"),"UTF-8", "", 1024*1024);
    assert(p.isParsed);
    auto a = analyzeSemanticHtml(p.tree);
    auto result = collectAlternateRepresentationsTrusted(p.tree,a,cast(size_t[])[]);
    assert(result.valid && result.limitExceeded && !result.records.length && !encodeAlternateRepresentationEvidence(result).length);
}

unittest {
    import effects.html_tree : parseHtml;
    enum para = "<p>Owned article first paragraph.</p><p>Owned article second paragraph.</p>";
    enum serialized = "&lt;p&gt;Owned article first paragraph.&lt;/p&gt;&lt;p&gt;Owned article second paragraph.&lt;/p&gt;&lt;p&gt;Unique attribution.&lt;/p&gt;";
    enum ns = "wp-block-example-republish-link";
    auto run(string prefix, string suffix, string modalClass = ns ~ "__modal", bool readOnly = true) {
        auto html = prefix ~ "<div class='" ~ ns ~ "'><div class='" ~ modalClass ~
            "' role='dialog' aria-hidden='true'><label><textarea" ~ (readOnly ? " readonly" : "") ~ ">" ~ serialized ~
            "</textarea></label></div></div>" ~ suffix;
        auto p = parseHtml(cast(const(ubyte)[])html);
        assert(p.isParsed);
        auto a = analyzeSemanticHtml(p.tree);
        size_t[] roots;
        foreach (i, ref const n; p.tree.nodes) if (n.name == "article") roots ~= i;
        return collectAlternateRepresentationsTrusted(p.tree,a,roots);
    }
    auto r = run("<article>" ~ para,"</article>");
    assert(r.records.length == 1 && r.records[0].presentationHidden && r.records[0].protectedRoutingEligible &&
        r.records[0].relation == AlternateRelation.partialParagraphText && r.records[0].sourceArticleRoot != size_t.max);
    assert(r.records[0].paragraphSpans[$-1].witnessNode == size_t.max);
    assert(run(para,"").records.length == 0);
    assert(run("<article>" ~ para ~ "<section class='comments'>","</section></article>").records.length == 0);
    assert(run("<article>" ~ para ~ "<div hidden>","</div></article>").records.length == 0);
    assert(run("<article>" ~ para,"</article>","other-modal").records.length == 0);
    assert(run("<article>" ~ para,"</article>",ns ~ "__modal",false).records.length == 0);
}

unittest {
    import effects.html_tree : parseHtml;
    auto p = parseHtml(cast(const(ubyte)[]) "<article><p>first</p></article>");
    assert(p.isParsed);
    auto a = analyzeSemanticHtml(p.tree);
    assert(compatibleFacts(p.tree,a));
    a.nodes[0].subtreeEnd = 0;
    assert(!collectAlternateRepresentationsTrusted(p.tree,a,cast(size_t[])[]).valid);
}

unittest {
    import effects.html_tree : parseHtml;
    // Republish widget contract: explicit same-post association survives
    // presentation outside the article and a separate plain-text tab.
    enum article = "<article id='post-42'><p>Source paragraph one.</p><p>Source paragraph two.</p></article>";
    enum controls =
        "<div id='republication-tracker-tool-modal' style='display:none' role='dialog' aria-modal='true' aria-labelledby='republish-modal-label' data-postid='42'>" ~
        "<div id='republication-tracker-tool-modal-content' style='display:none'>" ~
        "<h2 id='republish-modal-label'>Republish this article</h2>" ~
        "<textarea id='republication-tracker-tool-shareable-content' readonly>&lt;p&gt;Source paragraph one.&lt;/p&gt;&lt;p&gt;Source paragraph two.&lt;/p&gt;&lt;p&gt;Editorial correction.&lt;/p&gt;</textarea>" ~
        "<textarea id='republication-tracker-tool-plain-text-content' readonly>Source paragraph one.\nSource paragraph two.\nEditorial correction.</textarea>" ~
        "<textarea id='republication-tracker-tool-tracking-snippet' readonly>&lt;script&gt;tracking data&lt;/script&gt;</textarea>" ~
        "</div></div>";
    auto run(string html, bool generalize = true) {
        auto p = parseHtml(cast(const(ubyte)[])html);
        assert(p.isParsed);
        size_t[] roots;
        foreach (i, ref const n; p.tree.nodes)
            if (n.name == "article") roots ~= i;
        return collectAlternateRepresentations(p.tree,roots,generalize);
    }
    assert(run("<main><header>" ~ controls ~ "</header>" ~ article ~ "</main>",false).records.length == 0);
    auto r = run("<main><header>" ~ controls ~ "</header>" ~ article ~ "</main>");
    assert(r.valid && !r.limitExceeded && r.records.length == 2);
    assert(r.records[0].sourceArticleRoot != size_t.max && r.records[1].sourceArticleRoot == r.records[0].sourceArticleRoot);
    assert(r.records[0].declaredPostIdentifier && r.records[1].declaredPostIdentifier && r.records[1].plainTextPayload);
    assert(!r.records[0].protectedRoutingEligible && !r.records[1].protectedRoutingEligible);
    assert(r.records[0].payload == "<p>Source paragraph one.</p><p>Source paragraph two.</p><p>Editorial correction.</p>");
    assert(r.records[1].payload == "Source paragraph one.\nSource paragraph two.\nEditorial correction.");
    assert(r.records[0].relation == AlternateRelation.partialParagraphText && r.records[1].relation == AlternateRelation.partialParagraphText);
    assert(r.records[0].payload[r.records[0].uncorroboratedRanges[$-1].begin .. $] == "<p>Editorial correction.</p>");
    assert(r.records[1].payload[r.records[1].uncorroboratedRanges[$-1].begin .. $] == "\nEditorial correction.");
    assert(run("<main><header>" ~ controls ~ "</header></main>").records.length == 0);
    assert(run("<main>" ~ article ~ article ~ controls ~ "</main>").records.length == 0);
    assert(run("<main>" ~ article ~ "<aside>" ~ controls ~ "</aside></main>").records.length == 0);
    enum sidebar = "<aside role='complementary'><div class='sidebar'>" ~ controls ~ "</div></aside>";
    enum ownedSidebar = "<article id='post-42'><p>Source paragraph one.</p><p>Source paragraph two.</p>" ~ sidebar ~ "</article>";
    auto sidebarRecord = run("<main>" ~ ownedSidebar ~ "</main>");
    assert(sidebarRecord.records.length == 2 && sidebarRecord.records[0].declaredPostIdentifier && !sidebarRecord.records[0].protectedRoutingEligible);
    assert(run("<main>" ~ article ~ sidebar ~ "</main>").records.length == 0);
    import std.array : replace;
    assert(run("<main>" ~ ownedSidebar.replace("role='complementary'","role='navigation'") ~ "</main>").records.length == 0);
    assert(run("<main>" ~ ownedSidebar.replace("role='complementary'","role='complementary' hidden") ~ "</main>").records.length == 0);
    assert(run("<main>" ~ ownedSidebar.replace("class='sidebar'","class='sidebar related'") ~ "</main>").records.length == 0);
    assert(run("<main>" ~ ownedSidebar.replace("class='sidebar'","class='sidebar advertising'") ~ "</main>").records.length == 0);
    assert(run("<main>" ~ ownedSidebar.replace("class='sidebar'","class='sidebar comments'") ~ "</main>").records.length == 0);
    assert(run("<main>" ~ ownedSidebar.replace("class='sidebar'","class='sidebar' itemscope itemtype='https://schema.org/Product'") ~ "</main>").records.length == 0);
    assert(run("<main>" ~ ownedSidebar.replace("role='complementary'",
        "role='complementary' itemprop='relatedLink' itemscope itemtype='https://schema.org/WebPage'") ~ "</main>").records.length == 0);
    assert(run("<main>" ~ ownedSidebar.replace("class='sidebar'",
        "class='sidebar' itemprop='relatedLink' itemscope itemtype='https://schema.org/WebPage'") ~ "</main>").records.length == 0);
    assert(run("<main>" ~ ownedSidebar.replace("class='sidebar'","class='sidebar' itemprop='comment'") ~ "</main>").records.length == 0);
    assert(run("<main>" ~ ownedSidebar.replace(controls,
        "<div itemscope itemtype='https://schema.org/WebPage' itemprop='relatedLink'>" ~ controls ~ "</div>") ~ "</main>").records.length == 0);
    assert(run("<main>" ~ article ~ controls.replace("id='republication-tracker-tool-modal'",
        "id='republication-tracker-tool-modal' itemscope itemtype='https://schema.org/WebPage'") ~ "</main>").records.length == 0);
    assert(run("<main>" ~ article ~ controls.replace("id='republish-modal-label'",
        "id='republish-modal-label' itemprop='relatedLink'") ~ "</main>").records.length == 0);

    assert(run("<main>" ~ ownedSidebar.replace(sidebar,"<aside role='complementary'>" ~ sidebar ~ "</aside>") ~ "</main>").records.length == 0);
    assert(run("<main>" ~ ownedSidebar.replace("data-postid='42'","data-postid='43'") ~ "<article id='post-43'></article></main>").records.length == 0);

    assert(run("<main>" ~ article ~ "<div class='comments'>" ~ controls ~ "</div></main>").records.length == 0);
    assert(run("<main>" ~ article ~ "<div hidden>" ~ controls ~ "</div></main>").records.length == 0);
    assert(run("<main>" ~ article ~ "</main><header>" ~ controls ~ "</header>").records.length == 0);
    assert(run("<main>" ~ article ~ controls.replace("data-postid='42'","data-postid='43'") ~ "</main>").records.length == 0);
    assert(run("<main>" ~ article ~ controls.replace(" readonly>",">") ~ "</main>").records.length == 0);
    assert(run("<main>" ~ article ~ controls ~ "<i id='republish-modal-label'></i></main>").records.length == 0);
    assert(run("<main>" ~ article ~ controls ~ "<i id='republication-tracker-tool-shareable-content'></i></main>").records.length == 0);
    assert(run("<main>" ~ article.replace("<article ","<article hidden ") ~ controls ~ "</main>").records.length == 0);
    assert(run("<main>" ~ article ~ "<article id='post-7'>" ~ controls ~ "</article></main>").records.length == 0);
    assert(run("<main>" ~ article ~ "<div itemscope itemtype='https://schema.org/Product'>" ~ controls ~ "</div></main>").records.length == 0);
    assert(run("<main>" ~ article ~ controls.replace("aria-modal='true'","aria-modal='false'") ~ "</main>").records.length == 0);
    assert(run("<main>" ~ article ~ controls.replace("aria-labelledby='republish-modal-label'","aria-labelledby='another-label'") ~ "</main>").records.length == 0);
    assert(run("<main>" ~ article ~ "<dialog open>" ~ controls ~ "</dialog></main>").records.length == 0);
    assert(run("<main>" ~ article ~ "<div role='region alertdialog'>" ~ controls ~ "</div></main>").records.length == 0);
    assert(run("<main><dialog>" ~ article ~ "</dialog>" ~ controls ~ "</main>").records.length == 0);
    assert(run("<main>" ~ article ~ "<div itemprop='articleBody'>" ~ controls ~ "</div></main>").records.length == 0);
    assert(run("<main>" ~ article ~ controls.replace("<h2 id='republish-modal-label'>Republish this article</h2>",
        "<aside><h2 id='republish-modal-label'>Republish this article</h2></aside>") ~ "</main>").records.length == 0);
    assert(run("<main>" ~ article ~ controls.replace("<h2 id='republish-modal-label'>Republish this article</h2>",
        "<div hidden><h2 id='republish-modal-label'>Republish this article</h2></div>") ~ "</main>").records.length == 0);
    assert(run("<main>" ~ article ~ controls.replace("Republish this article","") ~ "</main>").records.length == 0);
    assert(run("<main><div itemprop='articleBody'>" ~ article ~ "</div>" ~ controls ~ "</main>").records.length == 0);
    assert(run("<main><dialog open>" ~ article ~ "</dialog>" ~ controls ~ "</main>").records.length == 0);
    assert(run("<main>" ~ article ~ controls.replace("<h2 id='republish-modal-label'>Republish this article</h2>",
        "<div itemscope itemtype='https://schema.org/Product'><h2 id='republish-modal-label'>Republish this article</h2></div>") ~ "</main>").records.length == 0);
    assert(run("<main>" ~ article ~ controls.replace("Republish this article","<script>Republish this article</script>") ~ "</main>").records.length == 0);
    assert(run("<main>" ~ article ~ controls.replace("Republish this article","&nbsp;") ~ "</main>").records.length == 0);
    assert(run("<main>" ~ article ~ controls.replace("Republish this article","&#8203;&#8207;&#xFEFF;&#x301;") ~ "</main>").records.length == 0);
    assert(run("<main>" ~ article ~ controls.replace("Republish this article","إعادة نشر المقالة") ~ "</main>").records.length == 2);
    assert(run("<main><details>" ~ article ~ "</details>" ~ controls ~ "</main>").records.length == 0);
    assert(run("<main>" ~ article ~ "<details>" ~ controls ~ "</details></main>").records.length == 0);
    auto documentEnvelope = run("<body itemscope itemtype='https://schema.org/Blog'><main>" ~ article ~ controls ~ "</main></body>");
    assert(documentEnvelope.records.length == 2 && documentEnvelope.records[0].relation == AlternateRelation.partialParagraphText);
    assert(run("<body itemscope itemtype='https://schema.org/Blog https://schema.org/Product'><main>" ~ article ~ controls ~ "</main></body>").records.length == 0);
    assert(run("<body itemscope itemtype='https://schema.org/Blog' itemprop='related'><main>" ~ article ~ controls ~ "</main></body>").records.length == 0);
    assert(run("<main><div itemscope itemtype='https://schema.org/Blog'>" ~ article ~ controls ~ "</div></main>").records.length == 0);
    assert(run("<html itemscope itemtype='https://schema.org/Blog'><body itemscope itemtype='https://schema.org/Blog'><main>" ~ article ~ controls ~ "</main></body></html>").records.length == 0);
    assert(run("<main><form>" ~ article ~ "</form>" ~ controls ~ "</main>").records.length == 0);
    assert(run("<main><fieldset>" ~ article ~ "</fieldset>" ~ controls ~ "</main>").records.length == 0);
    assert(run("<main>" ~ article ~ "<fieldset>" ~ controls ~ "</fieldset></main>").records.length == 0);
    assert(run("<main>" ~ article ~ "<noscript>" ~ controls ~ "</noscript></main>").records.length == 0);
    auto onlyLiteral = run("<main>" ~ article ~ controls.replace("Editorial correction.</textarea>","Literal &lt;p&gt;not HTML&lt;/p&gt;.</textarea>") ~ "</main>");
    assert(onlyLiteral.records.length == 2 && onlyLiteral.records[1].payload[$-"Literal <p>not HTML</p>.".length .. $] == "Literal <p>not HTML</p>.");
    assert(onlyLiteral.records[1].paragraphSpans.length == 3 && onlyLiteral.records[1].paragraphSpans[$-1].witnessNode == size_t.max);
    const encoded = parseJSON(encodeAlternateRepresentationEvidence(onlyLiteral));
    assert(encoded["representations"].array[1]["payloadFormat"].str == "plainText" &&
        encoded["representations"].array[1]["sourceOwnerEvidence"].str == "declaredPostIdentifier");
}

unittest {
    import effects.html_tree : parseHtml;
    enum canonical = "https://publisher.example/story";
    enum link = "<link rel='canonical' href='" ~ canonical ~ "'>";
    enum base = `{"@context":"https://schema.org","@type":"Article","url":"` ~ canonical ~ `","articleBody":"One source paragraph.\nCorrection is preserved."}`;
    auto run(string body, string identityLink = link, bool head = true, bool enabled = true, bool widget = false, string scriptAttrs = "") {
        auto script = "<script type='application/ld+json'" ~ scriptAttrs ~ ">" ~ body ~ "</script>";
        auto p = parseHtml(cast(const(ubyte)[])("<html><head>" ~ identityLink ~
            (head ? script : "") ~ "</head><body>" ~ (head ? "" : script) ~
            "<article><p>One source paragraph.</p></article></body></html>"));
        assert(p.isParsed);
        size_t roots;
        foreach (i, ref const n; p.tree.nodes) if (n.name == "article") roots = i;
        return collectAlternateRepresentations(p.tree,[roots],widget,enabled);
    }
    auto r = run(base);
    assert(r.records.length == 1 && r.records[0].sourceArticleRoot == size_t.max);
    assert(r.records[0].sourcePageCanonicalNode != size_t.max && r.records[0].sourceObjectType == "Article" && !r.records[0].protectedRoutingEligible);
    auto wire = parseJSON(encodeAlternateRepresentationEvidence(r));
    assert(wire["representations"].array[0]["sourceOwnerEvidence"].str == "declaredCanonicalPage");
    assert(r.records[0].payload == "One source paragraph.\nCorrection is preserved.");
    assert(run(base,link,true,false).records.length == 0);
    assert(run(base,link,true,false,true).records.length == 0);
    assert(run(base,"").records.length == 0);
    assert(run(base,link ~ link).records.length == 0);
    assert(run(base,link,false).records.length == 0);
    assert(run(base,"<link rel='canonical alternate' href='" ~ canonical ~ "'>").records.length == 0);
    assert(run(base,"<link rel='canonical' itemprop='url' href='" ~ canonical ~ "'>").records.length == 0);
    assert(run(base,link,true,true,false," itemprop='related'").records.length == 0);
    assert(run(`{"@context":"https://schema.org","@type":"WebPage","mainEntity":` ~ base ~ `,"https://schema.org/mainEntity":` ~ base ~ `}`).records.length == 0);
    assert(run(`{"@type":"https://schema.org/Article","https://schema.org/url":"` ~ canonical ~ `","articleBody":"Unmapped conflicting body.","https://schema.org/articleBody":"Expanded body."}`).records.length == 0);

    assert(run(base,"<link rel='canonical' href='javascript:opaque'>").records.length == 0);
    assert(run(base,"<link rel='canonical' href='https://host..example/story'>").records.length == 0);
    import std.array : replace;
    foreach (bad; ["https://publisher.example/story%zz","https://publisher.example/<opaque>"]) {
        assert(run(base.replace(canonical,bad),"<link rel='canonical' href='" ~ bad ~ "'>").records.length == 0);
    }
    enum query = canonical ~ "?name=word%20word&cat=one";
    assert(run(base.replace(canonical,query),"<link rel='canonical' href='" ~ query ~ "'>").records.length == 1);
    assert(run(`{"@type":"https://schema.org/Article","https://schema.org/mainEntityOfPage":{"@type":"https://schema.org/WebPage","@id":"` ~ canonical ~ `","url":"https://other.example/story"},"https://schema.org/articleBody":"Foreign unmapped page."}`).records.length == 0);
    assert(run(`{"@context":"https://schema.org","@type":"Article","@id":"` ~ canonical ~ `#%E2%80%8B","articleBody":"Invisible fragment."}`).records.length == 0);
    foreach (bad; ["%FFfirst","%C0%AFfirst","%ED%A0%80", "%E2%80"]) {
        assert(run(`{"@context":"https://schema.org","@type":"Article","@id":"` ~ canonical ~ "#" ~ bad ~ `","articleBody":"Invalid UTF-8 fragment."}`).records.length == 0);
    }
    assert(run(`{"@context":"https://schema.org","@type":"Article","@id":"` ~ canonical ~ `#​","articleBody":"Invisible fragment."}`).records.length == 0);
    assert(run(`{"@context":"https://schema.org","@type":"Article","@id":"` ~ canonical ~ `#%D9%82%D8%B3%D9%85","articleBody":"Visible localized fragment."}`).records.length == 1);

    assert(run(`{"@context":"https://schema.org","@type":"WebPage","@id":"https://other.example/story","mainEntity":` ~ base ~ `}`).records.length == 0);
    assert(run(`{"@context":"https://schema.org","@type":"WebPage","@id":"` ~ canonical ~ `#page","mainEntity":` ~ base ~ `}`).records.length == 1);
    assert(run(`{"@context":"https://foreign.example","@type":"Article","url":"` ~ canonical ~ `","articleBody":"Foreign context."}`).records.length == 0);

    assert(run(`{"@context":"https://schema.org","@type":"Article","articleBody":"No page identity."}`).records.length == 0);
    assert(run(`{"@context":"https://schema.org","@type":"Article","url":"https://other.example/story","articleBody":"Foreign."}`).records.length == 0);
    assert(run(`{"@context":"https://schema.org","@type":["Article","Product"],"url":"` ~ canonical ~ `","articleBody":"Foreign."}`).records.length == 0);
    assert(run(`{"@context":"https://schema.org","@type":"Article","url":"` ~ canonical ~ `","mainEntityOfPage":"https://other.example/story","articleBody":"Conflict."}`).records.length == 0);
    assert(run(`{"@context":"https://schema.org","@type":"Article","url":"` ~ canonical ~ `","@id":"https://other.example/story#article","articleBody":"Conflict."}`).records.length == 0);
    assert(run(`{"@context":"https://schema.org","@type":"BlogPosting","@id":"` ~ canonical ~ `#post","mainEntityOfPage":{"@type":"WebPage","@id":"` ~ canonical ~ `"},"articleBody":"Blog source."}`).records.length == 1);
    assert(run(`{"@context":"https://schema.org","@type":"Article","mainEntityOfPage":{"@type":"Product","@id":"` ~ canonical ~ `"},"articleBody":"Foreign."}`).records.length == 0);
    assert(run(`{"@context":"https://schema.org","@type":"Article","url":"` ~ canonical ~ `","https://schema.org/url":"` ~ canonical ~ `","articleBody":"Conflicting spelling."}`).records.length == 0);
}

unittest {
    import effects.html_tree : parseHtml;
    // Decoder must decode the serialized HTML data context once only,
    // without interpreting literal markup or modifying retained raw bytes.
    enum article = "<article><p>Science &amp; civic reporting &lt;example&gt;.</p><p>Publisher attribution &#x2014; details.</p></article>";
    enum raw = "<p>Science &amp; civic reporting &lt;example&gt;.</p><p><a href='https://example.test/?id=story'>Publisher&nbsp;attribution &#x2014; details.</a></p><p>Unique correction.</p>";
    string escapeOuter(string text) {
        import std.array : replace;
        return text.replace("&","&amp;").replace("<","&lt;").replace(">","&gt;");
    }
    auto p = parseHtml(cast(const(ubyte)[])(article ~ "<textarea class='republish'>" ~ escapeOuter(raw) ~ "</textarea>"));
    size_t owner;
    foreach (i,ref const n; p.tree.nodes) if (n.name=="article") owner=i;
    auto base=collectAlternateRepresentations(p.tree,[owner]).records[0];
    assert(base.relation == AlternateRelation.unresolved);
    // Candidate exact lexical path must prove both original visible paragraphs,
    // preserve all original raw bytes/range complement, and never infer owner.
    Projection projected = paragraphProjection(raw,true);
    assert(projected.paragraphs.length == 3 && projected.paragraphs[0].text == "Science & civic reporting <example>.");
    auto candidate = collectAlternateRepresentations(p.tree,[owner],false,false,true).records[0];
    assert(candidate.decodedSerializedComparison && candidate.relation == AlternateRelation.partialParagraphText &&
        candidate.payload == raw && candidate.sourceArticleRoot==size_t.max && !candidate.protectedRoutingEligible);
    assert(candidate.paragraphSpans.length==3 && candidate.paragraphSpans[0].witnessNode!=size_t.max &&
        candidate.paragraphSpans[1].witnessNode!=size_t.max && candidate.paragraphSpans[2].witnessNode==size_t.max);
    assert(candidate.uncorroboratedRanges.length==1 &&
        candidate.payload[candidate.uncorroboratedRanges[0].begin .. candidate.uncorroboratedRanges[0].end]=="<p>Unique correction.</p>");
    import std.array : replace;
    foreach (bad; ["aria-hidden='true'","class='opaque'","style='display:none'","onclick='opaque'","href='ok' href='bad'"])
        assert(!paragraphProjection("<p><a " ~ bad ~ ">Visible text.</a></p>",true).paragraphs.length);
    foreach (bad; ["&unknown;","&amp","&#0;","&#xD800;","&#99999999999999999;","&#x80;"])
        assert(!paragraphProjection("<p>Visible " ~ bad ~ " text.</p>",true).paragraphs.length);
    assert(!paragraphProjection("<p><a href='x'><a href='y'>Nested.</a></a></p>",true).paragraphs.length);
    assert(paragraphProjection("<p>فارسی&zwnj;متن &#x2014; العربية&rlm;</p>",true).paragraphs.length==1);
    auto reader=parseHtml(cast(const(ubyte)[])("<article><div itemprop='comment'>" ~ article.replace("<article>","").replace("</article>","") ~
        "</div></article><textarea class='republish'>" ~ escapeOuter(raw) ~ "</textarea>"));
    size_t readerRoot;
    foreach (i,ref const n; reader.tree.nodes) if (n.name=="article") readerRoot=i;
    assert(!collectAlternateRepresentations(reader.tree,[readerRoot],false,false,true).records[0].decodedSerializedComparison);

}

unittest {
    import effects.html_tree : parseHtml;
    import std.array : replace;
    enum p1="Substantial source paragraph one preserves the independent published text and source attribution in the serialized copy control without merging it.";
    enum p2="Substantial source paragraph two preserves another meaningful source observation while the unclassified visible article remains separate.";
    enum raw="<div class='source'> <p>" ~ p1 ~ "</p><p>" ~ p2 ~ p1 ~ "</p><p>Correction remains.</p></div>";
    enum moduleStart="<div class='fl-module fl-module-button fl-node-a1b2c3d4 republish-popup'>";
    enum trigger="<a class='fl-button fl-button-lightbox fl-node-a1b2c3d4' role='button' tabindex='0' aria-haspopup='dialog'></a>";
    enum lightbox="<div class='fl-node-a1b2c3d4 fl-button-lightbox-content mfp-hide'><div class='republish-popup'>";
    auto build(string payload) {
        return moduleStart ~ trigger ~ lightbox ~ "<textarea class='form-control'>" ~
            payload.replace("&","&amp;").replace("<","&lt;").replace(">","&gt;") ~ "</textarea></div></div></div>";
    }
    auto source=build(raw);
    auto parsed=parseHtml(cast(const(ubyte)[])source);
    auto old=collectAlternateRepresentations(parsed.tree,cast(size_t[])[]).records[0];
    assert(old.payload==raw && !old.presentationHidden);
    // New source-protocol relationship, not physical or inferred editorial ownership.
    auto candidate=collectAlternateRepresentations(parsed.tree,cast(size_t[])[],false,false,false,true).records[0];
    assert(candidate.presentationHidden && candidate.sourceArticleRoot==size_t.max && !candidate.protectedRoutingEligible);
    assert(candidate.payload==old.payload && candidate.evidenceRoot==old.evidenceRoot &&
        candidate.sourceControlModuleNode!=size_t.max && candidate.sourceControlTriggerNode!=size_t.max &&
        candidate.sourceControlContainerNode!=size_t.max);
    auto evidence=collectAlternateRepresentations(parsed.tree,cast(size_t[])[],false,false,false,true);
    auto wire=encodeAlternateRepresentationEvidence(evidence);
    assert(parseJSON(wire)["representations"].array[0]["sourceControlEvidence"].str=="declaredUiControl");
    bool hasProof(string text) {
        auto body=parseHtml(cast(const(ubyte)[])text);
        assert(body.isParsed);
        auto result=collectAlternateRepresentations(body.tree,cast(size_t[])[],false,false,false,true);
        foreach (ref const rec; result.records) if (rec.sourceControlModuleNode!=size_t.max) return true;
        return false;
    }
    assert(!hasProof(source.replace("aria-haspopup='dialog'","aria-haspopup='menu'")));
    assert(!hasProof(source.replace("aria-haspopup='dialog'","aria-haspopup='dialog' aria-expanded='true'")));
    assert(!hasProof(source.replace("aria-haspopup='dialog'","aria-haspopup='dialog' href='https://other.example/'")));
    assert(!hasProof(source.replace("aria-haspopup='dialog'","aria-haspopup='dialog' aria-controls='other'")));
    assert(!hasProof(source.replace("aria-haspopup='dialog'","aria-haspopup='dialog' onclick='other()'")));
    assert(!hasProof(source.replace("fl-button fl-button-lightbox","fl-button fl-button-lightbox reply")));
    assert(!hasProof(source.replace("fl-button-lightbox fl-node-a1b2c3d4","fl-button-lightbox fl-node-wrongid1")));
    assert(!hasProof(source.replace(trigger,trigger ~ trigger)));
    assert(!hasProof(source ~ "<div class='fl-node-a1b2c3d4'></div>"));
    assert(!hasProof(source.replace(" mfp-hide","")));
    assert(!hasProof(source.replace(" mfp-hide"," mfp-hide' aria-hidden='false")));
    assert(!hasProof(source.replace("fl-button-lightbox-content mfp-hide","fl-button-lightbox-content mfp-hide' style='display:block")));
    assert(!hasProof(source.replace("class='form-control'","class='form-control' name='editor'")));
    assert(!hasProof("<article>" ~ source ~ "</article>"));
    assert(!hasProof("<div class='comments'>" ~ source ~ "</div>"));
    assert(!hasProof("<div itemprop='comment'>" ~ source ~ "</div>"));
    assert(!hasProof(source.replace("aria-haspopup='dialog'","aria-haspopup='dialog' aria-expanded=''")));
    assert(!hasProof(source.replace("aria-haspopup='dialog'","aria-haspopup='dialog' aria-disabled='unknown'")));

    assert(!hasProof("<div hidden>" ~ source ~ "</div>"));
    assert(!hasProof(source.replace("class='republish-popup'","class='republish-popup' itemscope itemtype='https://schema.org/Product'")));
    assert(!hasProof(source.replace("</textarea>","</textarea><input type='text'>")));
    assert(!hasProof(build("<p>Loading...</p>")));
    assert(!hasProof(build("<script>opaque source text " ~ p1 ~ p2 ~ "</script>")));
    assert(!hasProof(build("<textarea><p>" ~ p1 ~ "</p><p>" ~ p2 ~ p1 ~ "</p></textarea>")));
    assert(!hasProof(build("<xmp><p>" ~ p1 ~ "</p><p>" ~ p2 ~ p1 ~ "</p></xmp>")));
    assert(!hasProof(build("<form><p>" ~ p1 ~ "</p><p>" ~ p2 ~ p1 ~ "</p></form>")));
    foreach (wrapper; ["<div hidden>", "<div style='display:none'>", "<div itemscope itemtype='https://schema.org/Comment'>"])
        assert(!hasProof(build(wrapper ~ "<p>" ~ p1 ~ "</p><p>" ~ p2 ~ p1 ~ "</p></div>")));
    assert(!hasProof(build("<p hidden>" ~ p1 ~ "</p><p hidden>" ~ p2 ~ p1 ~ "</p>")));
    foreach (wrapper; ["<div class='hidd&#101;n'>", "<div class='com&#109;ents'>"])
        assert(!hasProof(build(wrapper ~ "<p>" ~ p1 ~ "</p><p>" ~ p2 ~ p1 ~ "</p></div>")));
    assert(!hasProof(build("<details><p>" ~ p1 ~ "</p><p>" ~ p2 ~ p1 ~ "</p></details>")));
    assert(!hasProof(build("<canvas><p>" ~ p1 ~ "</p><p>" ~ p2 ~ p1 ~ "</p></canvas>")));
    foreach (entity; ["&nbsp;","&#32;","&unknown;","&#000000000000000000000000000065;","&#8203;"]) {
        string repeated;
        foreach (i; 0 .. 30) repeated ~= entity;
        assert(!hasProof(build("<p>"~repeated~"</p><p>"~repeated~"</p>")));
    }
    foreach (outer; ["svg","math","foreign-wrapper","blockquote"])
        assert(!hasProof(build("<"~outer~"><p>"~p1~"</p><p>"~p2~p1~"</p></"~outer~">")));
    assert(!hasProof(build("<p><svg>" ~ p1 ~ "</svg></p><p><math>" ~ p2 ~ p1 ~ "</math></p>")));


    assert(!hasProof(source.replace("</textarea>","</textarea><div contenteditable='true'>Editor</div>")));
    assert(!hasProof(source.replace("</textarea>","</textarea><button type='submit'>Submit</button>")));
    assert(!hasProof(source.replace("class='form-control'","class='form-control' aria-disabled='true'")));
    assert(hasProof(build("<div class='source' style='direction: rtl;'><p>" ~ p1 ~ "</p><p>" ~ p2 ~ p1 ~ "</p></div>")));



}

unittest {
    import effects.html_tree : parseHtml;
    import std.array : replace;
    enum article = "<article id='post-42'><p>Source paragraph one.</p><p>Source paragraph two.</p>" ~
        "<h3>Independent heading text.</h3><figure><img src='example.png'><figcaption>Independent caption text.</figcaption></figure></article>";
    enum controls =
        "<div id='republication-tracker-tool-modal' style='display:none' role='dialog' aria-modal='true' aria-labelledby='republish-modal-label' data-postid='42'>" ~
        "<div id='republication-tracker-tool-modal-content' style='display:none'>" ~
        "<h2 id='republish-modal-label'>Republish this article</h2>" ~
        "<textarea id='republication-tracker-tool-shareable-content' readonly>&lt;p&gt;Source paragraph one.&lt;/p&gt;&lt;p&gt;Source paragraph two.&lt;/p&gt;&lt;p&gt;Independent heading text.&lt;/p&gt;&lt;p&gt;Independent caption text.&lt;/p&gt;</textarea>" ~
        "</div></div>";
    auto run(string owner, bool enabled=true, string alternate=controls) {
        auto p=parseHtml(cast(const(ubyte)[])("<main>"~owner~alternate~"</main>"));
        size_t[] roots;
        foreach (i,ref const n;p.tree.nodes) if (n.name=="article") roots~=i;
        auto r=collectAlternateRepresentations(p.tree,roots,true,false,true,false,enabled);
        assert(r.records.length==1);
        return r.records[0];
    }
    auto base=run(article,false), candidate=run(article);
    assert(base.typedTextSpans.length==0 && candidate.typedTextSpans.length==2);
    assert(candidate.typedTextSpans[0].sourceBlockKind=="h3" && candidate.typedTextSpans[1].sourceBlockKind=="figcaption");
    assert(candidate.payload==base.payload && candidate.paragraphSpans==base.paragraphSpans &&
        candidate.uncorroboratedRanges==base.uncorroboratedRanges && candidate.relation==base.relation &&
        candidate.sourceArticleRoot==base.sourceArticleRoot && !candidate.protectedRoutingEligible);
    foreach (bad; ["<h3 hidden>","<h3 role='navigation'>","<h3 itemprop='comment'>"])
        assert(run(article.replace("<h3>",bad)).typedTextSpans.length==1);
    assert(run(article.replace("<h3>Independent heading text.</h3>",
        "<h3>Independent heading text.</h3><h2>Independent heading text.</h2>")).typedTextSpans.length==1);
    assert(run(article.replace("<figcaption>","<figcaption hidden>")).typedTextSpans.length==1);
    assert(run(article.replace("<figure>","<div>").replace("</figure>","</div>")).typedTextSpans.length==1);
    assert(run(article.replace("<h3>","<span>").replace("</h3>","</span>")).typedTextSpans.length==1);
    assert(run(article.replace("<h3>","<div itemprop='relatedLink'><h3>").replace("</h3>","</h3></div>")).typedTextSpans.length==1);
    assert(run(article.replace("<h3>","<canvas><h3>").replace("</h3>","</h3></canvas>")).typedTextSpans.length==1);
    assert(run(article.replace("<h3>","<h3 class='hidden'>")).typedTextSpans.length==1);
    assert(run(article.replace("<h3>","<div class='screen-reader-text'><h3>").replace("</h3>","</h3></div>")).typedTextSpans.length==1);
    assert(run(article.replace("id='post-42'","id='post-42' class='hidden'")).typedTextSpans.length==0);
    assert(run("<div class='hidden'>"~article~"</div>").typedTextSpans.length==0);
    assert(run("<canvas>"~article~"</canvas>").typedTextSpans.length==0);
    auto typedPayload=controls.replace("&lt;p&gt;Independent heading text.&lt;/p&gt;",
        "&lt;h3&gt;Independent heading text.&lt;/h3&gt;").replace("&lt;p&gt;Independent caption text.&lt;/p&gt;",
        "&lt;figure&gt;&lt;figcaption&gt;Independent caption text.&lt;/figcaption&gt;&lt;/figure&gt;");
    auto sameTyped=run(article,true,typedPayload);
    assert(sameTyped.typedTextSpans.length==2 && sameTyped.typedTextSpans[0].payloadBlockKind=="h3" &&
        sameTyped.typedTextSpans[1].payloadBlockKind=="figcaption");
    assert(run(article,true,typedPayload.replace("&lt;h3&gt;","&lt;h2&gt;").replace("&lt;/h3&gt;","&lt;/h2&gt;")).typedTextSpans.length==1);
    assert(run(article,true,typedPayload.replace("&lt;h3&gt;","&lt;h3 hidden&gt;")).typedTextSpans.length==1);
    assert(run(article,true,typedPayload.replace("&lt;/figure&gt;","")).typedTextSpans.length==0);
}
