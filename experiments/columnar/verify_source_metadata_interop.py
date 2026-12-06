#!/usr/bin/env python3
"""Reciprocal native <-> PyArrow & DuckDB verification for internal-source-metadata:v1."""
from __future__ import annotations

import argparse
import datetime as dt
import json
from pathlib import Path
import subprocess
import tempfile

import duckdb
import pyarrow as pa
import pyarrow.parquet as pq

RELATION = "internal-source-metadata:v1"
RECONCILED_PROFILE = "internal-source-metadata-reconciled:v1"
OWNED_PROFILE = "internal-source-metadata-owned:v1"
CUSTODY_ID = "internal-custody-test-2026-01"

INPUT_SCHEMA = pa.schema([
    pa.field("schema_version", pa.int32(), False),
    pa.field("capture_id", pa.string(), False),
    pa.field("dataset_namespace", pa.string(), False),
    pa.field("source_key", pa.string(), False),
    pa.field("record_key", pa.string(), False),
    pa.field("observed_at", pa.timestamp("us", tz="UTC"), False),
    pa.field("input", pa.binary()),
])

FIELD_NAMES = [
    "declared_language",
    "publisher_name",
    "site_name",
    "modified_date",
]

SOURCE_METADATA_SCHEMA = pa.schema([
    pa.field("schema_version", pa.int32(), False),
    pa.field("relation", pa.string(), False),
    pa.field("profile", pa.string(), False),
    pa.field("producer_commit", pa.string(), False),
    pa.field("producer_executable_sha256", pa.string(), False),
    pa.field("custody_id", pa.string(), False),
    pa.field("allow_declared_language", pa.bool_(), False),
    pa.field("allow_publisher_name", pa.bool_(), False),
    pa.field("allow_site_name", pa.bool_(), False),
    pa.field("allow_modified_date", pa.bool_(), False),
    pa.field("allow_conflict_provenance", pa.bool_(), False),
    pa.field("input_ordinal", pa.int64(), False),
    pa.field("capture_id", pa.string(), False),
    pa.field("dataset_namespace", pa.string(), False),
    pa.field("source_key", pa.string(), False),
    pa.field("record_key", pa.string(), False),
    pa.field("observed_at", pa.timestamp("us", tz="UTC"), False),
    pa.field("root_id", pa.string(), False),
    pa.field("document_id", pa.string(), False),
    pa.field("parent_id", pa.string()),
    pa.field("child_ordinal", pa.int64()),
    pa.field("status", pa.string(), False),
    *(
        field
        for prefix in FIELD_NAMES
        for field in [
            pa.field(prefix + "_state", pa.string(), False),
            pa.field(prefix, pa.string()),
            pa.field(prefix + "_stage", pa.string()),
            pa.field(prefix + "_rule", pa.string()),
            pa.field(prefix + "_has_conflict", pa.bool_(), False),
        ]
    ),
    pa.field("conflict_provenance_state", pa.string(), False),
    pa.field("conflict_provenance", pa.binary()),
    pa.field("conflict_provenance_stage", pa.string()),
])

HTML_RICH = (
    '<html lang="en-US"><head>'
    '<meta property="og:site_name" content="Metro Chronicle">'
    '<meta name="application-name" content="Metro Web">'
    '<meta property="article:modified_time" content="2026-04-05T14:30:00+02:00">'
    '<script type="application/ld+json">'
    '{"@type":"NewsArticle","publisher":{"@type":"Organization","name":"Metro Publishing Group"}}'
    '</script></head><body><article><p>Synthetic body text.</p></article></body></html>'
).encode("utf-8")

HTML_AMBIGUOUS = (
    '<html lang="fr"><head>'
    '<meta property="og:site_name" content="Journal Alpha">'
    '<meta property="og:site_name" content="Journal Beta">'
    '</head><body><p>Texte synthétique.</p></body></html>'
).encode("utf-8")

INVALID_UTF8 = b"\xff\xfe<p>broken</p>"


def invoke(cmd: list[str], *, expect_ok: bool = True) -> dict:
    proc = subprocess.run(cmd, capture_output=True, text=True, timeout=60)
    assert (proc.returncode == 0) == expect_ok, (
        f"cmd={cmd!r} rc={proc.returncode} expected_ok={expect_ok}\n"
        f"stdout={proc.stdout}\nstderr={proc.stderr}"
    )
    return json.loads(proc.stdout) if expect_ok else {}


