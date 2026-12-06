/// Self-registering, annotate-only v3 stage (`html-structured-extract`):
/// extracts deterministic structured fields (Schema.org JSON-LD, HTML
/// Microdata, meta tags, text/HTML heuristics, and optional declarative
/// `field-specs`) over a zero-copy `withParsedHtml` tree and writes the
/// bounded JSON payload into `DocumentMetadata` as structured section
/// `"structured-fields"`.
///
/// Output surfaces:
///   - File / directory mode: published inside `document-metadata:v2` sidecars
///     by `document-metadata-publish`.
///   - JSONL `--jsonl-meta-field` streaming mode: attached as compact `fields`
///     inside the inline metadata object (e.g. `_scrubbed.fields`).
module effects.html_structured_extract_stage;

import effects.html_structured_extract : CustomFieldSpec,
    StructuredExtractOptions, StructuredExtractOutputLimit,
    extractStructuredFields, parseCustomFieldSpecs, structuredFieldsSchemaV1;
import effects.html_tree : HtmlFailure, HtmlFailureReason, HtmlTree,
    checkedHtmlByteLimit, defaultExtractHtmlBytes, withParsedHtml;
import stages.contract : PassMode, ResourceDeclaration, StageDecision,
    StageDeclaration, StageDocument;
import stages.registry : ConfiguredStageTransform, FilterPlacement,
    HtmlOutputShape, OptionDeclaration, OptionType, SideOutputCapability,
    StageCardinality, StageConfiguration, StageOptions, StageRegistration,
    registerStage;
import std.conv : to;
import std.exception : enforce;

enum htmlStructuredExtractStageKeyV1 = "html-structured-extract";
enum structuredFieldsSectionKeyV1 = "structured-fields";

private class HtmlStructuredExtractConfiguration : StageConfiguration {
    string charset;
    size_t byteLimit;
    bool enableHeuristics;
    immutable(CustomFieldSpec)[] customSpecs;

    this(string charset, size_t byteLimit, bool enableHeuristics,
            immutable(CustomFieldSpec)[] customSpecs) immutable {
        this.charset = charset;
        this.byteLimit = byteLimit;
        this.enableHeuristics = enableHeuristics;
        this.customSpecs = customSpecs;
    }
}

// Local purity bridge for `std.json`/`std.regex` inside our deterministic,
// side-effect-free extraction function, matching `topical_tags_extract_stage`
// and `pii_four_class`.
private immutable(ubyte)[] extractAndEncodeStructuredImpl(const ref HtmlTree tree,
        bool enableHeuristics, immutable(CustomFieldSpec)[] customSpecs) {
    auto opts = StructuredExtractOptions(enableHeuristics, customSpecs);
    auto extracted = extractStructuredFields(tree, opts);
    return extracted.encode();
}

private immutable(ubyte)[] extractAndEncodeStructuredPure(const ref HtmlTree tree,
        bool enableHeuristics, immutable(CustomFieldSpec)[] customSpecs) pure @trusted {
    alias PureFn = immutable(ubyte)[] function(const ref HtmlTree, bool,
        immutable(CustomFieldSpec)[]) pure;
    return (cast(PureFn) &extractAndEncodeStructuredImpl)(tree, enableHeuristics, customSpecs);
}

private StageDecision applyHtmlStructuredExtract(StageDocument input,
        immutable(StageConfiguration) configuration) pure {
    auto configured = cast(immutable(HtmlStructuredExtractConfiguration)) configuration;
    enforce(configured !is null, "invalid html-structured-extract configuration");
    if (input.content.size > configured.byteLimit)
        return StageDecision.quarantine("rawLimit");
    auto raw = input.content.copy();
    return withParsedHtml!(
        (const ref HtmlTree tree) {
            try {
                auto payload = extractAndEncodeStructuredPure(tree,
                    configured.enableHeuristics, configured.customSpecs);
                input.metadata = input.metadata.withStructuredSection(
                    structuredFieldsSectionKeyV1, payload, htmlStructuredExtractStageKeyV1);
                return StageDecision.map(input);
            } catch (StructuredExtractOutputLimit) {
                return StageDecision.quarantine("outputLimit");
            } catch (Exception) {
                return StageDecision.quarantine("structuredExtractFailure");
            }
        },
        (HtmlFailure failure) {
            auto reason = failure.reason.to!string;
            if (failure.reason == HtmlFailureReason.decode) {
                reason ~= ":" ~ failure.decodeReason.to!string;
                if (failure.hasOffendingOffset) reason ~= "@" ~ failure.offendingOffset.to!string;
            }
            return StageDecision.quarantine(reason);
        }
    )(raw, configured.charset, input.document.source.recordKey, configured.byteLimit);
}

