import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {loadPublishedMap,publishedPaths} from '../published-map.js';
import {buildRuntimePreview} from '../runtime-preview.js';
import {manifest,authored} from './active-fixture.mjs';
const root=new URL('../../',import.meta.url);
const get=path=>readFileSync(new URL(path.replace(/^\//,''),root));
test('current published source and archive verified, preserving all authored IDs and exact active identity',async()=>{
  const requests=[];
  const {doc,raw,worldSha}=await loadPublishedMap(async path=>{requests.push(path);return new Response(get(path));});
  assert.equal(doc.name,manifest.name);
  assert.equal(doc.customMap,true);
  assert.deepEqual(doc,authored());
  const original=JSON.parse(get(publishedPaths(manifest).source));
  for(const prop of original.props){
    const editable=doc.props.find(p=>p.id===prop.id);
    if(prop.collisionEnabled!==undefined)assert.equal(editable.collisionEnabled,prop.collisionEnabled);
    if(prop.stallDirection!==undefined)assert.equal(editable.stallDirection,prop.stallDirection);
  }
  assert.ok(worldSha.startsWith(manifest.archive.match(/world-([a-f0-9]{20})/)[1]));
  assert.deepEqual(new Set(requests),new Set(['/worlds/active-world.json',publishedPaths(manifest).source,publishedPaths(manifest).archive]));
  const preview=buildRuntimePreview(raw,doc);
  assert.ok(doc.roads.every(r=>preview.roads.has(r.id)));
  assert.deepEqual(preview.sourceTerrain.filter(t=>t.editableSource).map(t=>t.editorId),doc.regions.map(r=>r.id));
});
test('manifest rejects unsafe paths, unselected modes and mixed source/archive revisions before following them',async()=>{
  for(const bad of [
    {...manifest,mode:'morrow'},
    {...manifest,archive:'res://../private.json'},
    {...manifest,source:'res://worlds/published/source-00000000000000000000.world.json'},
    {...manifest,source_sha256:'bad'},
    {...manifest,id:'../map.world.json'}]){
    let calls=0;
    await assert.rejects(loadPublishedMap(async()=>{calls++;return new Response(JSON.stringify(bad));}),/published/i);
    assert.equal(calls,1);
  }
});
test('source or archive tampering cannot be used for browser edit or save',async()=>{
  for(const changed of [publishedPaths(manifest).source,publishedPaths(manifest).archive]){
    await assert.rejects(loadPublishedMap(async path=>new Response(path===changed?Buffer.concat([get(path),Buffer.from(' ')]):get(path))),/integrity check/);
  }
});
test('authored nonsequential road IDs remain the preview and paint-mouth keys',()=>{
  const raw={format:'streetbound.streamed-world',version:1,size:[800,800],roads:[{width:12,kind:'local',surface:'ASPHALT',points:[[0,0],[100,100]]}],terrain:[],props:[],
    junctions:[{p:[0,0],roads:[0],approaches:[{road:0,p:[0,0],direction:[1,0],width:12}]}]};
  const preview=buildRuntimePreview(raw,{roads:[{id:'road-17'}]});
  assert.ok(preview.roads.has('road-17'));
  assert.deepEqual(preview.junctions[0].roads,['road-17']);
  assert.equal(preview.junctions[0].approaches[0].roadId,'road-17');
});

test('multi-section tunnel retains full source anchors, zero source index and every physical segment',()=>{
  const raw={format:'streetbound.streamed-world',version:1,size:[800,800],terrain:[],props:[],
    roads:[
      {id:0,editor_grade_source_id:0,editor_grade_source:{anchors:[[0,0],[150,0]],elevation:{start_layer:0,end_layer:0,auto_ramps:true}},anchors:[[0,0],[50,0]],points:[[0,0],[50,0]],width:12,kind:'local',surface:'ASPHALT'},
      {id:1,points:[[100,0],[100,100]],width:12,kind:'local',surface:'ASPHALT'},
      {id:2,editor_grade_source_id:0,anchors:[[50,0],[100,0]],points:[[50,0],[100,0]],width:12,kind:'local',surface:'ASPHALT'},
      {id:3,editor_grade_source_id:0,anchors:[[100,0],[150,0]],points:[[100,0],[150,0]],width:12,kind:'local',surface:'ASPHALT'}],
    junctions:[{p:[100,0],roads:[2,1],approaches:[{road:2,p:[100,0],direction:[1,0],width:12}]}]};
  const preview=buildRuntimePreview(raw,{roads:[{id:'road-17'},{id:'road-42'}]});
  assert.deepEqual([...preview.roads.keys()],['road-17','road-42']);
  assert.deepEqual(preview.roads.get('road-17').anchors,[[0,0],[150,0]]);
  assert.deepEqual(preview.roads.get('road-17').sections,[0,2,3]);
  assert.deepEqual(preview.roads.get('road-17').points,[{x:0,y:0},{x:50,y:0},{x:100,y:0},{x:150,y:0}]);
  assert.deepEqual(preview.junctions[0].roads,['road-17','road-42']);
  assert.equal(preview.junctions[0].approaches[0].roadId,'road-17');
});
