/// Concrete self-registering stage that exposes issue #335 Slice 2's
/// library-level `effects.html_main_content_markdown.extractMainContentMarkdown`
/// combinator through the `extract` command (issue #431), the way
/// `html_main_content_stage.d` and `html_markdown_stage.d` already expose
/// their respective pure modules. That combinator itself is unchanged: it
/// runs `extractMainContent`'s selection exactly as `html-main-content`
/// does, then renders only the winning subtree as Markdown via
/// `renderMarkdownFrom` -- the same renderer `html-markdown` uses for the
/// whole document. This stage is the CLI/stage wiring `html_main_content_
/// markdown.d`'s own module doc explicitly deferred as "a separate, later,
/// real product decision".
///
/// Mirrors `html_main_content_stage.d`'s shape (raw-byte cap, `parseHtml`,
/// pure transform, abstention quarantines the whole document) rather than
/// `html_markdown_stage.d`'s (which never abstains) because -- like
/// `html-main-content` -- this stage's success is conditional on
/// `extractMainContent` finding a selectable candidate at all; on either
/// success status (`MainContentStatus.selected` or, per issue #438 below,
/// `.selectedStructuredData`) the content is replaced with Markdown
/// (`result.markdown`) instead of `MainContentResult.text`'s flattened
/// plain text.
///
/// Issue #438: `result.status == selectedStructuredData` (issue #411's
/// JSON-LD structured-data fallback -- content recovered from a page's own
/// `<script type="application/ld+json">` when the ordinary DOM pass
/// abstained) used to fall through to the same quarantine branch as a
/// genuine abstention, with the bare status name `"selectedStructuredData"`
/// as the reason -- silently dropping real recovered content and leaving a
/// reason string indistinguishable, by name alone, from an actual
/// abstention. `effects.html_main_content_markdown.extractMainContentMarkdown`
/// now populates `.markdown` for this status too (see that module's doc
/// comment for how, given there is no tree node for this status to render
/// from), so this stage accepts it as a second success status exactly like
/// `html_main_content_stage.d` accepts both on the plain-text path.
module effects.html_main_content_markdown_stage;

import content.pieces : Content, ContentPiece;
import effects.html_main_content : HtmlMainContentOutputLimit, MainContentStatus;
import effects.html_main_content_markdown : extractMainContentMarkdown,
    MainContentMarkdownResult;
import effects.html_markdown : HtmlMarkdownOutputLimit, MarkdownRenderOptions;
import effects.html_metadata_annotation : annotateHtmlMetadataFromTree;
import effects.html_tree : HtmlFailureReason, checkedHtmlByteLimit,
    defaultExtractHtmlBytes, parseHtml;
import stages.contract : PassMode, ResourceDeclaration, StageDecision,
    StageDeclaration, StageDocument;
import stages.registry : ConfiguredStageTransform, FilterPlacement,
    HtmlOutputShape, OptionDeclaration, OptionType, SideOutputCapability,
    StageCardinality, StageConfiguration, StageOptions, StageRegistration,
    registerStage;
import std.conv : to;
import std.exception : enforce;

private class HtmlMainContentMarkdownConfiguration : StageConfiguration {
    string charset;
    size_t byteLimit;
    bool gfmHeaderlessTables;
    bool gfmTableSpans;
    bool preserveJoinControls;
    bool annotateSourceMetadata;
    this(string charset, size_t byteLimit, bool gfmHeaderlessTables, bool gfmTableSpans,
            bool preserveJoinControls, bool annotateSourceMetadata) immutable {
        this.charset = charset;
        this.byteLimit = byteLimit;
        this.gfmHeaderlessTables = gfmHeaderlessTables;
        this.gfmTableSpans = gfmTableSpans;
        this.preserveJoinControls = preserveJoinControls;
        this.annotateSourceMetadata = annotateSourceMetadata;
    }
}

