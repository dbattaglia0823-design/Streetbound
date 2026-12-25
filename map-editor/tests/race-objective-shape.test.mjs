import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createWorld,normalizeWorld,serializeWorld,parseWorld} from '../world-model.js';
import {normalizeRaceShape,rectangleRaceShape,transformRaceShape,formatRaceShape,parseRaceShape,drawRaceObjectiveShapes} from '../race-objective-shape.js';

const cases=JSON.parse(readFileSync(new URL('../../tests/fixtures/race-objective-shapes.json',import.meta.url),'utf8'));
for(const row of cases)test('Shape contract: '+row.name,()=>{
  const evaluate=()=>normalizeRaceShape(row.shape,row.center,row.world.width,row.world.height);
  if(row.valid)assert.deepEqual(evaluate(),row.shape);
  else assert.throws(evaluate);
});
test('Non-finite numeric values are rejected even before serialization',()=>{
  const p={x:100,y:100};
  assert.throws(()=>normalizeRaceShape([[NaN,-4],[8,-4],[8,4],[-8,4]],p,600,600));
  assert.throws(()=>normalizeRaceShape([[Infinity,-4],[8,-4],[8,4],[-8,4]],p,600,600));
  assert.throws(()=>normalizeRaceShape(cases[0].shape,{x:NaN,y:100},600,600));
});
test('Legacy circles, concave and elevated polygons survive browser save/import unchanged',()=>{
  const race={id:'race-test-shape',name:'Shape trial',mode:'sprint',
    points:[{x:100,y:100,shape:cases[0].shape},{x:200,y:100,road_layer:1,shape:cases[2].shape},{x:300,y:100}],
    player_start:{x:100,y:90,rotation:0},enemy_starts:[]};
  const before={...createWorld(),races:[race]};
  const after=parseWorld(serializeWorld(normalizeWorld(before))).races[0];
  assert.deepEqual(after.points,race.points);
  assert(!Object.hasOwn(after.points[2],'shape'));
  assert.deepEqual(after.player_start,race.player_start);
  const invalid=structuredClone(before);invalid.races[0].points[0].shape=[];
  assert.throws(()=>normalizeWorld(invalid));
  invalid.races[0].points[0].shape=null;
  assert.throws(()=>normalizeWorld(invalid));
});
test('Rectangle, rotate, resize and multiline vertex entry use real local offsets',()=>{
  const box=rectangleRaceShape(12,8,0);
  assert.deepEqual(box,[[-6,-4],[6,-4],[6,4],[-6,4]]);
  assert.deepEqual(parseRaceShape(formatRaceShape(box)),box);
  const rotated=transformRaceShape(box,1,90);
  assert(Math.abs(rotated[0][0]-4)<1e-8&&Math.abs(rotated[0][1]+6)<1e-8);
  assert.deepEqual(transformRaceShape(box,2,0),[[-12,-8],[12,-8],[12,8],[-12,8]]);
  assert.throws(()=>transformRaceShape(box,0,0));
  assert.throws(()=>parseRaceShape('6, 4'));
});
test('Map display uses the exact world polygon and real radius for legacy circle',()=>{
  const calls=[];
  const ctx=new Proxy({}, {get:(_,key)=>(...args)=>calls.push([key,...args]),set:()=>true});
  drawRaceObjectiveShapes(ctx,{mode:'sprint',start_radius:8,checkpoint_radius:16,points:[{x:100,y:100,shape:[[-6,-4],[6,-4],[6,4],[-6,4]]},{x:300,y:100}]},0,1);
  assert(calls.some(row=>row[0]==='moveTo'&&row[1]===94&&row[2]===96));
  assert(calls.some(row=>row[0]==='lineTo'&&row[1]===106&&row[2]===104));
  assert(calls.some(row=>row[0]==='arc'&&row[1]===300&&row[2]===100&&row[3]===16));
});
