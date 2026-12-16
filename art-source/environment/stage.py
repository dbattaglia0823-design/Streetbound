"""Inspect staged RGBA renders and package individual Map Builder sprites."""
from pathlib import Path
from PIL import Image
import argparse
import base64
import json
import hashlib

kit=json.loads(Path(__file__).with_name("kit.json").read_text())
parser=argparse.ArgumentParser()
parser.add_argument("stage",type=Path)
parser.add_argument("--preview",action="store_true")
args=parser.parse_args()
images=sorted(args.stage.glob("*.png"))
if not images:
    raise ValueError("No Blender results to inspect")
for path in images:
    name=path.stem
    kind,w,d,key=kit[name]
    with Image.open(path) as im:
        assert im.mode=="RGBA" and abs(im.width/im.height*d/w-1)<.025
        alpha=im.getchannel("A")
        assert alpha.getextrema()==(0,255) and alpha.getbbox()
        assert max(im.size)<=1024
        sprite=path.with_suffix(".webp")
        im.save(sprite,quality=91,method=6)
    meta=dict(name=name,type=kind,worldSize=[w,d],collision="none" if key in ("tree","bush") else "solid")
    path.with_suffix(".asset.json").write_text(json.dumps(meta,indent=2)+"\n")
    data=sprite.read_bytes()
    print("SPRITE",name,im.size,len(data),hashlib.sha256(data).hexdigest())
    if args.preview:
        # Lossless transport of the exact review candidate, with no re-encoding.
        payload=base64.b64encode(data).decode()
        for start in range(0,len(payload),4096):
            print("WEBP",key,payload[start:start+4096])