private StageDecision applyHtmlMainContentMarkdown(StageDocument input,
        immutable(StageConfiguration) configuration) pure {
    auto configured = cast(immutable(HtmlMainContentMarkdownConfiguration)) configuration;
    enforce(configured !is null, "invalid html-main-content-markdown configuration");
    auto charset = configured.charset;
    auto byteLimit = configured.byteLimit;
    if (input.content.size > byteLimit)
        return StageDecision.quarantine("rawLimit");
    auto raw = input.content.copy();
    auto outcome = parseHtml(raw, charset, input.document.source.recordKey, byteLimit);
    if (!outcome.isParsed) {
        auto failure = outcome.failure;
        auto reason = failure.reason.to!string;
        if (failure.reason == HtmlFailureReason.decode) {
            reason ~= ":" ~ failure.decodeReason.to!string;
            if (failure.hasOffendingOffset)
                reason ~= "@" ~ failure.offendingOffset.to!string;
        }
        return StageDecision.quarantine(reason);
    }
    // Match the sequential operation order (including annotation errors),
    // but keep metadata local until extraction succeeds. A quarantine returns
    // the original stage input rather than partially committed annotation.
    auto metadata = input.metadata;
    if (configured.annotateSourceMetadata)
        metadata = annotateHtmlMetadataFromTree(metadata, outcome.tree);
    MainContentMarkdownResult result;
    try result = extractMainContentMarkdown(outcome.tree, MarkdownRenderOptions(
        gfmHeaderlessTables: configured.gfmHeaderlessTables,
        gfmTableSpans: configured.gfmTableSpans,
        preserveJoinControls: configured.preserveJoinControls));
    catch (HtmlMainContentOutputLimit) return StageDecision.quarantine("outputLimit");
    catch (HtmlMarkdownOutputLimit) return StageDecision.quarantine("outputLimit");
    // Issue #438: accept both success statuses, matching
    // `html_main_content_stage.d`'s own plain-text-path check
    // (`result.status != selected && result.status != selectedStructuredData`)
    // exactly. `extractMainContentMarkdown` now populates `.markdown` for
    // `selectedStructuredData` too (see that module's doc comment), so
    // quarantining it here would silently drop real recovered content under
    // a reason indistinguishable from a genuine abstention -- the bug this
    // issue reports.
    if (result.status != MainContentStatus.selected &&
            result.status != MainContentStatus.selectedStructuredData)
        return StageDecision.quarantine(result.status.to!string);
    input.metadata = metadata;
    input.content = new Content([ContentPiece.own(cast(const(ubyte)[]) result.markdown)]);
    return StageDecision.map(input);
}

private ConfiguredStageTransform factory(const ref StageOptions options) {
    auto chosen = "charset" in options;
    auto charset = chosen is null ? null : chosen.asText();
    auto configuredLimit = "max-html-bytes" in options;
    auto byteLimit = configuredLimit is null ? defaultExtractHtmlBytes :
        checkedHtmlByteLimit(configuredLimit.asInteger());
    auto headerless = "gfm-headerless-tables" in options;
    const gfmHeaderlessTables = headerless !is null && headerless.asBoolean;
    auto spans = "gfm-table-spans" in options;
    const gfmTableSpans = spans !is null && spans.asBoolean;
    auto joinControls = "preserve-join-controls" in options;
    const preserveJoinControls = joinControls !is null && joinControls.asBoolean;
    auto annotate = "annotate-source-metadata" in options;
    const annotateSourceMetadata = annotate !is null && annotate.asBoolean;
    return ConfiguredStageTransform(&applyHtmlMainContentMarkdown,
        new immutable HtmlMainContentMarkdownConfiguration(charset, byteLimit, gfmHeaderlessTables, gfmTableSpans,
            preserveJoinControls, annotateSourceMetadata));
}

