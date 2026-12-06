// Independent authored positive stage checks for the new finite option mask.
module experiments.html_semantic.generalization_positive_probe;

import composition.compiler : compileJob;
import composition.job_executor : runCompiledJob;
import content.pieces : Content, ContentPiece;
import domain.document : Document, SourceLocator, OutputName;
import domain.document_metadata : StandardMetadataKey;
import effects.html_semantic_split_stage;
import job.json : parseJobJson;
import stages.contract : StageDocument, StageEvent, EventKind;
import std.algorithm.searching : canFind;
import std.array : replicate;
import std.conv : to;
import std.exception : enforce;
import std.json : JSONValue, JSONType, parseJSON;
import std.stdio : writeln;
import experiments.html_semantic.generalization_resource_modes : generalizedFlagOptions;

private StageEvent[] run(string html, string options, string label) {
    auto spec = parseJobJson(`{"version":3,"stages":[{"id":"probe","implementation":"html-ownership-split","options":{"charset":"UTF-8"`
        ~ options ~ `},"filters":[]}]}`);
    auto compiled = compileJob(spec);
    auto doc = Document(SourceLocator("synthetic", "generalization-positive", label), OutputName("sample.html"));
    return runCompiledJob(StageDocument(doc, new Content([ContentPiece.own(cast(const(ubyte)[]) html)])), compiled);
}

private string text(const ref StageEvent event) {
    return cast(string)event.payload.content.copy;
}

private string section(const ref StageEvent event, string id) {
    foreach (ref source; event.payload.metadata.structuredSections)
        if (source.sectionId == id) return cast(string)source.payload;
    return null;
}

private const(StageEvent)* oneEmitted(const(StageEvent)[] events) {
    enforce(events.length == 1 && events[0].kind == EventKind.emitted && !events[0].sideOutputs.length,
        "expected one actual emitted stage child");
    return &events[0];
}

private const(StageEvent)* findGraph(const(StageEvent)[] events) {
    const(StageEvent)* found;
    foreach (ref const event; events)
        if (event.kind == EventKind.emitted && section(event, "discussion-graph:v1").length) {
            enforce(found is null, "duplicate graph child");
            found = &event;
        }
    return found;
}

private string distinctParagraphs() {
    enum first = "FIRST The township infrastructure review describes repairs to the municipal crossing following extensive public consultation. Independent engineering observations explain how the new materials will affect pedestrian access during construction and how the public may examine the progress records. ";
    enum second = "SECOND The planning board discussed several alternative routes and asked staff to provide a detailed explanation of the temporary diversions. A separate public report will explain the dates and expected operating restrictions at local civic facilities. ";
    enum third = "THIRD Residents submitted comments on the proposed construction timetable and requested more frequent updates. The procurement committee will publish the revised schedule after receiving the independent assessment from the inspection team. ";
    enum fourth = "FOURTH The municipal archives will preserve the complete written record of the review. The next briefing will explain the budget implications and the updated school pedestrian safety provisions. ";
    return "<div><div><p>" ~ first ~ first ~ "</p></div><div><p>" ~ second ~ "</p></div>"
        ~ "<div><p>" ~ third ~ "</p></div><div><p>" ~ fourth ~ "</p></div>"
        ~ "<article><p>OTHER ARTICLE NOT INCLUDED</p></article><dialog><p>MODAL NOT INCLUDED</p></dialog></div>";
}

