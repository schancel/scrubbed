/// Concrete selected-tree JSON stage; importing this module registers it.
module effects.html_tree_json_stage;

import content.pieces : Content, ContentPiece;
import effects.html_tree : HtmlFailure, HtmlFailureReason, HtmlTree, checkedHtmlByteLimit,
    defaultExtractHtmlBytes, withParsedHtml;
import effects.html_tree_export : HtmlTreeOutputLimit, serializeTreeJson;
import stages.contract : PassMode, ResourceDeclaration, StageDecision,
    StageDeclaration, StageDocument;
import stages.registry : ConfiguredStageTransform, HtmlOutputShape,
    OptionDeclaration, OptionType, StageConfiguration, StageOptions,
    StageRegistration, registerStage;
import std.conv : to;
import std.exception : enforce;

private string failureReason(HtmlFailureReason reason) pure {
    return reason.to!string;
}

private class HtmlTreeJsonConfiguration : StageConfiguration {
    string charset;
    size_t byteLimit;
    this(string charset, size_t byteLimit) immutable {
        this.charset = charset;
        this.byteLimit = byteLimit;
    }
}

private StageDecision applyHtmlTreeJson(StageDocument input,
        immutable(StageConfiguration) configuration) pure {
    auto configured = cast(immutable(HtmlTreeJsonConfiguration)) configuration;
    enforce(configured !is null, "invalid html-tree-json configuration");
    auto charset = configured.charset;
    auto byteLimit = configured.byteLimit;
    if (input.content.size > byteLimit)
        return StageDecision.quarantine("rawLimit");
    auto raw = input.content.copy();
    return withParsedHtml!(
        (const ref HtmlTree tree) {
            string serialized;
            try serialized = serializeTreeJson(input.document, tree);
            catch (HtmlTreeOutputLimit) return StageDecision.quarantine("outputLimit");
            input.content = new Content([ContentPiece.own(cast(const(ubyte)[]) serialized)]);
            return StageDecision.map(input);
        },
        (HtmlFailure failure) {
            auto reason = failureReason(failure.reason);
            if (failure.reason == HtmlFailureReason.decode) {
                reason ~= ":" ~ failure.decodeReason.to!string;
                if (failure.hasOffendingOffset)
                    reason ~= "@" ~ failure.offendingOffset.to!string;
            }
            return StageDecision.quarantine(reason);
        }
    )(raw, charset, input.document.source.recordKey, byteLimit);
}

private ConfiguredStageTransform factory(const ref StageOptions options) {
    auto chosen = "charset" in options;
    auto charset = chosen is null ? null : chosen.asText();
    auto configuredLimit = "max-html-bytes" in options;
    auto byteLimit = configuredLimit is null ? defaultExtractHtmlBytes :
        checkedHtmlByteLimit(configuredLimit.asInteger());
    return ConfiguredStageTransform(&applyHtmlTreeJson,
        new immutable HtmlTreeJsonConfiguration(charset, byteLimit));
}

static this() {
    // Issue #447: parses `.content` as HTML and replaces it with a
    // serialized JSON tree -- a later HTML-consuming stage in the same
    // pipeline must not receive this stage's output as if it were still HTML.
    auto registration = StageRegistration(StageDeclaration("html-tree-json",
        PassMode.singlePass, ResourceDeclaration(1, 32 * 1024 * 1024)),
        [OptionDeclaration("charset", OptionType.text),
         OptionDeclaration("max-html-bytes", OptionType.integer)], null, null, &factory);
    registration.requiresRawHtmlInput = true;
    registration.producesHtmlShape = HtmlOutputShape.nonHtml;
    registerStage(registration);
}

unittest {
    import composition.compiler : compileJob;
    import composition.executor : runCompiledStage;
    import domain.document : Document, OutputName, SourceLocator;
    import job.json : parseJobJson;
    import stages.contract : EventKind, StageDocument;
    import std.exception : enforce;

    auto spec = parseJobJson(`{"version":3,"stages":[{"id":` ~
        `"extract","implementation":"html-tree-json","options":{},"filters":[]}]}`);
    auto plan = compileJob(spec);
    enforce(plan.stages.length == 1);
    auto document = Document(SourceLocator("local-html:v1", "/tmp", "a.html"),
        OutputName("a.html.tree.json"));
    auto input = StageDocument(document,
        new Content([ContentPiece.own(cast(const(ubyte)[])"<p>hi</p>")]));
    auto result = runCompiledStage([input], plan.stages[0]);
    enforce(result.events.length == 1 && result.events[0].kind == EventKind.emitted);
    enforce(result.events[0].payload.document.id == document.id);
}
