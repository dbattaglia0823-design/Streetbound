"""Custom Test Drive uses the production junction baker without touching Morrow Coast."""
import json
import pathlib
import sys
import tempfile
import unittest

ROOT=pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from build_custom_test_world import make_archive,build_file


def source():
    return {
        "format":"gdt.racing-world","version":2,"customMap":True,
        "name":"Test Junctions","world":{"width":1200,"height":1000,"base":"grass","seed":1847},
        "roads":[
            {"id":"road-0","name":"East West","roadClass":"city","surface":"asphalt",
             "width":12,"lanes":2,"points":[{"x":100,"y":500},{"x":1100,"y":500}]},
            {"id":"road-1","name":"North South","roadClass":"city","surface":"asphalt",
             "width":12,"lanes":2,"points":[{"x":500,"y":120},{"x":500,"y":880}]},
            {"id":"road-2","name":"T road","roadClass":"city","surface":"asphalt",
             "width":10,"lanes":2,"points":[{"x":900,"y":500},{"x":900,"y":790}]}],
        "regions":[{"id":"region-0","biome":"lake",
                    "points":[{"x":250,"y":220},{"x":360,"y":220},
                              {"x":360,"y":340},{"x":250,"y":340}]}],
        "props":[{"id":"prop-test-house","type":"house","name":"Test Home",
                  "x":220,"y":240,"scale":1.0,"rotation":0.0}],
        "markers":[{"id":"marker-0","type":"player_spawn","x":160,"y":500,"rotation":90.0}],
        "assets":[],
        "races":[{"id":"race-0","name":"City Sprint","mode":"sprint","laps":1,
                  "points":[{"x":160,"y":500},{"x":500,"y":500}],
                  "enemy_starts":[]}]}


