"""Generate a review-only asset package from a local, trusted Game-Dev-Toolkit checkout."""
import argparse
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import shutil

ROOT=Path(__file__).resolve().parents[1]

def prepare(toolkit, out, blender):
    toolkit=Path(toolkit).resolve(strict=True)
    out=Path(out).resolve()
    if out.exists():raise ValueError("pilot output exists; use a new folder or explicitly remove the old generated package")
    out.parent.mkdir(parents=True,exist_ok=True)
    studio=toolkit/"tools/asset-production"
    vehicle=toolkit/"tools/vehicle-asset-studio/studio.py"
    def call(script,*args):
        subprocess.run([sys.executable,str(script),*map(str,args)],check=True,cwd=toolkit)
    with tempfile.TemporaryDirectory(prefix=".pilot-",dir=out.parent) as tmp:
        stage=Path(tmp)/"generated";stage.mkdir()
        call(studio/"material_studio.py","generate","--material","asphalt","--material","wet_asphalt","--material","concrete","--size",256,"--seed",42,"--out",stage/"materials")
        call(studio/"scenery_studio.py","--type","convenience_store","--type","bank","--type","warehouse","--type","tree","--pixels-per-meter",20,"--seed",42,"--out",stage/"scenery")
        call(studio/"vfx_studio.py","--effect","tire_smoke","--effect","sparks","--effect","nitrous","--effect","rain_spray","--size",128,"--frames",16,"--out",stage/"effects")
        if blender:
            call(vehicle,"--blender",blender,"demo","--out",stage/"calibration")
        for folder in stage.iterdir():
            call(studio/"asset_audit.py",folder,"--out",Path(tmp)/("audit-"+folder.name))
        revision=subprocess.check_output(["git","-C",str(toolkit),"rev-parse","HEAD"],text=True).strip()
        (stage/"pilot.json").write_text(json.dumps({"toolkit_revision":revision,"calibration":bool(blender),"status":"review only"},indent=2)+"\n")
        if out.exists():raise ValueError("output appeared while generating")
        stage.rename(out)
    print(out)

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--toolkit",type=Path,required=True)
    p.add_argument("--out",type=Path,default=ROOT/".runtime/asset-pilot")
    p.add_argument("--blender",help="optional Blender executable for original calibration car")
    a=p.parse_args()
    try:prepare(a.toolkit,a.out,a.blender)
    except (ValueError,OSError,subprocess.SubprocessError) as exc:p.exit(1,f"{exc}\n")

if __name__=="__main__":main()
