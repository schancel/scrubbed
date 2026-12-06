// Benchmark-only alias expansion. Every alias maps to a bounded, explicit
// actual V3 ownership job; never reinterpret an unknown stage as a fallback.
module experiments.html_semantic.generalization_resource_modes;

private enum string owned = `,"owned-editorial":true`;
private enum string region = `,"include-region-evidence":true`;
private enum string alternates = `,"include-alternates":true`;
private enum string graph = `,"include-discussion-graph":true`;
private enum string annotate = `,"annotate-source-metadata":true`;
private enum string sourceRender =
    `,"source-url-from-record-key":true,"include-source-identity":true` ~
    `,"gfm-headerless-tables":true,"gfm-table-spans":true,"preserve-join-controls":true`;

private immutable string[] generalizedFlags = [
    `,"recover-fragmented-editorial":true`,
    `,"repair-source-table-headers":true`,
    `,"generalize-alternates":true`,
    `,"generalize-discussion":true`,
    `,"reconcile-source-evidence":true`,
    `,"recover-unclassified-editorial":true`,
    `,"include-document-support":true`,
    `,"include-primary-column-support":true`,
    `,"generalize-structured-alternates":true`
];

// Primary-column support is a separate opt-in of document support, not a
// universal replacement for the source region projection.
private bool validMask(uint mask) pure nothrow @nogc {
    return mask < (1u << generalizedFlags.length) && (!(mask & 128) || (mask & 64));
}

/// Return empty only for aliases not understood here. A selected generalized
/// full mode begins with all prior architecture options, then independently
/// enables accepted experimental flags by finite bit mask. Mask 0 is exactly
/// the previous ownership-all/source profiles.
string generalizationModeOptions(string aliasName) pure {
    import std.algorithm : startsWith;
    switch (aliasName) {
        case "ownership-owned-region": return owned ~ region;
        case "ownership-generalized-editorial": return owned ~ generalizedFlags[0];
        case "ownership-generalized-tables": return owned ~ region ~ generalizedFlags[1];
        case "ownership-generalized-alternates": return alternates ~ generalizedFlags[2];
        case "ownership-generalized-discussion": return graph ~ generalizedFlags[3];
        case "ownership-generalized-metadata": return annotate ~ generalizedFlags[4];
        case "ownership-generalized-metadata-source":
            return annotate ~ sourceRender ~ generalizedFlags[4];
        case "ownership-generalized-unclassified":
            return owned ~ generalizedFlags[5];
        case "ownership-generalized-document-support":
            return owned ~ region ~ generalizedFlags[6];
        case "ownership-generalized-primary-column-support":
            return owned ~ region ~ generalizedFlags[6] ~ generalizedFlags[7];
        case "ownership-generalized-structured-alternates":
            return alternates ~ generalizedFlags[8];
        default: break;
    }
    enum postFull = "ownership-post-all-";
    enum postSource = "ownership-post-source-";
    auto postWithSource = aliasName.startsWith(postSource);
    if (postWithSource || aliasName.startsWith(postFull)) {
        auto value = aliasName[postWithSource ? postSource.length : postFull.length .. $];
        if (!value.length || value.length > 6 || (value.length > 1 && value[0] == '0')) return null;
        uint postMask;
        foreach (ch; value) {
            if (ch < '0' || ch > '9') return null;
            postMask = postMask * 10 + cast(uint)(ch - '0');
        }
        if (!validPostMask(postMask)) return null;
        auto opts = annotate ~ owned ~ alternates ~ region ~ graph;
        if (postWithSource) opts ~= sourceRender;
        opts ~= postGeneralizedFlagOptions(postMask);
        return opts;
    }
    enum fullPrefix = "ownership-gen-all-";
    enum sourcePrefix = "ownership-gen-source-";
    auto withSource = aliasName.startsWith(sourcePrefix);
    string suffix;
    if (withSource) suffix = aliasName[sourcePrefix.length .. $];
    else if (aliasName.startsWith(fullPrefix)) suffix = aliasName[fullPrefix.length .. $];
    else return null;
    if (!suffix.length || suffix.length > 3 || (suffix.length > 1 && suffix[0] == '0')) return null;
    uint mask;
    foreach (ch; suffix) {
        if (ch < '0' || ch > '9') return null;
        mask = mask * 10 + cast(uint)(ch - '0');
    }
    if (!validMask(mask)) return null;
    string options = annotate ~ owned ~ alternates ~ region ~ graph;
    if (withSource) options ~= sourceRender;
    return options ~ generalizedFlagOptions(mask);
}

/// Flags only, for independently built native compatibility fixtures that
/// already enable and verify every prerequisite option.
string generalizedFlagOptions(uint mask) pure {
    import std.exception : enforce;
    enforce(validMask(mask), "invalid generalization mask");
    string options;
    foreach (i, flag; generalizedFlags)
        if (mask & (1u << i)) options ~= flag;
    return options;
}

unittest {
    import std.algorithm.searching : canFind;
    auto old = generalizationModeOptions("ownership-gen-all-0");
    assert(old == annotate ~ owned ~ alternates ~ region ~ graph);
    assert(generalizationModeOptions("ownership-gen-source-0") == old ~ sourceRender);
    auto one = generalizationModeOptions("ownership-gen-all-1");
    assert(one == old ~ generalizedFlags[0]);
    auto all = generalizationModeOptions("ownership-gen-all-511");
    foreach (flag; generalizedFlags) assert(all.canFind(flag));
    assert(generalizationModeOptions("ownership-generalized-tables") ==
        owned ~ region ~ generalizedFlags[1]);
    assert(generalizationModeOptions("ownership-generalized-metadata-source") ==
        annotate ~ sourceRender ~ generalizedFlags[4]);
    assert(generalizationModeOptions("ownership-generalized-primary-column-support") ==
        owned ~ region ~ generalizedFlags[6] ~ generalizedFlags[7]);
    assert(generalizationModeOptions("ownership-gen-all-192") ==
        old ~ generalizedFlags[6] ~ generalizedFlags[7]);
    assert(generalizationModeOptions("ownership-generalized-structured-alternates") ==
        alternates ~ generalizedFlags[8]);
    foreach (invalid; ["ownership-default", "ownership-gen-all-512", "ownership-gen-all-128",
            "ownership-gen-all-01", "ownership-gen-all-", "ownership-gen-source-abc",
            "ownership-gen-source-999"])
        assert(!generalizationModeOptions(invalid).length);
}

private immutable string[] postExtraFlags = [
    `,"corroborate-alternate-markup":true`,
    `,"generalize-ui-controls":true`,
    `,"generalize-conventional-discussion":true`,
    `,"reconcile-owned-metadata":true`,
    `,"include-scoped-header-row-support":true`,
    `,"recover-equivalent-editorial-ties":true`,
    `,"recover-complete-native-list":true`,
    `,"recover-source-lazy-images":true`
];
private bool validPostMask(uint mask) pure nothrow @nogc {
    return mask < (1u << (9 + postExtraFlags.length)) && validMask(mask & 511) &&
        (!(mask & 2048) || (mask & 8)) && (!(mask & 4096) || (mask & 16)) &&
        (!(mask & 8192) || (mask & 64));
}

string postGeneralizedFlagOptions(uint mask) pure {
    import std.exception : enforce;
    enforce(validPostMask(mask), "invalid post-release mask");
    auto options = generalizedFlagOptions(mask & 511);
    foreach (i, flag; postExtraFlags)
        if (mask & (1u << (9 + i))) options ~= flag;
    return options;
}
