"""A planned extension validates new authored content and leaves the original draft unchanged."""
import copy,unittest
from published_map_fixture import active_source,bake,road
class ExpansionContent(unittest.TestCase):
    def test_preserves_original_and_validates_new_content(self):
        stock=active_source();draft=copy.deepcopy(stock)
        width,height=(stock['world'][k] for k in ('width','height'))
        draft['world']['width']=width+400
        draft['world']['height']=height+400
        first=draft['roads'][0]['points'][0]
        draft['roads'].append(road(999,[(first['x'],first['y']),(width+100,height+100)],name='Extension link'))
        draft['props'].append(dict(id='prop-qa-extension',type='house',name='Extension building',x=width+50,y=height+50,scale=1,rotation=0))
        for key in ('roads','regions','props','markers','races'):
            self.assertEqual(stock[key],draft[key][:len(stock[key])])
        baked=bake(draft)
        self.assertEqual(len(baked['roads']),len(stock['roads'])+1)
        self.assertEqual(len(baked['editor_races']),len(stock['races']))
        self.assertTrue(any(p.get('authoring_id')=='prop-qa-extension' for p in baked['props']))
        self.assertEqual(baked['roads'][-1]['anchors'][0],[first['x'],first['y']])
if __name__=='__main__':unittest.main()
