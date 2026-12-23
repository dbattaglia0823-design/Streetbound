"""Stage, review and apply reproducible Skyline recipe batches."""
import argparse
from hashlib import md5, sha256
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time

from PIL import Image
from package import RECIPES, pack, validate
from footprints import geometry
from review import comparison

HERE=Path(__file__).resolve().parent
ROOT=HERE.parents[1]
ART=ROOT/"assets/Map Building Assets"


def target(name):
    kind=RECIPES[name][0]
    category="Industrial Cargo" if kind=="industrial_prop" else "Buildings"
    return ART/category/"Skyline"/(name+".webp")


def engine(name):
    candidates=[os.getenv(name.upper()),shutil.which(name)]
    if name=="blender":
        candidates+=["/Applications/Blender.app/Contents/MacOS/Blender"]
        candidates+=sorted(Path(os.getenv("PROGRAMFILES","C:/Program Files")).glob("Blender Foundation/Blender */blender.exe"),reverse=True)
    else:
        candidates+=["/Applications/Godot.app/Contents/MacOS/Godot"]
    for candidate in candidates:
        if candidate and Path(candidate).is_file():
            exe=Path(candidate).resolve()
            version=subprocess.check_output([exe,"--version"],text=True).splitlines()[0]
            if not re.match(r"Blender 4\." if name=="blender" else r"4\.6\.3\b",version):
                raise ValueError(f"Unsupported {name} version {version}")
            print(name,version)
            return str(exe)
    raise FileNotFoundError(f"Set {name.upper()} to the executable path")


def files(stage,names):
    # Preflight the whole batch before the first write.
    template=(ART/"Buildings/Breakwater/Quay House.webp.import").read_text()
    outputs={}
    for name in names:
        kind,w,d,key,old=RECIPES[name]
        sprite=stage/(name+".webp")
        path=target(name)
        if not (ART/old).is_file() or path.resolve().parent.parent.parent!=ART.resolve():
            raise ValueError(old)
        with Image.open(sprite) as im:
            validate(im,w,d)
            override=stage/(key+".override.json")
            shapes=geometry(im,kind,w,d,json.loads(override.read_text()) if override.exists() else None)
            (stage/(key+".collision.json")).write_text(json.dumps(shapes,indent=2))
        outputs[path]=sprite.read_bytes()
        meta=dict(name=name,type=kind,worldSize=[w,d],collision="solid")
        outputs[path.with_suffix(".asset.json")]=(json.dumps(meta,indent=2)+"\n").encode()
        settings=Path(str(path)+".import")
        if not settings.exists():
            relative=path.relative_to(ART).as_posix()
            digest=md5(("res://assets/Map Building Assets/"+relative).encode()).hexdigest()
            data=template.replace("Buildings/Breakwater/Quay House.webp",relative)
            data=data.replace("Quay House.webp-",path.name+"-").replace("0ab23daa6aaa9a58079f9fbe9eaa2b23",digest)
            data=data.replace("b0ab23daa6aa","b"+digest[:11])
            if path.name+"-"+digest not in data:
                raise ValueError("Check updated import template")
            outputs[settings]=data.encode()
    return outputs


def apply(stage,names,verify=True,preview=False):
    outputs=files(stage,names)
    gd=engine("godot") if verify else None
    backups={p:p.read_bytes() if p.exists() else None for p in outputs}
    try:
        for p,data in outputs.items():
            p.parent.mkdir(exist_ok=True,parents=True)
            p.write_bytes(data)
        run([sys.executable,"tests/skyline_test.py","--stage"])
        run([sys.executable,"tests/map_asset_catalog_test.py"])
        if verify:
            run([gd,"--headless","--path",".","--import","--quit"])
            for label in ("before","after"):
                if preview:
                    print("SKYSCENE",label,flush=True)
                run([gd,"--audio-driver","Dummy","--path",".","--fixed-fps","30",
                     "--script","res://tests/environment_capture.gd","--","--skyline","--"+label]+(["--skyline-preview"] if label=="after" else ["--skyline-original"])+(["--preview"] if preview else []))
                for view in ("square","yard","street","freight","rain","street_dusk"):
                    shutil.copy(ROOT/(".runtime/breakwater_"+view+".png"),stage/(label+"-"+view+".png"))
    except BaseException:
        for p,data in backups.items():
            if data is None:
                p.unlink(missing_ok=True)
            else:
                p.write_bytes(data)
        raise


