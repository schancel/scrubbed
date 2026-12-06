#!/usr/bin/env python3
"""Authored-only native/Parquet/Arrow reciprocal tests (pinned PyArrow, DuckDB)."""
from __future__ import annotations
import argparse
import datetime as dt
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile

import duckdb
import pyarrow as pa
import pyarrow.ipc as ipc
import pyarrow.parquet as pq

ROOT = "licensed-main-content-markdown:v1"
OWNED = "licensed-ownership-all9:v1"
INPUT = pa.schema([
    pa.field("schema_version", pa.int32(), False),
    pa.field("capture_id", pa.string(), False),
    pa.field("dataset_namespace", pa.string(), False),
    pa.field("source_key", pa.string(), False),
    pa.field("record_key", pa.string(), False),
    pa.field("observed_at", pa.timestamp("us", tz="UTC"), False),
    pa.field("input", pa.binary()),
])
PREFIXES = ["title", "author", "published", "url", "signature", "source_region_evidence"]
EVENTS = pa.schema([
    pa.field("schema_version", pa.int32(), False),
    *(pa.field(n, pa.string(), False) for n in [
        "policy", "profile", "job_id", "producer_commit", "producer_executable_sha256", "approval_id"]),
    pa.field("source_authors", pa.bool_(), False),
    pa.field("source_region", pa.bool_(), False),
    pa.field("input_ordinal", pa.int64(), False),
    *(pa.field(n, pa.string(), False) for n in [
        "capture_id", "dataset_namespace", "source_key", "record_key"]),
    pa.field("observed_at", pa.timestamp("us", tz="UTC"), False),
    pa.field("root_id", pa.string(), False), pa.field("document_id", pa.string(), False),
    pa.field("parent_id", pa.string()),
    pa.field("child_ordinal", pa.int64()),
    pa.field("event_ordinal", pa.int32(), False), pa.field("event_count", pa.int32(), False),
    *(pa.field(n, pa.string(), False) for n in ["status", "role", "content_state"]),
    pa.field("content", pa.binary()), pa.field("content_bytes", pa.int64()),
    pa.field("content_sha256", pa.binary()),
    *(field for prefix in PREFIXES for field in [
        pa.field(prefix + "_state", pa.string(), False),
        pa.field(prefix, pa.binary() if prefix in ("signature", "source_region_evidence") else pa.string()),
        pa.field(prefix + "_stage", pa.string()),
    ]),
])
BASE = dt.datetime(1970, 1, 1, tzinfo=dt.timezone.utc)
PARAGRAPH = ("Residents discussed the municipal project during a public council meeting last week. "
             "The independent report contains contextual details about the schedule, costs and consultation period. "
             "Local officials published the timetable after receiving community feedback. می‌رود。 ")
BODY = f'<div class="article-content"><p>{PARAGRAPH * 3}</p><p>{PARAGRAPH * 2}</p></div>'
FIGURE = ('<figure><img src="https://example.invalid/photo.png" alt="The meeting">'
          '<figcaption>Municipal hall during the council meeting.</figcaption></figure>')
TABLE = '<table><tr><th>Route</th><th>Hour</th></tr><tr><td>A</td><td>17:30</td></tr></table>'
HEAD = ('<head><meta charset="UTF-8"><title>Source Headline</title>'
        '<meta name="author" content="Editorial Byline">'
        '<meta property="article:published_time" content="2024-04-03">'
        '<link rel="canonical" href="https://example.invalid/news"></head>')
ARTICLE = f'<article id="post-42">{BODY}{FIGURE}{TABLE}</article>'
READER = ('<section class="comments"><div itemscope itemtype="https://schema.org/Comment">'
          '<span itemprop="author">PRIVATE READER Author</span>'
          '<time datetime="2026-01-01T12:00:00Z">12:00</time>'
          '<p itemprop="text">PRIVATE READER ROOT reply about the public meeting.</p></div></section>')
ALTERNATE = (
    '<header><div id="republication-tracker-tool-modal" style="display:none" role="dialog" '
    'aria-modal="true" aria-labelledby="republish-modal-label" data-postid="42">'
    '<div id="republication-tracker-tool-modal-content" style="display:none">'
    '<h2 id="republish-modal-label">Republish story</h2>'
    '<textarea id="republication-tracker-tool-shareable-content" readonly>'
    '&lt;p&gt;RESTRICTED ALTERNATE correction and attribution not primary&lt;/p&gt;</textarea>'
    '<textarea id="republication-tracker-tool-plain-text-content" readonly>'
    'RESTRICTED ALTERNATE plain text correction</textarea></div></div></header>'
)
MIXED = f"{HEAD}<main>{ALTERNATE}{ARTICLE}</main>{READER}"


