/** Metre-space counterpart of ParkingAccess.stall_layout. Keep source and
 * published previews independent of canvas zoom and lot rotation. */
const add=(a,b)=>[a[0]+b[0],a[1]+b[1]],mul=(a,k)=>[a[0]*k,a[1]*k],dot=(a,b)=>a[0]*b[0]+a[1]*b[1];
const at=(along,across,x,y)=>add(mul(along,x),mul(across,y));
const cross=(a,b,c)=>(b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0]);
function intersects(a,b,c,d){
  const ab=cross(a,b,c),ac=cross(a,b,d),cd=cross(c,d,a),ce=cross(c,d,b);
  return ab*ac<0&&cd*ce<0;
}
function inside(p,poly){
  let yes=false;
  for(let i=0,j=poly.length-1;i<poly.length;j=i++){
    const a=poly[i],b=poly[j];
    if((a[1]>p[1])!==(b[1]>p[1])&&p[0]<(b[0]-a[0])*(p[1]-a[1])/(b[1]-a[1])+a[0])yes=!yes;
  }
  return yes;
}
function overlap(a,b){
  return a.some(p=>inside(p,b))||b.some(p=>inside(p,a))||
    a.some((p,i)=>b.some((q,j)=>intersects(p,a[(i+1)%a.length],q,b[(j+1)%b.length])));
}
function contained(poly,outline){
  return poly.every(p=>inside(p,outline))&&!outline.some((a,i)=>poly.some((b,j)=>intersects(a,outline[(i+1)%outline.length],b,poly[(j+1)%poly.length])));
}
export function parkingOutline(prop){
  const [w,h]=prop.size;
  return prop.parking_outline?.length>=3?prop.parking_outline.map(([x,y])=>[x*w,y*h]):
    [[-w/2,-h/2],[w/2,-h/2],[w/2,h/2],[-w/2,h/2]];
}
export function parkingLayout(prop){
  const [w,h]=prop.size,outline=parkingOutline(prop),access=prop.road_access;
  const axis=prop.stall_direction==='horizontal'?[1,0]:prop.stall_direction==='vertical'?[0,1]:
    access?access.side>=2?[1,0]:[0,1]:w>=h?[0,1]:[1,0];
  const along=[axis[1],-axis[0]],length=Math.abs(along[0])*w+Math.abs(along[1])*h,breadth=Math.abs(axis[0])*w+Math.abs(axis[1])*h;
  const width=Math.min(5.2,Math.max(2.6,prop.stall_width??3)),margin=length>=12+width*2?6:1;
  const cols=Math.min(120,Math.max(0,Math.floor((length-2*margin)/width)));
  const inset=breadth<13.5?.5:1,usable=breadth-2*inset,depth=width>=3.199&&usable>=13.4&&Math.floor(usable/20.8)>=Math.floor(usable/17)?7.4:5.5,module=2*depth+6,pairs=Math.min(30,Math.max(0,Math.floor(usable/module)));
  const single=pairs===0&&usable>=depth+6;
  if(!cols||(!pairs&&!single))return [];
  const first=-breadth/2+inset,last=breadth/2-inset,gap=Math.max(0,usable-pairs*module)/Math.max(1,pairs-1);
  const reserve=access&&Math.abs(dot(access.outward,axis))>=Math.abs(dot(access.outward,along));
  const station=access?dot(access.entry,along):0,entryAcross=access?dot(access.outward,axis):0,entryAlong=access?dot(access.outward,along):0;
  const result=[],blockers=prop.stall_blockers??[],throat=Math.min(10,Math.max(5.5,prop.entrance_width??8));
  for(let row=0;row<(single?1:pairs*2);row++){
    const low=single?entryAcross>=0:row%2===0,bank=Math.floor(row/2);
    const head=single||pairs===1?low?first:last:first+bank*(module+gap)+(low?0:module);
    const direction=low?1:-1,open=head+direction*depth,aisle=open+direction*6;
    for(let column=0;column<cols;column++){
      const x=-cols*width/2+column*width;
      if(reserve&&Math.abs(x+width/2-station)<(throat+width)/2)continue;
      if(pairs>1&&!reserve&&entryAlong<-.5&&x< -length/2+6)continue;
      if(pairs>1&&!reserve&&entryAlong>.5&&x+width>length/2-6)continue;
      const a=at(along,axis,x,open),b=at(along,axis,x,head),c=at(along,axis,x+width,head),d=at(along,axis,x+width,open);
      const corners=[a,b,c,d],aisleCorners=[a,d,at(along,axis,x+width,aisle),at(along,axis,x,aisle)];
      if(!contained(corners,outline)||!contained(aisleCorners,outline)||blockers.some(p=>overlap(p,corners)||overlap(p,aisleCorners)))continue;
      result.push({corners,row,column});
    }
  }
  return result;
}
export function drawParking(ctx,prop){
  const outline=parkingOutline(prop);
  ctx.fillStyle='#464f52';ctx.beginPath();outline.forEach((p,i)=>i?ctx.lineTo(...p):ctx.moveTo(...p));ctx.closePath();ctx.fill();
  ctx.strokeStyle='#aaa89f';ctx.lineWidth=.25;ctx.stroke();
  if(prop.road_access){
    const {entry,road,outward}=prop.road_access,normal=[-outward[1],outward[0]],half=Math.min(10,Math.max(5.5,prop.entrance_width??8))/2,inner=add(entry,mul(outward,-2));
    const points=[add(inner,mul(normal,-half)),add(inner,mul(normal,half)),add(road,mul(normal,half)),add(road,mul(normal,-half))];
    ctx.beginPath();points.forEach((p,i)=>i?ctx.lineTo(...p):ctx.moveTo(...p));ctx.closePath();ctx.fill();
  }
  ctx.strokeStyle='#d6d5ce';ctx.lineWidth=.12;ctx.beginPath();
  const drawn=new Set();
  for(const {corners} of parkingLayout(prop))for(let i=0;i<3;i++){
    const a=corners[i],b=corners[i+1],key=[a,b].map(p=>p.map(n=>Math.round(n*1000)).join(',')).sort().join(':');
    if(drawn.has(key))continue;drawn.add(key);ctx.moveTo(...a);ctx.lineTo(...b);
  }
  ctx.stroke();
}