private ConfiguredStageTransform factory(const ref StageOptions options) {
    auto chosen = "charset" in options;
    auto charset = chosen is null ? null : chosen.asText();
    auto configuredLimit = "max-html-bytes" in options;
    auto byteLimit = configuredLimit is null ? defaultExtractHtmlBytes :
        checkedHtmlByteLimit(configuredLimit.asInteger());
    auto heurOpt = "enable-heuristics" in options;
    const enableHeuristics = heurOpt is null ? true : heurOpt.asBoolean;
    auto specsOpt = "field-specs" in options;
    auto customSpecs = specsOpt is null ? null : parseCustomFieldSpecs(specsOpt.asText());
    return ConfiguredStageTransform(&applyHtmlStructuredExtract,
        new immutable HtmlStructuredExtractConfiguration(
            charset, byteLimit, enableHeuristics, customSpecs));
}

static this() {
    auto registration = StageRegistration(StageDeclaration(htmlStructuredExtractStageKeyV1,
        PassMode.singlePass, ResourceDeclaration(1, 32 * 1024 * 1024)),
        [OptionDeclaration("charset", OptionType.text),
         OptionDeclaration("max-html-bytes", OptionType.integer),
         OptionDeclaration("enable-heuristics", OptionType.boolean),
         OptionDeclaration("field-specs", OptionType.text)],
        null, null, &factory, FilterPlacement.none, StageCardinality.oneToOne,
        SideOutputCapability.none);
    // Annotate-only: leaves `.content` untouched and works on both raw HTML
    // (full Layer 1 + Layer 2) and plain-text / fragment descriptions.
    registration.requiresRawHtmlInput = false;
    registration.producesHtmlShape = HtmlOutputShape.unknown;
    registerStage(registration);
}

version (unittest) {
    import composition.compiler : compileJob;
    import composition.executor : runCompiledStage;
    import composition.job_executor : runCompiledJob;
    import content.pieces : Content, ContentPiece;
    import domain.document : Document, OutputName, SourceLocator;
    import domain.document_metadata : decodeDocumentMetadataV2;
    import effects.document_metadata_publish_stage : documentMetadataPublishKeyV1;
    import job.json : parseJobJson;
    import stages.contract : EventKind, StageEvent;
    import std.array : replace;
    import std.json : JSONValue, parseJSON;

    private StageEvent runStructuredExtract(string html, string optionsJson = "{}") {
        auto spec = parseJobJson(`{"version":3,"stages":[{"id":"sf",` ~
            `"implementation":"html-structured-extract","options":` ~ optionsJson ~ `,"filters":[]}]}`);
        auto plan = compileJob(spec);
        auto doc = Document(SourceLocator("local-html:v1", "/tmp", "page.html"), OutputName("page.html"));
        auto input = StageDocument(doc, new Content([ContentPiece.own(cast(const(ubyte)[]) html)]));
        auto result = runCompiledStage([input], plan.stages[0]);
        assert(result.events.length == 1);
        return result.events[0];
    }

    private JSONValue parseStructuredSection(const ref StageEvent ev) {
        assert(ev.kind == EventKind.emitted);
        auto sections = ev.payload.metadata.structuredSections;
        assert(sections.length == 1);
        assert(sections[0].sectionId == structuredFieldsSectionKeyV1);
        assert(sections[0].sourceStage == htmlStructuredExtractStageKeyV1);
        return parseJSON(cast(string) sections[0].payload);
    }
}