private void editorial(bool unclassified) {
    enum title = "Township infrastructure review";
    auto fragments = distinctParagraphs();
    auto html = unclassified ?
        "<html><head><meta property='og:type' content='article'><meta property='og:title' content='" ~ title ~
        "'></head><body><main><h1>" ~ title ~ "</h1>" ~ fragments ~ "</main></body></html>" :
        "<article>" ~ fragments ~ "</article>";
    enum base = `,"owned-editorial":true`;
    auto flag = unclassified ? `,"recover-unclassified-editorial":true` : `,"recover-fragmented-editorial":true`;
    auto prior = run(html, base, "editorial-fragment");
    auto after = run(html, base ~ flag, "editorial-fragment");
    auto a = oneEmitted(prior), b = oneEmitted(after);
    enforce(text(*a).canFind("FIRST") && !text(*a).canFind("FOURTH"), "prior fixture lacks editorial selection contrast");
    enforce(text(*b).canFind("FIRST") && text(*b).canFind("SECOND") && text(*b).canFind("THIRD") &&
        text(*b).canFind("FOURTH") && !text(*b).canFind("OTHER ARTICLE NOT INCLUDED") &&
        !text(*b).canFind("MODAL NOT INCLUDED"), "generalized fragment evidence not actually emitted");
    auto meta = parseJSON(section(*b, "semantic-document:v1"));
    if (unclassified)
        enforce(meta["kind"].str == "other" && meta["selection"].str == "compatibility-fallback",
            "unclassified source authority promoted without evidence");
    else
        enforce(meta["kind"].str == "article", "fragmented source article ownership missing");
}

private void tableRepair() {
    enum p = "Municipal engineers reviewed the measurements and published their results following a hearing. They invited residents to review the regional drainage plan and the published inspection schedules. ";
    enum table = "<table><thead><tr><th id='header-period'>Measurement period</th><th id='district'>District</th></tr></thead><tbody><tr><td headers='header-period'>2037</td><td headers='district'>West</td></tr></tbody></table>";
    enum html = "<article><div class='article-content'><p>" ~ p ~ p ~ "</p><p>" ~ p ~ p ~ "</p>" ~ table ~ "</div></article>";
    enum base = `,"owned-editorial":true,"include-region-evidence":true`;
    auto prior = run(html, base, "grid-repair"), after = run(html, base ~ `,"repair-source-table-headers":true`, "grid-repair");
    auto a = oneEmitted(prior), b = oneEmitted(after);
    enforce(!text(*a).canFind("Measurement period") && text(*b).canFind("Measurement period") &&
        text(*a).canFind("2037") && text(*b).canFind("2037"), "header recovery positive contrast missing");
    auto grid = parseJSON(section(*b, "ownership-region:v1"));
    enforce(grid["tables"].array.length == 1 && grid["tables"][0]["status"].str == "complete" &&
        grid["tables"][0]["anchors"][0]["text"].str == "Measurement period" &&
        grid["tables"][0]["anchors"][0]["header"].boolean, "header source grid not complete");
    enforce(section(*a, "semantic-document:v1") == section(*b, "semantic-document:v1"),
        "header recovery changed selected editorial owner");
}

private void widgetAlternate() {
    enum article = "<article id='post-76'><h1>Municipal garden schedule</h1><p>The local garden committee has released its maintenance plan and invited residents to participate in the next public discussion about access and temporary closures.</p><p>The full record of the consultation will be posted at the library after the committee receives the written comments.</p></article>";
    enum piece = "A separately declared publisher representation retains an additional correction and explanation of the new maintenance timetable.";
    auto payload = ("<p>" ~ piece ~ "</p>").replicate(100);
    auto escaped = ("&lt;p&gt;" ~ piece ~ "&lt;/p&gt;").replicate(100);
    auto modal = "<div id='republication-tracker-tool-modal' style='display:none' role='dialog' aria-modal='true' aria-labelledby='republish-modal-label' data-postid='76'>"
        ~ "<div id='republication-tracker-tool-modal-content' style='display:none'><h2 id='republish-modal-label'>Republish this article</h2>"
        ~ "<textarea id='republication-tracker-tool-shareable-content' readonly>" ~ escaped ~ "</textarea></div></div>";
    auto html = "<main><header>" ~ modal ~ "</header>" ~ article ~ "</main>";
    enum base = `,"owned-editorial":true,"include-alternates":true`;
    auto prior = run(html, base, "widget-alternate"), after = run(html, base ~ `,"generalize-alternates":true`, "widget-alternate");
    auto a = oneEmitted(prior), b = oneEmitted(after);
    enforce(text(*a) == text(*b), "declared alternate changed editorial output");
    auto evidence = parseJSON(section(*b, "alternate-representations:v1"));
    enforce(evidence["representations"].array.length == 1 &&
        evidence["representations"][0]["payload"].str == payload &&
        evidence["representations"][0]["sourceOwnerEvidence"].str == "declaredPostIdentifier" &&
        ("routing" !in evidence.object), "declared widget exact inert source payload missing");
    auto old = section(*a, "alternate-representations:v1");
    if (old.length) enforce(parseJSON(old)["representations"].array.length == 0,
        "prior fixture lacks alternate discovery contrast");
}

