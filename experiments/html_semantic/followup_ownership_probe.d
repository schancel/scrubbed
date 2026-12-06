// Independently authored, actual V3 stage + native MinHash compatibility.
module experiments.html_semantic.followup_ownership_probe;

import composition.compiler : compileJob;
import composition.job_executor : runCompiledJob;
import content.pieces : Content, ContentPiece;
import domain.document : Document, SourceLocator, OutputName, DocumentViewOwner;
import domain.document_metadata : DocumentMetadata, StandardMetadataKey, encodeDocumentMetadataV2;
import core.memory : GC;
import effects.html_main_content_markdown_stage;
version (FollowupDiscussionStage) import effects.html_semantic_split_stage : semanticSplitKindV1;
else version (PriorSemanticStage) import effects.html_semantic_split_stage : semanticSplitKindV1;
else private enum semanticSplitKindV1 = "semantic-document-kind";
import effects.html_metadata_annotate_stage;
import effects.similarity_signature_annotate_stage : similaritySignatureSectionIdV1,
    decodeSimilaritySignaturePayload;
import job.json : parseJobJson;
import stages.contract : StageDocument, StageEvent, EventKind,
    StageDeclaration, StageTransform, ResourceDeclaration, runStage;
import std.exception : enforce;
import std.algorithm : canFind;
import std.json : JSONValue, JSONType, parseJSON;
import effects.html_tree : HtmlTree, parseHtml;
import std.stdio : writeln;

private auto planFor(string stage, bool sourceIdentity = false, bool structureAll = false,
        bool fused = false, bool ownershipAll = false, uint generalizedMask = 0, bool postMask = false) {
    string sourceOptions, extractionOptions;
    if (sourceIdentity) sourceOptions = `,"source-url-from-record-key":true,"include-source-identity":true`;
    if (structureAll) extractionOptions = `,"gfm-headerless-tables":true,"gfm-table-spans":true,"preserve-join-controls":true`;
    bool fusedStage = stage == "html-ownership-split" && (fused || ownershipAll);
    string metadataPrefix;
    if (fusedStage) {
        extractionOptions ~= `,"annotate-source-metadata":true` ~ sourceOptions;
        if (ownershipAll) {
            extractionOptions ~= `,"owned-editorial":true,"include-alternates":true,"include-region-evidence":true,"include-discussion-graph":true`;
            import experiments.html_semantic.generalization_resource_modes : generalizedFlagOptions, postGeneralizedFlagOptions;
            extractionOptions ~= postMask ? postGeneralizedFlagOptions(generalizedMask) : generalizedFlagOptions(generalizedMask);
        }
    } else {
        metadataPrefix = `{"id":"source-meta","implementation":"html-metadata-annotate","options":{"charset":"UTF-8"` ~ sourceOptions ~ `},"filters":[]},`;
    }
    auto specification = parseJobJson(`{"version":3,"stages":[` ~ metadataPrefix ~ `
        {"id":"extract","implementation":"` ~ stage ~ `","options":{"charset":"UTF-8"` ~ extractionOptions ~ `},"filters":[]},
        {"id":"native-minhash","implementation":"similarity-signature-annotate","options":{},"filters":[]}]}`);
    return compileJob(specification);
}

private string fixture(string body, bool attach, string user = "Reader One",
        string posted = "2025-02-02T13:00:00Z", bool sourceIdentity = false,
        bool structureAll = false) {
    auto editorial = `<html` ~ (sourceIdentity ? ` lang="en-US"` : "") ~ `><head><title>Council publishes transport report</title>
        <meta name="author" content="Staff Reporter">
        <meta property="article:published_time" content="2025-02-01">` ~
        (sourceIdentity ? `<meta name="publisher" content="Synthetic Gazette"><link rel="canonical" href="/news/transport">` : "") ~ `
        </head><body><main><article><h1>Council publishes transport report</h1>
        <div itemprop="articleBody">
        <p>The council released its annual transportation spending report on Tuesday.
        Residents can submit feedback until the end of the month. The report includes
        a separate section describing proposals for footpaths and cycle routes.</p>
        <p>Local library staff will hold a public information meeting next week.
        The meeting will explain how the council chooses projects and reviews feedback.</p>
        ` ~ (structureAll ? `<table><tr><th rowspan="2">A</th><th>B</th></tr><tr><td>C</td></tr></table>
        <p>Persian display sample: می‌روم</p>` : "") ~ `</div>`;
    auto thread = attach ? (`<section class="comments"><h2>Reader comments</h2>
        <div itemscope itemtype="https://schema.org/Comment"><span itemprop="author">` ~ user ~ `</span>
        <time itemprop="datePublished" datetime="` ~ posted ~ `">Posted</time>
        <p itemprop="text">` ~ body ~ `</p></div></section>`) : "";
    return editorial ~ thread ~ "</article></main></body></html>";
}