def run(args):
    start=time.monotonic()
    result=subprocess.run(args,cwd=ROOT,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
    print("Finished",Path(args[0]).name,round(time.monotonic()-start,2),"seconds")
    if result.returncode:
        print(result.stdout[-3000:])
    for line in result.stdout.splitlines():
        if line.startswith(("MODEL ","VIEW ","SKYLOAD ","SKYMEM ","BREAKWATER ","SKYLINE YARD ","SKYLINE STREET ","SKYLINE FREIGHT ")):
            print(line)
    result.check_returncode()
    if "--skyline" in args and not all(marker in result.stdout for marker in
            ("BREAKWATER COLLISION PASS","SKYLINE YARD PASS","SKYLINE STREET PASS 9","SKYLINE FREIGHT PASS 2","BREAKWATER PASS")):
        raise ValueError("Missing capture or physics confirmation")
    errors=re.findall(r"^(?:SCRIPT ERROR:|SHADER ERROR:|ERROR:|FAIL ).*$",result.stdout,re.M)
    if errors:
        print("\n".join(errors[:20]))
        raise ValueError("Engine diagnostics in "+str(args))


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--vehicles",action="store_true",help="Stage separate car bodies and rigs only")
    parser.add_argument("--preview",action="store_true",help="Emit checksummed review payloads for remote builds")
    parser.add_argument("--apply",action="store_true",help="Install in a disposable checkout and verify with Godot")
    parser.add_argument("--next",type=int,metavar="N",help="Limit to N pending recipes in priority order")
    parser.add_argument("names",nargs="*")
    args=parser.parse_args()
    if args.vehicles and (args.apply or args.next is not None):
        parser.error("Vehicle bodies require a separate registration review")
    specs=json.loads((HERE/"vehicles.json").read_text()) if args.vehicles else RECIPES
    names=args.names or list(specs)
    if set(names)-specs.keys():
        parser.error("unknown recipe")
    if args.next is not None:
        if args.next<=0:
            parser.error("positive batch size required")
        ledger=json.loads((HERE/"progress.json").read_text())
        names=[n for n in names if not target(n).exists() or
               ledger.get(n,{}).get("status")!="Complete" or
               ledger[n].get("sha256")!=sha256(target(n).read_bytes()).hexdigest()][:args.next]
        if not names:
            print("No pending registered recipe. Select the next unmodeled entry in the inventory.")
            return
    blender=engine("blender")
    stage=Path(tempfile.mkdtemp(prefix="streetbound-skyline-"))
    print("Stage:",stage,flush=True)
    run([blender,"-b","--factory-startup","-noaudio","-t","4","--python-exit-code","1",
         "--python",str(HERE/"build.py"),"--",str(stage),"vehicles" if args.vehicles else "skyline",*names])
    pack(stage,names,preview=args.preview,vehicles=args.vehicles)
    if args.vehicles:
        print(comparison(ROOT,stage,specs,names,vehicles=True))
        return
    if args.apply:
        apply(stage,names,preview=args.preview)
    else:
        files(stage,names)
    print(comparison(ROOT,stage,specs,names))
    run([sys.executable,str(HERE/"inventory.py"),"--out",str(stage/"inventory.json")])
    if args.apply:
        # Keep a run receipt outside Git. A render or import cannot confer visual approval.
        receipt={n:dict(status="Validation",sha256=sha256(target(n).read_bytes()).hexdigest(),
                        validation="Godot paired capture and catalog checks passed") for n in names}
        (stage/"receipt.json").write_text(json.dumps(receipt,indent=2)+"\n")


if __name__=="__main__":
    main()
