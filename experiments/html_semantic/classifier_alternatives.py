#!/usr/bin/env python3
"""Development-only comparison of alternative bounded page classifiers."""
import argparse, json
from pathlib import Path
import numpy as np
from sklearn.ensemble import RandomForestClassifier, HistGradientBoostingClassifier
from sklearn.neural_network import MLPClassifier
from sklearn.model_selection import StratifiedGroupKFold
from sklearn.preprocessing import StandardScaler
from sklearn.pipeline import make_pipeline
from sklearn.utils.class_weight import compute_sample_weight
from classifier_train import SEED, PRIMARY, aligned, dataset, load_features, manifest, metrics, threshold_for
def main():
    p=argparse.ArgumentParser()
    p.add_argument("--dev",type=Path,required=True);p.add_argument("--probe",required=True)
    a=p.parse_args()
    rows=load_features(a.dev,manifest(a.dev,"dev"),a.probe)
    _,x,y,g=dataset(rows)
    folds=list(StratifiedGroupKFold(n_splits=3,shuffle=True,random_state=SEED).split(x,y,g))
    candidates={
        "mlp8":lambda:make_pipeline(StandardScaler(),MLPClassifier(hidden_layer_sizes=(8,),random_state=SEED,max_iter=400,alpha=.05)),
        "mlp16":lambda:make_pipeline(StandardScaler(),MLPClassifier(hidden_layer_sizes=(16,),random_state=SEED,max_iter=400,alpha=.05)),
        "forest32d8":lambda:RandomForestClassifier(n_estimators=32,max_depth=8,min_samples_leaf=4,random_state=SEED,class_weight="balanced",n_jobs=1),
        "histboost":lambda:HistGradientBoostingClassifier(max_iter=32,max_leaf_nodes=8,min_samples_leaf=15,random_state=SEED,class_weight="balanced",early_stopping=False)
    }
    report={}
    for name,make in candidates.items():
        oof=np.zeros((len(y),len(PRIMARY)))
        for train,test in folds:
            model=make()
            if name.startswith("mlp"):
                model.fit(x[train],y[train],mlpclassifier__sample_weight=compute_sample_weight("balanced",y[train]))
            else:model.fit(x[train],y[train])
            oof[test]=aligned(model,x[test],len(PRIMARY))
        report[name]={"raw":metrics(y,oof,0),"selective":metrics(y,oof,threshold_for(y,oof))}
    print(json.dumps(report,indent=2))
if __name__=="__main__":main()