private auto invoke(Plan)(const ref Document root, const ref Plan plan, string source) {
    auto events = runCompiledJob(StageDocument(root,
        new Content([ContentPiece.own(cast(const(ubyte)[]) source)])),plan);
    enforce(events.length > 0, "empty executor event array");
    foreach (event; events) {
        enforce(event.kind == EventKind.emitted && event.sideOutputs.length == 0,
            "authored page did not produce normal events");
    }
    return events;
}

private string kind(const ref StageEvent event) {
    foreach (field; event.payload.metadata.extensionFields)
        if (field.key == semanticSplitKindV1) return cast(string)field.value;
    return "";
}
private immutable(ubyte)[] signature(const ref StageEvent event) {
    foreach (section; event.payload.metadata.structuredSections)
        if (section.sectionId == similaritySignatureSectionIdV1) {
            enforce(decodeSimilaritySignaturePayload(section.payload).hasKeys,
                "native MinHash did not emit real keys");
            return section.payload;
        }
    throw new Exception("native MinHash payload missing");
}
private StageEvent ownedArticle(StageEvent[] events) {
    StageEvent[] articles;
    foreach (event; events) {
        auto role = kind(event);
        if (role == "article" || role == "other" || (!role.length && events.length == 1))
            articles ~= event;
    }
    enforce(articles.length == 1, "did not find exactly one primary article");
    return articles[0];
}
private StageEvent ownedDiscussion(StageEvent[] events) {
    StageEvent[] discussions;
    foreach (event; events)
        if (kind(event) == "discussion" || kind(event) == "forum")
            discussions ~= event;
    enforce(discussions.length == 1, "did not find exactly one discussion");
    return discussions[0];
}

private bool inside(const ref HtmlTree tree, size_t node, size_t root) {
    while (node != size_t.max && node < tree.nodes.length) {
        if (node == root) return true;
        const parent = tree.nodes[node].parentIndex;
        if (parent != size_t.max && parent >= node) return false;
        node = parent;
    }
    return false;
}

private void verifyReplyEvidence(const ref StageEvent event, string source,
        string author, string timestamp, string body) {
    auto parsed = parseHtml(cast(const(ubyte)[]) source, "UTF-8");
    enforce(parsed.isParsed, "authored source did not parse");
    JSONValue section;
    foreach (entry; event.payload.metadata.structuredSections)
        if (entry.sectionId == "semantic-document:v1")
            section = parseJSON(cast(string) entry.payload);
    enforce(section.type == JSONType.object, "discussion evidence missing");
    auto replies = section["replies"].array;
    enforce(replies.length == 1 && replies[0]["parentReply"].type == JSONType.null_,
        "invalid authored reply ancestry");
    auto reply = replies[0];
    enforce(reply["author"].str == author && reply["timestamp"].str == timestamp &&
        reply["body"].str == body, "reply evidence value does not match visible source");
    auto root = cast(size_t) reply["sourceRoot"].integer;
    auto region = cast(size_t) section["sourceRoot"].integer;
    enforce(inside(parsed.tree, root, region), "reply root not in discussion scope");
    foreach (field; ["authorSource", "timestampSource", "bodySource"]) {
        enforce(reply[field].type == JSONType.integer, "authored explicit source index missing");
        auto node = cast(size_t) reply[field].integer;
        enforce(inside(parsed.tree, node, root), "reply evidence source is outside reply root");
    }
    auto authorSource = cast(size_t) reply["authorSource"].integer;
    auto postedSource = cast(size_t) reply["timestampSource"].integer;
    auto bodySource = cast(size_t) reply["bodySource"].integer;
    enforce(parsed.tree.nodes[authorSource].name == "span" &&
        parsed.tree.nodes[postedSource].name == "time" &&
        parsed.tree.nodes[bodySource].name == "p", "wrong authored evidence node roles");
}

