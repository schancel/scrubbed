/// Experimental, explicit-only HTML fanout. The compatibility selectors and
/// default CLI extraction retain their existing one-to-one semantics.
module effects.html_semantic_split_stage;

import content.pieces : Content, ContentPiece;
import domain.document : OutputName;
import domain.document_metadata : maxStructuredSectionPayloadBytes, maxStructuredSectionsAggregatePayloadBytes;
import effects.html_discussion_graph : buildDiscussionGraphFromFacts, encodeDiscussionGraphV1, discussionGraphSectionV1,
    extractGeneralizedDiscussionBlocksFromFacts;
import effects.html_alternate_representations : collectAlternateRepresentationsTrusted, encodeAlternateRepresentationEvidence, alternateRepresentationSectionV1, AlternateRepresentationKind, AlternateEvidenceResult;
import effects.html_owned_regions : selectOwnedEditorialFromFacts, isOwnedEditorialSelectionFromFacts, ownedArticleOwnerFromFacts, repairSelectedTableHeadersFromFacts, expandSelectedDocumentSupportFromFacts;
import effects.html_editorial_clusters : selectFragmentedEditorialClusterFromFacts, selectUnclassifiedEditorialClusterFromFacts,
    selectEquivalentEditorialTieFromFacts, completeSelectedNativeListFromFacts;
import effects.html_nested_article_evidence : DetachedNativeArticleEvidence, detachNativeArticleCardsFromFacts,
    encodeNestedArticleCardsV1, nestedArticleCardsSectionV1;
import effects.html_liveblog_updates : LiveBlogProjectionV1, selectLiveBlogUpdatesFromFacts,
    encodeLiveBlogUpdatesV1, liveBlogUpdatesSectionV1;
import effects.html_main_content : sectioningBlockTag, HtmlMainContentOutputLimit, MainContentStatus, SelectedContentWithSourceNodes;
import effects.html_source_image_reference : SourceLazyImageReference, sourceOwnedLazyImageFromFacts;
import effects.html_ownership_projection : projectRegionEvidenceFromFacts, ProjectionStatus, ownershipRegionSectionV1;
import effects.html_main_content_markdown : extractMainContentMarkdown, extractMainContentMarkdownWithSourceNodes, independentNewsArticleMarkdown;
import effects.html_markdown : renderMarkdown, renderMarkdownFrom, HtmlMarkdownOutputLimit, maxMarkdownBytes, MarkdownRenderOptions;
import effects.html_semantic_blocks : SemanticExtraction, SemanticRegion, SemanticRegionKind, extractSemanticBlocks, extractDiscussionBlocks, extractDiscussionBlocksArchitectureFromFacts, maxSemanticReplyBodyBytes;
import effects.html_semantic_features : analyzeSemanticHtml, SemanticAnalysis, SemanticNodeFlag;
import effects.html_document_analysis : withParsedHtmlDocument;
import effects.html_metadata_annotate_stage : annotateHtmlMetadataFromTree;
import effects.html_metadata : extractHtmlMetadata, MetadataField, maxMetadataValueBytes,
    explicitOwnedArticleModificationDate;
import effects.html_tree_walk : endOf, hiddenTag;
import effects.html_tree : HtmlFailure, HtmlNode, HtmlNodeKind, HtmlTree, HtmlFailureReason, checkedHtmlByteLimit, defaultExtractHtmlBytes, parseHtml, withParsedHtml;
import stages.contract : PassMode, ResourceDeclaration, StageDecision, StageDeclaration, StageDocument;
import stages.registry : ConfiguredStageTransform, FilterPlacement, HtmlOutputShape,
    OptionDeclaration, OptionType, SideOutputCapability, StageCardinality, StageConfiguration,
    StageOptions, StageRegistration, registerStage;
import std.conv : to;
import std.exception : enforce;
import std.array : appender;
import std.utf : validate, UTFException;

enum semanticSplitStageKeyV1 = "html-semantic-split";
enum discussionSplitStageKeyV1 = "html-discussion-split";
enum ownershipSplitStageKeyV1 = "html-ownership-split";
enum semanticSplitSectionV1 = "semantic-document:v1";
enum semanticSplitKindV1 = "semantic-document-kind";
enum size_t maxSemanticChildrenV1 = 16;
enum size_t maxSemanticRepliesV1 = 512;
enum size_t maxSemanticAggregateBytesV1 = maxMarkdownBytes;

private class SemanticSplitConfiguration : StageConfiguration {
    string charset;
    size_t byteLimit;
    bool retainDiscussion;
    bool discussionOnly;
    MarkdownRenderOptions renderOptions;
    this(string charset, size_t byteLimit, bool retainDiscussion, bool discussionOnly = false,
            MarkdownRenderOptions renderOptions = MarkdownRenderOptions.init) immutable {
        this.charset = charset;
        this.byteLimit = byteLimit;
        this.retainDiscussion = retainDiscussion;
        this.discussionOnly = discussionOnly;
        this.renderOptions = renderOptions;
    }
}

private class OwnershipSplitConfiguration : StageConfiguration {
    string charset;
    size_t byteLimit;
    MarkdownRenderOptions renderOptions;
    bool annotateSourceMetadata;
    bool sourceUrlFromRecordKey;
    bool includeSourceIdentity;
    bool includeRegionEvidence;
    bool includeDiscussionGraph;
    bool includeAlternates;
    bool ownedEditorial;
    bool generalizeAlternates;
    bool generalizeStructuredAlternates;
    bool generalizeDiscussion;
    bool repairSourceTableHeaders;
    bool recoverFragmentedEditorial;
    bool recoverUnclassifiedEditorial;
    bool includeDocumentSupport;
    bool includePrimaryColumnSupport;
    bool includeScopedHeaderRowSupport;
    bool recoverSourceLazyImages;
    bool reconcileSourceEvidence;
    bool corroborateMarkupEntities;
    bool generalizeUiControls;
    bool additionalDiscussionProtocols;
    bool carryUnassignedDiscussionContext;
    bool reconcileOwnedMetadata;
    bool recoverEquivalentEditorialTies;
    bool recoverCompleteNativeList;
    bool recoverNestedArticleCards;
    bool recoverLiveBlogUpdates;
    this(string charset, size_t byteLimit, MarkdownRenderOptions renderOptions,
            bool annotateSourceMetadata, bool sourceUrlFromRecordKey,
            bool includeSourceIdentity, bool includeRegionEvidence, bool includeDiscussionGraph, bool includeAlternates, bool ownedEditorial, bool generalizeAlternates, bool generalizeStructuredAlternates, bool generalizeDiscussion, bool repairSourceTableHeaders,
            bool recoverFragmentedEditorial, bool recoverUnclassifiedEditorial,
            bool includeDocumentSupport, bool includePrimaryColumnSupport, bool reconcileSourceEvidence,
            bool corroborateMarkupEntities, bool generalizeUiControls, bool additionalDiscussionProtocols, bool reconcileOwnedMetadata, bool includeScopedHeaderRowSupport,
            bool recoverEquivalentEditorialTies, bool recoverCompleteNativeList, bool recoverSourceLazyImages,
            bool carryUnassignedDiscussionContext = false, bool recoverNestedArticleCards = false,
            bool recoverLiveBlogUpdates = false) immutable {
        this.charset = charset;
        this.byteLimit = byteLimit;
        this.renderOptions = renderOptions;
        this.annotateSourceMetadata = annotateSourceMetadata;
        this.sourceUrlFromRecordKey = sourceUrlFromRecordKey;
        this.includeSourceIdentity = includeSourceIdentity;
        this.includeRegionEvidence = includeRegionEvidence;
        this.includeDiscussionGraph = includeDiscussionGraph;
        this.includeAlternates = includeAlternates;
        this.ownedEditorial = ownedEditorial;
        this.generalizeAlternates = generalizeAlternates;
        this.generalizeStructuredAlternates = generalizeStructuredAlternates;
        this.generalizeDiscussion = generalizeDiscussion;
        this.repairSourceTableHeaders = repairSourceTableHeaders;
        this.recoverFragmentedEditorial = recoverFragmentedEditorial;
        this.recoverUnclassifiedEditorial = recoverUnclassifiedEditorial;
        this.includeDocumentSupport = includeDocumentSupport;
        this.includePrimaryColumnSupport = includePrimaryColumnSupport;
        this.includeScopedHeaderRowSupport = includeScopedHeaderRowSupport;
        this.recoverSourceLazyImages = recoverSourceLazyImages;
        this.reconcileSourceEvidence = reconcileSourceEvidence;
        this.corroborateMarkupEntities = corroborateMarkupEntities;
        this.generalizeUiControls = generalizeUiControls;
        this.additionalDiscussionProtocols = additionalDiscussionProtocols;
        this.carryUnassignedDiscussionContext = carryUnassignedDiscussionContext;
        this.reconcileOwnedMetadata = reconcileOwnedMetadata;
        this.recoverEquivalentEditorialTies = recoverEquivalentEditorialTies;
        this.recoverCompleteNativeList = recoverCompleteNativeList;
        this.recoverNestedArticleCards = recoverNestedArticleCards;
        this.recoverLiveBlogUpdates = recoverLiveBlogUpdates;
    }
}

// Canonical, fixed-field-order JSON. Preserve UTF-8 bytes and escape only
// syntax/control characters; never interpolate unescaped source evidence.
private string jsonString(string value) pure {
    if (!value.length) return "null";
    validate(value);
    auto outBytes = appender!string;
    outBytes.put('"');
    immutable hex = "0123456789abcdef";
    foreach (ubyte b; cast(const(ubyte)[]) value) {
        if (b == '"' || b == '\\') {
            outBytes.put('\\');
            outBytes.put(cast(char)b);
        } else if (b < 0x20) {
            outBytes.put("\\u00");
            outBytes.put(hex[b >> 4]);
            outBytes.put(hex[b & 15]);
        } else outBytes.put(cast(char)b);
    }
    outBytes.put('"');
    return outBytes.data;
}

private string metadataAttribute(const ref HtmlNode node, string key) pure {
    foreach (ref const attribute; node.attributes)
        if (attribute.name == key) return attribute.value;
    return null;
}

/// Inherited publisher metadata is not independently authored child
/// metadata. The local evidence path only accepts explicit fields in an
/// owned retained tree; never use a time or byline inside substantive prose
/// or a foreign nested structured item as the article's metadata.
private bool localMetadataContext(const ref HtmlTree tree, size_t node, string rule) pure {
    if (node >= tree.nodes.length) return false;
    for (size_t p = node; p != size_t.max; p = tree.nodes[p].parentIndex) {
        const ref current = tree.nodes[p];
        if (current.name == "p" || current.name == "blockquote" || current.name == "q" ||
            current.name == "li" || current.name == "figcaption" || current.name == "aside" ||
            current.name == "td" || current.name == "th" || current.name == "nav") return false;
        if (p != 0) {
            if (current.name == "article") return false;
            bool scopePresent;
            foreach (ref const attribute; current.attributes)
                if (attribute.name == "itemscope") scopePresent = true;
            if (scopePresent && !(rule == "microdata:author-name" &&
                    metadataAttribute(current, "itemprop") == "author")) return false;
        }
    }
    return true;
}

private string localEvidenceValue(const ref SemanticRegion region, string value,
        string rule, size_t node) pure {
    if (!value.length || value.length > maxMetadataValueBytes ||
        node >= region.sourceNodes.length || !localMetadataContext(region.tree, node, rule))
        return "null";
    return `{"value":` ~ jsonString(value) ~ `,"rule":` ~ jsonString(rule) ~
        `,"sourceNode":` ~ region.sourceNodes[node].to!string ~ "}";
}

private string selectedLocalEvidence(const ref SemanticRegion region,
        const ref MetadataField field) pure {
    if (field.status != "selected" || field.conflict || field.invalidEvidence || field.overflow)
        return "null";
    return localEvidenceValue(region, field.value, field.rule, field.node);
}

/// A single visible, source-owned h1 is literal evidence of a headline,
/// not a rewritten/inferred title. If the existing metadata extractor had
/// competing/invalid title evidence, do not silently replace that conflict.
private string visibleHeadlineEvidence(const ref SemanticRegion region) pure {
    import std.string : strip;
    size_t heading = size_t.max;
    foreach (i, ref const node; region.tree.nodes)
        if (node.name == "h1" && localMetadataContext(region.tree, i, "visible:h1")) {
            if (heading != size_t.max) return "null";
            heading = i;
        }
    if (heading == size_t.max) return "null";
    auto bytes = appender!string;
    foreach (ref const node; region.tree.nodes[heading + 1 .. endOf(region.tree, heading)]) {
        if (node.kind != HtmlNodeKind.text) continue;
        if (node.text.length > maxMetadataValueBytes - bytes.data.length) return "null";
        bytes.put(node.text);
    }
    return localEvidenceValue(region, bytes.data.strip, "visible:h1", heading);
}

/// DateModified is explicit machine data under the owned typed article;
/// no free-text event date, local timestamp, or foreign/prose scope qualifies.
private string localModificationEvidence(const ref SemanticRegion region,
        const ref MetadataField existing) pure {
    string value;
    size_t origin = size_t.max;
    foreach (i, ref const node; region.tree.nodes) {
        if (node.name != "time" || metadataAttribute(node, "itemprop") != "dateModified" ||
            !localMetadataContext(region.tree, i, "microdata:dateModified")) continue;
        auto candidate = explicitOwnedArticleModificationDate(region.tree, i);
        if (!candidate.length) return "null";
        if (value.length && value != candidate) return "null";
        if (!value.length) { value = candidate; origin = i; }
    }
    if (!value.length) return selectedLocalEvidence(region, existing);
    if (existing.status != "absent" &&
        (existing.status != "selected" || existing.conflict || existing.invalidEvidence ||
            existing.overflow || existing.value != value)) return "null";
    return localEvidenceValue(region, value, "microdata:dateModified", origin);
}

/// Only invoked for pages with multiple corroborated article regions.
/// Keep source metadata unchanged and separately record local evidence,
/// mapped back from the retained tree to original source-tree ordinals.
private string articleEvidenceJson(const ref SemanticRegion region) pure {
    if (region.tree.nodes.length != region.sourceNodes.length) return "null";
    auto metadata = extractHtmlMetadata(region.tree);
    auto title = metadata.title.status == "absent" ? visibleHeadlineEvidence(region) :
        selectedLocalEvidence(region, metadata.title);
    return `{"title":` ~ title ~ `,"author":` ~ selectedLocalEvidence(region, metadata.author) ~
        `,"publishedDate":` ~ selectedLocalEvidence(region, metadata.date) ~
        `,"modifiedDate":` ~ localModificationEvidence(region, metadata.modifiedDate) ~ "}";
}

// Source-node and reply-root mappings are emitted in original preorder.
// Resolve retained evidence to its nearest actual reply root, never a
// sibling or a nested reply. Each walk is bounded by the parser depth cap.
private bool retainedReplySource(const ref SemanticRegion region,
        size_t replyRoot, size_t source) pure {
    import effects.html_tree : maxDepth;
    if (source == size_t.max) return true;
    if (source < replyRoot || region.sourceNodes.length != region.tree.nodes.length) return false;
    size_t lo, hi = region.sourceNodes.length;
    while (lo < hi) {
        size_t mid = lo + (hi - lo) / 2;
        if (region.sourceNodes[mid] < source) lo = mid + 1;
        else hi = mid;
    }
    if (lo >= region.sourceNodes.length || region.sourceNodes[lo] != source) return false;
    size_t node = lo;
    foreach (_; 0 .. maxDepth + 1) {
        size_t origin = region.sourceNodes[node];
        if (origin == replyRoot) return true;
        size_t left, right = region.replies.length;
        while (left < right) {
            size_t mid = left + (right - left) / 2;
            if (region.replies[mid].sourceRoot < origin) left = mid + 1;
            else right = mid;
        }
        if (left < region.replies.length && region.replies[left].sourceRoot == origin)
            return false;
        auto parent = region.tree.nodes[node].parentIndex;
        if (parent == size_t.max || parent >= node) return false;
        node = parent;
    }
    return false;
}

// Reserve room for the small native similarity-signature section used by
// downstream consumers. Evidence modes never silently truncate source data.
private size_t ownershipEvidenceBudget(const ref StageDocument child, size_t aggregate) pure {
    enum size_t reserve = 1024;
    size_t used;
    foreach (ref const section; child.metadata.structuredSections) used += section.payload.length;
    if (used >= maxStructuredSectionsAggregatePayloadBytes || aggregate >= maxSemanticAggregateBytesV1)
        return 0;
    auto metadataAvailable = maxStructuredSectionsAggregatePayloadBytes - used;
    auto aggregateAvailable = maxSemanticAggregateBytesV1 - aggregate;
    auto available = metadataAvailable < aggregateAvailable ? metadataAvailable : aggregateAvailable;
    return available > reserve ? available - reserve : 0;
}

/// No partially accepted child list: validate and own everything before
/// returning the existing split decision. Source metadata is inherited
/// unchanged, not asserted as metadata independently measured on a child.
/// The typed section records the source-root ordinal, not a stable HTML ID.
private StageDecision splitRegions(StageDocument input, SemanticExtraction result,
        bool retainDiscussion, string fallbackMarkdown = null,
        string stageKey = semanticSplitStageKeyV1,
        const MarkdownRenderOptions options = MarkdownRenderOptions.init,
        const(HtmlTree)* source = null, const(SemanticAnalysis)* facts = null,
        bool includeRegionEvidence = false, bool includeDiscussionGraph = false,
        string alternateEvidence = null, bool protectedAlternateReroute = false,
        bool* protectedRetentionFailed = null, bool generalizeDiscussion = false,
        bool additionalDiscussionProtocols = false, bool recoverSourceLazyImages = false,
        bool carryUnassignedDiscussionContext = false, bool* unassignedContextRetentionFailed = null,
        const(DetachedNativeArticleEvidence)* nestedCards = null, bool* nestedCardsRetentionFailed = null,
        const(LiveBlogProjectionV1)* liveBlog = null, bool* liveBlogRetentionFailed = null) pure {
    if (protectedAlternateReroute && protectedRetentionFailed !is null) *protectedRetentionFailed = true;
    if (carryUnassignedDiscussionContext && unassignedContextRetentionFailed !is null)
        *unassignedContextRetentionFailed = false;
    if (nestedCards !is null && nestedCardsRetentionFailed !is null)
        *nestedCardsRetentionFailed = true;
    if (liveBlog !is null && liveBlogRetentionFailed !is null)
        *liveBlogRetentionFailed = true;
    if (result.limitExceeded) return StageDecision.quarantine("semanticSelectorLimit");
    if (result.abstained || !result.regions.length)
        return StageDecision.quarantine("semanticAbstained");
    if (result.regions.length > maxSemanticChildrenV1)
        return StageDecision.quarantine("semanticChildLimit");
    StageDocument[] children;
    size_t aggregate;
    size_t replies;
    size_t previousRoot;
    size_t articleCount;
    bool alternateAttached;
    bool nestedCardsAttached;
    bool liveBlogAttached;
    foreach (ref const region; result.regions)
        if (region.kind == SemanticRegionKind.article) ++articleCount;
    foreach (i, ref region; result.regions) {
        bool renderLegacy = fallbackMarkdown.length && (!region.tree.nodes.length ||
            (stageKey == ownershipSplitStageKeyV1 && region.compatibilityFallback && region.kind == SemanticRegionKind.other));
        if ((i && region.sourceRoot <= previousRoot) || (region.sourceRoot == size_t.max && !renderLegacy))
            return StageDecision.quarantine("semanticInvalidOrder");
        previousRoot = region.sourceRoot;
        const discussion = region.kind == SemanticRegionKind.discussion ||
            region.kind == SemanticRegionKind.forum;
        if (!retainDiscussion && discussion) continue;
        if (region.replies.length > maxSemanticRepliesV1 - replies)
            return StageDecision.quarantine("semanticReplyLimit");
        replies += region.replies.length;
        // The selected tree belongs to the region, but the normalization
        // must not mutate the selector's returned node array or source tree.
        auto tree = region.tree;
        tree.nodes = tree.nodes.dup;
        foreach (ref node; tree.nodes)
            if (sectioningBlockTag(node.name)) node.name = "div";
        string markdown;
        try {
            if (renderLegacy) markdown = fallbackMarkdown;
            else if (region.compatibilityFallback)
                markdown = renderMarkdownFrom(tree, 0, options);
            else markdown = renderMarkdown(tree, options);
        }
        catch (HtmlMarkdownOutputLimit) return StageDecision.quarantine("outputLimit");
        if (!markdown.length)
            return StageDecision.quarantine("semanticEmptyRegion");
        if (markdown.length > maxSemanticAggregateBytesV1 - aggregate)
            return StageDecision.quarantine("semanticAggregateLimit");
        aggregate += markdown.length;

        // Use structured metadata rather than the 512-byte extension slot
        // for thread/reply evidence. Raw author/time values are not logged.
        // Empty strings and absent parents remain unknown, never inferred.
        string kind = region.kind.to!string;
        auto section = appender!string;
        section.put(`{"version":"` ~ semanticSplitSectionV1 ~ `","kind":"` ~ kind ~
            `","sourceRoot":` ~ (region.sourceRoot == size_t.max ? "null" : region.sourceRoot.to!string) ~
            `,"selection":"` ~ ((renderLegacy || region.compatibilityFallback) ? "compatibility-fallback" : "semantic") ~
            `","kindEvidence":"` ~ (region.kind == SemanticRegionKind.other ?
                "unclassified-compatibility" : "structural-inference") ~ '"');
        if (articleCount > 1 && region.kind == SemanticRegionKind.article)
            section.put(`,"articleEvidence":` ~ articleEvidenceJson(region));
        section.put(`,"replies":[`);
        size_t previousReplyRoot;
        foreach (j, ref reply; region.replies) {
            if ((j && reply.sourceRoot <= previousReplyRoot) ||
                reply.sourceRoot == size_t.max || reply.sourceRoot < region.sourceRoot ||
                (reply.parentReply != size_t.max && reply.parentReply >= j))
                return StageDecision.quarantine("semanticInvalidReplyOrder");
            previousReplyRoot = reply.sourceRoot;
            if (!retainedReplySource(region, reply.sourceRoot, reply.bodySource) ||
                !retainedReplySource(region, reply.sourceRoot, reply.authorSource) ||
                !retainedReplySource(region, reply.sourceRoot, reply.timestampSource))
                return StageDecision.quarantine("semanticInvalidReplyEvidence");
            // Reject oversized evidence rather than record a truncated name
            // or silently remove provenance from a successfully emitted child.
            if (reply.author.length > 512 || reply.timestamp.length > 512 ||
                reply.body.length > maxSemanticReplyBodyBytes)
                return StageDecision.quarantine("semanticReplyEvidenceLimit");
            if (j) section.put(',');
            try section.put(`{"sourceRoot":` ~ reply.sourceRoot.to!string ~
                `,"parentReply":` ~ (reply.parentReply == size_t.max ? "null" :
                    reply.parentReply.to!string) ~ `,"author":` ~ jsonString(reply.author) ~
                `,"timestamp":` ~ jsonString(reply.timestamp) ~
                `,"authorSource":` ~ (reply.authorSource == size_t.max ? "null" :
                    reply.authorSource.to!string) ~
                `,"timestampSource":` ~ (reply.timestampSource == size_t.max ? "null" :
                    reply.timestampSource.to!string) ~ `,"bodySource":` ~
                    (reply.bodySource == size_t.max ? "null" : reply.bodySource.to!string) ~
                    `,"body":` ~ jsonString(reply.body) ~ "}");
            catch (UTFException) return StageDecision.quarantine("semanticInvalidReplyEvidence");
            if (section.data.length > maxStructuredSectionPayloadBytes ||
                section.data.length > maxSemanticAggregateBytesV1 - aggregate)
                return StageDecision.quarantine("semanticAggregateLimit");
        }
        section.put("]}");
        string encoded = section.data;
        if (encoded.length > maxStructuredSectionPayloadBytes ||
            encoded.length > maxSemanticAggregateBytesV1 - aggregate)
            return StageDecision.quarantine("semanticAggregateLimit");
        aggregate += encoded.length;
        auto child = input;
        try {
            child.metadata = input.metadata
                .withExtensionField(semanticSplitKindV1, cast(immutable(ubyte)[]) kind,
                    stageKey)
                .withStructuredSection(semanticSplitSectionV1, cast(immutable(ubyte)[]) encoded,
                    stageKey);
            if (includeRegionEvidence) {
                // Evidence abstention is not editorial abstention. Keep the
                // primary bytes and mark unavailable/invalid/bounded evidence
                // explicitly instead of asserting synthetic source ownership.
                string evidence;
                if (source is null || facts is null || !region.sourceNodes.length)
                    evidence = `{"version":"ownership-region:v1","status":"no-source-map"}`;
                else {
                    auto projected = projectRegionEvidenceFromFacts(*source, *facts, region);
                    final switch (projected.status) {
                        case ProjectionStatus.projected: evidence = projected.json; break;
                        case ProjectionStatus.invalidSourceMap: evidence = `{"version":"ownership-region:v1","status":"invalid-source-map"}`; break;
                        case ProjectionStatus.limitExceeded: evidence = `{"version":"ownership-region:v1","status":"limit-exceeded"}`; break;
                    }
                }
                // Change only a render copy, with exact source provenance. A
                // single editorial region and complete metadata budget make
                // recovery atomic; prior selected bytes remain authoritative.
                if (recoverSourceLazyImages && !discussion && !protectedAlternateReroute &&
                    result.regions.length == 1 && source !is null && facts !is null &&
                    region.sourceNodes.length == tree.nodes.length) {
                    // Collect validated bounded witnesses without mutating the
                    // render tree or repeating the legacy Markdown render.
                    SourceLazyImageReference[64] witnessBuf;
                    size_t[64] localBuf;
                    size_t witnessCount;
                    foreach (local, src; region.sourceNodes) {
                        if (tree.nodes[local].name != "img") continue;
                        auto image = sourceOwnedLazyImageFromFacts(*source, *facts, region.sourceRoot, src);
                        if (!image.target.length) continue;
                        if (witnessCount == witnessBuf.length) { witnessCount = 0; break; }
                        witnessBuf[witnessCount] = image;
                        localBuf[witnessCount] = local;
                        ++witnessCount;
                    }
                    if (witnessCount) {
                        auto images = witnessBuf[0 .. witnessCount];
                        // If legacy bytes came from a different normalization,
                        // this experiment cannot safely replace that authority.
                        bool sameRender = true;
                        if (renderLegacy) {
                            try sameRender = renderMarkdownFrom(tree, 0, options) == markdown;
                            catch (HtmlMarkdownOutputLimit) sameRender = false;
                        }
                        if (sameRender) {
                            auto projected = projectRegionEvidenceFromFacts(*source, *facts, region, images);
                            if (projected.status == ProjectionStatus.projected) {
                                foreach (idx; 0 .. witnessCount) {
                                    auto local = localBuf[idx];
                                    auto attrs = tree.nodes[local].attributes.dup;
                                    foreach (ref attr; attrs)
                                        if (attr.name == "src") attr.value = images[idx].target;
                                    tree.nodes[local].attributes = attrs;
                                }
                                string recovered;
                                try {
                                    recovered = region.compatibilityFallback ?
                                        renderMarkdownFrom(tree, 0, options) : renderMarkdown(tree, options);
                                } catch (HtmlMarkdownOutputLimit) {}
                                import std.algorithm.searching : canFind;
                                foreach (ref image; images)
                                    if (!recovered.canFind(image.target)) { recovered = null; break; }
                                const baseAggregate = aggregate - markdown.length;
                                if (recovered.length && recovered.length <= maxSemanticAggregateBytesV1 - baseAggregate) {
                                    auto candidateAggregate = baseAggregate + recovered.length;
                                    auto available = ownershipEvidenceBudget(child, candidateAggregate);
                                    if (projected.json.length <= available &&
                                       alternateEvidence.length <= available - projected.json.length) {
                                        markdown = recovered;
                                        aggregate = candidateAggregate;
                                        evidence = projected.json;
                                    }
                                }
                            }
                        }
                    }
                }
                auto budget = ownershipEvidenceBudget(child, aggregate);
                if (evidence.length > budget)
                    evidence = `{"version":"ownership-region:v1","status":"limit-exceeded"}`;
                if (evidence.length > budget) return StageDecision.quarantine("ownershipAggregateLimit");
                aggregate += evidence.length;
                child.metadata = child.metadata.withStructuredSection(ownershipRegionSectionV1,
                    cast(immutable(ubyte)[]) evidence, stageKey);
            }
            if (includeDiscussionGraph && discussion) {
                auto budget = ownershipEvidenceBudget(child, aggregate);
                string evidence;
                bool graphValid;
                if (source !is null && facts !is null) {
                    auto graph = buildDiscussionGraphFromFacts(*source, *facts, region, generalizeDiscussion,
                        additionalDiscussionProtocols, carryUnassignedDiscussionContext);
                    graphValid = graph.valid;
                    if (graph.valid) evidence = encodeDiscussionGraphV1(graph, budget);
                    else evidence = `{"version":"discussion-graph:v1","status":"invalid-source-map"}`;
                }
                if (carryUnassignedDiscussionContext && (!graphValid || !evidence.length || evidence.length > budget)) {
                    if (unassignedContextRetentionFailed !is null) *unassignedContextRetentionFailed = true;
                    return StageDecision.quarantine("ownershipUnassignedContextRetentionLimit");
                }
                if (!evidence.length) evidence = `{"version":"discussion-graph:v1","status":"unavailable-or-limit"}`;
                if (evidence.length > budget) return StageDecision.quarantine("ownershipAggregateLimit");
                aggregate += evidence.length;
                child.metadata = child.metadata.withStructuredSection(discussionGraphSectionV1,
                    cast(immutable(ubyte)[]) evidence, stageKey);
            }
            if (!discussion && !alternateAttached && alternateEvidence.length) {
                auto budget = ownershipEvidenceBudget(child, aggregate);
                auto evidence = alternateEvidence;
                if (evidence.length > budget) {
                    // If exclusion depended on complete alternate retention,
                    // fail atomically rather than emit a lossy primary.
                    if (protectedAlternateReroute) return StageDecision.quarantine("ownershipAlternateRetentionLimit");
                    evidence = `{"version":"` ~ alternateRepresentationSectionV1 ~ `","status":"limit-exceeded"}`;
                }
                if (evidence.length > budget) return StageDecision.quarantine("ownershipAggregateLimit");
                aggregate += evidence.length;
                child.metadata = child.metadata.withStructuredSection(alternateRepresentationSectionV1,
                    cast(immutable(ubyte)[]) evidence, stageKey);
                alternateAttached = true;
            }
            if (!discussion && !nestedCardsAttached && nestedCards !is null && nestedCards.cards.length) {
                auto budget = ownershipEvidenceBudget(child, aggregate);
                auto cardEvidence = encodeNestedArticleCardsV1(*nestedCards, options, budget);
                if (!cardEvidence.length || cardEvidence.length > budget)
                    return StageDecision.quarantine("ownershipNestedCardsRetentionLimit");
                aggregate += cardEvidence.length;
                child.metadata = child.metadata.withStructuredSection(nestedArticleCardsSectionV1,
                    cast(immutable(ubyte)[]) cardEvidence, stageKey);
                nestedCardsAttached = true;
            }
            if (!discussion && !liveBlogAttached && liveBlog !is null && liveBlog.selected) {
                auto budget = ownershipEvidenceBudget(child, aggregate);
                auto liveEvidence = encodeLiveBlogUpdatesV1(*liveBlog, budget);
                if (!liveEvidence.length || liveEvidence.length > budget)
                    return StageDecision.quarantine("ownershipLiveBlogRetentionLimit");
                aggregate += liveEvidence.length;
                child.metadata = child.metadata.withStructuredSection(liveBlogUpdatesSectionV1,
                    cast(immutable(ubyte)[]) liveEvidence, stageKey);
                liveBlogAttached = true;
            }
        } catch (Exception) {
            return StageDecision.quarantine("semanticMetadataConflict");
        }
        child.document.outputName = OutputName(input.document.outputName.text ~
            (stageKey == ownershipSplitStageKeyV1 ? ".ownership-v1-" :
             stageKey == discussionSplitStageKeyV1 ? ".discussion-v1-" : ".semantic-v1-") ~
            children.length.to!string ~ "-" ~ kind ~ ".md");
        child.content = new Content([ContentPiece.own(cast(const(ubyte)[]) markdown)]);
        children ~= child;
    }
    if (!children.length) return StageDecision.quarantine("semanticNoRetainedRegions");
    if (protectedAlternateReroute && !alternateAttached) return StageDecision.quarantine("ownershipAlternateRetentionLimit");
    if (protectedAlternateReroute && protectedRetentionFailed !is null) *protectedRetentionFailed = false;
    if (nestedCards !is null && nestedCards.cards.length) {
        if (!nestedCardsAttached) return StageDecision.quarantine("ownershipNestedCardsRetentionLimit");
        if (nestedCardsRetentionFailed !is null) *nestedCardsRetentionFailed = false;
    }
    if (liveBlog !is null && liveBlog.selected) {
        if (!liveBlogAttached) return StageDecision.quarantine("ownershipLiveBlogRetentionLimit");
        if (liveBlogRetentionFailed !is null) *liveBlogRetentionFailed = false;
    }
    return StageDecision.split(children);
}

