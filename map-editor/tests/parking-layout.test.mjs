import test from 'node:test';
import assert from 'node:assert/strict';
import {parkingLayout} from '../parking-layout.js';
const lot={size:[42,28],stall_width:3.2,stall_direction:'vertical'};
test('real metre-size banks hug external curbs and leave the enlarged center aisle',()=>{
  const bays=parkingLayout(lot);
  assert.equal(bays.length,18);
  assert.ok(bays.some(b=>b.corners[1][1]===-13));
  assert.ok(bays.some(b=>b.corners[1][1]===13));
  for(const b of bays)assert.ok(Math.abs(Math.hypot(b.corners[0][0]-b.corners[1][0],b.corners[0][1]-b.corners[1][1])-7.4)<1e-8);
});
test('12.94 m lot keeps the single bank opposite the actual inlet, leaving a transverse throat',()=>{
  const bays=parkingLayout({size:[56.58,12.94],stall_direction:'vertical',road_access:{side:2,entry:[0,-6.47],road:[0,-16],outward:[0,-1]}});
  assert.ok(bays.length>=4);
  assert.ok(bays.every(b=>Math.abs(b.corners[1][1]-5.97)<1e-8));
  assert.ok(bays.every(b=>b.corners.every(([x])=>Math.abs(x)>=4-1e-8)));
});
test('solid footprint and maneuvering aisle obstacles each exclude exactly the unavailable bay',()=>{
  const before=parkingLayout(lot),b=before[0],x=(b.corners[0][0]+b.corners[3][0])/2;
  for(const y of [-10,-4]){
    const polygon=[[x-.5,y-.5],[x+.5,y-.5],[x+.5,y+.5],[x-.5,y+.5]];
    const after=parkingLayout({...lot,stall_blockers:[polygon]});
    assert.ok(after.length<before.length);
    assert.ok(!after.some(a=>a.row===b.row&&a.column===b.column));
  }
});

test('short commercial parcel retains its two compact banks with a straight entry aisle',()=>{
  const bays=parkingLayout({size:[21,18],stall_direction:'horizontal',stall_width:3.2,road_access:{side:2,entry:[0,-9],road:[0,-20],outward:[0,-1]}});
  assert.equal(bays.length,10);
  assert.ok(bays.every(b=>Math.abs(Math.hypot(b.corners[0][0]-b.corners[1][0],b.corners[0][1]-b.corners[1][1])-5.5)<1e-8));
});
