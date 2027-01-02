import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
import {parseWorld,serializeWorld} from '../world-model.js';
import {buildRoadNetwork} from '../world-export.js';

import {authored,archive,assertAuthoredRoadParity} from './active-fixture.mjs';

test('published custom map survives full browser import/export without losing native customMap',()=>{
  const map=authored();
  assert.equal(map.format,'gdt.racing-world');
  assert.equal(map.version,2);
  assert.equal(map.customMap,true);
  assert.deepEqual([map.world.width,map.world.height],archive().size);
  assertAuthoredRoadParity(map,archive());
  assert.equal(map.races.length,archive().editor_races.length);
  assert.ok(map.roads.length>=20&&map.races.length>=3);
  assert.equal(map.markers.filter(p=>p.type==='player_spawn').length,1);
  assert.ok(map.props.length>=300);
  const reloaded=parseWorld(serializeWorld(map));
  assert.deepEqual(reloaded,map);
});

test('dense preset roads form a valid traffic network',()=>{
  const map=authored();
  const network=buildRoadNetwork(map);
  assert.equal(network.format,'gdt.racing-road-network');
  assert.equal(network.roads.length,map.roads.length);
  assert.ok(network.junctions.length>=10);
});

test('guardrail remains independent of roads',()=>{
  const map=authored();
  const rails=map.props.filter(p=>p.type==='guardrail');
  assert.ok(rails.length>0);
  assert.ok(rails.every(r=>r.guardrailWidth>=.35&&r.guardrailWidth<=2.5));
  assert.ok(rails[0].guardrailPoints.length>=2);
  assert.equal(map.roads.some(r=>r.id==='prop-'+rails[0].id),false);
});

test('original bundled Testing Map remains a reproducible historical fixture',()=>{
  const map=parseWorld(readFileSync(new URL('../../worlds/published/source-8cc1cb9d88a1457b9b53.world.json',import.meta.url),'utf8'));
  const raw=JSON.parse(readFileSync(new URL('../../worlds/published/world-8cc1cb9d88a1457b9b53.world.json',import.meta.url),'utf8'));
  assert.equal(map.world.width,1500);assert.equal(map.world.height,1200);
  assert.equal(map.roads.length,29);assert.equal(map.races.length,3);
  assertAuthoredRoadParity(map,raw);
  assert.deepEqual(parseWorld(serializeWorld(map)),map);
});
