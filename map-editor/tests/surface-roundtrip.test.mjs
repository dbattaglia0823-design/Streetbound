import test from 'node:test';
import assert from 'node:assert/strict';
import {convertStreamedWorld} from '../streamed-world-bridge.js';
import {isLoose} from '../world-road-priority.js';
import {looseSurface} from '../world-safe-edit.js';

test('published surface tags, terrain names and explicit zero order survive re-opening',()=>{
  const materials=['asphalt','sand','gravel','concrete','dirt'];
  const world={format:'streetbound.streamed-world',version:1,size:[6400,4800],
    spawn:{position:[10,20]}, roads:materials.map((s,i)=>({kind:'local',surface:s.toUpperCase(),
      width:10,lanes:2,traffic_enabled:false,sidewalk_width_m:0,markings:false,anchors:[[100,i*30+10],[200,i*30+10]]})),
    terrain:['dirt','gravel','asphalt'].map(kind=>({kind,editor_name:'Harbour '+kind,
      editor_draw_order:0,points:[[10,10],[25,10],[30,25],[10,25]]}))};
  const {doc}=convertStreamedWorld(world);
  assert.deepEqual(doc.roads.map(r=>r.surface),materials);
  for (const r of doc.roads) {
    assert.equal(r.trafficEnabled,false);
    assert.equal(r.sidewalkWidth,0);
    assert.equal(r.markings,false);
    assert.equal(isLoose(r),looseSurface(r.surface));
    if(r.surface==='sand')assert.ok(isLoose(r)&&!r.markings);
  }
  assert.deepEqual(doc.regions.map(r=>r.biome),['dirt','gravel','asphalt']);
  for (const r of doc.regions) {
    assert.equal(r.drawOrder,0);
    assert.equal(r.name,'Harbour '+r.biome);
  }
});
