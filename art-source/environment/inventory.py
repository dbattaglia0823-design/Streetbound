"""Join real registry entries with the recipe ledger. Keep prior work separate."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import sys

from PIL import Image

HERE=Path(__file__).resolve().parent
ROOT=HERE.parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from project_asset_catalog import catalog, dimensions

STATES=("Not started","Modeling","Materials","Rendering","Integration","Validation","Complete","Requires review")
ORDER=("Buildings","Props","Traffic","Playable","Nature","Infrastructure")


def read(name):
    return json.loads(name.read_text(encoding="utf-8"))


def category(relative,entry,car):
    if car:
        return "Playable" if car["role"]=="player" else "Traffic"
    if "/Nature/" in relative:
        return "Nature"
    if "/Infrastructure/" in relative or "/Racing/" in relative or entry.get("type")=="road_prop":
        return "Infrastructure"
    if Path(relative).stem in ("GasPump","Twin Dispenser"):
        return "Props"
    if entry.get("type") in ("building","garage","gas_station","warehouse","house"):
        return "Buildings"
    return "Props" if entry else "Other"


def inventory():
    cats={item["path"]:item for item in catalog()}
    vehicles={}
    for filename,role in [("player_vehicle_catalog","player"),("player_vehicle_additions","player"),
                          ("police_vehicle_catalog","police"),("vehicle_asset_exclusions","traffic")]:
        doc=read(ROOT/("data/"+filename+".json"))
        for v in doc.get("vehicles",doc.get("assets",[])):
            vehicles[v["texture"].removeprefix("res://assets/")]=dict(v,role=v.get("role",role))
    kit=read(HERE/"kit.json")
    recipes=read(HERE/"skyline.json")
    replacements={"Map Building Assets/"+spec[4]:name for name,spec in recipes.items()}
    motors={"Vehicles/"+v[6]:v for v in read(HERE/"vehicles.json").values()}
    progress=read(HERE/"progress.json")
    rows=[]
    for path in sorted((ROOT/"assets").rglob("*")):
        if path.suffix.lower() not in {".png",".webp",".jpg",".svg",".ogg",".wav",".gdshader"}:
            continue
        rel=path.relative_to(ROOT/"assets").as_posix()
        if rel.startswith("Skyline/"):
            continue  # Approved derivatives are children of master inventory records.
        entry=cats.get(rel,{})
        car=vehicles.get(rel,{})
        name=entry.get("name",path.stem)
        group=category(rel,entry,car)
        source=None
        status="Not started"
        limit="Original asset. No verified Blender source."
        stage="Original only"
        validation="Pending"
        priority=1+ORDER.index(group) if group in ORDER else 99
        if rel in replacements:
            limit="Original retained for compatibility. Alternative: "+replacements[rel]
            stage="Original retained"
            priority=90
        if ("/Breakwater/" in rel and name in kit) or name=="Crown and Chip Casino":
            source="art-source/environment/build.py" if name in kit else "art-source/casino/build_casino.py"
            status="Requires review"
            validation="Previous phase"
            stage="Prior integration"
            limit="Prior model. Recheck before modifying."
            priority=91
        if "/Skyline/" in rel:
            key=recipes[name][3] if name in recipes else None
            module="skyline"
            if key in {"alder","hawthorn","kiln","arcade","saffron","fern","studio","lumen","union"}:
                module="streetfront"
            if key in {"container","reefer"}:
                module="freight"
            source=f"art-source/environment/{module}.py"
            check=progress.get(name,{})
            stage="Catalog"
            status="Validation"
            validation="Needs recheck"
            limit="Opt-in. No published map conversion."
            if not entry or name not in recipes:
                raise ValueError(rel)
            if check.get("sha256")==sha256(path.read_bytes()).hexdigest():
                status="Requires review" if check["status"]=="Complete" else check["status"]
                validation=check["validation"]
                priority=92 if check["status"]=="Complete" else 0
        if rel in motors:
            source="art-source/environment/motors.py"
            status="Requires review"
            validation=progress.get(motors[rel][3],{}).get("validation","Pending Blender run")
            stage="Candidate only"
            limit="Original remains active. Check trim, silhouette, rotation and axles."
            priority=0
        if not entry:
            limit="Outside placement catalog. Review suitability before conversion."
            stage="Outside catalog"
            status="Requires review"
        if status not in STATES:
            raise ValueError(status)
        if path.suffix in (".wav",".ogg",".gdshader"):
            pixels=None
            render="Shader" if path.suffix==".gdshader" else "Audio"
        else:
            if path.suffix==".svg":
                pixels=list(dimensions(path))
            else:
                with Image.open(path) as texture:
                    pixels=list(texture.size)
            render="Vehicle sprite + scenery cache" if car else "2D project sprite" if entry else "Image resource"
        row=dict(id=entry.get("id","res://assets/"+rel),name=name,category=group,
                 path=rel,bytes=path.stat().st_size,pixels=pixels,worldSize=entry.get("worldSize"),
                 type=entry.get("type"),collision=entry.get("collision"),render=render,source=source,
                 priority=priority,status=status,integration=stage,validation=validation,limitations=limit)
        if "/Skyline/" in rel:
            if check.get("sha256")==sha256(path.read_bytes()).hexdigest():
                row.update({k:check[k] for k in ("triangles","materials","height","run") if k in check})
            row.update(recipe=recipes[name][3],original="Map Building Assets/"+recipes[name][4],
                       sha256=sha256(path.read_bytes()).hexdigest())
        if rel in motors:
            row.update(recipe=motors[rel][3],candidate_sha256=progress.get(motors[rel][3],{}).get("candidate_sha256"))
        if rel in replacements:
            row.update(alternative=replacements[rel])
        if car:
            row.update(vehicleId=car.get("id"),role=car["role"],body_m=[car.get("width_m"),car.get("length_m")])
        rows.append(row)
    if len({row["id"] for row in rows})!=len(rows):
        raise ValueError("Duplicate asset ID")
    return dict(schema=2,states=STATES,assets=sorted(rows,key=lambda x:(x["priority"],x["path"])))


def gallery(data):
    """Repository-relative preview table for docs/SKYLINE_CATALOG.md."""
    from urllib.parse import quote
    lines=["# Skyline visual catalog","",
           "See the [whole-game queue](../art-source/skyline/queue.csv) for production status. These are optional palette entries awaiting replacement review.",
           "The dimensions apply to a new placement. An artwork-only swap keeps the original footprint.",
           "See the [production guide](SKYLINE.md) for the camera setup and reproduction steps.",""]
    for category in ("Buildings","Props"):
        rows=sorted((item for item in data["assets"] if item["integration"]=="Catalog"
                     and item["category"]==category),key=lambda i:i["name"])
        lines.extend([f"## {category}","","| Game view | Palette name | Size in m | Original | Review |",
                      "| --- | --- | --- | --- | --- |"])
        for row in rows:
            path="../assets/"+quote(row["path"])
            old="../assets/"+quote(row["original"])
            name=row["name"]
            size=" × ".join(f"{v:g}" for v in row["worldSize"])
            ref="../"+row["source"]
            status=row["status"]
            if row.get("run"):
                status=f'[{status}](https://github.com/dbattaglia0823-design/Streetbound/actions/runs/{row["run"]})'
            lines.append(f'| <img src="{path}" width="106" alt="{name}"> | [{name}]({ref}) | {size} | '
                         f'[{Path(row["original"]).stem}]({old}) | {status} |')
        lines.append("")
    lines.append("Vehicle studies stay outside the placement catalog pending visual and driving review.")
    return "\n".join(lines)+"\n"


if __name__=="__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("--out",type=Path,default=ROOT/".runtime/skyline-inventory.json")
    parser.add_argument("--gallery",action="store_true",help="Refresh docs/SKYLINE_CATALOG.md")
    args=parser.parse_args()
    data=inventory()
    args.out.parent.mkdir(exist_ok=True,parents=True)
    args.out.write_text(json.dumps(data,ensure_ascii=False,indent=2)+"\n",encoding="utf-8")
    if args.gallery:
        (ROOT/"docs/SKYLINE_CATALOG.md").write_text(gallery(data),encoding="utf-8")
    print(len(data["assets"]),"assets →",args.out)