private void structuredAlternate() {
    enum canonical = "https://synthetic.example.invalid/review/88";
    enum declared = "Structured publisher text and an explicitly supplied correction.";
    enum p = "The municipal review documents bridge repairs and explains the budget proposal. Residents may inspect the complete report at the public office and submit further observations. ";
    auto html = "<html><head><link rel='canonical' href='" ~ canonical ~ "'><script type='application/ld+json'>"
        ~ `{"@context":"https://schema.org","@type":"Article","url":"` ~ canonical ~ `","articleBody":"` ~ declared ~ `"}`
        ~ "</script></head><body><article><p>" ~ p ~ p ~ "</p><p>Separate visible source paragraph about the next civic meeting.</p></article></body></html>";
    enum base = `,"include-alternates":true`;
    auto prior = run(html, base, "structured-alternate"), after = run(html, base ~ `,"generalize-structured-alternates":true`, "structured-alternate");
    auto a = oneEmitted(prior), b = oneEmitted(after);
    enforce(text(*a) == text(*b) && !text(*b).canFind(declared), "structured alternate altered visible editorial fingerprint text");
    auto evidence = parseJSON(section(*b, "alternate-representations:v1"));
    enforce(evidence["representations"].array.length == 1 &&
        evidence["representations"][0]["payload"].str == declared &&
        evidence["representations"][0]["sourceOwnerEvidence"].str == "declaredCanonicalPage",
        "canonical structured alternate exact source authority missing");
    auto old = section(*a, "alternate-representations:v1");
    if (old.length) enforce(parseJSON(old)["representations"].array.length == 0,
        "prior fixture lacks structured discovery contrast");
}

