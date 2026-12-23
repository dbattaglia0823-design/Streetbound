// Render-only, directional pavement mouths. Never extend authored topology.
import {distance,pointSegment} from './world-geometry.js';
import {junctionLayer} from './world-road-elevation.js';
import {isLoose} from './world-road-priority.js';
const sub=(a,b)=>({x:a.x-b.x,y:a.y-b.y});
const dot=(a,b)=>a.x*b.x+a.y*b.y;
const cross=(a,b)=>a.x*b.y-a.y*b.x;
const add=(p,d,t)=>({x:p.x+d.x*t,y:p.y+d.y*t});
const normal=d=>({x:-d.y,y:d.x});
const unit=(a,b)=>{const d=sub(b,a),l=Math.hypot(d.x,d.y);return l>.0001?{x:d.x/l,y:d.y/l}:null;};
const nearest=(path,p)=>{
  let hit=null;
  for(let i=1;i<path.length;i++){
    const q=pointSegment(p,path[i-1],path[i]);
    if(!hit||q.distance<hit.distance)hit={...q,i};
  }
  return hit;
};
export function directionalArms(path,center,width,id){
  if(path.length<2)return [];
  const hit=nearest(path,center),origin={x:hit.x,y:hit.y};
  const arms=[];
  for(const step of [-1,1]){
    let i=step<0?hit.i-1:hit.i;
    while(i>=0&&i<path.length&&distance(origin,path[i])<.001)i+=step;
    if(i<0||i>=path.length)continue;
    const d=unit(origin,path[i]);
    if(d)arms.push({id,origin,d,width});
  }
  return arms;
}
export function compactMouth(input,{square=false,fixedStations=false}={}){
  const arms=input.filter(a=>a.width>0&&a.d&&Number.isFinite(a.origin.x)&&Number.isFinite(a.origin.y))
    .map(a=>({...a,n:normal(a.d),half:a.width/2,station:Math.max(0,a.station||0)}))
    .sort((a,b)=>Math.atan2(a.d.y,a.d.x)-Math.atan2(b.d.y,b.d.x));
  if(arms.length<2)return {polygon:[],curbs:[]};
  const margin=square?0:Math.min(1.25,...arms.map(a=>a.width*.12));
  const corners=[];let failed=false;
  for(let i=0;i<arms.length;i++){
    const a=arms[i],b=arms[(i+1)%arms.length],det=cross(a.d,b.d);
    const left=add(a.origin,a.n,a.half),right=add(b.origin,b.n,-b.half);
    let at=null,ta=0,tb=0;
    // Only the *adjacent outward rays* define this corner; not infinite strips.
    // For an obtuse/exterior gap, never use absolute cosine or a convex hull.
    if(det>.075){
      const delta=sub(right,left);
      ta=cross(delta,b.d)/det;tb=cross(delta,a.d)/det;
      const limit=Math.min(185,Math.max(a.width,b.width)*4);
      if(ta>=-1e-6&&tb>=-1e-6&&ta<=limit&&tb<=limit){
        at=add(left,a.d,ta);
      }
    }
    if(at&&fixedStations&&(ta>a.station+.001||tb>b.station+.001))at=null;
    if(det>1e-4&&!at)failed=true;
    if(at&&!fixedStations){a.station=Math.max(a.station,ta+margin);b.station=Math.max(b.station,tb+margin);}
    corners.push(at?{at,ta,tb}:null);
  }
  const polygon=[],curbs=[];
  for(let i=0;i<arms.length;i++){
    const a=arms[i],b=arms[(i+1)%arms.length],c=corners[i];
    const right=add(add(a.origin,a.d,a.station),a.n,-a.half);
    const left=add(add(a.origin,a.d,a.station),a.n,a.half);
    const nextRight=add(add(b.origin,b.d,b.station),b.n,-b.half);
    polygon.push(right,left);
    if(c){
      const localMargin=Math.min(margin,Math.max(0,a.station-c.ta),Math.max(0,b.station-c.tb));
      const l=add(c.at,a.d,localMargin),r=add(c.at,b.d,localMargin);
      const curve=[left,l];
      if(localMargin>0)for(let step=1;step<=5;step++){
        const t=step/5,u=1-t;
        curve.push({x:u*u*l.x+2*u*t*c.at.x+t*t*r.x,y:u*u*l.y+2*u*t*c.at.y+t*t*r.y});
      }else curve.push(c.at);
      curve.push(nextRight);
      polygon.push(...curve.slice(1,-1));
      curbs.push(curve);
    }else{
      // Straight seams and exterior corners don't add an artificial bulb.
      // An exterior gap follows the inner ribbon edges back to their starts.
      const l=add(a.origin,a.n,a.half),r=add(b.origin,b.n,-b.half);
      const curb=[left,l,r,nextRight];
      polygon.push(l,r);curbs.push(curb);
    }
  }
  // A crossed polygon cannot safely be used as an apron or an even-odd mask.
  for(let i=0;i<polygon.length;i++)for(let k=i+2;k<polygon.length;k++){
    if(i===0&&k===polygon.length-1)continue;
    const a=polygon[i],b=polygon[(i+1)%polygon.length],c=polygon[k],d=polygon[(k+1)%polygon.length];
    const u=sub(b,a),v=sub(d,c),det=cross(u,v);
    if(Math.abs(det)<1e-8)continue;
    const t=cross(sub(c,a),v)/det,w=cross(sub(c,a),u)/det;
    if(t>1e-6&&t<1-1e-6&&w>1e-6&&w<1-1e-6)failed=true;
  }
  return {polygon,curbs,failed};
}
export function savedCompactMouth(j){
  const arms=(j.approaches||[]).flatMap(a=>{
    if(!Array.isArray(a.p)||!Array.isArray(a.direction)||!a.width)return [];
    const mouth={x:a.p[0],y:a.p[1]},d=unit({x:0,y:0},{x:a.direction[0],y:a.direction[1]});
    if(!d||!Number.isFinite(mouth.x)||!Number.isFinite(mouth.y))return [];
    const station=Math.max(0,dot(sub(mouth,j.at),d));
    return [{origin:add(mouth,d,-station),d,width:a.width,station}];
  });
  return compactMouth(arms,{square:j.corner_style==='square',fixedStations:true});
}
// Only multi-arm track entrances receive compact ordinary corners; the two-arm
// transition geometry and all its original curb/paint stations stay authoritative.
// Build actual finite pavement rectangles from the same displayed centerlines
// and widths. Ignore uncertain grade spans, shoulder and circular cap overlap.
export function localRibbons(j,entries){
  const result=[],layer=j.layer??0,reach=Math.max(20,j.radius||40)+15;
  for(const {road,path} of entries){
    if(isLoose(road)||road.roadClass==='railway'||!j.roads.includes(road.id))continue;
    for(let i=1;i<path.length;i++){
      const a=path[i-1],b=path[i],d=unit(a,b);
      if(!d||pointSegment(j.at,a,b).distance>reach+road.width/2)continue;
      if(junctionLayer(road,a)!==layer||junctionLayer(road,b)!==layer)continue;
      result.push({id:road.id,a,b,d,n:normal(d),length:distance(a,b),half:road.width/2});
    }
  }
  return result;
}
function intervalInRibbon(a,b,r,padding=0){
  const half=r.half-padding;
  if(half<=0)return null;
  const v=sub(b,a),o=sub(a,r.a);
  let lo=0,hi=1;
  for(const [axis,min,max] of [[r.d,0,r.length],[r.n,-half,half]]){
    const origin=dot(o,axis),velocity=dot(v,axis);
    if(Math.abs(velocity)<1e-9){if(origin<min||origin>max)return null;continue;}
    const x=(min-origin)/velocity,y=(max-origin)/velocity;
    lo=Math.max(lo,Math.min(x,y));hi=Math.min(hi,Math.max(x,y));
    if(hi-lo<=1e-8)return null;
  }
  return [lo,hi];
}
export function confirmedRibbonOverlap(j,ribbons){
  if(j.roads.length<2)return false;
  const links=new Map(j.roads.map(id=>[id,new Set()]));
  for(let i=0;i<ribbons.length;i++)for(let k=i+1;k<ribbons.length;k++){
    const a=ribbons[i],b=ribbons[k];
    if(a.id===b.id||Math.abs(cross(a.d,b.d))<.15)continue;
    // Overlap must include a nonzero portion of one genuine centerline in
    // the other road's interior, not merely two touching shoulder corners.
    if(!intervalInRibbon(a.a,a.b,b,.1)&&!intervalInRibbon(b.a,b.b,a,.1))continue;
    links.get(a.id).add(b.id);links.get(b.id).add(a.id);
  }
  const seen=new Set(),stack=[j.roads[0]];
  while(stack.length){const id=stack.pop();if(seen.has(id))continue;seen.add(id);stack.push(...links.get(id));}
  return seen.size===j.roads.length;
}
export function exposedCurbRuns(curbs,ribbons){
  const runs=[];
  for(const curb of curbs)for(let i=1;i<curb.length;i++){
    const a=curb[i-1],b=curb[i],d=sub(b,a);
    if(distance(a,b)<1e-6)continue;
    // Keep the true pavement boundary itself: only clip deeply embedded runs.
    const intervals=ribbons.map(r=>intervalInRibbon(a,b,r,.15)).filter(Boolean).sort((a,b)=>a[0]-b[0]);
    let start=0;
    for(const [lo,hi] of intervals){
      if(lo>start+1e-6)runs.push([add(a,d,start),add(a,d,lo)]);
      start=Math.max(start,hi);
    }
    if(start<1-1e-6)runs.push([add(a,d,start),b]);
  }
  return runs;
}
function savedArmMasks(j){
  return (j.approaches||[]).flatMap(a=>{
    if(!Array.isArray(a.p)||!Array.isArray(a.direction)||!Number.isFinite(a.width))return [];
    const mouth={x:a.p[0],y:a.p[1]},d=unit({x:0,y:0},{x:a.direction[0],y:a.direction[1]});
    if(!d)return [];
    const n=normal(d),span=Math.max(0,dot(sub(mouth,j.at),d)),origin=add(mouth,d,-span),half=a.width/2+.35;
    return [{roads:[a.roadId||'road-'+a.road],polygon:[add(mouth,n,-half),add(mouth,n,half),add(origin,n,half),add(origin,n,-half)]}];
  });
}
export function savedJunctionShape(j,ribbons=[]){
  const track=j.track_access||j.kind==='track_access';
  const special=['roundabout','merge','lane_transition','bend'].some(kind=>j.control===kind||j.kind===kind)||
    (track&&(j.approaches||[]).length<3);
  const original={polygon:j.polygon||[],curbs:(j.curbs||[]).map(c=>c.map(p=>({x:p[0],y:p[1]})))};
  if(special)return original;
  const shape=savedCompactMouth(j);
  if(track&&shape.failed){
    // Real existing overlapping ribbons supply pavement; no old rounded
    // polygon and no invalid miter. Independent masks preserve exact stations.
    if(confirmedRibbonOverlap(j,ribbons))return {polygon:[],curbs:[],paintMasks:savedArmMasks(j),ribbonFallback:true};
    return original;
  }
  if(ribbons.length)shape.curbs=exposedCurbRuns(shape.curbs,ribbons);
  return shape;
}
// A connected cap is only flattened when the real terminating cross section
// safely joins a same-grade strip, or an exact opposed end seam. Close
// parallel roads, elevated crossings, and loose surface transitions are not joins.
export function connectedCaps(road,path,neighbors){
  if(isLoose(road)||path.length<2||distance(path[0],path.at(-1))<.001)return [false,false];
  return [0,path.length-1].map((i)=>{
    const p=path[i],inward=unit(p,path[i===0?1:i-1]),layer=junctionLayer(road,p);
    if(!inward||layer===null)return false;
    return neighbors.some(({road:other,path:q})=>{
      if(other.id===road.id||isLoose(other)||other.roadClass==='railway'||q.length<2)return false;
      const hit=nearest(q,p);
      if(!hit||hit.distance>other.width/2+.01||junctionLayer(other,hit)!==layer)return false;
      const tangent=unit(q[hit.i-1],q[hit.i]);
      for(const k of [0,q.length-1]){
        if(distance(p,q[k])>.02)continue;
        const d=unit(q[k],q[k===0?1:k-1]);
        if(d&&dot(inward,d)<-.985)return true;
      }
      if(!tangent||Math.abs(cross(inward,tangent))<.27)return false;
      const n=normal(inward),edge=[add(p,n,-road.width/2),add(p,n,road.width/2)];
      // No gap at a cut: both extremities are genuinely inside the other strip.
      return edge.every(e=>{
        const h=nearest(q,e);
        if(!h||h.distance>other.width/2+.01||junctionLayer(other,h)!==layer)return false;
        const a=q[h.i-1],b=q[h.i],d=unit(a,b);
        return d&&dot(sub(e,a),d)>=-.01&&dot(sub(e,b),d)<=.01;
      });
    });
  });
}
