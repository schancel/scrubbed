#!/usr/bin/env python3
"""Sample the actual stage on macOS, publishing only aggregate stack categories.

Stack observations are wall-clock samples, not precise CPU timings or
allocation counts. The timed benchmark remains followup_resource_evaluation.
"""
import argparse
from collections import Counter
from dataclasses import dataclass, field
import json
from pathlib import Path
import re
import subprocess
import tempfile
import time

from followup_resource_evaluation import cohort, cohort_summary, sha256file


@dataclass
class Node:
    count: int
    symbol: str
    children: list = field(default_factory=list)


def parse_callgraph(report):
    try:
        section = report.split("Call graph:\n", 1)[1].split("Total number in stack", 1)[0]
    except IndexError:
        raise ValueError("missing sample call graph") from None
    roots = []
    parents = []
    pattern = re.compile(r"^[ !:+|]*(\d+)\s+(.+)$")
    for line in section.splitlines():
        if not (m := pattern.match(line)):
            continue
        col = m.start(1)
        node = Node(int(m[1]), m[2].split("  (in ", 1)[0])
        while parents and parents[-1][0] >= col:
            parents.pop()
        if parents:
            parents[-1][1].children.append(node)
        else:
            roots.append(node)
        parents.append((col, node))
    if not roots:
        raise ValueError("empty sample call graph")
    return roots


def exclusive_paths(node, ancestors=()):
    path = (*ancestors, node.symbol)
    exclusive = node.count - sum(c.count for c in node.children)
    if exclusive < 0:
        raise ValueError("inconsistent inclusive sample counts")
    if exclusive:
        yield path, exclusive
    for child in node.children:
        yield from exclusive_paths(child, path)


def category(path):
    # D mangling embeds argument type modules in signatures: matching an
    # arbitrary occurrence of html_markdown confuses extraction wrappers
    # accepting MarkdownRenderOptions with the renderer itself. Match the
    # owning module prefix or distinctive function names only.
    def module(symbol, name):
        return symbol.startswith(f"_D7effects{len(name)}{name}") or \
            symbol.startswith(f"effects.{name}.")

    architecture_modules = (
        ("html_document_analysis", "shared_document_analysis"),
        ("html_owned_regions", "owned_editorial_regions"),
        ("html_editorial_clusters", "fragmented_editorial_clusters"),
        ("html_document_support", "document_support"),
        ("html_alternate_representations", "alternate_representation"),
        ("html_discussion_graph", "discussion_graph"),
        ("html_ownership_projection", "region_projection"),
    )
    for symbol in reversed(path):
        for name, label in architecture_modules:
            if module(symbol, name):
                return label
        if module(symbol, "html_markdown") or "renderMarkdown" in symbol:
            return "markdown_render"
        if module(symbol, "html_metadata") or symbol.startswith("_D6domain17document_metadata"):
            return "metadata"
        if (module(symbol, "html_semantic_features") or
                module(symbol, "html_semantic_classifier") or "analyzeSemanticHtml" in symbol):
            return "shared_facts"
        if (module(symbol, "html_semantic_blocks") or
                any(marker in symbol for marker in ("extractSemanticBlocks",
                    "discussion_regions", "extractDiscussion", "collectDiscussion", "recoverDiscussion"))):
            return "discussion_select"
        if (module(symbol, "html_main_content") or
                "extractMainContent" in symbol or "selectedContentTreeWithSiblings" in symbol):
            return "legacy_article_select"
        if (module(symbol, "html_tree") or module(symbol, "html_decode") or
                symbol.startswith("lxb_") or symbol.startswith("lexbor")):
            return "parse_tree"
        if any(marker in symbol for marker in ("splitRegions", "materialize")):
            return "materialize"
    return "executor_other"


def summarize(report):
    categories = Counter()
    allocation_stack = Counter()
    copy_stack = Counter()
    source_metadata_stack = Counter()
    for root in parse_callgraph(report):
        for path, count in exclusive_paths(root):
            stack = " ".join(path)
            if "runCompiledJob" not in stack or "workerThread" not in stack:
                continue
            label = category(path)
            categories[label] += count
            # Attribute parser samples to source metadata only when an
            # actual metadata-annotate owning-module frame is present.
            # Metadata synthesized inside an extraction stage is distinct.
            # Inlined-away wrapper frames cannot be attributed precisely.
            name = "html_metadata_annotate_stage"
            if any(symbol.startswith((f"_D7effects{len(name)}{name}",
                                      f"effects.{name}.")) for symbol in path):
                source_metadata_stack[label] += count
            # This is an independent overlapping attribution, not a count
            # of allocator invocations. Recursive frames count once per sample.
            if any(marker in stack for marker in (
                    "_d_new", "_d_arrayappend", "_d_alloc", "gc_malloc",
                    "gc_qalloc", "gc_realloc", "conservative_gc", "GC4", "malloc", "realloc")):
                allocation_stack[label] += count
            if any(marker in stack for marker in (
                    "copyTo", "Content4copy", "ContentPiece3own", "retainImmutable",
                    "_d_arraycopy", "memcpy", "memmove", "idup")):
                copy_stack[label] += count
    if not categories:
        raise ValueError("no samples from worker stage executor")
    return {"stage_stack_observations": sum(categories.values()),
            "phase_observations": dict(sorted(categories.items())),
            "allocator_stack_observations": dict(sorted(allocation_stack.items())),
            "copy_stack_observations": dict(sorted(copy_stack.items())),
            "source_metadata_stage_observations": dict(sorted(source_metadata_stack.items()))}


def capture(binary, stage, paths, duration, workers):
    # Long enough to keep the worker active; terminate only this private
    # profiling process after collecting samples, never a competing job.
    docs = min(100000, len(paths) * 1000)
    cmd = [str(binary), stage, str(workers), str(docs), *map(str, paths)]
    with tempfile.TemporaryDirectory(prefix="scrubd-stack-profile-") as tmp, \
            tempfile.TemporaryFile() as out, tempfile.TemporaryFile() as err:
        report = Path(tmp) / "profile.txt"
        child = subprocess.Popen(cmd, stdout=out, stderr=err)
        try:
            time.sleep(3)
            if child.poll() is not None:
                raise ValueError("probe ended before sampling")
            sample = subprocess.run(["/usr/bin/sample", str(child.pid), str(duration),
                                     "1", "-file", str(report)],
                                    capture_output=True, timeout=duration+60)
            if sample.returncode or not report.exists():
                raise ValueError("stack sampling unavailable")
            return summarize(report.read_text())
        finally:
            if child.poll() is None:
                child.terminate()
                try:
                    child.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    child.kill()
                    child.wait()


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("manifest", type=Path)
    p.add_argument("binary", type=Path)
    p.add_argument("stage")
    p.add_argument("--mixed", type=Path, action="append", default=[])
    p.add_argument("--duration", type=int, default=10)
    p.add_argument("--workers", type=int, choices=(1, 4), default=1)
    args = p.parse_args()
    if not 2 <= args.duration <= 30:
        p.error("duration 2..30 seconds")
    paths = cohort(args.manifest, args.mixed)
    print(json.dumps({**cohort_summary(paths, [args.manifest, *args.mixed]),
                      "binary_sha256": sha256file(args.binary),
                      "stage": args.stage, "workers": args.workers,
                      "duration": args.duration,
                      **capture(args.binary.resolve(), args.stage, paths,
                                args.duration, args.workers)}))


if __name__ == "__main__":
    main()