/// A protected control may leave empty wrapper elements in the compatibility
/// selection. Prune only shells on that record's exact source ancestry, and
/// only when the shell contains no other children except whitespace and has
/// no attributes capable of carrying independent source content. This is not
/// a broad widget or hidden-region exclusion.
private size_t emptyAlternateShellRoot(const ref HtmlTree source,
        const ref SemanticAnalysis facts, size_t control, size_t evidenceRoot) pure {
    import effects.html_tree_walk : white;
    size_t root = control;
    for (size_t p = source.nodes[root].parentIndex; p != size_t.max && p >= evidenceRoot;
            p = source.nodes[root].parentIndex) {
        const ref n = source.nodes[p];
        if (n.name != "div" && n.name != "section" && n.name != "label" && n.name != "dialog") break;
        bool safe = true;
        foreach (ref const a; n.attributes)
            if (a.name != "class" && a.name != "id" && a.name != "role" &&
                    a.name != "aria-hidden" && a.name != "hidden" && a.name != "inert") { safe = false; break; }
        if (!safe) break;
        for (size_t child = p + 1; child < facts.nodes[p].subtreeEnd;) {
            if (source.nodes[child].parentIndex != p) { safe = false; break; }
            if (child != root) {
                const ref c = source.nodes[child];
                if (c.kind != HtmlNodeKind.text) { safe = false; break; }
                foreach (ch; c.text) if (!white(ch)) { safe = false; break; }
                if (!safe) break;
            }
            child = facts.nodes[child].subtreeEnd;
        }
        if (!safe) break;
        root = p;
        if (root == evidenceRoot) break;
    }
    return root;
}

/// Apply the mature primary selector on an editorial-only projection.
/// Source-owned discussion subtrees are removed *before* scoring, not just
/// rendering, so changes in a recognized thread cannot affect the winner.
/// No recognized discussion means the exact legacy path, not a semantic
/// re-selection. Unknown source roots stay unknown (structured fallback).
private StageDecision independentDiscussionSplit(StageDocument input, const ref HtmlTree source,
        const MarkdownRenderOptions options) pure {
    auto analysis = analyzeSemanticHtml(source);
    return independentDiscussionSplitWithFacts(input, source, analysis, options, discussionSplitStageKeyV1);
}

private StageDecision independentDiscussionSplitWithFacts(StageDocument input,
        const ref HtmlTree source, const ref SemanticAnalysis analysis,
        const MarkdownRenderOptions options, string stageKey,
        immutable(OwnershipSplitConfiguration) ownership = null, bool allowProtectedReroute = true,
        bool allowGeneralizedDiscussion = true, bool allowNestedArticleCards = true,
        bool allowLiveBlogUpdates = true) pure {
    const bool generalizedDiscussion = ownership !is null && ownership.generalizeDiscussion && allowGeneralizedDiscussion;
    const bool additionalDiscussionProtocols = generalizedDiscussion && ownership.additionalDiscussionProtocols;
    const bool carryUnassignedContext = additionalDiscussionProtocols && ownership.carryUnassignedDiscussionContext;
    bool newlyAdmittedDiscussion;
    auto result = generalizedDiscussion ?
        extractGeneralizedDiscussionBlocksFromFacts(source, analysis, &newlyAdmittedDiscussion, additionalDiscussionProtocols, carryUnassignedContext) :
        ownership !is null && ownership.includeDiscussionGraph ?
        extractDiscussionBlocksArchitectureFromFacts(source, analysis) : extractDiscussionBlocks(source, analysis);
    if (result.limitExceeded) return StageDecision.quarantine("semanticSelectorLimit");
    if (!analysis.valid) return StageDecision.quarantine("semanticInvalidTree");
    string alternateEvidence;
    bool alternateComplete;
    AlternateEvidenceResult alternates;
    if (ownership !is null && ownership.includeAlternates) {
        // Witness roots are explicit, visible article scopes; an exact text
        // comparison alone never authorizes editorial ownership or deletion.
        size_t[] witnessRoots;
        foreach (i, ref const fact; analysis.nodes) {
            if (fact.has(SemanticNodeFlag.hidden)) continue;
            if (!fact.has(SemanticNodeFlag.article) && !fact.has(SemanticNodeFlag.articleBody)) continue;
            bool nested;
            for (size_t p = source.nodes[i].parentIndex; p != size_t.max; p = source.nodes[p].parentIndex)
                if (analysis.nodes[p].has(SemanticNodeFlag.article) || analysis.nodes[p].has(SemanticNodeFlag.articleBody)) { nested = true; break; }
            if (!nested) witnessRoots ~= i;
            if (witnessRoots.length > 16) break;
        }
        alternates = collectAlternateRepresentationsTrusted(source, analysis, witnessRoots,
            ownership.generalizeAlternates, ownership.generalizeStructuredAlternates,
            ownership.corroborateMarkupEntities, ownership.generalizeUiControls);
        alternateEvidence = encodeAlternateRepresentationEvidence(alternates);
        alternateComplete = alternateEvidence.length != 0;
        if (!alternateComplete)
            alternateEvidence = alternates.limitExceeded ? `{"version":"` ~ alternateRepresentationSectionV1 ~ `","status":"limit-exceeded"}` :
                `{"version":"` ~ alternateRepresentationSectionV1 ~ `","status":"unavailable"}`;
    }

    // Exclusion roots are source ordinals of independently established
    // discussion scopes. A protected alternate may be added only if the
    // prior selector actually chose that hidden control as its primary.
    size_t[] exclusions;
    bool hasForum;
    foreach (ref const region; result.regions) {
        exclusions ~= region.sourceRoot;
        hasForum |= region.kind == SemanticRegionKind.forum;
    }
    struct SourceProjection {
        HtmlTree tree;
        size_t[] origins;
    }
    SourceProjection project(scope const size_t[] roots) pure {
        SourceProjection outp;
        auto remap = new size_t[source.nodes.length];
        size_t at;
        for (size_t i; i < source.nodes.length;) {
            if (at < roots.length && roots[at] == i) {
                i = analysis.nodes[i].subtreeEnd;
                ++at;
                continue;
            }
            auto p = source.nodes[i].parentIndex;
            auto node = HtmlNode(source.nodes[i].kind,
                p == size_t.max ? size_t.max : remap[p], source.nodes[i].name, source.nodes[i].text,
                source.nodes[i].attributes.dup);
            remap[i] = outp.tree.nodes.length;
            outp.tree.nodes ~= node;
            outp.origins ~= i;
            ++i;
        }
        outp.tree.observedBytes = source.observedBytes;
        return outp;
    }
    SourceProjection projected;
    if (exclusions.length) projected = project(exclusions);
    const ref primaryTree = exclusions.length ? projected.tree : source;
    SelectedContentWithSourceNodes primaryMap;
    immutable wantSourceMap = ownership !is null && (ownership.includeRegionEvidence ||
        ownership.ownedEditorial || ownership.recoverFragmentedEditorial ||
        ownership.recoverUnclassifiedEditorial || ownership.recoverCompleteNativeList);
    auto primary = wantSourceMap ? extractMainContentMarkdownWithSourceNodes(primaryTree, options, primaryMap) :
        extractMainContentMarkdown(primaryTree, options);
    size_t origin = primary.node;
    if (exclusions.length && origin != size_t.max) origin = projected.origins[origin];

    // Only newly admitted conventional forums can change the old standalone
    // compatibility fallback. If its independently projected residue is
    // itself selected, preserve the old route unless the residue has explicit
    // editorial authority and can be emitted separately. No reparse; the
    // recursive retry disables only the new discussion path.
    if (newlyAdmittedDiscussion && hasForum &&
            (primary.status == MainContentStatus.selected || primary.status == MainContentStatus.selectedStructuredData)) {
        bool residualEditorial;
        if (primary.status == MainContentStatus.selected && origin != size_t.max)
            for (size_t p = origin; p != size_t.max; p = source.nodes[p].parentIndex)
                if (analysis.nodes[p].has(SemanticNodeFlag.articleBody) ||
                        analysis.nodes[p].has(SemanticNodeFlag.article)) { residualEditorial = true; break; }
        if (primary.status == MainContentStatus.selectedStructuredData)
            residualEditorial = independentNewsArticleMarkdown(projected.tree, options.preserveJoinControls).length != 0;
        if (!residualEditorial && !carryUnassignedContext)
            return independentDiscussionSplitWithFacts(input, source, analysis, options, stageKey,
                ownership, allowProtectedReroute, false, allowNestedArticleCards, allowLiveBlogUpdates);
    }

    bool protectedAlternateReroute;
    size_t protectedOwner = size_t.max;
    if (allowProtectedReroute && ownership !is null && ownership.ownedEditorial && ownership.includeAlternates &&
            alternates.valid && !alternates.limitExceeded && alternateComplete &&
            primary.status == MainContentStatus.selected && origin != size_t.max) {
        // A complete bounded representation must be available before we
        // remove any control. Reserve ample room for the primary's other
        // evidence and downstream measurement; otherwise preserve baseline.
        size_t used;
        foreach (ref const section; input.metadata.structuredSections) used += section.payload.length;
        bool carrierBudget = input.metadata.structuredSections.length == 0 &&
            used + alternateEvidence.length < maxStructuredSectionsAggregatePayloadBytes / 2;
        if (carrierBudget) foreach (ref const rec; alternates.records) {
            if (!rec.protectedRoutingEligible || rec.kind != AlternateRepresentationKind.republishControl || !rec.presentationHidden ||
                    rec.sourceArticleRoot == size_t.max || rec.sourceNode != origin || !rec.payload.length) continue;
            auto nextRoots = exclusions.dup;
            auto exclusionRoot = emptyAlternateShellRoot(source, analysis, rec.sourceNode, rec.evidenceRoot);
            nextRoots ~= exclusionRoot;
            import std.algorithm.sorting : sort;
            sort(nextRoots);
            auto next = project(nextRoots);
            SelectedContentWithSourceNodes candidateMap;
            auto candidate = extractMainContentMarkdownWithSourceNodes(next.tree, options, candidateMap);
            if (candidate.status != MainContentStatus.selected || candidate.node >= next.origins.length) break;
            auto candidateOrigin = next.origins[candidate.node];
            if (candidateOrigin < rec.sourceArticleRoot ||
                    candidateOrigin >= analysis.nodes[rec.sourceArticleRoot].subtreeEnd ||
                    analysis.nodes[candidateOrigin].has(SemanticNodeFlag.hidden)) break;
            foreach (ref src; candidateMap.sourceNodes) src = next.origins[src];
            if (!isOwnedEditorialSelectionFromFacts(source, analysis, rec.sourceArticleRoot,
                    candidateMap.sourceNodes)) break;
            // Source containment, not similarity, authorizes this change.
            // The exact raw alternate remains in the separate wire section.
            projected = next;
            exclusions = nextRoots;
            primary = candidate;
            primaryMap = candidateMap; // Ordinals have already been mapped to source.
            origin = candidateOrigin;
            protectedOwner = rec.sourceArticleRoot;
            protectedAlternateReroute = true;
            // This section already contains the exact protected source
            // record. Record the explicit routing decision separately from
            // its paragraph comparison relation; never imply byte equality.
            alternateEvidence = alternateEvidence[0 .. $-1] ~
                `,"routing":{"excludedControl":` ~ rec.sourceNode.to!string ~
                `,"excludedShellRoot":` ~ exclusionRoot.to!string ~
                `,"replacementOwnerRoot":` ~ protectedOwner.to!string ~ `}}`;
            break;
        }
    }

    // Source ordinals must remain a superset of the actual prior mapped
    // selection. Same-owner recovered fragments never replace an independently
    // retained projected region based only on text length or a score.
    bool retainsMap(scope const(size_t)[] candidate, scope const(size_t)[] prior,
            bool priorIsProjected = false) pure {
        if (!candidate.length || !prior.length) return false;
        if (priorIsProjected && prior[0] >= projected.origins.length) return false;
        const root = priorIsProjected ? projected.origins[prior[0]] : prior[0];
        if (root >= source.nodes.length) return false;
        size_t i;
        foreach (p; prior) {
            if (priorIsProjected && p >= projected.origins.length) return false;
            const src = priorIsProjected ? projected.origins[p] : p;
            if (src < root || src >= analysis.nodes[root].subtreeEnd) return false;
            // Only the actual renderer's opaque native tags are safe to
            // omit from a previous map: bare hidden/ARIA/CSS may still
            // have rendered substantive source text in the legacy path.
            bool rendererOpaque;
            for (size_t ancestor = src; ancestor != size_t.max; ancestor = source.nodes[ancestor].parentIndex) {
                if (hiddenTag(source.nodes[ancestor].name)) { rendererOpaque = true; break; }
                if (ancestor == root) break;
            }
            if (rendererOpaque) continue;
            while (i < candidate.length && candidate[i] < src) ++i;
            if (i == candidate.length || candidate[i] != src) return false;
            ++i;
        }
        return true;
    }

    string markdown;
    bool ownedSelected;
    LiveBlogProjectionV1 liveBlogProjection;
    if (ownership !is null && ownership.ownedEditorial) {
        if (allowLiveBlogUpdates && ownership.recoverLiveBlogUpdates && !hasForum && !protectedAlternateReroute) {
            liveBlogProjection = selectLiveBlogUpdatesFromFacts(source, analysis, exclusions);
        }
        if (liveBlogProjection.selected) {
            if (ownership.repairSourceTableHeaders)
                repairSelectedTableHeadersFromFacts(source, analysis, liveBlogProjection.region, exclusions);
            result.regions ~= liveBlogProjection.region;
            ownedSelected = true;
        } else {
        auto expanded = selectOwnedEditorialFromFacts(source, analysis, exclusions, options.preserveJoinControls);
        if (expanded.selected && (!protectedAlternateReroute || expanded.region.sourceRoot == protectedOwner)) {
            if (ownership.repairSourceTableHeaders)
                repairSelectedTableHeadersFromFacts(source, analysis, expanded.region, exclusions);
        } else expanded.selected = false;
        // An explicit native article owner is mandatory for the first route;
        // the separate no-owner route can only remain unclassified. Do not
        // run either for forum-only or structured-data-only primary results.
        if (!hasForum && primary.status == MainContentStatus.selected && origin != size_t.max) {
            if (ownership.recoverFragmentedEditorial) {
                auto recovered = selectFragmentedEditorialClusterFromFacts(source, analysis, origin, exclusions);
                if (recovered.sourceNodes.length && recovered.kind == SemanticRegionKind.article &&
                        (!protectedAlternateReroute || recovered.sourceRoot == protectedOwner) &&
                        retainsMap(recovered.sourceNodes, primaryMap.sourceNodes,
                            !protectedAlternateReroute && exclusions.length != 0) &&
                        (!expanded.selected || (expanded.region.sourceRoot == recovered.sourceRoot &&
                            retainsMap(recovered.sourceNodes, expanded.region.sourceNodes)))) {
                    expanded.region = recovered;
                    expanded.selected = true;
                }
            }
            if (!expanded.selected && !protectedAlternateReroute && ownership.recoverUnclassifiedEditorial) {
                auto recovered = selectUnclassifiedEditorialClusterFromFacts(source, analysis, origin, exclusions);
                if (recovered.sourceNodes.length && recovered.kind == SemanticRegionKind.other &&
                        recovered.compatibilityFallback &&
                        retainsMap(recovered.sourceNodes, primaryMap.sourceNodes, exclusions.length != 0)) {
                    expanded.region = recovered;
                    expanded.selected = true;
                }
            }
        }
        // Do not supersede a proven owner or reinterpret projected/independent
        // discussion sources. These opt-ins return only an unclassified exact
        // native map, never inferred editorial authority.
        if (!expanded.selected && !hasForum && !protectedAlternateReroute && !exclusions.length) {
            if (ownership.recoverEquivalentEditorialTies && primary.status == MainContentStatus.abstainedTie) {
                auto recovered = selectEquivalentEditorialTieFromFacts(source, analysis, primary.status,
                    primary.candidates, primary.candidatesOverflow, exclusions);
                if (recovered.sourceNodes.length && recovered.kind == SemanticRegionKind.other &&
                        recovered.compatibilityFallback) {
                    expanded.region = recovered;
                    expanded.selected = true;
                }
            }
            if (!expanded.selected && ownership.recoverCompleteNativeList && primary.status == MainContentStatus.selected) {
                auto recovered = completeSelectedNativeListFromFacts(source, analysis, primary.status, origin, exclusions);
                if (recovered.sourceNodes.length && recovered.kind == SemanticRegionKind.other &&
                        recovered.compatibilityFallback && retainsMap(recovered.sourceNodes, primaryMap.sourceNodes)) {
                    expanded.region = recovered;
                    expanded.selected = true;
                }
            }
        }
        if (expanded.selected) {
            // Unclassified editorial recovery has an exact source map but
            // no inferred article owner. Apply independently guarded native
            // document support to that recovered map too, rather than
            // bypassing a separately proven sibling table when A and C
            // are both enabled. A failed support proof leaves A unchanged.
            if (ownership.includeDocumentSupport && !protectedAlternateReroute &&
                    expanded.region.kind == SemanticRegionKind.other && expanded.region.compatibilityFallback)
                expandSelectedDocumentSupportFromFacts(source, analysis, expanded.region, exclusions,
                    ownership.includePrimaryColumnSupport, ownership.includeScopedHeaderRowSupport);
            if (ownership.repairSourceTableHeaders)
                repairSelectedTableHeadersFromFacts(source, analysis, expanded.region, exclusions);
            result.regions ~= expanded.region;
            ownedSelected = true;
        }
        }
    }
    DetachedNativeArticleEvidence detachedCards;
    if (!ownedSelected && (primary.status == MainContentStatus.selected || primary.status == MainContentStatus.selectedStructuredData)) {
        // A forum-only page is not an editorial publication. A second
        // genuine editorial scope or independent structured article is
        // needed to label its other selection as a primary document.
        bool editorial = !hasForum;
        if (hasForum && origin != size_t.max)
            for (size_t p = origin; p != size_t.max; p = source.nodes[p].parentIndex)
                if (analysis.nodes[p].has(SemanticNodeFlag.articleBody) ||
                        analysis.nodes[p].has(SemanticNodeFlag.article)) { editorial = true; break; }
        if (hasForum && primary.status == MainContentStatus.selectedStructuredData) {
            primary.markdown = independentNewsArticleMarkdown(projected.tree, options.preserveJoinControls);
            editorial = primary.markdown.length != 0;
        }
        if (editorial) {
            SemanticRegion region;
            region.kind = SemanticRegionKind.other;
            region.sourceRoot = origin;
            region.compatibilityFallback = true;
            if (wantSourceMap && primary.node != size_t.max) {
                region.tree = primaryMap.tree;
                region.sourceNodes = primaryMap.sourceNodes;
                if (!protectedAlternateReroute && exclusions.length)
                    foreach (ref src; region.sourceNodes) src = projected.origins[src];
            }
            markdown = primary.markdown;
            bool supportChanged;
            bool headersChanged;
            if (ownership !is null && ownership.includeDocumentSupport && !protectedAlternateReroute)
                supportChanged = expandSelectedDocumentSupportFromFacts(source, analysis, region, exclusions, ownership.includePrimaryColumnSupport, ownership.includeScopedHeaderRowSupport);
            if (ownership !is null && ownership.repairSourceTableHeaders)
                headersChanged = repairSelectedTableHeadersFromFacts(source, analysis, region, exclusions);
            bool cardsDetached;
            if (allowNestedArticleCards && ownership !is null && ownership.recoverNestedArticleCards &&
                    !hasForum && !protectedAlternateReroute && !exclusions.length &&
                    primary.status == MainContentStatus.selected && region.sourceNodes.length) {
                auto priorSelection = SelectedContentWithSourceNodes(region.tree, region.sourceNodes);
                auto candidateCards = detachNativeArticleCardsFromFacts(source, analysis, primary.status,
                    region.sourceRoot, exclusions, &priorSelection);
                if (candidateCards.cards.length) {
                    detachedCards = candidateCards;
                    region = detachedCards.primary;
                    cardsDetached = true;
                }
            }
            if (supportChanged || headersChanged || cardsDetached) {
                auto tree = region.tree;
                tree.nodes = tree.nodes.dup;
                foreach (ref node; tree.nodes)
                    if (sectioningBlockTag(node.name)) node.name = "div";
                markdown = renderMarkdownFrom(tree, 0, options);
            }
            if (ownership !is null && ownership.ownedEditorial && !hasForum &&
                    primary.status == MainContentStatus.selected &&
                    ownedArticleOwnerFromFacts(source, analysis, region.sourceNodes) != size_t.max)
                region.kind = SemanticRegionKind.article;
            result.regions ~= region;
        }
    }
    import std.algorithm.sorting : sort;
    sort!((a,b) => a.sourceRoot < b.sourceRoot)(result.regions);
    result.abstained = !result.regions.length;
    bool protectedRetentionFailed;
    bool unassignedContextRetentionFailed;
    bool nestedCardsRetentionFailed;
    bool liveBlogRetentionFailed;
    auto decision = splitRegions(input, result, true, markdown, stageKey, options, &source, &analysis,
        ownership !is null && ownership.includeRegionEvidence,
        ownership !is null && ownership.includeDiscussionGraph, alternateEvidence, protectedAlternateReroute,
        &protectedRetentionFailed, generalizedDiscussion, additionalDiscussionProtocols,
        ownership !is null && ownership.recoverSourceLazyImages,
        carryUnassignedContext && newlyAdmittedDiscussion && hasForum, &unassignedContextRetentionFailed,
        detachedCards.cards.length ? &detachedCards : null, &nestedCardsRetentionFailed,
        liveBlogProjection.selected ? &liveBlogProjection : null, &liveBlogRetentionFailed);
    // No protected primary replacement or versioned carrier is committed unless
    // the complete carrier fits atomically.
    if (protectedRetentionFailed)
        return independentDiscussionSplitWithFacts(input, source, analysis, options, stageKey, ownership,
            false, allowGeneralizedDiscussion, allowNestedArticleCards, allowLiveBlogUpdates);
    if (unassignedContextRetentionFailed)
        return independentDiscussionSplitWithFacts(input, source, analysis, options, stageKey, ownership,
            allowProtectedReroute, false, allowNestedArticleCards, allowLiveBlogUpdates);
    if (nestedCardsRetentionFailed)
        return independentDiscussionSplitWithFacts(input, source, analysis, options, stageKey, ownership,
            allowProtectedReroute, allowGeneralizedDiscussion, false, allowLiveBlogUpdates);
    if (liveBlogRetentionFailed)
        return independentDiscussionSplitWithFacts(input, source, analysis, options, stageKey, ownership,
            allowProtectedReroute, allowGeneralizedDiscussion, allowNestedArticleCards, false);
    return decision;
}