private void discussion() {
    string post(bool lead, string id, string dateText) {
        auto role = lead ? "topic" : "reply";
        auto href = lead ? "https://synthetic.example.invalid/forums/topic/sample/" :
            "https://synthetic.example.invalid/forums/topic/sample/#post-" ~ id;
        return "<div id='post-" ~ id ~ "' class='post-" ~ id ~ " status-publish type-" ~ role ~
            (lead ? "" : " reply bbp-parent-topic-700") ~ "'><div class='bbp-" ~ role ~ "-author'>"
            ~ "<div class='bbp-" ~ role ~ "-author-info'><p class='bbp-user-nicename'>Reader " ~ id ~ "</p></div>"
            ~ "<p class='bbp-" ~ role ~ "-post-date'><a class='bbp-" ~ role ~ "-permalink' title='#" ~ id ~ "' href='" ~ href ~ "'>"
            ~ dateText ~ "</a></p></div><div class='bbp-" ~ role ~ "-content'><p>Authored forum text " ~ id ~
            " with carefully witnessed source content.</p><blockquote>Quoted source material.</blockquote></div></div>";
    }
    auto html = "<body class='bbpress single-topic postid-700'><div class='content'><h2 id='post-700'>Local thread heading</h2><div id='bbpress-forums'>"
        ~ "<ul class='bbp-lead-topic' id='bbp-topic-700-lead'><li class='bbp-body'>"
        ~ post(true, "700", "Some time ago")
        ~ "</li></ul><div class='bbp-pagination'><div class='bbp-pagination-count'>Pagination</div></div>"
        ~ "<ul class='bbp-replies' id='topic-700-replies'><li class='bbp-body'>"
        ~ post(false, "701", "<time itemprop='datePublished' datetime='2026-02-20T13:00:00Z'>20 February</time>")
        ~ "</li></ul><div class='bbp-no-reply'>Forum reply policy.</div></div></div></body>";
    enum base = `,"include-discussion-graph":true`;
    auto previous = run(html, base, "conventional-forum"), after = run(html, base ~ `,"generalize-discussion":true`, "conventional-forum");
    enforce(findGraph(previous) is null, "prior fixture already admits conventional graph");
    auto found = findGraph(after);
    enforce(found !is null && text(*found).canFind("Authored forum text 700") &&
        text(*found).canFind("Authored forum text 701"), "conventional graph source bodies not emitted");
    auto graph = parseJSON(section(*found, "discussion-graph:v1"));
    enforce(graph["vertices"].array.length == 2 &&
        graph["vertices"][0]["author"]["value"].str == "Reader 700" &&
        graph["vertices"][1]["author"]["value"].str == "Reader 701" &&
        graph["vertices"][0]["posted"]["state"].str == "unknown" &&
        graph["vertices"][1]["posted"]["value"].str == "2026-02-20T13:00:00Z",
        "conventional graph borrowed or omitted exact source metadata");
}

private void support(bool column) {
    enum p = "The local researchers recorded measurements for a public water quality report after the community planning meeting. ";
    enum note = "Independent explanatory notes are outside the selected compatibility body, not a source table.";
    enum table = "<table><thead><tr><th>Sample depth</th><th>Reading</th></tr></thead><tbody><tr><td>13</td><td>19</td></tr></tbody></table>";
    auto body = "<h1>Water report</h1><ul><li>" ~ p.replicate(8) ~ "</li></ul><p>" ~ note ~ "</p>" ~ table;
    auto html = column ? "<div class='main_col'>" ~ body ~ "</div>" : "<main>" ~ body ~ "</main>";
    enum base = `,"owned-editorial":true,"include-region-evidence":true`;
    enum supportFlag = `,"include-document-support":true`;
    auto prior = run(html, base ~ (column ? supportFlag : ""), "document-support");
    auto after = run(html, base ~ supportFlag ~ (column ? `,"include-primary-column-support":true` : ""), "document-support");
    auto a = oneEmitted(prior), b = oneEmitted(after);
    enforce(!text(*a).canFind("Sample depth") && text(*b).canFind("Sample depth") &&
        text(*b).canFind("recorded measurements") && !text(*b).canFind("Independent explanatory notes"),
        "document-support table association did not preserve bounded editorial compatibility");
    auto grid = parseJSON(section(*b, "ownership-region:v1"));
    enforce(grid["role"].str == "other" && grid["tables"].array.length == 1 &&
        grid["tables"][0]["status"].str == "complete" && grid["tables"][0]["anchors"].array.length == 4,
        "document-support exact source grid missing or owner promoted");
}

