#!/usr/bin/env python3
"""Aggregate matched released-profile native structure ablation (dev only)."""
from __future__ import annotations
import argparse, hashlib, json, subprocess
from pathlib import Path
import evaluate_document_support as evaluator
from diagnose_post_structure import FULL_OPTIONS

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('manifest',type=Path)
    p.add_argument('--expected-sha256',required=True)
    p.add_argument('--baseline',type=Path,required=True)
    p.add_argument('--candidate',type=Path,required=True)
    p.add_argument('--option',required=True,choices=['include-scoped-header-row-support','recover-source-lazy-images'])
    a=p.parse_args()
    try:
        if hashlib.sha256(a.manifest.read_bytes()).hexdigest()!=a.expected_sha256:
            raise ValueError('private manifest digest mismatch')
        evaluator.MODES={'baseline':FULL_OPTIONS,a.option:{**FULL_OPTIONS,a.option:True}}
        for row in evaluator.evaluate(a.manifest,a.baseline,a.candidate):
            print(json.dumps(row,sort_keys=True))
    except (OSError,ValueError,KeyError,TypeError,subprocess.SubprocessError):
        raise SystemExit('private native comparison failed; source details withheld') from None
