/// Opt-in HTML metadata *annotate* stage (#285 integration slice): reuses
/// `parseHtml`/`extractHtmlMetadata` exactly as `effects.html_metadata_stage`
/// (issue #284's separate, disjoint stage) does, but instead of producing its
/// own side output, writes each "selected" standard field directly into
/// `StageDocument.metadata` so it survives forward to a later stage in the
/// same compiled job. `content` is returned completely unmodified. This
/// module does not import or touch `effects.html_metadata_stage`.
///
/// **Issue #476 (structured metadata expansion) additions.** `siteName`,
/// `description`, and `rights` (published here as `"license"` -- see below)
/// are written as `document-metadata:v1` *extension* fields
/// (`DocumentMetadata.withExtensionField`), not new `StandardMetadataKey`
/// enum values: `domain.document_metadata`'s standard-key set and its
/// `document-metadata:v1` wire (`putStandardAndExtensionFields`) hardcode
/// exactly four fixed keys ("title"/"author"/"date"/"url") in a fixed JSON
/// key order, consumed byte-for-byte elsewhere (e.g.
/// `effects.language_id_detect_stage`'s own `scoreScrubbedLanguageId`-style
/// consumers, `benchmarks/external_comparator.d`); adding a fifth standard
/// key would change that frozen wire shape for every existing consumer.
/// `language-id-detect` (issue #300 Slice 2) already established this exact
/// "new field -> extension field, not a new standard key" precedent for
/// exactly the same reason. `rights` is published under the extension key
/// `"license"` (matching trafilatura==2.2.0's own metadata field name,
/// confirmed present in its `Document` model via `extract_license` -- see
/// this ticket's PR description) even though `effects.html_metadata`'s own
/// field is named `rights`: that field's evidence (`link[rel=license]`,
/// `dc.rights`, `copyright`) is exactly license/rights provenance, and no
/// new extraction was added for it -- this is pure re-exposure of
/// already-existing, previously-unwired extraction.
///
/// **Categories/tags are deliberately NOT added here.** `topical-tags-extract`
/// (`effects.topical_tags_extract_stage`) already extracts exactly this
/// evidence -- `<meta name="keywords">`, the `rel="tag"` microformat, and
/// JSON-LD `Article` `keywords`/`about` -- with real canonicalization,
/// duplicate detection, and page-text support-checking that this module does
/// not have and should not reimplement. Both stages write into the same
/// `StageDocument.metadata` `DocumentMetadata` accumulator (this one via
/// `withStandardField`/`withExtensionField`, that one via a
/// `withStructuredSection("topical-tags", ...)` structured section), and
/// both declare `requiresRawHtmlInput`/`producesHtmlShape = rawHtml`, so a
/// job chaining `html-metadata-annotate` -> `topical-tags-extract` ->
/// `document-metadata-publish` already reaches every field (title/author/
/// date/url/siteName/description/license plus categories/tags) in one
/// shared envelope with zero new integration code -- see this module's
/// chaining regression test below for a real, executed proof of that claim,
/// not merely an assertion.
///
/// **Language is out of scope here for the same reason**, already covered by
/// `language-id-detect` (issue #300 Slice 2), which writes its own
/// `"language-id"` extension field into the identical accumulator.
module effects.html_metadata_annotate_stage;

import domain.document_metadata : DocumentMetadata, StandardMetadataKey;
public import effects.html_metadata_annotation : htmlMetadataAnnotateStageKeyV1,
    htmlMetadataAnnotateSiteNameKeyV1, htmlMetadataAnnotateDescriptionKeyV1,
    htmlMetadataAnnotateLicenseKeyV1, htmlMetadataAnnotateModifiedDateKeyV1,
    htmlMetadataAnnotatePublisherNameKeyV1, htmlMetadataAnnotateDeclaredLanguageKeyV1;
import effects.html_metadata_annotation : annotateMetadataFromTree = annotateHtmlMetadataFromTree;
import effects.html_tree : HtmlTree, HtmlFailure, HtmlFailureReason, checkedHtmlByteLimit,
    defaultExtractHtmlBytes, parseHtml, withParsedHtml;
import stages.contract : PassMode, ResourceDeclaration, StageDecision,
    StageDeclaration, StageDocument;
import stages.registry : ConfiguredStageTransform, FilterPlacement,
    HtmlOutputShape, OptionDeclaration, OptionType, SideOutputCapability,
    StageCardinality, StageConfiguration, StageOptions, StageRegistration,
    registerStage;
import std.conv : to;
import std.exception : enforce;

private class HtmlMetadataAnnotateConfiguration : StageConfiguration {
    string charset;
    size_t byteLimit;
    bool sourceUrlFromRecordKey;
    bool includeSourceIdentity;
    bool reconcileSourceEvidence;
    bool reconcileOwnedMetadata;
    this(string charset, size_t byteLimit, bool sourceUrlFromRecordKey = false,
            bool includeSourceIdentity = false, bool reconcileSourceEvidence = false,
            bool reconcileOwnedMetadata = false) immutable {
        this.charset = charset;
        this.byteLimit = byteLimit;
        this.sourceUrlFromRecordKey = sourceUrlFromRecordKey;
        this.includeSourceIdentity = includeSourceIdentity;
        this.reconcileSourceEvidence = reconcileSourceEvidence;
        this.reconcileOwnedMetadata = reconcileOwnedMetadata;
    }
}

