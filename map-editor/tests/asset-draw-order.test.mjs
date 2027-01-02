import {readFileSync} from 'node:fs';
import {test} from 'node:test';
import {strict as assert} from 'node:assert';
import {normalizeWorld,updateEntity} from '../world-model.js';
import {drawWorld} from '../world-renderer.js';
import {buildRoadJunctions} from '../world-junctions.js';

test('asset draw order is signed, optional and round trips without affecting transforms',()=>{
  const fixture=JSON.parse(readFileSync(new URL('../../tests/fixtures/road-elevation.world.json',import.meta.url),'utf8'));
  const raw={id:'prop-layer',name:'Layered house',type:'house',x:500,y:600,rotation:0,scale:1,assetId:''};
  const source=normalizeWorld({...fixture,props:[raw]});
  const original=source.props[0];
  for(const drawOrder of [-5,-1,1,10]){
    const changed=updateEntity(source,raw.id,{drawOrder});
    assert.deepEqual(changed.props[0],{...original,drawOrder});
    assert.deepEqual(normalizeWorld(JSON.parse(JSON.stringify(changed))).props,changed.props);
    assert.deepEqual(updateEntity(changed,raw.id,{drawOrder:0}).props,source.props);
  }
  assert.equal(original.drawOrder,undefined);
  for(const drawOrder of [-6,11,1.5,true,'1'])assert.throws(()=>updateEntity(source,raw.id,{drawOrder}),/draw order/);
});

test('terrain draw order is signed and survives source normalization',()=>{
  const fixture=JSON.parse(readFileSync(new URL('../../tests/fixtures/road-elevation.world.json',import.meta.url),'utf8'));
  const raw={id:'region-layer',name:'Terrain layer',biome:'grass',elevation:0,points:[{x:100,y:100},{x:150,y:100},{x:150,y:150}]};
  const source=normalizeWorld({...fixture,regions:[raw]});
  for(const drawOrder of [-5,-1,1,10]){
    const changed=updateEntity(source,raw.id,{drawOrder});
    assert.deepEqual(changed.regions[0],{...source.regions[0],drawOrder});
    assert.deepEqual(normalizeWorld(JSON.parse(JSON.stringify(changed))).regions,changed.regions);
    assert.deepEqual(updateEntity(changed,raw.id,{drawOrder:0}).regions,[{...source.regions[0],drawOrder:0}]);
  }
  for(const drawOrder of [-6,11,1.5,true,'1'])assert.throws(()=>updateEntity(source,raw.id,{drawOrder}),/draw order/);
});

test('road draw order round trips without altering elevation or geometry',()=>{
  const fixture=JSON.parse(readFileSync(new URL('../../tests/fixtures/road-elevation.world.json',import.meta.url),'utf8'));
  const source=normalizeWorld(fixture),road=source.roads[0];
  for(const drawOrder of [-5,-1,1,10]){
    const changed=updateEntity(source,road.id,{drawOrder});
    assert.deepEqual(changed.roads[0],{...road,drawOrder});
    assert.deepEqual(normalizeWorld(JSON.parse(JSON.stringify(changed))).roads,changed.roads);
    assert.deepEqual(updateEntity(changed,road.id,{drawOrder:0}).roads,source.roads);
  }
  for(const drawOrder of [-6,11,1.5,true,'1'])assert.throws(()=>updateEntity(source,road.id,{drawOrder}),/draw order/);
});

test('physical scenery road level is independent of draw order and survives source normalization',()=>{
  const fixture=JSON.parse(readFileSync(new URL('../../tests/fixtures/road-elevation.world.json',import.meta.url),'utf8'));
  const raw={id:'prop-deck',name:'Underground meet',type:'house',x:500,y:600,rotation:0,scale:1,assetId:'',drawOrder:2};
  const source=normalizeWorld({...fixture,props:[raw]});
  for(const roadLayer of [-2,-1,1,2]){
    const changed=updateEntity(source,raw.id,{roadLayer});
    assert.deepEqual(changed.props[0],{...source.props[0],roadLayer});
    assert.deepEqual(normalizeWorld(JSON.parse(JSON.stringify(changed))).props,changed.props);
    assert.deepEqual(updateEntity(changed,raw.id,{roadLayer:0}).props,source.props);
  }
  for(const roadLayer of [-3,3,1.5,true,'1'])assert.throws(()=>updateEntity(source,raw.id,{roadLayer}),/scenery road level/);
});

test('underground road, scenery and contract render in order on the selected browser level',()=>{
  // A Node-side sprite stub exercises the actual loaded-art drawing branch.
  globalThis.Image=class { complete=true; naturalWidth=512; naturalHeight=512; };
  const doc=normalizeWorld(JSON.parse(readFileSync(new URL('../../tests/fixtures/underground-meet.world.json',import.meta.url),'utf8')));
  const calls=[];
  const ctx=new Proxy({}, {get(target,key){
    if(key==='measureText')return ()=>({width:20});
    if(key==='createLinearGradient'||key==='createRadialGradient')return ()=>({addColorStop(){}});
    return target[key]??((...args)=>calls.push([key,...args,target.strokeStyle]));
  }});
  const underground=doc.props.find(p=>p.roadLayer===-1);
  drawWorld(ctx,doc,{roadLayer:-1,quality:0,showScenery:true,showMarkers:true});
  const lastRoad=calls.findLastIndex(c=>c[0]==='stroke'&&c.at(-1)==='#424c52');
  const lamp=calls.findIndex(([name,x,y])=>name==='translate'&&x===underground.x&&y===underground.y);
  const marker=calls.findIndex(([name,text])=>name==='fillText'&&text==='underground Contact');
  assert.ok(lastRoad>=0&&lamp>lastRoad&&marker>lamp,'underground artwork and contact render after pavement');
  assert.equal(calls.filter(([name,x,y])=>name==='translate'&&x===underground.x&&y===underground.y).length,1);
  assert.ok(!calls.some(([name,text])=>name==='fillText'&&text==='ground Contact'));
  assert.equal(calls.filter(([name,image])=>name==='drawImage'&&image?.src?.includes('Contract%20Contact.webp')).length,1,'one real contact thumbnail on underground grade');
  for(const p of doc.props.filter(p=>p.roadLayer===-1&&p.assetPath)){
    const at=calls.findIndex(([name,x,y])=>name==='translate'&&x===p.x&&y===p.y);
    assert.ok(at>lastRoad,'authored sprite is above underground pavement: '+p.name);
  }
  calls.length=0;
  drawWorld(ctx,doc,{roadLayer:0,quality:0});
  assert.ok(calls.some(([name,text])=>name==='fillText'&&text==='ground Contact'));
  assert.ok(!calls.some(([name,text])=>name==='fillText'&&text==='underground Contact'));
  assert.equal(calls.filter(([name,image])=>name==='drawImage'&&image?.src?.includes('Contract%20Contact.webp')).length,1,'one real contact thumbnail on surface grade');
});

test('same grade underground footprint joins open tunnel and meet area without joining other decks',()=>{
  const doc=normalizeWorld(JSON.parse(readFileSync(new URL('../../tests/fixtures/tunnel-branch.world.json',import.meta.url),'utf8')));
  const joins=buildRoadJunctions(doc.roads);
  assert.deepEqual(joins.map(j=>j.roads.slice().sort().join(',')).sort(),['road-0,road-1','road-1,road-2']);
  assert.ok(joins.every(j=>j.layer===-1));
});