unittest {
    // 1. Greenhouse / Lever-style JSON-LD JobPosting (@graph + nested objects + multi-type)
    immutable greenhouseHtml = `<!doctype html><html><head>
        <script type="application/ld+json">{
            "@context": "https://schema.org",
            "@graph": [
                {"@type": "WebSite", "name": "Acme Careers"},
                {
                    "@type": ["Thing", "JobPosting"],
                    "title": "Staff Systems Engineer",
                    "hiringOrganization": {"@type": "Organization", "name": "Acme Robotics"},
                    "employmentType": "FULL_TIME",
                    "jobLocationType": "TELECOMMUTE",
                    "jobLocation": {
                        "@type": "Place",
                        "address": {
                            "@type": "PostalAddress",
                            "addressLocality": "Denver",
                            "addressRegion": "CO",
                            "addressCountry": "US",
                            "postalCode": "80202"
                        }
                    },
                    "baseSalary": {
                        "@type": "MonetaryAmount",
                        "currency": "USD",
                        "value": {
                            "@type": "QuantitativeValue",
                            "minValue": 175000,
                            "maxValue": 210000,
                            "unitText": "YEAR"
                        }
                    },
                    "datePosted": "2026-12-01",
                    "validThrough": "2027-01-15",
                    "url": "https://boards.greenhouse.io/acme/jobs/12345"
                }
            ]
        }</script>
    </head><body><h1>Ignored Fallback Heading</h1><p>Part-time $20/hr</p></body></html>`;

    auto ev = runStructuredExtract(greenhouseHtml);
    auto j = parseStructuredSection(ev);
    assert(j["schema"].str == structuredFieldsSchemaV1);
    assert(j["detected_type"].str == "job_posting");
    auto jp = j["job_posting"];
    // JSON-LD must win over conflicting body heuristics ("Part-time $20/hr").
    assert(jp["title"]["value"].str == "Staff Systems Engineer");
    assert(jp["title"]["source"].str == "json_ld");
    assert(jp["title"]["confidence"].str == "high");
    assert(jp["hiring_organization"]["value"].str == "Acme Robotics");
    assert(jp["employment_type"]["value"].str == "full_time");
    assert(jp["remote_policy"]["value"].str == "remote");
    assert(jp["location"]["value"]["city"].str == "Denver");
    assert(jp["location"]["value"]["region"].str == "CO");
    assert(jp["location"]["value"]["postal_code"].str == "80202");
    assert(jp["compensation"]["value"]["min"].integer == 175000);
    assert(jp["compensation"]["value"]["max"].integer == 210000);
    assert(jp["compensation"]["value"]["currency"].str == "USD");
    assert(jp["compensation"]["value"]["period"].str == "year");
    assert(jp["date_posted"]["value"].str == "2026-12-01");
    assert(jp["valid_through"]["value"].str == "2027-01-15");
    assert(jp["apply_url"]["value"].str == "https://boards.greenhouse.io/acme/jobs/12345");
}

unittest {
    // 2. Municipal HTML job page without JSON-LD (nav + cookie banner + similar-jobs chrome)
    immutable muniHtml = `<!doctype html><html><body>
        <nav><a href="/">Home</a> <a href="/jobs">Part-time Internships $15/hr</a></nav>
        <div class="cookie-banner">We use cookies. Temporary storage only.</div>
        <main>
            <h1>Senior Civil Engineer II</h1>
            <p>Salary: $135,000 - $162,000/yr | Full-time | Hybrid (2 days remote)</p>
            <p>Posted Dec 4, 2026. Closes 2026-12-31.</p>
            <p>Call HR at 555-867-5309, ZIP 94105.</p>
        </main>
        <aside class="similar-jobs">
            <h2>Similar Jobs</h2>
            <p>Parks Seasonal Worker $22/hr Temporary</p>
        </aside>
    </body></html>`;

    auto ev = runStructuredExtract(muniHtml);
    auto j = parseStructuredSection(ev);
    assert(j["detected_type"].str == "job_posting");
    auto jp = j["job_posting"];
    assert(jp["title"]["value"].str == "Senior Civil Engineer II");
    assert(jp["title"]["source"].str == "heuristic");
    assert(jp["employment_type"]["value"].str == "full_time");
    assert(jp["remote_policy"]["value"].str == "hybrid");
    assert(jp["compensation"]["value"]["min"].integer == 135000);
    assert(jp["compensation"]["value"]["max"].integer == 162000);
    assert(jp["compensation"]["value"]["currency"].str == "USD");
    assert(jp["compensation"]["value"]["period"].str == "year");
    assert(jp["date_posted"]["value"].str == "2026-12-04");
    assert(jp["valid_through"]["value"].str == "2026-12-31");
}

