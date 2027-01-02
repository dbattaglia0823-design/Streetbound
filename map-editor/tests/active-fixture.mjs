import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
import {parseWorld} from '../world-model.js';
const root=new URL('../../',import.meta.url);
export const manifest=JSON.parse(readFileSync(new URL('worlds/active-world.json',root),'utf8'));
export const archive=()=>JSON.parse(readFileSync(new URL(manifest.archive.replace(/^res:\/\//,''),root),'utf8'));
export const authored=()=>parseWorld(readFileSync(new URL(manifest.source.replace(/^res:\/\//,''),root),'utf8'));

// Each source road has one original anchor record even when a tunnel or
// ramp expands into several connected compiled road sections.
export function assertAuthoredRoadParity(source,raw){
  const groups=new Map();
  for(const [index,part] of raw.roads.entries()){
    assert.equal(part.id,index);
    const origin=part.editor_grade_source_id??index;
    assert.ok(Number.isInteger(origin)&&origin>=0&&origin<source.roads.length);
    if(!groups.has(origin))groups.set(origin,[]);
    groups.get(origin).push(part);
  }
  assert.equal(groups.size,source.roads.length);
  for(const [i,road] of source.roads.entries()){
    const parts=groups.get(i);
    assert.equal(parts[0].id,i);
    assert.deepEqual(road.points,(parts[0].editor_grade_source?.anchors??parts[0].anchors).map(([x,y])=>({x,y})));
    for(let j=1;j<parts.length;j++){
      const a=parts[j-1],b=parts[j];
      assert.equal(a.end,b.start);
      const last=a.points.at(-1),first=b.points[0];
      assert.ok(Math.hypot(last[0]-first[0],last[1]-first[1])<.005);
    }
  }
}