private StageDecision applySemanticSplit(StageDocument input,
        immutable(StageConfiguration) configuration) pure {
    auto configured = cast(immutable(SemanticSplitConfiguration)) configuration;
    enforce(configured !is null, "invalid semantic split configuration");
    if (input.content.size > configured.byteLimit)
        return StageDecision.quarantine("rawLimit");
    return withParsedHtml!(
        (const ref HtmlTree tree) {
            SemanticExtraction regions;
            if (configured.discussionOnly) {
                try return independentDiscussionSplit(input, tree, configured.renderOptions);
                catch (HtmlMainContentOutputLimit) return StageDecision.quarantine("outputLimit");
                catch (HtmlMarkdownOutputLimit) return StageDecision.quarantine("outputLimit");
            }
            try regions = extractSemanticBlocks(tree);
            catch (HtmlMainContentOutputLimit) return StageDecision.quarantine("outputLimit");
            catch (HtmlMarkdownOutputLimit) return StageDecision.quarantine("outputLimit");
            // Overflow is not a statement that the page has no semantic content.
            // Never mask a selector limit, nor fall back into an observed discussion
            // scope. In particular, a caller's omit policy is not bypassed.
            if (regions.abstained && !regions.limitExceeded && !regions.discussionEvidence) {
                try {
                    auto legacy = extractMainContentMarkdown(tree);
                    if (legacy.status == MainContentStatus.selected ||
                        legacy.status == MainContentStatus.selectedStructuredData) {
                        SemanticRegion region;
                        region.kind = SemanticRegionKind.other;
                        region.sourceRoot = legacy.node;
                        regions = SemanticExtraction.init;
                        regions.regions = [region];
                        return splitRegions(input, regions, configured.retainDiscussion, legacy.markdown.idup);
                    }
                } catch (HtmlMainContentOutputLimit) return StageDecision.quarantine("outputLimit");
                catch (HtmlMarkdownOutputLimit) return StageDecision.quarantine("outputLimit");
            }
            return splitRegions(input, regions, configured.retainDiscussion);
        },
        (HtmlFailure failure) {
            auto reason = failure.reason.to!string;
            if (failure.reason == HtmlFailureReason.decode) {
                reason ~= ":" ~ failure.decodeReason.to!string;
                if (failure.hasOffendingOffset)
                    reason ~= "@" ~ failure.offendingOffset.to!string;
            }
            return StageDecision.quarantine(reason);
        }
    )(input.content.copy(), configured.charset,
        input.document.source.recordKey, configured.byteLimit);
}

/// Explicit experimental path: parse source once, compute shared facts once,
/// optionally annotate source metadata from the same parse, then use the
/// mature independent split projection. No legacy registry entry is replaced.
private StageDecision applyOwnershipSplit(StageDocument input,
        immutable(StageConfiguration) configuration) pure {
    auto configured = cast(immutable(OwnershipSplitConfiguration)) configuration;
    enforce(configured !is null, "invalid ownership split configuration");
    if (input.content.size > configured.byteLimit)
        return StageDecision.quarantine("rawLimit");
    return withParsedHtmlDocument!(
        (const ref HtmlTree tree, const ref SemanticAnalysis semantic) {
            if (!semantic.valid) return StageDecision.quarantine("semanticInvalidTree");
            if (configured.annotateSourceMetadata)
                input = annotateHtmlMetadataFromTree(input, tree,
                    configured.sourceUrlFromRecordKey, configured.includeSourceIdentity, configured.reconcileSourceEvidence,
                    configured.reconcileOwnedMetadata);
            try return independentDiscussionSplitWithFacts(input, tree, semantic,
                configured.renderOptions, ownershipSplitStageKeyV1, configured);
            catch (HtmlMainContentOutputLimit) return StageDecision.quarantine("outputLimit");
            catch (HtmlMarkdownOutputLimit) return StageDecision.quarantine("outputLimit");
        },
        (HtmlFailure failure) {
            auto reason = failure.reason.to!string;
            if (failure.reason == HtmlFailureReason.decode) {
                reason ~= ":" ~ failure.decodeReason.to!string;
                if (failure.hasOffendingOffset) reason ~= "@" ~ failure.offendingOffset.to!string;
            }
            return StageDecision.quarantine(reason);
        }
    )(input.content.copy(), configured.charset,
        input.document.source.recordKey, configured.byteLimit);
}

private ConfiguredStageTransform ownershipFactory(const ref StageOptions options) {
    auto charset = "charset" in options;
    auto limit = "max-html-bytes" in options;
    auto headerless = "gfm-headerless-tables" in options;
    auto spans = "gfm-table-spans" in options;
    auto join = "preserve-join-controls" in options;
    auto annotate = "annotate-source-metadata" in options;
    auto sourceContext = "source-url-from-record-key" in options;
    auto sourceIdentity = "include-source-identity" in options;
    auto reconcileSource = "reconcile-source-evidence" in options;
    bool enableReconcileSource = reconcileSource !is null && reconcileSource.asBoolean;
    auto evidence = "include-region-evidence" in options;
    auto graph = "include-discussion-graph" in options;
    auto alternates = "include-alternates" in options;
    auto editorial = "owned-editorial" in options;
    auto generalizeAlternates = "generalize-alternates" in options;
    auto generalizeStructuredAlternates = "generalize-structured-alternates" in options;
    bool enableGeneralizeStructured = generalizeStructuredAlternates !is null && generalizeStructuredAlternates.asBoolean;
    enforce(!enableGeneralizeStructured || (alternates !is null && alternates.asBoolean),
        "generalize-structured-alternates requires include-alternates");
    auto generalizeDiscussion = "generalize-discussion" in options;
    auto repairSourceHeaders = "repair-source-table-headers" in options;
    auto recoverFragmented = "recover-fragmented-editorial" in options;
    auto recoverUnclassified = "recover-unclassified-editorial" in options;
    auto support = "include-document-support" in options;
    auto columnSupport = "include-primary-column-support" in options;
    auto scopedSupport = "include-scoped-header-row-support" in options;
    auto lazyImages = "recover-source-lazy-images" in options;
    bool enableLazyImages = lazyImages !is null && lazyImages.asBoolean;
    enforce(!enableLazyImages || ((editorial !is null && editorial.asBoolean) && (evidence !is null && evidence.asBoolean)),
        "recover-source-lazy-images requires owned-editorial and include-region-evidence");
    auto nestedCardsOpt = "recover-nested-article-cards" in options;
    bool enableNestedCards = nestedCardsOpt !is null && nestedCardsOpt.asBoolean;
    enforce(!enableNestedCards || ((editorial !is null && editorial.asBoolean) && (evidence !is null && evidence.asBoolean)),
        "recover-nested-article-cards requires owned-editorial and include-region-evidence");
    auto liveBlogOpt = "recover-liveblog-updates" in options;
    bool enableLiveBlog = liveBlogOpt !is null && liveBlogOpt.asBoolean;
    enforce(!enableLiveBlog || ((editorial !is null && editorial.asBoolean) && (evidence !is null && evidence.asBoolean)),
        "recover-liveblog-updates requires owned-editorial and include-region-evidence");
    bool enableSupport = support !is null && support.asBoolean;
    bool enableColumnSupport = columnSupport !is null && columnSupport.asBoolean;
    bool enableScopedSupport = scopedSupport !is null && scopedSupport.asBoolean;
    enforce(!enableSupport || ((editorial !is null && editorial.asBoolean) && (evidence !is null && evidence.asBoolean)),
        "include-document-support requires owned-editorial and include-region-evidence");
    enforce(!enableColumnSupport || enableSupport,
        "include-primary-column-support requires include-document-support");
    enforce(!enableScopedSupport || enableSupport,
        "include-scoped-header-row-support requires include-document-support");
    bool enableRecoverFragmented = recoverFragmented !is null && recoverFragmented.asBoolean;
    bool enableRecoverUnclassified = recoverUnclassified !is null && recoverUnclassified.asBoolean;
    enforce(!(enableRecoverFragmented || enableRecoverUnclassified) || (editorial !is null && editorial.asBoolean),
        "fragmented/unclassified recovery requires owned-editorial");
    bool enableRepairHeaders = repairSourceHeaders !is null && repairSourceHeaders.asBoolean;
    enforce(!enableRepairHeaders || ((editorial !is null && editorial.asBoolean) && (evidence !is null && evidence.asBoolean)),
        "repair-source-table-headers requires owned-editorial and include-region-evidence");
    bool enableGeneralizeDiscussion = generalizeDiscussion !is null && generalizeDiscussion.asBoolean;
    enforce(!enableGeneralizeDiscussion || (graph !is null && graph.asBoolean),
        "generalize-discussion requires include-discussion-graph");
    bool enableGeneralizeAlternates = generalizeAlternates !is null && generalizeAlternates.asBoolean;
    enforce(!enableGeneralizeAlternates || (alternates !is null && alternates.asBoolean),
        "generalize-alternates requires include-alternates");
    bool annotateSource = annotate !is null && annotate.asBoolean;
    bool urlContext = sourceContext !is null && sourceContext.asBoolean;
    bool identity = sourceIdentity !is null && sourceIdentity.asBoolean;
    enforce(annotateSource || (!urlContext && !identity && !enableReconcileSource),
        "source metadata options require annotate-source-metadata");
    auto corroborateMarkupEntitiesOption = "corroborate-alternate-markup" in options;
    bool corroborateMarkupEntities = corroborateMarkupEntitiesOption !is null && corroborateMarkupEntitiesOption.asBoolean;
    enforce(!corroborateMarkupEntities || (alternates !is null && alternates.asBoolean), "corroborate-alternate-markup requires include-alternates");
    auto generalizeUiControlsOption = "generalize-ui-controls" in options;
    bool generalizeUiControls = generalizeUiControlsOption !is null && generalizeUiControlsOption.asBoolean;
    enforce(!generalizeUiControls || (alternates !is null && alternates.asBoolean), "generalize-ui-controls requires include-alternates");
    auto additionalDiscussionProtocolsOption = "generalize-conventional-discussion" in options;
    bool additionalDiscussionProtocols = additionalDiscussionProtocolsOption !is null && additionalDiscussionProtocolsOption.asBoolean;
    enforce(!additionalDiscussionProtocols || (enableGeneralizeDiscussion), "generalize-conventional-discussion requires generalize-discussion");
    auto carryUnassignedContextOption = "carry-unassigned-discussion-context" in options;
    bool carryUnassignedContext = carryUnassignedContextOption !is null && carryUnassignedContextOption.asBoolean;
    enforce(!carryUnassignedContext || additionalDiscussionProtocols,
        "carry-unassigned-discussion-context requires generalize-conventional-discussion");
    auto reconcileOwnedMetadataOption = "reconcile-owned-metadata" in options;
    bool reconcileOwnedMetadata = reconcileOwnedMetadataOption !is null && reconcileOwnedMetadataOption.asBoolean;
    enforce(!reconcileOwnedMetadata || (enableReconcileSource), "reconcile-owned-metadata requires reconcile-source-evidence");
    auto equivalentTies = "recover-equivalent-editorial-ties" in options;
    auto completeList = "recover-complete-native-list" in options;
    bool recoverEquivalentEditorialTies = equivalentTies !is null && equivalentTies.asBoolean;
    bool recoverCompleteNativeList = completeList !is null && completeList.asBoolean;
    enforce(!(recoverEquivalentEditorialTies || recoverCompleteNativeList) || (editorial !is null && editorial.asBoolean),
        "editorial tie/list recovery requires owned-editorial");
    auto renderOptions = MarkdownRenderOptions(
        gfmHeaderlessTables: headerless !is null && headerless.asBoolean,
        gfmTableSpans: spans !is null && spans.asBoolean,
        preserveJoinControls: join !is null && join.asBoolean);
    return ConfiguredStageTransform(&applyOwnershipSplit,
        new immutable OwnershipSplitConfiguration(charset is null ? null : charset.asText(),
            limit is null ? defaultExtractHtmlBytes : checkedHtmlByteLimit(limit.asInteger()),
            renderOptions, annotateSource, urlContext, identity, evidence !is null && evidence.asBoolean,
            graph !is null && graph.asBoolean, alternates !is null && alternates.asBoolean,
            editorial !is null && editorial.asBoolean, enableGeneralizeAlternates, enableGeneralizeStructured, enableGeneralizeDiscussion, enableRepairHeaders,
            enableRecoverFragmented, enableRecoverUnclassified, enableSupport, enableColumnSupport, enableReconcileSource,
            corroborateMarkupEntities, generalizeUiControls, additionalDiscussionProtocols, reconcileOwnedMetadata, enableScopedSupport, recoverEquivalentEditorialTies, recoverCompleteNativeList, enableLazyImages, carryUnassignedContext, enableNestedCards, enableLiveBlog));
}

private ConfiguredStageTransform factory(const ref StageOptions options) {
    auto charset = "charset" in options;
    auto limit = "max-html-bytes" in options;
    auto policy = "discussion-policy" in options;
    auto value = policy is null ? "retain" : policy.asText();
    enforce(value == "retain" || value == "omit",
        "discussion-policy must be retain or omit");
    return ConfiguredStageTransform(&applySemanticSplit,
        new immutable SemanticSplitConfiguration(charset is null ? null : charset.asText(),
            limit is null ? defaultExtractHtmlBytes : checkedHtmlByteLimit(limit.asInteger()),
            value == "retain"));
}

private ConfiguredStageTransform discussionFactory(const ref StageOptions options) {
    auto charset = "charset" in options;
    auto limit = "max-html-bytes" in options;
    auto headerless = "gfm-headerless-tables" in options;
    auto spans = "gfm-table-spans" in options;
    auto join = "preserve-join-controls" in options;
    auto renderOptions = MarkdownRenderOptions(
        gfmHeaderlessTables: headerless !is null && headerless.asBoolean,
        gfmTableSpans: spans !is null && spans.asBoolean,
        preserveJoinControls: join !is null && join.asBoolean);
    return ConfiguredStageTransform(&applySemanticSplit,
        new immutable SemanticSplitConfiguration(charset is null ? null : charset.asText(),
            limit is null ? defaultExtractHtmlBytes : checkedHtmlByteLimit(limit.asInteger()),
            true, true, renderOptions));
}

static this() {
    auto registration = StageRegistration(StageDeclaration(semanticSplitStageKeyV1,
        PassMode.singlePass, ResourceDeclaration(1, 32 * 1024 * 1024)),
        [OptionDeclaration("charset", OptionType.text),
        OptionDeclaration("max-html-bytes", OptionType.integer),
        OptionDeclaration("discussion-policy", OptionType.text)],
        null, null, &factory, FilterPlacement.none, StageCardinality.maySplit,
        SideOutputCapability.none);
    registration.requiresRawHtmlInput = true;
    registration.producesHtmlShape = HtmlOutputShape.nonHtml;
    registerStage(registration);
    registration = StageRegistration(StageDeclaration(discussionSplitStageKeyV1,
        PassMode.singlePass, ResourceDeclaration(1, 32 * 1024 * 1024)),
        [OptionDeclaration("charset", OptionType.text), OptionDeclaration("max-html-bytes", OptionType.integer),
         OptionDeclaration("gfm-headerless-tables", OptionType.boolean),
         OptionDeclaration("gfm-table-spans", OptionType.boolean),
         OptionDeclaration("preserve-join-controls", OptionType.boolean)],
        null, null, &discussionFactory, FilterPlacement.none, StageCardinality.maySplit,
        SideOutputCapability.none);
    registration.requiresRawHtmlInput = true;
    registration.producesHtmlShape = HtmlOutputShape.nonHtml;
    registerStage(registration);
    registration = StageRegistration(StageDeclaration(ownershipSplitStageKeyV1,
        PassMode.singlePass, ResourceDeclaration(1, 32 * 1024 * 1024)),
        [OptionDeclaration("charset", OptionType.text), OptionDeclaration("max-html-bytes", OptionType.integer),
         OptionDeclaration("gfm-headerless-tables", OptionType.boolean),
         OptionDeclaration("gfm-table-spans", OptionType.boolean),
         OptionDeclaration("preserve-join-controls", OptionType.boolean),
         OptionDeclaration("annotate-source-metadata", OptionType.boolean),
         OptionDeclaration("reconcile-source-evidence", OptionType.boolean),
         OptionDeclaration("source-url-from-record-key", OptionType.boolean),
         OptionDeclaration("include-source-identity", OptionType.boolean),
         OptionDeclaration("include-region-evidence", OptionType.boolean),
         OptionDeclaration("repair-source-table-headers", OptionType.boolean),
         OptionDeclaration("include-discussion-graph", OptionType.boolean),
         OptionDeclaration("generalize-discussion", OptionType.boolean),
         OptionDeclaration("include-alternates", OptionType.boolean),
         OptionDeclaration("generalize-alternates", OptionType.boolean),
         OptionDeclaration("generalize-structured-alternates", OptionType.boolean),
         OptionDeclaration("owned-editorial", OptionType.boolean),
         OptionDeclaration("recover-fragmented-editorial", OptionType.boolean),
         OptionDeclaration("recover-unclassified-editorial", OptionType.boolean),
         OptionDeclaration("include-document-support", OptionType.boolean),
         OptionDeclaration("include-primary-column-support", OptionType.boolean),
         OptionDeclaration("corroborate-alternate-markup", OptionType.boolean),
         OptionDeclaration("generalize-ui-controls", OptionType.boolean),
         OptionDeclaration("generalize-conventional-discussion", OptionType.boolean),
         OptionDeclaration("carry-unassigned-discussion-context", OptionType.boolean),
         OptionDeclaration("reconcile-owned-metadata", OptionType.boolean),
         OptionDeclaration("include-scoped-header-row-support", OptionType.boolean),
         OptionDeclaration("recover-equivalent-editorial-ties", OptionType.boolean),
         OptionDeclaration("recover-complete-native-list", OptionType.boolean),
         OptionDeclaration("recover-source-lazy-images", OptionType.boolean),
         OptionDeclaration("recover-nested-article-cards", OptionType.boolean),
         OptionDeclaration("recover-liveblog-updates", OptionType.boolean)],
        null, null, &ownershipFactory, FilterPlacement.none, StageCardinality.maySplit,
        SideOutputCapability.none);
    registration.requiresRawHtmlInput = true;
    registration.producesHtmlShape = HtmlOutputShape.nonHtml;
    registerStage(registration);
}

unittest {
    import domain.document : Document, SourceLocator;
    import domain.document_metadata : StandardMetadataKey;
    import effects.html_semantic_blocks : SemanticRegion, SemanticReply;
    import stages.contract : runStage, EventKind;
    import std.algorithm.searching : canFind;
    import std.json : parseJSON;
    import domain.source_rights : DerivedArtifactRelation, RightsArtifactId, ProvenanceId, RightsAction, RightsReason, evaluateSourceRights;
    import std.array : replicate;
    import std.exception : enforce;

    // The executor/cap/metadata seam is tested independently of changing
    // selection heuristics. No corpus content, no private discussion.
    auto document = Document(SourceLocator("synthetic", "source", "record"),
        OutputName("nested/page.html"));
    auto input = StageDocument(document, new Content([
        ContentPiece.own(cast(const(ubyte)[]) "<html></html>")]));
    input.metadata = input.metadata
        .withStandardField(StandardMetadataKey.url, "https://example.invalid/page", "source")
        .withExtensionField("rights", cast(immutable(ubyte)[]) "private-test", "source");
    import effects.html_tree : HtmlNode, HtmlNodeKind;
    auto articleTree = HtmlTree([
        HtmlNode(HtmlNodeKind.element, size_t.max, "article"),
        HtmlNode(HtmlNodeKind.element, 0, "h1"),
        HtmlNode(HtmlNodeKind.text, 1, null, "Title"),
        HtmlNode(HtmlNodeKind.element, 0, "p"),
        HtmlNode(HtmlNodeKind.text, 3, null, "Editorial only.")], 0);
    auto discussionTree = HtmlTree([
        HtmlNode(HtmlNodeKind.element, size_t.max, "section"),
        HtmlNode(HtmlNodeKind.element, 0, "p"),
        HtmlNode(HtmlNodeKind.text, 1, null, "Reply only.")], 0);
    SemanticRegion article;
    article.kind = SemanticRegionKind.article;
    article.sourceRoot = 10;
    article.tree = articleTree;
    SemanticRegion discussion;
    discussion.kind = SemanticRegionKind.discussion;
    discussion.sourceRoot = 20;
    discussion.tree = discussionTree;
    discussion.sourceNodes = [20, 21, 22];
    SemanticReply first;
    first.sourceRoot = 21;
    first.author = "An \"example\" \\ name\nعربي";
    first.timestamp = "";
    first.authorSource = 21;
    first.body = "Original reply only";
    SemanticReply second;
    second.sourceRoot = 22;
    second.parentReply = 0;
    second.body = "Nested reply only";
    discussion.replies = [first, second];
    SemanticExtraction result;
    result.regions = [article, discussion];
    auto declaration = StageDeclaration("split-v1", PassMode.singlePass, ResourceDeclaration(1, 4096));
    auto run = (StageDocument root, bool retain) =>
        runStage([root], declaration, (StageDocument doc) => splitRegions(doc, result, retain));
    auto batch = run(input, true);
    enforce(batch.processed == 1 && batch.events.length == 2);
    foreach (i, ref event; batch.events) {
        enforce(event.kind == EventKind.emitted && event.isChild &&
            event.parentId == document.id && event.childOrdinal == i);
        enforce(event.payload.document.id == Document.derivedChild(document,
            declaration.key, i, event.payload.document.outputName).id);
        enforce(event.payload.document.source.recordKey == "record");
        enforce(event.payload.metadata.standardValue(StandardMetadataKey.url) ==
            "https://example.invalid/page");
        enforce(event.payload.metadata.extensionFields[0].key == "rights");
        enforce(event.payload.metadata.structuredSections.length == 1);
    }
    // The existing rights graph can reach the emitted actual child IDs.
    // It remains caller-owned; this stage never widens source permissions.
    DerivedArtifactRelation[] relations;
    foreach (i, event; batch.events)
        relations ~= DerivedArtifactRelation(RightsArtifactId.document(event.parentId),
            RightsArtifactId.document(event.payload.document.id),
            ProvenanceId.fromCanonicalText("provenance:v1:" ~ (6+i).to!string.replicate(64)));
    auto unknownRights = evaluateSourceRights(document.id, [], relations);
    enforce(unknownRights.action == RightsAction.denyUse &&
        unknownRights.reason == RightsReason.unknownEvidence &&
        unknownRights.closureComplete && unknownRights.affectedIds.length == 3);

    auto editorial = cast(string) batch.events[0].payload.content.copy;
    auto thread = cast(string) batch.events[1].payload.content.copy;
    enforce(editorial.canFind("Editorial only") && !editorial.canFind("Reply only"));
    enforce(thread.canFind("Reply only") && !thread.canFind("Editorial only"));
    auto evidence = parseJSON(cast(string) batch.events[1].payload.metadata.structuredSections[0].payload);
    enforce(evidence["kind"].str == "discussion" &&
        evidence["kindEvidence"].str == "structural-inference" &&
        evidence["replies"].array[0]["author"].str == first.author &&
        evidence["replies"].array[0]["authorSource"].integer == 21 &&
        evidence["replies"].array[0]["body"].str == first.body &&
        evidence["replies"].array[1]["body"].str == second.body &&
        evidence["replies"].array[1]["parentReply"].integer == 0);
    auto replay = run(input, true);
    foreach (i, ref event; replay.events) {
        enforce(event.payload.document.id == batch.events[i].payload.document.id);
        enforce(event.payload.document.outputName == batch.events[i].payload.document.outputName);
        enforce(event.payload.content.copy == batch.events[i].payload.content.copy);
        enforce(event.payload.metadata.structuredSections[0].payload ==
            batch.events[i].payload.metadata.structuredSections[0].payload);
    }
    auto omitted = run(input, false);
    enforce(omitted.events.length == 1 && omitted.events[0].isChild);
    enforce(omitted.events[0].payload.document.id == batch.events[0].payload.document.id);
    // Cancel before a root, or after its entire split, never midway.
    auto before = runStage([input], declaration,
        (StageDocument doc) => splitRegions(doc, result, true), () => true);
    enforce(before.cancelled && before.processed == 0 && !before.events.length);
    int polls;
    auto after = runStage([input, input], declaration,
        (StageDocument doc) => splitRegions(doc, result, true), () => ++polls > 1);
    enforce(after.cancelled && after.processed == 1 && after.events.length == 2);

    // Reject the whole parent on malformed second child; never emit a
    // successfully rendered first child alongside an invalid later child.
    result.regions[1].sourceRoot = result.regions[0].sourceRoot;
    auto duplicate = run(input, true);
    enforce(duplicate.events.length == 1 && duplicate.events[0].kind == EventKind.quarantined &&
        duplicate.events[0].reason == "semanticInvalidOrder");
    result.regions[1].sourceRoot = 20;
    result.regions[1].replies[1].parentReply = 1;
    auto invalidReply = run(input, true);
    enforce(invalidReply.events.length == 1 && invalidReply.events[0].reason == "semanticInvalidReplyOrder");
    result.regions[1].replies[1].parentReply = 0;
    foreach (invalidBody; [cast(size_t)19, cast(size_t)99]) {
        result.regions[1].replies[1].bodySource = invalidBody;
        auto invalid = run(input, true);
        enforce(invalid.events.length == 1 && invalid.events[0].kind == EventKind.quarantined &&
            invalid.events[0].reason == "semanticInvalidReplyEvidence");
    }
    result.regions[1].replies[1].bodySource = size_t.max;
    // The nested reply node is region-owned, but not owned by its parent
    // reply. Refuse every provenance field if it crosses that boundary.
    foreach (field; 0 .. 3) {
        auto realAuthor = result.regions[1].replies[0].authorSource;
        switch (field) {
        case 0: result.regions[1].replies[0].bodySource = 22; break;
        case 1: result.regions[1].replies[0].authorSource = 22; break;
        case 2: result.regions[1].replies[0].timestampSource = 22; break;
        default: assert(0);
        }
        auto invalid = run(input, true);
        enforce(invalid.events.length == 1 && invalid.events[0].reason == "semanticInvalidReplyEvidence");
        result.regions[1].replies[0].bodySource = size_t.max;
        result.regions[1].replies[0].authorSource = realAuthor;
        result.regions[1].replies[0].timestampSource = size_t.max;
    }
    // Same source-root ordering with a true subsequent sibling reply.
    result.regions[1].tree.nodes[2].parentIndex = 0;
    result.regions[1].replies[1].parentReply = size_t.max;
    result.regions[1].replies[0].bodySource = 22;
    auto sibling = run(input, true);
    enforce(sibling.events.length == 1 && sibling.events[0].reason == "semanticInvalidReplyEvidence");
    result.regions[1].tree.nodes[2].parentIndex = 1;
    result.regions[1].replies[1].parentReply = 0;
    result.regions[1].replies[0].bodySource = size_t.max;
    auto metadataConflict = input;
    metadataConflict.metadata = metadataConflict.metadata.withExtensionField(
        semanticSplitKindV1, cast(immutable(ubyte)[]) "previous", "previous");
    auto conflict = run(metadataConflict, true);
    enforce(conflict.events.length == 1 && conflict.events[0].reason == "semanticMetadataConflict");
    auto priorReplies = result.regions[1].replies;
    result.regions[1].replies.length = maxSemanticRepliesV1 + 1;
    auto replyCap = run(input, true);
    enforce(replyCap.events.length == 1 && replyCap.events[0].reason == "semanticReplyLimit");
    result.regions[1].replies = priorReplies;
    auto originalBody = result.regions[1].replies[0].body;
    result.regions[1].replies[0].body = "X".replicate(maxSemanticReplyBodyBytes + 1);
    auto bodyCap = run(input, true);
    enforce(bodyCap.events.length == 1 && bodyCap.events[0].reason == "semanticReplyEvidenceLimit");
    result.regions[1].replies[0].body = originalBody;
    // Valid independent regions can collectively exceed the output cap.
    auto largeTree = HtmlTree([
        HtmlNode(HtmlNodeKind.element, size_t.max, "p"),
        HtmlNode(HtmlNodeKind.text, 0, null, "word ".replicate(450_000))], 0);
    auto originalArticleTree = result.regions[0].tree;
    auto originalDiscussionTree = result.regions[1].tree;
    result.regions[0].tree = largeTree;
    result.regions[1].tree = largeTree;
    auto aggregateCap = run(input, true);
    enforce(aggregateCap.events.length == 1 &&
        aggregateCap.events[0].kind == EventKind.quarantined &&
        aggregateCap.events[0].reason == "semanticAggregateLimit");
    result.regions[0].tree = originalArticleTree;
    result.regions[1].tree = originalDiscussionTree;
    result.limitExceeded = true;
    auto selectorCap = run(input, true);
    enforce(selectorCap.events.length == 1 && selectorCap.events[0].reason == "semanticSelectorLimit");
    result.limitExceeded = false;
    auto originalRegions = result.regions;
    result.regions = [discussion];
    auto omittedOnly = run(input, false);
    enforce(omittedOnly.events.length == 1 && omittedOnly.events[0].reason == "semanticNoRetainedRegions");
    result.regions = originalRegions;
    auto nestedInput = batch.events[0].payload;
    auto nested = runStage([nestedInput], StageDeclaration("chunk-v1", PassMode.singlePass,
        ResourceDeclaration(1, 4096)), (StageDocument doc) {
            auto child = doc;
            child.document.outputName = OutputName("nested-child.md");
            return StageDecision.split([child]);
        });
    enforce(nested.events.length == 1 && nested.events[0].parentId ==
        nestedInput.document.id && nested.events[0].payload.document.id ==
        Document.derivedChild(nestedInput.document, "chunk-v1", 0, OutputName("nested-child.md")).id);
    result.regions.length = maxSemanticChildrenV1 + 1;
    auto cap = run(input, true);
    enforce(cap.events.length == 1 && cap.events[0].reason == "semanticChildLimit");
}