private void verifyEditorialMetadata(const ref StageEvent event, bool sourceIdentity, bool structureAll) {
    const metadata = event.payload.metadata;
    enforce(metadata.standardValue(StandardMetadataKey.author) == "Staff Reporter" &&
        metadata.standardValue(StandardMetadataKey.title) == "Council publishes transport report" &&
        metadata.standardValue(StandardMetadataKey.date) == "2025-02-01",
        "editorial metadata not retained");
    if (sourceIdentity) {
        string publisherName, language;
        foreach (field; metadata.extensionFields) {
            if (field.key == "publisher-name") publisherName = cast(string) field.value;
            if (field.key == "declared-language") language = cast(string) field.value;
        }
        enforce(publisherName == "Synthetic Gazette" && language == "en-us" &&
            metadata.standardValue(StandardMetadataKey.url) == "https://resource.invalid/news/transport",
            "explicit source identity/canonical metadata not retained");
    }
    if (structureAll) {
        auto markdown = cast(string)event.payload.content.copy;
        enforce(markdown.canFind("|  | C |") && markdown.canFind("می‌روم"),
            "explicit article structure options not retained");
    }
}

// Verify the integrated optional evidence sections through the actual
// registered stage, using independently authored source roles and indices.
// These are not pure lane helper calls or count-overlap proxies.
private JSONValue section(const ref StageEvent event, string wanted) {
    foreach (entry; event.payload.metadata.structuredSections)
        if (entry.sectionId == wanted) return parseJSON(cast(string)entry.payload);
    return JSONValue.init;
}

