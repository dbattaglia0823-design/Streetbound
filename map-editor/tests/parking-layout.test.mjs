import test from 'node:test';
import assert from 'node:assert/strict';
import {parkingLayout} from '../parking-layout.js';
import {authoredParking} from '../world-renderer.js';
const lot={size:[42,28],stall_width:3.2,stall_direction:'vertical'};
test('real metre-size banks hug external curbs and leave the enlarged center aisle',()=>{
  const bays=parkingLayout(lot);
  assert.equal(bays.length,26);
  assert.ok(Math.min(...bays.flatMap(b=>b.corners.map(p=>p[0])))<-19);
  assert.ok(Math.max(...bays.flatMap(b=>b.corners.map(p=>p[0])))>19);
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

test('parking preview remains conservative before art loads and refreshes on opaque-roof availability',()=>{
  const originalImage=globalThis.Image,originalDocument=globalThis.document;
  let image;
  globalThis.Image=class {constructor(){image=this;this.complete=false;this.naturalWidth=0;this.naturalHeight=0;}};
  globalThis.document={dispatchEvent(){},createElement(){
    const canvas={width:0,height:0,getContext(){return {drawImage(){},getImageData(){
      const data=new Uint8ClampedArray(canvas.width*canvas.height*4);
      for(let y=0;y<canvas.height;y++)for(let x=36;x<124;x++)data[(y*canvas.width+x)*4+3]=255;
      return {data};
    }}}};
    return canvas;
  }};
  try{
    const p={type:'parking',id:'parking',x:100,y:100,rotation:0,scale:1,assetSize:[46,28],stallWidth:3.2,stallDirection:'horizontal'};
    const building={type:'building',id:'roof',x:67,y:100,rotation:180,scale:1,assetId:'project-'+'7'.repeat(24),assetPath:'Map Building Assets/Buildings/Skyscraper/Skyscraper2.png',assetSize:[27,27],assetCollision:'solid'};
    const doc={roads:[],props:[p,building],assets:[]};
    const before=authoredParking(p,doc);
    const nominalRight=Math.max(...before.stall_blockers[0].map(point=>point[0]));
    assert.ok(nominalRight>-23);
    assert.equal(authoredParking(p,doc),before,'same document and image revision should use cache');
    image.complete=true;image.naturalWidth=160;image.naturalHeight=160;image.onload();
    const after=authoredParking(p,doc);
    const actualRight=Math.max(...after.stall_blockers[0].map(point=>point[0]));
    assert.ok(actualRight<-23);
    assert.notEqual(before,after);
    assert.ok(parkingLayout(after).length>parkingLayout(before).length);
  }finally{
    if(originalImage===undefined)delete globalThis.Image;else globalThis.Image=originalImage;
    if(originalDocument===undefined)delete globalThis.document;else globalThis.document=originalDocument;
  }
});

test('occupied authored vehicle bays retain paint, but permanent solid geometry still excludes',()=>{
  const p={type:'parking',id:'park',x:100,y:100,rotation:28,scale:1,assetSize:[42,28],stallWidth:3.2,stallDirection:'vertical'};
  const base=parkingLayout(authoredParking(p,{roads:[],props:[p],assets:[]}));
  const bay=base[0], local=bay.corners.reduce((sum,q)=>[sum[0]+q[0]/4,sum[1]+q[1]/4],[0,0]),angle=p.rotation*Math.PI/180;
  const car={id:'car',type:'decorative_vehicle',x:100+local[0]*Math.cos(angle)-local[1]*Math.sin(angle),y:100+local[0]*Math.sin(angle)+local[1]*Math.cos(angle),rotation:p.rotation,assetSize:[2.45,5.5],assetCollision:'solid'};
  const occupied=JSON.parse(JSON.stringify({roads:[],props:[p,car,{...car,id:'parked',type:'parked_car'}],assets:[]}));
  assert.deepEqual(parkingLayout(authoredParking(occupied.props[0],occupied)),base);
  const fixed=JSON.parse(JSON.stringify(occupied));
  fixed.props.push({...car,id:'wall',type:'barrier',assetSize:[2,2]});
  assert.ok(parkingLayout(authoredParking(fixed.props[0],fixed)).length<base.length);
});
test('multiple banks and off-axis entry keep a real six metre turning connection',()=>{
  const lot={size:[60,52],stall_width:3.2,stall_direction:'vertical',road_access:{side:0,entry:[-30,-18],road:[-38,-18],outward:[-1,0]}};
  const bays=parkingLayout(lot);
  assert.ok(bays.length>0&&bays.every(b=>b.corners.every(p=>p[0]>=-24-1e-8)));
  assert.ok(Math.max(...bays.flatMap(b=>b.corners.map(p=>p[0])))>27);
});
