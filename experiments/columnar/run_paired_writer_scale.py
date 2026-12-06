#!/usr/bin/env python3
"""Alternating native buffered/streamed write timing of the same synthetic rows."""
import argparse
import json
from pathlib import Path
import statistics
import tempfile

from run_parquet_scale import invoke, hash_file


def main():
    p = argparse.ArgumentParser()
    p.add_argument("buffered", type=Path)
    p.add_argument("streamed", type=Path)
    p.add_argument("--repetitions", type=int, default=4)
    a = p.parse_args()
    assert 2 <= a.repetitions <= 10 and a.repetitions % 2 == 0
    with tempfile.TemporaryDirectory(prefix="scrubd-parquet-paired-") as temp:
        path = Path(temp) / "fixture.parquet"
        for n in (2000, 20000, 100000):
            for profile, codec in (("repeat", "zstd"), ("entropy", "zstd"), ("entropy", "uncompressed")):
                ratios, raw, hashes = [], [], set()
                for r in range(a.repetitions):
                    values = {}
                    opts = [n, 1024, profile, 1048576, codec]
                    order = (("buffered", a.buffered), ("streamed", a.streamed))
                    for name, binary in order if r % 2 == 0 else reversed(order):
                        values[name] = invoke([binary, "write", path, *opts])
                        hashes.add(hash_file(path))
                        path.unlink()
                    ratios.append(values["streamed"]["elapsed_ns"] / values["buffered"]["elapsed_ns"])
                    raw.append(values)
                assert len(hashes) == 1
                print(json.dumps(dict(rows=n, profile=profile, codec=codec, repetitions=a.repetitions,
                    sha256=next(iter(hashes)), elapsed_ratio_median=statistics.median(ratios),
                    elapsed_ratio_min=min(ratios), elapsed_ratio_max=max(ratios),
                    buffered_peak_rss_bytes=max(r["buffered"]["peak_rss_bytes"] for r in raw),
                    streamed_peak_rss_bytes=max(r["streamed"]["peak_rss_bytes"] for r in raw),
                    trials=raw)), flush=True)


if __name__ == "__main__":
    main()