private void verifyArchitectureEvidence(Plan)(const ref Document root, const ref Plan stage) {
    enum first = "The council published detailed plans for road maintenance and reopened the library after the public consultation.";
    enum second = "Residents can review the maps and proposed schedule at the municipal office before the next independently planned meeting.";
    enum third = "The annual budget includes independent updates about public transport, local infrastructure and community programs.";
    string html = `<html><head><title>Public report</title></head><body><article itemscope itemtype="https://schema.org/NewsArticle"><h1>Public report</h1><div itemprop="articleBody"><p>` ~ first ~
        "</p><p>" ~ second ~ "</p><p>" ~ third ~
        `</p><table><caption>Public schedule</caption><tr><th rowspan="2">Office</th><th>Hours</th></tr><tr><td>Monday at nine</td></tr></table></div></article>
        <div class="republish-popup"><textarea>&lt;p&gt;` ~ first ~ `&lt;/p&gt;&lt;p&gt;` ~ second ~
        `&lt;/p&gt;&lt;p&gt;ALTERNATE UNIQUE CORRECTION retained as supplied evidence.&lt;/p&gt;</textarea></div>
        <section class="comments"><div id="first" itemscope itemtype="https://schema.org/Comment">
        <span itemprop="author">Fixture Reader</span><time itemprop="datePublished" datetime="2026-02-01T09:00:00Z">February 1</time>
        <time itemprop="dateModified" datetime="2026-02-02T09:00:00Z">Edited February 2</time>
        <p itemprop="text">The original reader explains the timetable and asks about the next meeting.</p>
        <div id="second" data-parent-id="first" itemscope itemtype="https://schema.org/Comment"><span itemprop="author">Fixture Child</span>
        <time itemprop="datePublished" datetime="2026-02-03T10:00:00Z">February 3</time>
        <p itemprop="text">The child answers the question and describes another date <time itemprop="dateModified" datetime="2026-02-04">February 4</time> in the body.</p>
        </div></div></section></body></html>`;
    auto events = invoke(root, stage, html);
    auto editorial = ownedArticle(events), reader = ownedDiscussion(events);
    enforce(events.length == 2, "alternate evidence caused extra output children");
    auto text = cast(string)editorial.payload.content.copy;
    enforce(text.canFind(first) && text.canFind(second) && text.canFind(third) &&
            !text.canFind("ALTERNATE UNIQUE CORRECTION") && !text.canFind("original reader"),
            "editorial ownership lost source content or promotes alternate/reader evidence");
    enforce(signature(editorial).length && signature(reader).length,
            "all evidence sections left no room for native MinHash");
    const region = section(editorial, "ownership-region:v1");
    const discussion = section(reader, "discussion-graph:v1");
    const alternate = section(editorial, "alternate-representations:v1");
    enforce(region.type == JSONType.object && discussion.type == JSONType.object &&
        alternate.type == JSONType.object, "missing additive evidence section");
    enforce(section(editorial, "discussion-graph:v1").type == JSONType.null_ &&
        section(reader, "alternate-representations:v1").type == JSONType.null_,
        "ownership evidence is on the wrong child");
    auto parsed = parseHtml(cast(const(ubyte)[]) html, "UTF-8");
    enforce(parsed.isParsed, "authored architecture source did not parse");
    auto tables = region["tables"].array;
    enforce(tables.length == 1 && tables[0]["status"].str == "complete",
        "expected complete authored table source grid");
    auto tableNode = cast(size_t)tables[0]["tableNode"].integer;
    enforce(tableNode < parsed.tree.nodes.length && parsed.tree.nodes[tableNode].name == "table",
        "table source provenance does not identify original table");
    auto anchors = tables[0]["anchors"].array;
    enforce(anchors.length == 3 && anchors[0]["text"].str == "Office" &&
        anchors[0]["effectiveRowSpan"].integer == 2 && anchors[2]["column"].integer == 1 &&
        anchors[2]["text"].str == "Monday at nine", "incorrect table anchor/span evidence");
    foreach (a; anchors) {
        auto node = cast(size_t)a["cellNode"].integer;
        enforce(inside(parsed.tree,node,tableNode) && (parsed.tree.nodes[node].name == "td" ||
            parsed.tree.nodes[node].name == "th"), "cell anchor does not belong to table");
    }
    auto records = alternate["representations"].array;
    enforce(records.length == 1 && records[0]["kind"].str == "republishControl" &&
        records[0]["payload"].str.canFind("ALTERNATE UNIQUE CORRECTION"),
        "alternate evidence lost original unique residual");
    auto representation = records[0];
    auto control = cast(size_t)representation["sourceNode"].integer;
    enforce(control < parsed.tree.nodes.length && parsed.tree.nodes[control].name == "textarea",
        "alternate evidence is not mapped to source control");
    auto vertices = discussion["vertices"].array;
    enforce(vertices.length == 2 && vertices[0]["sourceId"].str == "first" &&
        vertices[1]["sourceId"].str == "second" && vertices[1]["parentOrdinal"].integer == 0 &&
        vertices[1]["parentEvidence"].str == "explicitId", "discussion graph parent authority lost");
    enforce(vertices[0]["author"]["value"].str == "Fixture Reader" &&
        vertices[0]["posted"]["value"].str == "2026-02-01T09:00:00Z" &&
        vertices[0]["modified"]["value"].str == "2026-02-02T09:00:00Z" &&
        vertices[1]["modified"]["state"].str == "unknown",
        "discussion graph conflates author/posted/modified or in-body dates");
    foreach (v; vertices) {
        auto vroot = cast(size_t)v["sourceRoot"].integer;
        foreach (name; ["author","posted","modified"])
            if (v[name]["state"].str == "present")
                enforce(inside(parsed.tree, cast(size_t)v[name]["sourceNode"].integer, vroot),
                    "discussion graph evidence outside original reply");
    }
}

