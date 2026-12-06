#!/usr/bin/env python3
"""Source-sealed post-release ownership generalization; private, one-shot final admission."""
from __future__ import annotations

import argparse
import hashlib
import fcntl
import json
import os
import subprocess
from pathlib import Path

import run_architecture_final as old
from evaluate_generalization_editorial import article_metrics
from post_release_smoke import verify_activation_positive
from generalization_uncertainty import evidence_uncertainty, RATES
from evaluate_post_release_evidence import evidence_metrics, structure_metrics
from run_generalization_final import FULL as PRIOR_FULL, DEPENDENCIES as PRIOR_FLAGS
from run_parallel_final import summarize_cohorts, verified_cohorts
from run_followup_final import git, pin, sha, verify_case_bytes

PRIOR = '6ee56064ec72394d6288608ffb031edc62208dee'
FULL = {**PRIOR_FULL, **dict.fromkeys(PRIOR_FLAGS, True)}
DEPENDENCIES = {
    'corroborate-alternate-markup': ('include-alternates',),
    'generalize-ui-controls': ('include-alternates',),
    'generalize-conventional-discussion': ('generalize-discussion',),
    'reconcile-owned-metadata': ('reconcile-source-evidence',),
    'include-scoped-header-row-support': ('include-document-support',),
    'recover-equivalent-editorial-ties': ('owned-editorial',),
    'recover-complete-native-list': ('owned-editorial',),
    'recover-source-lazy-images': ('owned-editorial', 'include-region-evidence'),
}
SEALS = old.HERE / 'post-release-corpus-seals.json'


def validate_plan(plan):
    if set(plan) != {'candidate_commit', 'enabled_flags', 'preserve_join_controls'}:
        raise ValueError('exact reviewed plan fields required')
    candidate = plan['candidate_commit']
    if len(candidate) != 40 or pin(candidate) != candidate:
        raise ValueError('exact candidate required')
    git(['merge-base', '--is-ancestor', PRIOR, candidate])
    flags = plan['enabled_flags']
    if (not isinstance(flags, list) or len(set(flags)) != len(flags)
            or not set(flags) <= DEPENDENCIES.keys()
            or any(not set(DEPENDENCIES[f]) <= (set(flags) | FULL.keys()) for f in flags)):
        raise ValueError('unsupported activation set')
    joins = plan['preserve_join_controls']
    if not isinstance(joins, bool):
        raise ValueError('explicit matched renderer profile required')
    full = {**FULL, **({'preserve-join-controls': True} if joins else {})}

    def mode(commit, options):
        return dict(commit=commit, route='ownership', options=options)

    modes = {
        'legacy': dict(commit=old.BASE, route='legacy', options={}),
        'prior': mode(PRIOR, full),
        'candidate-old-options': mode(candidate, full),
    }
    for flag in sorted(flags):
        modes['only-' + flag] = mode(candidate, {**full, **dict.fromkeys((*DEPENDENCIES[flag], flag), True)})
    modes['combined'] = mode(candidate, {**full, **dict.fromkeys(flags, True)})
    return modes


def load_partition(config, partition):
    seals = json.loads(SEALS.read_bytes())[partition]
    expected = {name: (v['kind'], v['sha256']) for name, v in seals.items()}
    if partition == 'final':
        return verified_cohorts(config, expected)
    items = json.loads(config.read_bytes())
    if not isinstance(items, list) or len(items) != len(expected):
        raise ValueError('wrong validation cohort count')
    result = {}
    seen = set()
    families = {}
    for item in items:
        name = item['name']
        kind, digest = expected[name]
        path = Path(item['manifest']).resolve(strict=True)
        raw = path.read_bytes()
        if (name in result or item['kind'] != kind or item['manifest_sha256'] != digest or hashlib.sha256(raw).hexdigest() != digest):
            raise ValueError('validation seal mismatch')
        cases = json.loads(raw)
        if not cases:
            raise ValueError('empty validation cohort')
        for c in cases:
            if c['partition'] != partition or (kind == 'mixed' and c.get('discussion_scope') != 'complete-visible-capture'):
                raise ValueError('invalid validation partition or scope')
            verify_case_bytes(c, path.parent, kind == 'mixed')
            f = c['publisher_family']
            if c['sha256'] in seen or (f in families and families[f] != name):
                raise ValueError('cross-cohort duplicate or publisher family')
            seen.add(c['sha256'])
            families[f] = name
        result[name] = dict(root=path.parent, kind=kind, digest=digest, cases=cases)
    return result


