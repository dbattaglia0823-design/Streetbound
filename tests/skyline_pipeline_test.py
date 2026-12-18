"""Offline-only QA, deliberately using the production packager."""
import sys
from pathlib import Path
import unittest
from unittest.mock import patch

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"art-source/environment"))
from PIL import Image
from footprints import geometry
from package import RECIPES, validate, check_axles
from produce import target, apply, main, HERE
from inventory import inventory, gallery


class Pipeline(unittest.TestCase):
    def test_fit(self):
        for name,(kind,w,d,key,old) in RECIPES.items():
            with Image.open(target(name)) as im:
                validate(im,w,d)
                shape=geometry(im,kind,w,d)[0]
                self.assertEqual(len(shape["faces"]),6)
                a,b,c,e=shape["normalized"]
                self.assertGreater((c[0]-a[0])*(c[1]-a[1]),.70,name)

    def test_refined_props_preserve_collision(self):
        for name,corners in [("Cable Reel",[[8/411,8/411],[403/411,403/411]]),
                             ("Twin Dispenser",[[6/408,2/175],[403/408,173/175]])]:
            kind,w,d,*_=RECIPES[name]
            with Image.open(target(name)) as im:
                self.assertEqual(geometry(im,kind,w,d)[0]["normalized"][::2],corners,name)

    def test_reject_clip_flat_and_bad_aspect(self):
        im=Image.new("RGBA",(100,100))
        for rect in ((0,0,100,100),(0,2,99,99),(30,30,70,70)):
            im.paste((0,0,0,0),(0,0,100,100))
            im.paste((255,0,0,255),rect)
            with self.assertRaises(ValueError):
                validate(im,1,1)
        im.paste((255,0,0,255),(1,1,99,99))
        with self.assertRaises(ValueError):
            validate(im,2,1)

    def test_axle_registration(self):
        rig={f"wheel_{a}_{s}":[x,y,.3] for a,y in (("front",1.4),("rear",-1.4))
             for s,x in (("L",-.72),("R",.72))}
        check_axles(rig,1.8,4.6,2.8)
        for value in ([.72,1.4,.3],[-.72,-1.4,.3],[-.72,1.4,0],[float("nan"),1.4,.3]):
            with self.assertRaises(ValueError):
                check_axles(dict(rig,wheel_front_L=value),1.8,4.6,2.8)
        with self.assertRaises(ValueError):
            check_axles(dict(rig,wheel_extra=[0,0,0]),1.8,4.6,2.8)

    def test_compound(self):
        rings=[[[0,0],[1,0],[1,.2],[0,.2]],[[0,.2],[.2,.2],[.2,1],[0,1]]]
        shapes=geometry(None,"industrial_prop",2,3,rings)
        self.assertEqual(len(shapes),2)
        for invalid in ([],[rings[0][::-1]],[[[0,0],[.1,1],[1,0],[1,1]]],[[[0,0],[1,0],[1,2]]]):
            with self.assertRaises(ValueError):
                geometry(None,"building",2,3,invalid)

    def test_rollback(self):
        import tempfile
        with tempfile.TemporaryDirectory() as tmp:
            original=Path(tmp)/"original"
            addition=Path(tmp)/"addition"
            original.write_bytes(b"original")
            with patch("produce.files",return_value={original:b"changed",addition:b"new"}),patch("produce.run",side_effect=RuntimeError):
                with self.assertRaises(RuntimeError):
                    apply(None,[],False)
            self.assertEqual(original.read_bytes(),b"original")
            self.assertFalse(addition.exists())

    def test_approved_hashes_skip_blender(self):
        import hashlib,json
        state={n:dict(status="Complete",sha256=hashlib.sha256(target(n).read_bytes()).hexdigest()) for n in RECIPES}
        with patch.object(Path,"read_text",return_value=json.dumps(state)),patch("produce.engine") as engine,patch.object(sys,"argv",["produce.py","--next","2"]):
            main()
            engine.assert_not_called()
        state[next(iter(RECIPES))]["sha256"]="changed"
        with patch.object(Path,"read_text",return_value=json.dumps(state)),patch("produce.engine",side_effect=FileNotFoundError) as engine,patch.object(sys,"argv",["produce.py","--next","2"]):
            with self.assertRaises(FileNotFoundError):
                main()
            engine.assert_called_once_with("blender")

    def test_visual_catalog(self):
        from urllib.parse import unquote
        import re
        doc=ROOT/"docs/SKYLINE_CATALOG.md"
        report=gallery(inventory())
        self.assertEqual(doc.read_text(encoding="utf-8"),report)
        previews=re.findall(r'<img src="([^"]+)"',report)
        self.assertEqual(len(set(previews)),len(RECIPES))
        for url in previews+re.findall(r'\]\((\.\./[^)]+)\)',report):
            self.assertTrue((doc.parent/unquote(url)).is_file(),url)

    def test_inventory(self):
        rows=inventory()["assets"]
        self.assertEqual(len([row for row in rows if row["integration"]=="Catalog"]),len(RECIPES))
        import json
        vehicles=json.loads((HERE/"vehicles.json").read_text())
        self.assertEqual(len([row for row in rows if row["integration"]=="Candidate only"]),len(vehicles))


if __name__=="__main__":
    unittest.main()