static this() {
    // Issue #447: parses `.content` as HTML and replaces it with rendered
    // Markdown -- a later HTML-consuming stage in the same pipeline must
    // not receive this stage's output as if it were still HTML.
    auto registration = StageRegistration(StageDeclaration("html-main-content-markdown",
        PassMode.singlePass, ResourceDeclaration(1, 32 * 1024 * 1024)),
        [OptionDeclaration("charset", OptionType.text),
         OptionDeclaration("max-html-bytes", OptionType.integer),
         OptionDeclaration("gfm-headerless-tables", OptionType.boolean),
         OptionDeclaration("gfm-table-spans", OptionType.boolean),
         OptionDeclaration("preserve-join-controls", OptionType.boolean),
         OptionDeclaration("annotate-source-metadata", OptionType.boolean)], null, null, &factory,
        FilterPlacement.none, StageCardinality.oneToOne, SideOutputCapability.none);
    registration.requiresRawHtmlInput = true;
    registration.producesHtmlShape = HtmlOutputShape.nonHtml;
    registerStage(registration);
}

unittest {
    import composition.compiler : compileJob;
    import composition.executor : runCompiledStage;
    import domain.document : Document, OutputName, SourceLocator;
    import job.json : parseJobJson;
    import stages.contract : EventKind;
    import std.algorithm.searching : canFind;
    import std.exception : enforce;

    auto spec = parseJobJson(`{"version":3,"stages":[{"id":` ~
        `"extract","implementation":"html-main-content-markdown","options":{},"filters":[]}]}`);
    auto plan = compileJob(spec);
    enforce(plan.stages.length == 1);
    auto document = Document(SourceLocator("local-html:v1", "/tmp", "a.html"),
        OutputName("a.html.md"));

    // Successful selection replaces content with Markdown, scoped to the
    // selected subtree only -- a sibling <nav> never appears in the output.
    string longParagraph;
    foreach (_; 0 .. 25) longParagraph ~= "Article body sentence. ";
    string html = "<nav>Home About Contact</nav>" ~
        "<article><h1>Title</h1><p>" ~ longParagraph ~ "</p></article>";
    auto input = StageDocument(document,
        new Content([ContentPiece.own(cast(const(ubyte)[]) html)]));
    auto result = runCompiledStage([input], plan.stages[0]);
    enforce(result.events.length == 1 && result.events[0].kind == EventKind.emitted);
    string bytes;
    foreach (piece; result.events[0].payload.content.pieces())
        foreach (i; 0 .. piece.size) bytes ~= cast(char)piece.at(i);
    enforce(bytes.canFind("# Title"), "must contain real Markdown heading syntax");
    enforce(!bytes.canFind("Home") && !bytes.canFind("Contact"),
        "boilerplate nav text must not appear in the selected-subtree Markdown");

    // Abstention (below-threshold nav content) quarantines with the status
    // name, same as plain-text `html-main-content`.
    auto navInput = StageDocument(document,
        new Content([ContentPiece.own(cast(const(ubyte)[]) "<nav>Home About</nav>")]));
    auto navResult = runCompiledStage([navInput], plan.stages[0]);
    enforce(navResult.events.length == 1 &&
        navResult.events[0].kind == EventKind.quarantined &&
        navResult.events[0].reason == "abstainedBelowThreshold",
        "abstention must quarantine with the status name");

    // Issue #438 regression: a page whose only real content is recovered
    // via issue #411's JSON-LD structured-data fallback (chrome-only DOM
    // that abstains on its own, plus a schema.org HowTo `<script
    // type="application/ld+json">` carrying the actual content) must be
    // emitted with real Markdown, not silently quarantined under the bare
    // status name `"selectedStructuredData"` the way it was before this fix
    // (indistinguishable, by that reason string alone, from a genuine
    // abstention).
    string structuredParagraph;
    foreach (_; 0 .. 25) structuredParagraph ~= "Article body sentence. ";
    string structuredHtml = "<nav>Home About Contact</nav>" ~
        `<script type="application/ld+json">` ~
        `{"@type":"HowTo","step":[{"@type":"HowToStep","itemListElement":` ~
        `{"@type":"HowToDirection","text":"<p>` ~ structuredParagraph ~ `</p>"}}]}` ~
        `</script>`;
    auto structuredInput = StageDocument(document,
        new Content([ContentPiece.own(cast(const(ubyte)[]) structuredHtml)]));
    auto structuredResult = runCompiledStage([structuredInput], plan.stages[0]);
    enforce(structuredResult.events.length == 1 &&
        structuredResult.events[0].kind == EventKind.emitted,
        "selectedStructuredData must be emitted, not quarantined (issue #438)");
    string structuredBytes;
    foreach (piece; structuredResult.events[0].payload.content.pieces())
        foreach (i; 0 .. piece.size) structuredBytes ~= cast(char)piece.at(i);
    enforce(structuredBytes.canFind("Article body sentence"),
        "recovered JSON-LD content must reach the emitted output");
    enforce(!structuredBytes.canFind("Home") && !structuredBytes.canFind("Contact"),
        "the abstaining <nav> DOM must not leak into structured-data-recovered output");
}