unittest {
    import composition.compiler : compileJob;
    import composition.executor : runCompiledStage;
    import domain.document : Document, SourceLocator;
    import effects.document_metadata_publish_stage;
    import effects.html_main_content_markdown_stage;
    import effects.html_metadata_annotate_stage;
    import job.json : parseJobJson;
    import stages.contract : EventKind;
    import std.exception : enforce, assertThrown;

    auto compile(string json) {
        auto spec = parseJobJson(json);
        return compileJob(spec);
    }
    // The compiler's existing safety rails remain unchanged.
    enum split = `{"id":"split-v1","implementation":"html-semantic-split","options":{},"filters":[]}`;
    enum publish = `{"id":"publish","implementation":"document-metadata-publish","options":{},"filters":[]}`;
    enum legacy = `{"id":"legacy","implementation":"html-main-content-markdown","options":{},"filters":[]}`;
    auto plan = compile(`{"version":3,"stages":[` ~ split ~ `]}`);
    enforce(plan.stages[0].cardinality == StageCardinality.maySplit);
    enforce(plan.stages[0].sideOutputCapability == SideOutputCapability.none);
    assertThrown(compile(`{"version":3,"stages":[` ~ split ~ "," ~ publish ~ `]}`));
    assertThrown(compile(`{"version":3,"stages":[` ~ split ~ "," ~ legacy ~ `]}`));
    assertThrown(compile(`{"version":3,"stages":[` ~ legacy ~ "," ~ split ~ `]}`));
    assertThrown(compile(`{"version":3,"stages":[
        {"id":"split-v1","implementation":"html-semantic-split",
        "options":{"discussion-policy":"unsafe"}, "filters":[]}]}`));

    auto tiny = compile(`{"version":3,"stages":[
        {"id":"split-v1","implementation":"html-semantic-split",
        "options":{"max-html-bytes":8}, "filters":[]}]}`);
    auto input = StageDocument(Document(SourceLocator("synthetic", "source", "record"), OutputName("record.html")),
        new Content([ContentPiece.own(cast(const(ubyte)[]) "<html><body></body></html>")]));
    auto capped = runCompiledStage([input], tiny.stages[0]);
    enforce(capped.events.length == 1 && capped.events[0].kind == EventKind.quarantined &&
        capped.events[0].reason == "rawLimit");
}

unittest {
    // Real selector integration proves source-owned reply bodies can be
    // replayed from the child alone; the first must not duplicate its nested
    // reply, metadata or editorial content.
    import composition.compiler : compileJob;
    import composition.job_executor : runCompiledJob;
    import domain.document : Document, SourceLocator;
    import job.json : parseJobJson;
    import stages.contract : EventKind;
    import std.algorithm.searching : canFind;
    import std.json : parseJSON;
    import std.exception : enforce;
    auto html = "<article><h1>EDITORIAL HEADLINE</h1><div itemprop='articleBody'>" ~
        "<p>Editorial witnesses described the public meeting and the proposed change. " ~
        "The local council published the details independently.</p></div>" ~
        "<section class='comments'><div itemscope itemtype='https://schema.org/Comment'>" ~
        "<span itemprop='author'>Root Author</span><time datetime='2026-01-01T12:00:00Z'>12:00</time>" ~
        "<p>ROOT REPLY gives relevant details about a public meeting.</p>" ~
        "<div class='replies'><div itemscope itemtype='https://schema.org/Comment'>" ~
        "<span itemprop='author'>Nested Author</span><time datetime='2026-01-01T13:00:00Z'>13:00</time>" ~
        "<p>NESTED REPLY responds to that first public meeting comment.</p>" ~
        "</div></div></div></section></article><nav>UNRELATED</nav>";
    auto spec = parseJobJson(`{"version":3,"stages":[{"id":"semantic-v1",
        "implementation":"html-semantic-split","options":{},"filters":[]}]}`);
    auto plan = compileJob(spec);
    auto input = StageDocument(Document(SourceLocator("synthetic", "fixture", "mixed.html"),
        OutputName("mixed.html")), new Content([ContentPiece.own(cast(const(ubyte)[]) html)]));
    auto events = runCompiledJob(input, plan);
    enforce(events.length == 2 && events[0].kind == EventKind.emitted &&
        events[1].kind == EventKind.emitted);
    auto article = cast(string)events[0].payload.content.copy;
    auto discussion = cast(string)events[1].payload.content.copy;
    enforce(article.canFind("EDITORIAL HEADLINE") &&
        !article.canFind("ROOT REPLY") && !article.canFind("NESTED REPLY"));
    enforce(discussion.canFind("ROOT REPLY") && discussion.canFind("NESTED REPLY") &&
        discussion.canFind("Root Author") && discussion.canFind("Nested Author") &&
        !discussion.canFind("EDITORIAL HEADLINE"));
    auto section = parseJSON(cast(string)events[1].payload.metadata.structuredSections[0].payload);
    auto replies = section["replies"].array;
    enforce(replies.length == 2 && replies[1]["parentReply"].integer == 0);
    enforce(replies[0]["body"].str.canFind("ROOT REPLY") &&
        !replies[0]["body"].str.canFind("NESTED REPLY") &&
        !replies[0]["body"].str.canFind("Root Author") &&
        !replies[0]["body"].str.canFind("12:00") &&
        replies[1]["body"].str.canFind("NESTED REPLY"));
    enforce(replies[0]["author"].str == "Root Author" &&
        replies[1]["author"].str == "Nested Author");
    // Structured chunking is a separate library operation over a derived
    // semantic child. Supply a deliberately simple span covering each
    // complete Markdown document; do not invent an HTML/chunk hierarchy.
    import domain.structured_chunks : ChunkMetadata, StructuredSpan, SpanKind, chunkStructured;
    import effects.chunk_jsonl : encodeChunkJsonl, decodeChunkJsonl;
    import domain.shard_format : ShardDocument;
    import std.digest : toHexString, LetterCase;
    foreach (ref event; events) {
        auto bytes = event.payload.content.copy;
        auto markdown = cast(string) bytes;
        // Reuse the existing content-revision digest API. The SHA facade
        // caller inventory is intentionally frozen; this is test-only.
        auto shard = ShardDocument(event.payload.document.source,
            event.payload.document.outputName, bytes);
        auto revision = toHexString!(LetterCase.lower)(shard.contentDigest()).idup;
        auto chunks = chunkStructured(event.payload.document.id, revision, markdown,
            [StructuredSpan(SpanKind.paragraph, 0, markdown.length, [0])],
            ChunkMetadata.init, 64);
        string reconstructed;
        size_t offset;
        foreach (ref chunk; chunks) {
            enforce(chunk.documentId == event.payload.document.id && chunk.start == offset);
            enforce(chunk.end - chunk.start == chunk.text.length);
            auto roundTrip = decodeChunkJsonl(encodeChunkJsonl(chunk));
            enforce(roundTrip.documentId == event.payload.document.id &&
                roundTrip.id == chunk.id && roundTrip.text == chunk.text);
            reconstructed ~= chunk.text;
            offset = chunk.end;
        }
        enforce(reconstructed == markdown && offset == markdown.length);
    }

    // Two independently authored sibling articles, one attached thread,
    // and a recommendation card: emitted files preserve source order and
    // independently owned material, not every <article> wrapper.
    string independent = "<main><article><h1>Recommendation</h1><p>UNRELATED CARD " ~
        "Readers can discover another public report with interesting background information about the neighborhood.</p></article>" ~
        "<article><h1>WATER NETWORK REPAIRS</h1><p>Residents attended the public meeting and heard detailed testimony from engineers about repairs to the water network.</p>" ~
        "<p>The local council released the project timeline and explained how residents may contact the district office to report future problems.</p>" ~
        "<section class='comments'><div itemscope itemtype='https://schema.org/Comment'><span itemprop='author'>Local Reader</span>" ~
        "<p>THREAD RESPONSE questions the proposed repair schedule and the planned water shutdown.</p></div></section></article>" ~
        "<article><h1>LIBRARY RENOVATION</h1><p>Library volunteers met this afternoon to discuss planned improvements to the reading room.</p>" ~
        "<p>Workers prepared a separate schedule for reopening the building after inspection by the town council.</p></article></main>";
    input.content = new Content([ContentPiece.own(cast(const(ubyte)[]) independent)]);
    auto multiple = runCompiledJob(input, plan);
    enforce(multiple.length == 3);
    foreach (i, marker; ["WATER NETWORK REPAIRS", "THREAD RESPONSE", "LIBRARY RENOVATION"]) {
        auto own = cast(string)multiple[i].payload.content.copy;
        enforce(multiple[i].kind == EventKind.emitted && multiple[i].isChild &&
            multiple[i].parentId == input.document.id && multiple[i].childOrdinal == i &&
            own.canFind(marker) && !own.canFind("UNRELATED CARD"));
        foreach (j, foreign; ["WATER NETWORK REPAIRS", "THREAD RESPONSE", "LIBRARY RENOVATION"])
            if (i != j) enforce(!own.canFind(foreign));
        auto ownSection = parseJSON(cast(string)multiple[i].payload.metadata.structuredSections[0].payload);
        enforce(ownSection["kind"].str == (i == 1 ? "discussion" : "article"));
    }

    // Distinct independent articles may each supply their own title,
    // explicit author and publication date. Keep source/parent metadata
    // unchanged and label only local evidence with original source index.
    string localMetadata = "<main><article itemscope itemtype='https://schema.org/NewsArticle'>" ~
        "<h1>County water report</h1><div itemprop='author' itemscope itemtype='https://schema.org/Person'>" ~
        "<span itemprop='name'>Water Reporter</span></div>" ~
        "<time itemprop='datePublished' datetime='2024-04-03'>Published 3 April 2024</time>" ~
        "<time itemprop='dateModified' datetime='2024-04-05'>Updated 5 April 2024</time>" ~
        "<p>Residents attended the public meeting and heard detailed testimony from engineers about water network repairs.</p>" ~
        "<p>The local council released the project timeline and explained how residents may contact the district office.</p></article>" ~
        "<article itemscope itemtype='https://schema.org/NewsArticle'><h1>Library renovation report</h1>" ~
        "<div itemprop='author' itemscope itemtype='https://schema.org/Person'><span itemprop='name'>Library Reporter</span></div>" ~
        "<time itemprop='dateModified' datetime='2025-05-06'>Updated 6 May 2025</time>" ~
        "<p>Library volunteers met on <time itemprop='datePublished' datetime='2025-05-04'>4 May</time> to discuss the planned reading room improvements.</p>" ~
        "<p>Workers prepared a separate schedule for reopening the building after inspection by the town council.</p></article></main>";
    import domain.document_metadata : StandardMetadataKey;
    auto localInput = input;
    localInput.content = new Content([ContentPiece.own(cast(const(ubyte)[]) localMetadata)]);
    localInput.metadata = localInput.metadata
        .withStandardField(StandardMetadataKey.title, "Publisher collection title", "source")
        .withStandardField(StandardMetadataKey.author, "Publisher collection author", "source");
    auto localEvents = runCompiledJob(localInput, plan);
    enforce(localEvents.length == 2);
    auto localSource = parseHtml(cast(const(ubyte)[]) localMetadata);
    enforce(localSource.isParsed);
    enforce(extractHtmlMetadata(localSource.tree).modifiedDate.status == "absent"); // Default unchanged.
    foreach (i, ref localEvent; localEvents) {
        enforce(localEvent.kind == EventKind.emitted && localEvent.payload.metadata.standardValue(
            StandardMetadataKey.title) == "Publisher collection title");
        enforce(localEvent.payload.metadata.standardValue(StandardMetadataKey.author) ==
            "Publisher collection author" && localEvent.payload.metadata.standardSourceStage(StandardMetadataKey.author) == "source");
        auto meta = parseJSON(cast(string)localEvent.payload.metadata.structuredSections[0].payload);
        auto evidence = meta["articleEvidence"];
        enforce(evidence["title"]["value"].str == (i == 0 ? "County water report" : "Library renovation report"));
        enforce(evidence["title"]["rule"].str == "visible:h1");
        enforce(localSource.tree.nodes[evidence["title"]["sourceNode"].integer].name == "h1");
        enforce(evidence["author"]["value"].str == (i == 0 ? "Water Reporter" : "Library Reporter"));
        enforce(evidence["author"]["rule"].str == "microdata:author-name");
        enforce(metadataAttribute(localSource.tree.nodes[evidence["author"]["sourceNode"].integer], "itemprop") == "name");
        import std.json : JSONType;
        if (i == 0) {
            enforce(evidence["publishedDate"]["value"].str == "2024-04-03");
            enforce(metadataAttribute(localSource.tree.nodes[evidence["publishedDate"]["sourceNode"].integer], "itemprop") == "datePublished");
        } else enforce(evidence["publishedDate"].type == JSONType.null_, "inline event date is not publication");
        enforce(evidence["modifiedDate"]["value"].str == (i == 0 ? "2024-04-05" : "2025-05-06"));
        enforce(evidence["modifiedDate"]["rule"].str == "microdata:dateModified");
        enforce(metadataAttribute(localSource.tree.nodes[evidence["modifiedDate"]["sourceNode"].integer], "itemprop") == "dateModified");
        enforce((cast(string)localEvent.payload.content.copy).canFind(i == 0 ? "Updated 5 April 2024" : "Updated 6 May 2025"));
    }

    // Strict modification evidence: reject invalid, ambiguous and local
    // timestamps; ignore prose and foreign structured-item event dates.
    import std.array : replace;
    import std.json : JSONType;
    foreach (replacement; [
        "<time itemprop='dateModified' datetime='2024-02-30'>Invalid date</time>",
        "<time itemprop='dateModified' datetime='2024-04-05T12:00'>Local time</time>",
        "<time itemprop='dateModified' datetime='2024-04-05'>Updated</time><time itemprop='dateModified' datetime='2024-04-06'>Conflicting update</time>",
        "<p>Quoted event <time itemprop='dateModified' datetime='2024-04-05'>time</time></p>",
        "<div itemscope itemtype='https://schema.org/Event'><time itemprop='dateModified' datetime='2024-04-05'>Event time</time></div>"
    ]) {
        auto changed = localMetadata.replace(
            "<time itemprop='dateModified' datetime='2024-04-05'>Updated 5 April 2024</time>", replacement);
        localInput.content = new Content([ContentPiece.own(cast(const(ubyte)[]) changed)]);
        auto changedEvents = runCompiledJob(localInput, plan);
        enforce(changedEvents.length == 2 && changedEvents[0].kind == EventKind.emitted);
        auto changedMeta = parseJSON(cast(string)changedEvents[0].payload.metadata.structuredSections[0].payload);
        enforce(changedMeta["articleEvidence"]["modifiedDate"].type == JSONType.null_);
        enforce(changedMeta["articleEvidence"]["publishedDate"]["value"].str == "2024-04-03");
    }

    // Exact body provenance is optional and retained by its own region.
    string explicitBody = "<article><p>The city council met to review the timetable for repairs and discussed access to public buildings with residents.</p></article>" ~
        "<section id='comments'><div class='comment' id='r'><div class='comment-author'><b class='fn'>Reader One</b></div>" ~
        "<div class='comment-content'><p>BODY REPLAY asks about the opening hours and the proposed timetable.</p></div></div></section>";
    foreach (bool explicitOnly; [true, false]) {
        auto fixture = explicitOnly ? explicitBody : explicitBody.replace(
            "<div class='comment-content'>",
            "<p>OTHER SUBSTANTIVE TEXT gives an independent explanation of the situation.</p><div class='comment-content'>");
        input.content = new Content([ContentPiece.own(cast(const(ubyte)[])fixture)]);
        auto bodyEvents = runCompiledJob(input, plan);
        enforce(bodyEvents.length == 2 && bodyEvents[1].kind == EventKind.emitted);
        auto bodyMeta = parseJSON(cast(string)bodyEvents[1].payload.metadata.structuredSections[0].payload);
        auto reply = bodyMeta["replies"].array[0];
        enforce(reply["body"].str.canFind("BODY REPLAY"));
        if (explicitOnly) {
            enforce(reply["bodySource"].type == JSONType.integer);
            auto source = parseHtml(cast(const(ubyte)[])fixture);
            enforce(source.isParsed && metadataAttribute(source.tree.nodes[reply["bodySource"].integer], "class") == "comment-content");
        } else enforce(reply["bodySource"].type == JSONType.null_ && reply["body"].str.canFind("OTHER SUBSTANTIVE TEXT"));
    }

    auto headerEvidence = explicitBody.replace(
        "<b class='fn'>Reader One</b>", "Correction: <b class='fn'>Reader One</b>");
    input.content = new Content([ContentPiece.own(cast(const(ubyte)[])headerEvidence)]);
    auto headerEvents = runCompiledJob(input, plan);
    enforce(headerEvents.length == 2 && headerEvents[1].kind == EventKind.emitted);
    auto headerMeta = parseJSON(cast(string)headerEvents[1].payload.metadata.structuredSections[0].payload);
    auto headerReply = headerMeta["replies"].array[0];
    enforce(headerReply["bodySource"].type == JSONType.null_ &&
        headerReply["body"].str.canFind("Correction:") && headerReply["body"].str.canFind("BODY REPLAY"));

    // A bold lead is boundary corroboration, not explicit author evidence.
    // Preserve the lead and reply content; record unknown author rather
    // than turn an editorial correction into an invented author.
    auto ambiguous = "<article><p>The council convened to announce the library reopening schedule and details of public maintenance works.</p>" ~
        "<section id='comments'><div id='r1' class='comment'><strong>Correction:</strong>" ~
        "<p>The public meeting happened on Friday rather than Thursday, according to the council's announcement.</p>" ~
        "</div></section></article>";
    input.content = new Content([ContentPiece.own(cast(const(ubyte)[]) ambiguous)]);
    auto ambiguity = runCompiledJob(input, plan);
    enforce(ambiguity.length == 2 && ambiguity[1].kind == EventKind.emitted);
    auto ambiguousSection = parseJSON(cast(string)ambiguity[1].payload.metadata.structuredSections[0].payload);
    auto ambiguousReply = ambiguousSection["replies"].array[0];
    import std.json : JSONType;
    enforce(ambiguousReply["author"].type == JSONType.null_ &&
        ambiguousReply["authorSource"].type == JSONType.null_ &&
        ambiguousReply["body"].str.canFind("Correction:") &&
        ambiguousReply["body"].str.canFind("public meeting"));
    // Unknown ordinary pages may use a visibly marked conservative fallback;
    // a known discussion cannot bypass omission through that fallback.
    string paragraph = "A substantive plain page reports a public meeting and independently established details. ";
    import std.array : replicate;
    string plain = "<main><div><p>" ~ paragraph.replicate(25) ~ "</p></div></main>";
    input.content = new Content([ContentPiece.own(cast(const(ubyte)[]) plain)]);
    auto fallback = runCompiledJob(input, plan);
    enforce(fallback.length == 1 && fallback[0].kind == EventKind.emitted);
    auto fallbackSection = parseJSON(cast(string)fallback[0].payload.metadata.structuredSections[0].payload);
    enforce(fallbackSection["selection"].str == "compatibility-fallback" &&
        fallbackSection["kind"].str == "other" &&
        fallbackSection["kindEvidence"].str == "unclassified-compatibility");
    // The content selector can explicitly prove the exact retained legacy
    // tree disjoint from recognized discussion boundaries. Rendering that
    // fallback must match legacy's normalization and root renderer.
    string disjoint = "<main><div class='entry-content'><p>" ~ paragraph.replicate(8) ~
        "</p><p>Residents monitor progress throughout the spring months.</p></div>" ~
        "<section class='comments'><p>Discussion is closed here.</p></section></main>";
    input.content = new Content([ContentPiece.own(cast(const(ubyte)[]) disjoint)]);
    auto disjointResult = runCompiledJob(input, plan);
    enforce(disjointResult.length == 1 && disjointResult[0].kind == EventKind.emitted);
    auto disjointMeta = parseJSON(cast(string)disjointResult[0].payload.metadata.structuredSections[0].payload);
    enforce(disjointMeta["selection"].str == "compatibility-fallback" &&
        disjointMeta["kind"].str == "other" &&
        disjointMeta["kindEvidence"].str == "unclassified-compatibility");
    auto legacyParsed = parseHtml(cast(const(ubyte)[]) disjoint);
    auto legacy = extractMainContentMarkdown(legacyParsed.tree);
    enforce(cast(string)disjointResult[0].payload.content.copy == legacy.markdown);
    enforce(!legacy.markdown.canFind("Discussion is closed"));
    auto omitSpec = parseJobJson(`{"version":3,"stages":[{"id":"semantic-v1",
        "implementation":"html-semantic-split","options":{"discussion-policy":"omit"},"filters":[]}]}`);
    auto omitPlan = compileJob(omitSpec);
    auto forum = "<main><div itemscope itemtype='https://schema.org/DiscussionForumPosting'>" ~
        "<h1>Standalone question</h1><p>" ~ paragraph ~ "</p>" ~
        "<div itemscope itemtype='https://schema.org/Comment'><p>" ~ paragraph ~ "</p></div></div></main>";
    input.content = new Content([ContentPiece.own(cast(const(ubyte)[]) forum)]);
    auto omitted = runCompiledJob(input, omitPlan);
    enforce(omitted.length == 1 && omitted[0].kind == EventKind.quarantined &&
        omitted[0].reason == "semanticNoRetainedRegions");
    // Omit only discussion/forum. Independently evidenced documentation
    // and listing regions remain typed children, with stable naming.
    auto docs = "<nav>ACCOUNT LINKS</nav><main><h1>Installation instructions</h1>" ~
        "<section><h2>Connect the sensor</h2><p>Attach the sensor to the available input socket and check that the indicator flashes before proceeding.</p>" ~
        "<pre><code>meter status --local</code></pre></section><section><h2>Record the result</h2>" ~
        "<p>Use the displayed measurement to enter the date and calibration values into the report after recording the sample.</p><ul><li>Check battery</li></ul></section></main>";
    auto listing = "<main><h1>Workshop schedule</h1><div>" ~
        "<a href='/one'><h2>Repair bicycles</h2><p>Saturday morning at the market</p></a>" ~
        "<a href='/two'><h2>Plant exchange</h2><p>Sunday afternoon at the gardens</p></a>" ~
        "<a href='/three'><h2>Book group</h2><p>Monday evening at the library</p></a></div></main>";
    foreach (i, fixture; [docs, listing]) {
        string kind = i == 0 ? "documentation" : "listing";
        input.content = new Content([ContentPiece.own(cast(const(ubyte)[]) fixture)]);
        auto retained = runCompiledJob(input, omitPlan);
        enforce(retained.length == 1 && retained[0].kind == EventKind.emitted &&
            retained[0].isChild && retained[0].payload.document.outputName.text ==
                input.document.outputName.text ~ ".semantic-v1-0-" ~ kind ~ ".md");
        auto meta = parseJSON(cast(string)retained[0].payload.metadata.structuredSections[0].payload);
        enforce(meta["kind"].str == kind && meta["selection"].str == "semantic" &&
            meta["kindEvidence"].str == "structural-inference");
        auto markdown = cast(string)retained[0].payload.content.copy;
        if (i == 0) enforce(markdown.canFind("meter status --local") &&
            markdown.canFind("Record the result") && !markdown.canFind("ACCOUNT LINKS"));
        else enforce(markdown.canFind("Repair bicycles") && markdown.canFind("Plant exchange") &&
            markdown.canFind("Book group"));
    }
    input.content = new Content([ContentPiece.own([cast(ubyte)0xff])]);
    auto malformed = runCompiledJob(input, plan);
    enforce(malformed.length == 1 && malformed[0].kind == EventKind.quarantined);

}

