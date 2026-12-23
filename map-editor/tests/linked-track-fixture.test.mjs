import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {parseWorld,serializeWorld} from '../world-model.js';
import {buildRoadNetwork} from '../world-export.js';
import {sampleRoad,nearestOnPath} from '../world-geometry.js';

import {createWorld,normalizeWorld} from '../world-model.js';
const point=(x,y)=>({x,y}),pts=xy=>xy.map(([x,y])=>point(x,y));
const track=(id,name,xy)=>({id:'road-'+id,name,roadClass:'track',surface:'track',width:14,lanes:2,shoulder:1,smooth:true,markings:true,points:pts(xy)});
const roads=[
  track(0,'Tandem Outer Circuit',[[100,100],[720,100],[720,600],[100,600],[100,100]]),
  track(1,'Outer Drift Skidpad',[[180,350],[250,280],[320,350],[250,420],[180,350]]),
  track(2,'Inner Donut Ring',[[450,350],[520,280],[590,350],[520,420],[450,350]]),
  track(3,'Training Link',[[100,350],[180,350],[250,280],[450,350]]),
  track(4,'Technical S Transitions',[[350,100],[350,200],[400,250],[450,350]]),
  track(5,'Infield Reverse Transitions',[[520,420],[550,480],[600,530],[720,530]]),
  track(6,'Pit Lane',[[100,500],[250,500],[250,420]]),
  track(7,'Service Connector',[[320,350],[450,350]])];
const props=Array.from({length:5},(_,i)=>({id:'prop-'+i,type:'guardrail',name:'Rail',x:100+30*i,y:60,scale:1,rotation:0,assetId:'',guardrailWidth:.65,assetSize:[15,.65],guardrailPoints:[[0,0],[15,0]]}));
props.push({id:'prop-5',type:'garage',name:'Garage',x:50,y:50,scale:1,rotation:0,assetId:''},{id:'prop-6',type:'gas_station',name:'Fuel',x:60,y:70,scale:1,rotation:0,assetId:''});
const races=[0,1,2].map((i)=>({id:'race-'+i,name:'Practice '+i,mode:i?'sprint':'circuit',race_kind:i?'time_trial':'circuit',laps:1,checkpoint_radius:10,start_radius:8,time_limit:0,points:roads[i].points.slice(0,-1)}));
const doc=normalizeWorld({...createWorld({name:'Synthetic linked tracks',width:820,height:700,seed:48219,base:'city'}),customMap:true,roads,props,races,markers:[{id:'marker-0',type:'player_spawn',name:'Start',x:100,y:100,rotation:0,properties:{}}]});
test('Synthetic linked track layout stays an independent, editable Godot custom map',()=>{
  assert.equal(doc.format,'gdt.racing-world');
  assert.equal(doc.version,2);
  assert.equal(doc.customMap,true);
  assert.deepEqual(doc.world,{width:820,height:700,seed:48219,base:'city'});
  assert.equal(doc.roads.length,8);
  assert.equal(doc.races.length,3);
  assert.equal(doc.markers.filter(m=>m.type==='player_spawn').length,1);
  assert.deepEqual(parseWorld(serializeWorld(doc)),doc);
});

test('one tandem circuit, linked figure transitions, two donut practice circles',()=>{
  const names=doc.roads.map(r=>r.name);
  for(const wanted of ['Tandem Outer Circuit','Outer Drift Skidpad',
      'Inner Donut Ring','Training Link','Technical S Transitions',
      'Infield Reverse Transitions','Pit Lane']){
    assert.ok(names.includes(wanted),wanted);
  }
  assert.ok(doc.roads.filter(r=>r.roadClass==='track').length>=5);
  for(const title of ['Tandem Outer Circuit','Outer Drift Skidpad','Inner Donut Ring']){
    const r=doc.roads.find(r=>r.name===title);
    assert.deepEqual(r.points[0],r.points.at(-1));
    assert.ok(sampleRoad(r.points,r.smooth,9).length>r.points.length);
  }
});

test('browser road network covers all eight synthetic connected routes',()=>{
  const network=buildRoadNetwork(doc);
  assert.equal(network.format,'gdt.racing-road-network');
  assert.equal(network.roads.length,8);
  assert.ok(network.junctions.length>=4);
  assert.ok(network.connections.length>=7);
});

test('practice events and spawn are within actual drivable roads',()=>{
  const roadpaths=doc.roads.map(road=>({road,points:sampleRoad(road.points,road.smooth,6)}));
  for(const m of doc.markers.filter(m=>m.type==='player_spawn')){
    assert.ok(roadpaths.some(({road,points})=>nearestOnPath(m,points).distance<road.width/2-1));
  }
  for(const race of doc.races)for(const point of race.points){
    assert.ok(roadpaths.some(({road,points})=>nearestOnPath(point,points).distance<road.width/2),
      race.name+': '+JSON.stringify(point));
  }
  assert.ok(doc.races.some(r=>r.race_kind==='time_trial'));
  assert.ok(doc.races.some(r=>r.race_kind==='circuit'));
});

test('safety guardrails are editable paths with independently retained hitboxes',()=>{
  const barriers=doc.props.filter(p=>p.type==='guardrail');
  assert.equal(barriers.length,5);
  for(const p of barriers){
    assert.equal(p.assetId,'');
    assert.ok(p.guardrailPoints.length>=2);
    assert.equal(p.guardrailWidth,.65);
  }
  assert.ok(doc.props.some(p=>p.type==='garage'));
  assert.ok(doc.props.some(p=>p.type==='gas_station'));
});
