"""One-time, hash-bound repair of six previously reviewed vehicle textures.

Requires Pillow, NumPy and SciPy. Never changes catalog or gameplay data.
Default is report-only; --apply writes only the exact six source files.
"""
import argparse
import hashlib
import math
from pathlib import Path
import json
import tempfile

import numpy as np
from PIL import Image
from scipy import ndimage

ROOT=Path(__file__).resolve().parents[1]
SOURCES={
    "Alfa Romeo/33 Stradale.png": "ce9909a67458dd13ed5a915252139e747ec62145117a0072a2bbba9e84a7480f",
    "Bentley/Bacalar.png": "7f8fbab9ee59b796ca67cd92e00bb71fa920c49e3894705479febc98b22bf96e",
    "Hennessey/Venom GT.png": "de96c9b3bbabfc17dac72cb0baccc3abf34385b95f468a3bd529654132927316",
    "Honda/Civic Type R.png": "c4f6995a9c2d81d75082a619e37d2ca84954509bc2d844b45d561c30b1502903",
    "Infiniti/G35.png": "bab1f391c9534848d64e2497d9513b2a21ebb1e4ce3e42480df1d951ce2cdaf8",
    "Rolls-Royce/Spectre.png": "101feed19a97d836adb84bd37a3b73510523b3e34a65d01f63d9add82e46651a",
}
ALFA="Alfa Romeo/33 Stradale.png"
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def sampled(a):
    h,w=a.shape;stride=max(2,math.ceil(max(w,h)/280))
    y,x=np.where(a[::stride,::stride]>=51)
    if not len(x):raise ValueError("empty sampled silhouette")
    return (int(x.min()*stride),int(y.min()*stride),int(x.max()*stride+1),int(y.max()*stride+1))
def edges(a):return np.concatenate((a[0],a[-1],a[1:-1,0],a[1:-1,-1]))
def repair(name,im):
    a=np.array(im.convert("RGBA"))
    if name==ALFA:
        if np.any(a[:,:,3]!=255):raise ValueError("unexpected Alfa source alpha")
        rgb=a[:,:,:3].astype(np.int16)
        bg=(np.ptp(rgb,axis=2)<=14)&(rgb.min(axis=2)>=155)
        seed=np.zeros(bg.shape,bool);seed[0]=bg[0];seed[-1]=bg[-1];seed[:,0]=bg[:,0];seed[:,-1]=bg[:,-1]
        outside=ndimage.binary_propagation(seed,mask=bg)
        lab,_=ndimage.label(~outside)
        counts=np.bincount(lab.ravel());counts[0]=0
        fg=ndimage.binary_fill_holes(lab==counts.argmax())
        if not .69<fg.mean()<.72:raise ValueError("unexpected foreground coverage")
        out=a.copy();out[:,:,3]=fg*255
        # Preserve original RGB even in cleared regions; no color-keying inside car.
        assert np.array_equal(out[:,:,:3],a[:,:,:3])
    else:
        h,w=a.shape[:2];stride=max(2,math.ceil(max(w,h)/280))
        if not np.any(edges(a[:,:,3])>=51) or np.any(edges(a[:,:,3])>=230):
            raise ValueError("not a reviewed fringe-only source")
        margin=stride*math.ceil(max(4,max(w,h)*.025)/stride)
        if max(2,math.ceil((max(w,h)+2*margin)/280))!=stride:
            raise ValueError("padding would change runtime sampling stride")
        out=np.pad(a,((margin,margin),(margin,margin),(0,0)),constant_values=0)
        assert np.array_equal(out[margin:margin+h,margin:margin+w],a)
        assert sampled(out[:,:,3])==tuple(x+margin for x in sampled(a[:,:,3]))
    if np.any(edges(out[:,:,3])):raise ValueError("output edge not transparent")
    return Image.fromarray(out),sampled(a[:,:,3]),sampled(out[:,:,3])
def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument("--apply",action="store_true");p.add_argument("--out",type=Path,required=True);args=p.parse_args()
    assets=ROOT/"assets/Vehicles";dest=args.out.resolve()
    if dest.exists() or dest.is_relative_to(ROOT):raise ValueError("new report directory outside game required")
    for rel,expected in SOURCES.items():
        source=assets/rel
        if sha(source)!=expected:raise ValueError("source changed: "+rel)
    dest.mkdir(parents=True)
    report={}
    for i,rel in enumerate(SOURCES):
        source=assets/rel
        with Image.open(source) as im:out,old,new=repair(rel,im)
        staged=dest/(str(i+1)+".png");out.save(staged)
        report[rel]={"source_sha256":SOURCES[rel],"candidate_sha256":sha(staged),"sampled_bounds_before":old,"sampled_bounds_after":new,"size":out.size}
    (dest/"report.json").write_text(json.dumps(report,indent=2)+"\n")
    if args.apply:
        # All six candidates validated before any write. Source hashes checked again.
        for rel in SOURCES:
            if sha(assets/rel)!=SOURCES[rel]:raise ValueError("source changed during staging")
        for i,rel in enumerate(SOURCES):
            source=assets/rel;staged=dest/(str(i+1)+".png")
            with tempfile.NamedTemporaryFile(dir=source.parent,suffix=".png",delete=False) as f:
                f.write(staged.read_bytes());tmp=Path(f.name)
            tmp.replace(source)
    print("PASS: six hash-reviewed repair candidates; five exact sampled-bound translations")
if __name__=="__main__":main()