private StageDecision applyHtmlMetadataAnnotate(StageDocument input,
        immutable(StageConfiguration) configuration) pure {
    auto configured = cast(immutable(HtmlMetadataAnnotateConfiguration)) configuration;
    enforce(configured !is null, "invalid html-metadata-annotate configuration");
    auto charset = configured.charset;
    auto byteLimit = configured.byteLimit;
    if (input.content.size > byteLimit)
        return StageDecision.quarantine("rawLimit");
    auto raw = input.content.copy();
    return withParsedHtml!(
        (const ref HtmlTree tree) {
            return StageDecision.map(annotateHtmlMetadataFromTree(input, tree,
                configured.sourceUrlFromRecordKey, configured.includeSourceIdentity, configured.reconcileSourceEvidence,
                configured.reconcileOwnedMetadata));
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
    )(raw, charset, input.document.source.recordKey, byteLimit);
}

/// Reused by explicit single-parse extraction paths. The tree is a borrowed,
/// immutable view of the original source, not an editorial projection.
/// Metadata authority and source-stage provenance are identical to the
/// standalone annotator. Only selected fields escape, through the existing
/// owned DocumentMetadata contract; no HtmlTree or parser handle is retained.
package StageDocument annotateHtmlMetadataFromTree(StageDocument input,
        const ref HtmlTree tree, bool sourceUrlFromRecordKey = false,
        bool includeSourceIdentity = false, bool reconcileSourceEvidence = false,
        bool reconcileOwnedMetadata = false) pure {
    auto trustedSourceUrl = sourceUrlFromRecordKey ? input.document.source.recordKey : null;
    input.metadata = annotateMetadataFromTree(input.metadata, tree, trustedSourceUrl,
        includeSourceIdentity, reconcileSourceEvidence, reconcileOwnedMetadata);
    // `content` is returned completely unmodified.
    return input;
}

private ConfiguredStageTransform factory(const ref StageOptions options) {
    auto chosen = "charset" in options;
    auto charset = chosen is null ? null : chosen.asText();
    auto configuredLimit = "max-html-bytes" in options;
    auto byteLimit = configuredLimit is null ? defaultExtractHtmlBytes :
        checkedHtmlByteLimit(configuredLimit.asInteger());
    auto sourceContext = "source-url-from-record-key" in options;
    auto sourceIdentity = "include-source-identity" in options;
    auto reconcileSource = "reconcile-source-evidence" in options;
    auto reconcileOwned = "reconcile-owned-metadata" in options;
    const bool owned = reconcileOwned !is null && reconcileOwned.asBoolean;
    const bool source = reconcileSource !is null && reconcileSource.asBoolean;
    enforce(!owned || source, "reconcile-owned-metadata requires reconcile-source-evidence");
    return ConfiguredStageTransform(&applyHtmlMetadataAnnotate,
        new immutable HtmlMetadataAnnotateConfiguration(charset, byteLimit,
            sourceContext !is null && sourceContext.asBoolean,
            sourceIdentity !is null && sourceIdentity.asBoolean,
            source, owned));
}

static this() {
    // Issue #447: parses `.content` as HTML but returns it completely
    // unmodified (the extracted fields go into `.metadata` instead), so
    // this stage's own output is still `rawHtml`-shaped -- a later
    // HTML-consuming stage may safely follow it, matching the sealed
    // `clean-web-document` chain's own `html-metadata-annotate` ->
    // `html-main-content` ordering.
    auto registration = StageRegistration(StageDeclaration(htmlMetadataAnnotateStageKeyV1,
        PassMode.singlePass, ResourceDeclaration(1, 32 * 1024 * 1024)),
        [OptionDeclaration("charset", OptionType.text),
         OptionDeclaration("max-html-bytes", OptionType.integer),
         OptionDeclaration("source-url-from-record-key", OptionType.boolean),
         OptionDeclaration("include-source-identity", OptionType.boolean),
         OptionDeclaration("reconcile-source-evidence", OptionType.boolean),
         OptionDeclaration("reconcile-owned-metadata", OptionType.boolean)], null, null, &factory,
        FilterPlacement.none, StageCardinality.oneToOne, SideOutputCapability.none);
    registration.requiresRawHtmlInput = true;
    registration.producesHtmlShape = HtmlOutputShape.rawHtml;
    registerStage(registration);
}

unittest {
    import composition.compiler : compileJob;
    import composition.executor : runCompiledStage;
    import content.pieces : Content, ContentPiece;
    import domain.document : Document, OutputName, SourceLocator;
    import job.json : parseJobJson;
    import stages.contract : EventKind;

    auto spec = parseJobJson(`{"version":3,"stages":[{"id":"annotate",` ~
        `"implementation":"html-metadata-annotate","options":{},"filters":[]}]}`);
    auto plan = compileJob(spec);
    auto document = Document(SourceLocator("fixture:v1", "/tmp", "record"),
        OutputName("record.html"));

    // Successful map: content stays completely unmodified, and the
    // "selected" title is written into .metadata.
    string html = `<head><title>Only Title</title></head>`;
    auto input = StageDocument(document,
        new Content([ContentPiece.own(cast(const(ubyte)[]) html)]));
    auto mapped = runCompiledStage([input], plan.stages[0]);
    assert(mapped.events.length == 1 && mapped.events[0].kind == EventKind.emitted,
        "successful html-metadata-annotate run must map");
    auto emitted = mapped.events[0];
    assert(cast(string) emitted.payload.content.copy() == html,
        "content must be left completely unmodified");
    assert(emitted.payload.metadata.standardValue(StandardMetadataKey.title) ==
            "Only Title",
        "selected title field must be annotated into .metadata");

    // Quarantine: rawLimit, at the stage's *default* configured limit
    // (`defaultExtractHtmlBytes`, 1 MiB -- issue #444: this stage used to
    // hardcode `effects.html_tree.maxRawBytes`, 64 KiB, with no way to
    // configure it, unlike `html-main-content`).
    auto oversized = StageDocument(document,
        new Content([ContentPiece.own(new ubyte[defaultExtractHtmlBytes + 1])]));
    auto rawLimited = runCompiledStage([oversized], plan.stages[0]);
    assert(rawLimited.events.length == 1 &&
        rawLimited.events[0].kind == EventKind.quarantined &&
        rawLimited.events[0].reason == "rawLimit",
        "rawLimit quarantine trigger/reason changed");
}

/// Issue #444 regression, pinned against the specific stage
/// `clean-web-document/v1` actually runs (`job.presets
/// .cleanWebDocumentTokensV1`): a real corpus page comfortably inside
/// `html-main-content`'s existing 1 MiB default admission bound used to be
/// quarantined by *this* stage anyway, independently, because it hardcoded
/// the unrelated, unconfigurable 64 KiB `effects.html_tree.maxRawBytes`.
/// Run from the repository root (as `dub test`/`README.md`'s other
/// documented commands already assume),
/// `examples/pipeline-benchmark/corpus/appen-com.html` (81,918 bytes) is
/// well over the old 64 KiB cap and well under the new 1 MiB default, so
/// this proves both halves at once -- this exact assertion would have
/// failed (quarantined `rawLimit`) against the pre-fix hardcoded-64 KiB
/// behavior, and passes (maps successfully) now.
unittest {
    import composition.compiler : compileJob;
    import composition.executor : runCompiledStage;
    import content.pieces : Content, ContentPiece;
    import domain.document : Document, OutputName, SourceLocator;
    import job.json : parseJobJson;
    import stages.contract : EventKind;
    import std.file : read;

    enum corpusFile = "examples/pipeline-benchmark/corpus/appen-com.html";
    auto bytes = cast(const(ubyte)[]) read(corpusFile);
    assert(bytes.length > 64 * 1024,
        "fixture must exceed the old hardcoded 64 KiB cap to prove the fix");
    assert(bytes.length <= defaultExtractHtmlBytes,
        "fixture must fit the new default so the regression actually pins success");

    auto spec = parseJobJson(`{"version":3,"stages":[{"id":"annotate",` ~
        `"implementation":"html-metadata-annotate","options":{},"filters":[]}]}`);
    auto plan = compileJob(spec);
    auto document = Document(SourceLocator("fixture:v1", "corpus", "appen-com.html"),
        OutputName("appen-com.html"));
    auto input = StageDocument(document, new Content([ContentPiece.own(bytes)]));
    auto result = runCompiledStage([input], plan.stages[0]);
    assert(result.events.length == 1 && result.events[0].kind == EventKind.emitted,
        "real corpus page appen-com.html (82KB) must no longer quarantine with " ~
        "rawLimit under html-metadata-annotate's default byte limit (issue #444)");
}

// ---------------------------------------------------------------------------
// Issue #476 regression proofs: site name, description, license.
// ---------------------------------------------------------------------------

version (unittest) import stages.contract : StageEvent;

version (unittest) private StageEvent runHtmlMetadataAnnotate(string html) {
    import composition.compiler : compileJob;
    import composition.executor : runCompiledStage;
    import content.pieces : Content, ContentPiece;
    import domain.document : Document, OutputName, SourceLocator;
    import job.json : parseJobJson;

    auto spec = parseJobJson(`{"version":3,"stages":[{"id":"annotate",` ~
        `"implementation":"html-metadata-annotate","options":{},"filters":[]}]}`);
    auto plan = compileJob(spec);
    auto document = Document(SourceLocator("fixture:v1", "/tmp", "record"),
        OutputName("record.html"));
    auto input = StageDocument(document,
        new Content([ContentPiece.own(cast(const(ubyte)[]) html)]));
    auto result = runCompiledStage([input], plan.stages[0]);
    assert(result.events.length == 1);
    return result.events[0];
}

version (unittest) private string extensionValue(
        const ref DocumentMetadata metadata, string key) {
    foreach (field; metadata.extensionFields)
        if (field.key == key) return cast(string) field.value;
    assert(false, "no extension field with key " ~ key);
}

version (unittest) private bool hasExtensionKey(
        const ref DocumentMetadata metadata, string key) {
    foreach (field; metadata.extensionFields) if (field.key == key) return true;
    return false;
}

// Real OpenGraph + plain-HTML + `<link rel="license">` markup (the same
// three evidence sources this ticket's pinned trafilatura==2.2.0 comparison
// exercises -- see this ticket's PR description): site name, description,
// and license are each written as their own `document-metadata:v1`
// extension field, with the correct `sourceStage` provenance, alongside the
// pre-existing standard title field, unaffected.
unittest {
    import stages.contract : EventKind;

    auto html = `<html><head>` ~
        `<title>Example Article</title>` ~
        `<meta property="og:site_name" content="Example News">` ~
        `<meta property="og:description" content="A real article summary.">` ~
        `<link rel="license" href="https://creativecommons.org/licenses/by/4.0/">` ~
        `</head><body><p>Article body text.</p></body></html>`;
    auto event = runHtmlMetadataAnnotate(html);
    assert(event.kind == EventKind.emitted);
    auto metadata = event.payload.metadata;
    assert(metadata.standardValue(StandardMetadataKey.title) == "Example Article",
        "pre-existing standard-field behavior must be unaffected");
    assert(extensionValue(metadata, htmlMetadataAnnotateSiteNameKeyV1) == "Example News");
    assert(extensionValue(metadata, htmlMetadataAnnotateDescriptionKeyV1) ==
        "A real article summary.");
    assert(extensionValue(metadata, htmlMetadataAnnotateLicenseKeyV1) ==
        "https://creativecommons.org/licenses/by/4.0/");
    foreach (key; [htmlMetadataAnnotateSiteNameKeyV1, htmlMetadataAnnotateDescriptionKeyV1,
            htmlMetadataAnnotateLicenseKeyV1]) {
        bool found;
        foreach (field; metadata.extensionFields) if (field.key == key) {
            assert(field.sourceStage == htmlMetadataAnnotateStageKeyV1);
            found = true;
        }
        assert(found);
    }
}

// Absent evidence for the new fields writes no extension field at all --
// matching the pre-existing "selected only" rule `annotateSelected` already
// enforces for the four standard fields.
unittest {
    import stages.contract : EventKind;

    auto html = `<html><head><title>No Extra Metadata</title></head>` ~
        `<body><p>Nothing else here.</p></body></html>`;
    auto event = runHtmlMetadataAnnotate(html);
    assert(event.kind == EventKind.emitted);
    auto metadata = event.payload.metadata;
    assert(metadata.extensionFieldCount == 0,
        "no extension field is written when the underlying evidence is absent");
}

// Issue #476's required overlap-avoidance proof: `topical-tags-extract`
// already extracts categories/tags evidence (issue #300 Slice 4), so this
// module deliberately does not duplicate that extraction (see the module
// doc comment). This proves, through the real compiled-job path (not an
// assertion in prose), that chaining `html-metadata-annotate` ahead of
// `topical-tags-extract` and `document-metadata-publish` in one job reaches
// *both* this module's own fields (title/siteName/description/license) and
// `topical-tags-extract`'s declared-tag structured section in the exact
// same published `document-metadata` envelope -- the "thin integration
// point" the accepted contract allows, with zero new glue code: both stages
// already write into the same `StageDocument.metadata` accumulator and
// already declare compatible raw-HTML shapes.
unittest {
    import composition.compiler : compileJob;
    import composition.job_executor : runCompiledJob;
    import content.pieces : Content, ContentPiece;
    import domain.document : Document, OutputName, SourceLocator;
    import domain.document_metadata : decodeDocumentMetadataV2;
    import effects.document_metadata_publish_stage : documentMetadataPublishKeyV1;
    import effects.topical_tags_extract_stage; // registers "topical-tags-extract"
    import job.json : parseJobJson;
    import stages.contract : EventKind;

    auto html = `<html><head>` ~
        `<title>Chained Article</title>` ~
        `<meta property="og:site_name" content="Example News">` ~
        `<meta name="description" content="Chained fixture description.">` ~
        `<meta name="keywords" content="Cooking, Baking">` ~
        `</head><body><a rel="tag" href="/tags/kitchen">Kitchen</a>` ~
        `<p>An article about cooking and baking in the kitchen.</p></body></html>`;
    auto spec = parseJobJson(`{"version":3,"stages":[` ~
        `{"id":"meta","implementation":"html-metadata-annotate","options":{},"filters":[]},` ~
        `{"id":"tags","implementation":"topical-tags-extract","options":{},"filters":[]},` ~
        `{"id":"publish","implementation":"document-metadata-publish",` ~
        `"options":{},"filters":[]}]}`);
    auto plan = compileJob(spec);
    assert(plan.stages.length == 3, "the chain must compile: no shape conflict between stages");
    auto document = Document(SourceLocator("fixture:v1", "/tmp", "record"),
        OutputName("record.html"));
    auto input = StageDocument(document, new Content([ContentPiece.own(cast(const(ubyte)[]) html)]));
    auto events = runCompiledJob(input, plan);
    assert(events.length == 1 && events[0].kind == EventKind.emitted);
    auto event = events[0];
    assert(event.payload.content.copy() == cast(const(ubyte)[]) html,
        "content must still pass through both stages completely unmodified");
    assert(event.sideOutputs.length == 1 &&
        event.sideOutputs[0].key == documentMetadataPublishKeyV1);

    auto decoded = decodeDocumentMetadataV2(document.id,
        cast(string) event.sideOutputs[0].bytes());
    // This module's own fields, reaching the terminal publish unchanged.
    assert(decoded.standardValue(StandardMetadataKey.title) == "Chained Article");
    assert(hasExtensionKey(decoded, htmlMetadataAnnotateSiteNameKeyV1));
    assert(extensionValue(decoded, htmlMetadataAnnotateSiteNameKeyV1) == "Example News");
    assert(hasExtensionKey(decoded, htmlMetadataAnnotateDescriptionKeyV1));
    // `topical-tags-extract`'s own declared-tag structured section, reached
    // through the exact same envelope with no code in this module aware of
    // it at all -- the real reuse proof. (Decoding the section's own payload
    // is exhaustively covered by `effects.topical_tags_extract_stage`'s own
    // test suite; the point proven here is that *this* module's fields and
    // that stage's structured section land in one shared envelope together,
    // not a second, independent decode of that stage's own output shape.)
    assert(decoded.structuredSectionCount == 1);
    assert(decoded.structuredSections[0].sectionId == "topical-tags");
    assert(decoded.structuredSections[0].sourceStage == "topical-tags-extract");
}

// Modification date is an independent optional extension, never a
// replacement for the standard publication date.
unittest {
    import domain.document_metadata : encodeDocumentMetadataV1, decodeDocumentMetadataV1;
    import stages.contract : EventKind;

    auto html = `<meta property="article:published_time" content="2024-04-03"><meta property="article:modified_time" content="2024-04-05"><script type="application/ld+json">{"@type":"NewsArticle","dateModified":"2024-04-04"}</script>`;
    auto event = runHtmlMetadataAnnotate(html);
    assert(event.kind == EventKind.emitted);
    assert(cast(string) event.payload.content.copy() == html);
    auto metadata = event.payload.metadata;
    assert(metadata.standardValue(StandardMetadataKey.date) == "2024-04-03");
    assert(extensionValue(metadata, "modified-date") == "2024-04-05");
    assert(metadata.extensionFieldCount == 1);
    auto id = event.payload.document.id;
    auto encoded = encodeDocumentMetadataV1(id, metadata);
    auto decoded = decodeDocumentMetadataV1(id, encoded);
    assert(decoded.standardValue(StandardMetadataKey.date) == "2024-04-03");
    assert(extensionValue(decoded, "modified-date") == "2024-04-05");
    assert(decoded.extensionFields[0].sourceStage == "html-metadata-annotate");
    assert(encodeDocumentMetadataV1(id, decoded) == encoded);

    auto modifiedOnly = runHtmlMetadataAnnotate(`<script type="application/ld+json">{"@type":"Article","dateModified":"2024-04-05"}</script>`);
    assert(!modifiedOnly.payload.metadata.hasStandardField(StandardMetadataKey.date));
    assert(extensionValue(modifiedOnly.payload.metadata, "modified-date") == "2024-04-05");
    auto absent = runHtmlMetadataAnnotate(`<meta property="article:published_time" content="2024-04-03">`);
    assert(absent.payload.metadata.extensionFieldCount == 0);
    auto ambiguity = runHtmlMetadataAnnotate(`<meta property="article:modified_time" content="2024-04-05"><meta property="article:modified_time" content="2024-04-06">`);
    assert(!hasExtensionKey(ambiguity.payload.metadata, "modified-date"));
    import effects.html_metadata : maxMetadataCandidates;
    string many = `<meta property="article:published_time" content="2024-04-03">`;
    foreach (_; 0 .. maxMetadataCandidates + 1)
        many ~= `<meta property="article:modified_time" content="2024-04-05">`;
    auto capped = runHtmlMetadataAnnotate(many);
    assert(capped.kind == EventKind.emitted);
    assert(capped.payload.metadata.standardValue(StandardMetadataKey.date) == "2024-04-03");
    assert(!hasExtensionKey(capped.payload.metadata, "modified-date"));
}

// The source URL context is opt-in and never promotes record identity
// without an explicit canonical link.
unittest {
    import composition.compiler : compileJob;
    import composition.executor : runCompiledStage;
    import content.pieces : Content, ContentPiece;
    import domain.document : Document, OutputName, SourceLocator;
    import job.json : parseJobJson;
    import stages.contract : EventKind;
    auto document = Document(SourceLocator("fixture:v1", "source", "https://example.invalid/read?x=1"),
        OutputName("page"));
    enum html = `<link rel="canonical" href="/story">`;
    foreach (enabled; [false, true]) {
        auto spec = parseJobJson(`{"version":3,"stages":[{"id":"annotate",` ~
            `"implementation":"html-metadata-annotate","options":{` ~
            (enabled ? `"source-url-from-record-key":true` : ``) ~ `},"filters":[]}]}`);
        auto plan = compileJob(spec);
        auto mapped = runCompiledStage([StageDocument(document,
            new Content([ContentPiece.own(cast(const(ubyte)[])html)]))], plan.stages[0]);
        assert(mapped.events[0].kind == EventKind.emitted);
        auto metadata = mapped.events[0].payload.metadata;
        assert(metadata.hasStandardField(StandardMetadataKey.url) == enabled);
        if (enabled) {
            assert(metadata.standardValue(StandardMetadataKey.url) == "https://example.invalid/story");
            assert(metadata.standardSourceStage(StandardMetadataKey.url) == "html-metadata-annotate");
        }
    }
}

// Old defaults and inferred language-id remain untouched. Explicit source
// fields use their own named extensions and stage provenance only on opt-in.
unittest {
    import composition.compiler : compileJob;
    import composition.executor : runCompiledStage;
    import content.pieces : Content, ContentPiece;
    import domain.document : Document, OutputName, SourceLocator;
    import job.json : parseJobJson;
    import stages.contract : EventKind;
    auto document = Document(SourceLocator("fixture:v1", "source", "record"), OutputName("page"));
    enum html = `<html lang="ar-SA"><head>` ~
        `<meta property="og:site_name" content="Site Display">` ~
        `<script type="application/ld+json">{"@type":"NewsArticle","publisher":{"@type":"Organization","name":"Publisher Name"},"inLanguage":"ar-sa"}</script>` ~
        `</head></html>`;
    foreach (enabled; [false, true]) {
        auto spec = parseJobJson(`{"version":3,"stages":[{"id":"annotate",` ~
            `"implementation":"html-metadata-annotate","options":{` ~
            (enabled ? `"include-source-identity":true` : ``) ~ `},"filters":[]}]}`);
        auto plan = compileJob(spec);
        auto mapped = runCompiledStage([StageDocument(document,
            new Content([ContentPiece.own(cast(const(ubyte)[])html)]))], plan.stages[0]);
        assert(mapped.events[0].kind == EventKind.emitted);
        auto metadata = mapped.events[0].payload.metadata;
        assert(metadata.extensionFieldCount == (enabled ? 3 : 1));
        foreach (ref const field; metadata.extensionFields) {
            assert(field.sourceStage == "html-metadata-annotate");
            switch (field.key) {
                case "site-name": assert(cast(string) field.value == "Site Display"); break;
                case "publisher-name": assert(enabled && cast(string) field.value == "Publisher Name"); break;
                case "declared-language": assert(enabled && cast(string) field.value == "ar-sa"); break;
                default: assert(false, "unexpected metadata extension");
            }
        }
    }
}

// A fused caller must produce exactly the standalone stage's metadata,
// including selected-field provenance and preservation of incoming fields.
unittest {
    import composition.compiler : compileJob;
    import composition.executor : runCompiledStage;
    import content.pieces : Content, ContentPiece;
    import domain.document : Document, OutputName, SourceLocator;
    import domain.document_metadata : encodeDocumentMetadataV2;
    import effects.html_document_analysis : parseHtmlDocument;
    import job.json : parseJobJson;
    import stages.contract : EventKind;

    auto doc = Document(SourceLocator("fixture:v1", "source", "https://example.invalid/read?x=1"), OutputName("page"));
    enum html = `<html lang="fa"><head><title>Editorial article</title><meta property="og:title" content="Editorial article - portal"><link rel="canonical" href="/story"><meta property="og:site_name" content="Gazette"><meta property="article:published_time" content="2026-01-01"><script type="application/ld+json">{"@type":"NewsArticle","publisher":{"@type":"Organization","name":"Source Publisher"}}</script></head><article><h1>Editorial article</h1><p>Fresh report with sufficient text for the native extractor.</p></article><section class="comments"><h1>Reader heading</h1><span class="author">Reader</span></section></html>`;
    foreach (sourceContext; [false, true]) foreach (identity; [false, true]) foreach (reconcile; [false, true]) {
        auto spec = parseJobJson(`{"version":3,"stages":[{"id":"annotate","implementation":"html-metadata-annotate","options":{"charset":"UTF-8","source-url-from-record-key":` ~
            sourceContext.to!string ~ `,"include-source-identity":` ~ identity.to!string ~ `,"reconcile-source-evidence":` ~ reconcile.to!string ~ `},"filters":[]}]}`);
        auto plan = compileJob(spec);
        auto input = StageDocument(doc, new Content([ContentPiece.own(cast(const(ubyte)[])html)]));
        input.metadata = input.metadata.withExtensionField("fixture", cast(immutable(ubyte)[]) "retained", "fixture");
        auto events = runCompiledStage([input], plan.stages[0]).events;
        assert(events.length == 1 && events[0].kind == EventKind.emitted);
        StageDocument fused;
        {
            auto bytes = cast(ubyte[]) html.dup;
            auto analysis = parseHtmlDocument(bytes, "UTF-8", doc.source.recordKey);
            assert(analysis.isParsed && analysis.semantic.valid);
            fused = annotateHtmlMetadataFromTree(input, analysis.tree, sourceContext, identity, reconcile);
            bytes[] = 0;
        } // parse-owned analysis unavailable after this point
        assert(encodeDocumentMetadataV2(doc.id, fused.metadata) == encodeDocumentMetadataV2(doc.id, events[0].payload.metadata));
        assert(fused.content.copy() == events[0].payload.content.copy());
        assert(fused.metadata.standardValue(StandardMetadataKey.title) == (reconcile ? "Editorial article" : "Editorial article - portal"));
        assert(fused.metadata.standardSourceStage(StandardMetadataKey.title) == htmlMetadataAnnotateStageKeyV1);
    }
}

// Explicit fused path must reuse the same metadata authority and preserve the
// extraction route's existing output semantics. Exercise the compiled job,
// including terminal metadata publication, not a direct helper comparison.
unittest {
    import composition.compiler : compileJob;
    import composition.job_executor : runCompiledJob;
    import content.pieces : Content, ContentPiece;
    import domain.document : Document, OutputName, SourceLocator;
    import effects.html_main_content_stage;
    import effects.html_main_content_markdown_stage;
    import effects.document_metadata_publish_stage;
    import job.json : parseJobJson;
    import stages.contract : EventKind;
    import std.exception : enforce;
    import std.array : replicate;

    auto document = Document(SourceLocator("local-html:v1", "/tmp", "article"),
        OutputName("article.txt"));
    auto prior = DocumentMetadata.empty()
        .withStandardField(StandardMetadataKey.author, "Prior Author", "fixture")
        .withExtensionField("fixture", cast(immutable(ubyte)[]) "retained", "fixture");

    enum head = `<head><title>Source Title</title>` ~
        `<meta property="article:published_time" content="2024-04-03">` ~
        `<meta property="article:modified_time" content="2024-04-06">` ~
        `<meta property="og:site_name" content="Source Publisher">` ~
        `<meta name="description" content="Source Description">` ~
        `<link rel="canonical" href="https://example.invalid/article"></head>`;
    auto paragraph = "An editorial report explains the civic proposal and its evidence. ".replicate(12);
    auto selected = head ~ "<body><nav>Home Contact</nav><article><h1>Local news</h1>" ~
        "<p>" ~ paragraph ~ "</p><p>" ~ paragraph ~ "</p></article></body>";
    auto structured = head ~ "<nav>Home Contact</nav>" ~
        `<script type="application/ld+json">{"@type":"HowTo","step":[{"@type":"HowToStep","itemListElement":` ~
        `{"@type":"HowToDirection","text":"<p>` ~ paragraph ~ `</p>"}}]}</script>`;
    auto abstention = head ~ "<nav>Home Contact</nav>";

    foreach (stage; ["html-main-content", "html-main-content-markdown"]) {
        string options = stage == "html-main-content"
            ? `"charset":"UTF-8","extraction-mode":"recall","include-comments":false`
            : `"charset":"UTF-8","gfm-headerless-tables":true`;
        string beginJob = `{"version":3,"stages":[`;
        string annotate = `{"id":"annotate","implementation":"html-metadata-annotate","options":{"charset":"UTF-8"},"filters":[]},`;
        string extract = `{"id":"extract","implementation":"` ~ stage ~ `","options":{` ~ options;
        string endExtract = `},"filters":[]}`;
        string publish = `,{"id":"publish","implementation":"document-metadata-publish","options":{},"filters":[]}]}`;
        auto sequentialSpec = parseJobJson(beginJob ~ annotate ~ extract ~ endExtract ~ publish);
        auto fusedSpec = parseJobJson(beginJob ~ extract ~
            `,"annotate-source-metadata":true` ~ endExtract ~ publish);
        auto defaultSpec = parseJobJson(beginJob ~ extract ~ endExtract ~ publish);
        auto disabledSpec = parseJobJson(beginJob ~ extract ~
            `,"annotate-source-metadata":false` ~ endExtract ~ publish);
        auto sequential = compileJob(sequentialSpec);
        auto fused = compileJob(fusedSpec);
        auto defaultPlan = compileJob(defaultSpec);
        auto disabled = compileJob(disabledSpec);

        foreach (html; [selected, structured]) {
            auto input = StageDocument(document,
                new Content([ContentPiece.own(cast(const(ubyte)[]) html)]), prior);
            auto a = runCompiledJob(input, sequential);
            auto b = runCompiledJob(input, fused);
            auto c = runCompiledJob(input, defaultPlan);
            auto d = runCompiledJob(input, disabled);
            enforce(a.length == 1 && b.length == 1 && c.length == 1 && d.length == 1);
            enforce(a[0].kind == EventKind.emitted && b[0].kind == EventKind.emitted,
                "must prove successful selection on both fixtures");
            enforce(c[0].kind == EventKind.emitted && d[0].kind == EventKind.emitted);
            enforce(a[0].payload.document.id == b[0].payload.document.id);
            enforce(a[0].payload.content.copy() == b[0].payload.content.copy());
            enforce(a[0].payload.content.copy() == c[0].payload.content.copy());
            enforce(a[0].payload.metadata == b[0].payload.metadata);
            auto metadata = b[0].payload.metadata;
            enforce(metadata.standardValue(StandardMetadataKey.title) == "Source Title");
            enforce(metadata.standardValue(StandardMetadataKey.author) == "Prior Author");
            enforce(metadata.standardValue(StandardMetadataKey.date) == "2024-04-03");
            enforce(metadata.standardValue(StandardMetadataKey.url) == "https://example.invalid/article");
            enforce(extensionValue(metadata, "modified-date") == "2024-04-06");
            enforce(extensionValue(metadata, "site-name") == "Source Publisher");
            enforce(extensionValue(metadata, "fixture") == "retained");
            enforce(a[0].sideOutputs.length == 1 && b[0].sideOutputs.length == 1);
            enforce(a[0].sideOutputs[0].bytes() == b[0].sideOutputs[0].bytes(),
                "published metadata bytes including provenance must match exactly");
            enforce(c[0].payload.metadata == prior && d[0].payload.metadata == prior);
            enforce(c[0].sideOutputs[0].bytes() == d[0].sideOutputs[0].bytes());
        }

        // Selector quarantine has the same source bytes/reason. Unlike the
        // sequential plan, which completed annotation in an earlier stage,
        // a fused plan's uncommitted metadata never escapes the failed map.
        auto input = StageDocument(document,
            new Content([ContentPiece.own(cast(const(ubyte)[]) abstention)]), prior);
        auto a = runCompiledJob(input, sequential);
        auto b = runCompiledJob(input, fused);
        enforce(a.length == 1 && b.length == 1 &&
            a[0].kind == EventKind.quarantined && b[0].kind == EventKind.quarantined);
        enforce(a[0].reason == b[0].reason);
        enforce(a[0].payload.content.copy() == b[0].payload.content.copy());
        enforce(a[0].payload.metadata.standardValue(StandardMetadataKey.title) == "Source Title");
        enforce(b[0].payload.metadata == prior);
        enforce(a[0].sideOutputs.length == 0 && b[0].sideOutputs.length == 0);

        // Annotation happens first in either route: a duplicate selected
        // field is an error even on a page that would later abstain.
        import composition.job_executor : CompiledJobFailure;
        import std.exception : assertThrown;
        auto collision = StageDocument(document,
            new Content([ContentPiece.own(cast(const(ubyte)[]) abstention)]),
            prior.withStandardField(StandardMetadataKey.title, "Already set", "fixture"));
        assertThrown!CompiledJobFailure(runCompiledJob(collision, sequential));
        assertThrown!CompiledJobFailure(runCompiledJob(collision, fused));

        // Parser guards fail before either route annotates. Both preserve
        // the same source content and metadata despite different failing IDs.
        foreach (bytes; [new ubyte[defaultExtractHtmlBytes + 1],
                cast(ubyte[]) [0xff, 0xff, 0xff]]) {
            auto bad = StageDocument(document,
                new Content([ContentPiece.own(bytes)]), prior);
            auto x = runCompiledJob(bad, sequential);
            auto y = runCompiledJob(bad, fused);
            enforce(x.length == 1 && y.length == 1);
            enforce(x[0].kind == EventKind.quarantined && y[0].kind == EventKind.quarantined);
            enforce(x[0].reason == y[0].reason);
            enforce(x[0].payload.content.copy() == y[0].payload.content.copy());
            enforce(x[0].payload.metadata == prior && y[0].payload.metadata == prior);
        }
    }
}

// New post-release metadata authority remains explicit and uses the same
// shared nonregistration annotation helper, including exact sourceStage.
unittest {
    import composition.compiler : compileJob;
    import composition.executor : runCompiledStage;
    import content.pieces : Content, ContentPiece;
    import domain.document : Document, OutputName, SourceLocator;
    import domain.document_metadata : encodeDocumentMetadataV2;
    import job.json : parseJobJson;
    import stages.contract : EventKind;
    import std.exception : assertThrown;
    enum stagePrefix = `{"version":3,"stages":[{"id":"metadata","implementation":"html-metadata-annotate","options":{`;
    enum stageSuffix = `},"filters":[]}]}`;
    auto invalid = parseJobJson(stagePrefix ~ `"reconcile-owned-metadata":true` ~ stageSuffix);
    assertThrown!Exception(compileJob(invalid));
    enum html = `<head><title>Local report</title><script type="application/ld+json">{"@type":"Article","publisher":{"@id":"#publisher"},"author":{"@id":"#writer"}}</script><script type="application/ld+json">{"@graph":[{"@type":"Organization","@id":"#publisher","name":"Source publisher"},{"@type":"Person","@id":"#writer","name":"Local writer"}]}</script></head><body><p>Source body.</p></body>`;
    auto document = Document(SourceLocator("fixture:v1", "source", "https://example.invalid/report"), OutputName("page.html"));
    auto parsed = parseHtml(cast(const(ubyte)[]) html);
    assert(parsed.isParsed);
    foreach (sourceContext; [false, true]) foreach (sourceIdentity; [false, true])
    foreach (sourceEvidence; [false, true]) foreach (owned; [false, true]) {
        if (owned && !sourceEvidence) continue;
        auto flags = `"source-url-from-record-key":` ~ sourceContext.to!string ~
            `,"include-source-identity":` ~ sourceIdentity.to!string ~
            `,"reconcile-source-evidence":` ~ sourceEvidence.to!string ~
            `,"reconcile-owned-metadata":` ~ owned.to!string;
        auto spec = parseJobJson(stagePrefix ~ flags ~ stageSuffix);
        auto plan = compileJob(spec);
        auto input = StageDocument(document,
            new Content([ContentPiece.own(cast(const(ubyte)[]) html)]));
        auto events = runCompiledStage([input], plan.stages[0]).events;
        assert(events.length == 1 && events[0].kind == EventKind.emitted);
        auto standalone = events[0].payload;
        auto sharedOutput = annotateHtmlMetadataFromTree(input, parsed.tree, sourceContext,
            sourceIdentity, sourceEvidence, owned);
        assert(encodeDocumentMetadataV2(document.id, standalone.metadata) ==
            encodeDocumentMetadataV2(document.id, sharedOutput.metadata));
        assert(standalone.content.copy() == input.content.copy());
        assert(sharedOutput.metadata.hasStandardField(StandardMetadataKey.author) == owned);
        if (owned) {
            assert(sharedOutput.metadata.standardValue(StandardMetadataKey.author) == "Local writer");
            assert(sharedOutput.metadata.standardSourceStage(StandardMetadataKey.author) == htmlMetadataAnnotateStageKeyV1);
        }
        string publisher;
        foreach (ref const field; sharedOutput.metadata.extensionFields)
            if (field.key == "publisher-name") publisher = cast(string)field.value;
        assert(publisher == (owned && sourceIdentity ? "Source publisher" : ""));
    }
}
