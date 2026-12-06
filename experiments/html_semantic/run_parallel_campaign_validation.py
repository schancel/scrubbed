#!/usr/bin/env python3
"""Blinded private validation replay of exact parallel runtime plans.

This runner only admits the fixed fresh validation captures and their
source-only metadata identity supplemental labels. Final seals/partitions are
rejected; use the separate coordinator-owned one-shot final gate.
"""
import argparse,hashlib,importlib.util,json,os,subprocess
from pathlib import Path
from run_parallel_final import (REPO,validate_plan,build,summarize_cohorts,
    authored_smoke,evaluate,verify_case_bytes)
from run_followup_final import read_sealed_manifest,sha,pin

VALIDATION={
 'forums-validation':('mixed','a3f42c864b55142d63195a7890c366a64ef8fe5740c639b591277ebabbf2f93e'),
 # Identity supplements repeat no bytes within this plan: the source-only
 # publisher/language fields extend exactly the same independent captures.
 'structure-validation-identity':('editorial','ca675bfef68b8f4d4c4727cc5472a60672c682a93c3e5d200e7926a6b65ed4fe'),
 'multilingual-validation-identity':('editorial','696784efb69bf8b3384ee093997e94504cbe9febfda9f3b7855d6099ff93fd0b'),
 'persian-validation':('editorial','e1eaab0d60f9fc89591060fcc27b3f506eafd6be07db0bff9b46f9b57b03f1c3')
}

def cohorts(root):
    result={};seen=set();families={}
    for name,(kind,digest) in VALIDATION.items():
        p=root/name/'manifest.json';cases=read_sealed_manifest(p,digest)
        if not cases or any(c.get('partition')!='validation' for c in cases):raise ValueError('nonvalidation input')
        for c in cases:
            if kind=='mixed' and c.get('discussion_scope')!='complete-visible-capture':raise ValueError('incomplete gold')
            if c['sha256'] in seen:raise ValueError('duplicate source')
            seen.add(c['sha256'])
            family=c.get('publisher_family') or c['registrable_domain']
            if family in families and families[family]!=name:raise ValueError('cross-family validation duplicate')
            families[family]=name
            verify_case_bytes(c,p.parent,kind=='mixed')
        result[name]=dict(kind=kind,digest=digest,root=p.parent,cases=cases)
    return result

def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--private-root',type=Path,required=True)
    p.add_argument('--plan',type=Path,required=True);p.add_argument('--plan-sha',required=True)
    p.add_argument('--lexbor',type=Path,required=True);p.add_argument('--out',type=Path,required=True)
    a=p.parse_args();os.umask(0o077);plan_raw=a.plan.read_bytes()
    if hashlib.sha256(plan_raw).hexdigest()!=a.plan_sha:raise ValueError('unsealed validation plan')
    plan=json.loads(plan_raw);modes=validate_plan(plan)
    cs=cohorts(a.private_root.resolve(strict=True));summary=summarize_cohorts(cs)
    out=a.out.resolve();lex=a.lexbor.resolve(strict=True)
    if out.is_relative_to(REPO):raise ValueError('private output outside checkout required')
    out.mkdir(mode=0o700,parents=False,exist_ok=False)
    bins={label:build(label,v,out,lex) for label,v in modes.items()}
    evaluator=out/'structural_alignment.py'
    with evaluator.open('xb') as f:subprocess.run(['git','-C',str(REPO),'show',plan['structure_evaluator_commit']+':experiments/html_main_content/evaluate_structural_alignment.py'],stdout=f,check=True)
    spec=importlib.util.spec_from_file_location('frozen_structural_alignment',evaluator)
    mod=importlib.util.module_from_spec(spec);spec.loader.exec_module(mod)
    if not callable(getattr(mod,'metrics',None)) or not callable(getattr(mod,'paired_intervals',None)):raise ValueError('structural evaluator interface')
    smoke=authored_smoke(modes,bins,mod,out)
    cs=cohorts(a.private_root.resolve(strict=True))
    if summarize_cohorts(cs)!=summary:raise ValueError('validation seal changed')
    evidence=dict(plan_sha=a.plan_sha,modes=modes,cohorts=summary,probe_sha={k:sha(v) for k,v in bins.items()},
                  evaluator_commit=pin('HEAD'),structural_sha=sha(evaluator),authored_smoke=smoke)
    (out/'freeze.json').write_text(json.dumps(evidence,indent=2))
    report=out/'aggregate.jsonl'
    with report.open('x') as f:
        for r in evaluate(cs,modes,bins,mod):f.write(json.dumps(r,sort_keys=True)+'\n')
    print(json.dumps(dict(status='complete',cohorts=summary,aggregate_sha=sha(report)),sort_keys=True))
if __name__=='__main__':
    try:main()
    except (OSError,ValueError,RuntimeError,subprocess.SubprocessError,KeyError,TypeError):
        raise SystemExit('private validation campaign failed; no record-level diagnostics emitted') from None