def invoke(cmd: list[str], *, ok=True) -> dict:
    result = subprocess.run(cmd, capture_output=True, timeout=300)
    assert (result.returncode == 0) == ok, f"command exit mismatch ({result.returncode}, expected success {ok})"
    if ok:
        return json.loads(result.stdout)
    return {}


def input_records(payloads):
    return [
        {"schema_version": 1, "capture_id": f"cap-{i:08d}", "dataset_namespace": "columnar-fixture",
         "source_key": "publisher", "record_key": f"record-{i:08d}",
         "observed_at": BASE + dt.timedelta(microseconds=i-1), "input": payload}
        for i, payload in enumerate(payloads)
    ]


def create_input(path, payloads):
    tab = pa.Table.from_pylist(input_records(payloads), schema=INPUT)
    pq.write_table(tab, path, row_group_size=2, compression="snappy", data_page_version="2.0")
    return tab


def actual_schema(table):
    return table.schema.remove_metadata()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tool", type=Path)
    parser.add_argument("native_reference", type=Path)
    parser.add_argument("commit")
    parser.add_argument("--root-cli", action="store_true", help="use shipped command-shell form")
    args = parser.parse_args()
    assert (pa.__version__, duckdb.__version__) == ("25.0.1", "1.5.6")
    binary = str(args.tool.resolve())
    reference = str(args.native_reference.resolve())
    sha = hashlib.sha256(args.tool.read_bytes()).hexdigest()
    approval = "fixture-approval"

    def run_cmd(source, output, profile, flags):
        if args.root_cli:
            return [binary, "columnar-export", "--input", str(source), "--output", str(output),
                    "--profile", profile, "--producer-commit", args.commit, "--approval-id", approval, *flags]
        return [binary, "run", str(source), str(output), profile, args.commit, approval, *flags]

    def verify_cmd(path, profile, flags, expected=sha):
        if args.root_cli:
            return [binary, "columnar-verify", "--input", str(path), "--producer-executable-sha256", expected,
                    "--profile", profile, "--producer-commit", args.commit, "--approval-id", approval, *flags]
        return [binary, "verify", str(path), expected, profile, args.commit, approval, *flags]

    with tempfile.TemporaryDirectory(prefix="scrubbed-columnar-interop-") as temp:
        root = Path(temp)
        owned_input = root / "owned.parquet"
        owned_rows = create_input(owned_input, [(HEAD + ARTICLE).encode(), MIXED.encode(), None, b"", b"\xff",
                                                 ARTICLE.encode()])
        root_input = root / "root.parquet"
        create_input(root_input, [(HEAD + ARTICLE).encode(), None, b"", b"\xff", ARTICLE.encode()])
        cases = [
            (OWNED, owned_input, ["--source-region"], False, True),
            (OWNED, owned_input, ["--source-region", "--source-authors"], True, True),
            (OWNED, owned_input, [], False, False),
            (ROOT, root_input, [], False, False),
        ]
        summaries = []
        reciprocal = arrow_streams = native_ref = duckdb_checks = 0
        negative = 0
        for i, (profile, source, flags, authors, region) in enumerate(cases):
            output = root / f"out-{i}.parquet"
            result = invoke(run_cmd(source, output, profile, flags))
            assert result == invoke(verify_cmd(output, profile, flags))
            assert result["retained"] > 0 and result["null_input"] == 1
            if profile == OWNED:
                assert result["withheld"] > 0
            tab = pq.read_table(output)
            assert actual_schema(tab) == EVENTS
            rows = tab.to_pylist()
            retained = [r for r in rows if r["content_state"] == "present"]
            assert retained and any(b"\xe2\x80\x8c" in r["content"] for r in retained)
            assert any(r["title_state"] == "absent" for r in retained) # missing source title stays absent
            for row in retained:
                assert row["content_bytes"] == len(row["content"])
                assert row["content_sha256"] == hashlib.sha256(row["content"]).digest()
                assert row["signature_state"] == "present" and len(row["signature"]) == 546
                assert row["author_state"] != "present" or authors
                if not authors:
                    assert row["author_state"] == "withheld" and row["author"] is None
                if not region:
                    assert row["source_region_evidence_state"] == "withheld"
                    assert row["source_region_evidence"] is None
                for marker in [b"PRIVATE READER", b"RESTRICTED ALTERNATE"]:
                    assert marker not in row["content"] and marker not in (row["source_region_evidence"] or b"")
            for row in rows:
                assert row["observed_at"] == BASE + dt.timedelta(microseconds=row["input_ordinal"]-1)
                if row["content_state"] != "present":
                    for field in ["content", "content_bytes", "content_sha256", *PREFIXES]:
                        assert row[field] is None
                    assert all(row[k+"_state"] == "withheld" for k in PREFIXES)
            assert all(r["producer_executable_sha256"] == sha for r in rows)
            assert any(r["status"] == "null-input" and r["content_state"] == "absent" for r in rows)
            assert sum(r["status"] == "quarantined" for r in rows) >= 2 # empty and malformed are not null
            if profile == OWNED and region:
                assert any(r["source_region_evidence_state"] == "present" for r in retained)
                for r in retained:
                    if r["source_region_evidence_state"] == "present":
                        parsed = json.loads(r["source_region_evidence"])
                        assert parsed["role"] == "article"
            # Independently rerun native V3 and compare original retained content/metadata bytes.
            check = subprocess.run([reference, str(source), str(output), profile, args.commit, sha,
                                    str(authors).lower(), str(region).lower()], capture_output=True, timeout=120)
            assert check.returncode == 0, f"independent native roundtrip check failed: case {i}: {check.stderr.decode()[:300]}"
            print(check.stdout.decode().strip())
            native_ref += 1
            second = root / f"replay-{i}.parquet"
            assert result == invoke(run_cmd(source, second, profile, flags))
            assert hashlib.sha256(output.read_bytes()).digest() == hashlib.sha256(second.read_bytes()).digest()
            original = output.read_bytes()
            invoke(run_cmd(source, output, profile, flags), ok=False)
            assert output.read_bytes() == original
            negative += 1

            # Python reference writer -> actual native reader in both page versions
            # and four codecs, after real native writer -> Python reader above.
            for codec, page in [("snappy","2.0"), ("zstd","1.0"), ("gzip","2.0"), ("none","1.0")]:
                repack = root / f"python-{i}-{codec}.parquet"
                pq.write_table(tab, repack, compression=codec, row_group_size=2, data_page_version=page)
                assert invoke(verify_cmd(repack, profile, flags)) == result
                reciprocal += 1

            # Arrow IPC is a real external stream, not a claimed native IPC reader.
            stream_path = root / f"ipc-{i}.arrow"
            with pa.OSFile(str(stream_path), "wb") as sink:
                with ipc.new_stream(sink, EVENTS) as stream:
                    for batch in tab.replace_schema_metadata(None).to_batches(max_chunksize=2):
                        stream.write_batch(batch)
            arrow_repack = root / f"ipc-back-{i}.parquet"
            with pa.OSFile(str(stream_path), "rb") as stream_file:
                with ipc.open_stream(stream_file) as stream:
                    assert stream.schema == EVENTS
                    with pq.ParquetWriter(arrow_repack, EVENTS, compression="zstd") as writer:
                        for batch in stream:
                            writer.write_batch(batch)
            assert invoke(verify_cmd(arrow_repack, profile, flags)) == result
            arrow_streams += 1
            # Independent SQL reader checks every revision/nullable content cell.
            con = duckdb.connect()
            observed = con.execute(
                "SELECT capture_id,event_ordinal,content,content_sha256,epoch_us(observed_at) FROM read_parquet(?) ORDER BY input_ordinal,event_ordinal",
                [str(output)]).fetchall()
            assert observed == [(r["capture_id"],r["event_ordinal"],r["content"],r["content_sha256"],r["input_ordinal"]-1) for r in rows]
            con.close()
            duckdb_checks += 1
            invoke(verify_cmd(output, profile, flags, "0"*64), ok=False)
            negative += 1
            summaries.append({"profile":profile,"source_authors":authors,"source_region":region,
                              **{k:v for k,v in result.items() if k != "semantic_sha256"}})

        if args.root_cli:
            # Private-path flags must not be intercepted by generic journal routing.
            forbidden = root / "PRIVATE-JOURNAL"
            result = subprocess.run(run_cmd(root_input, root/"extra-out.parquet", ROOT, [])
                + ["--error-journal", str(forbidden)], capture_output=True)
            assert result.returncode != 0 and not forbidden.exists()
            assert not (root/"extra-out.parquet").exists()
            assert b"PRIVATE-JOURNAL" not in result.stderr + result.stdout
            for verb in ["columnar-export", "columnar-verify"]:
                result = subprocess.run([binary, verb, "--help"],capture_output=True)
                assert result.returncode == 0 and b"--producer-commit" in result.stdout
            negative += 1

        # Authored invalid input schemas, malformed payload/late failure and
        # duplicate capture IDs must expose no final file and no temp artifact.
        invalid_records = input_records([(HEAD+ARTICLE).encode(), None])
        bad_variants = []
        wrong = [dict(r) for r in invalid_records]; wrong[1]["schema_version"] = 2
        bad_variants.append(pa.Table.from_pylist(wrong,schema=INPUT))
        wrong = [dict(r) for r in invalid_records]; wrong[1]["capture_id"] = wrong[0]["capture_id"]
        bad_variants.append(pa.Table.from_pylist(wrong,schema=INPUT))
        wrong = [dict(r) for r in invalid_records]; wrong[1]["input"] = b"x" * (1024*1024+1)
        bad_variants.append(pa.Table.from_pylist(wrong,schema=INPUT))
        wrong_schema = INPUT.set(5,pa.field("observed_at", pa.timestamp("us"), False))
        bad_variants.append(pa.Table.from_pylist(invalid_records,schema=wrong_schema))
        bad_variants.append(pa.Table.from_pylist(invalid_records,schema=INPUT).drop(["record_key"]))
        for j,tab in enumerate(bad_variants):
            path = root / f"bad-input-{j}.parquet"; output = root / f"bad-out-{j}.parquet"
            pq.write_table(tab,path,row_group_size=1)
            invoke(run_cmd(path,output,ROOT,[]),ok=False)
            assert not output.exists()
            assert not list(root.glob(f".{output.name}.columnar-*.tmp"))
            negative += 1

        # Corrupt real typed output, never textual spoofing of a JSON envelope.
        base = pq.read_table(root/"out-0.parquet")
        rows = base.to_pylist()
        retained_at = next(i for i,r in enumerate(rows) if r["content_state"]=="present")
        withheld_at = next(i for i,r in enumerate(rows) if r["content_state"]=="withheld")
        variants=[]
        for field,value,index in [
            ("schema_version",2,0), ("document_id","child:v1:"+"0"*64,retained_at),
            ("content",b"altered",retained_at), ("signature",b"fake",retained_at),
            ("content",b"PRIVATE READER injection",withheld_at),
            ("title_state","present",withheld_at), ("source_region_evidence",b'{}',retained_at),
            ("event_count",3,withheld_at), ("capture_id","different",withheld_at),
            ("producer_commit","0"*40,retained_at),
        ]:
            bad=[dict(r) for r in rows]; bad[index][field]=value
            variants.append(pa.Table.from_pylist(bad,schema=EVENTS))
        bad=[dict(r) for r in rows]
        bad[retained_at].update(signature=None,signature_stage=None,signature_state="absent")
        variants.append(pa.Table.from_pylist(bad,schema=EVENTS))
        variants.append(pa.Table.from_pylist([r for i,r in enumerate(rows) if i!=withheld_at],schema=EVENTS))
        variants.append(base.drop(["title_state"]))
        for j,tab in enumerate(variants):
            path=root/f"bad-event-{j}.parquet"
            pq.write_table(tab,path,compression="zstd")
            invoke(verify_cmd(path,OWNED,["--source-region"]),ok=False)
            negative += 1
        print(json.dumps({"pyarrow":pa.__version__,"duckdb":duckdb.__version__,"cases":summaries,
                          "reciprocal_pq_files":reciprocal,"arrow_ipc_streams":arrow_streams,
                          "native_exact_reference_cases":native_ref,"duckdb_checks":duckdb_checks,
                          "negative_rejections":negative},sort_keys=True))


if __name__ == "__main__":
    main()
