#!/usr/bin/env python3
"""Authored local native columnar throughput and RSS; no corpus inputs."""
from __future__ import annotations
import argparse
import datetime as dt
import json
from pathlib import Path
import re
import subprocess
import tempfile
import time

import pyarrow as pa
import pyarrow.parquet as pq
from verify_interop import INPUT, ROOT, ARTICLE, HEAD

def write_input(path, rows):
    with pq.ParquetWriter(path, INPUT, compression="snappy") as writer:
        for start in range(0, rows, 256):
            records=[]
            for i in range(start,min(start+256,rows)):
                records.append(dict(schema_version=1,capture_id=f"cap-{i:08d}",
                    dataset_namespace="columnar-throughput-fixture",source_key="publisher",
                    record_key=f"record-{i:08d}",observed_at=dt.datetime(2026,1,1,tzinfo=dt.timezone.utc),
                    input=(HEAD+ARTICLE).encode()))
            writer.write_table(pa.Table.from_pylist(records,schema=INPUT))

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("binary",type=Path)
    p.add_argument("commit")
    p.add_argument("--root-cli",action="store_true")
    p.add_argument("--rows",type=int,nargs="+",default=[256,2048])
    args=p.parse_args()
    binary=str(args.binary.resolve())
    reports=[]
    with tempfile.TemporaryDirectory(prefix="scrubbed-columnar-performance-") as tmp:
        root=Path(tmp)
        for count in args.rows:
            source=root/f"input-{count}.parquet"; dest=root/f"output-{count}.parquet"
            write_input(source,count)
            if args.root_cli:
                cmd=[binary,"columnar-export","--input",str(source),"--output",str(dest),
                    "--profile",ROOT,"--producer-commit",args.commit,"--approval-id","fixture-approval"]
            else:
                cmd=[binary,"run",str(source),str(dest),ROOT,args.commit,"fixture-approval"]
            # Darwin time reports maximum RSS in bytes. Measured single process
            # and wall time includes native stage, writer, verification and sync.
            start=time.monotonic()
            result=subprocess.run(["/usr/bin/time","-l",*cmd],capture_output=True,timeout=600)
            elapsed=time.monotonic()-start
            assert result.returncode==0
            match=re.search(r"(\d+)\s+maximum resident set size",result.stderr.decode())
            assert match
            parsed=json.loads(result.stdout)
            assert parsed["roots"]==count and parsed["retained"]==count
            reports.append(dict(roots=count,seconds=elapsed,rows_per_second=count/elapsed,
                max_rss_bytes=int(match[1]),input_bytes=source.stat().st_size,
                output_bytes=dest.stat().st_size,output_groups=pq.ParquetFile(dest).metadata.num_row_groups))
    print(json.dumps(reports,indent=2))

if __name__=="__main__":
    main()