class CustomTestWorldBaker(unittest.TestCase):
    def test_retired_sheet_removed_but_missing_individual_art_is_reported(self):
        from project_asset_catalog import asset_id
        doc=source()
        old='Map Building Assets/Sprite Sheets/old.png'
        doc['props'].append(dict(id='prop-sheet',type='building',name='Old sheet',x=700,y=700,rotation=0,scale=1,assetId=asset_id(old),assetPath=old,assetSize=[10,10],assetRegion=[0,0,64,64]))
        before=json.dumps(doc,sort_keys=True)
        archive=make_archive(doc)
        self.assertEqual(json.dumps(doc,sort_keys=True),before)
        self.assertEqual(len(archive['props']),1)
        self.assertTrue(any(w.get('code')=='retired_map_art' for w in archive['editor_warnings'] if isinstance(w,dict)))
        missing='Map Building Assets/Buildings/nonexistent-streetbound-regression.png'
        doc['props'].append(dict(id='prop-missing',type='building',name='Missing',x=700,y=700,rotation=0,scale=1,assetId=asset_id(missing),assetPath=missing,assetSize=[10,10]))
        with self.assertRaisesRegex(ValueError, 'no exact filename match'):
            make_archive(doc)

    def test_restored_legacy_nature_dependencies_preserve_old_placements(self):
        from project_asset_catalog import asset_id, catalog, LEGACY_MAP_ART
        doc=source()
        for i,(name,kind) in enumerate([("Oak","oak")]*11+[("Pine","pine"),("Palm","palm"),("Rock","rock")]):
            path=f"Map Building Assets/Nature/{name}.svg"
            doc["props"].append(dict(id=f"prop-legacy-{i}",name=name,type=kind,
                x=100+i*20,y=600,rotation=33,scale=1.2,assetId=asset_id(path),
                assetPath=path,assetSize=[7,6],assetCollision="solid"))
        before=json.dumps(doc,sort_keys=True)
        archive=make_archive(doc)
        self.assertEqual(json.dumps(doc,sort_keys=True),before)
        rows=archive["props"][1:]
        self.assertEqual(len(rows),14)
        for raw,baked in zip(doc["props"][1:],rows):
            self.assertEqual(baked["asset_path"],raw["assetPath"])
            self.assertEqual(baked["asset_id"],raw["assetId"])
            self.assertEqual(baked["p"],[raw["x"],raw["y"]])
            self.assertAlmostEqual(baked["size"][0],8.4)
            self.assertAlmostEqual(baked["size"][1],7.2)
            self.assertTrue(baked["solid"])
        self.assertEqual({item["path"] for item in catalog() if item.get("legacyArt")}, LEGACY_MAP_ART)
        doc["props"][-1]["assetPath"]="Map Building Assets/Nature/NoSuchStreetboundTree.svg"
        doc["props"][-1]["assetId"]=asset_id(doc["props"][-1]["assetPath"])
        with self.assertRaisesRegex(ValueError,"Missing project artwork"):
            make_archive(doc)

    def test_moved_art_preserves_placement_and_canonical_path(self):
        from project_asset_catalog import asset_id, catalog
        item=next(a for a in catalog() if a['type']=='house')
        old='Map Building Assets/Old Folder/'+pathlib.Path(item['path']).name
        doc=source()
        doc['props'][0].update(assetId=asset_id(old),assetPath=old,assetSize=[12,17],assetCollision=item['collision'])
        before=json.dumps(doc,sort_keys=True)
        archive=make_archive(doc)
        self.assertEqual(json.dumps(doc,sort_keys=True),before)
        self.assertEqual(archive['props'][0]['asset_path'],item['path'])
        self.assertEqual(archive['props'][0]['asset_id'],item['id'])
        self.assertEqual(archive['props'][0]['p'],[220,240])

    def test_stale_art_category_is_reconciled_without_moving_prop(self):
        from project_asset_catalog import catalog
        item = next(a for a in catalog() if a['type'] == 'house')
        doc = source()
        prop = doc['props'][0]
        prop.update(type='industrial_prop', assetId=item['id'],
                    assetPath=item['path'], assetSize=[12, 17],
                    assetCollision=item['collision'], rotation=30, scale=2)
        before = json.dumps(doc, sort_keys=True)
        archive = make_archive(doc)
        baked = archive['props'][0]
        self.assertEqual(json.dumps(doc, sort_keys=True), before)
        self.assertEqual(baked['editor_type'], item['type'])
        self.assertEqual(baked['asset_id'], item['id'])
        self.assertEqual(baked['p'], [220, 240])
        self.assertEqual(baked['size'], [24, 34])
        self.assertAlmostEqual(baked['angle'], 0.5235987756)

    def test_alleyway_bakes_as_connected_paved_road(self):
        doc=source()
        doc['roads'][2].update(roadClass='alley',width=6,lanes=1,shoulder=0,markings=False)
        archive=make_archive(doc)
        alley=archive['roads'][2]
        self.assertEqual(alley['kind'],'alley')
        self.assertEqual(alley['surface'],'ASPHALT')
        self.assertEqual(alley['lanes'],1)
        self.assertTrue(any(2 in j['roads'] for j in archive['junctions']))
        self.assertTrue(any(s['road']==2 for s in archive['segments']))

    def test_explicit_onramp_bakes_yield_merge(self):
        doc=source()
        doc['roads'][0].update(roadClass='highway',width=16,lanes=4)
        doc['roads'][2].update(roadClass='onramp',width=8,lanes=1,
                              points=[{'x':720,'y':570},{'x':900,'y':500}])
        archive=make_archive(doc)
        self.assertEqual(archive['roads'][2]['kind'],'onramp')
        merge=next(j for j in archive['junctions'] if j.get('kind')=='merge')
        self.assertEqual((merge['ramp_road'],merge['main_road'],merge['merge_side']),(2,0,1))
        self.assertEqual([a['control'] for a in merge['approaches'] if a['road']==2],['yield'])
        self.assertTrue(all(a['control']=='none' for a in merge['approaches'] if a['road']==0))
        self.assertTrue(any(j['kind']=='crossroads' for j in archive['junctions']))
        doc['roads'][2]['points'][0]={'x':900,'y':650}
        with self.assertRaisesRegex(ValueError,'On-ramp'):
            make_archive(doc)
        doc['roads'][2]['points'][0]={'x':720,'y':430}
        with self.assertRaisesRegex(ValueError,'On-ramp'):
            make_archive(doc)

    def test_existing_branch_connection_can_hot_swap_without_geometry_changes(self):
        doc=source()
        branch=doc['roads'][2]
        before=make_archive(doc)
        branch['junctionStart']='merge'
        merged=make_archive(doc)
        target=next(j for j in merged['junctions'] if j['kind']=='merge')
        self.assertEqual(target['ramp_road'],2)
        self.assertEqual(target['ramp_side'],1)
        self.assertEqual(merged['roads'][2]['points'],before['roads'][2]['points'])
        self.assertEqual(merged['roads'][2]['lanes'],before['roads'][2]['lanes'])
        self.assertEqual(merged['roads'][2]['kind'],before['roads'][2]['kind'])
        branch['junctionStart']='intersection'
        restored=make_archive(doc)
        self.assertFalse(any(j['kind']=='merge' for j in restored['junctions']))
        self.assertEqual(restored['roads'][2]['points'],before['roads'][2]['points'])

    def test_overlapping_tee_matches_editor_without_mutating_source(self):
        doc=source()
        doc['roads'][2]['points'][0]['y']=505
        before=json.dumps(doc,sort_keys=True)
        archive=make_archive(doc)
        junction=next(j for j in archive['junctions'] if set(j['roads'])=={0,2})
        self.assertEqual(len(junction['approaches']),3)
        self.assertTrue(archive['roads'][0]['marking_gaps'])
        self.assertTrue(archive['roads'][2]['marking_gaps'])
        self.assertTrue(any(set(pair)=={0,2} for pair in archive['road_connections']))
        self.assertEqual(json.dumps(doc,sort_keys=True),before)

    def test_close_parallel_roads_do_not_join(self):
        doc=source()
        doc['roads']=doc['roads'][:1]
        doc['roads'].append(dict(id='road-parallel',name='Parallel',roadClass='city',surface='asphalt',
                                 width=12,lanes=2,points=[{'x':200,'y':510},{'x':1000,'y':510}]))
        archive=make_archive(doc)
        self.assertFalse(any(set(j['roads'])=={0,1} for j in archive['junctions']))

    def test_loose_surfaces_and_concrete_survive_bake(self):
        for surface in ("gravel","dirt","sand","concrete"):
            with self.subTest(surface=surface):
                doc=source()
                doc["roads"][0]["surface"]=surface
                archive=make_archive(doc)
                self.assertEqual(archive["roads"][0]["surface"],surface.upper())
                self.assertTrue(any(s["road"]==0 for s in archive["segments"]))

    def test_road_sidewalk_width_survives_bake(self):
        doc=source()
        doc['roads'][0]['sidewalkWidth']=7.5
        doc['roads'][1]['sidewalkWidth']=0
        archive=make_archive(doc)
        self.assertEqual(archive['roads'][0]['sidewalk_width_m'],7.5)
        self.assertEqual(archive['roads'][1]['sidewalk_width_m'],0)
        self.assertNotIn('sidewalk_width_m',archive['roads'][2])
        doc['roads'][0]['sidewalkWidth']=9
        with self.assertRaisesRegex(ValueError,'sidewalk width'):
            make_archive(doc)

    def test_rail_crossing_is_not_a_vehicle_junction(self):
        doc=source()
        doc['roads'].append(dict(id='road-3',name='Railway',roadClass='railway',surface='gravel',
                                 width=6,lanes=1,points=[{'x':300,'y':100},{'x':300,'y':900}]))
        archive=make_archive(doc)
        rail=archive['roads'][3]
        self.assertEqual(rail['kind'],'railway')
        self.assertEqual(rail['surface'],'GRAVEL')
        self.assertTrue(rail.get('rail_crossings'))
        crossing=rail['rail_crossings'][0]
        self.assertEqual(crossing['road'],0)
        self.assertAlmostEqual(crossing['p'][0],300,places=2)
        self.assertAlmostEqual(crossing['p'][1],500,places=2)
        self.assertTrue(any(a<=200<=b for a,b in archive['roads'][0]['marking_gaps']))
        self.assertFalse(any(3 in pair for pair in archive['road_connections']))
        self.assertFalse(any(3 in j['roads'] for j in archive['junctions']))
        self.assertTrue(any(set(j['roads'])=={0,1} for j in archive['junctions']))
        self.assertTrue(any(s['road']==3 for s in archive['segments']))

    def test_railway_endpoints_do_not_join_road_graph(self):
        doc=source()
        doc['roads'].extend([
            dict(id='road-3',name='Rail A',roadClass='railway',surface='gravel',
                 width=6,lanes=1,points=[{'x':100,'y':100},{'x':100,'y':500}]),
            dict(id='road-4',name='Rail B',roadClass='railway',surface='gravel',
                 width=6,lanes=1,points=[{'x':100,'y':500},{'x':100,'y':800}])])
        archive=make_archive(doc)
        self.assertFalse(any(3 in pair or 4 in pair for pair in archive['road_connections']))
        self.assertFalse(any(3 in j['roads'] or 4 in j['roads'] for j in archive['junctions']))
        self.assertTrue(any(j['rail']==4 and j['kind']=='endpoint' for j in archive['roads'][3]['rail_junctions']))

    def test_right_angle_end_join_has_continuous_curved_pavement(self):
        doc=source()
        doc['roads']=doc['roads'][:2]
        doc['roads'][0]['points']=[{'x':100,'y':500},{'x':500,'y':500}]
        doc['roads'][1]['points']=[{'x':500,'y':500},{'x':500,'y':880}]
        doc['races']=[]
        archive=make_archive(doc)
        bend=next(j for j in archive['junctions'] if j.get('continuous_bend'))
        self.assertEqual(len(bend['approaches']),2)
        self.assertEqual(bend['control'],'none')
        self.assertEqual(len(bend['bend_path']),25)
        self.assertEqual(len(bend['curbs']),2)
        self.assertTrue(all(r.get('bend_gaps') for r in archive['roads']))
        self.assertTrue(all(a['control']=='none' for a in bend['approaches']))

    def test_full_junction_geometry_and_routing(self):
        archive=make_archive(source())
        self.assertEqual(archive["format"],"streetbound.streamed-world")
        self.assertTrue(archive["editor_custom_test_drive"])
        self.assertEqual(len(archive["roads"]),3)
        self.assertGreater(len(archive["segments"]),3)
        self.assertGreaterEqual(len(archive["junctions"]),2)
        self.assertTrue(any(j["control"]!="none" for j in archive["junctions"]))
        self.assertTrue(any(j.get("polygon") and j.get("approaches") for j in archive["junctions"]))
        self.assertTrue(any(r["marking_gaps"] for r in archive["roads"]))
        self.assertTrue(archive["road_connections"])
        self.assertEqual(len(archive["editor_races"]),1)
        self.assertEqual(len(archive["props"]),1)
        self.assertEqual(archive["spawn"]["position"],[160,500])
        self.assertEqual(len(archive["terrain"]),2)
        self.assertTrue(archive["chunks"])
        for cell in archive["chunks"].values():
            for field,kind in (("junctions","junctions"),("segments","segments"),("props","props")):
                self.assertTrue(all(0<=i<len(archive[kind]) for i in cell[field]))

    def test_career_and_gameplay_marker_data_survive_production_bake(self):
        doc=source()
        race=doc["races"][0]
        race.update(category="challenge",difficulty="pro",repeatable=False,
                    required_player_level=8,required_car_level=4,
                    prerequisite_races=[],required_vehicle_ids=["audi-rs3"],
                    first_win_reward_cash=2000,first_win_reward_player_xp=1000)
        doc["markers"].append({
            "id":"marker-1","name":"Street Mission","type":"mission","x":160,"y":500,
            "rotation":0,"properties":{"race_id":"race-0","radius_m":10}})
        doc["markers"].append({
            "id":"marker-2","name":"Downtown Travel","type":"fast_travel","x":500,"y":500,
            "rotation":0,"properties":{"required_race":"race-0"}})
        doc["markers"].append({
            "id":"marker-3","name":"Traffic","type":"traffic_spawn","x":500,"y":500,
            "rotation":0,"properties":{"traffic_weight":8}})
        compiled=make_archive(doc)
        self.assertEqual(compiled["editor_races"][0]["first_win_reward_cash"],2000)
        self.assertFalse(compiled["editor_races"][0]["repeatable"])
        self.assertEqual(compiled["editor_game_markers"],doc["markers"])
        self.assertEqual(len(compiled["editor_game_markers"]),4)
        broken=source()
        broken["markers"].append({"id":"marker-2","name":"Invalid","type":"mission",
            "x":500,"y":500,"properties":{"race_id":"race-404"}})
        with self.assertRaises(ValueError):make_archive(broken)

    def test_contracts_and_underground_race_survive_playtest_bake(self):
        doc=source()
        doc['races'][0].update(race_heat=3,escape_time_limit=90,entry_fee=2000,
                                underground_rep_reward=6,required_underground_rep=2)
        doc['markers'] += [
            {'id':'marker-contact','type':'contract_contact','name':'Fixer','x':160,'y':500,
             'properties':{'contact_style':'racing','offers':[{'id':'job_1','title':'Getaway',
                'kind':'robbery','required_race_id':'race-0','destination_marker_id':'marker-drop',
                'robbery_marker_id':'marker-target','arrival_radius_m':18,'robbery_hold_seconds':12}]}},
            {'id':'marker-target','type':'robbery_target','name':'Target','x':160,'y':500},
            {'id':'marker-drop','type':'contract_dropoff','name':'Drop','x':160,'y':500}]
        data=make_archive(doc)
        self.assertEqual(data['editor_races'][0]['race_heat'],3)
        self.assertEqual(data['editor_races'][0]['entry_fee'],2000)
        self.assertEqual(data['editor_races'][0]['escape_time_limit'],90)
        self.assertEqual(data['editor_game_markers'],doc['markers'])
        doc['markers'][1]['properties']['offers'][0]['robbery_marker_id']='missing'
        with self.assertRaises(ValueError):make_archive(doc)

    def test_terrain_default_negative_one_and_explicit_zero_survive_bake(self):
        doc=source()
        data=make_archive(doc)
        self.assertTrue(data["terrain"][0]["editor_base_terrain"])
        self.assertEqual(data["terrain"][1]["editor_draw_order"],-1)
        doc["regions"][0]["drawOrder"]=0
        data=make_archive(doc)
        self.assertEqual(data["terrain"][1]["editor_draw_order"],0)
        self.assertTrue(any(t.get("editor_draw_order")==0 for c in data["chunks"].values() for t in c["terrain"]))

    def test_terrain_draw_order_is_persisted_and_sorts_clipped_chunks(self):
        doc=source()
        doc["regions"][0]["drawOrder"]=3
        doc["regions"].append(dict(doc["regions"][0],id="region-1",biome="forest",drawOrder=-2))
        data=make_archive(doc)
        self.assertEqual([t.get("editor_draw_order",0) for t in data["terrain"]],[0,3,-2])
        overlaps=[cell["terrain"] for cell in data["chunks"].values()
                  if any(t.get("editor_draw_order")==3 for t in cell["terrain"])]
        self.assertTrue(overlaps)
        for terrain in overlaps:
            self.assertEqual([t.get("editor_draw_order",0) for t in terrain],[0,-2,3])
        doc["regions"][0]["drawOrder"]=11
        with self.assertRaises(ValueError):make_archive(doc)

    def test_road_traffic_override_survives_bake(self):
        doc=source()
        doc["roads"][0]["trafficEnabled"]=False
        doc["roads"][1]["trafficEnabled"]=True
        data=make_archive(doc)
        self.assertIs(data["roads"][0]["traffic_enabled"],False)
        self.assertIs(data["roads"][1]["traffic_enabled"],True)
        self.assertTrue(data["segments"])
        doc["roads"][0]["trafficEnabled"]="false"
        with self.assertRaisesRegex(ValueError,"trafficEnabled"):
            make_archive(doc)

    def test_road_draw_order_is_visual_only(self):
        doc=source()
        original=make_archive(doc)
        doc["roads"][0]["drawOrder"]=-2
        doc["roads"][1]["drawOrder"]=3
        changed=make_archive(doc)
        self.assertEqual(changed["roads"][0]["editor_draw_order"],-2)
        self.assertEqual(changed["roads"][1]["editor_draw_order"],3)
        for key in ("segments","road_connections","junctions"):
            self.assertEqual(changed[key],original[key])
        doc["roads"][0]["drawOrder"]=11
        with self.assertRaises(ValueError):make_archive(doc)

    def test_empty_map_remains_drivable_and_has_terrain_chunks(self):
        doc=source()
        doc["roads"]=[]
        doc["props"]=[]
        doc["regions"]=[]
        doc["markers"]=[]
        doc["races"]=[]
        data=make_archive(doc)
        self.assertFalse(data["segments"])
        self.assertFalse(data["junctions"])
        self.assertFalse(data["props"])
        self.assertEqual(data["spawn"]["position"],[600.0,500.0])
        self.assertGreater(len(data["chunks"]),0)
        # Every edge segment must be assigned to a resident chunk in its
        # immediate area; a single midpoint wall would lose collision when
        # the player drives toward distant corners.
        self.assertGreater(len(data["walls"]),4)
        self.assertTrue(all(0<=i<len(data["walls"]) for cell in data["chunks"].values()
                            for i in cell["walls"]))
        assigned={i for cell in data["chunks"].values() for i in cell["walls"]}
        self.assertEqual(len(assigned),len(data["walls"]))

    def test_isolated_atomic_temp_archive(self):
        doc=source()
        with tempfile.TemporaryDirectory() as temp:
            base=pathlib.Path(temp)
            src=base/"authoring.world.json"
            output=base/"temporary.stream.json"
            src.write_text(json.dumps(doc),encoding="utf-8")
            from published_map_fixture import active_paths
            shipped=active_paths()[1]
            before=(shipped.stat().st_size,shipped.stat().st_mtime_ns)
            baked=build_file(src,output)
            self.assertTrue(output.is_file())
            self.assertEqual(json.loads(output.read_text(encoding="utf-8")),baked)
            self.assertEqual((shipped.stat().st_size,shipped.stat().st_mtime_ns),before)
            self.assertFalse(output.with_suffix(output.suffix+".tmp").exists())

    def test_gameplay_edits_reuse_geometry(self):
        from unittest.mock import patch
        doc=source()
        with tempfile.TemporaryDirectory() as temp:
            base=pathlib.Path(temp)
            src=base/"authoring.world.json"
            output=base/"temporary.stream.json"
            cache=base/"geometry.json"
            src.write_text(json.dumps(doc),encoding="utf-8")
            build_file(src,output,cache)
            doc["markers"][0]["x"]=180
            doc["races"][0]["name"]="Updated Sprint"
            doc["rain_intensity"]=0.25
            src.write_text(json.dumps(doc),encoding="utf-8")
            expected=make_archive(dict(doc,_source_filename=src.name))
            with patch("build_custom_test_world.make_archive",side_effect=AssertionError("Unexpected full geometry bake")):
                actual=build_file(src,output,cache)
            self.assertEqual(actual,expected)

    def test_identical_revision_reuses_full_archive_and_corrupt_cache_rebuilds(self):
        from unittest.mock import patch
        with tempfile.TemporaryDirectory() as tmp:
            base=pathlib.Path(tmp)
            src=base/"source.world.json";output=base/"out.json";cache=base/"cache.json"
            src.write_text(json.dumps(source()),encoding="utf-8")
            expected=build_file(src,output,cache)
            with patch("build_custom_test_world.make_archive",side_effect=AssertionError("unexpected full bake")), patch("build_custom_test_world.scenery_rebuild",side_effect=AssertionError("unexpected scenery bake")):
                self.assertEqual(build_file(src,output,cache),expected)
            prior=json.loads(cache.read_text(encoding="utf-8"))
            prior["checksum"]="invalid"
            cache.write_text(json.dumps(prior),encoding="utf-8")
            self.assertEqual(build_file(src,output,cache),expected)

    def test_scenery_and_river_can_cross_map_edge(self):
        doc=source()
        doc["props"][0].update(x=-5,y=30)
        doc["regions"].append({"id":"region-edge","biome":"lake",
            "points":[{"x":-70,"y":100},{"x":100,"y":-70},
                      {"x":140,"y":-40},{"x":-40,"y":140}]})
        archive=make_archive(doc)
        self.assertTrue(any(p["p"]==[-5,30] for p in archive["props"]))
        self.assertTrue(any(p[0]<0 for t in archive["terrain"] for p in t["points"]))
        self.assertTrue(any(t["kind"]=="lake" for c in archive["chunks"].values() for t in c["terrain"]))
        doc["props"][0]["x"]=-351
        with self.assertRaisesRegex(ValueError,"overhang"):make_archive(doc)

    def test_rejects_wrong_source_and_nonintegral_dimensions(self):
        doc=source()
        doc["customMap"]=False
        with self.assertRaises(ValueError):make_archive(doc)
        doc=source()
        doc["world"]["width"]=1200.5
        with self.assertRaises(ValueError):make_archive(doc)


if __name__=="__main__":
    unittest.main()
