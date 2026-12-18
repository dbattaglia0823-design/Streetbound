"""Bake paired disposable scenes and check registry and saved-map contracts."""
import copy
import json
import math
from pathlib import Path
import sys
import unittest

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from project_asset_catalog import asset_id, catalog, resolve_asset
from build_custom_test_world import make_archive
from publish_custom_world import _production_checks

RECIPES=json.loads((ROOT/"art-source/environment/skyline.json").read_text())
BASE="Map Building Assets/"
STAGE=ROOT/".runtime"


def scene(which):
    doc=json.loads((ROOT/"tests/fixtures/breakwater.world.json").read_text())
    doc["props"]=[p for p in doc["props"] if p["type"] in ("oak","pine","parking")]
    entries={item["name"]:item for item in catalog() if "/Skyline/" in item["path"]}
    positions=[(478,421),(525,377),(523,421)]
    for i,(name,(kind,w,d,key,legacy)) in enumerate(RECIPES.items()):
        if i<3:
            x,y=positions[i]
        else:
            x,y=467+(i-3)%3*5,378+(i-3)//3*3.2
        path=BASE+legacy if which=="before" else entries[name]["path"]
        source=resolve_asset(path,asset_id(path))
        doc["props"].append(dict(id=f"prop-sky-{i}",name=name,type=source["type"],
            x=x,y=y,rotation=0 if i<3 else (i%3-1)*10,scale=1,
            assetId=source["id"],assetPath=path,assetSize=[w,d],assetCollision=source["collision"]))
    return doc


class Skyline(unittest.TestCase):
    def test_catalog_and_swap(self):
        doc=scene("after")
        old=scene("before")
        self.assertEqual(len(RECIPES),len({v[3] for v in RECIPES.values()}))
        items=doc["props"][-len(RECIPES):]
        for current,prior,spec in zip(items,old["props"][-len(items):],RECIPES.values()):
            kind,w,d,key,legacy=spec
            entry=resolve_asset(current["assetPath"],current["assetId"])
            self.assertEqual((entry["type"],entry["worldSize"],entry["collision"]),(kind,[w,d],"solid"))
            self.assertLessEqual(max(entry["width"],entry["height"]),768)
            self.assertLess(abs(entry["width"]/entry["height"]*d/w-1),.02)
            if prior["type"]==kind:
                prior["facadePath"]=entry["path"]
        old["props"]=old["props"][-len(items):]
        for i,p in enumerate(old["props"]):
            p.update(scale=1.25,scaleX=1.2,scaleY=.8,rotation=37,drawOrder=4)
        old["props"].append(dict(old["props"][0],id="prop-duplicate",x=380,y=502))
        original=copy.deepcopy(old)
        for p in original["props"]:
            p.pop("facadePath",None)
        snapshot=copy.deepcopy(old)
        result=make_archive(json.loads(json.dumps(old)))
        dependencies=_production_checks(old,result,ROOT)
        plain=make_archive(original)
        for p,q in zip(result["props"],plain["props"]):
            copy_prop=p.copy()
            facade=copy_prop.pop("facade_path",None)
            if facade:
                self.assertIn("res://assets/"+facade,dependencies)
            self.assertEqual(copy_prop,q)
            self.assertAlmostEqual(p["angle"],math.radians(37))
        self.assertEqual(old,snapshot)
        self.assertEqual(len(result["props"]),len(items)+1)
        old["props"][0]["facadePath"]=items[3]["assetPath"]
        with self.assertRaises(ValueError):
            make_archive(old)

    def test_archive(self):
        for label in ("before","after"):
            doc=scene(label)
            built=make_archive(doc)
            self.assertEqual(len(built["props"]),len(doc["props"]))
            self.assertEqual(sum(p["solid"] for p in built["props"] if p["authoring_id"].startswith("prop-sky-")),len(RECIPES))
            if "--stage" in sys.argv:
                STAGE.mkdir(exist_ok=True)
                (STAGE/("skyline-"+label+".json")).write_text(json.dumps(built))


if __name__=="__main__":
    unittest.main(argv=[sys.argv[0]])
