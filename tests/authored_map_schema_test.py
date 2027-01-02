"""Shared authoring-to-production schema, with synthetic independent geometry.
Source is always authoritative: no retired district, base overlay or rebasing.
"""
import copy,json,unittest
from published_map_fixture import fixture_doc,road,bake,active_source,authored_road_records
from authored_map_import import _authoring_props

def editor_doc():
    doc=fixture_doc(1800,1200)
    doc['roads']=[road(3,[(100,200),(500,200)],name='West Road',width=9),
                  road(17,[(500,200),(900,200)],name='East Road',width=12)]
    doc['regions']=[dict(id='region-7',name='Ocean',biome='ocean',elevation=0,
                         points=[dict(x=x,y=y) for x,y in [[1400,200],[1600,200],[1600,1100],[1400,1100]]])]
    doc['markers']=[dict(id='marker-0',type='player_spawn',x=100,y=150,rotation=0)]
    doc['props']=[dict(id='prop-garage',type='garage',name='Garage',x=100,y=150,scale=1,rotation=0,assetId='')]
    return doc

class AuthoredMapSchemaTests(unittest.TestCase):
    def test_ten_rivals_bake_and_eleven_or_overlap_reject(self):
        doc=editor_doc()
        race=dict(id='race-ten',name='Ten Rival Sprint',mode='sprint',race_kind='point_to_point',
            points=[dict(x=320,y=200),dict(x=450,y=200),dict(x=780,y=200)],
            player_start=dict(x=320,y=200,rotation=90),formation='single_file',
            enemy_starts=[dict(x=320-8*(i+1),y=200,rotation=90) for i in range(10)])
        doc['races']=[race]
        result=bake(json.loads(json.dumps(doc)))['editor_races'][0]
        self.assertEqual(result['enemy_starts'],race['enemy_starts'])
        self.assertEqual(result['player_start'],race['player_start'])
        over=copy.deepcopy(doc)
        over['races'][0]['enemy_starts'].append(dict(x=232,y=200,rotation=90))
        with self.assertRaisesRegex(ValueError,'at most ten'):bake(over)
        overlap=copy.deepcopy(doc)
        overlap['races'][0]['enemy_starts'][-1]=race['enemy_starts'][0]
        with self.assertRaisesRegex(ValueError,'overlap'):bake(overlap)
        for count in (0,4):
            small=copy.deepcopy(doc);small['races'][0]['enemy_starts']=race['enemy_starts'][:count]
            self.assertEqual(len(bake(small)['editor_races'][0]['enemy_starts']),count)

    def test_asset_draw_order_bakes_without_changing_collision_or_transform(self):
        source=dict(id='prop-layer',type='house',x=500,y=600,scale=1,rotation=0)
        normal=_authoring_props({'props':[source]})[0]
        for order in (-5,-1,1,10):
            layered=_authoring_props({'props':[dict(source,drawOrder=order)]})[0]
            self.assertEqual(layered.pop('editor_draw_order'),order)
            self.assertEqual(layered,normal)
        self.assertEqual(_authoring_props({'props':[dict(source,drawOrder=0)]})[0],normal)
        for invalid in (-6,11,.5,True,'1'):
            with self.assertRaisesRegex(ValueError,'[Dd]raw order'):
                _authoring_props({'props':[dict(source,drawOrder=invalid)]})

    def test_explicit_road_elevation_and_flat_neighbor_survive(self):
        doc=editor_doc()
        doc['roads'][0]['elevation']={'start_layer':0,'end_layer':1}
        doc['roads'].append(road(23,[(100,500),(900,500)],elevation={'start_layer':-1,'end_layer':-1}))
        roads=bake(doc)['roads']
        self.assertEqual(roads[0]['elevation'],doc['roads'][0]['elevation'])
        self.assertEqual(roads[2]['elevation'],doc['roads'][2]['elevation'])
        self.assertEqual(roads[1]['grade'],0)
        self.assertNotIn('elevation',roads[1])

    def test_explicit_region_label_does_not_rename_other_terrain(self):
        doc=editor_doc();first=bake(doc)['terrain'][1]
        doc['regions'].append(dict(id='region-99',name='Industrial block',biome='grass',elevation=0,
            points=[dict(x=x,y=y) for x,y in [[100,300],[200,300],[200,400],[100,400]]]))
        terrain=bake(doc)['terrain']
        self.assertEqual(terrain[1],first)
        self.assertEqual(terrain[2]['editor_name'],'Industrial block')

    def test_unchanged_round_trip_preserves_full_authoring_and_bake(self):
        doc=editor_doc();initial=copy.deepcopy(doc)
        first=bake(doc);reloaded=json.loads(json.dumps(doc));second=bake(reloaded)
        self.assertEqual(first,second);self.assertEqual(doc,initial)
        self.assertEqual(first['terrain'][1]['points'],[[p['x'],p['y']] for p in doc['regions'][0]['points']])
        self.assertEqual(first['spawn']['position'],[100,150])

    def test_shared_node_move_and_added_connected_road(self):
        doc=editor_doc()
        doc['roads'][0]['points'][-1]=dict(x=510,y=215)
        doc['roads'][1]['points'][0]=dict(x=510,y=215)
        doc['roads'][0]['width']=11
        doc['roads'].append(road(80,[(900,200),(1000,550)],name='New Link',roadClass='country',width=8))
        world=bake(doc);roads=world['roads'];nodes=world['nodes']
        self.assertEqual(roads[0]['end'],roads[1]['start'])
        self.assertEqual(nodes[roads[0]['end']],[510,215])
        self.assertEqual(roads[0]['anchors'][-1],[510,215]);self.assertEqual(roads[1]['anchors'][0],[510,215])
        self.assertEqual(roads[0]['width'],11)
        self.assertEqual(roads[2]['start'],roads[1]['end'])
        self.assertEqual(roads[2]['kind'],'rural')
        self.assertEqual(len(roads),3)

    def test_single_moved_endpoint_does_not_move_neighbor(self):
        doc=editor_doc();doc['roads'][0]['points'][-1]=dict(x=510,y=215)
        world=bake(doc);roads=world['roads'];nodes=world['nodes']
        self.assertEqual(nodes[roads[1]['start']],[500,200])
        self.assertEqual(roads[1]['anchors'][0],[500,200])
        self.assertEqual(roads[0]['anchors'][-1],[510,215])
        self.assertNotEqual(roads[0]['end'],roads[1]['start'])
        self.assertEqual(nodes[roads[0]['end']],[510,215])

    def test_authored_landmark_move_and_traffic_marker(self):
        doc=editor_doc()
        doc['props'][0].update(x=120,y=190)
        doc['markers'].extend([dict(id='marker-1',type='garage',name='Garage',x=120,y=190),
            dict(id='marker-2',type='traffic_spawn',name='Traffic Gate',x=600,y=200)])
        world=bake(doc)
        self.assertEqual(next(m for m in world['pois'] if m['name']=='Garage')['position'],[120,190])
        self.assertEqual(next(p for p in world['props'] if p['authoring_id']=='prop-garage')['p'],[120,190])
        self.assertEqual(next(m for m in world['editor_markers'] if m['id']=='marker-2')['type'],'traffic_spawn')

    def test_terrain_edits_are_explicit(self):
        doc=editor_doc();doc['regions'][0]['points'][0]=dict(x=1450,y=200)
        world=bake(doc)
        self.assertEqual(world['terrain'][1]['points'][0],[1450,200]);self.assertEqual(world['terrain'][1]['kind'],'ocean')

    def test_deleted_author_owned_road_is_removed_not_restored(self):
        doc=editor_doc();doc['roads'].pop();world=bake(doc)
        self.assertEqual(len(world['roads']),1)
        self.assertTrue(all(s['road']==0 for s in world['segments']))
        self.assertFalse(world['road_connections'])

    def test_reject_invalid_world_and_out_of_bounds_roads(self):
        for bad in (599,24001,1200.5,True):
            doc=editor_doc();doc['world']['width']=bad
            with self.assertRaisesRegex(ValueError,'dimensions'):bake(doc)
        doc=editor_doc();doc['roads'][0]['points'][0]['x']=-1
        with self.assertRaisesRegex(ValueError,'control points'):bake(doc)

    def test_sparse_author_owned_ids_are_valid_and_compiled_once(self):
        doc=editor_doc();doc['roads'][0]['id']='road-77';doc['roads'][1]['id']='road-new'
        doc['roads'].append(road(481,[(900,200),(1100,600)],name='Unique link'))
        first=bake(doc);second=bake(json.loads(json.dumps(doc)))
        self.assertEqual(first['roads'],second['roads'])
        self.assertEqual([r['name'] for r in second['roads']],['West Road','East Road','Unique link'])
        self.assertEqual([r['id'] for r in second['roads']],[0,1,2])
        self.assertEqual([r['id'] for r in doc['roads']],['road-77','road-new','road-481'])

    def test_marker_replacement_does_not_shift_unrelated_destination(self):
        doc=editor_doc()
        doc['markers'].extend([dict(id='marker-13',type='fuel',name='Fuel',x=800,y=150),
            dict(id='marker-99',type='race_start',name='QA race marker',x=400,y=200)])
        first=bake(doc)
        doc['markers'][-1].update(type='checkpoint',x=410)
        second=bake(doc)
        fuel=lambda w:next(m for m in w['editor_markers'] if m['id']=='marker-13')
        self.assertEqual(fuel(first),fuel(second))
        self.assertEqual(next(m for m in second['editor_markers'] if m['id']=='marker-99')['x'],410)
        self.assertEqual(len(first['editor_markers']),len(second['editor_markers']))

    def test_exact_authored_width_not_rescaled_on_repeated_bake(self):
        for factor in (1.0,1.1,1.265):
            doc=editor_doc()
            for r in doc['roads']:r['width']*=factor
            first=bake(doc);second=bake(json.loads(json.dumps(doc)))
            self.assertEqual([r['width'] for r in first['roads']],[9*factor,12*factor])
            self.assertEqual(first['roads'],second['roads'])

    def test_custom_road_limit_rejects_oversized_list(self):
        doc=editor_doc()
        doc['roads']=[road(i,[(100,100),(200,100)]) for i in range(361)]
        with self.assertRaisesRegex(ValueError,'road list'):bake(doc)
        doc['roads']=[road(i,[(20+(i%20)*80,25+(i//20)*55),(45+(i%20)*80,25+(i//20)*55)]) for i in range(360)]
        self.assertEqual(len(bake(doc)['roads']),360)

    def test_valid_current_published_source_preserves_sparse_authoring(self):
        source=active_source()
        baked=bake(source)
        records=authored_road_records(source,baked)
        self.assertEqual(len(records),len(source['roads']))
        self.assertEqual([r['width'] for r in records],[r['width'] for r in source['roads']])
        self.assertEqual(len(baked['terrain']),len(source['regions'])+1)

    def test_road_and_region_invalid_duplicate_ids_rejected(self):
        for collection,bad in [('roads','../unsafe'),('roads','region-1'),('regions','road-1'),('regions',''),('roads','road-'+'x'*76)]:
            doc=editor_doc();doc[collection][0]['id']=bad
            with self.assertRaises(ValueError):bake(doc)
        for collection in ('roads','regions'):
            doc=editor_doc();doc[collection].append(copy.deepcopy(doc[collection][0]))
            with self.assertRaisesRegex(ValueError,'[Dd]uplicate|[Ii]nvalid'):bake(doc)

    def test_authored_marker_and_prop_duplicate_ids_rejected(self):
        doc=editor_doc();doc['markers'].append(copy.deepcopy(doc['markers'][0]))
        with self.assertRaisesRegex(ValueError,'Duplicate marker ID'):bake(doc)
        doc=editor_doc();doc['props'].append(copy.deepcopy(doc['props'][0]))
        with self.assertRaisesRegex(ValueError,'[Dd]uplicate'):bake(doc)

if __name__=='__main__':unittest.main()