unittest {
    import composition.compiler : compileJob;
    import composition.job_executor : runCompiledJob;
    import domain.document : Document, SourceLocator;
    import domain.document_metadata : DocumentMetadata, StandardMetadataKey;
    import effects.html_metadata_annotate_stage : htmlMetadataAnnotateStageKeyV1,
        htmlMetadataAnnotateLicenseKeyV1;
    import effects.similarity_signature_annotate_stage : similaritySignatureSectionIdV1,
        decodeSimilaritySignaturePayload;
    import job.json : parseJobJson;
    import stages.contract : EventKind;
    import std.exception : enforce;

    auto spec = parseJobJson(`{"version":3,"stages":[
        {"id":"source-meta","implementation":"html-metadata-annotate","options":{},"filters":[]},
        {"id":"semantic-v1","implementation":"html-semantic-split","options":{},"filters":[]},
        {"id":"child-signature","implementation":"similarity-signature-annotate","options":{},"filters":[]}]}`);
    auto plan = compileJob(spec);
    auto root = Document(SourceLocator("synthetic", "fixture", "same-source.html"),
        OutputName("same-source.html"));
    auto run(string comment) {
        string html = `<html><head><title>Original Editorial Title</title>
        <meta name="author" content="Editorial Byline">
        <meta property="article:published_time" content="2024-04-03">
        <link rel="license" href="https://creativecommons.org/licenses/by/4.0/">
        </head><body><article><h1>Original Editorial Title</h1><div itemprop="articleBody">
        <p>The original council report independently records witnesses, documents and testimony
        about public works. A separately published response explains the process in detail.</p></div>
        <section class="comments"><div itemscope itemtype="https://schema.org/Comment">
        <span itemprop="author">Comment Author</span><p>` ~ comment ~ "</p></div></section></article></body></html>";
        return runCompiledJob(StageDocument(root, new Content([ContentPiece.own(cast(const(ubyte)[])html)])), plan);
    }
    auto first = run("A resident supports the revised library hours and asks about access.");
    auto second = run("Another reader disagrees entirely, discussing a new bus timetable and service.");
    enforce(first.length == 2 && second.length == 2);
    foreach (i; 0 .. 2) {
        enforce(first[i].kind == EventKind.emitted && second[i].kind == EventKind.emitted &&
            first[i].parentId == root.id && second[i].parentId == root.id &&
            first[i].payload.document.id == second[i].payload.document.id);
        foreach (metadata; [first[i].payload.metadata, second[i].payload.metadata]) {
            enforce(metadata.standardValue(StandardMetadataKey.title) == "Original Editorial Title" &&
                metadata.standardValue(StandardMetadataKey.author) == "Editorial Byline" &&
                metadata.standardValue(StandardMetadataKey.date) == "2024-04-03");
            foreach (key; [StandardMetadataKey.title, StandardMetadataKey.author, StandardMetadataKey.date])
                enforce(metadata.standardSourceStage(key) == htmlMetadataAnnotateStageKeyV1);
            bool hasLicense;
            foreach (entry; metadata.extensionFields)
                if (entry.key == htmlMetadataAnnotateLicenseKeyV1)
                    hasLicense = cast(string)entry.value == "https://creativecommons.org/licenses/by/4.0/" &&
                        entry.sourceStage == htmlMetadataAnnotateStageKeyV1;
            enforce(hasLicense);
        }
    }
    immutable(ubyte)[] signature(const ref DocumentMetadata metadata) {
        foreach (section; metadata.structuredSections)
            if (section.sectionId == similaritySignatureSectionIdV1)
                return section.payload;
        throw new Exception("missing child signature");
    }
    // Same root identity and editorial region, different attached comment:
    // compare actual bytes and canonical MinHash lane payload, not a proxy.
    enforce(first[0].payload.content.copy == second[0].payload.content.copy);
    auto articleSignature = signature(first[0].payload.metadata);
    enforce(articleSignature == signature(second[0].payload.metadata));
    enforce(decodeSimilaritySignaturePayload(articleSignature).hasKeys);
    enforce(first[1].payload.content.copy != second[1].payload.content.copy);
    auto discussionSignature = signature(first[1].payload.metadata);
    enforce(decodeSimilaritySignaturePayload(discussionSignature).hasKeys &&
        discussionSignature != signature(second[1].payload.metadata));
}

version (unittest) {
    import extraction.contracts : TextDocumentV1, ExtractionProvenanceV1;
    import extraction.port : ExtractionInputV1, ExtractorConfigurationV1,
        ConfiguredExtractorV1, ExtractorOptionsV1;

    // Fixture-only identity extractor. No new shipped HTML dispatch route
    // or routing behavior is introduced by this test.
    private TextDocumentV1 rawHtmlFixtureExtractor(ExtractionInputV1 input,
            immutable(ExtractorConfigurationV1)) pure {
        ubyte[] bytes;
        input.source.stream((const(ubyte)[] value) { bytes ~= value; });
        return TextDocumentV1.extractedOwned(input.document, bytes, input.detection,
            "raw-html-fixture", "raw-html-fixture:v1", [],
            ExtractionProvenanceV1(input.detection.outcome, input.routeName, input.source.size));
    }

    private ConfiguredExtractorV1 rawHtmlFixtureFactory(const ref ExtractorOptionsV1 options) {
        enforce(options.length == 0, "fixture takes no options");
        return ConfiguredExtractorV1(&rawHtmlFixtureExtractor);
    }
}

unittest {
    // V4's common stage compiler shares the V3 compiler, but the actual V4
    // routed executor has an exactly-one-root contract, not child fanout.
    import composition.dispatch_compiler : compileDispatchJobV1;
    import composition.dispatch_executor : runDispatchJobV1, DispatchExecutionFailureV1;
    import domain.document : Document, SourceLocator;
    import extraction.contracts : DetectionOutcomeV1;
    import extraction.port : ExtractorRegistrationV1, ExtractorRegistryV1, ExtractorResourcesV1;
    import job.dispatch_spec : DispatchActionKindV1, DispatchActionSpecV1,
        DispatchContainerSpecV1, DispatchDetectorSpecV1, DispatchJobSpecV1,
        DispatchOutcomeV1, DispatchRouteSpecV1, DispatchSpecV1;
    import job.spec : JobSpec, JobStageSpec;
    import std.algorithm.searching : canFind;
    import std.exception : collectException, enforce;

    ExtractorRegistryV1 extractors;
    extractors.add(ExtractorRegistrationV1("raw-html-fixture", "raw-html-fixture:v1",
        [DetectionOutcomeV1.html], ExtractorResourcesV1(1, 4096), null, &rawHtmlFixtureFactory));
    DispatchActionSpecV1[] actions;
    foreach (i; 0 .. cast(size_t) DispatchOutcomeV1.max + 1) {
        auto outcome = cast(DispatchOutcomeV1) i;
        if (outcome == DispatchOutcomeV1.html)
            actions ~= DispatchActionSpecV1.route(outcome, "html");
        else actions ~= DispatchActionSpecV1.policy(outcome, DispatchActionKindV1.reject, "not selected");
    }
    JobSpec common;
    common.stages = [JobStageSpec("semantic-v1", semanticSplitStageKeyV1)];
    auto spec = DispatchJobSpecV1(DispatchSpecV1(
        DispatchDetectorSpecV1(4096, 16, 8),
        DispatchContainerSpecV1(1024, 2048, 10, 2, 100),
        [DispatchRouteSpecV1("html", "raw-html-fixture")], actions), common);
    auto compiled = compileDispatchJobV1(spec, &extractors);
    auto doc = Document(SourceLocator("synthetic", "dispatch", "page.html"), OutputName("page.html"));
    string article = "<!DOCTYPE html><html><body><article><h1>Local Report</h1>" ~
        "<p>The council published new documents about local library repairs and the public hearing. Residents can examine those reports.</p>";
    string comments = "<section class='comments'><div itemscope itemtype='https://schema.org/Comment'>" ~
        "<p>The library meeting prompted public discussion of the proposed opening hours.</p></div></section>";
    foreach (attachedDiscussion; [false, true]) {
        auto html = article ~ (attachedDiscussion ? comments : "") ~ "</article></body></html>";
        auto root = StageDocument(doc, new Content([ContentPiece.own(cast(const(ubyte)[]) html)]));
        auto failure = collectException!DispatchExecutionFailureV1(
            runDispatchJobV1(root, compiled, "text/html", "page.html"));
        enforce(failure !is null && failure.phase == "common");
        enforce(failure.original.msg.canFind(attachedDiscussion ?
            "exactly one terminal event" : "must not split or derive a child"));
    }
}

unittest {
    import composition.compiler : compileJob;
    import composition.job_executor : runCompiledJob;
    import domain.document : Document, SourceLocator;
    import effects.similarity_signature_annotate_stage : similaritySignatureSectionIdV1,
        decodeSimilaritySignaturePayload;
    import job.json : parseJobJson;
    import stages.contract : EventKind;
    import std.algorithm.searching : canFind;
    import std.json : parseJSON;

    // Independent path uses the legacy selector, not the experimental
    // article choice. The article bytes, actual native MinHash and child
    // identity remain identical across changes to a proven thread.
    auto spec = parseJobJson(`{"version":3,"stages":[
        {"id":"reader","implementation":"html-discussion-split","options":{},"filters":[]},
        {"id":"signature","implementation":"similarity-signature-annotate","options":{},"filters":[]}]}`);
    auto plan = compileJob(spec);
    auto root = Document(SourceLocator("synthetic", "fixture", "reader-source"),
        OutputName("reader-source.html"));
    string editorial = `<html><body><main><h1>Independent reporting</h1>
        <p>The municipal library publishes its annual collection survey and upcoming schedule.
        The council will examine the findings at the quarterly meeting before a final decision.</p>
        <p>Residents contributed written feedback through the city consultation. Their quoted
        comments are part of this editorial reporting and should remain with the article.</p>
        </main>`;
    string closing = "</body></html>";
    auto run(string html) {
        return runCompiledJob(StageDocument(root,
            new Content([ContentPiece.own(cast(const(ubyte)[])html)])), plan);
    }
    string reply(string body) {
        return `<section class="comments"><div itemscope itemtype="https://schema.org/Comment">
        <span itemprop="author">Fixture Reader</span><p>` ~ body ~ "</p></div></section>";
    }
    auto noComments = run(editorial ~ closing);
    auto first = run(editorial ~ reply("READER FIRST discusses an unrelated schedule and additional service.") ~ closing);
    auto second = run(editorial ~ reply("READER SECOND provides significantly different details and requests.") ~ closing);
    assert(noComments.length == 1 && first.length == 2 && second.length == 2);
    foreach (ev; [noComments[0], first[0], second[0], first[1], second[1]]) {
        assert(ev.kind == EventKind.emitted && ev.isChild && ev.parentId == root.id);
    }
    auto legacy = extractMainContentMarkdown(parseHtml(cast(const(ubyte)[])(editorial ~ closing)).tree);
    assert(legacy.status == MainContentStatus.selected);
    assert(legacy.markdown == cast(string)noComments[0].payload.content.copy);
    assert(noComments[0].payload.content.copy == first[0].payload.content.copy);
    assert(first[0].payload.content.copy == second[0].payload.content.copy);
    assert(first[0].payload.document.id == second[0].payload.document.id);
    assert(first[1].payload.document.id == second[1].payload.document.id);
    assert((cast(string)first[0].payload.content.copy).canFind("written feedback"));
    auto signature(StageDocument d) {
        foreach (section; d.metadata.structuredSections)
            if (section.sectionId == similaritySignatureSectionIdV1)
                return section.payload;
        assert(0, "missing real similarity signature");
    }
    auto articleSignature = signature(first[0].payload);
    assert(decodeSimilaritySignaturePayload(articleSignature).hasKeys);
    assert(articleSignature == signature(noComments[0].payload) &&
        articleSignature == signature(second[0].payload));
    assert(signature(first[1].payload) != signature(second[1].payload));
    auto discussion = cast(string)first[1].payload.content.copy;
    assert(discussion.canFind("READER FIRST") && !discussion.canFind("Independent reporting"));
    foreach (section; first[1].payload.metadata.structuredSections)
        if (section.sectionId == semanticSplitSectionV1) {
            auto evidence = parseJSON(cast(string)section.payload);
            assert(evidence["kind"].str == "discussion");
            assert(evidence["replies"].array.length == 1);
            assert(evidence["replies"][0]["author"].str == "Fixture Reader");
            assert(section.sourceStage == discussionSplitStageKeyV1);
        }
}

unittest {
    import composition.compiler : compileJob;
    import composition.job_executor : runCompiledJob;
    import domain.document : Document, SourceLocator;
    import job.json : parseJobJson;
    import stages.contract : EventKind;
    import std.algorithm.searching : canFind;
    import std.json : parseJSON, JSONType;

    // A forum-only page is not an editorial document, but independently
    // typed NewsArticle.articleBody in retained JSON-LD is legitimate
    // editorial content even without a visible article DOM root.
    auto spec = parseJobJson(`{"version":3,"stages":[
        {"id":"reader","implementation":"html-discussion-split","options":{},"filters":[]}]}`);
    auto plan = compileJob(spec);
    auto document = Document(SourceLocator("synthetic", "fixture", "structured-news"),
        OutputName("structured-news.html"));
    enum article = "The municipal council independently published its report on the local library and the proposed timetable after examining records and testimony. " ~
        "The report describes the committee process, the published schedule, and the evidence gathered from several local residents during public consultations.";
    enum forum = `<section class="forum-thread"><article class="forum-post" id="a">
        <div class="message-user"><a class="username" href="/u">Fixture Reader</a></div>
        <div class="message-content">A resident presents a separate forum contribution discussing access and timing.</div>
        </article></section>`;
    string head(string ld) {
        return `<html><head><script type="application/ld+json">` ~ ld ~ "</script></head><body>";
    }
    auto run(string ld) {
        return runCompiledJob(StageDocument(document, new Content([
            ContentPiece.own(cast(const(ubyte)[])(head(ld) ~ forum ~ "</body></html>"))])), plan);
    }
    enum typed = `{"@context":"https://schema.org","@type":"NewsArticle","articleBody":"` ~ article ~ `"}`;
    enum faq = `{"@type":"FAQPage","mainEntity":{"acceptedAnswer":{"text":"FOREIGN FAQ ` ~ article ~ `"}}}`;
    enum howto = `{"@type":"HowTo","step":["FOREIGN HOWTO ` ~ article ~ `"]}`;
    enum unrelated = `{"@type":"DiscussionForumPosting","articleBody":"FOREIGN FORUM ` ~ article ~ `"}`;
    enum conflicting = `{"@type":["NewsArticle","Comment"],"articleBody":"FOREIGN CONFLICT ` ~ article ~ `"}`;
    enum foreignEntity = `{"@type":"Comment","mainEntity":` ~ typed ~ "}";
    enum foreignGraph = `{"@type":"Comment","@graph":[` ~ typed ~ "]}";
    enum forumGraph = `{"@type":"DiscussionForumPosting","@graph":[` ~ typed ~ "]}";
    enum mixedGraph = `{"@type":["WebPage","Comment"],"@graph":[` ~ typed ~ "]}";
    foreach (ld; [typed, `{"@graph":[` ~ typed ~ "," ~ faq ~ "," ~ howto ~ "]}",
            `{"@type":"WebPage","mainEntity":` ~ typed ~ "}",
            `{"@type":"WebPage","@graph":[` ~ typed ~ "]}"]) {
        auto events = run(ld);
        assert(events.length == 2 && events[0].kind == EventKind.emitted && events[1].kind == EventKind.emitted);
        auto legacy = extractMainContentMarkdown(parseHtml(cast(const(ubyte)[])(head(typed) ~ "</body></html>")).tree);
        assert(legacy.status == MainContentStatus.selectedStructuredData);
        assert(cast(string)events[1].payload.content.copy == legacy.markdown);
        assert(!(cast(string)events[0].payload.content.copy).canFind("municipal council"));
        assert(!(cast(string)events[1].payload.content.copy).canFind("Fixture Reader"));
        foreach (section; events[1].payload.metadata.structuredSections)
            if (section.sectionId == semanticSplitSectionV1) {
                auto evidence = parseJSON(cast(string)section.payload);
                assert(evidence["kind"].str == "other");
                assert(evidence["sourceRoot"].type == JSONType.null_);
            }
    }
    foreach (ld; [faq, howto, unrelated, conflicting, foreignEntity, foreignGraph, forumGraph, mixedGraph]) {
        auto events = run(ld);
        assert(events.length == 1 && events[0].kind == EventKind.emitted);
        assert(!(cast(string)events[0].payload.content.copy).canFind("FOREIGN"));
    }
}

// Explicit render options apply to compatibility article and owned discussion
// children. Keep identity/fingerprint invariant under reader changes within
// one option configuration; configuration changes are not identity promises.
unittest {
    import composition.compiler : compileJob;
    import composition.job_executor : runCompiledJob;
    import domain.document : Document, SourceLocator;
    import effects.similarity_signature_annotate_stage : similaritySignatureSectionIdV1, decodeSimilaritySignaturePayload;
    import job.json : parseJobJson;
    import stages.contract : EventKind;
    import std.algorithm.searching : canFind;
    auto spec = parseJobJson(`{"version":3,"stages":[{"id":"reader","implementation":"html-discussion-split","options":{"gfm-headerless-tables":true,"gfm-table-spans":true,"preserve-join-controls":true},"filters":[]},{"id":"measure","implementation":"similarity-signature-annotate","options":{},"filters":[]}]}`);
    auto plan = compileJob(spec);
    auto doc = Document(SourceLocator("synthetic", "fixture", "structure-reader"), OutputName("structure.html"));
    string article = `<article><h1>Local library timetable</h1><p>The library announced a revised schedule for repairs. The council reviewed the report and announced a consultation period. Residents may examine the published documents.</p>` ~
        "<p>Persian word می\u200cرود appears in editorial reporting with context.</p>" ~
        `<table><tr><th rowspan="2">Office</th><th>Hours</th></tr><tr><td>12:30</td></tr></table><table><tr><td>Route A</td><td>16:00</td></tr></table></article>`;
    string reader(string body) { return `<section class="comments"><div itemscope itemtype="https://schema.org/Comment"><span itemprop="author">Fixture Reader</span><p>` ~ body ~ "</p></div></section>"; }
    auto run(string html) { return runCompiledJob(StageDocument(doc, new Content([ContentPiece.own(cast(const(ubyte)[])html)])), plan); }
    auto first = run(article ~ reader("A reader said می\u200cرود and asked a question about hours."));
    auto second = run(article ~ reader("A different reader said می\u200cکند and raised another issue."));
    auto clean = run(article);
    assert(clean.length == 1 && first.length == 2 && second.length == 2);
    foreach (ev; [clean[0], first[0], first[1], second[0], second[1]]) assert(ev.kind == EventKind.emitted);
    auto html = parseHtml(cast(const(ubyte)[]) article);
    auto expected = extractMainContentMarkdown(html.tree, MarkdownRenderOptions(gfmHeaderlessTables:true,gfmTableSpans:true,preserveJoinControls:true));
    auto actual = cast(string)first[0].payload.content.copy;
    assert(actual == expected.markdown && first[0].payload.content.copy == clean[0].payload.content.copy && first[0].payload.content.copy == second[0].payload.content.copy);
    assert(actual.canFind("می\u200cرود") && actual.canFind("|  | 12:30 |") && actual.canFind("| Route A | 16:00 |") && actual.canFind("| | |\n|---|---|"));
    assert((cast(string)first[1].payload.content.copy).canFind("می\u200cرود"));
    auto signature(StageDocument d) {
        foreach (section; d.metadata.structuredSections)
            if (section.sectionId == similaritySignatureSectionIdV1) return section.payload;
        assert(0);
    }
    assert(decodeSimilaritySignaturePayload(signature(first[0].payload)).hasKeys);
    assert(signature(first[0].payload) == signature(second[0].payload) && signature(first[0].payload) == signature(clean[0].payload));
    assert(signature(first[1].payload) != signature(second[1].payload));
}

// Fused source annotation and mature split use the same parse and retain
// identical article and reader bytes; stage/child lineage remains new and
// explicit, rather than pretending to be the legacy compiled stage.
unittest {
    import composition.compiler : compileJob;
    import composition.job_executor : runCompiledJob;
    import domain.document : Document, SourceLocator;
    import domain.document_metadata : StandardMetadataKey;
    import job.json : parseJobJson;
    import stages.contract : EventKind;
    import std.exception : assertThrown;
    auto priorSpec = parseJobJson(`{"version":3,"stages":[{"id":"metadata","implementation":"html-metadata-annotate","options":{"source-url-from-record-key":true,"include-source-identity":true},"filters":[]},{"id":"reader","implementation":"html-discussion-split","options":{},"filters":[]}]}`);
    auto fusedSpec = parseJobJson(`{"version":3,"stages":[{"id":"owned","implementation":"html-ownership-split","options":{"annotate-source-metadata":true,"source-url-from-record-key":true,"include-source-identity":true},"filters":[]}]}`);
    auto illegal = parseJobJson(`{"version":3,"stages":[{"id":"owned","implementation":"html-ownership-split","options":{"include-source-identity":true},"filters":[]}]}`);
    assertThrown(compileJob(illegal));
    auto prior = compileJob(priorSpec), fused = compileJob(fusedSpec);
    auto root = Document(SourceLocator("synthetic", "fixture", "https://example.invalid/local"), OutputName("page.html"));
    string article = `<html lang="en"><head><title>Library report</title><link rel="canonical" href="/local"><meta name="author" content="Editorial Writer"></head><body><article><h1>Library report</h1><p>The library announced a revised timetable for its repairs and explained the schedule. The council invited residents to inspect the documents and attend the consultation.</p><p>Officials will publish the decision during the next public meeting and answer questions.</p></article>`;
    string comments(string body) { return `<section class="comments"><div itemscope itemtype="https://schema.org/Comment"><span itemprop="author">Reader</span><p>` ~ body ~ `</p></div></section>`; }
    foreach (reader; ["", comments("One reader asked for more information on the timetable."), comments("Another reader raised a different concern about access.")]) {
        auto html = article ~ reader ~ "</body></html>";
        auto input = StageDocument(root, new Content([ContentPiece.own(cast(const(ubyte)[]) html)]));
        auto a = runCompiledJob(input, prior), b = runCompiledJob(input, fused);
        assert(a.length == b.length && a.length == (reader.length ? 2 : 1));
        foreach (i; 0 .. a.length) {
            assert(a[i].kind == EventKind.emitted && b[i].kind == EventKind.emitted);
            assert(a[i].payload.content.copy == b[i].payload.content.copy);
            foreach (key; [StandardMetadataKey.title, StandardMetadataKey.author, StandardMetadataKey.url, StandardMetadataKey.date]) {
                assert(a[i].payload.metadata.hasStandardField(key) == b[i].payload.metadata.hasStandardField(key));
                if (a[i].payload.metadata.hasStandardField(key)) {
                    assert(a[i].payload.metadata.standardValue(key) == b[i].payload.metadata.standardValue(key));
                    assert(a[i].payload.metadata.standardSourceStage(key) == b[i].payload.metadata.standardSourceStage(key));
                }
            }
            assert(b[i].parentId == root.id && b[i].isChild);
        }
    }
}

unittest {
    import composition.compiler : compileJob;
    import composition.job_executor : runCompiledJob;
    import domain.document : Document, SourceLocator;
    import job.json : parseJobJson;
    import stages.contract : EventKind;
    import std.json : parseJSON;
    auto spec = parseJobJson(`{"version":3,"stages":[{"id":"owned","implementation":"html-ownership-split","options":{"include-region-evidence":true},"filters":[]}]}`);
    auto plainSpec = parseJobJson(`{"version":3,"stages":[{"id":"owned","implementation":"html-ownership-split","options":{},"filters":[]}]}`);
    auto plan = compileJob(spec), plain = compileJob(plainSpec);
    auto root = Document(SourceLocator("synthetic", "fixture", "ownership-table"), OutputName("page.html"));
    string article = `<article><h1>Library timetable</h1><p>The library announced a revised timetable for repairs and explained how the schedule will affect residents. The council invited written submissions before the next public meeting.</p><table><tr><th rowspan="2">Office</th><th>Hours</th></tr><tr><td>12:30</td></tr></table><p>Officials will publish the decision in the usual monthly report.</p></article>`;
    string reader = `<section class="comments"><div itemscope itemtype="https://schema.org/Comment"><span itemprop="author">Reader</span><p>A reader requested more information about the repairs.</p></div></section>`;
    auto input = StageDocument(root,new Content([ContentPiece.own(cast(const(ubyte)[])(article~reader))]));
    auto a = runCompiledJob(input, plain), b = runCompiledJob(input, plan);
    assert(a.length == 2 && b.length == 2);
    foreach(i;0..a.length) {
        assert(a[i].kind == EventKind.emitted && b[i].kind == EventKind.emitted);
        assert(a[i].payload.content.copy == b[i].payload.content.copy);
    }
    bool sawGrid, sawReader;
    foreach(s; b[0].payload.metadata.structuredSections) if(s.sectionId == ownershipRegionSectionV1) {
        auto evidence = parseJSON(cast(string)s.payload);
        assert(evidence["ownerRoot"].integer >= 0);
        auto anchors = evidence["tables"][0]["anchors"].array;
        assert(anchors.length == 3 && anchors[0]["declaredRowSpan"].integer == 2 && anchors[2]["column"].integer == 1);
        sawGrid = true;
    }
    foreach(s; b[1].payload.metadata.structuredSections) if(s.sectionId == ownershipRegionSectionV1) {
        auto evidence = parseJSON(cast(string)s.payload);
        assert(evidence["role"].str == "discussion" && evidence["tables"].array.length == 0);
        sawReader = true;
    }
    assert(sawGrid && sawReader);
}

