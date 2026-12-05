// Diagnostic only. Similarity never authorizes an alternate ownership,
// deletion or content merge. Inputs/individual signatures are private.
import domain.document : DocumentId, SourceLocator;
import domain.similarity_signature : similaritySignatures;
import domain.near_dedup_decision : jaccardEstimate, nearDuplicateThreshold;
import std.file : read;
import std.stdio : writeln;

int main(string[] args) {
    if (args.length < 3 || (args.length-1)%2) return 1;
    auto id = DocumentId.from(SourceLocator("alternate-diagnostic","offline","sample"));
    size_t count, comparable, nearMatches;
    double sum = 0, smallest = 1.0, largest = 0.0;
    for (size_t i=1; i<args.length; i+=2) {
        ++count;
        auto a = similaritySignatures(id,cast(const(ubyte)[]) read(args[i])).document;
        auto b = similaritySignatures(id,cast(const(ubyte)[]) read(args[i+1])).document;
        if (!a.hasKeys || !b.hasKeys) continue;
        ++comparable;
        const score = jaccardEstimate(a,b);
        sum += score;
        if (score >= nearDuplicateThreshold) ++nearMatches;
        if (score < smallest) smallest = score;
        if (score > largest) largest = score;
    }
    writeln("{\"pairs\":",count,",\"comparable\":",comparable,
        ",\"nearMatches\":",nearMatches,",\"mean\":",comparable ? sum/comparable : 0,
        ",\"min\":",comparable ? smallest : 0,",\"max\":",largest,"}");
    return 0;
}
