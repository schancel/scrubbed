#!/usr/bin/env python3
"""Single, explicitly admitted final campaign on an exact frozen candidate.

No training, fitting, threshold search or experimental edits occur here.
The directory must not exist; incomplete campaigns retain their evidence.
Requires evaluation-only lxml and markdown-it-py, and existing Lexbor archive.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tarfile

from corpus_verify import verify

REFERENCE="806f4048322520c831135d17389ecf6e5aff7a8d"
HERE=Path(__file__).resolve().parent
REPO=HERE.parents[1]
OLD=HERE.parent/"html_main_content"


def digest(path):
    h=hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda:f.read(1024*1024),b""):
            h.update(chunk)
    return h.hexdigest()


def call(args,out,*,cwd=REPO):
    with out.open("x") as stdout, out.with_suffix(out.suffix+".stderr").open("x") as stderr:
        subprocess.run(list(map(str,args)),cwd=cwd,stdout=stdout,stderr=stderr,check=True,timeout=3600)


def build(name,source_tree,source,out,lexbor,*,dip=False,no_lexbor=False):
    binary=out/name
    args=["ldc2","-O2","-I"+str(source_tree/"source"),"-i","-of="+str(binary)]
    if dip:args.append("-preview=dip1000")
    args.append(str(source))
    if not no_lexbor:args.append(str(lexbor))
    call(args,out/(name+".build.log"),cwd=source_tree)
    return binary


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--real",type=Path,required=True);p.add_argument("--real-sha",required=True)
    p.add_argument("--mixed",type=Path,required=True);p.add_argument("--mixed-sha",required=True)
    p.add_argument("--frozen-commit",required=True);p.add_argument("--lexbor",type=Path,required=True)
    p.add_argument("--out",type=Path,required=True)
    p.add_argument("--acknowledge-converged",action="store_true")
    a=p.parse_args()
    if not a.acknowledge_converged:p.error("explicit frozen convergence admission required")
    head=subprocess.check_output(["git","rev-parse","HEAD"],cwd=REPO,text=True).strip()
    if head!=a.frozen_commit or subprocess.check_output(["git","status","--porcelain"],cwd=REPO,text=True).strip():
        p.error("candidate must be exact frozen commit and clean worktree")
    lexbor=a.lexbor.resolve(strict=True)
    out=a.out.resolve()
    os.umask(0o077)
    out.mkdir(mode=0o700,parents=False,exist_ok=False)
    real=a.real.resolve(strict=True); mixed=a.mixed.resolve(strict=True)
    verified=[verify(real,a.real_sha),verify(mixed,a.mixed_sha)]
    (out/"input-verification.json").write_text(json.dumps(verified,indent=2))
    # Archive this immutable reference, not a developer working copy.
    ref_tree=out/"reference";ref_tree.mkdir()
    archive=out/"reference.tar"
    with archive.open("xb") as f:
        subprocess.run(["git","archive",REFERENCE],cwd=REPO,stdout=f,check=True)
    with tarfile.open(archive) as tf:
        tf.extractall(ref_tree,filter="data")
    archive.unlink()
    bins={
       "legacy_plain":build("legacy-plain",ref_tree,ref_tree/"experiments/html_main_content/corpus_probe.d",out,lexbor),
       "legacy_markdown":build("legacy-markdown",ref_tree,ref_tree/"experiments/html_main_content/markdown_probe.d",out,lexbor),
       "legacy_mixed":build("legacy-mixed",ref_tree,HERE/"baseline_split_probe.d",out,lexbor),
       "semantic_plain":build("semantic-plain",REPO,HERE/"article_projection_probe.d",out,lexbor),
       "semantic_stage":build("semantic-stage",REPO,HERE/"stage_probe.d",out,lexbor,dip=True),
       "feature":build("feature",REPO,HERE/"feature_probe.d",out,lexbor),
       "classifier":build("classifier",REPO,HERE/"classifier_probe.d",out,lexbor,no_lexbor=True),
    }
    (out/"freeze.json").write_text(json.dumps({"head":head,"reference":REFERENCE,
        "lexbor_sha256":digest(lexbor),"binaries":{k:digest(v) for k,v in bins.items()},
        "real_sha":a.real_sha,"mixed_sha":a.mixed_sha},indent=2))
    # Derived private manifest keeps the actual sealed source/reference paths.
    news=[]
    for row in json.loads(real.read_text()):
        if row.get("page_type")=="article":
            news.append({**row,"path":str(real.parent/row["path"]),"gold":str(real.parent/row["gold"])})
    article_manifest=out/"private-known-news.json"
    article_manifest.write_text(json.dumps(news))
    py=sys.executable
    call([py,OLD/"compare_corpus.py",article_manifest,"--split","heldout",
          "--probe","legacy",bins["legacy_plain"],"--probe","semantic",bins["semantic_plain"]],out/"news-quality.jsonl")
    call([py,OLD/"paired_quality.py",article_manifest,bins["legacy_plain"],bins["semantic_plain"],
          "--split","heldout"],out/"news-paired.jsonl")
    call([py,HERE/"evaluate_general_pages.py",real,bins["legacy_markdown"],bins["semantic_stage"],
          "--partition","final","--allow-final"],out/"general-markdown.jsonl")
    call([py,HERE/"evaluate_splits.py",mixed,"--probe","legacy",bins["legacy_mixed"],
          "--probe","semantic",bins["semantic_stage"],"--visible-markdown","semantic",
          "--partition","final","--allow-final"],out/"mixed-splits.jsonl")
    for label,manifest in (("real",real),("mixed",mixed)):
        call([py,HERE/"evaluate_frozen_classifier.py",manifest,bins["feature"],bins["classifier"],
              "--partition","final","--allow-final"],out/(label+"-classifier.jsonl"))
    (out/"SUCCESS.json").write_text(json.dumps({"head":head,"reports":{
        f.name:digest(f) for f in sorted(out.glob("*.jsonl"))}},indent=2))
    print(json.dumps({"status":"complete","head":head,"reports":len(list(out.glob("*.jsonl")))}))

if __name__=="__main__":main()