// The old selector can choose a large hidden readonly republish control as
// primary. The new combined flags may replace only that exact winner within
// a strictly proven article owner and only with full inert payload retention.
unittest {
    import composition.compiler : compileJob;
    import composition.job_executor : runCompiledJob;
    import domain.document : Document, SourceLocator;
    import job.json : parseJobJson;
    import stages.contract : EventKind;
    import std.json : parseJSON;
    import std.algorithm.searching : canFind;
    string visible = `<h1>Visible editorial title</h1><p>VISIBLEMARKER the local council resumed the bridge replacement project after safety inspectors confirmed that its supporting foundations were intact. Engineers will restore the footpaths and bicycle lanes during construction and notify residents before every temporary closure.</p><p>Local officials consulted municipal records and residents before publishing a detailed timeline for the bridge repairs. The meeting minutes are available and the project manager will announce any schedule changes.</p>`;
    string raw, escaped;
    foreach (_; 0..100) {
        raw ~= "<p>UNIQUEMARKER the source provides separate republishing attribution and additional detail not present in the visible document.</p>";
        escaped ~= "&lt;p&gt;UNIQUEMARKER the source provides separate republishing attribution and additional detail not present in the visible document.&lt;/p&gt;";
    }
    string modal = `<div class="wp-block-fixture-republish-link"><div class="wp-block-fixture-republish-link__modal" role="dialog" aria-hidden="true"><textarea readonly>` ~ escaped ~ `</textarea></div></div>`;
    auto baselineSpec = parseJobJson(`{"version":3,"stages":[{"id":"owned","implementation":"html-ownership-split","options":{"include-alternates":true},"filters":[]}]}`);
    auto candidateSpec = parseJobJson(`{"version":3,"stages":[{"id":"owned","implementation":"html-ownership-split","options":{"include-alternates":true,"owned-editorial":true},"filters":[]}]}`);
    auto baseline = compileJob(baselineSpec), candidate = compileJob(candidateSpec);
    auto root = Document(SourceLocator("synthetic", "fixture", "protected-alternate"), OutputName("page.html"));
    auto input = StageDocument(root,new Content([ContentPiece.own(cast(const(ubyte)[])("<article>"~visible~modal~"</article>"))]));
    auto a=runCompiledJob(input,baseline), b=runCompiledJob(input,candidate);
    assert(a.length==1 && b.length==1 && a[0].kind==EventKind.emitted && b[0].kind==EventKind.emitted);
    assert((cast(string)a[0].payload.content.copy).canFind("UNIQUEMARKER"));
    auto actual=cast(string)b[0].payload.content.copy;
    assert(actual.canFind("VISIBLEMARKER") && !actual.canFind("UNIQUEMARKER"),actual);
    bool retained;
    foreach(s;b[0].payload.metadata.structuredSections) if(s.sectionId==alternateRepresentationSectionV1) {
        auto evidence=parseJSON(cast(string)s.payload);
        assert(evidence["representations"].array.length==1);
        assert(evidence["representations"][0]["payload"].str==raw);
        assert(evidence["routing"]["excludedControl"].integer==evidence["representations"][0]["sourceNode"].integer);
        retained=true;
    }
    assert(retained);

    // A sibling carrying independent text or a shell with an unrecognised
    // attribute must not be pruned by the alternate's authority.
    import std.array : replace;
    foreach (unsafeModal; [modal.replace("</textarea>","</textarea><p>Independent correction beside this control.</p>"),
            modal.replace("role=\"dialog\"", "role=\"dialog\" data-evidence=\"unclassified\"")]) {
        auto other = StageDocument(root,new Content([ContentPiece.own(cast(const(ubyte)[])("<article>"~visible~unsafeModal~"</article>"))]));
        auto previous = runCompiledJob(other,baseline), current = runCompiledJob(other,candidate);
        assert(previous.length==1 && current.length==1 && previous[0].kind==EventKind.emitted && current[0].kind==EventKind.emitted);
        assert(previous[0].payload.content.copy == current[0].payload.content.copy);
        foreach (section; current[0].payload.metadata.structuredSections)
            if (section.sectionId==alternateRepresentationSectionV1)
                assert("routing" !in parseJSON(cast(string)section.payload).object);
    }
}

// Generalized source-declared alternate evidence is opt-in and inert even
// if a hidden control could otherwise qualify as a legacy primary winner.
unittest {
    import composition.compiler : compileJob;
    import composition.job_executor : runCompiledJob;
    import domain.document : Document, SourceLocator;
    import job.json : parseJobJson;
    import stages.contract : EventKind;
    import std.json : parseJSON;
    import std.exception : assertThrown;
    auto invalid = parseJobJson(`{"version":3,"stages":[{"id":"owned","implementation":"html-ownership-split","options":{"generalize-alternates":true},"filters":[]}]}`);
    assertThrown(compileJob(invalid));
    auto priorSpec = parseJobJson(`{"version":3,"stages":[{"id":"owned","implementation":"html-ownership-split","options":{"include-alternates":true,"owned-editorial":true},"filters":[]}]}`);
    auto prior = compileJob(priorSpec);
    auto candidateSpec = parseJobJson(`{"version":3,"stages":[{"id":"owned","implementation":"html-ownership-split","options":{"include-alternates":true,"owned-editorial":true,"generalize-alternates":true},"filters":[]}]}`);
    auto candidate = compileJob(candidateSpec);
    string article = "<article id='post-42'><h1>Local library report</h1><p>The local library has introduced a revised schedule for maintenance and restoration of public facilities. Residents can review the timetable and send comments regarding access and temporary changes.</p><p>The council will publish a full written record of the consultation, and project managers will discuss the results at the next meeting.</p></article>";
    string raw, escaped;
    foreach (i; 0..100) {
        raw ~= "<p>Separate republishing source evidence from the publisher with additional contextual editorial attribution and a correction.</p>";
        escaped ~= "&lt;p&gt;Separate republishing source evidence from the publisher with additional contextual editorial attribution and a correction.&lt;/p&gt;";
    }
    string controls = "<div id='republication-tracker-tool-modal' style='display:none' role='dialog' aria-modal='true' aria-labelledby='republish-modal-label' data-postid='42'>" ~
        "<div id='republication-tracker-tool-modal-content' style='display:none'><h2 id='republish-modal-label'>Republish this article</h2>" ~
        "<textarea id='republication-tracker-tool-shareable-content' readonly>"~escaped~"</textarea></div></div>";
    auto root = Document(SourceLocator("synthetic","fixture","declared-evidence-only"), OutputName("page.html"));
    auto input = StageDocument(root,new Content([ContentPiece.own(cast(const(ubyte)[])("<main><header>"~controls~"</header>"~article~"</main>"))]));
    auto a = runCompiledJob(input,prior), b = runCompiledJob(input,candidate);
    assert(a.length==1 && b.length==1 && a[0].kind==EventKind.emitted && b[0].kind==EventKind.emitted);
    assert(a[0].payload.content.copy == b[0].payload.content.copy);
    bool retained;
    foreach (section;b[0].payload.metadata.structuredSections) if(section.sectionId==alternateRepresentationSectionV1) {
        const evidence = parseJSON(cast(string)section.payload);
        assert(evidence["representations"].array.length==1);
        assert(evidence["representations"][0]["payload"].str==raw);
        assert(evidence["representations"][0]["sourceOwnerEvidence"].str=="declaredPostIdentifier");
        assert("routing" !in evidence.object);
        retained=true;
    }
    assert(retained);
}

unittest {
    import composition.compiler : compileJob;
    import composition.job_executor : runCompiledJob;
    import domain.document : Document, SourceLocator;
    import job.json : parseJobJson;
    import stages.contract : EventKind;
    import std.algorithm.searching : canFind;
    import std.json : parseJSON;
    import std.exception : assertThrown;
    // Issue #681: `selectedContentTree` no longer prunes `th`/`td` cells by
    // boilerplate id/class substring matching (such as `id='header-ref'`), so
    // the baseline `owned-editorial` path already retains the complete table
    // without needing `repair-source-table-headers`. Keep compile-time option
    // validation and baseline-preservation checks here; unit-level coverage of
    // `repairSelectedTableHeadersFromFacts` on incomplete retained tables
    // remains live in `source/effects/html_owned_regions.d`.
    enum text = "The council published these independent observations following a review of the regional water infrastructure. Researchers collected measurements at designated locations over several weeks and submitted the results to the public meeting. ";
    enum table = "<table><thead><tr><th id='header-ref'>Measured year</th><th id='site'>Location</th></tr></thead><tbody><tr><td headers='header-ref'>2042</td><td headers='site'>North</td></tr></tbody></table>";
    enum page = "<article><div class='article-content'><p>" ~ text ~ text ~ "</p><p>" ~ text ~ text ~ "</p>" ~ table ~ "</div></article>";
    enum jobPrefix = "{\"version\":3,\"stages\":[{\"id\":\"owned\",\"implementation\":\"html-ownership-split\",\"options\":";
    enum jobSuffix = ",\"filters\":[]}]}";
    enum oldOpts = "{\"owned-editorial\":true,\"include-region-evidence\":true}";
    enum newOpts = "{\"owned-editorial\":true,\"include-region-evidence\":true,\"repair-source-table-headers\":true}";
    auto badSpec1=parseJobJson(jobPrefix ~ "{\"repair-source-table-headers\":true}" ~ jobSuffix);
    auto badSpec2=parseJobJson(jobPrefix ~ "{\"repair-source-table-headers\":true,\"owned-editorial\":true}" ~ jobSuffix);
    assertThrown(compileJob(badSpec1));
    assertThrown(compileJob(badSpec2));
    auto oldSpec=parseJobJson(jobPrefix ~ oldOpts ~ jobSuffix);
    auto newSpec=parseJobJson(jobPrefix ~ newOpts ~ jobSuffix);
    auto oldPlan = compileJob(oldSpec);
    auto newPlan = compileJob(newSpec);
    auto doc=Document(SourceLocator("synthetic","fixture","source-grid-repair"),OutputName("source-grid.html"));
    auto input=StageDocument(doc,new Content([ContentPiece.own(cast(const(ubyte)[])page)]));
    auto before=runCompiledJob(input,oldPlan);
    auto after=runCompiledJob(input,newPlan);
    assert(before.length==1 && before[0].kind==EventKind.emitted &&
        after.length==1 && after[0].kind==EventKind.emitted);
    auto beforeText=cast(string)before[0].payload.content.copy;
    auto afterText=cast(string)after[0].payload.content.copy;
    assert(beforeText.canFind("Measured year") && afterText.canFind("Measured year"));
    assert(beforeText == afterText);
    assert(beforeText.canFind("2042") && afterText.canFind("2042") && afterText.canFind(text[0..40]));
    string sectionPayload(const ref StageDocument d,string id) {
        foreach(ref s;d.metadata.structuredSections) if(s.sectionId==id) return cast(string)s.payload;
        return null;
    }
    auto oldGrid=parseJSON(sectionPayload(before[0].payload,ownershipRegionSectionV1));
    auto newGrid=parseJSON(sectionPayload(after[0].payload,ownershipRegionSectionV1));
    auto prior=parseJSON(sectionPayload(before[0].payload,semanticSplitSectionV1));
    auto repaired=parseJSON(sectionPayload(after[0].payload,semanticSplitSectionV1));
    assert(prior==repaired); // the selected source and role did not change
    assert(oldGrid==newGrid);
    assert(oldGrid["tables"][0]["status"].str=="complete");
    assert(oldGrid["tables"][0]["anchors"][0]["text"].str=="Measured year");
    assert(oldGrid["tables"][0]["anchors"][0]["header"].boolean);
}

unittest {
    import composition.compiler : compileJob;
    import composition.job_executor : runCompiledJob;
    import domain.document : Document, SourceLocator;
    import job.json : parseJobJson;
    import stages.contract : EventKind;
    import std.array : replace, replicate;
    import std.algorithm.searching : canFind;
    import std.json : parseJSON;
    import std.exception : assertThrown;
    enum text = "The engineers examined recorded water levels for several weeks after the regional safety consultation. ";
    enum second = "These separate explanatory notes belong to the document but are not part of the selected compatibility body. A different observer recorded additional context.";
    enum table = "<table><thead><tr><th>Depth</th><th>Count</th></tr></thead><tbody><tr><td>14</td><td>18</td></tr></tbody></table>";
    auto body = "<h1>Annual report</h1><ul><li>" ~ text.replicate(8) ~ "</li></ul><p>" ~ second ~ "</p>" ~ table;
    auto nativePage="<main>"~body~"</main>";
    auto columnPage="<div class='main_col'>"~body~"</div>";
    enum jobPrefix = "{\"version\":3,\"stages\":[{\"id\":\"owned\",\"implementation\":\"html-ownership-split\",\"options\":";
    enum jobSuffix = ",\"filters\":[]}]}";
    enum oldOpts = "{\"owned-editorial\":true,\"include-region-evidence\":true}";
    enum nativeOpts = "{\"owned-editorial\":true,\"include-region-evidence\":true,\"include-document-support\":true}";
    enum columnOpts = "{\"owned-editorial\":true,\"include-region-evidence\":true,\"include-document-support\":true,\"include-primary-column-support\":true}";
    auto invalid=parseJobJson(jobPrefix~"{\"include-document-support\":true}"~jobSuffix);
    auto invalidColumn=parseJobJson(jobPrefix~"{\"owned-editorial\":true,\"include-region-evidence\":true,\"include-primary-column-support\":true}"~jobSuffix);
    assertThrown(compileJob(invalid)); assertThrown(compileJob(invalidColumn));
    auto oldSpec=parseJobJson(jobPrefix~oldOpts~jobSuffix);
    auto nativeSpec=parseJobJson(jobPrefix~nativeOpts~jobSuffix);
    auto columnSpec=parseJobJson(jobPrefix~columnOpts~jobSuffix);
    auto oldPlan=compileJob(oldSpec); auto nativePlan=compileJob(nativeSpec); auto columnPlan=compileJob(columnSpec);
    auto doc=Document(SourceLocator("synthetic","fixture","document-support"),OutputName("document-support.html"));
    StageDocument input(string page) {
        return StageDocument(doc,new Content([ContentPiece.own(cast(const(ubyte)[])page)]));
    }
    string sectionPayload(const ref StageDocument d,string id) {
        foreach(ref s;d.metadata.structuredSections) if(s.sectionId==id) return cast(string)s.payload;
        return null;
    }
    foreach (i,page; [nativePage,columnPage]) {
        auto before=runCompiledJob(input(page),oldPlan);
        auto native=runCompiledJob(input(page),nativePlan);
        auto withColumn=runCompiledJob(input(page),columnPlan);
        assert(before.length==1 && native.length==1 && withColumn.length==1 &&
            before[0].kind==EventKind.emitted && native[0].kind==EventKind.emitted && withColumn[0].kind==EventKind.emitted);
        auto after=i==0?native:withColumn;
        if(i==0) assert(native[0].payload.content.copy==withColumn[0].payload.content.copy);
        if(i==1) assert(before[0].payload.content.copy==native[0].payload.content.copy);
        auto prior=cast(string)before[0].payload.content.copy;
        auto result=cast(string)after[0].payload.content.copy;
        assert(!prior.canFind("Depth") && result.canFind("Depth"));
        assert(result.canFind("recorded water levels") && !result.canFind("separate explanatory notes"));
        auto source=parseJSON(sectionPayload(after[0].payload,semanticSplitSectionV1));
        assert(source["kind"].str=="other" && source["selection"].str=="compatibility-fallback");
        auto evidence=parseJSON(sectionPayload(after[0].payload,ownershipRegionSectionV1));
        assert(evidence["role"].str=="other" && evidence["tables"].array.length==1 &&
            evidence["tables"][0]["status"].str=="complete" && evidence["tables"][0]["anchors"].array.length==4);
        foreach(inactive; [
            page.replace(table,"<div role='tabpanel'>"~table~"</div>"),
            page.replace(table,"<dialog open>"~table~"</dialog>"),
            page.replace(table,"<div popover>"~table~"</div>"),
            page.replace(table,"<div class='right-column'>"~table~"</div>"),
            page.replace(table,"<div class='related-content'>"~table~"</div>"),
            page.replace(table,"<div aria-label='Related content'>"~table~"</div>"),
            page.replace("<td>14</td>","<td><span role='checkbox'>14</span></td>")
        ]) {
            auto negativeBase=runCompiledJob(input(inactive),oldPlan);
            auto negative=runCompiledJob(input(inactive),columnPlan);
            assert(negativeBase.length==1 && negative.length==1 &&
                negativeBase[0].kind==EventKind.emitted && negative[0].kind==EventKind.emitted);
            assert(negativeBase[0].payload.content.copy==negative[0].payload.content.copy);
            assert(sectionPayload(negativeBase[0].payload,ownershipRegionSectionV1)==
                sectionPayload(negative[0].payload,ownershipRegionSectionV1));
        }
    }
}

unittest {
    import composition.compiler : compileJob;
    import job.json : parseJobJson;
    import std.exception : assertThrown;
    enum prefix = `{"version":3,"stages":[{"id":"owned","implementation":"html-ownership-split","options":`;
    enum suffix = `,"filters":[]}]}`;
    foreach (flag; ["recover-fragmented-editorial", "recover-unclassified-editorial",
            "repair-source-table-headers", "include-document-support", "include-primary-column-support",
            "generalize-alternates", "generalize-structured-alternates",
            "generalize-discussion", "reconcile-source-evidence",
            "corroborate-alternate-markup", "generalize-ui-controls", "generalize-conventional-discussion", "reconcile-owned-metadata",
            "recover-equivalent-editorial-ties", "recover-complete-native-list"]) {
        auto invalid = parseJobJson(prefix ~ "{\"" ~ flag ~ "\":true}" ~ suffix);
        assertThrown(compileJob(invalid));
        auto explicitOff = parseJobJson(prefix ~ "{\"" ~ flag ~ "\":false}" ~ suffix);
        compileJob(explicitOff); // false must not activate or require its predecessor
    }
}

// Combined unclassified recovery must preserve independently supported
// sibling table as well as the newly retained editorial fragments.
unittest {
    import composition.compiler : compileJob;
    import composition.job_executor : runCompiledJob;
    import domain.document : Document, SourceLocator;
    import job.json : parseJobJson;
    import stages.contract : EventKind;
    import std.algorithm.searching : canFind;
    import std.json : parseJSON;
    enum fixture = `<html lang="fa"><head><meta property="og:type" content="article"><meta property="og:title" content="River engineering update"></head><body><main><h1>River engineering update</h1><div><div><p>FIRST Council officials released the full engineering inspection on Monday. The bridge repair schedule requires continued monitoring over the next six months, and the public consultation will be held at the municipal hall before the budget is submitted.FIRST Council officials released the full engineering inspection on Monday. The bridge repair schedule requires continued monitoring over the next six months, and the public consultation will be held at the municipal hall before the budget is submitted.</p></div><div><p>SECOND The construction engineer explained the design to residents in a separate briefing. The selected material minimizes maintenance costs and preserves pedestrian access during the rainy season, with two temporary pedestrian routes to be clearly marked by the contractor.</p></div><div><p>THIRD Several residents described a different concern about work at night. The procurement plan will include limits on operating hours near the school and hospital and publish updated progress measurements after each scheduled site visit.</p></div><div><p>FOURTH The public record also documents a follow-up meeting with the local transport board. The independent inspectors will maintain an open log of corrective actions and the full project documentation will remain available for review at the library.</p></div></div><table><thead><tr><th>Depth</th><th>Count</th></tr></thead><tbody><tr><td>14</td><td>18</td></tr></tbody></table></main></body></html>`;
    enum prefix = `{"version":3,"stages":[{"id":"owned","implementation":"html-ownership-split","options":{"owned-editorial":true,"include-region-evidence":true`;
    enum suffix = `},"filters":[]}]}`;
    auto root=Document(SourceLocator("synthetic","fixture","composed-support"),OutputName("page.html"));
    auto input=StageDocument(root,new Content([ContentPiece.own(cast(const(ubyte)[])fixture)]));
    auto execute(string flags) {
        auto spec=parseJobJson(prefix~flags~suffix);
        auto job=compileJob(spec);
        return runCompiledJob(input,job);
    }
    auto a=execute(`,"recover-unclassified-editorial":true`);
    auto c=execute(`,"include-document-support":true`);
    auto combined=execute(`,"recover-unclassified-editorial":true,"include-document-support":true`);
    assert(a.length==1 && c.length==1 && combined.length==1 &&
        a[0].kind==EventKind.emitted && c[0].kind==EventKind.emitted && combined[0].kind==EventKind.emitted);
    auto aText=cast(string)a[0].payload.content.copy;
    auto cText=cast(string)c[0].payload.content.copy;
    auto bothText=cast(string)combined[0].payload.content.copy;
    assert(aText.canFind("FOURTH") && !aText.canFind("Depth"));
    assert(!cText.canFind("FOURTH") && cText.canFind("Depth"));
    assert(bothText.canFind("FIRST") && bothText.canFind("SECOND") && bothText.canFind("THIRD") &&
        bothText.canFind("FOURTH") && bothText.canFind("Depth") && bothText.canFind("Count"));
    bool grid;
    foreach (ref section;combined[0].payload.metadata.structuredSections)
        if (section.sectionId==ownershipRegionSectionV1) {
            auto evidence=parseJSON(cast(string)section.payload);
            assert(evidence["role"].str=="other" && evidence["tables"].array.length==1);
            assert(evidence["tables"][0]["status"].str=="complete" &&
                evidence["tables"][0]["anchors"].array.length==4);
            grid=true;
        }
    assert(grid);
}

unittest {
    import composition.compiler : compileJob;
    import composition.job_executor : runCompiledJob;
    import domain.document : Document, SourceLocator;
    import job.json : parseJobJson;
    import stages.contract : EventKind;
    import std.array : replace, replicate;
    import std.algorithm.searching : canFind;
    import std.json : parseJSON;
    import std.exception : assertThrown;
    enum text="The engineers examined recorded water levels for several weeks after the regional safety consultation. ";
    enum second="These separate explanatory notes belong to the document but are not part of the selected compatibility body. A different observer recorded additional context.";
    enum table="<table><tbody><tr><th scope='col'>&nbsp;</th><th scope='col'>Depth</th><th scope='col'>Count</th></tr>"~
        "<tr><th scope='row'>North</th><td>14</td><td>18</td><td></td></tr>"~
        "<tr><th scope='row'>South</th><td>17</td><td>21</td></tr></tbody></table>";
    auto body="<h1>Annual report</h1><ul><li>"~text.replicate(8)~"</li></ul><p>"~second~"</p>"~table;
    auto page="<main>"~body~"</main>";
    enum prefix="{\"version\":3,\"stages\":[{\"id\":\"owned\",\"implementation\":\"html-ownership-split\",\"options\":";
    enum suffix=",\"filters\":[]}]}";
    enum oldopts="{\"owned-editorial\":true,\"include-region-evidence\":true,\"include-document-support\":true,\"include-primary-column-support\":true}";
    enum newopts="{\"owned-editorial\":true,\"include-region-evidence\":true,\"include-document-support\":true,\"include-primary-column-support\":true,\"include-scoped-header-row-support\":true}";
    auto invalid=parseJobJson(prefix~"{\"include-scoped-header-row-support\":true}"~suffix);
    assertThrown(compileJob(invalid));
    auto oldSpec=parseJobJson(prefix~oldopts~suffix); auto newSpec=parseJobJson(prefix~newopts~suffix);
    auto old=compileJob(oldSpec);auto candidate=compileJob(newSpec);
    auto doc=Document(SourceLocator("synthetic","fixture","scoped-header-support"),OutputName("scoped.html"));
    StageDocument input(string source) {
        return StageDocument(doc,new Content([ContentPiece.own(cast(const(ubyte)[])source)]));
    }
    string sectionPayload(const ref StageDocument d,string id) {
        foreach(ref s;d.metadata.structuredSections) if(s.sectionId==id) return cast(string)s.payload;
        return null;
    }
    auto a=runCompiledJob(input(page),old);auto b=runCompiledJob(input(page),candidate);
    assert(a.length==1 && b.length==1 && a[0].kind==EventKind.emitted && b[0].kind==EventKind.emitted);
    assert(!(cast(string)a[0].payload.content.copy).canFind("Depth") &&
        (cast(string)b[0].payload.content.copy).canFind("Depth"));
    auto role=parseJSON(sectionPayload(b[0].payload,semanticSplitSectionV1));
    assert(role["kind"].str=="other" && role["selection"].str=="compatibility-fallback");
    auto grid=parseJSON(sectionPayload(b[0].payload,ownershipRegionSectionV1))["tables"][0];
    assert(grid["status"].str=="complete" && grid["rows"].integer==3 &&
        grid["columns"].integer==4 && grid["anchors"].array.length==10);
    foreach(bad; [
        page.replace("<main>","<div class='main_col'>").replace("</main>","</div>"),
        page.replace(table,"<section role='tabpanel'>"~table~"</section>"),
        page.replace(table,"<dialog open>"~table~"</dialog>"),
        page.replace(table,"<div class='related-content'>"~table~"</div>"),
        page.replace("<td></td>","<td>Unlabelled substantive data</td>"),
        page.replace("<th scope='col'>Depth</th>","<th>Depth</th>")
    ]) {
        auto before=runCompiledJob(input(bad),old);auto after=runCompiledJob(input(bad),candidate);
        assert(before.length==1 && after.length==1 &&
            before[0].kind==EventKind.emitted && after[0].kind==EventKind.emitted);
        assert(before[0].payload.content.copy==after[0].payload.content.copy &&
            sectionPayload(before[0].payload,ownershipRegionSectionV1)==
            sectionPayload(after[0].payload,ownershipRegionSectionV1));
    }
}

