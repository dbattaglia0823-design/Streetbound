"""Validate a fresh Blender output folder and prepare catalog files."""
from pathlib import Path
import argparse
import base64
import hashlib
import json
from PIL import Image

RECIPES = json.loads(Path(__file__).with_name("skyline.json").read_text())


def emit(key, file):
    data = file.read_bytes()
    print("DIGEST", key, len(data), hashlib.sha256(data).hexdigest())
    payload = base64.b64encode(data).decode()
    for start in range(0, len(payload), 4096):
        print("SKY", key, start, payload[start:start+4096])


def validate(im, w, d):
    if im.mode != "RGBA" or max(im.size)>768 or abs(im.width/im.height*d/w-1)>.02:
        raise ValueError("Unexpected size or mode")
    alpha=im.getchannel("A")
    if alpha.getextrema()!=(0,255):
        raise ValueError("Missing transparent background or solid detail")
    x,y,r,b=alpha.point(lambda a: 255 if a>=46 else 0).getbbox()
    if min(x,y,im.width-r,im.height-b)<1 or (r-x)<.8*im.width or (b-y)<.8*im.height:
        raise ValueError("Clipped or excessive padding")
    return [x,y,r,b]


def check_axles(mounts,w,d,wb):
    """Reject swapped or asymmetric axles before making a body preview."""
    from math import isfinite
    names={f"wheel_{axle}_{side}" for axle in ("front","rear") for side in ("L","R")}
    if {name for name in mounts if name.startswith("wheel_")}!=names:
        raise ValueError("Incomplete wheel rig")
    for axle,sign in (("front",1),("rear",-1)):
        left,right=(mounts[f"wheel_{axle}_{s}"] for s in ("L","R"))
        for x,y,z in (left,right):
            if not all(map(isfinite,(x,y,z))) or abs(y-sign*wb/2)>.00001 or abs(y)+z>d/2 or not 0<z<w/2:
                raise ValueError("Axle outside body or inconsistent wheelbase")
        if not 0<right[0]<w/2 or abs(left[0]+right[0])>.00001 or left[2]!=right[2]:
            raise ValueError("Asymmetric wheel rig")


def pack(folder, names, preview=False, vehicles=False):
    specs=json.loads(Path(__file__).with_name("vehicles.json").read_text()) if vehicles else RECIPES
    for name in names or specs:
        kind,w,d,key=specs[name][:4]
        if vehicles:
            rig=folder/(key+".mounts.json")
            mounts=json.loads(rig.read_text())["mounts"]
            check_axles(mounts,w,d,specs[name][4])
            if preview:
                emit(key+"-rig",rig)
        path=folder/(name+".png")
        if path.with_suffix(".blend").stat().st_size<1024:
            raise ValueError("Missing source model")
        with Image.open(path) as im:
            bounds=validate(im,w,d)
            im.save(path.with_suffix(".webp"),quality=93,method=6)
        with Image.open(path.with_suffix(".webp")) as im:
            if validate(im,w,d)!=bounds:
                raise ValueError("Changed alpha registration")
        if not vehicles:
            path.with_suffix(".asset.json").write_text(json.dumps(dict(
                name=name,type=kind,worldSize=[w,d],collision="solid"),indent=2)+"\n")
        review=folder/(key+".review.webp")
        with Image.open(folder/(key+".review.png")) as im:
            if im.mode!="RGBA" or im.getchannel("A").getextrema()!=(0,255):
                raise ValueError("Missing model preview")
            im.save(review,quality=86,method=6)
        if preview:
            emit(key,path.with_suffix(".webp"))
            emit(key+"-review",review)


if __name__=="__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("folder",type=Path)
    parser.add_argument("names",nargs="*")
    parser.add_argument("--preview",action="store_true")
    parser.add_argument("--vehicles",action="store_true")
    args=parser.parse_args()
    pack(args.folder,args.names,args.preview,args.vehicles)
