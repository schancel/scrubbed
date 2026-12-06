#!/usr/bin/env python3
"""Independently verify and time authored root columnar exports at larger scales.

Reference schema comes from reviewed candidate's authored interop fixture only.
No private corpus, URL resolution, participant input or actual source data.
"""
import argparse
import datetime as dt
import hashlib
import importlib.util
import json
from pathlib import Path
import re
import statistics
import subprocess
import tempfile
from time import perf_counter_ns

import duckdb
import pyarrow as pa
import pyarrow.parquet as pq


def fixture_module(path):
    spec = importlib.util.spec_from_file_location("candidate_interop_fixture", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def hash_file(path):
    with path.open("rb") as data:
        return hashlib.file_digest(data, "sha256").hexdigest()


def command(cmd):
    started = perf_counter_ns()
    p = subprocess.run(["/usr/bin/time", "-l", *map(str, cmd)], capture_output=True, timeout=1800)
    elapsed = perf_counter_ns() - started
    assert p.returncode == 0, f"authored columnar command exit {p.returncode}"
    match = re.search(rb"^\s*(\d+)\s+maximum resident set size", p.stderr, re.M)
    assert match, "Darwin resource metrics absent"
    return {"result": json.loads(p.stdout), "wall_ns": elapsed, "rss_bytes": int(match[1])}


def write_input(path, fixture, count, paragraphs):
    with pq.ParquetWriter(path, fixture.INPUT, compression="zstd", use_dictionary=False) as writer:
        # 32 rows * up to 64 paragraphs stays below group budget.
        for start in range(0, count, 32):
            records = []
            for i in range(start, min(start + 32, count)):
                paragraphs_html = "".join(
                    f"<p>Authored synthetic report record {i} paragraph {j}. " + fixture.PARAGRAPH +
                    " This independently generated identifier is part of this test paragraph: " +
                    hashlib.sha256(f"{i}:{j}".encode()).hexdigest() + ".</p>"
                    for j in range(paragraphs))
                payload = (fixture.HEAD + '<article id="post-42"><div class="article-content">' + fixture.BODY + paragraphs_html +
                           '</div>' + fixture.FIGURE + fixture.TABLE + '</article>').encode()
                records.append(dict(schema_version=1, capture_id=f"cap-{i:08d}",
                    dataset_namespace="authored-columnar-scale", source_key="synthetic-publisher",
                    record_key=f"record-{i:08d}", observed_at=fixture.BASE + dt.timedelta(microseconds=i-1),
                    input=payload))
            writer.write_table(pa.Table.from_pylist(records, schema=fixture.INPUT))


def verify_external(path, fixture, count, profile, binary_sha):
    file = pq.ParquetFile(path)
    assert file.schema_arrow.remove_metadata() == fixture.EVENTS
    i = content_bytes = 0
    for batch in file.iter_batches(batch_size=32, use_threads=False):
        for row in batch.to_pylist():
            assert row["schema_version"] == 1 and row["profile"] == profile
            assert row["producer_executable_sha256"] == binary_sha
            assert row["capture_id"] == f"cap-{i:08d}" and row["input_ordinal"] == i
            assert row["observed_at"] == fixture.BASE + dt.timedelta(microseconds=i-1)
            assert row["event_ordinal"] == 0 and row["event_count"] == 1
            assert row["content_state"] == "present" and row["content"]
            assert row["content_bytes"] == len(row["content"])
            assert row["content_sha256"] == hashlib.sha256(row["content"]).digest()
            assert f"Authored synthetic report record {i} paragraph 0".encode() in row["content"]
            assert row["signature_state"] == "present" and row["signature"]
            assert row["role"] == ("article" if profile != fixture.ROOT else "reviewed-editorial-root")
            content_bytes += len(row["content"])
            i += 1
    assert i == count
    con = duckdb.connect(config={"threads": 1})
    got = con.execute("SELECT count(*), sum(content_bytes), count(DISTINCT capture_id) FROM read_parquet(?)",
                      [str(path)]).fetchone()
    assert got == (count, content_bytes, count)
    return {"events": i, "content_bytes": content_bytes, "row_groups": file.metadata.num_row_groups,
            "output_bytes": path.stat().st_size, "sha256": hash_file(path)}


def main():
    p = argparse.ArgumentParser()
    p.add_argument("binary", type=Path)
    p.add_argument("commit")
    p.add_argument("candidate_fixture", type=Path)
    p.add_argument("--repetitions", type=int, default=3)
    a = p.parse_args()
    assert pa.__version__ == "25.0.1" and duckdb.__version__ == "1.5.6"
    fixture = fixture_module(a.candidate_fixture)
    binary = a.binary.resolve()
    binary_sha = hash_file(binary)
    profiles = [fixture.ROOT, fixture.OWNED]
    if hasattr(fixture, "GENERALIZED"):
        profiles.append(fixture.GENERALIZED)
    assert 1 <= a.repetitions <= 5
    with tempfile.TemporaryDirectory(prefix="scrubd-post-root-scale-") as temp:
        root = Path(temp)
        for count, paragraphs in [(256, 4), (2048, 4), (512, 64)]:
            source = root / "input.parquet"
            write_input(source, fixture, count, paragraphs)
            measurements = {profile: [] for profile in profiles}
            for r in range(a.repetitions):
                for profile in profiles if r % 2 == 0 else reversed(profiles):
                    dest = root / "result.parquet"
                    context = ["--profile", profile, "--producer-commit", a.commit, "--approval-id", "fixture-approval"]
                    if profile != fixture.ROOT:
                        context += ["--source-region"]
                    measured = command([binary, "columnar-export", "--input", source, "--output", dest, *context])
                    assert measured["result"]["roots"] == count and measured["result"]["retained"] == count
                    proof = verify_external(dest, fixture, count, profile, binary_sha)
                    checked = command([binary, "columnar-verify", "--input", dest, *context,
                                       "--producer-executable-sha256", binary_sha])
                    assert checked["result"] == measured["result"]
                    measurements[profile].append({"export": measured, "verify": checked, "external": proof})
                    dest.unlink()
            for profile, trials in measurements.items():
                assert len({r["external"]["sha256"] for r in trials}) == 1
                assert len({r["export"]["result"]["semantic_sha256"] for r in trials}) == 1
                print(json.dumps({"commit": a.commit, "producer_sha256": binary_sha,
                    "profile": profile, "roots": count, "paragraphs": paragraphs, "repetitions": a.repetitions,
                    "input_bytes": source.stat().st_size, "input_sha256": hash_file(source),
                    "export_median_wall_ns": statistics.median(r["export"]["wall_ns"] for r in trials),
                    "export_peak_rss_bytes": max(r["export"]["rss_bytes"] for r in trials),
                    "verify_median_wall_ns": statistics.median(r["verify"]["wall_ns"] for r in trials),
                    "verify_peak_rss_bytes": max(r["verify"]["rss_bytes"] for r in trials),
                    "trials": trials}), flush=True)
            source.unlink()


if __name__ == "__main__":
    main()
