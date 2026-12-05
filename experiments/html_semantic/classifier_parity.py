#!/usr/bin/env python3
"""Verify actual native predictions against frozen offline vectors."""
import argparse,json,subprocess
import numpy as np
from statistics import median
p=argparse.ArgumentParser(); p.add_argument("vectors");p.add_argument("binary");p.add_argument("model");a=p.parse_args()
z=np.load(a.vectors)
inp="\n".join(json.dumps(row.tolist()) for row in z["features"])+"\n"
r=subprocess.run([a.binary],input=inp,capture_output=True,text=True,check=True,timeout=120)
native=[json.loads(line) for line in r.stdout.splitlines()]
if len(native)!=len(z["features"]):raise ValueError("prediction count mismatch")
scores=np.asarray([x["scores"] for x in native])
error=np.abs(scores-z["probabilities"])
if not np.allclose(scores,z["probabilities"],rtol=1e-6,atol=1e-7):
    raise ValueError(f"native parity max abs error {error.max()}")
model=json.load(open(a.model))
expected=np.argmax(z["probabilities"],axis=1)
expected[z["probabilities"].max(axis=1)<model["threshold"]]=-1
if list(expected)!=[row["primary"] for row in native]:
    raise ValueError("native primary decision mismatch")
supported=[int(model["presence"][label]["status"]=="trained") for label in model["presence_labels"]]
if any(row["presenceKnown"]!=supported for row in native):
    raise ValueError("native presence support mask mismatch")
times=sorted(x["elapsed_ns"] for x in native)
print(json.dumps({"rows":len(native),"max_abs_error":float(error.max()),"p50_ns":median(times),"p95_ns":times[int(.95*(len(times)-1))]}))
