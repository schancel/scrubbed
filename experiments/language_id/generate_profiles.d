/// Deterministic, network-free profile-table generator for
/// `domain.language_id`'s embedded n-gram tables. Reads the checked-in
/// authored seed corpora under `experiments/language_id/fixtures/profiles/`
/// and recomputes each language's ranked n-gram profile via
/// `domain.language_id.rankedNgramProfile` — the exact same pure function
/// the production module itself exposes, so there is only one ranking
/// algorithm to drift. `experiments/language_id/check.d` calls
/// `generateProfiles` directly and asserts the result is byte-identical to
/// the tables embedded in `source/domain/language_id.d`; this is the
/// drift-detection proof required by the accepted contract. This module
/// also has a `main()` for a human regenerating the embedded tables by hand
/// after an intentional seed-corpus change: it prints each table as a D
/// array literal ready to paste into `source/domain/language_id.d`.
module experiments.language_id.generate_profiles;

import domain.language_id : rankedNgramProfile;
import std.file : readText;
import std.path : buildPath;
import std.stdio : writefln, writeln;

struct GeneratedProfiles {
    string[] en;
    string[] es;
    string[] fr;
    string[] de;
    string[] pt;
    string[] it;
    string[] nl;
    string[] tr;
    string[] vi;
    string[] pl;
    string[] id;
    string[] hi;
    string[] bn;
    string[] ta;
    string[] te;
    string[] gu;
    string[] pa;
    string[] sv;
    string[] no;
    string[] da;
    string[] fi;
    string[] cs;
    string[] ro;
    string[] hu;
    string[] tl;
    string[] ms;
    string[] sw;
    string[] ha;
    string[] yo;
    string[] zu;
    string[] ku;
}

/// Regenerate the thirty-one language profile tables from the checked-in seed
/// corpora under `root` (normally `experiments/language_id/fixtures/
/// profiles`). A pure, deterministic function of the checked-in seed corpus
/// files: no network access, no randomness, and it writes nothing.
GeneratedProfiles generateProfiles(string root) {
    GeneratedProfiles result;
    result.en = rankedNgramProfile(readText(buildPath(root, "en.txt")));
    result.es = rankedNgramProfile(readText(buildPath(root, "es.txt")));
    result.fr = rankedNgramProfile(readText(buildPath(root, "fr.txt")));
    result.de = rankedNgramProfile(readText(buildPath(root, "de.txt")));
    result.pt = rankedNgramProfile(readText(buildPath(root, "pt.txt")));
    result.it = rankedNgramProfile(readText(buildPath(root, "it.txt")));
    result.nl = rankedNgramProfile(readText(buildPath(root, "nl.txt")));
    result.tr = rankedNgramProfile(readText(buildPath(root, "tr.txt")));
    result.vi = rankedNgramProfile(readText(buildPath(root, "vi.txt")));
    result.pl = rankedNgramProfile(readText(buildPath(root, "pl.txt")));
    result.id = rankedNgramProfile(readText(buildPath(root, "id.txt")));
    result.hi = rankedNgramProfile(readText(buildPath(root, "hi.txt")));
    result.bn = rankedNgramProfile(readText(buildPath(root, "bn.txt")));
    result.ta = rankedNgramProfile(readText(buildPath(root, "ta.txt")));
    result.te = rankedNgramProfile(readText(buildPath(root, "te.txt")));
    result.gu = rankedNgramProfile(readText(buildPath(root, "gu.txt")));
    result.pa = rankedNgramProfile(readText(buildPath(root, "pa.txt")));
    result.sv = rankedNgramProfile(readText(buildPath(root, "sv.txt")));
    result.no = rankedNgramProfile(readText(buildPath(root, "no.txt")));
    result.da = rankedNgramProfile(readText(buildPath(root, "da.txt")));
    result.fi = rankedNgramProfile(readText(buildPath(root, "fi.txt")));
    result.cs = rankedNgramProfile(readText(buildPath(root, "cs.txt")));
    result.ro = rankedNgramProfile(readText(buildPath(root, "ro.txt")));
    result.hu = rankedNgramProfile(readText(buildPath(root, "hu.txt")));
    result.tl = rankedNgramProfile(readText(buildPath(root, "tl.txt")));
    result.ms = rankedNgramProfile(readText(buildPath(root, "ms.txt")));
    result.sw = rankedNgramProfile(readText(buildPath(root, "sw.txt")));
    result.ha = rankedNgramProfile(readText(buildPath(root, "ha.txt")));
    result.yo = rankedNgramProfile(readText(buildPath(root, "yo.txt")));
    result.zu = rankedNgramProfile(readText(buildPath(root, "zu.txt")));
    result.ku = rankedNgramProfile(readText(buildPath(root, "ku.txt")));
    return result;
}

private string escaped(string s) {
    string r;
    foreach (dchar c; s) {
        if (c == '"') r ~= "\\\"";
        else if (c == '\\') r ~= "\\\\";
        else r ~= c;
    }
    return r;
}

private void printTable(string name, const(string)[] table) {
    writefln("static immutable string[] %s = [", name);
    foreach (ngram; table) writefln("    \"%s\",", escaped(ngram));
    writeln("];");
}

// Guarded behind a custom version identifier (rather than a plain `main`) so
// this module can also be compiled as a library into
// `experiments/language_id/check.d`, which defines its own `main` and calls
// `generateProfiles` directly. Build the standalone human-facing CLI with
// `-d-version=LanguageIdGenerateProfilesMain` (see this file's header doc
// comment / docs/language-id.md for the exact command).
version (LanguageIdGenerateProfilesMain)
void main(string[] args) {
    auto root = args.length > 1 ? args[1] :
        buildPath("experiments", "language_id", "fixtures", "profiles");
    auto generated = generateProfiles(root);
    writeln("// Regenerated from ", root, ".");
    writeln("// Paste below into source/domain/language_id.d's embedded profile tables");
    writeln("// only after an intentional seed-corpus change; `check.d` re-runs this");
    writeln("// generator on every release-active run and rejects any drift from what");
    writeln("// is currently embedded there.");
    printTable("languageProfileEn", generated.en);
    printTable("languageProfileEs", generated.es);
    printTable("languageProfileFr", generated.fr);
    printTable("languageProfileDe", generated.de);
    printTable("languageProfilePt", generated.pt);
    printTable("languageProfileIt", generated.it);
    printTable("languageProfileNl", generated.nl);
    printTable("languageProfileTr", generated.tr);
    printTable("languageProfileVi", generated.vi);
    printTable("languageProfilePl", generated.pl);
    printTable("languageProfileId", generated.id);
    printTable("languageProfileHi", generated.hi);
    printTable("languageProfileBn", generated.bn);
    printTable("languageProfileTa", generated.ta);
    printTable("languageProfileTe", generated.te);
    printTable("languageProfileGu", generated.gu);
    printTable("languageProfilePa", generated.pa);
    printTable("languageProfileSv", generated.sv);
    printTable("languageProfileNo", generated.no);
    printTable("languageProfileDa", generated.da);
    printTable("languageProfileFi", generated.fi);
    printTable("languageProfileCs", generated.cs);
    printTable("languageProfileRo", generated.ro);
    printTable("languageProfileHu", generated.hu);
    printTable("languageProfileTl", generated.tl);
    printTable("languageProfileMs", generated.ms);
    printTable("languageProfileSw", generated.sw);
    printTable("languageProfileHa", generated.ha);
    printTable("languageProfileYo", generated.yo);
    printTable("languageProfileZu", generated.zu);
    printTable("languageProfileKu", generated.ku);
}
