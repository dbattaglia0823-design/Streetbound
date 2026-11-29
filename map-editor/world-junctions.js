/**
 * Derived, editable-road-safe junctions. v2 world JSON remains unchanged.
 * Detects centerline crosses, T-junction endpoints touching another road's
 * entire paved footprint, and endpoint joins. Parallel nearby streets are not
 * silently connected just because their wide shoulders touch.
 */
import {clamp,distance,pointSegment,roadIntersections,sampleRoad} from './world-geometry.js';
import {junctionLayer} from './world-road-elevation.js';
import {pavedVsLoose,denseRoadPath} from './world-road-priority.js';
const gridSize=160,MAX_WIDTH=160,MAX_SHOULDER=16;
const junctionCache=new WeakMap();
const gridKey=(x,y)=>x+','+y;
const norm=v=>Math.hypot(v.x,v.y)||1;
const unit=(a,b)=>{const n=norm({x:b.x-a.x,y:b.y-a.y});return {x:(b.x-a.x)/n,y:(b.y-a.y)/n};};
const dot=(a,b)=>a.x*b.x+a.y*b.y;
const cross=(a,b)=>a.x*b.y-a.y*b.x;
const bounds=(seg,extra=0)=>({
  minX:Math.min(seg.a.x,seg.b.x)-extra,maxX:Math.max(seg.a.x,seg.b.x)+extra,
  minY:Math.min(seg.a.y,seg.b.y)-extra,maxY:Math.max(seg.a.y,seg.b.y)+extra
});
const cells=b=>{
  const keys=[];
  for(let x=Math.floor(b.minX/gridSize);x<=Math.floor(b.maxX/gridSize);x++)
    for(let y=Math.floor(b.minY/gridSize);y<=Math.floor(b.maxY/gridSize);y++)keys.push(gridKey(x,y));
  return keys;
};
function roadSegmentIndex(roads){
  const grid=new Map(),paths=new Map();
  roads.forEach(road=>{
    const path=denseRoadPath(road,18);
    paths.set(road.id,path);
    for(let i=1;i<path.length;i++){
      const a=path[i-1],b=path[i];
      if(distance(a,b)<1e-6)continue;
      const segment={a,b,road,tangent:unit(a,b)};
      for(const key of cells(bounds(segment))){
        if(!grid.has(key))grid.set(key,[]);
        grid.get(key).push(segment);
      }
    }
  });
  return {grid,paths};
}
function candidates(index,p,radius){
  const found=new Set();
  const area={minX:p.x-radius,minY:p.y-radius,maxX:p.x+radius,maxY:p.y+radius};
  for(const k of cells(area))for(const s of index.grid.get(k)||[])found.add(s);
  return found;
}
function tangentAt(index,road,p){
  let best=null;
  const search=Math.max(250,road.width*4);
  for(const s of candidates(index,p,search)){
    if(s.road!==road)continue;
    const hit=pointSegment(p,s.a,s.b);
    if(!best||hit.distance<best.distance)best={distance:hit.distance,tangent:s.tangent};
  }
  if(best)return best.tangent;
  const pts=index.paths.get(road.id)||road.points;
  return unit(pts[0],pts[1]);
}
function convexHull(points){
  const sorted=points.slice().sort((a,b)=>a.x-b.x||a.y-b.y);
  const product=(o,a,b)=>(a.x-o.x)*(b.y-o.y)-(a.y-o.y)*(b.x-o.x);
  const lower=[],upper=[];
  for(const p of sorted){
    while(lower.length>=2&&product(lower.at(-2),lower.at(-1),p)<=0)lower.pop();
    lower.push(p);
  }
  for(let i=sorted.length-1;i>=0;i--){
    const p=sorted[i];
    while(upper.length>=2&&product(upper.at(-2),upper.at(-1),p)<=0)upper.pop();
    upper.push(p);
  }
  lower.pop();upper.pop();
  return [...lower,...upper];
}
function polygonFor(j,index,byId){
  const involved=j.roads.map(id=>byId.get(id)).filter(Boolean);
  const center={x:j.x,y:j.y};
  const corners=[],roadsInfo=[];
  for(const road of involved){
    const tangent=tangentAt(index,road,center);
    roadsInfo.push({id:road.id,roadClass:road.roadClass,markings:road.markings,
      width:road.width,shoulder:road.shoulder,tangent,
      normal:{x:-tangent.y,y:tangent.x},lanes:road.lanes,surface:road.surface});
  }
  // The corners of the union of each pair of intersecting road strips form
  // a true pavement-shaped, bevelled junction instead of a circular blob.
  for(let i=0;i<roadsInfo.length;i++)for(let k=i+1;k<roadsInfo.length;k++){
    const a=roadsInfo[i],b=roadsInfo[k],det=cross(a.normal,b.normal);
    if(Math.abs(det)<.22)continue; // Collinear joins use the fallback apron.
    const aw=a.width/2+2.5,bw=b.width/2+2.5;
    const limit=Math.min(185,Math.max(a.width,b.width)*2+22);
    for(const sa of [-1,1])for(const sb of [-1,1]){
      const va=sa*aw,vb=sb*bw;
      const x=(va*b.normal.y-a.normal.y*vb)/det;
      const y=(a.normal.x*vb-va*b.normal.x)/det;
      const length=Math.hypot(x,y),factor=Math.min(1,limit/(length||1));
      corners.push({x:center.x+x*factor,y:center.y+y*factor});
    }
  }
  if(corners.length<3){
    const width=Math.max(20,...roadsInfo.map(x=>x.width));
    const radius=width*.62+6,segments=12;
    for(let i=0;i<segments;i++){
      const angle=i*Math.PI*2/segments;
      corners.push({x:j.x+Math.cos(angle)*radius,y:j.y+Math.sin(angle)*radius});
    }
  }
  // Match the dominant roadway rather than allowing object ordering to control
  // the visible asphalt color across crossings.
  const priority=r=>(r.surface==='track'?2:r.surface==='concrete'?3:r.surface==='asphalt'?4:1);
  const dominant=roadsInfo.slice().sort((a,b)=>priority(b)-priority(a)||b.width-a.width)[0];
  return {...j,kind:j.kind||'crossing',polygon:convexHull(corners),approaches:roadsInfo,
    surface:dominant?.surface||'asphalt',width:Math.max(...roadsInfo.map(r=>r.width)),
    radius:Math.max(...corners.map(p=>distance(p,center)))};
}
const keyPair=roads=>roads.slice().sort().join(':');
const isStreet=road=>['street','service'].includes(road.roadClass);
/** Returns a stable, deterministic set of merged intersection nodes. */
export function buildRoadJunctions(roads){
  if(!Array.isArray(roads)||!roads.length)return [];
  // Alleyways are access strips, not controlled intersection artwork.
  if(roads.some(r=>['railway','alley'].includes(r.roadClass)))return buildRoadJunctions(roads.filter(r=>!['railway','alley'].includes(r.roadClass)));
  const cached=junctionCache.get(roads);
  if(cached)return cached;
  const index=roadSegmentIndex(roads),byId=new Map(roads.map(r=>[r.id,r]));
  const raw=roadIntersections(roads)
    .filter(j=>!pavedVsLoose(byId.get(j.roads[0]),byId.get(j.roads[1])))
    .map(j=>({...j,kind:'crossing',layer:junctionLayer(byId.get(j.roads[0]),j)}))
    .filter(j=>j.layer!==null&&j.layer===junctionLayer(byId.get(j.roads[1]),j));
  const byPair=new Map();
  for(const j of raw){
    const pair=keyPair(j.roads);
    if(!byPair.has(pair))byPair.set(pair,[]);
    byPair.get(pair).push(j);
  }
  // Add endpoints close enough for the two road footprints to physically
  // overlap, including T junctions that stop before reaching the centerline.
  // Suppress side-by-side lanes, whose shoulders may touch but do not join.
  for(const road of roads){
    const path=index.paths.get(road.id);
    if(!path||path.length<2)continue;
    for(const [p,ownTangent] of [[path[0],unit(path[0],path[1])],
      [path.at(-1),unit(path.at(-2),path.at(-1))]]){
      const bestByRoad=new Map(),layer=junctionLayer(road,p);
      for(const s of candidates(index,p,MAX_WIDTH+MAX_SHOULDER*2+24)){
        if(s.road.id===road.id || pavedVsLoose(road,s.road))continue;
        const hit=pointSegment(p,s.a,s.b);
        const other=s.road,ends=index.paths.get(other.id);
        const isEnd=distance(p,ends[0])<=20||distance(p,ends.at(-1))<=20;
        const overlap=road.width/2+road.shoulder+other.width/2+other.shoulder+4;
        const angle=Math.abs(cross(ownTangent,s.tangent));
        if(hit.distance>overlap||(!isEnd&&angle<.27))continue;
        if(layer===null||layer!==junctionLayer(other,hit))continue;
        if((road.elevation||other.elevation)&&hit.distance>.12)continue;
        const prev=bestByRoad.get(other.id);
        if(!prev||hit.distance<prev.distance)
          bestByRoad.set(other.id,{x:(p.x+hit.x)/2,y:(p.y+hit.y)/2,roadId:other.id,
            distance:hit.distance,kind:isEnd?'endpoint':'tee'});
      }
      for(const hit of bestByRoad.values()){
        const pair=keyPair([road.id,hit.roadId]);
        const existing=byPair.get(pair)||[];
        const maxClose=Math.max(20,Math.min(road.width,byId.get(hit.roadId).width)*.65);
        if(existing.some(j=>distance(j,hit)<maxClose))continue;
        const j={x:hit.x,y:hit.y,roads:[road.id,hit.roadId],kind:hit.kind,layer};
        raw.push(j);existing.push(j);byPair.set(pair,existing);
      }
    }
  }
  // Paved streets whose edges physically intersect but centerlines narrowly
  // miss also receive a real junction apron. Parallel neighboring lanes
  // stay separate; only angled overlaps are navigable merges.
  const examined=new Set();
  for(const road of roads){
    if(road.surface==='dirt'||road.surface==='gravel')continue;
    const path=index.paths.get(road.id);
    for(let i=1;i<path.length;i++){
      const a=path[i-1],b=path[i],mid={x:(a.x+b.x)*.5,y:(a.y+b.y)*.5};
      const here=unit(a,b);
      for(const other of candidates(index,mid,MAX_WIDTH+MAX_SHOULDER*2)){
        if(other.road===road || pavedVsLoose(road,other.road) ||
          other.road.surface==='dirt'||other.road.surface==='gravel')continue;
        const pair=keyPair([road.id,other.road.id]);
        const segmentKey=pair+':'+Math.floor(mid.x/12)+':'+Math.floor(mid.y/12);
        if(examined.has(segmentKey))continue;
        if(Math.abs(cross(here,other.tangent))<.29)continue;
        const candidates2=[pointSegment(a,other.a,other.b),pointSegment(b,other.a,other.b)];
        const pOther=pointSegment(other.a,a,b),qOther=pointSegment(other.b,a,b);
        const nearest=[
          {p:a,q:candidates2[0],d:candidates2[0].distance},
          {p:b,q:candidates2[1],d:candidates2[1].distance},
          {p:other.a,q:pOther,d:pOther.distance},
          {p:other.b,q:qOther,d:qOther.distance}
        ].sort((x,y)=>x.d-y.d)[0];
        const overlap=road.width*.5+other.road.width*.5;
        if(nearest.d>overlap*.88||road.elevation||other.road.elevation)continue;
        const layer=0;
        const at={x:(nearest.p.x+nearest.q.x)*.5,y:(nearest.p.y+nearest.q.y)*.5};
        const prior=byPair.get(pair)||[];
        const separation=Math.max(24,Math.max(road.width,other.road.width)*1.15);
        if(prior.some(node=>distance(node,at)<separation))continue;
        examined.add(segmentKey);
        const joint={...at,roads:[road.id,other.road.id],kind:'overlap',layer};
        raw.push(joint);prior.push(joint);byPair.set(pair,prior);
      }
    }
  }
  // Combine nodes from several road pairs when their paving meets at one
  // physical junction. Nearby but separated junctions retain separate IDs.
  const nodes=[];
  for(const rawNode of raw){
    const threshold=Math.max(12,Math.min(...rawNode.roads.map(id=>byId.get(id)?.width||24))*.47);
    const nearby=nodes.find(j=>j.layer===rawNode.layer&&distance(j,rawNode)<=threshold);
    if(!nearby){
      nodes.push({x:rawNode.x,y:rawNode.y,roads:rawNode.roads.slice(),
        kind:rawNode.kind,layer:rawNode.layer,_count:1});
    }else{
      const n=nearby._count;
      nearby.x=(nearby.x*n+rawNode.x)/(n+1);
      nearby.y=(nearby.y*n+rawNode.y)/(n+1);
      nearby._count++;
      for(const id of rawNode.roads)if(!nearby.roads.includes(id))nearby.roads.push(id);
      if(rawNode.kind==='crossing'||rawNode.kind==='overlap')nearby.kind='crossing';
      else if(rawNode.kind==='tee'&&nearby.kind==='endpoint')nearby.kind='tee';
    }
  }
  const detailed=nodes.map(j=>{
    // Label explicit ramp-end merges separately from conventional intersections.
    const ramp=j.roads.map(id=>byId.get(id)).find(r=>r&&!(r.roadClass==='onramp'&&r.lanes===2)&&[
      [r.points[0],r.junctionStart??'auto'],
      [r.points.at(-1),(!r.junctionEnd||r.junctionEnd==='auto')&&r.roadClass==='onramp'?'merge':r.junctionEnd??'auto']
    ].some(([p,mode])=>mode==='merge'&&distance(p,j)<Math.max(12,r.width)));
    if(ramp&&j.roads.length<=3){
      j.kind='merge';
    }
    if(!ramp&&j.roads.length===2){
      const pair=j.roads.map(id=>byId.get(id)),outward=pair.map(r=>{
        const start=distance(r.points[0],j),end=distance(r.points.at(-1),j);
        if(Math.min(start,end)>.5)return null;
        return start<end?unit(r.points[0],r.points[1]):unit(r.points.at(-1),r.points.at(-2));
      });
      if(outward.every(Boolean)&&dot(outward[0],outward[1])<-.94&&
        pair.every(r=>['city','highway','country','mountain'].includes(r.roadClass)&&['asphalt','concrete'].includes(r.surface))&&
        Math.max(2,pair[0].lanes)!==Math.max(2,pair[1].lanes))j.kind='lane_transition';
    }
    const involved=j.roads.map(id=>byId.get(id));
    const minor=j.kind!=='merge'&&involved.some(isStreet)&&involved.some(r=>!isStreet(r));
    const square=minor||involved.some(r=>r.junctionStyle==='square'||[[r.points[0],r.junctionStart],[r.points.at(-1),r.junctionEnd]].some(([p,mode])=>mode==='square'&&distance(p,j)<.5));
    if(minor)j.kind='street_access';
    const junction=polygonFor(j,index,byId);
    if(minor){junction.street_access=true;junction.control='priority';}
    if(square)junction.corner_style='square';
    if(minor)for(const arm of junction.approaches)arm.control=isStreet(arm)?'stop':'none';
    delete junction._count;
    junction.roads.sort();
    junction.id='junction-'+Math.round(junction.x*100)+'-'+Math.round(junction.y*100)+(junction.layer?'@'+junction.layer:'');
    if(!junction.layer)delete junction.layer;
    return junction;
  }).sort((a,b)=>a.x-b.x||a.y-b.y);
  junctionCache.set(roads,detailed);
  return detailed;
}