def admit_once(frozen, cohorts, root):
    # Private exact source hashes allow detection of overlap even when a cohort
    # is reordered, relabelled, removed, or expanded. Serialize check+admit
    # under a permanent lock (the markers themselves are still exclusive).
    ids = sorted(c['sha256'] for cohort in cohorts.values() for c in cohort['cases'])
    if not ids or len(ids) != len(set(ids)):
        raise ValueError('invalid final capture identity set')
    identity = hashlib.sha256(('\n'.join(ids)).encode()).hexdigest()
    root.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (root / 'admission.lock').open('a+b') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        for previous in root.glob('*.json'):
            marker = json.loads(previous.read_bytes())
            old = marker.get('source_capture_hashes')
            # Old marker formats remain immutable; lack of exact private
            # identity inventory must fail closed instead of permitting retry.
            if not isinstance(old, list) or not old:
                raise ValueError('existing final marker lacks overlap inventory')
            if set(ids) & set(old):
                raise FileExistsError('overlapping final capture already admitted')
        with (root / (identity + '.json')).open('x') as marker:
            json.dump({**frozen, 'source_capture_identity': identity, 'source_capture_hashes': ids}, marker, indent=2)
            marker.flush()
            os.fsync(marker.fileno())


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--cohorts', type=Path, required=True)
    p.add_argument('--plan', type=Path, required=True)
    p.add_argument('--plan-sha', required=True)
    p.add_argument('--lexbor', type=Path, required=True)
    p.add_argument('--out', type=Path, required=True)
    p.add_argument('--partition', choices=['dev', 'validation', 'final'], required=True)
    p.add_argument('--acknowledge-converged', action='store_true')
    a = p.parse_args()
    os.umask(0o077)
    raw = a.plan.read_bytes()
    if hashlib.sha256(raw).hexdigest() != a.plan_sha or git(['status', '--porcelain']):
        raise ValueError('sealed clean evaluator required')
    evaluator_commit = pin('HEAD')
    if a.partition == 'final' and not a.acknowledge_converged:
        raise ValueError('explicit exact final freeze required')
    modes = validate_plan(json.loads(raw))
    cohorts = load_partition(a.cohorts, a.partition)
    summary = summarize_cohorts(cohorts)
    out, lexbor = a.out.resolve(), a.lexbor.resolve(strict=True)
    if out.is_relative_to(old.REPO):
        raise ValueError('private output outside checkout required')
    out.mkdir(mode=0o700, parents=False, exist_ok=False)
    built, binaries = {}, {}
    for label, mode in modes.items():
        commit = mode['commit']
        if commit not in built:
            built[commit] = old.build(label, mode, out, lexbor)
        binaries[label] = built[commit]
    old.article_metrics = article_metrics
    old.evidence_metrics = evidence_metrics
    old.structure_metrics = structure_metrics
    RATES['structure'] += (('meaningful_lazy_images_exact', 'meaningful_lazy_images_reference'),)
    RATES['ownership-evidence'] += (('lazy_source_exact', 'lazy_source_reference'),)
    smoke = old.authored_smoke(modes, binaries, out)
    activation = verify_activation_positive(modes, binaries, out)
    current = load_partition(a.cohorts, a.partition)
    if summary != summarize_cohorts(current) or pin('HEAD') != evaluator_commit or git(['status', '--porcelain']):
        raise ValueError('sealed inputs changed after build')
    frozen = dict(input_seals=sorted(v['digest'] for v in current.values()), cohorts=summary,
                  corpus_registry_sha=sha(SEALS), plan_sha=a.plan_sha, modes=modes, lexbor_sha=sha(lexbor),
                  binaries={k: sha(v) for k, v in binaries.items()}, evaluation_commit=evaluator_commit,
                  projection_evaluator_commit=old.PROJECTION_EVALUATOR, smoke_rows=smoke, activation_smoke=activation)
    (out / 'freeze.json').write_text(json.dumps(frozen, indent=2))
    if a.partition == 'final':
        admit_once(frozen, current, Path.home() / 'Library/Caches/scrubd-post-private/final-run-admissions')
    rows = list(old.evaluate(current, modes, binaries))
    with (out / 'aggregate.jsonl').open('x') as f:
        for row in (*rows, *evidence_uncertainty(rows)):
            f.write(json.dumps(row, sort_keys=True) + '\n')
    digest = sha(out / 'aggregate.jsonl')
    (out / 'SUCCESS.json').write_text(json.dumps(dict(frozen=frozen, aggregate_sha=digest), indent=2))
    print(json.dumps(dict(status='complete', partition=a.partition, aggregate_sha=digest, cohorts=summary), sort_keys=True))


if __name__ == '__main__':
    try:
        main()
    except (ValueError, RuntimeError, OSError, subprocess.SubprocessError, KeyError, TypeError):
        raise SystemExit('private generalization campaign failed; no source diagnostics emitted') from None
