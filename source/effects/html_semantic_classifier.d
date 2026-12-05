/// Experimental bounded native inference. Predictions are evidence, not
/// permission to delete nodes or route an exclusive content type.
module effects.html_semantic_classifier;

import effects.html_semantic_classifier_model;
import std.math : exp, isFinite;

enum string semanticClassifierSchema = "scrubbed.semantic-page-classifier.v1";
enum string semanticClassifierModelIdentity = modelIdentity;
enum string semanticClassifierFeatureSchema = modelFeatureSchema;
enum string[7] semanticPrimaryLabels = ["article", "forum", "listing", "collection",
    "documentation", "product", "service"];
enum string[9] semanticPresenceLabels = ["article", "discussion", "listing", "collection",
    "documentation", "product", "service", "liveblog", "table"];

struct SemanticPagePrediction {
    double[7] primaryScores = 0;
    int primary = -1; // unknown/abstention
    double[9] presenceScores = 0;
    ubyte[9] presenceKnown;
}

/// Caller must pass v1 feature schema. Invalid numeric inputs abstain.
/// No per-page allocation or mutable shared state.
SemanticPagePrediction classifySemanticPage(const ref float[48] x) pure nothrow @nogc {
    SemanticPagePrediction result;
    foreach (v; x) if (!isFinite(v)) return result;
    static if (primaryIsTrees) {
        foreach (root; treeRoots) {
            int at = root;
            // Trained trees have maximum depth six. Fixed traversal budget
            // ensures a bad generated artifact cannot induce unbounded work.
            foreach (_; 0 .. 8) {
                if (treeLeft[at] < 0) {
                    foreach (j, label; primaryClasses)
                        result.primaryScores[label] += treeValues[at * primaryClasses.length + j];
                    break;
                }
                auto f = treeFeatures[at];
                at = x[f] <= treeThresholds[at] ? treeLeft[at] : treeRight[at];
            }
        }
        foreach (ref v; result.primaryScores) v /= treeRoots.length;
    } else {
        double[7] z = 0;
        double maxLogit = -double.max;
        foreach (j, label; primaryClasses) {
            auto score = primaryIntercepts[j];
            foreach (k, v; x)
                score += primaryCoefficients[j * x.length + k] *
                    ((v - primaryMeans[k]) / primaryScales[k]);
            z[label] = score;
            if (score > maxLogit) maxLogit = score;
        }
        double sum = 0;
        foreach (label; primaryClasses) {
            result.primaryScores[label] = exp(z[label] - maxLogit);
            sum += result.primaryScores[label];
        }
        foreach (ref v; result.primaryScores) v /= sum;
    }
    double best = 0;
    foreach (i, v; result.primaryScores)
        if (v > best) { best = v; result.primary = cast(int)i; }
    if (best < primaryThreshold) result.primary = -1;
    foreach (j, available; presenceSupported) {
        if (!available) continue;
        auto head = presenceOffsets[j];
        double z = presenceIntercepts[head];
        foreach (k, v; x) {
            size_t idx = head * x.length + k;
            z += presenceCoefficients[idx] * ((v - presenceMeans[idx]) / presenceScales[idx]);
        }
        result.presenceKnown[j] = 1;
        result.presenceScores[j] = z >= 0 ? 1 / (1 + exp(-z)) : exp(z) / (1 + exp(z));
    }
    return result;
}

unittest {
    float[48] input = 0;
    auto p = classifySemanticPage(input);
    double total = 0;
    foreach (v; p.primaryScores) { assert(v >= 0 && v <= 1); total += v; }
    assert(total > .99999 && total < 1.00001);
    input[0] = float.max;
    p = classifySemanticPage(input);
    foreach(v; p.primaryScores) assert(isFinite(v));
    input[0] = float.nan;
    p = classifySemanticPage(input);
    assert(p.primary == -1);
    foreach (v; p.presenceKnown) assert(!v);
}
