"""Expand real selected authored map in memory, without regenerating or relocating old entities."""
import copy, unittest
from published_map_fixture import ROOT,active_source,active_paths,bake,road

class Expansion(unittest.TestCase):
    def test_two_expansions(self):
        files=[ROOT/'worlds/active-world.json',*active_paths()]
        before={p:p.read_bytes() for p in files}
        source=active_source();baseline=bake(source)
        width,height=(source['world'][k] for k in ('width','height'))
        prior=baseline
        for step in (200,400):
            grown=copy.deepcopy(source);grown['world'].update(width=width+step,height=height+step)
            archive=bake(grown)
            for key in ('roads','nodes','segments','props','pois','spawn','districts','junctions','road_connections','road_crossings'):
                self.assertEqual(baseline[key],archive[key],key)
            self.assertEqual(archive['terrain'][1:],baseline['terrain'][1:])
            self.assertEqual(archive['terrain'][0]['points'],[[0,0],[width+step,0],[width+step,height+step],[0,height+step]])
            self.assertEqual(archive['size'],[width+step,height+step])
            self.assertEqual(archive['props'],prior['props'])
            prior=archive
        for width,height in [(599,1200),(1500,24001),(1500.5,1200),(True,1200)]:
            invalid=copy.deepcopy(source);invalid['world'].update(width=width,height=height)
            with self.assertRaises(ValueError):bake(invalid)
        self.assertEqual(before,{p:p.read_bytes() for p in files})
if __name__=='__main__':unittest.main()