unittest {
    import composition.compiler : compileJob;
    import composition.executor : runCompiledStage;
    import domain.document : Document, OutputName, SourceLocator;
    import effects.html_markdown_stage;
    import job.json : parseJobJson, jobIdentity;
    import stages.contract : EventKind;
    import std.algorithm.searching : canFind;
    import std.array : replace;
    import std.exception : collectException;

    string prose;
    foreach (_; 0 .. 24) prose ~= "Independent council planning report. ";
    auto html = "<article><p>" ~ prose ~ "</p><table><tr><td>A</td><td>B</td></tr>" ~
        "<tr><td>C</td><td>D</td></tr></table></article>";
    auto document = Document(SourceLocator("local-html:v1", "/tmp", "table.html"),
        OutputName("table.html.md"));
    foreach (stageName; ["html-markdown", "html-main-content-markdown"]) {
        string run(string options) {
            auto spec = parseJobJson(`{"version":3,"stages":[{"id":"extract","implementation":"` ~
                stageName ~ `","options":` ~ options ~ `,"filters":[]}]}`);
            auto plan = compileJob(spec);
            enforce(plan.identity == jobIdentity(spec), "existing canonical spec identity remains authoritative");
            auto input = StageDocument(document, new Content([ContentPiece.own(cast(const(ubyte)[])html)]));
            auto result = runCompiledStage([input], plan.stages[0]);
            enforce(result.events.length == 1 && result.events[0].kind == EventKind.emitted);
            return cast(string)result.events[0].payload.content.copy();
        }
        const legacy = run("{}");
        enforce(legacy.canFind("| A | B |") && legacy.canFind("| C | D |"));
        enforce(!legacy.canFind("|---|---|"));
        enforce(run(`{"gfm-headerless-tables":false}`) == legacy);
        const enabled = run(`{"gfm-headerless-tables":true}`);
        enforce(enabled == legacy.replace("| A | B |", "| | |\n|---|---|\n| A | B |"));
        enforce(collectException(run(`{"gfm-headerless-tables":"true"}`)) !is null,
            "option type must be boolean");
        enforce(run(`{"gfm-table-spans":false}`) == legacy);
        enforce(collectException(run(`{"gfm-table-spans":"true"}`)) !is null,
            "span option type must be boolean");
        const original = html;
        html = "<article><p>" ~ prose ~ "</p><table><tr><th rowspan='2'>A</th><th>B</th></tr>" ~
            "<tr><td>C</td></tr></table></article>";
        const unaligned = run("{}");
        enforce(unaligned.canFind("| C |  |"));
        const aligned = run(`{"gfm-table-spans":true}`);
        enforce(aligned.canFind("|  | C |"));
        enforce(!aligned.canFind("| C |  |"));
        html = original;
        enforce(run(`{"preserve-join-controls":false}`) == legacy);
        enforce(collectException(run(`{"preserve-join-controls":"true"}`)) !is null);
        html = "<article><p>" ~ prose ~ "می\u200cرود\u202e</p></article>";
        const joined = run(`{"preserve-join-controls":true}`);
        enforce(joined.canFind("می\u200cرود") && !joined.canFind("\u202e"));
        enforce(!run("{}").canFind("\u200c"));
        html = original;
    }
}

