import {readFileSync} from 'node:fs';
import {test} from 'node:test';
import {strict as assert} from 'node:assert';
import {normalizeWorld} from '../world-model.js';
import {updateRaceSettings} from '../event-authoring.js';
import {drawRaceSignup} from '../race-objective-shape.js';
const raw=JSON.parse(readFileSync(new URL('../../tests/fixtures/race-signup.world.json',import.meta.url),'utf8'));
test('three independent signup spots preserve identical real race grids through source roundtrip',()=>{
  const world=normalizeWorld(raw);
  assert.deepEqual(world.races.map(r=>r.signup),raw.races.map(r=>r.signup));
  for(const r of world.races){assert.deepEqual(r.points,world.races[0].points);assert.deepEqual(r.player_start,world.races[0].player_start);}
  const moved=normalizeWorld(updateRaceSettings(world,'race-0',{signup:{x:142.63,y:189.22,radius:5,road_layer:-1}}));
  assert.equal(moved.races[0].signup.x,142.63);
  assert.deepEqual(moved.races[0].points,world.races[0].points);
  assert.deepEqual(moved.races[0].player_start,world.races[0].player_start);
  assert.deepEqual(normalizeWorld(JSON.parse(JSON.stringify(moved))).races,moved.races);
  const cleared=normalizeWorld(updateRaceSettings(moved,'race-0',{signup:undefined}));
  assert.ok(!Object.hasOwn(cleared.races[0],'signup'));
  for(const signup of [null,{x:-1,y:200},{x:10,y:200,radius:31},{x:10,y:200,road_layer:3}]){
    assert.throws(()=>normalizeWorld(updateRaceSettings(world,'race-0',{signup})),/signup/i);
  }
});
test('signup icon and shape draw on correct physical level only',()=>{
  const calls=[];
  const ctx=new Proxy({}, {get(target,key){return target[key]??((...args)=>calls.push([key,...args]));}});
  const world=normalizeWorld(raw);
  for(const r of world.races)drawRaceSignup(ctx,r,true,1,0);
  assert.equal(calls.length,0);
  for(const r of world.races)drawRaceSignup(ctx,r,true,1,-1);
  assert.deepEqual(calls.filter(c=>c[0]==='fillText').map(c=>c[1]),['Muscle Cars','Supercars','Hypercars']);
});
