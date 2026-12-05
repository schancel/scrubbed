#!/usr/bin/env python3
"""Aggregate-only native parse reuse experiment on a development manifest."""
import argparse
import collections
import hashlib
import json
import pathlib
import subprocess

def select(manifest):
    rows = json.loads(manifest.read_text())
    if not isinstance(rows, list) or any(row["partition"] != "dev" for row in rows):
        raise ValueError("development-only manifest required")
    buckets = (24, 24, 12)
    samples = [[], [], []]
    seen_domains = set()
    seen_hashes = set()
    for row in sorted(rows, key=lambda r: r["sha256"]):
        path = pathlib.Path(row["path"])
        if not path.is_absolute():
            path = manifest.parent / path
        if not path.is_file():
            continue
        size = path.stat().st_size
        # The native raw-limit guard belongs in the evidence too.
        bucket = 0 if size < 65_536 else 1 if size <= 1_048_576 else 2
        key = row["registrable_domain"], bucket
        digest = row["sha256"]
        if len(samples[bucket]) >= buckets[bucket] or key in seen_domains or digest in seen_hashes:
            continue
        if hashlib.sha256(path.read_bytes()).hexdigest() != digest:
            raise ValueError("private source identity mismatch")
        samples[bucket].append((path, digest))
        seen_domains.add(key)
        seen_hashes.add(digest)
        if all(len(sample) == cap for sample, cap in zip(samples, buckets)):
            break
    if not all(samples):
        raise ValueError("required size buckets missing")
    return samples

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("manifest", type=pathlib.Path)
    parser.add_argument("probe", type=pathlib.Path)
    parser.add_argument("--repeat", type=int, default=6)
    args = parser.parse_args()
    try:
        samples = select(args.manifest)
        paths = [str(path) for bucket in samples for path, _ in bucket]
        content_set = hashlib.sha256("".join(d for bucket in samples for _, d in bucket).encode()).hexdigest()
        result = subprocess.run([str(args.probe.resolve()), str(args.repeat), *paths],
            capture_output=True, text=True, check=True, timeout=600)
        data = json.loads(result.stdout)
        data.update(input_digest=content_set,
                    manifest_sha256=hashlib.sha256(args.manifest.read_bytes()).hexdigest(),
                    probe_sha256=hashlib.sha256(args.probe.read_bytes()).hexdigest(),
                    size_strata=[len(bucket) for bucket in samples])
        print(json.dumps(data, sort_keys=True))
    except (OSError, ValueError, KeyError, subprocess.SubprocessError):
        raise SystemExit("private development benchmark failed; details withheld")

if __name__ == "__main__":
    main()