void main(string[] args) {
    enforce(args.length >= 2 && (args[1] == "html-discussion-split" ||
        args[1] == "html-semantic-split" || args[1] == "html-main-content-markdown" ||
        args[1] == "html-ownership-split"),
        "specify experiment stage");
    auto flags = args[2 .. $];
    import std.algorithm : startsWith;
    import std.conv : to;
    import experiments.html_semantic.generalization_resource_modes : generalizedFlagOptions, postGeneralizedFlagOptions;
    enum postPrefix = "--post-mask=";
    enum maskPrefix = "--generalized-mask=";
    uint generalizedMask;
    bool hasMask, postMask;
    foreach (flag; flags) {
        if (flag.startsWith(maskPrefix) || flag.startsWith(postPrefix)) {
            enforce(!hasMask, "duplicate generalization mask");
            hasMask = true;
            postMask = flag.startsWith(postPrefix);
            generalizedMask = flag[postMask ? postPrefix.length : maskPrefix.length .. $].to!uint;
            if (postMask) postGeneralizedFlagOptions(generalizedMask);
            else generalizedFlagOptions(generalizedMask); // validate even if no full stage
        } else enforce(flag == "--source-identity" || flag == "--structure-all" ||
            flag == "--fused" || flag == "--ownership-all", "unknown test option");
    }
    bool sourceIdentity = flags.canFind("--source-identity");
    bool structureAll = flags.canFind("--structure-all");
    bool ownershipAll = flags.canFind("--ownership-all");
    bool fused = flags.canFind("--fused") || ownershipAll;
    enforce(!fused || args[1] == "html-ownership-split", "ownership flags require ownership registration");
    enforce(!hasMask || ownershipAll, "generalization mask requires all prior ownership options");
    auto stage = planFor(args[1], sourceIdentity, structureAll, fused, ownershipAll, generalizedMask, postMask);
    auto legacy = planFor("html-main-content-markdown", sourceIdentity, structureAll);
    auto root = Document(SourceLocator("synthetic", "proof", sourceIdentity ?
        "https://resource.invalid/capture/original.html" : "same-source.html"),
        OutputName("same-source.html"));
    auto a = fixture("I commute by bicycle and think a protected route would help students reach class safely.", true, "Reader One", "2025-02-02T13:00:00Z", sourceIdentity, structureAll);
    auto b = fixture("I usually take the bus, and weekend frequency would improve trips to the library.",
        true, "Reader Two", "2025-02-03T15:00:00Z", sourceIdentity, structureAll);
    auto bare = fixture("", false, "Reader One", "2025-02-02T13:00:00Z", sourceIdentity, structureAll);

    auto base = ownedArticle(invoke(root,legacy,bare));
    if (args[1] == "html-main-content-markdown") {
        auto articleA = ownedArticle(invoke(root, stage, a));
        auto articleB = ownedArticle(invoke(root, stage, b));
        enforce(!articleA.isChild && !articleB.isChild &&
            articleA.payload.document.id == root.id && articleB.payload.document.id == root.id,
            "article-only mode changed document identity");
        enforce(articleA.payload.content.copy == articleB.payload.content.copy &&
            signature(articleA) == signature(articleB),
            "comment mutation changed article-only editorial text or MinHash");
        enforce(articleA.payload.content.copy == base.payload.content.copy &&
            signature(articleA) == signature(base),
            "article-only output retained attached comments");
        foreach (article; [articleA, articleB, base]) verifyEditorialMetadata(article, sourceIdentity, structureAll);
        writeln(JSONValue(["source_identity_optin":JSONValue(sourceIdentity),"structure_optin":JSONValue(structureAll),"article_only":JSONValue(true),"fixture_count":JSONValue(3),
            "root_identity":JSONValue(true),"article_exact_mutation":JSONValue(true),
            "article_exact_comment_free":JSONValue(true),"real_minhash":JSONValue(true)]).toString);
        return;
    }
    auto first = invoke(root,stage,a);
    auto second = invoke(root,stage,b);
    auto replay = invoke(root,stage,a);
    auto primaryA = ownedArticle(first), primaryB = ownedArticle(second);
    auto discussionA = ownedDiscussion(first), discussionB = ownedDiscussion(second);
    enforce(first.length == 2 && second.length == 2 && replay.length == 2,
        "unexpected child cardinality");
    enforce(primaryA.childOrdinal == 0 && primaryB.childOrdinal == 0 &&
        discussionA.childOrdinal == 1 && discussionB.childOrdinal == 1,
        "children not in source-root order");
    foreach (i; 0 .. first.length) {
        enforce(first[i].isChild && second[i].isChild &&
            first[i].parentId == root.id && second[i].parentId == root.id &&
            first[i].childOrdinal == i && second[i].childOrdinal == i &&
            first[i].payload.document.id == second[i].payload.document.id,
            "unstable child identity or lineage");
        enforce(first[i].payload.document.id == replay[i].payload.document.id &&
            first[i].payload.content.copy == replay[i].payload.content.copy && signature(first[i]) == signature(replay[i]),
            "nondeterministic replay");
    }
    enforce(primaryA.payload.document.id != discussionA.payload.document.id,
        "duplicate child identity");
    if (args[1] == "html-discussion-split" || args[1] == "html-ownership-split") {
        verifyReplyEvidence(discussionA, a, "Reader One", "2025-02-02T13:00:00Z",
            "I commute by bicycle and think a protected route would help students reach class safely.");
        verifyReplyEvidence(discussionB, b, "Reader Two", "2025-02-03T15:00:00Z",
            "I usually take the bus, and weekend frequency would improve trips to the library.");
    }
    enforce(primaryA.payload.content.copy == primaryB.payload.content.copy &&
        signature(primaryA) == signature(primaryB),
        "reader mutation changed editorial content or native MinHash");
    enforce(discussionA.payload.content.copy != discussionB.payload.content.copy &&
        signature(discussionA) != signature(discussionB),
        "discussion mutation did not affect independently owned content");
    auto sameModeBare = ownedArticle(invoke(root, stage, bare));
    enforce(primaryA.payload.content.copy == sameModeBare.payload.content.copy &&
        signature(primaryA) == signature(sameModeBare),
        "article differs from comment-free same-mode reference");
    if (!ownershipAll)
        enforce(primaryA.payload.content.copy == base.payload.content.copy &&
            signature(primaryA) == signature(base),
            "compatibility article differs from comment-free legacy reference");
    foreach (article; [primaryA, primaryB, base, sameModeBare]) verifyEditorialMetadata(article, sourceIdentity, structureAll);

    // Actual configured extraction transform at the StageDecision boundary:
    // cancellation must expose neither a half split nor the next input.
    auto extractionIndex = fused ? 0 : 1;
    auto configured = stage.stages[extractionIndex].transform;
    auto registration = stage.stages[extractionIndex].declaration;
    auto declaration = StageDeclaration(stage.stages[extractionIndex].id, registration.passMode,
        ResourceDeclaration(registration.resources.cpuSlots, registration.resources.memoryBytes,
            registration.resources.exclusiveNames.dup));
    StageTransform transform = (StageDocument input) => configured(input);
    auto raw = StageDocument(root, new Content([ContentPiece.own(cast(const(ubyte)[]) a)]));
    auto badRoot = Document(SourceLocator("synthetic", "proof", "invalid-source.html"),
        OutputName("invalid-source.html"));
    auto malformed = StageDocument(badRoot, new Content([ContentPiece.own([cast(ubyte)0xff])]));
    auto cancelled = runStage([raw, malformed], declaration, transform, () => true);
    enforce(cancelled.cancelled && cancelled.processed == 0 && cancelled.events.length == 0,
        "cancel before source emitted a partial decision");
    int polls;
    auto completed = runStage([raw, malformed], declaration, transform, () => ++polls > 1);
    enforce(completed.cancelled && completed.processed == 1 && completed.events.length == 2,
        "cancel after source exposed incomplete split or visited next source");
    auto batch = runStage([raw, malformed], declaration, transform);
    enforce(!batch.cancelled && batch.processed == 2 && batch.events.length == 3 &&
        batch.events[2].kind == EventKind.quarantined && !batch.events[2].isChild,
        "malformed second source emitted a partial child");
    foreach(i; 0 .. 2) {
        enforce(batch.events[i].kind == EventKind.emitted &&
            batch.events[i].payload.document.id == completed.events[i].payload.document.id &&
            batch.events[i].payload.content.copy == completed.events[i].payload.content.copy,
            "prior committed source changed after malformed source");
    }
    // Annotating and extracting in one atomic stage must not publish a
    // partial metadata mutation on extraction abstention. The old sequential
    // pipeline legitimately has a committed earlier annotation before split.
    if (fused) {
        auto oldSplit = planFor("html-discussion-split", sourceIdentity, structureAll);
        string abstaining = "<head><title>Authored metadata</title></head><body></body>";
        auto initial = DocumentMetadata.empty.withExtensionField("upstream-marker",
            cast(immutable(ubyte)[])"already-committed", "upstream");
        auto value = StageDocument(root, new Content([ContentPiece.own(cast(const(ubyte)[])abstaining)]), initial);
        auto chainedFailure = runCompiledJob(value, oldSplit);
        auto atomicFailure = runCompiledJob(value, stage);
        enforce(chainedFailure.length == 1 && atomicFailure.length == 1 &&
            chainedFailure[0].kind == EventKind.quarantined && atomicFailure[0].kind == EventKind.quarantined &&
            chainedFailure[0].reason == "semanticAbstained" && atomicFailure[0].reason == chainedFailure[0].reason,
            "fused extraction abstention changed failure classification");
        enforce(chainedFailure[0].payload.metadata.standardValue(StandardMetadataKey.title) == "Authored metadata" &&
            encodeDocumentMetadataV2(root.id, atomicFailure[0].payload.metadata) == encodeDocumentMetadataV2(root.id, initial),
            "fused stage partially committed its own metadata on abstention");
    }
    // Close a borrowed input owner and collect scratch storage. The child
    // output and metadata must remain independently readable afterwards.
    auto backing = cast(ubyte[]) a.dup;
    bool released;
    auto owner = new DocumentViewOwner(backing,
        () { backing[] = 0xAA; released = true; });
    auto borrowed = StageDocument(root,
        new Content([ContentPiece.borrow(owner.view(0, backing.length))]));
    auto retained = runStage([borrowed], declaration, transform);
    owner.close();
    enforce(released, "source release callback not invoked");
    GC.collect();
    enforce(retained.events.length == 2, "borrowed input did not split");
    foreach(i; 0 .. 2) {
        enforce(retained.events[i].payload.content.copy == batch.events[i].payload.content.copy &&
            encodeDocumentMetadataV2(retained.events[i].payload.document.id,
                retained.events[i].payload.metadata) ==
            encodeDocumentMetadataV2(batch.events[i].payload.document.id,
                batch.events[i].payload.metadata),
            "child retained invalid borrowed/scratch backing");
    }
    if (ownershipAll) verifyArchitectureEvidence(root, stage);
    writeln(JSONValue(["fixture_count":JSONValue(3 + (ownershipAll ? 1 : 0)),"replay":JSONValue(true),
        "lineage":JSONValue(true),"article_exact_legacy_checked":JSONValue(!ownershipAll),
        "article_exact_same_mode_bare":JSONValue(true),
        "article_exact_mutation":JSONValue(true), "real_minhash":JSONValue(true),
        "discussion_changes":JSONValue(true), "editorial_metadata":JSONValue(true),
        "atomic_cancellation":JSONValue(true), "malformed_next_source":JSONValue(true),
        "reply_author_timestamp_body_provenance":JSONValue(args[1] == "html-discussion-split" || args[1] == "html-ownership-split"),
        "source_identity_optin":JSONValue(sourceIdentity), "structure_optin":JSONValue(structureAll),
        "fused":JSONValue(fused), "ownership_all":JSONValue(ownershipAll),
        "atomic_failed_metadata_checked":JSONValue(fused),
        "integrated_architecture_evidence_checked":JSONValue(ownershipAll),
        "generalized_mask":JSONValue(generalizedMask),
        "released_source_ownership":JSONValue(true)]).toString);
}
