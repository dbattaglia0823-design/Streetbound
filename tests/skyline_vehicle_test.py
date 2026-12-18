"""Lock source dimensions and identities before opening Blender."""
from pathlib import Path
import json
import unittest

ROOT=Path(__file__).resolve().parents[1]


class Models(unittest.TestCase):
    def test_vehicle_references(self):
        recipes=json.loads((ROOT/"art-source/environment/vehicles.json").read_text())
        cars={}
        for file in ("player_vehicle_catalog","player_vehicle_additions"):
            for v in json.loads((ROOT/("data/"+file+".json")).read_text())["vehicles"]:
                cars[v["id"]]=v
        traffic={v["texture"] for v in json.loads((ROOT/"data/vehicle_asset_exclusions.json").read_text())["assets"] if v["role"]=="traffic"}
        for role,w,d,key,wb,material,path,*ids in recipes.values():
            self.assertTrue((ROOT/"assets/Vehicles"/path).is_file())
            self.assertTrue(0<w<wb<d)
            ref="res://assets/Vehicles/"+path
            if role=="traffic":
                self.assertIn(ref,traffic)
            else:
                self.assertEqual(role,"playable")
                current=cars[ids[0]]
                self.assertEqual([current[k] for k in ("texture","width_m","length_m","wheelbase_m")],[ref,w,d,wb])


if __name__=="__main__":
    unittest.main()