unittest {
    // 3. Schema.org Event (JSON-LD)
    immutable eventHtml = `<html><head><script type="application/ld+json">{
        "@type": "MusicEvent",
        "name": "Winter Chamber Concert",
        "startDate": "2026-12-18T19:30:00-07:00",
        "endDate": "2026-12-18T21:30:00-07:00",
        "location": {
            "@type": "Place",
            "name": "Civic Hall",
            "address": {"addressLocality": "Boulder", "addressRegion": "CO"}
        },
        "organizer": {"@type": "Organization", "name": "Front Range Symphony"},
        "isAccessibleForFree": false,
        "offers": {"@type": "Offer", "price": 25, "priceCurrency": "USD"},
        "url": "https://example.org/events/winter-concert"
    }</script></head><body></body></html>`;

    auto ev = runStructuredExtract(eventHtml);
    auto j = parseStructuredSection(ev);
    assert(j["detected_type"].str == "event");
    auto e = j["event"];
    assert(e["name"]["value"].str == "Winter Chamber Concert");
    assert(e["start_date"]["value"].str == "2026-12-18T19:30:00-07:00");
    assert(e["end_date"]["value"].str == "2026-12-18T21:30:00-07:00");
    assert(e["location"]["value"]["name"].str == "Civic Hall");
    assert(e["location"]["value"]["city"].str == "Boulder");
    assert(e["organizer"]["value"].str == "Front Range Symphony");
    assert(e["is_free"]["value"].boolean == false);
    assert(e["price"]["value"]["min"].integer == 25);
    assert(e["price"]["value"]["currency"].str == "USD");
    assert(e["url"]["value"].str == "https://example.org/events/winter-concert");
}