// Issue #681: table cells (`<th>`, `<td>`) inside a selected article must not
// be pruned by boilerplate id/class keyword matching (e.g., `id='header-ref'`),
// which otherwise drops the header cell and shifts surviving column labels into
// the wrong columns.
unittest {
    import composition.compiler : compileJob;
    import composition.executor : runCompiledStage;
    import domain.document : Document, OutputName, SourceLocator;
    import job.json : parseJobJson;
    import stages.contract : EventKind;
    import std.algorithm.searching : canFind;

    enum text = "The council published these independent observations following a review of the regional water infrastructure. " ~
        "Researchers collected measurements at designated locations over several weeks and submitted the results to the public meeting. ";
    enum table = "<table><thead><tr><th id='header-ref'>Measured year</th><th id='site'>Location</th></tr></thead>" ~
        "<tbody><tr><td headers='header-ref'>2042</td><td headers='site'>North</td></tr></tbody></table>";
    enum page = "<article><div class='article-content'><p>" ~ text ~ text ~ "</p><p>" ~ text ~ text ~ "</p>" ~ table ~ "</div></article>";

    auto spec = parseJobJson(`{"version":3,"stages":[{"id":"extract","implementation":"html-main-content-markdown","options":{},"filters":[]}]}`);
    auto plan = compileJob(spec);
    auto doc = Document(SourceLocator("local-html:v1", "/tmp", "table-header-681.html"),
        OutputName("table-header-681.html.md"));
    auto input = StageDocument(doc, new Content([ContentPiece.own(cast(const(ubyte)[])page)]));
    auto result = runCompiledStage([input], plan.stages[0]);
    enforce(result.events.length == 1 && result.events[0].kind == EventKind.emitted);
    const md = cast(string)result.events[0].payload.content.copy();
    enforce(md.canFind("| Measured year | Location | \n|---|---|\n| 2042 | North |"),
        "expected preserved table header row in default html-main-content-markdown output, got:\n" ~ md);
    enforce(!md.canFind("| Location |  |"),
        "surviving column label must not shift into the dropped header cell's column");

    // Also verify `<td>` cells with boilerplate-like id/class attributes, and
    // neutral cells sandwiched between negative-keyword cells, are not pruned.
    enum tdPage = "<article><div class='article-content'><p>" ~ text ~ text ~ "</p><p>" ~ text ~ text ~ "</p>" ~
        "<table><thead><tr><th class='header-col'>Measured year</th><th>Status</th><th class='footer-col'>Location</th></tr></thead>" ~
        "<tbody><tr><td id='header-cell'>2042</td><td>Active</td><td class='sidebar-cell'>North</td></tr></tbody></table></div></article>";
    auto tdInput = StageDocument(doc, new Content([ContentPiece.own(cast(const(ubyte)[])tdPage)]));
    auto tdResult = runCompiledStage([tdInput], plan.stages[0]);
    enforce(tdResult.events.length == 1 && tdResult.events[0].kind == EventKind.emitted);
    const tdMd = cast(string)tdResult.events[0].payload.content.copy();
    enforce(tdMd.canFind("| Measured year | Status | Location | \n|---|---|---|\n| 2042 | Active | North |"),
        "expected preserved <th> and <td> cells with boilerplate-like id/class, got:\n" ~ tdMd);

    // Explicitly hidden cells (`style='display:none'`) must still be excluded.
    enum hiddenCellPage = "<article><div class='article-content'><p>" ~ text ~ text ~ "</p><p>" ~ text ~ text ~ "</p>" ~
        "<table><thead><tr><th style='display:none'>Secret</th><th>Location</th></tr></thead>" ~
        "<tbody><tr><td style='display:none'>Hidden</td><td>North</td></tr></tbody></table></div></article>";
    auto hiddenInput = StageDocument(doc, new Content([ContentPiece.own(cast(const(ubyte)[])hiddenCellPage)]));
    auto hiddenResult = runCompiledStage([hiddenInput], plan.stages[0]);
    enforce(hiddenResult.events.length == 1 && hiddenResult.events[0].kind == EventKind.emitted);
    const hiddenMd = cast(string)hiddenResult.events[0].payload.content.copy();
    enforce(!hiddenMd.canFind("Secret") && !hiddenMd.canFind("Hidden") &&
        hiddenMd.canFind("| Location | \n|---|\n| North |"),
        "explicitly hidden table cells must still be excluded, got:\n" ~ hiddenMd);

    // Table cells inside a DiscussionForumPosting (and its typed Comment replies)
    // must likewise not be blocked by `discussionReplyMask`'s negative keyword check.
    enum forumPage = "<div itemscope itemtype='https://schema.org/DiscussionForumPosting'>" ~
        "<p>" ~ text ~ text ~ "</p>" ~ table ~
        "<div itemprop='comment' itemscope itemtype='https://schema.org/Comment'>" ~
        "<p>Independent follow-up observations from the community inspection.</p>" ~
        "<table><thead><tr><th id='header-reply'>Reply year</th><th id='reply-site'>Zone</th></tr></thead>" ~
        "<tbody><tr><td id='footer-val'>2043</td><td>South</td></tr></tbody></table>" ~
        "</div></div>";
    auto forumInput = StageDocument(doc, new Content([ContentPiece.own(cast(const(ubyte)[])forumPage)]));
    auto forumResult = runCompiledStage([forumInput], plan.stages[0]);
    enforce(forumResult.events.length == 1 && forumResult.events[0].kind == EventKind.emitted);
    const forumMd = cast(string)forumResult.events[0].payload.content.copy();
    enforce(forumMd.canFind("| Measured year | Location | \n|---|---|\n| 2042 | North |"),
        "expected preserved table header row inside DiscussionForumPosting, got:\n" ~ forumMd);
    enforce(forumMd.canFind("| Reply year | Zone | \n|---|---|\n| 2043 | South |"),
        "expected preserved table cells inside DiscussionForumPosting Comment reply, got:\n" ~ forumMd);

    // Non-cell table boilerplate invariants must remain pruned:
    // `<table class="sidebar">`, `<tr class="footer">`, and `<nav>` inside a table.
    enum prunedPage = "<article><div class='article-content'><p>" ~ text ~ text ~ "</p><p>" ~ text ~ text ~ "</p>" ~
        "<table class='sidebar'><tr><th>Sidebar Heading</th><td>Sidebar Body</td></tr></table>" ~
        "<table><thead><tr><th id='header-ref'>Measured year</th><th>Location</th></tr></thead>" ~
        "<tbody><tr><td>2042</td><td>North<nav>Table Nav Link</nav></td></tr>" ~
        "<tr class='footer'><td>Footer Row</td><td>Footer Note</td></tr></tbody></table></div></article>";
    auto prunedInput = StageDocument(doc, new Content([ContentPiece.own(cast(const(ubyte)[])prunedPage)]));
    auto prunedResult = runCompiledStage([prunedInput], plan.stages[0]);
    enforce(prunedResult.events.length == 1 && prunedResult.events[0].kind == EventKind.emitted);
    const prunedMd = cast(string)prunedResult.events[0].payload.content.copy();
    enforce(!prunedMd.canFind("Sidebar Heading") && !prunedMd.canFind("Sidebar Body"),
        "<table class='sidebar'> must remain pruned, got:\n" ~ prunedMd);
    enforce(!prunedMd.canFind("Footer Row") && !prunedMd.canFind("Footer Note"),
        "<tr class='footer'> must remain pruned, got:\n" ~ prunedMd);
    enforce(!prunedMd.canFind("Table Nav Link"),
        "<nav> inside a table must remain pruned, got:\n" ~ prunedMd);
    enforce(prunedMd.canFind("| Measured year | Location | \n|---|---|\n| 2042 | North |"),
        "non-boilerplate table content must survive alongside pruned table boilerplate, got:\n" ~ prunedMd);
}