// Package recovery helpers must also activate on real compiled V3 stage
// jobs. The source region stays unclassified; no provenance promotion is
// justified by duplicate equivalence or list completeness.
unittest {
    import composition.compiler : compileJob;
    import composition.job_executor : runCompiledJob;
    import domain.document : Document, SourceLocator;
    import job.json : parseJobJson;
    import stages.contract : EventKind;
    import std.algorithm.searching : canFind;
    import std.json : parseJSON;
    enum prefix = `{"version":3,"stages":[{"id":"owned","implementation":"html-ownership-split","options":{"owned-editorial":true,"include-region-evidence":true`;
    enum suffix = `},"filters":[]}]}`;
    auto baseSpec = parseJobJson(prefix ~ suffix);
    auto tieSpec = parseJobJson(prefix ~ `,"recover-equivalent-editorial-ties":true` ~ suffix);
    auto listSpec = parseJobJson(prefix ~ `,"recover-complete-native-list":true` ~ suffix);
    auto base = compileJob(baseSpec);
    auto tiePlan = compileJob(tieSpec);
    auto listPlan = compileJob(listSpec);
    auto doc = Document(SourceLocator("synthetic","fixture","post-editorial"),OutputName("page.html"));
    StageDocument input(string source) {
        return StageDocument(doc,new Content([ContentPiece.own(cast(const(ubyte)[])source)]));
    }
    string role(const ref StageDocument d) {
        foreach(ref s;d.metadata.structuredSections)
            if(s.sectionId==semanticSplitSectionV1) return parseJSON(cast(string)s.payload)["kind"].str;
        return null;
    }
    enum title="Municipal infrastructure review";
    enum head="<title>"~title~" _ Public Record</title><meta name='description' content='"~title~"'>"~
        "<meta name='publishdate' content='2026-12-05'>";
    enum first="First, the independent engineering team presented the preliminary cost estimates to residents. "~
        "The minutes contain the detailed schedule and the date for a follow-up public hearing. "~
        "The report is available for review at the local archive.";
    enum second="Second, residents asked how the proposed repairs would affect the surrounding neighborhood. "~
        "The committee will discuss traffic access, school schedules and the timetable for public updates. "~
        "Additional observations will be recorded in the next engineering inspection.";
    enum body="<div class='document-copy'><p>"~first~"</p><p>"~second~"</p></div>";
    enum page="<html lang='en'><head>"~head~"</head><body><div><form method='post' action='/print'><h1>"~title~
        "</h1>"~body~"<textarea name='request'></textarea></form></div><section><h2>"~title~"</h2>"~body~"</section></body></html>";
    auto prior=runCompiledJob(input(page),base);
    auto tied=runCompiledJob(input(page),tiePlan);
    assert(prior.length==1 && prior[0].kind!=EventKind.emitted);
    assert(tied.length==1 && tied[0].kind==EventKind.emitted && role(tied[0].payload)=="other");
    auto tieText=cast(string)tied[0].payload.content.copy;
    assert(tieText.canFind("First,") && tieText.canFind("Second,") &&
        tieText.canFind("local archive.") && tieText.canFind("engineering inspection."));
    enum zhTitle="社区道路工程进度公告";
    enum zhFirst="市民代表在公开会议上讨论道路工程进度，工程团队公布阶段性检查记录和后续工作安排。";
    enum zhSecond="有关部门将继续记录现场测量结果，并在完成临时设施设置后更新交通组织方案。";
    enum zhThird="公共会议记录明确列出了各项工程的职责、审查程序与预计完成时间，后续报告会向社区公开。";
    enum listPage="<html lang='zh'><head><meta property='og:type' content='article'><meta property='og:title' content='"~
        zhTitle~"'></head><body><form><div><h3>"~zhTitle~"</h3><div><p><span><ol><li>"~
        zhFirst~zhFirst~zhFirst~"</li><li>"~zhSecond~zhSecond~zhSecond~"</li><li>"~zhThird~zhThird~
        "</li></ol></span></p></div></div></form></body></html>";
    auto incomplete=runCompiledJob(input(listPage),base);
    auto complete=runCompiledJob(input(listPage),listPlan);
    assert(incomplete.length==1 && incomplete[0].kind==EventKind.emitted);
    assert(complete.length==1 && complete[0].kind==EventKind.emitted && role(complete[0].payload)=="other");
    auto oldText=cast(string)incomplete[0].payload.content.copy;
    auto newText=cast(string)complete[0].payload.content.copy;
    assert(!oldText.canFind(zhSecond) || !oldText.canFind(zhThird));
    assert(newText.canFind(zhFirst) && newText.canFind(zhSecond) && newText.canFind(zhThird));
}


unittest {
    import composition.compiler : compileJob;
    import composition.job_executor : runCompiledJob;
    import domain.document : Document, SourceLocator;
    import job.json : parseJobJson;
    import std.array : replicate, replace;
    import std.base64 : Base64;
    import std.algorithm.searching : canFind;
    import std.json : parseJSON;
    import stages.contract : EventKind;
    import std.exception : assertThrown;
    enum prefix=`{"version":3,"stages":[{"id":"owned","implementation":"html-ownership-split","options":`;
    enum suffix=`,"filters":[]}]}`;
    auto invalid=parseJobJson(prefix~`{"recover-source-lazy-images":true}`~suffix);
    assertThrown(compileJob(invalid));
    auto baselineSpec=parseJobJson(prefix~`{"owned-editorial":true,"include-region-evidence":true}`~suffix);
    auto candidateSpec=parseJobJson(prefix~`{"owned-editorial":true,"include-region-evidence":true,"recover-source-lazy-images":true}`~suffix);
    auto baseline=compileJob(baselineSpec);auto candidate=compileJob(candidateSpec);
    enum svg="<svg xmlns='http://www.w3.org/2000/svg' width='1' height='1'></svg>";
    string placeholder="data:image/svg+xml;base64,"~Base64.encode(cast(const(ubyte)[])svg).idup;
    enum target="https://example.invalid/large.png";
    auto img="<img class='lazyload' src='"~placeholder~"' data-src='"~target~"' data-srcset='https://example.invalid/small.png 100w, "~target~" 900w' alt='Editorial photograph'>";
    enum prose="County officials examined the regional water safety report and consulted residents about the findings. ";
    auto body="<h1>Water safety</h1><p>"~prose.replicate(5)~"</p><figure>"~img~"<figcaption>Editorial photograph</figcaption></figure><p>"~prose.replicate(4)~"</p>";
    auto page="<main><article>"~body~"</article></main>";
    auto doc=Document(SourceLocator("synthetic","fixture","lazy-image"),OutputName("lazy.html"));
    StageDocument input(string markup) { return StageDocument(doc,new Content([ContentPiece.own(cast(const(ubyte)[])markup)])); }
    string evidence(const ref StageDocument d) {
        foreach(ref s;d.metadata.structuredSections) if(s.sectionId==ownershipRegionSectionV1) return cast(string)s.payload;
        return null;
    }
    auto old=runCompiledJob(input(page),baseline);
    auto recovered=runCompiledJob(input(page),candidate);
    assert(old.length==1 && recovered.length==1 && old[0].kind==EventKind.emitted && recovered[0].kind==EventKind.emitted);
    assert(!(cast(string)old[0].payload.content.copy).canFind(target));
    assert((cast(string)recovered[0].payload.content.copy).canFind(target));
    auto a=parseJSON(evidence(old[0].payload)); auto b=parseJSON(evidence(recovered[0].payload));
    auto refs=b["lazyImageReferences"].array;
    assert(refs.length==1 && refs[0]["target"].str==target && refs[0]["placeholder"].str==placeholder && refs[0]["matchedWidth"].integer==900);
    b.object.remove("lazyImageReferences");
    assert(a==b);
    auto concordant=runCompiledJob(input(page.replace("<article>","<article role='article'>")),candidate);
    assert(concordant.length==1 && concordant[0].kind==EventKind.emitted &&
        (cast(string)concordant[0].payload.content.copy).canFind(target));
    foreach (negative;[
        page.replace("lazyload","unknown-loader"), page.replace(" 900w"," 100w"),
        page.replace("<figure>","<figure hidden>"), page.replace("<figure>","<figure class='related-content'>"),
        page.replace("<figure>","<figure class='messageList'>"),
        page.replace("<figure>","<figure class='commentlist'>"),
        page.replace("<figure>","<figure class='right_column'>"),
        page.replace("<figure>","<figure aria-label='Related reports'>"),
        page.replace("<figure>","<figure id='wp-block-comments'>"),
        page.replace("<figure>","<figure aria-label='Right column'>"),
        page.replace("<figure>","<figure aria-controls='some-panel'>"),
        page.replace("<figure>","<div role='article'><figure>").replace("</figure>","</figure></div>"),
        page.replace("<figure>","<figure aria-label='Reader replies'>"),
        page.replace("<figure>","<div aria-label='Reader replies'><figure>").replace("</figure>","</figure></div>"),
        page.replace("<figure>","<figure><article>").replace("</figure>","</article></figure>"),
        page.replace("<article>","<div>").replace("</article>","</div>"),
        page.replace("<figure>","<figure itemscope itemtype='https://schema.org/Product'>")
    ]) {
        auto x=runCompiledJob(input(negative),baseline); auto y=runCompiledJob(input(negative),candidate);
        assert(x.length==y.length);
        foreach(i,ref event;x) {
            assert(event.kind==y[i].kind);
            if(event.kind==EventKind.emitted) {
                assert(event.payload.content.copy==y[i].payload.content.copy);
                assert(evidence(event.payload)==evidence(y[i].payload));
            }
        }
    }
}

unittest {
    // Regression tests for #682 wire consistency:
    // (2) alternate-representations:v1 version string, (5) replies[].body excluding <time> metadata labels.
    import composition.compiler : compileJob;
    import composition.job_executor : runCompiledJob;
    import domain.document : Document, SourceLocator;
    import job.json : parseJobJson;
    import std.algorithm.searching : canFind;
    import std.array : replicate;
    import std.json : JSONType, parseJSON;
    import stages.contract : EventKind;

    auto doc = Document(SourceLocator("synthetic", "fixture", "wire-682"), OutputName("wire.html"));
    StageDocument makeInput(string markup) {
        return StageDocument(doc, new Content([ContentPiece.own(cast(const(ubyte)[]) markup)]));
    }
    string sectionOf(const ref StageDocument d, string id) {
        foreach (ref s; d.metadata.structuredSections)
            if (s.sectionId == id) return cast(string) s.payload;
        return null;
    }

    enum articleBody = `<article><p>The city council met to review the public timetable and discuss access to civic facilities with residents across the district.</p>` ~
        `<p>Commissioners presented updated engineering measurements and invited written questions about maintenance schedules for the upcoming quarter.</p></article>`;

    // (2) alternate-representations:v1 carries section-ID string version on both full and status-only payloads.
    auto altSpec = parseJobJson(
        `{"version":3,"stages":[{"id":"owned","implementation":"html-ownership-split","options":{"include-alternates":true},"filters":[]}]}`);
    auto altPlan = compileJob(altSpec);
    auto altEvents = runCompiledJob(makeInput(articleBody ~
        `<div class="republish-popup"><textarea>&lt;p&gt;The city council met to review the public timetable and discuss access to civic facilities with residents across the district.&lt;/p&gt;</textarea></div>`), altPlan);
    assert(altEvents.length == 1 && altEvents[0].kind == EventKind.emitted);
    auto altJson = parseJSON(sectionOf(altEvents[0].payload, alternateRepresentationSectionV1));
    assert(altJson["version"].type == JSONType.string &&
        altJson["version"].str == alternateRepresentationSectionV1);

    // (5) semantic-document:v1 replies[].body must exclude <time> metadata labels (e.g. "edited")
    // consistently with discussion-graph:v1 explicitBody, while keeping inline <time> inside prose.
    auto graphSpec = parseJobJson(
        `{"version":3,"stages":[{"id":"owned","implementation":"html-ownership-split","options":{"include-discussion-graph":true},"filters":[]}]}`);
    auto graphPlan = compileJob(graphSpec);
    enum threadHtml = articleBody ~
        `<section class="comments">` ~
        `<div id="r1" itemscope itemtype="https://schema.org/Comment">` ~
        `<span itemprop="author">Fixture Reader</span>` ~
        `<time itemprop="datePublished" datetime="2026-02-01T09:00:00Z">February 1</time>` ~
        `<time itemprop="dateModified" datetime="2026-02-02T09:00:00Z">edited</time>` ~
        `<p itemprop="text">The original reader explains the timetable and asks about the next meeting.</p>` ~
        `<div id="r2" data-parent-id="r1" itemscope itemtype="https://schema.org/Comment">` ~
        `<span itemprop="author">Fixture Child</span>` ~
        `<time itemprop="datePublished" datetime="2026-02-03T10:00:00Z">February 3</time>` ~
        `<p itemprop="text">The child answers and notes <time itemprop="dateModified" datetime="2026-02-04">February 4</time> in prose.</p>` ~
        `</div></div></section>`;
    auto threadEvents = runCompiledJob(makeInput(threadHtml), graphPlan);
    assert(threadEvents.length == 2 && threadEvents[1].kind == EventKind.emitted);
    auto semJson = parseJSON(sectionOf(threadEvents[1].payload, semanticSplitSectionV1));
    auto dgJson = parseJSON(sectionOf(threadEvents[1].payload, discussionGraphSectionV1));
    auto semReplies = semJson["replies"].array;
    auto dgVertices = dgJson["vertices"].array;
    assert(semReplies.length == 2 && dgVertices.length == 2);
    assert(!semReplies[0]["body"].str.canFind("edited"));
    assert(semReplies[0]["body"].str == dgVertices[0]["explicitBody"].str);
    assert(semReplies[1]["body"].str.canFind("February 4"));
    assert(semReplies[1]["body"].str == dgVertices[1]["explicitBody"].str);

    // Also when bodySource is null (due to non-metadata sibling text outside the body),
    // <time> metadata labels must still be excluded from replies[].body.
    enum unresolvedHtml = articleBody ~
        `<section class="comments"><div class="comment" id="u1">` ~
        `<div class="comment-author">Fixture Reader</div>` ~
        `<div class="comment-meta"><time itemprop="datePublished" datetime="2026-02-01">Feb 1</time>` ~
        `<time itemprop="dateModified" datetime="2026-02-02">edited</time><strong>Note: updated</strong></div>` ~
        `<div class="comment-content"><p>The original reader explains the timetable and asks about the next meeting.</p></div>` ~
        `</div></section>`;
    auto unresolvedEvents = runCompiledJob(makeInput(unresolvedHtml), graphPlan);
    assert(unresolvedEvents.length == 2 && unresolvedEvents[1].kind == EventKind.emitted);
    auto uReply = parseJSON(sectionOf(unresolvedEvents[1].payload, semanticSplitSectionV1))["replies"].array[0];
    assert(uReply["bodySource"].type == JSONType.null_);
    assert(uReply["body"].str.canFind("Note: updated"));
    assert(!uReply["body"].str.canFind("edited"));
    assert(!uReply["body"].str.canFind("Feb 1"));

    // (1) child:v1: IDs depend only on (parentId, stageId, ordinal), not on the option profile.
    auto plainSpec = parseJobJson(
        `{"version":3,"stages":[{"id":"owned","implementation":"html-ownership-split","options":{},"filters":[]}]}`);
    auto richSpec = parseJobJson(
        `{"version":3,"stages":[{"id":"owned","implementation":"html-ownership-split","options":{"owned-editorial":true,"include-region-evidence":true,"include-alternates":true},"filters":[]}]}`);
    auto plainPlan = compileJob(plainSpec);
    auto richPlan = compileJob(richSpec);
    auto plainEvents = runCompiledJob(makeInput(articleBody), plainPlan);
    auto richEvents = runCompiledJob(makeInput(articleBody), richPlan);
    assert(plainEvents.length == 1 && richEvents.length == 1 &&
        plainEvents[0].kind == EventKind.emitted && richEvents[0].kind == EventKind.emitted);
    auto expectedChildId = Document.derivedChild(doc, "owned", 0, OutputName("ignored.md")).id;
    assert(plainEvents[0].payload.document.id == expectedChildId);
    assert(richEvents[0].payload.document.id == expectedChildId);
    assert(sectionOf(plainEvents[0].payload, ownershipRegionSectionV1) is null);
    assert(sectionOf(richEvents[0].payload, ownershipRegionSectionV1).length != 0);

    // (3) Pin all status-only shapes across ownership-region:v1, alternate-representations:v1, and discussion-graph:v1.
    import stages.contract : PassMode, ResourceDeclaration, StageDeclaration, runStage;
    auto probeDecl = StageDeclaration("owned", PassMode.resumable, ResourceDeclaration(1, 1024));
    auto parsedArticle = parseHtml(cast(const(ubyte)[]) articleBody);
    assert(parsedArticle.isParsed);
    const articleTree = parsedArticle.tree;
    auto articleFacts = analyzeSemanticHtml(articleTree);
    auto articleBlocks = extractSemanticBlocks(articleTree);
    assert(!articleBlocks.abstained && articleBlocks.regions.length == 1);

    // ownership-region:v1 -> no-source-map
    auto noMapRes = runStage([makeInput(articleBody)], probeDecl,
        (StageDocument d) => splitRegions(d, articleBlocks, true, null,
            ownershipSplitStageKeyV1, MarkdownRenderOptions.init, null, null, true));
    assert(noMapRes.events.length == 1 && noMapRes.events[0].kind == EventKind.emitted);
    assert(sectionOf(noMapRes.events[0].payload, ownershipRegionSectionV1) ==
        `{"version":"ownership-region:v1","status":"no-source-map"}`);

    // ownership-region:v1 -> invalid-source-map
    auto badMapBlocks = articleBlocks;
    badMapBlocks.regions = articleBlocks.regions.dup;
    badMapBlocks.regions[0].sourceNodes = articleBlocks.regions[0].sourceNodes.dup;
    badMapBlocks.regions[0].sourceNodes[0] = 99999;
    auto invalidMapRes = runStage([makeInput(articleBody)], probeDecl,
        (StageDocument d) => splitRegions(d, badMapBlocks, true, null,
            ownershipSplitStageKeyV1, MarkdownRenderOptions.init, &articleTree, &articleFacts, true));
    assert(invalidMapRes.events.length == 1 && invalidMapRes.events[0].kind == EventKind.emitted);
    assert(sectionOf(invalidMapRes.events[0].payload, ownershipRegionSectionV1) ==
        `{"version":"ownership-region:v1","status":"invalid-source-map"}`);

    // ownership-region:v1 -> limit-exceeded (more than maxProjectedTables = 256 tables)
    string manyTables = `<article><p>The city council met to review the public timetable and discuss access to civic facilities with residents across the district.</p>`;
    foreach (_; 0 .. 260) manyTables ~= `<table><tr><td>Cell</td></tr></table>`;
    manyTables ~= `</article>`;
    auto regionSpec = parseJobJson(
        `{"version":3,"stages":[{"id":"owned","implementation":"html-ownership-split","options":{"owned-editorial":true,"include-region-evidence":true},"filters":[]}]}`);
    auto regionPlan = compileJob(regionSpec);
    auto limitRegionEvents = runCompiledJob(makeInput(manyTables), regionPlan);
    assert(limitRegionEvents.length == 1 && limitRegionEvents[0].kind == EventKind.emitted);
    assert(sectionOf(limitRegionEvents[0].payload, ownershipRegionSectionV1) ==
        `{"version":"ownership-region:v1","status":"limit-exceeded"}`);

    // alternate-representations:v1 -> limit-exceeded
    import effects.html_alternate_representations : maxAlternatePayloadBytes;
    string hugeAlt = articleBody ~ `<div class="republish-popup"><textarea>` ~
        "x".replicate(maxAlternatePayloadBytes + 1) ~ `</textarea></div>`;
    auto hugeAltEvents = runCompiledJob(makeInput(hugeAlt), altPlan);
    assert(hugeAltEvents.length == 1 && hugeAltEvents[0].kind == EventKind.emitted);
    assert(sectionOf(hugeAltEvents[0].payload, alternateRepresentationSectionV1) ==
        `{"version":"alternate-representations:v1","status":"limit-exceeded"}`);

    // alternate-representations:v1 -> unavailable (incompatible facts, not limit-exceeded)
    auto mismatchedFacts = articleFacts;
    mismatchedFacts.nodes = articleFacts.nodes ~ articleFacts.nodes[$ - 1];
    auto altConfig = new immutable OwnershipSplitConfiguration(null, 8 * 1024 * 1024,
        MarkdownRenderOptions.init, false, false, false, false, false, true,
        false, false, false, false, false, false, false, false, false,
        false, false, false, false, false, false, false, false, false);
    auto unavailableAltRes = runStage([makeInput(articleBody)], probeDecl,
        (StageDocument d) => independentDiscussionSplitWithFacts(d, articleTree, mismatchedFacts,
            MarkdownRenderOptions.init, ownershipSplitStageKeyV1, altConfig));
    assert(unavailableAltRes.events.length == 1 && unavailableAltRes.events[0].kind == EventKind.emitted);
    assert(sectionOf(unavailableAltRes.events[0].payload, alternateRepresentationSectionV1) ==
        `{"version":"alternate-representations:v1","status":"unavailable"}`);

    // discussion-graph:v1 -> invalid-source-map and unavailable-or-limit
    auto parsedThread = parseHtml(cast(const(ubyte)[]) threadHtml);
    assert(parsedThread.isParsed);
    const threadTree = parsedThread.tree;
    auto threadFacts = analyzeSemanticHtml(threadTree);
    auto threadBlocks = extractDiscussionBlocksArchitectureFromFacts(threadTree, threadFacts);
    assert(!threadBlocks.abstained && threadBlocks.regions.length == 1);
    auto badGraphBlocks = threadBlocks;
    badGraphBlocks.regions = threadBlocks.regions.dup;
    badGraphBlocks.regions[0].sourceNodes = threadBlocks.regions[0].sourceNodes.dup;
    badGraphBlocks.regions[0].sourceNodes[0] = 99999;
    auto invalidGraphRes = runStage([makeInput(threadHtml)], probeDecl,
        (StageDocument d) => splitRegions(d, badGraphBlocks, true, null,
            ownershipSplitStageKeyV1, MarkdownRenderOptions.init, &threadTree, &threadFacts, false, true));
    assert(invalidGraphRes.events.length == 1 && invalidGraphRes.events[0].kind == EventKind.emitted);
    assert(sectionOf(invalidGraphRes.events[0].payload, discussionGraphSectionV1) ==
        `{"version":"discussion-graph:v1","status":"invalid-source-map"}`);

    auto unavailableGraphRes = runStage([makeInput(threadHtml)], probeDecl,
        (StageDocument d) => splitRegions(d, threadBlocks, true, null,
            ownershipSplitStageKeyV1, MarkdownRenderOptions.init, null, null, false, true));
    assert(unavailableGraphRes.events.length == 1 && unavailableGraphRes.events[0].kind == EventKind.emitted);
    assert(sectionOf(unavailableGraphRes.events[0].payload, discussionGraphSectionV1) ==
        `{"version":"discussion-graph:v1","status":"unavailable-or-limit"}`);
}

// #685: Plain news articles with an explicit native <article> owner must
// classify as `article` under `owned-editorial` (even without external
// supporting figures/tables), while non-article pages (nav-only, forum
// threads, multi-article index listings, thin stubs) must not.
unittest {
    import composition.compiler : compileJob;
    import composition.job_executor : runCompiledJob;
    import domain.document : Document, SourceLocator;
    import job.json : parseJobJson;
    import stages.contract : EventKind;
    import std.algorithm.searching : endsWith;
    import std.json : parseJSON;

    enum p1 = "The regional ferry operator published a revised winter timetable after consulting coastal commuters and harbor pilots over the past month. Service on the outer crossing will depart fifteen minutes earlier.";
    enum p2 = "Municipal transport planners said the adjustment aligns morning vessel arrivals with connecting rail departures at the central terminal, reducing average transfer times during peak weekday travel.";
    enum p3 = "Crew scheduling and maintenance windows were reviewed alongside tidal charts to keep turnaround margins consistent in rough weather. Additional signage will be installed at both piers before Monday.";
    enum p4 = "Passengers holding monthly passes do not need to reissue their cards, and printed copies of the updated schedule remain available at the ticket office and community library through the spring.";
    enum aHtml = `<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><title>Ferry timetable revised</title></head>` ~
        `<body><nav><a href="/">Home</a></nav><main><article><h1>Ferry timetable revised</h1>` ~
        `<p>` ~ p1 ~ `</p><p>` ~ p2 ~ `</p><p>` ~ p3 ~ `</p><p>` ~ p4 ~ `</p></article></main></body></html>`;
    enum bHtml = `<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><title>Ferry timetable revised</title></head>` ~
        `<body><nav><a href="/">Home</a></nav><main><article><h1>Ferry timetable revised</h1>` ~
        `<figure><img src="https://example.invalid/ferry.jpg" alt="Ferry docked at the harbor"><figcaption>Morning vessel at the harbor pier.</figcaption></figure>` ~
        `<p>` ~ p1 ~ `</p><p>` ~ p2 ~ `</p><p>` ~ p3 ~ `</p><p>` ~ p4 ~ `</p></article></main></body></html>`;

    auto fullSpec = parseJobJson(`{"version":3,"stages":[{"id":"owned","implementation":"html-ownership-split","options":{` ~
        `"annotate-source-metadata":true,"include-source-identity":true,"reconcile-source-evidence":true,` ~
        `"reconcile-owned-metadata":true,"include-region-evidence":true,"include-alternates":true,` ~
        `"include-discussion-graph":true,"owned-editorial":true,"generalize-alternates":true,` ~
        `"generalize-structured-alternates":true,"generalize-discussion":true,"generalize-ui-controls":true,` ~
        `"recover-fragmented-editorial":true,"recover-unclassified-editorial":true,"include-document-support":true,` ~
        `"repair-source-table-headers":true},"filters":[]}]}`);
    auto fullJob = compileJob(fullSpec);
    auto doc = Document(SourceLocator("synthetic", "fixture", "issue-685"), OutputName("story.html"));
    StageDocument makeInput(string html) {
        return StageDocument(doc, new Content([ContentPiece.own(cast(const(ubyte)[]) html)]));
    }
    string sectionPayload(const ref StageDocument d, string id) {
        foreach (ref s; d.metadata.structuredSections)
            if (s.sectionId == id) return cast(string) s.payload;
        return null;
    }

    // Positive cases: a.html and b.html must classify as `article` with full region evidence.
    foreach (html; [aHtml, bHtml]) {
        auto events = runCompiledJob(makeInput(html), fullJob);
        assert(events.length == 1 && events[0].kind == EventKind.emitted);
        assert(events[0].payload.document.outputName.text.endsWith(".ownership-v1-0-article.md"),
            events[0].payload.document.outputName.text);
        auto splitMeta = parseJSON(sectionPayload(events[0].payload, semanticSplitSectionV1));
        assert(splitMeta["kind"].str == "article");
        auto regionMeta = parseJSON(sectionPayload(events[0].payload, ownershipRegionSectionV1));
        assert(regionMeta["role"].str == "article");
        assert("status" !in regionMeta.object || regionMeta["status"].str != "no-source-map");
    }

    // Hard negatives: must NOT classify as `article`.
    // 1. Nav-only page
    auto navEvents = runCompiledJob(makeInput(`<!DOCTYPE html><html lang="en"><body><nav><a href="/">Home</a><a href="/news">News</a><a href="/about">About</a></nav></body></html>`), fullJob);
    foreach (ev; navEvents)
        if (ev.kind == EventKind.emitted)
            assert(parseJSON(sectionPayload(ev.payload, semanticSplitSectionV1))["kind"].str != "article");

    // 2. Thin stub inside <article>
    auto stubEvents = runCompiledJob(makeInput(`<!DOCTYPE html><html lang="en"><body><main><article><h1>Notice</h1><p>Coming soon.</p></article></main></body></html>`), fullJob);
    foreach (ev; stubEvents)
        if (ev.kind == EventKind.emitted)
            assert(parseJSON(sectionPayload(ev.payload, semanticSplitSectionV1))["kind"].str != "article");

    // 3. Multi-article index listing
    enum indexHtml = `<!DOCTYPE html><html lang="en"><body><main>` ~
        `<article><h2><a href="/1">First story</a></h2><p>` ~ p1 ~ `</p><p>` ~ p2 ~ `</p></article>` ~
        `<article><h2><a href="/2">Second story</a></h2><p>` ~ p3 ~ `</p><p>` ~ p4 ~ `</p></article>` ~
        `</main></body></html>`;
    auto indexEvents = runCompiledJob(makeInput(indexHtml), fullJob);
    foreach (ev; indexEvents)
        if (ev.kind == EventKind.emitted)
            assert(parseJSON(sectionPayload(ev.payload, semanticSplitSectionV1))["kind"].str != "article");

    // 3b. Multi-article index listing without <main>, with each <article> wrapped in a card div
    enum wrappedIndexHtml = `<!DOCTYPE html><html lang="en"><body><div class="feed">` ~
        `<div class="card"><article><h2><a href="/1">First story</a></h2><p>` ~ p1 ~ `</p><p>` ~ p2 ~ `</p></article></div>` ~
        `<div class="card"><article><h2><a href="/2">Second story</a></h2><p>` ~ p3 ~ `</p><p>` ~ p4 ~ `</p></article></div>` ~
        `</div></body></html>`;
    auto wrappedIndexEvents = runCompiledJob(makeInput(wrappedIndexHtml), fullJob);
    foreach (ev; wrappedIndexEvents)
        if (ev.kind == EventKind.emitted)
            assert(parseJSON(sectionPayload(ev.payload, semanticSplitSectionV1))["kind"].str != "article");

    // 3c. Positive: single <article> without <main> alongside an <aside><article>...</article></aside> sidebar card still classifies as article
    enum sidebarArticleHtml = `<!DOCTYPE html><html lang="en"><body><div class="page">` ~
        `<article><h1>Ferry timetable revised</h1><p>` ~ p1 ~ `</p><p>` ~ p2 ~ `</p><p>` ~ p3 ~ `</p><p>` ~ p4 ~ `</p></article>` ~
        `<aside><article><h2>Related story</h2><p>` ~ p1 ~ `</p></article></aside>` ~
        `</div></body></html>`;
    auto sidebarArticleEvents = runCompiledJob(makeInput(sidebarArticleHtml), fullJob);
    assert(sidebarArticleEvents.length == 1 && sidebarArticleEvents[0].kind == EventKind.emitted);
    assert(parseJSON(sectionPayload(sidebarArticleEvents[0].payload, semanticSplitSectionV1))["kind"].str == "article");

    // 4. Forum thread (must not classify as article)
    enum forumHtml = `<!DOCTYPE html><html lang="en"><body><main><div class="messageList">` ~
        `<article class="message"><div class="message-user">Alice</div><div class="message-body"><p>` ~ p1 ~ `</p></div></article>` ~
        `<article class="message"><div class="message-user">Bob</div><div class="message-body"><p>` ~ p2 ~ `</p></div></article>` ~
        `</div></main></body></html>`;
    auto forumEvents = runCompiledJob(makeInput(forumHtml), fullJob);
    foreach (ev; forumEvents)
        if (ev.kind == EventKind.emitted)
            assert(parseJSON(sectionPayload(ev.payload, semanticSplitSectionV1))["kind"].str != "article");

    // 5. JSON-LD structured-data fallback (no DOM winner) explicitly receives status-only no-source-map.
    enum ldOnlyHtml = `<!DOCTYPE html><html lang="en"><head><script type="application/ld+json">` ~
        `{"@context":"https://schema.org","@type":"NewsArticle","headline":"Structured only","articleBody":"` ~ p1 ~ ` ` ~ p2 ~ `"}` ~
        `</script></head><body><div id="app"></div></body></html>`;
    auto ldEvents = runCompiledJob(makeInput(ldOnlyHtml), fullJob);
    assert(ldEvents.length == 1 && ldEvents[0].kind == EventKind.emitted);
    auto ldRegion = parseJSON(sectionPayload(ldEvents[0].payload, ownershipRegionSectionV1));
    assert(ldRegion["status"].str == "no-source-map");
}

