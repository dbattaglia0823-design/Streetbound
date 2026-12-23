import test from 'node:test';
import assert from 'node:assert/strict';
import {compactMouth,directionalArms,connectedCaps,savedCompactMouth,savedJunctionShape,localRibbons,confirmedRibbonOverlap,exposedCurbRuns} from '../world-junction-shape.js';
import {buildRoadJunctions} from '../world-junctions.js';
import {boundsOf,pointInPolygon} from '../world-geometry.js';
const p=(x,y)=>({x,y});
const road=(id,width,points,extra={})=>({id,width,points,shoulder:1,roadClass:'city',surface:'asphalt',markings:true,lanes:2,smooth:false,...extra});
const main=road('main',30,[p(-100,0),p(100,0)]);
const branch=road('branch',8,[p(0,100),p(0,0)]);
const shape=(roads,square=false)=>compactMouth(roads.flatMap(r=>directionalArms(r.points,p(0,0),r.width,r.id)),{square});
test('T mask bounds track each arm width, not dominant broad radius',()=>{
  const a=shape([main,branch]),b=boundsOf(a.polygon);
  assert.ok(b.maxX<=5&&b.minX>=-5);
  assert.ok(b.maxY<=16&&b.minY>=-15);
  assert.ok(!pointInPolygon(p(10,10),a.polygon));
  assert.ok(pointInPolygon(p(0,12),a.polygon));
  const square=shape([main,branch],true);
  assert.equal(boundsOf(square.polygon).maxX,4);
  assert.equal(boundsOf(square.polygon).maxY,15);
});
test('X and angled T keep angular geometry instead of a broad convex apron',()=>{
  const x=shape([main,road('x',8,[p(0,-100),p(0,100)])],true);
  assert.deepEqual(boundsOf(x.polygon),{minX:-4,maxX:4,minY:-15,maxY:15});
  const angled=shape([main,road('a',8,[p(0,0),p(60,80)])],true);
  assert.ok(boundsOf(angled.polygon).maxY<=20.00001);
  assert.ok(!pointInPolygon(p(-9,12),angled.polygon));
  assert.ok(angled.curbs.every(c=>c.every(v=>Number.isFinite(v.x)&&Number.isFinite(v.y))));
});
test('butt caps only on genuine physical joins; untouched free ends remain round',()=>{
  const neighbors=r=>[{road:r,path:r.points}];
  assert.deepEqual(connectedCaps(branch,branch.points,neighbors(main)),[false,true]);
  assert.deepEqual(connectedCaps(main,main.points,neighbors(branch)),[false,false]);
  const alley={...branch,roadClass:'alley'};
  assert.deepEqual(connectedCaps(alley,alley.points,neighbors(main)),[false,true]);
  assert.equal(buildRoadJunctions([main,alley]).length,0);
  const bridge={...main,elevation:{start_layer:1,end_layer:1}};
  assert.deepEqual(connectedCaps(branch,branch.points,neighbors(bridge)),[false,false]);
  const parallel=road('parallel',8,[p(-100,5),p(100,5)]);
  assert.deepEqual(connectedCaps(parallel,parallel.points,neighbors(main)),[false,false]);
  assert.equal(buildRoadJunctions([main,parallel]).length,0);
  const seam=road('seam',30,[p(100,0),p(200,0)]);
  assert.deepEqual(connectedCaps(main,main.points,neighbors(seam)),[false,true]);
});
test('saved approach stations stay put but curb rounds only at true corner',()=>{
  const j={at:p(0,0),approaches:[
    {p:[21,0],direction:[1,0],width:30},{p:[-21,0],direction:[-1,0],width:30},
    {p:[0,21],direction:[0,1],width:8}]};
  const a=savedCompactMouth(j);
  assert.ok(a.polygon.some(p=>p.x===21&&p.y===15));
  assert.ok(a.curbs.some(c=>c.some(p=>p.x<=5&&p.x>=4&&p.y<=16&&p.y>=15)));
  assert.ok(!pointInPolygon(p(10,18),a.polygon),'no former flared corner land');
  assert.equal(j.approaches[0].p[0],21);
});

test('multi-arm track entrance uses compact curb while two-arm transitions retain exact saved geometry',()=>{
  const approaches=[{p:[21,0],direction:[1,0],width:30},{p:[-21,0],direction:[-1,0],width:30},
    {p:[0,21],direction:[0,1],width:8}];
  const j={at:p(0,0),track_access:true,approaches,polygon:[p(-30,-30),p(30,-30),p(30,30),p(-30,30)],curbs:[[[-30,0],[30,0]]]};
  const compact=savedJunctionShape(j);
  assert.ok(!pointInPolygon(p(10,18),compact.polygon));
  for(const a of approaches){
    const n=p(-a.direction[1],a.direction[0]);
    for(const side of [-1,1])assert.ok(compact.polygon.some(v=>Math.hypot(v.x-a.p[0]-n.x*a.width/2*side,v.y-a.p[1]-n.y*a.width/2*side)<1e-8),'unchanged paint-stop cross-section');
  }
  const transition=savedJunctionShape({...j,approaches:approaches.slice(0,2)});
  assert.deepEqual(transition.polygon,j.polygon);
  assert.deepEqual(transition.curbs,[[p(-30,0),p(30,0)]]);
});

test('invalid acute multi-arm track mouth keeps real overlapping pavement and exact independent paint masks',()=>{
  const j={at:p(0,0),radius:30,roads:['road-0','road-1'],track_access:true,
    approaches:[{road:0,p:[4,0],direction:[1,0],width:16},{road:0,p:[-4,0],direction:[-1,0],width:16},
      {road:1,p:[3,1.5],direction:[2/Math.sqrt(5),1/Math.sqrt(5)],width:8}],
    polygon:[p(-30,-30),p(30,-30),p(30,30),p(-30,30)]};
  const a=road('road-0',16,[p(-100,0),p(100,0)],{roadClass:'track'}),b=road('road-1',8,[p(0,0),p(100,50)]);
  const ribbons=localRibbons(j,[{road:a,path:a.points},{road:b,path:b.points}]);
  assert.equal(confirmedRibbonOverlap(j,ribbons),true);
  const shape=savedJunctionShape(j,ribbons);
  assert.equal(shape.ribbonFallback,true);
  assert.deepEqual(shape.polygon,[]);
  assert.equal(shape.paintMasks.length,3);
  assert.deepEqual(shape.paintMasks[0].polygon.slice(0,2).map(p=>p.x),[4,4]);
  assert.deepEqual(savedJunctionShape(j,localRibbons(j,[{road:a,path:a.points},{road:{...b,elevation:{start_layer:1,end_layer:1}},path:b.points}])).polygon,j.polygon);
});
test('embedded short terminal curb is removed while exposed boundary survives',()=>{
  const main=road('road-0',16.1,[p(-30,0),p(30,0)]);
  const j={at:p(0,0),roads:['road-0'],radius:15};
  const ribbons=localRibbons(j,[{road:main,path:main.points}]);
  const runs=exposedCurbRuns([[p(-4,1.43),p(4,1.43)],[p(-4,8.05),p(4,8.05)],[p(0,0),p(0,12)]],ribbons);
  assert.equal(runs.length,2);
  assert.deepEqual(runs[0],[p(-4,8.05),p(4,8.05)]);
  assert.ok(runs[1][0].y>=7.9&&runs[1][0].y<8);
  assert.equal(runs[1][1].y,12);
});