private void metadataReconciliation() {
    enum title = "城市水務報告";
    enum decorated = title ~ " | 公共服務入口";
    enum canonical = "https://example.invalid/notice";
    enum first = "The municipal water services report summarized the independent observations and the inspection committee discussed their implications. Residents may review the complete schedule and submit additional comments to the public planning office.";
    enum second = "The next meeting will explain the revised timetable and publish updates about the local facilities. The staff also prepared a written record describing the measurements and the expected maintenance procedures.";
    auto html = "<html lang='zh-Hant'><head><title>" ~ decorated ~ "</title>"
        ~ "<meta name='og:title' content='" ~ title ~ "'><link rel='canonical' href='/notice'>"
        ~ "<script type='application/ld+json'>"
        ~ `{"@context":"https://schema.org","@type":["Article","Report"],"headline":"城市水務報告","author":{"name":"撰寫人"},"datePublished":"2025-04-03T11:30:00+08:00","dateModified":"2025-04-04T11:30:00+08:00","publisher":{"@type":"Organization","name":"Civic publisher"}}`
        ~ "</script></head><body><main><h1>" ~ title ~ "</h1><p>" ~ first ~ "</p><p>" ~ second ~ "</p></main></body></html>";
    enum base = `,"annotate-source-metadata":true,"source-url-from-record-key":true,"include-source-identity":true`;
    auto prior = run(html, base, canonical), after = run(html, base ~ `,"reconcile-source-evidence":true`, canonical);
    auto a = oneEmitted(prior), b = oneEmitted(after);
    enforce(text(*a) == text(*b), "source metadata reconciliation changed editorial content");
    auto old = a.payload.metadata, observed = b.payload.metadata;
    enforce(old.standardValue(StandardMetadataKey.title) == decorated &&
        !old.hasStandardField(StandardMetadataKey.author) && !old.hasStandardField(StandardMetadataKey.date),
        "prior metadata fixture lacks explicit authority contrast");
    enforce(observed.standardValue(StandardMetadataKey.title) == title &&
        observed.standardValue(StandardMetadataKey.author) == "撰寫人" &&
        observed.standardValue(StandardMetadataKey.date) == "2025-04-03" &&
        observed.standardValue(StandardMetadataKey.url) == canonical &&
        old.standardValue(StandardMetadataKey.url) == canonical, "reconciled standard source fields differ");
    foreach (key; [StandardMetadataKey.title, StandardMetadataKey.author, StandardMetadataKey.date, StandardMetadataKey.url])
        enforce(observed.standardSourceStage(key) == "html-metadata-annotate", "standard source attribution changed");
    string value(const ref typeof(observed) meta, string key) {
        foreach (ref field; meta.extensionFields) if (field.key == key) {
            enforce(field.sourceStage == "html-metadata-annotate", "extension source attribution changed");
            return cast(string)field.value;
        }
        return null;
    }
    enforce(!value(old, "publisher-name").length && !value(old, "modified-date").length &&
        value(observed, "publisher-name") == "Civic publisher" &&
        value(observed, "modified-date") == "2025-04-04" &&
        value(observed, "declared-language") == "zh-hant" &&
        value(old, "declared-language") == "zh-hant" &&
        old.structuredSections.length == observed.structuredSections.length,
        "reconciled extension metadata borrowed or omitted exact source evidence");
}

void main(string[] args) {
    enforce(args.length == 2, "specify finite generalization mask");
    auto mask = args[1].to!uint;
    generalizedFlagOptions(mask);
    JSONValue[string] passed;
    if (mask & 1) { editorial(false); passed["recover-fragmented-editorial"] = JSONValue(true); }
    if (mask & 2) { tableRepair(); passed["repair-source-table-headers"] = JSONValue(true); }
    if (mask & 4) { widgetAlternate(); passed["generalize-alternates"] = JSONValue(true); }
    if (mask & 8) { discussion(); passed["generalize-discussion"] = JSONValue(true); }
    if (mask & 16) { metadataReconciliation(); passed["reconcile-source-evidence"] = JSONValue(true); }
    if (mask & 32) { editorial(true); passed["recover-unclassified-editorial"] = JSONValue(true); }
    if (mask & 64) { support(false); passed["include-document-support"] = JSONValue(true); }
    if (mask & 128) { support(true); passed["include-primary-column-support"] = JSONValue(true); }
    if (mask & 256) { structuredAlternate(); passed["generalize-structured-alternates"] = JSONValue(true); }
    writeln(JSONValue(["mask": JSONValue(mask), "positive_stage_checks": JSONValue(passed)]).toString);
}