unittest {
    import composition.compiler : compileJob;
    import composition.job_executor : runCompiledJob;
    import domain.document : Document, SourceLocator;
    import job.json : parseJobJson;
    import std.algorithm.searching : canFind;
    import std.array : replicate, replace;
    import std.exception : assertThrown;
    import std.json : parseJSON, JSONType;
    import stages.contract : EventKind;
    enum prefix=`{"version":3,"stages":[{"id":"owned","implementation":"html-ownership-split","options":`;
    enum suffix=`,"filters":[]}]}`;
    // Requires generalize-conventional-discussion.
    auto invalidSpec=parseJobJson(prefix~`{"include-discussion-graph":true,"generalize-discussion":true,"carry-unassigned-discussion-context":true}`~suffix);
    assertThrown(compileJob(invalidSpec));
    auto baselineSpec=parseJobJson(prefix~`{"include-discussion-graph":true,"generalize-discussion":true,"generalize-conventional-discussion":true}`~suffix);
    auto candidateSpec=parseJobJson(prefix~`{"include-discussion-graph":true,"generalize-discussion":true,"generalize-conventional-discussion":true,"carry-unassigned-discussion-context":true}`~suffix);
    auto baseline=compileJob(baselineSpec);
    auto candidate=compileJob(candidateSpec);
    string post(string i) {
        enum base="https://example.test/index.php";
        return "<div class='windowbg'><div class='post_wrapper'><div class='poster'>"~
            "<h4><a href='"~base~"?action=profile;u="~i~"'>Reader "~i~"</a></h4>"~
            "<ul id='msg_"~i~"_extra_info'><li>Profile context.</li></ul></div><div class='postarea'>"~
            "<div class='flow_hidden'><div class='keyinfo'><h5 id='subject_"~i~"'>"~
            "<a href='"~base~"?topic=90.msg"~i~"#msg"~i~"'>Topic</a></h5><p>Displayed yesterday.</p></div></div>"~
            "<div class='post'><div class='inner' id='msg_"~i~"'>An independently authored body "~i~
            ".<hr><blockquote>Quoted source discussion.</blockquote></div></div></div>"~
            "<div class='moderatorbar'><p>Outside body notice.</p></div></div></div>";
    }
    enum guestHelp="<form id='guest_form' action='/login'><div class='info'>Independent visible login help and board notice for visiting readers.</div></form>";
    enum head="<body>"~guestHelp~"<a id='msg31'></a><div id='forumposts'><div class='cat_bar'><h3>Topic title</h3></div>"~
        "<form id='quickModForm' method='post' action='https://example.test/index.php?action=quickmod2;topic=90.0'>";
    auto smfPage=head~post("31")~"<hr class='post_separator'><a id='msg32'></a>"~post("32")~
        "<hr class='post_separator'></form></div></body>";
    auto doc=Document(SourceLocator("synthetic","fixture","smf-unassigned"),OutputName("smf.html"));
    StageDocument input(string markup) { return StageDocument(doc,new Content([ContentPiece.own(cast(const(ubyte)[])markup)])); }
    string graphJson(const ref StageDocument d) {
        foreach(ref s;d.metadata.structuredSections) if(s.sectionId==discussionGraphSectionV1) return cast(string)s.payload;
        return null;
    }
    auto old=runCompiledJob(input(smfPage),baseline);
    auto next=runCompiledJob(input(smfPage),candidate);
    // Baseline must not emit a discussion graph for SMF with external unassigned context.
    foreach(ref ev;old) if(ev.kind==EventKind.emitted) assert(graphJson(ev.payload).length==0);
    // Candidate emits exactly one forum child with explicit unassignedContext carrier.
    assert(next.length==1 && next[0].kind==EventKind.emitted);
    auto g=parseJSON(graphJson(next[0].payload));
    assert(g["version"].str==discussionGraphSectionV1);
    assert(g["vertices"].array.length==2);
    assert(g["vertices"][0]["author"]["value"].str=="Reader 31");
    assert(g["vertices"][1]["author"]["value"].str=="Reader 32");
    foreach(v;g["vertices"].array) {
        assert(v["outsideBodyText"].str.canFind("Outside body notice"));
        assert(!v["explicitBody"].str.canFind("Independent visible login help"));
        assert(!v["outsideBodyText"].str.canFind("Independent visible login help"));
    }
    assert("unassignedContext" in g);
    auto ctx=g["unassignedContext"].array;
    assert(ctx.length==1);
    assert(ctx[0]["metadataAuthority"].str=="unknown");
    assert(ctx[0]["text"].str.canFind("Independent visible login help"));
    assert(ctx[0]["sourceRoot"].integer < g["sourceRoot"].integer);
    assert(ctx[0]["sourceNodes"].array.length > 0);
    // Hard negatives: mismatched topic authority, non-forum table, competing article, cap overflow -> atomic abstain.
    auto hugeContext="Unassigned board disclosure text that exceeds the bounded carrier cap. ".replicate(80);
    foreach(bad;[
        smfPage.replace("topic=90.0","topic=91.0"),
        smfPage.replace("topic=90.msg32","topic=91.msg32"),
        smfPage.replace("</body>","<article><p>Competing independent editorial article body with enough prose to be substantive.</p></article></body>"),
        smfPage.replace("Independent visible login help and board notice for visiting readers.", hugeContext),
        "<body><table><tbody><tr><td>Cell one</td><td>Cell two with prose</td></tr></tbody></table></body>"
    ]) {
        auto x=runCompiledJob(input(bad),baseline); auto y=runCompiledJob(input(bad),candidate);
        assert(x.length==y.length);
        foreach(i,ref ev;x) {
            assert(ev.kind==y[i].kind);
            if(ev.kind==EventKind.emitted) {
                assert(ev.payload.content.copy==y[i].payload.content.copy);
                assert(graphJson(ev.payload)==graphJson(y[i].payload));
            }
        }
    }
}

unittest {
    import composition.compiler : compileJob;
    import composition.job_executor : runCompiledJob;
    import core.memory : GC;
    import domain.document : Document, SourceLocator;
    import job.json : parseJobJson;
    import std.algorithm.searching : canFind;
    import std.array : appender, replicate;
    import std.base64 : Base64;
    import std.conv : to;
    import std.json : parseJSON;
    import stages.contract : EventKind;

    enum prefix = `{"version":3,"stages":[{"id":"owned","implementation":"html-ownership-split","options":`;
    enum suffix = `,"filters":[]}]}`;
    auto baseSpec = parseJobJson(prefix ~ `{"owned-editorial":true,"include-region-evidence":true}` ~ suffix);
    auto candSpec = parseJobJson(prefix ~ `{"owned-editorial":true,"include-region-evidence":true,"recover-source-lazy-images":true}` ~ suffix);
    auto baseline = compileJob(baseSpec);
    auto candidate = compileJob(candSpec);
    auto doc = Document(SourceLocator("synthetic", "fixture", "lazy-fast-path"), OutputName("lazy-fast-path.html"));
    StageDocument input(string markup) {
        return StageDocument(doc, new Content([ContentPiece.own(cast(const(ubyte)[]) markup)]));
    }
    string evidence(const ref StageDocument d) {
        foreach (ref s; d.metadata.structuredSections)
            if (s.sectionId == ownershipRegionSectionV1) return cast(string) s.payload;
        return null;
    }
    string splitMeta(const ref StageDocument d) {
        foreach (ref s; d.metadata.structuredSections)
            if (s.sectionId == semanticSplitSectionV1) return cast(string) s.payload;
        return null;
    }

    // 1. Compatibility-fallback ("other", renderLegacy == true) page with 0 eligible lazy images:
    //    must skip the redundant legacy Markdown render and match baseline allocations & bytes.
    enum prose = "County officials examined the regional water safety report and consulted residents about the findings. ";
    auto legacyBody = appender!string;
    legacyBody.put("<main><div><h1>Water safety report</h1>");
    foreach (i; 0 .. 80) {
        legacyBody.put("<p>");
        legacyBody.put(prose);
        legacyBody.put(prose);
        legacyBody.put("</p>");
    }
    legacyBody.put("<figure><img src='https://example.invalid/normal.png' alt='Normal photo'><figcaption>Normal</figcaption></figure></div></main>");
    auto legacyPage = legacyBody.data;

    // Warm up both compiled jobs once.
    auto warmBase = runCompiledJob(input(legacyPage), baseline);
    auto warmCand = runCompiledJob(input(legacyPage), candidate);
    assert(warmBase.length == 1 && warmCand.length == 1 &&
        warmBase[0].kind == EventKind.emitted && warmCand[0].kind == EventKind.emitted);
    // Confirm this fixture exercises the renderLegacy (compatibility-fallback + other) path.
    auto metaJson = parseJSON(splitMeta(warmBase[0].payload));
    assert(metaJson["kind"].str == "other");
    assert(metaJson["selection"].str == "compatibility-fallback");
    assert(warmBase[0].payload.content.copy == warmCand[0].payload.content.copy);
    assert(evidence(warmBase[0].payload) == evidence(warmCand[0].payload));

    size_t minBaseAlloc = size_t.max;
    size_t minCandAlloc = size_t.max;
    foreach (_; 0 .. 3) {
        auto baseInput = input(legacyPage);
        auto candInput = input(legacyPage);
        GC.collect();
        auto beforeBase = GC.allocatedInCurrentThread;
        auto baseEvents = runCompiledJob(baseInput, baseline);
        auto baseAlloc = GC.allocatedInCurrentThread - beforeBase;
        GC.collect();
        auto beforeCand = GC.allocatedInCurrentThread;
        auto candEvents = runCompiledJob(candInput, candidate);
        auto candAlloc = GC.allocatedInCurrentThread - beforeCand;
        assert(baseEvents.length == 1 && candEvents.length == 1);
        assert(baseEvents[0].payload.content.copy == candEvents[0].payload.content.copy);
        assert(evidence(baseEvents[0].payload) == evidence(candEvents[0].payload));
        if (baseAlloc < minBaseAlloc) minBaseAlloc = baseAlloc;
        if (candAlloc < minCandAlloc) minCandAlloc = candAlloc;
    }
    // With 0 eligible lazy images, no redundant Markdown render (~30-100 KB) may occur.
    assert(minCandAlloc <= minBaseAlloc + 4096);

    // 2. Multiple eligible lazy images (2): both recovered, evidence matches baseline modulo lazyImageReferences.
    enum svg = "<svg xmlns='http://www.w3.org/2000/svg' width='1' height='1'></svg>";
    string placeholder = "data:image/svg+xml;base64," ~ Base64.encode(cast(const(ubyte)[]) svg).idup;
    string makeFigure(size_t idx) {
        auto t = "https://example.invalid/photo-" ~ idx.to!string ~ "-large.png";
        auto s = "https://example.invalid/photo-" ~ idx.to!string ~ "-small.png";
        return "<figure><img class='lazyload' src='" ~ placeholder ~ "' data-src='" ~ t ~
            "' data-srcset='" ~ s ~ " 100w, " ~ t ~ " 900w' alt='Photo " ~ idx.to!string ~
            "'><figcaption>Caption " ~ idx.to!string ~ "</figcaption></figure>";
    }
    auto multiPage = "<main><article><h1>Gallery</h1><p>" ~ prose.replicate(5) ~ "</p>" ~
        makeFigure(1) ~ makeFigure(2) ~ "<p>" ~ prose.replicate(4) ~ "</p></article></main>";
    auto multiBase = runCompiledJob(input(multiPage), baseline);
    auto multiCand = runCompiledJob(input(multiPage), candidate);
    assert(multiBase.length == 1 && multiCand.length == 1 &&
        multiBase[0].kind == EventKind.emitted && multiCand[0].kind == EventKind.emitted);
    auto multiMd = cast(string) multiCand[0].payload.content.copy;
    assert(multiMd.canFind("https://example.invalid/photo-1-large.png"));
    assert(multiMd.canFind("https://example.invalid/photo-2-large.png"));
    auto multiA = parseJSON(evidence(multiBase[0].payload));
    auto multiB = parseJSON(evidence(multiCand[0].payload));
    assert(multiB["lazyImageReferences"].array.length == 2);
    multiB.object.remove("lazyImageReferences");
    assert(multiA == multiB);

    // 3. Inclusive 64-image upper bound: all 64 witnesses recovered and projected.
    string galleryPage(size_t count) {
        auto bodyBuf = appender!string;
        bodyBuf.put("<main><article><h1>Large gallery</h1><p>");
        bodyBuf.put(prose.replicate(5));
        bodyBuf.put("</p>");
        foreach (idx; 0 .. count) bodyBuf.put(makeFigure(idx));
        bodyBuf.put("<p>");
        bodyBuf.put(prose.replicate(4));
        bodyBuf.put("</p></article></main>");
        return bodyBuf.data;
    }
    auto bound64Page = galleryPage(64);
    auto bound64Base = runCompiledJob(input(bound64Page), baseline);
    auto bound64Cand = runCompiledJob(input(bound64Page), candidate);
    assert(bound64Base.length == 1 && bound64Cand.length == 1 &&
        bound64Base[0].kind == EventKind.emitted && bound64Cand[0].kind == EventKind.emitted);
    auto bound64Md = cast(string) bound64Cand[0].payload.content.copy;
    assert(bound64Md.canFind("https://example.invalid/photo-0-large.png"));
    assert(bound64Md.canFind("https://example.invalid/photo-63-large.png"));
    auto bound64A = parseJSON(evidence(bound64Base[0].payload));
    auto bound64B = parseJSON(evidence(bound64Cand[0].payload));
    assert(bound64B["lazyImageReferences"].array.length == 64);
    bound64B.object.remove("lazyImageReferences");
    assert(bound64A == bound64B);

    // 4. Exceeding the 64-image bound (65 eligible lazy images): must abstain cleanly
    //    with byte-exact baseline content and evidence (no partial tree mutation).
    auto capPage = galleryPage(65);
    auto capBase = runCompiledJob(input(capPage), baseline);
    auto capCand = runCompiledJob(input(capPage), candidate);
    assert(capBase.length == 1 && capCand.length == 1 &&
        capBase[0].kind == EventKind.emitted && capCand[0].kind == EventKind.emitted);
    assert(capBase[0].payload.content.copy == capCand[0].payload.content.copy);
    assert(evidence(capBase[0].payload) == evidence(capCand[0].payload));
}

unittest {
    import composition.compiler : compileJob;
    import composition.job_executor : runCompiledJob;
    import domain.document : Document, SourceLocator;
    import job.json : parseJobJson;
    import std.algorithm.searching : canFind;
    import std.array : replace;
    import std.exception : assertThrown;
    import std.json : parseJSON;
    import stages.contract : EventKind;
    enum prefix=`{"version":3,"stages":[{"id":"owned","implementation":"html-ownership-split","options":`;
    enum suffix=`,"filters":[]}]}`;
    auto invalidSpec=parseJobJson(prefix~`{"recover-nested-article-cards":true}`~suffix);
    assertThrown(compileJob(invalidSpec));
    auto baselineSpec=parseJobJson(prefix~`{"owned-editorial":true,"include-region-evidence":true}`~suffix);
    auto candidateSpec=parseJobJson(prefix~`{"owned-editorial":true,"include-region-evidence":true,"recover-nested-article-cards":true}`~suffix);
    auto baseline=compileJob(baselineSpec);
    auto candidate=compileJob(candidateSpec);
    enum title="Local bridge repair schedule";
    enum canonical="https://news.example.test/bridge-repairs/";
    enum aurl="https://news.example.test/school-project/";
    enum burl="https://news.example.test/power-updates/";
    enum head="<head><link rel='canonical' href='"~canonical~"'>"~
        "<meta property='og:type' content='article'><meta property='og:title' content='"~title~"'></head>";
    enum p1="Editorial first. The local engineering committee audited the bridge and published the work plan. "~
        "The municipal archive contains the full timetable and details of restrictions during the construction. ";
    enum p2="Editorial second. The maintenance team will update inspection records each month and publish the revised "~
        "traffic plan. Residents can submit questions at the scheduled public meeting. ";
    enum cardA="<article><a aria-hidden='true' tabindex='-1' href='"~aurl~"'><img src='/thumb-a.jpg' alt=''></a>"~
        "<h3><a rel='bookmark' href='"~aurl~"'>School project budget update</a></h3>"~
        "<time datetime='2026-03-01T08:00:00Z'>March 1</time></article>";
    enum cardB="<article><h3><a href='"~burl~"'>Regional power grid maintenance</a></h3></article>";
    enum page="<html>"~head~"<body><main><article><div class='story-wrap'><h1>"~title~"</h1>"~
        "<p>"~p1~p1~"</p>"~cardA~cardB~"<p>"~p2~p2~"</p></div></article></main></body></html>";
    auto doc=Document(SourceLocator("synthetic","fixture","nested-cards"),OutputName("cards.html"));
    StageDocument input(string markup) { return StageDocument(doc,new Content([ContentPiece.own(cast(const(ubyte)[])markup)])); }
    string cardSection(const ref StageDocument d) {
        foreach(ref s;d.metadata.structuredSections) if(s.sectionId=="nested-article-cards:v1") return cast(string)s.payload;
        return null;
    }
    auto old=runCompiledJob(input(page),baseline);
    auto next=runCompiledJob(input(page),candidate);
    assert(old.length==1 && next.length==1 && old[0].kind==EventKind.emitted && next[0].kind==EventKind.emitted);
    auto oldMd=cast(string)old[0].payload.content.copy;
    auto nextMd=cast(string)next[0].payload.content.copy;
    assert(oldMd.canFind("School project budget update") && cardSection(old[0].payload).length==0);
    assert(!nextMd.canFind("School project budget update") && !nextMd.canFind("Regional power grid maintenance"));
    assert(nextMd.canFind("Editorial first.") && nextMd.canFind("Editorial second."));
    auto sec=parseJSON(cardSection(next[0].payload));
    assert(sec["version"].str=="nested-article-cards:v1");
    assert(sec["role"].str=="inert-auxiliary-card-evidence");
    assert(sec["ingestionAuthority"].str=="none");
    assert(sec["cards"].array.length==2);
    assert(sec["cards"][0]["declaredHeadingHref"].str==aurl);
    assert(sec["cards"][1]["declaredHeadingHref"].str==burl);
    assert(sec["cards"][0]["retainedMarkdown"].str.canFind("School project budget update"));
    assert(sec["cards"][0]["retainedSourceNodes"].array.length > 0);
    assert(sec["cards"][0]["observedSourceNodes"].array.length >= sec["cards"][0]["retainedSourceNodes"].array.length);
    // Hard negatives: report-like card with <p>, self-canonical link, rel=author, cross-origin, missing og:type.
    foreach(bad;[
        page.replace("Regional power grid maintenance</a></h3>","Regional power grid maintenance</a></h3><p>Full report prose inside card.</p>"),
        page.replace(burl, canonical),
        page.replace("rel='bookmark'", "rel='author'"),
        page.replace(burl, "https://other.example.test/power-updates/"),
        page.replace("content='article'", "content='website'")
    ]) {
        auto x=runCompiledJob(input(bad),baseline); auto y=runCompiledJob(input(bad),candidate);
        assert(x.length==y.length);
        foreach(i,ref ev;x) {
            assert(ev.kind==y[i].kind);
            if(ev.kind==EventKind.emitted) {
                assert(ev.payload.content.copy==y[i].payload.content.copy);
                assert(cardSection(y[i].payload).length==0);
            }
        }
    }
}

unittest {
    import composition.compiler : compileJob;
    import composition.job_executor : runCompiledJob;
    import domain.document : Document, SourceLocator;
    import job.json : parseJobJson;
    import std.algorithm.searching : canFind;
    import std.array : replace;
    import std.exception : assertThrown;
    import std.json : parseJSON;
    import stages.contract : EventKind;
    enum prefix=`{"version":3,"stages":[{"id":"owned","implementation":"html-ownership-split","options":`;
    enum suffix=`,"filters":[]}]}`;
    auto invalidSpec=parseJobJson(prefix~`{"recover-liveblog-updates":true}`~suffix);
    assertThrown(compileJob(invalidSpec));
    auto baselineSpec=parseJobJson(prefix~`{"owned-editorial":true,"include-region-evidence":true}`~suffix);
    auto candidateSpec=parseJobJson(prefix~`{"owned-editorial":true,"include-region-evidence":true,"recover-liveblog-updates":true}`~suffix);
    auto baseline=compileJob(baselineSpec);
    auto candidate=compileJob(candidateSpec);
    enum livePage=`<html><body><main><article itemscope itemtype="https://schema.org/LiveBlogPosting">`~
        `<h1 itemprop="headline">City council budget vote — live updates</h1>`~
        `<div itemprop="liveBlogUpdate" itemscope itemtype="https://schema.org/BlogPosting">`~
        `<h2 itemprop="headline">14:30 — Committee approves transit amendment</h2>`~
        `<span itemprop="author">Elena Rostova</span>`~
        `<time itemprop="datePublished" datetime="2026-04-10T14:30:00Z">14:30 UTC</time>`~
        `<div itemprop="articleBody"><p>The committee voted 7–2 to adopt the transit funding amendment after two hours of public debate.</p></div>`~
        `</div>`~
        `<div itemprop="liveBlogUpdate" itemscope itemtype="https://schema.org/BlogPosting">`~
        `<h2 itemprop="headline">15:10 — Final floor vote begins (Résumé / 投票開始)</h2>`~
        `<time itemprop="datePublished" datetime="2026-04-10T15:10:00+02:00">15:10 CEST</time>`~
        `<div itemprop="articleBody"><p>Council members returned to the chamber for the final roll-call vote on the annual municipal budget.</p></div>`~
        `</div></article></main></body></html>`;
    auto doc=Document(SourceLocator("synthetic","fixture","liveblog"),OutputName("liveblog.html"));
    StageDocument input(string markup) { return StageDocument(doc,new Content([ContentPiece.own(cast(const(ubyte)[])markup)])); }
    string liveSection(const ref StageDocument d) {
        foreach(ref s;d.metadata.structuredSections) if(s.sectionId=="liveblog-updates:v1") return cast(string)s.payload;
        return null;
    }
    auto old=runCompiledJob(input(livePage),baseline);
    auto next=runCompiledJob(input(livePage),candidate);
    foreach(ref ev;old) if(ev.kind==EventKind.emitted) assert(liveSection(ev.payload).length==0);
    assert(next.length==1 && next[0].kind==EventKind.emitted);
    auto nextMd=cast(string)next[0].payload.content.copy;
    assert(nextMd.canFind("City council budget vote"));
    assert(nextMd.canFind("Committee approves transit amendment"));
    assert(nextMd.canFind("Final floor vote begins"));
    auto sec=parseJSON(liveSection(next[0].payload));
    assert(sec["version"].str=="liveblog-updates:v1");
    assert(sec["updates"].array.length==2);
    assert(sec["updates"][0]["publishedDate"].str=="2026-04-10T14:30:00Z");
    assert(sec["updates"][0]["author"].str=="Elena Rostova");
    assert(sec["updates"][0]["headline"].str=="14:30 — Committee approves transit amendment");
    assert(sec["updates"][1]["publishedDate"].str=="2026-04-10T15:10:00+02:00");
    assert(sec["updates"][1]["headline"].str.canFind("投票開始"));
    // Hard negatives: non-LiveBlogPosting outer type, invalid date, foreign update type, <2 updates.
    foreach(bad;[
        livePage.replace("LiveBlogPosting", "NewsArticle"),
        livePage.replace("2026-04-10T14:30:00Z", "2026-02-30T14:30:00Z"),
        livePage.replace("https://schema.org/BlogPosting", "https://schema.org/Comment"),
        `<html><body><main><article itemscope itemtype="https://schema.org/LiveBlogPosting"><h1>Only one</h1>`~
        `<div itemprop="liveBlogUpdate" itemscope itemtype="https://schema.org/BlogPosting">`~
        `<time itemprop="datePublished" datetime="2026-04-10T14:30:00Z">14:30</time>`~
        `<div itemprop="articleBody"><p>Single update entry with enough text to be substantive.</p></div></div></article></main></body></html>`
    ]) {
        auto x=runCompiledJob(input(bad),baseline); auto y=runCompiledJob(input(bad),candidate);
        assert(x.length==y.length);
        foreach(i,ref ev;x) {
            assert(ev.kind==y[i].kind);
            if(ev.kind==EventKind.emitted) {
                assert(ev.payload.content.copy==y[i].payload.content.copy);
                assert(liveSection(y[i].payload).length==0);
            }
        }
    }
}