unittest {
    // 4. Gov surplus / classifieds Product/Offer (Microdata + declarative field-specs)
    immutable surplusHtml = `<html><body>
        <div itemscope itemtype="https://schema.org/Product">
            <h1 itemprop="name">2019 Ford F-250 Utility Truck</h1>
            <span itemprop="brand">Ford</span>
            <span itemprop="sku">LOT-4421</span>
            <div itemprop="offers" itemscope itemtype="https://schema.org/Offer">
                <meta itemprop="priceCurrency" content="USD">
                <span itemprop="price">14500</span>
                <link itemprop="itemCondition" href="https://schema.org/UsedCondition">
                <link itemprop="availability" href="https://schema.org/InStock">
                <span itemprop="seller">State Surplus Division</span>
            </div>
        </div>
        <div class="meta">Agency: DOT-FLEET-09</div>
        <time id="close-date" datetime="2026-12-20">Dec 20, 2026</time>
        <span class="min-bid">Minimum Bid: $14,500</span>
    </body></html>`;

    immutable specs = `[` ~
        `{"name":"agency_code","selector":"div.meta","regex":"Agency:\\s*([A-Z0-9-]+)","type":"text"},` ~
        `{"name":"bid_close","selector":"#close-date","attr":"datetime","type":"date"},` ~
        `{"name":"starting_bid","selector":".min-bid","type":"money"}` ~
    `]`;
    auto ev = runStructuredExtract(surplusHtml,
        `{"field-specs":"` ~ specs.replace(`\`, `\\`).replace(`"`, `\"`) ~ `"}`);
    auto j = parseStructuredSection(ev);
    assert(j["detected_type"].str == "product");
    auto p = j["product"];
    assert(p["name"]["value"].str == "2019 Ford F-250 Utility Truck");
    assert(p["name"]["source"].str == "microdata");
    assert(p["brand"]["value"].str == "Ford");
    assert(p["sku"]["value"].str == "LOT-4421");
    assert(p["price"]["value"].integer == 14500);
    assert(p["currency"]["value"].str == "USD");
    assert(p["condition"]["value"].str == "used");
    assert(p["availability"]["value"].str == "in_stock");
    assert(p["seller"]["value"].str == "State Surplus Division");
    auto c = j["custom"];
    assert(c["agency_code"]["value"].str == "DOT-FLEET-09");
    assert(c["agency_code"]["source"].str == "custom_spec");
    assert(c["bid_close"]["value"].str == "2026-12-20");
    assert(c["starting_bid"]["value"]["min"].integer == 14500);
    assert(c["starting_bid"]["value"]["currency"].str == "USD");
}

unittest {
    // 5. Spanish-language job post + hourly & k-shorthand money formats
    immutable esHtml = `<html><body><main>
        <h1>Ingeniero de Datos Senior</h1>
        <p>Salario: EUR 70,000 anuales. Jornada completa, trabajo remoto.</p>
        <p>Publicado: 4 de diciembre de 2026. Fecha límite: 2026-12-31.</p>
    </main></body></html>`;
    auto ev = runStructuredExtract(esHtml);
    auto j = parseStructuredSection(ev);
    assert(j["detected_type"].str == "job_posting");
    auto jp = j["job_posting"];
    assert(jp["employment_type"]["value"].str == "full_time");
    assert(jp["remote_policy"]["value"].str == "remote");
    assert(jp["compensation"]["value"]["min"].integer == 70000);
    assert(jp["compensation"]["value"]["currency"].str == "EUR");
    assert(jp["compensation"]["value"]["period"].str == "year");
    assert(jp["date_posted"]["value"].str == "2026-12-04");
    assert(jp["valid_through"]["value"].str == "2026-12-31");

    // Also verify hourly & k-shorthand ranges.
    auto hrEv = runStructuredExtract(`<p>Pay: $38-$48/hr, Contract</p>`);
    auto hrComp = parseStructuredSection(hrEv)["job_posting"]["compensation"]["value"];
    assert(hrComp["min"].integer == 38 && hrComp["max"].integer == 48 && hrComp["period"].str == "hour");

    auto kEv = runStructuredExtract(`<p>Compensation: $175k–$210k, Full-time</p>`);
    auto kComp = parseStructuredSection(kEv)["job_posting"]["compensation"]["value"];
    assert(kComp["min"].integer == 175000 && kComp["max"].integer == 210000 && kComp["period"].str == "year");
}

unittest {
    // 6. Adversarial / malformed JSON-LD + non-price numbers must never false-match
    immutable advHtml = `<html><head>
        <script type="application/ld+json">{broken json: [1, 2, </script>
        <script type="application/ld+json">[[[[[[[[[[[[[[[[[[[[1]]]]]]]]]]]]]]]]]]]]</script>
    </head><body>
        <p>Contact office at 555-123-4567 or (800) 555-0199. Office ZIP 94105-1234.</p>
        <p>Reference #987654, case 2026-12-31, building 1200-1400.</p>
    </body></html>`;
    auto ev = runStructuredExtract(advHtml);
    auto j = parseStructuredSection(ev);
    assert(j["detected_type"].str == "general");
    assert(("job_posting" in j.object) is null);
    assert(("product" in j.object) is null);
    assert(("event" in j.object) is null);

    // Bounded rawLimit quarantine
    auto qEv = runStructuredExtract("<html><body>hello world</body></html>", `{"max-html-bytes":8}`);
    assert(qEv.kind == EventKind.quarantined && qEv.reason == "rawLimit");
}

unittest {
    // 7. End-to-end document-metadata:v2 sidecar publication via document-metadata-publish
    auto spec = parseJobJson(`{"version":3,"stages":[` ~
        `{"id":"sf","implementation":"html-structured-extract","options":{},"filters":[]},` ~
        `{"id":"pub","implementation":"document-metadata-publish","options":{},"filters":[]}` ~
        `]}`);
    auto plan = compileJob(spec);
    auto doc = Document(SourceLocator("local-html:v1", "/tmp", "job.html"), OutputName("job.html"));
    auto html = `<script type="application/ld+json">{"@type":"JobPosting","title":"Backend Dev"}</script>`;
    auto events = runCompiledJob(StageDocument(doc, new Content([ContentPiece.own(cast(const(ubyte)[]) html)])), plan);
    assert(events.length == 1 && events[0].kind == EventKind.emitted);
    assert(events[0].sideOutputs.length == 1);
    assert(events[0].sideOutputs[0].key == documentMetadataPublishKeyV1);
    auto decoded = decodeDocumentMetadataV2(doc.id, cast(string) events[0].sideOutputs[0].bytes);
    assert(decoded.structuredSections.length == 1);
    assert(decoded.structuredSections[0].sectionId == structuredFieldsSectionKeyV1);
    auto payload = parseJSON(cast(string) decoded.structuredSections[0].payload);
    assert(payload["job_posting"]["title"]["value"].str == "Backend Dev");
}