def write_input_fixture(path: Path) -> None:
    t0 = dt.datetime(2026, 4, 5, 18, 0, 0, tzinfo=dt.timezone.utc)
    table = pa.table(
        {
            "schema_version": [1, 1, 1, 1],
            "capture_id": ["cap-001", "cap-002", "cap-003", "cap-004"],
            "dataset_namespace": ["internal-ns"] * 4,
            "source_key": ["synthetic-source"] * 4,
            "record_key": ["rec-1", "rec-2", "rec-3", "rec-4"],
            "observed_at": [t0 + dt.timedelta(seconds=60 * i) for i in range(4)],
            "input": [HTML_RICH, HTML_AMBIGUOUS, None, INVALID_UTF8],
        },
        schema=INPUT_SCHEMA,
    )
    pq.write_table(table, path, compression="snappy")


def replace_column(table: pa.Table, name: str, values, field: pa.Field | None = None) -> pa.Table:
    idx = table.schema.get_field_index(name)
    assert idx >= 0
    new_field = field if field is not None else table.schema.field(idx)
    arr = pa.array(values, type=new_field.type)
    return table.set_column(idx, new_field, arr)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("tool", type=Path)
    parser.add_argument("commit", type=str)
    args = parser.parse_args()

    with tempfile.TemporaryDirectory(prefix="scrubd-srcmeta-interop-") as tmp:
        root = Path(tmp)
        inp = root / "input.parquet"
        write_input_fixture(inp)

        all_flags = [
            "--allow-declared-language",
            "--allow-publisher-name",
            "--allow-site-name",
            "--allow-modified-date",
            "--allow-conflict-provenance",
        ]

        # 1. Full export (reconciled profile)
        full_out = root / "full.parquet"
        full_res = invoke([
            str(args.tool), "export",
            "--input", str(inp), "--output", str(full_out),
            "--profile", RECONCILED_PROFILE,
            "--producer-commit", args.commit,
            "--custody-id", CUSTODY_ID,
            *all_flags,
        ])
        exe_sha = full_res["executable_sha256"]
        assert full_res["rows"] == 4
        assert full_res["extracted"] == 2
        assert full_res["null_input"] == 1
        assert full_res["invalid_input"] == 1
        assert full_res["present_fields"] == 5
        assert full_res["ambiguous_fields"] == 1
        assert full_res["withheld_fields"] == 8
        assert full_res["conflict_rows"] == 2

        # 2. PyArrow schema & typed value verification
        table = pq.read_table(full_out)
        assert table.schema.equals(SOURCE_METADATA_SCHEMA, check_metadata=False), (
            f"schema mismatch:\ngot={table.schema}\nwant={SOURCE_METADATA_SCHEMA}"
        )
        assert table.schema.field("observed_at").type == pa.timestamp("us", tz="UTC")
        assert table.schema.field("modified_date").type == pa.string()
        rows = table.to_pylist()
        assert rows[0]["status"] == "extracted"
        assert rows[0]["declared_language_state"] == "present"
        assert rows[0]["declared_language"] == "en-us"
        assert rows[0]["publisher_name"] == "Metro Publishing Group"
        assert rows[0]["site_name"] == "Metro Chronicle"
        assert rows[0]["site_name_has_conflict"] is True
        assert rows[0]["modified_date"] == "2026-04-05"
        assert rows[0]["conflict_provenance_state"] == "present"
        cp0 = json.loads(rows[0]["conflict_provenance"].decode("utf-8"))
        assert cp0["version"] == "source-metadata-conflicts:v1"
        assert [f["field"] for f in cp0["fields"]] == ["site_name"]

        assert rows[1]["status"] == "extracted"
        assert rows[1]["declared_language"] == "fr"
        assert rows[1]["site_name_state"] == "ambiguous"
        assert rows[1]["site_name"] is None
        assert rows[1]["site_name_stage"] == "html-metadata-annotate"
        assert rows[1]["site_name_rule"] is None
        assert rows[1]["site_name_has_conflict"] is True
        assert rows[1]["publisher_name_state"] == "absent"
        assert rows[1]["modified_date_state"] == "absent"
        cp1 = json.loads(rows[1]["conflict_provenance"].decode("utf-8"))
        assert cp1["fields"][0]["status"] == "ambiguous"

        assert rows[2]["status"] == "null-input"
        assert rows[3]["status"] == "invalid-input"
        for idx in (2, 3):
            for name in FIELD_NAMES:
                assert rows[idx][name + "_state"] == "withheld"
                assert rows[idx][name] is None
            assert rows[idx]["conflict_provenance_state"] == "withheld"
            assert rows[idx]["conflict_provenance"] is None

        # 3. DuckDB 1.5.6 roundtrip SQL verification
        con = duckdb.connect()
        duck_rows = con.execute(
            "SELECT capture_id, status, declared_language, site_name_state, "
            "modified_date, conflict_provenance_state "
            "FROM read_parquet(?) ORDER BY input_ordinal",
            [str(full_out)],
        ).fetchall()
        assert duck_rows == [
            ("cap-001", "extracted", "en-us", "present", "2026-04-05", "present"),
            ("cap-002", "extracted", "fr", "ambiguous", None, "present"),
            ("cap-003", "null-input", None, "withheld", None, "withheld"),
            ("cap-004", "invalid-input", None, "withheld", None, "withheld"),
        ]
        con.close()

        # 4. Reciprocal PyArrow repacks -> native verify with exact semantic SHA-256
        repacks = [
            ("zstd", "1.0", 2),
            ("zstd", "2.0", 2),
            ("snappy", "1.0", 2),
            ("gzip", "1.0", 2),
            ("none", "1.0", 2),
            ("none", "2.0", 1),
        ]
        for i, (codec, page_ver, rg_size) in enumerate(repacks):
            repacked = root / f"repack-{i}-{codec}.parquet"
            pq.write_table(
                table,
                repacked,
                compression=codec,
                data_page_version=page_ver,
                row_group_size=rg_size,
            )
            verified = invoke([
                str(args.tool), "verify",
                "--input", str(repacked),
                "--profile", RECONCILED_PROFILE,
                "--producer-commit", args.commit,
                "--producer-executable-sha256", exe_sha,
                "--custody-id", CUSTODY_ID,
                *all_flags,
            ])
            assert verified["semantic_sha256"] == full_res["semantic_sha256"]

        # 5. Partial permissions: withhold site_name & publisher_name -> zero conflict leak
        partial_out = root / "partial.parquet"
        partial_flags = [
            "--allow-declared-language",
            "--allow-modified-date",
            "--allow-conflict-provenance",
        ]
        partial_res = invoke([
            str(args.tool), "export",
            "--input", str(inp), "--output", str(partial_out),
            "--profile", OWNED_PROFILE,
            "--producer-commit", args.commit,
            "--custody-id", CUSTODY_ID,
            *partial_flags,
        ])
        assert partial_res["ambiguous_fields"] == 0
        assert partial_res["conflict_rows"] == 0
        ptable = pq.read_table(partial_out)
        prows = ptable.to_pylist()
        assert prows[0]["site_name_state"] == "withheld"
        assert prows[0]["publisher_name_state"] == "withheld"
        assert prows[0]["conflict_provenance_state"] == "absent"
        assert prows[0]["conflict_provenance"] is None

        # 6. Negative / rejection tests
        negatives = 0

        # 6a. Licensed profile rejected on export
        invoke([
            str(args.tool), "export",
            "--input", str(inp), "--output", str(root / "bad-licensed.parquet"),
            "--profile", "licensed-ownership-all9:v1",
            "--producer-commit", args.commit,
            "--custody-id", CUSTODY_ID,
        ], expect_ok=False)
        negatives += 1

        # 6b. Output collision rejected without overwriting
        before_bytes = full_out.read_bytes()
        invoke([
            str(args.tool), "export",
            "--input", str(inp), "--output", str(full_out),
            "--profile", RECONCILED_PROFILE,
            "--producer-commit", args.commit,
            "--custody-id", CUSTODY_ID,
            *all_flags,
        ], expect_ok=False)
        assert full_out.read_bytes() == before_bytes
        negatives += 1

        # 6c. Cross-profile verify mismatch rejected
        invoke([
            str(args.tool), "verify",
            "--input", str(full_out),
            "--profile", OWNED_PROFILE,
            "--producer-commit", args.commit,
            "--producer-executable-sha256", exe_sha,
            "--custody-id", CUSTODY_ID,
            *all_flags,
        ], expect_ok=False)
        negatives += 1

        def reject_mutated(name: str, mutated: pa.Table, verify_flags: list[str], profile: str = RECONCILED_PROFILE):
            nonlocal negatives
            p = root / f"neg-{name}.parquet"
            pq.write_table(mutated, p, compression="zstd")
            invoke([
                str(args.tool), "verify",
                "--input", str(p),
                "--profile", profile,
                "--producer-commit", args.commit,
                "--producer-executable-sha256", exe_sha,
                "--custody-id", CUSTODY_ID,
                *verify_flags,
            ], expect_ok=False)
            negatives += 1

        # 6d. Wrong schema_version
        reject_mutated("version", replace_column(table, "schema_version", [2, 2, 2, 2]), all_flags)

        # 6e. Wrong relation
        reject_mutated("relation", replace_column(table, "relation", ["licensed-editorial-fields:v1"] * 4), all_flags)

        # 6f. modified_date cast to timestamp[us, UTC] (must remain literal string!)
        t_vals = [dt.datetime(2026, 4, 5, 14, 30, tzinfo=dt.timezone.utc), None, None, None]
        reject_mutated(
            "modified-as-ts",
            replace_column(table, "modified_date", t_vals, pa.field("modified_date", pa.timestamp("us", tz="UTC"))),
            all_flags,
        )

        # 6g. observed_at as plain int64
        reject_mutated(
            "obs-int64",
            replace_column(table, "observed_at", [1, 2, 3, 4], pa.field("observed_at", pa.int64(), False)),
            all_flags,
        )

        # 6h. observed_at as non-UTC naive timestamp
        naive = [dt.datetime(2026, 4, 5, 18, i, 0) for i in range(4)]
        reject_mutated(
            "obs-naive-ts",
            replace_column(table, "observed_at", naive, pa.field("observed_at", pa.timestamp("us"), False)),
            all_flags,
        )

        # 6i. Ambiguous field given non-null value
        bad_amb_val = replace_column(table, "site_name", ["Metro Chronicle", "Journal Alpha", None, None])
        reject_mutated("ambiguous-value", bad_amb_val, all_flags)

        # 6j. Ambiguous field with has_conflict=False
        bad_amb_flag = replace_column(table, "site_name_has_conflict", [True, False, False, False])
        reject_mutated("ambiguous-no-conflict", bad_amb_flag, all_flags)

        # 6k. Withheld field exposed as present in partial table
        bad_withheld = replace_column(ptable, "site_name_state", ["present", "withheld", "withheld", "withheld"])
        bad_withheld = replace_column(bad_withheld, "site_name", ["Leaked", None, None, None])
        bad_withheld = replace_column(bad_withheld, "site_name_stage", ["html-metadata-annotate", None, None, None])
        bad_withheld = replace_column(bad_withheld, "site_name_rule", ["meta[property=og:site_name]", None, None, None])
        reject_mutated("withheld-exposed", bad_withheld, partial_flags, OWNED_PROFILE)

        # 6l. Withheld field leaked inside conflict_provenance JSON
        leaked_cp = replace_column(ptable, "conflict_provenance_state", ["present", "absent", "withheld", "withheld"])
        leaked_cp = replace_column(leaked_cp, "conflict_provenance", [rows[0]["conflict_provenance"], None, None, None])
        leaked_cp = replace_column(leaked_cp, "conflict_provenance_stage", ["html-metadata-annotate", None, None, None])
        reject_mutated("conflict-leak", leaked_cp, partial_flags, OWNED_PROFILE)

        # 6m. Unknown key injected into conflict_provenance JSON
        bad_json = json.loads(rows[0]["conflict_provenance"].decode("utf-8"))
        bad_json["extra"] = "unapproved"
        bad_cp = replace_column(
            table,
            "conflict_provenance",
            [json.dumps(bad_json).encode("utf-8"), rows[1]["conflict_provenance"], None, None],
        )
        reject_mutated("conflict-extra-key", bad_cp, all_flags)

        # 6n. Duplicate/out-of-order capture_id
        reject_mutated("dup-capture", replace_column(table, "capture_id", ["cap-001", "cap-001", "cap-003", "cap-004"]), all_flags)

        print(json.dumps({
            "relation": RELATION,
            "pyarrow": pa.__version__,
            "duckdb": duckdb.__version__,
            "repacks_passed": len(repacks),
            "negatives_passed": negatives,
            "full_semantic_sha256": full_res["semantic_sha256"],
            "partial_semantic_sha256": partial_res["semantic_sha256"],
        }, indent=2))


if __name__ == "__main__":
    main()
