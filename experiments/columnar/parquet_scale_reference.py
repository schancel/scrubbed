#!/usr/bin/env python3
"""Reciprocal synthetic PyArrow/DuckDB verification for flat parquet-d."""
import argparse
import hashlib
import json
from pathlib import Path
from time import perf_counter_ns

import duckdb
import pyarrow as pa
import pyarrow.parquet as pq

SCHEMA = pa.schema([
    pa.field("ordinal", pa.int64(), False), pa.field("content", pa.string(), False),
    pa.field("title", pa.string()), pa.field("word_count", pa.int32(), False),
    pa.field("score", pa.float64()), pa.field("retained", pa.bool_()),
    pa.field("fingerprint", pa.string(), False),
])
PHRASE = "Synthetic editorial body with fixed repeated paragraphs. "


def content(i, width, entropy):
    prefix = f"{i}:"
    if not entropy:
        return (prefix + PHRASE * (width // len(PHRASE) + 1))[:width]
    return (prefix + "".join(hashlib.sha256(f"{prefix}{b}".encode()).hexdigest().upper()
                             for b in range((width + 63) // 64)))[:width]


def row(i, width, entropy):
    body = content(i, width, entropy)
    return (i, body, (None, "", "Synthetic عنوان 标题")[i % 3], i % 1024,
            None if i % 5 == 0 else i % 32 / 8,
            None if i % 7 == 0 else i % 2 == 0,
            hashlib.sha256(body.encode()).hexdigest().upper())


def batches(n, batch, width, entropy):
    for start in range(0, n, batch):
        yield [row(i, width, entropy) for i in range(start, min(start + batch, n))]


def main():
    p = argparse.ArgumentParser()
    p.add_argument("mode", choices=["write", "arrow-read", "duck-read"])
    p.add_argument("path", type=Path)
    p.add_argument("rows", type=int)
    p.add_argument("width", type=int)
    p.add_argument("profile", choices=["repeat", "entropy"])
    p.add_argument("group_bytes", type=int)
    p.add_argument("codec", choices=["zstd", "uncompressed"])
    a = p.parse_args()
    assert pa.__version__ == "25.0.1" and duckdb.__version__ == "1.5.6"
    entropy = a.profile == "entropy"
    batch = max(1, a.group_bytes // (a.width + 96))
    start = perf_counter_ns()
    if a.mode == "write":
        with pq.ParquetWriter(a.path, SCHEMA, compression=a.codec if a.codec == "zstd" else None,
                              compression_level=3 if a.codec == "zstd" else None,
                              use_dictionary=False, write_statistics=False, data_page_version="1.0") as out:
            for group in batches(a.rows, batch, a.width, entropy):
                arrays = [pa.array(values, type=f.type) for values, f in zip(zip(*group), SCHEMA)]
                out.write_table(pa.Table.from_arrays(arrays, schema=SCHEMA))
    else:
        if a.mode == "arrow-read":
            file = pq.ParquetFile(a.path)
            assert file.schema_arrow.remove_metadata() == SCHEMA
            groups = (zip(*(col.to_pylist() for col in group.columns))
                      for group in file.iter_batches(batch_size=batch, use_threads=False))
        else:
            con = duckdb.connect(config={"threads": 1})
            result = con.execute("SELECT * FROM read_parquet(?)", [str(a.path)])
            def fetch():
                while group := result.fetchmany(batch):
                    yield group
            groups = fetch()
        i = 0
        for group in groups:
            for got in group:
                assert tuple(got) == row(i, a.width, entropy), f"cell mismatch in synthetic row {i}"
                i += 1
        assert i == a.rows
    elapsed = perf_counter_ns() - start
    meta = pq.ParquetFile(a.path).metadata
    assert meta.num_rows == a.rows
    print(json.dumps(dict(rows=a.rows, row_groups=meta.num_row_groups, bytes=a.path.stat().st_size,
                          elapsed_ns=elapsed)))


if __name__ == "__main__":
    main()
