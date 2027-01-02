import {roadJumpPreview} from './world-road-jump.js';
import {roadElevation,roadsOnLayer} from './world-road-elevation.js';
import {boundsOf,clamp,distance,pointInPolygon,sampleRoad,scatterPoints,stringSeed,seeded} from './world-geometry.js';
import {connectedCaps,savedJunctionShape,localRibbons} from './world-junction-shape.js';
import {buildRoadJunctions} from './world-junctions.js';
import {roadPieces,isLoose,denseRoadPath} from './world-road-priority.js';
import {getEntity} from './world-model.js';
import {projectArtwork} from './world-project-assets.js';
import {textureTerrain,textureTerrainRect} from './world-terrain-materials.js';
import {BASE_SIZE,drawStandaloneArt,drawGameVectorProp,gameArtKind,drawRuntimeScenery,drawRuntimeExpansion,drawRuntimeTerrain,drawNative} from './runtime-preview.js';
import {roadInsertCandidate,regionInsertCandidate} from './world-edit-tools.js';
import {bridgesForDocument,drawBridge} from './world-road-bridges.js';
import {isMountainBarrier,drawMountainRegion} from './world-mountain-barriers.js';
import {drawParking} from './parking-layout.js';
import {parkingRoadPlacement,parkingRoadBlockers} from './world-road-placement.js';
import {drawJunctionFixtures} from './world-junction-fixtures.js';

/** Original illustrated vector preview. The map data contains geometry, not artwork copies. */
export const BIOME_COLORS={
  grass:'#728e61',forest:'#456d50',mountain:'#838578',rock:'#9e9580',
  beach:'#d9c28d',ocean:'#417f9a',lake:'#5b9aa9',city:'#95958b',desert:'#bd9e71',farmland:'#9b9d68',dirt:'#795b3d',gravel:'#827e70',asphalt:'#737776'
};
export const ROAD_COLORS={asphalt:'#454e54',concrete:'#777a7c',dirt:'#a18359',gravel:'#888476',sand:'#d1b77e',track:'#454e54'};
/** Real Godot baked terrain colors. World Forge's standalone demo palette is
 * intentionally different and must not recolor the selected game-map shoreline. */
export const GAME_BIOME_COLORS={
  grass:'#a3b789',forest:'#718d70',mountain:'#9baba0',rock:'#9e9580',
  beach:'#e3d4aa',ocean:'#82b5b5',lake:'#82b5b5',city:'#b1b6a0',
  desert:'#bd9e71',farmland:'#b4bd8a',dirt:'#795b3d',gravel:'#827e70',asphalt:'#737776'
};
const stroke=(ctx,points,closed=false)=>{
  if(!points?.length)return;
  ctx.beginPath();ctx.moveTo(points[0].x,points[0].y);
  for(let i=1;i<points.length;i++)ctx.lineTo(points[i].x,points[i].y);
  if(closed)ctx.closePath();
};
const circle=(ctx,x,y,r,color)=>{
  ctx.beginPath();ctx.arc(x,y,r,0,Math.PI*2);ctx.fillStyle=color;ctx.fill();
};
const rect=(ctx,x,y,w,h,color)=>{ctx.fillStyle=color;ctx.fillRect(x,y,w,h);};
const expand=(a,n)=>({minX:a.minX-n,minY:a.minY-n,maxX:a.maxX+n,maxY:a.maxY+n});
const visible=(a,b)=>!b||a.maxX>=b.minX&&a.minX<=b.maxX&&a.maxY>=b.minY&&a.minY<=b.maxY;
const decoCache=new WeakMap();
const spriteCache=new Map();
let spriteRevision=0;
function getSprite(asset){
  if(!asset)return null;
  const cached=spriteCache.get(asset.id);
  if(cached&&cached.src===asset.src)return cached.image;
  const image=new Image();
  image.onload=()=>{spriteRevision++;document.dispatchEvent(new Event('gdt-world-asset-ready'));};
  spriteCache.set(asset.id,{image,src:asset.src});
  image.src=asset.src;
  return image;
}
const visibleSpriteBoundsCache=new Map();
/** Cached, normalized opaque pixels of the actual project art. The source
 * canvas (and saved footprint) never gets resized. Only picking/selection
 * outlines use these bounds, with faint drop-shadow alpha ignored.
 */
export function projectVisibleImageBounds(project){
  if(!project||typeof document==='undefined')return null;
  const img=getSprite(project);
  if(!img?.complete||!img.naturalWidth||!img.naturalHeight)return null;
  const key=project.id+'|'+project.src+'|'+JSON.stringify(project.region||[]);
  if(visibleSpriteBoundsCache.has(key))return visibleSpriteBoundsCache.get(key);
  const [sx,sy,sw,sh]=project.region||[0,0,img.naturalWidth,img.naturalHeight];
  if(sw<1||sh<1)return null;
  const maxSide=160,ratio=Math.min(1,maxSide/Math.max(sw,sh));
  const width=Math.max(1,Math.round(sw*ratio)),height=Math.max(1,Math.round(sh*ratio));
  let bounds=null;
  try{
    const canvas=document.createElement('canvas');
    canvas.width=width;canvas.height=height;
    const painter=canvas.getContext('2d',{willReadFrequently:true});
    if(!painter)return null;
    painter.drawImage(img,sx,sy,sw,sh,0,0,width,height);
    const pixels=painter.getImageData(0,0,width,height).data;
    let minX=width,minY=height,maxX=-1,maxY=-1;
    for(let y=0;y<height;y++)for(let x=0;x<width;x++){
      if(pixels[(y*width+x)*4+3]<46)continue;
      minX=Math.min(minX,x);minY=Math.min(minY,y);
      maxX=Math.max(maxX,x);maxY=Math.max(maxY,y);
    }
    if(maxX>=0){
      const left=Math.max(0,minX-1),top=Math.max(0,minY-1);
      const right=Math.min(width,maxX+2),bottom=Math.min(height,maxY+2);
      bounds={x:left/width,y:top/height,width:(right-left)/width,height:(bottom-top)/height};
    }
  }catch{
    // Older webviews or unavailable pixel data fall back to the full image.
  }
  visibleSpriteBoundsCache.set(key,bounds);
  return bounds;
}
function regionDetails(region,seed){
  const existing=decoCache.get(region);
  if(existing)return existing;
  const extent=boundsOf(region.points),area=(extent.maxX-extent.minX)*(extent.maxY-extent.minY);
  const count=clamp(Math.round(area/3000),65,390);
  const dots=scatterPoints(region.points,count,stringSeed(region.id+seed));
  decoCache.set(region,dots);
  return dots;
}
function drawRuntimeEditedRegion(ctx,region,bounds,sourceTerrain=null){
  // Editing a shoreline must retain the real game's colors and avoid the
  // stylized water-edge strokes used by standalone World Forge examples.
  if(!visible(boundsOf(region.points),bounds))return;
  stroke(ctx,region.points,true);
  const originalBiome=sourceTerrain?.kind==='water'?'lake':
    sourceTerrain?.kind==='town'?'grass':sourceTerrain?.kind;
  const sourceColor=sourceTerrain?.color;
  ctx.fillStyle=originalBiome===region.biome&&/^[0-9a-f]{6}$/i.test(sourceColor||'')
    ? '#'+sourceColor:GAME_BIOME_COLORS[region.biome]||GAME_BIOME_COLORS.grass;
  ctx.fill();
  textureTerrain(ctx,region.biome);
}
function drawRegion(ctx,region,seed,quality,bounds){
  const a=boundsOf(region.points);
  if(!visible(a,bounds))return;
  stroke(ctx,region.points,true);
  ctx.fillStyle=BIOME_COLORS[region.biome]||BIOME_COLORS.grass;ctx.fill();
  if(textureTerrain(ctx,region.biome))return;
  if(region.biome==='ocean'||region.biome==='lake'){
    stroke(ctx,region.points,true);
    ctx.strokeStyle=region.biome==='ocean'?'#acd9cb':'#b6d7c0';ctx.lineWidth=12;ctx.globalAlpha=.5;ctx.stroke();
    ctx.lineWidth=34;ctx.globalAlpha=.15;ctx.stroke();ctx.globalAlpha=1;
  }
  if(region.biome==='beach'){
    stroke(ctx,region.points,true);ctx.lineWidth=7;ctx.strokeStyle='#f1dfac';ctx.stroke();
  }
  if(quality===0)return;
  ctx.save();stroke(ctx,region.points,true);ctx.clip();
  const dots=regionDetails(region,seed),rand=seeded(stringSeed(seed+'-'+region.id+'-decor'));
  for(let i=0;i<dots.length;i++){
    const p=dots[i];if(bounds && !visible({minX:p.x,minY:p.y,maxX:p.x,maxY:p.y},bounds))continue;
    const r=2+rand()*7;
    if(region.biome==='ocean'||region.biome==='lake'){
      ctx.strokeStyle=i%3?'#b4dfde75':'#23658855';ctx.lineWidth=.9+rand()*1.9;
      ctx.beginPath();ctx.moveTo(p.x-8,p.y);ctx.quadraticCurveTo(p.x,p.y-4,p.x+6+rand()*8,p.y);ctx.stroke();
    }else if(region.biome==='mountain'||region.biome==='rock'){
      ctx.fillStyle=i%2?'#e2d7bd55':'#3b414044';
      ctx.beginPath();ctx.moveTo(p.x-2*r,p.y+r);ctx.lineTo(p.x+1*r,p.y-r);ctx.lineTo(p.x+2*r,p.y+2*r);ctx.closePath();ctx.fill();
      if(i%7===0){
        ctx.strokeStyle='#e7e4cd55';ctx.lineWidth=1.8;
        ctx.beginPath();ctx.moveTo(p.x-25,p.y+8);ctx.bezierCurveTo(p.x-12,p.y-6,p.x+15,p.y-9,p.x+30,p.y+3);ctx.stroke();
      }
    }else if(region.biome==='city'){
      rect(ctx,p.x,p.y,r*2,2,'#e0dfd014');
    }else{
      ctx.fillStyle=i%2?'#274d3c38':'#e4d6a03d';
      ctx.beginPath();ctx.ellipse(p.x,p.y,r*1.2,r*.4,rand()*Math.PI,0,Math.PI*2);ctx.fill();
    }
  }
  ctx.restore();
}
function drawRoadStroke(ctx,points,width,color,dash=[],cap='round'){
  if(points.length<2)return;
  const partial=Array.isArray(cap);
  ctx.lineJoin='round';ctx.lineCap=partial?'butt':cap;ctx.lineWidth=width;ctx.strokeStyle=color;
  ctx.setLineDash(dash);stroke(ctx,points);ctx.stroke();ctx.setLineDash([]);
  if(partial){
    // Only the exterior semicircle, not a second translucent disk over the strip.
    for(const [i,near,flat] of [[0,1,cap[0]],[points.length-1,points.length-2,cap[1]]]){
      if(flat)continue;
      const p=points[i],q=points[near],angle=Math.atan2(p.y-q.y,p.x-q.x);
      ctx.beginPath();ctx.arc(p.x,p.y,width/2,angle-Math.PI/2,angle+Math.PI/2);
      ctx.closePath();ctx.fillStyle=color;ctx.fill();
    }
  }
}
function traceOffset(points,offset){
  const output=[];
  for(let i=0;i<points.length;i++){
    const prev=points[Math.max(i-1,0)],next=points[Math.min(i+1,points.length-1)];
    const dx=next.x-prev.x,dy=next.y-prev.y,len=Math.hypot(dx,dy)||1;
    output.push({x:points[i].x-dy/len*offset,y:points[i].y+dx/len*offset});
  }
  return output;
}
function drawRoadBase(ctx,road,points,gameSurface=false,caps=null){
  if(road.roadClass==="railway")return;
  const w=road.width,s=road.shoulder,cap=isLoose(road)?'butt':caps?.some(Boolean)?caps:'round';
  if(road.roadClass==='alley'&&!isLoose(road)){
    drawRoadStroke(ctx,points,w+.5,'#77736b',[],cap);
    drawRoadStroke(ctx,points,w,'#454e54',[],cap);
    return;
  }
  drawRoadStroke(ctx,points,w+s*2,road.surface==='sand'?'#b59a65':road.surface==='dirt'?'#baa27a':road.surface==='gravel'?'#a99f8a':'#96958a',[],cap);
  drawRoadStroke(ctx,points,w+3,isLoose(road)?'#796d56bb':'#242a2e99',[],cap);
  // The playable coast draws asphalt in #58656c. Keep its paved mouths
  // and centerlines the same color to avoid visible overlay patches.
  const pavement=gameSurface&&road.surface==='asphalt'?'#454e54':ROAD_COLORS[road.surface];
  drawRoadStroke(ctx,points,w,pavement,[],cap);
  // Kerbs belong to the junction-clipped markings pass, not the pavement.
  if(road.roadClass==='mountain'&&w>22){
    drawRoadStroke(ctx,traceOffset(points,w/2+s+5),2.6,'#c3b19a');
  }
}
function drawRoadLines(ctx,road,points){
  if(['alley','railway'].includes(road.roadClass)||['dirt','gravel','sand'].includes(road.surface))return;
  const w=road.width;
  if(road.roadClass==='track'||road.surface==='track'){
    for(const side of [-1,1]){
      const kerb=traceOffset(points,side*(w/2-.5));
      drawRoadStroke(ctx,kerb,1,'#f3f1e7',[],'butt');
      drawRoadStroke(ctx,kerb,1,'#cf3438',[3,3],'butt');
      drawRoadStroke(ctx,traceOffset(points,side*(w/2-1.15)),.15,'#eeeade',[],'butt');
    }
    return;
  }
  for(const line of roadMarkingPlan(road))
    drawRoadStroke(ctx,traceOffset(points,line.offset),line.width,line.color,line.dash,'butt');
}
export function roadMarkingPlan(road){
  if(['alley','street','service','track'].includes(road.roadClass)||['dirt','gravel','sand','track'].includes(road.surface)||!road.markings)return [];
  const w=road.width,ramp=road.roadClass==='onramp'&&road.lanes===1,count=ramp?1:Math.max(2,Math.min(6,road.lanes));
  const forward=ramp?1:Math.max(1,Math.floor(count/2)),reverse=count-forward,laneWidth=w/count;
  const divider=(reverse-forward)*laneWidth/2,fast=['highway','arterial','onramp'].includes(road.roadClass);
  const lines=[],width=fast ? .15 : .12,dash=[3,fast?9:6],yellow='#e5be65',white='#eeeae0';
  const add=(offset,color,pattern=[])=>lines.push({offset,color,width,dash:pattern});
  if(forward&&reverse){
    if(['highway','arterial','mountain'].includes(road.roadClass)){
      add(divider-.175,yellow);add(divider+.175,yellow);
    }else add(divider,yellow,dash);
  }
  for(const [dir,n] of [[1,forward],[-1,reverse]])for(let lane=1;lane<n;lane++)
    add(divider+dir*laneWidth*lane,white,dash);
  add(-w/2+.35,ramp?yellow:white);add(w/2-.35,white);
  return lines;
}
// Source edits replace the roads array; the existing geometry and layer caches
// use this same identity contract. Panning, zooming and the minimap share it.
const roadRenderPlans=new WeakMap();
export function roadRenderPlan(roads){
  let plan=roadRenderPlans.get(roads);
  if(plan)return plan;
  const order=[...roads].sort((a,b)=>(a.drawOrder??0)-(b.drawOrder??0)||Number(isLoose(b))-Number(isLoose(a)));
  const byId=new Map(),roadBounds=new Map(),groups=new Map();
  for(const road of order){
    byId.set(road.id,road);
    roadBounds.set(road.id,expand(boundsOf(road.points),road.width/2+20));
    const key=road.drawOrder??0;
    if(!groups.has(key))groups.set(key,[]);
    groups.get(key).push(road);
  }
  plan={order,byId,roadBounds,groups,capPlans:new Map()};
  roadRenderPlans.set(roads,plan);
  return plan;
}
function drawRoads(ctx,roads,bounds,options){
  // A shared derived surface plan drives preview AND road-network export.
  // Clipped dirt/gravel sections are drawn before paved roads regardless of
  // creation order, preventing the loose shoulders covering asphalt.
  const pieces=roadPieces(roads);
  const {order,byId,roadBounds,groups,capPlans}=roadRenderPlan(roads);
  const previewKey=options?.runtimePreview||null;
  if(!capPlans.has(previewKey))capPlans.set(previewKey,new WeakMap());
  const capPlan=capPlans.get(previewKey);
  // A road can be drawn in several passes. Resolve its baked/live path once per frame.
  const pathCache=new Map();
  const resolvePaths=road=>{
    if(road.roadClass==='railway')return [denseRoadPath(road)];
    const baked=options?.runtimePreview?.roads?.get(road.id);
    // Render the precise Godot-baked centerline until the user changes any
    // control point or surface. Edited roads immediately use the live spline.
    if(!baked||isLoose(road)||road.points.length!==baked.anchors.length||
      Math.abs(road.width-baked.width)>.001 ||
      road.surface.toUpperCase()!==baked.surface ||
      !road.points.every((p,i)=>Math.abs(p.x-baked.anchors[i][0])<.005&&
        Math.abs(p.y-baked.anchors[i][1])<.005))
      return pieces.get(road.id)||[];
    return [baked.points];
  };
  const displayPaths=road=>{
    if(!pathCache.has(road.id))pathCache.set(road.id,resolvePaths(road));
    return pathCache.get(road.id);
  };
  const showWaterBridges=options.roadLayer===undefined||options.roadLayer==='all'||options.roadLayer===0;
  const bridges=options.doc&&showWaterBridges?bridgesForDocument(options.doc,options.runtimePreview):[];
  for(const bridge of bridges)if(visible(expand(boundsOf(bridge.points),bridge.width+8),bounds))drawBridge(ctx,bridge,0);
  // Erase continuous center/edge markings at crossing mouths, as in the
  // game's clipped road-paint pass. A clip mask is NOT drawn as a junction
  // shape: asphalt is the real overlap of road strokes rendered above.
  const allJunctions=options?.junctions===false?[]:buildRoadJunctions(roads);
  const junctions=allJunctions.filter(j=>j.kind!=='endpoint'&&j.roads.length>=2);
  // Use the same authoritative mouths for saved pavement and lane/track paint.
  // A live approximation is never stacked on top of an unchanged saved mouth.
  const saved=[];
  if(options?.junctions!==false && options?.runtimePreview?.junctions){
    const preview=options.runtimePreview;
    const unchangedCache=new Map();
    const isUnchanged=id=>{
      const road=byId.get(id);
      const baked=preview.roads.get(id);
      return Boolean(road&&baked&&road.points.length===baked.anchors.length&&
        Math.abs(road.width-baked.width)<.001 &&
        road.surface.toUpperCase()===baked.surface &&
        (road.junctionStyle??'rounded')===(baked.junctionStyle??'rounded') &&
        (road.junctionStart??'auto')===(baked.junctionStart??'auto') &&
        (road.junctionEnd??'auto')===(baked.junctionEnd??'auto') &&
        ['street','service'].includes(road.roadClass)===baked.street_access &&
        road.points.every((p,i)=>Math.abs(p.x-baked.anchors[i][0])<.005&&
          Math.abs(p.y-baked.anchors[i][1])<.005));
    };
    const unchanged=id=>{
      if(!unchangedCache.has(id))unchangedCache.set(id,isUnchanged(id));
      return unchangedCache.get(id);
    };
    for(const j of preview.junctions){
      const streetCount=j.roads.filter(id=>['street','service'].includes(byId.get(id)?.roadClass)).length;
      if(streetCount>0&&streetCount<j.roads.length&&!j.street_access)continue;
      if(j.alley_access||j.roads.some(id=>byId.get(id)?.roadClass==='alley')||
        !j.roads.length||!j.roads.every(unchanged))continue;
      const ribbons=localRibbons(j,j.roads.flatMap(id=>{
        const road=byId.get(id);
        return road?displayPaths(road).map(path=>({road,path})):[];
      }));
      const shape=savedJunctionShape(j,ribbons);
      if(shape.polygon.length>=3||shape.paintMasks?.length)saved.push({j,shape,roads:j.roads,x:j.at.x,y:j.at.y,
        polygon:shape.polygon,radius:Math.max(j.radius,...shape.polygon.map(p=>distance(p,j.at)))});
    }
  }
  const matchesSaved=j=>saved.some(m=>j.roads.length===m.roads.length&&j.roads.every(id=>m.roads.includes(id))&&distance(j,m)<=Math.max(12,Math.min(24,m.radius)));
  const masks=[...junctions.filter(j=>!matchesSaved(j)),...saved.flatMap(m=>
    m.shape.paintMasks?m.shape.paintMasks.map(mask=>({...m,...mask})): [m])];
  // Railway beds and ties are beneath road pavement at level crossings.
  for(const road of order){
    if(road.roadClass!=="railway"||!visible(roadBounds.get(road.id),bounds))continue;
    for(const path of displayPaths(road)){
      drawRoadStroke(ctx,path,road.width,"#625b50");
      drawRoadStroke(ctx,path,Math.min(road.width,4.2),"#888176");
      drawRoadStroke(ctx,path,2.6,"#51433a",[.25,.35],"butt");
    }
  }
  // Within a draw-order group preserve the default pavement/markings passes.
  // Higher groups paint their entire pavement over lower groups' markings.
  for(const group of groups.values()){
    for(const road of group){
      if(!visible(roadBounds.get(road.id),bounds))continue;
      for(const path of displayPaths(road)){
        if(options?.junctions!==false&&!capPlan.has(path)){
          const ends=[path[0],path.at(-1)].filter(Boolean);
          const neighbors=order.filter(other=>other!==road&&ends.some(p=>{
          const b=roadBounds.get(other.id);
          return p.x>=b.minX&&p.x<=b.maxX&&p.y>=b.minY&&p.y<=b.maxY;
        })).flatMap(other=>displayPaths(other).map(path=>({road:other,path})));
          capPlan.set(path,connectedCaps(road,path,neighbors));
        }
        const caps=options?.junctions===false?null:capPlan.get(path);
        drawRoadBase(ctx,road,path,Boolean(options?.runtimePreview),caps);
      }
    }
    for(const road of group){
      if(!visible(roadBounds.get(road.id),bounds))continue;
      ctx.save();
      // Intersect exclusions one at a time: overlapping mouths cannot toggle
      // paint back on, and unrelated roads (including other elevations) retain it.
      for(const j of masks){
        if(!j.roads.includes(road.id)||j.polygon?.length<3||
          !visible({minX:j.x-j.radius,minY:j.y-j.radius,maxX:j.x+j.radius,maxY:j.y+j.radius},bounds))continue;
        const b=bounds||{minX:-10000,minY:-10000,maxX:30000,maxY:30000};
        ctx.beginPath();
        ctx.rect(b.minX-300,b.minY-300,b.maxX-b.minX+600,b.maxY-b.minY+600);
        ctx.moveTo(j.polygon[0].x,j.polygon[0].y);
        for(const p of j.polygon.slice(1))ctx.lineTo(p.x,p.y);
        ctx.closePath();ctx.clip('evenodd');
      }
      for(const path of displayPaths(road))drawRoadLines(ctx,road,path);
      ctx.restore();
    }
  }
  for(const bridge of bridges)if(visible(expand(boundsOf(bridge.points),bridge.width+8),bounds))drawBridge(ctx,bridge,1,masks.filter(j=>j.roads.includes(bridge.road)));
  for(const road of order){
    if(road.roadClass!=="railway"||!visible(roadBounds.get(road.id),bounds))continue;
    for(const path of displayPaths(road))for(const side of [-1,1]){
      drawRoadStroke(ctx,traceOffset(path,side*.7175),.275,"#353b3d");
      drawRoadStroke(ctx,traceOffset(path,side*.7175),.12,"#c0c5c4");
    }
  }
  for(const road of order){
    if(!road.elevation||!visible(roadBounds.get(road.id),bounds))continue;
    const {start_layer,end_layer}=roadElevation(road);
    const layers=road.elevation?.point_layers??[start_layer,end_layer];
    const color=Math.min(...layers)<0?'#c897f5':'#79d7f5';
    for(const path of displayPaths(road))
      drawRoadStroke(ctx,path,Math.max(1.4,road.width*.16),color,layers.every(l=>l===layers[0])?[]:[8,5]);
  }
  for(const road of order){
    if(!road.jump||!visible(expand(boundsOf(road.points),20),bounds))continue;
    const {lip,direction,start,end}=roadJumpPreview(road);
    const at=m=>({x:lip.x+direction.x*m,y:lip.y+direction.y*m});
    drawRoadStroke(ctx,[at(-road.jump.length_m),lip],road.jump.width_m,'#efb365',[],'butt');
    drawRoadStroke(ctx,[lip,at(end)],.75,'#f6d48c',[2,1]);
    drawRoadStroke(ctx,[at(start),at(end)],road.jump.landing_width_m,'#48c69370',[],'butt');
  }
  // Exact saved junction pavement uses the same compact shape as the marking
  // pass; special two-arm track transitions retain their baked geometry.
  if(options.quality!==0)for(const m of saved){
      const {j,shape}=m;
      if(!visible({minX:m.x-m.radius,minY:m.y-m.radius,maxX:m.x+m.radius,maxY:m.y+m.radius},bounds))continue;
      ctx.save();
      if(shape.polygon.length>=3){
        stroke(ctx,shape.polygon,true);ctx.fillStyle='#454e54';ctx.fill();
      }
      ctx.strokeStyle='#eee7d5';ctx.lineWidth=.3;
      for(const curb of shape.curbs)if(curb.length>=2){stroke(ctx,curb);ctx.stroke();}
      for(const arm of j.approaches){
        if(byId.get(arm.roadId||'road-'+arm.road)?.roadClass==='alley')continue;
        if(!['stop','yield'].includes(arm.control))continue;
        const p=arm.p,d=arm.direction;
        if(!Array.isArray(p)||!Array.isArray(d))continue;
        const n={x:-d[1],y:d[0]},w=(arm.width||9)/2;
        ctx.beginPath();
        ctx.moveTo(p[0]-n.x*(w-.5),p[1]-n.y*(w-.5));
        ctx.lineTo(p[0]-n.x*.5,p[1]-n.y*.5);
        ctx.lineWidth=.4;ctx.strokeStyle='#f2ebd4';ctx.stroke();
      }
      ctx.restore();
  }
  if(options?.junctions!==false){
    // Live street mouths retain the side-road stop line even before a rebake.
    for(const j of junctions.filter(j=>j.street_access&&!matchesSaved(j)))for(const arm of j.approaches.filter(a=>a.control==='stop')){
      const road=byId.get(arm.id),mainWidth=Math.max(...j.approaches.filter(a=>a.control==='none').map(a=>a.width));
      if(!road||!Number.isFinite(mainWidth))continue;
      const near=p=>distance(p,j)<Math.max(1,mainWidth/2+road.width/2);
      const sides=near(road.points[0])&&!near(road.points.at(-1))?[1]:near(road.points.at(-1))&&!near(road.points[0])?[-1]:[-1,1];
      for(const side of sides){
        const d={x:arm.tangent.x*side,y:arm.tangent.y*side},n={x:-d.y,y:d.x};
        const at={x:j.x+d.x*(mainWidth/2+1),y:j.y+d.y*(mainWidth/2+1)};
        ctx.beginPath();ctx.moveTo(at.x-n.x*(arm.width/2-.4),at.y-n.y*(arm.width/2-.4));
        ctx.lineTo(at.x-n.x*.4,at.y-n.y*.4);ctx.strokeStyle='#eee7d5';ctx.lineWidth=.4;ctx.stroke();
      }
    }
    drawJunctionFixtures(ctx,allJunctions,roads,bounds,byId);
  }
}
function drawTree(ctx,type,seed){
  const rng=seeded(seed);
  ctx.save();
  if(type==='palm'){
    circle(ctx,0,0,4,'#6e4a30');
    for(let i=0;i<7;i++){
      ctx.save();ctx.rotate(i*Math.PI*2/7);
      ctx.fillStyle=i%2?'#2b8065':'#479b6a';
      ctx.beginPath();ctx.moveTo(-2,0);ctx.quadraticCurveTo(15,-10,31,-3);ctx.quadraticCurveTo(13,1,4,4);ctx.closePath();ctx.fill();
      ctx.restore();
    }
    circle(ctx,0,0,4,'#bd9862');
  }else if(type==='pine'){
    ctx.fillStyle='#274c3c';
    for(let i=0;i<3;i++){
      const y=13-i*13,w=23-i*4;
      ctx.beginPath();ctx.moveTo(0,-33+i*2);ctx.lineTo(w,y+7);ctx.lineTo(-w,y+7);ctx.closePath();ctx.fill();
      ctx.fillStyle=i%2?'#316d50':'#3e7e59';
    }
    ctx.strokeStyle='#a3b98a55';ctx.lineWidth=2;ctx.beginPath();ctx.moveTo(0,-24);ctx.lineTo(0,19);ctx.stroke();
  }else{
    for(let i=0;i<6;i++){
      const a=i*Math.PI/3,rad=13+rng()*12,r=16+rng()*8;
      circle(ctx,Math.cos(a)*rad,Math.sin(a)*rad,r,i%2?'#356b43':'#4c8952');
    }
    circle(ctx,-5,-7,22,'#599a5d');
    circle(ctx,-12,-14,11,'#70a76a');
  }
  ctx.restore();
}
function drawBuilding(ctx,kind,prop={}){
  const size={house:[66,54],building:[76,87],warehouse:[116,72],garage:[96,75],gas_station:[92,63],parking:[135,100]}[kind]||[76,62];
  const [w,h]=size;
  if(kind==='parking'){
    rect(ctx,-w/2,-h/2,w,h,'#50585a');
    const spaces=Math.max(3,Math.floor(38*prop.scale*.84/(prop.stallWidth??3.2)));
    const occupied=prop.occupancy??.4;
    ctx.strokeStyle='#ddd9c3';ctx.lineWidth=1.3;
    for(const side of [-1,1]){
      for(let i=0;i<=spaces;i++){
        const x=-w*.42+w*.84*i/spaces;
        ctx.beginPath();ctx.moveTo(x,side*h*.44);ctx.lineTo(x,side*h*.22);ctx.stroke();
      }
      for(let i=0;i<spaces;i++){
        const seed=(i*37+(side>0?23:0)+stringSeed(prop.id||'lot')%97)%100;
        if(seed>=occupied*100)continue;
        const x=-w*.42+w*.84*(i+.5)/spaces;
        rect(ctx,x-4,side*h*.33-11,8,22,side>0?'#b6c3bc':'#9caead');
      }
    }
    const opening=(prop.entranceWidth??8)*h/28;
    rect(ctx,-w*.5-1,-opening*.5,10,opening,'#50585a');
    return;
  }
  if(kind==='gas_station'){
    rect(ctx,-w/2,-h/2,w,h,'#dad9c6');rect(ctx,-w/2,-h/2,w,10,'#c35045');rect(ctx,-w/2+8,-h/2+25,w-16,10,'#b45242');
    return;
  }
  rect(ctx,-w/2,-h/2,w,h,'#c2bbae');
  rect(ctx,-w/2+6,-h/2+5,w-12,h-10,kind==='house'?'#ab6d53':kind==='building'?'#8d9698':'#8a9a95');
  ctx.strokeStyle='#e0dace';ctx.lineWidth=3;ctx.strokeRect(-w/2+6,-h/2+5,w-12,h-10);
  if(kind==='house'){
    ctx.strokeStyle='#744e4d';ctx.lineWidth=5;
    ctx.beginPath();ctx.moveTo(0,-h/2+5);ctx.lineTo(0,h/2-5);ctx.stroke();
    rect(ctx,-w/2+16,-h/2+14,12,9,'#c8d6d0');
  }else{
    ctx.fillStyle='#d7d8c4aa';
    for(let x=-w/2+13;x<w/2-7;x+=18)for(let y=-h/2+13;y<h/2-8;y+=19)ctx.fillRect(x,y,10,8);
    rect(ctx,-w/2+8,-h/2+7,w-16,5,'#596772');
  }
}
const parkingCache=new WeakMap();
export function authoredParking(prop,doc){
  const [bw,bh]=prop.assetSize??BASE_SIZE.parking,scale=prop.scale??1,
    size=[bw*scale*(prop.scaleX??1),bh*scale*(prop.scaleY??1)],angle=(prop.rotation??0)*Math.PI/180;
  const layout={kind:'lot',p:[prop.x,prop.y],size,angle,parking_outline:prop.parkingOutline,
    stall_width:prop.stallWidth,stall_direction:prop.stallDirection,entrance_width:prop.entranceWidth};
  if(!doc)return layout;
  let cache=parkingCache.get(doc);
  if(!cache||cache.revision!==spriteRevision){cache={revision:spriteRevision,lots:new Map()};parkingCache.set(doc,cache);}
  if(cache.lots.has(prop))return cache.lots.get(prop);
  const rotate=(x,y,a)=>[x*Math.cos(a)-y*Math.sin(a),x*Math.sin(a)+y*Math.cos(a)];
  const box=(x,y,w,h,a)=>[[-w/2,-h/2],[w/2,-h/2],[w/2,h/2],[-w/2,h/2]].map(([dx,dy])=>{
    const [rx,ry]=rotate(dx,dy,a);return rotate(x+rx-prop.x,y+ry-prop.y,-angle);
  });
  layout.road_access=parkingRoadPlacement(doc,prop)?.access;
  const radius=Math.hypot(...size)/2+2;
  layout.stall_blockers=parkingRoadBlockers(doc,prop,box);
  const solidKinds=new Set(['house','building','warehouse','garage','gas_station','barrier','rock','boulder','island','guardrail']);
  for(const p of doc.props){
    if(p.type==="decorative_vehicle"||p.type==="parked_car")continue;
    if(p.type==="guardrail"&&!(p.guardrailLayers??[0]).includes(0))continue;
    if(p===prop||p.hidden||p.collisionEnabled===false||(!solidKinds.has(p.type)&&p.assetCollision!=='solid'&&p.collisionEnabled!==true))continue;
    const artwork=projectArtwork(p),base=p.assetSize??artwork?.size??BASE_SIZE[p.type];
    if(!base)continue;
    const w=base[0]*(p.scale??1)*(p.scaleX??1),h=base[1]*(p.scale??1)*(p.scaleY??1);
    if(Math.hypot(p.x-prop.x,p.y-prop.y)>radius+Math.hypot(w,h)/2)continue;
    const angle=(p.rotation??0)*Math.PI/180;
    const building=['house','building','warehouse','garage','gas_station'].includes(p.type);
    // Resolve the same visible opaque roof used by the selection outline.
    // Coarse authored hull until the art is loaded; onload invalidates only
    // the derived render cache, never the saved map.
    const bounds=building&&artwork&&!artwork.quarterTurns?projectVisibleImageBounds(artwork):null;
    if(bounds){
      const [dx,dy]=rotate((bounds.x+bounds.width/2-.5)*w,(bounds.y+bounds.height/2-.5)*h,angle);
      layout.stall_blockers.push(box(p.x+dx,p.y+dy,w*bounds.width+.3,h*bounds.height+.3,angle));
    }else layout.stall_blockers.push(box(p.x,p.y,w+.3,h+.3,angle));
  }
  cache.lots.set(prop,layout);return layout;
}
export function drawProp(ctx,prop,assets=[],gameArt=false,doc=null){
  if(prop.type==='parking'){
    const layout=authoredParking(prop,doc);ctx.save();ctx.translate(...layout.p);ctx.rotate(layout.angle);drawParking(ctx,layout);ctx.restore();return;
  }
  if(prop.type==='stunt_ramp'){
    ctx.save();ctx.translate(prop.x,prop.y);ctx.rotate(prop.rotation*Math.PI/180);ctx.scale(prop.scale*(prop.scaleX??1),prop.scale*(prop.scaleY??1));
    ctx.fillStyle='#78868a';ctx.fillRect(-2.5,-4,5,8);ctx.fillStyle='#f1ae5b';ctx.fillRect(-2.5,-4,5,.3);
    ctx.strokeStyle='#e6d8a8';ctx.lineWidth=.14;for(let y=-3;y<4;y+=1.3){ctx.beginPath();ctx.moveTo(-1,y+.3);ctx.lineTo(0,y-.3);ctx.lineTo(1,y+.3);ctx.stroke();}ctx.restore();return;
  }
  if(prop.type==='guardrail'){
    ctx.save();
    ctx.translate(prop.x,prop.y);
    ctx.rotate(prop.rotation*Math.PI/180);
    ctx.scale(prop.scale*(prop.scaleX??1),prop.scale*(prop.scaleY??1));
    const path=prop.guardrailPoints||[];
    if(path.length>=2){
      ctx.beginPath();
      ctx.moveTo(path[0][0],path[0][1]);
      for(const [x,y] of path.slice(1))ctx.lineTo(x,y);
      ctx.lineCap='round';ctx.lineJoin='round';
      ctx.lineWidth=prop.guardrailWidth+0.35;ctx.strokeStyle='#26323c';ctx.stroke();
      ctx.lineWidth=prop.guardrailWidth;ctx.strokeStyle='#a9b9bf';ctx.stroke();
      ctx.lineWidth=Math.max(0.12,prop.guardrailWidth*.2);ctx.strokeStyle='#e7ecee';ctx.stroke();
    }
    ctx.restore();return;
  }
  if(prop.type==='sidewalk'){
    drawNative(ctx,{kind:'sidewalk',p:[prop.x,prop.y],size:prop.assetSize,
      angle:prop.rotation*Math.PI/180,sidewalk_points:prop.sidewalkPoints,
      sidewalk_width:prop.sidewalkWidth,sidewalk_scale:[prop.scale*(prop.scaleX??1),prop.scale*(prop.scaleY??1)]},1);return;
  }
  const project=projectArtwork(prop);
  if(project){
    ctx.save();ctx.translate(prop.x,prop.y);ctx.rotate(prop.rotation*Math.PI/180);
    ctx.scale(prop.scale*(prop.scaleX??1),prop.scale*(prop.scaleY??1));
    const [w,h]=project.size,image=getSprite({...project,src:project.src});
    if(image?.complete&&image.naturalWidth){
      if(project.region){const [x,y,rw,rh]=project.region;ctx.drawImage(image,x,y,rw,rh,-w/2,-h/2,w,h);}
      else if(project.quarterTurns){
        ctx.rotate(project.quarterTurns*Math.PI/2);
        const [rw,rh]=project.quarterTurns%2?[h,w]:[w,h];
        ctx.drawImage(image,-rw/2,-rh/2,rw,rh);
      }else ctx.drawImage(image,-w/2,-h/2,w,h);
    }
    else{ctx.fillStyle='#819191';ctx.fillRect(-w/2,-h/2,w,h);}
    ctx.restore();return;
  }
  // Adopted world props use the game's own rendering code so dragging or
  // rotating a baked car, lot, field or street fixture does not replace it
  // with an unrelated generic placeholder.
  if(gameArt&&prop.replaces&&BASE_SIZE[prop.type]){
    const [w,h]=prop.assetSize||BASE_SIZE[prop.type];
    drawNative(ctx,{
      ...prop.sourceAppearance,
      kind:prop.replaces.kind,p:[prop.x,prop.y],
      size:[w*prop.scale*(prop.scaleX??1),h*prop.scale*(prop.scaleY??1)],
      angle:prop.rotation*Math.PI/180,
      seed:prop.replaces.seed,solid:!['garden','field','planter','forecourt'].includes(prop.type),
      stall_width:prop.stallWidth,occupancy:prop.occupancy,
      entrance_width:prop.entranceWidth
    },1);
    return;
  }
  if(gameArt&&['parked_car','planter','garden','field','island','forecourt'].includes(prop.type)){
    const [w,h]=BASE_SIZE[prop.type];
    drawNative(ctx,{kind:prop.type,p:[prop.x,prop.y],
      size:[w*prop.scale*(prop.scaleX??1),h*prop.scale*(prop.scaleY??1)],angle:prop.rotation*Math.PI/180,
      seed:stringSeed(prop.id),solid:prop.type==='parked_car'||prop.type==='island'},1);
    return;
  }
  const size=!gameArt&&(prop.type==='building'||prop.type==='warehouse')?1.2:1;
  ctx.save();ctx.translate(prop.x,prop.y);ctx.rotate(prop.rotation*Math.PI/180);ctx.scale(prop.scale*size*(prop.scaleX??1),prop.scale*size*(prop.scaleY??1));
  const type=prop.type;
  if(gameArt){
    // Real metre-scale footprints, directly matching the production baker.
    const kind=gameArtKind(prop);
    const size=BASE_SIZE[prop.type];
    if(size&&drawStandaloneArt(ctx,kind,size,stringSeed(prop.id))){
      ctx.restore();return;
    }
    if(drawGameVectorProp(ctx,prop)){
      ctx.restore();return;
    }
  }
  const asset=prop.assetId?assets.find(item=>item.id===prop.assetId):null;
  if(asset){
    const image=getSprite(asset);
    if(image?.complete && image.naturalWidth){
      const maxSide=['building','warehouse','garage','gas_station','parking'].includes(type)?132:65;
      const ratio=maxSide/Math.max(asset.width,asset.height);
      ctx.drawImage(image,-asset.width*ratio/2,-asset.height*ratio/2,asset.width*ratio,asset.height*ratio);
      ctx.restore();return;
    }
  }
  if(['oak','pine','palm','bush'].includes(type)){
    if(type==='bush'){circle(ctx,0,0,18,'#3c7650');circle(ctx,-8,-5,11,'#549461');}
    else drawTree(ctx,type,stringSeed(prop.id));
  }else if(['house','building','warehouse','garage','gas_station','parking'].includes(type))drawBuilding(ctx,type,prop);
  else if(type==='rock'||type==='boulder'){
    const r=type==='boulder'?26:15;
    ctx.fillStyle='#8b918d';ctx.beginPath();ctx.moveTo(-r,3);ctx.lineTo(-r*.6,-r*.7);ctx.lineTo(r*.4,-r);ctx.lineTo(r,r*.4);ctx.lineTo(0,r*.7);ctx.closePath();ctx.fill();
    ctx.fillStyle='#c6c5b4';ctx.beginPath();ctx.moveTo(-r*.6,-r*.7);ctx.lineTo(r*.4,-r);ctx.lineTo(0,0);ctx.closePath();ctx.fill();
  }else if(type==='streetlight'){
    circle(ctx,0,0,4,'#4e5857');circle(ctx,-1,-2,2,'#ffedb3');
  }else if(type==='sign'){rect(ctx,-3,0,6,23,'#6d6050');rect(ctx,-18,-15,36,17,'#e4d8ab');rect(ctx,-15,-11,30,3,'#8b7c66');}
  else if(type==='barrier'){rect(ctx,-28,-7,56,14,'#e7e1d0');for(let x=-28;x<25;x+=15)rect(ctx,x,-7,8,14,'#c65c4d');}
  else if(type==='dock'){rect(ctx,-21,-64,42,128,'#6e5237');for(let y=-59;y<64;y+=19)rect(ctx,-18,y,36,4,'#b18d57');}
  ctx.restore();
}
const CONTACT_ART={id:"streetbound-contract-contact-visual",src:"/game-assets/environment/characters/Contract%20Contact.webp"};
function drawMarkers(ctx,markers,bounds,zoom=1){
  for(const marker of markers){
    if(!visible({minX:marker.x-22,minY:marker.y-22,maxX:marker.x+22,maxY:marker.y+22},bounds))continue;
    ctx.save();ctx.translate(marker.x,marker.y);
    // The browser canvas uses metres rather than Godot pixels. Keep a
    // centered readable thumbnail as the editor's contact symbol, while
    // the runtime uses the actual 0.65 m footprint. Overview and unloaded
    // art retain the existing marker, including the selection target.
    const person=marker.type==='contract_contact'&&zoom>=.35&&typeof Image!=='undefined'?getSprite(CONTACT_ART):null;
    if(person?.complete&&person.naturalWidth>0){
      const size=Math.min(18,14/zoom),height=size*227/256;
      ctx.beginPath();ctx.arc(0,0,size*.69,0,Math.PI*2);ctx.strokeStyle='#ffb653';ctx.lineWidth=1.5/zoom;ctx.stroke();
      ctx.drawImage(person,-size/2,-height/2,size,height);
    }else{
      ctx.rotate(Math.PI/4);rect(ctx,-9,-9,18,18,marker.type==='player_spawn'?'#f5bc65':'#73d7cc');ctx.strokeStyle='#182a38';ctx.lineWidth=2;ctx.strokeRect(-9,-9,18,18);
    }
    ctx.restore();
    ctx.font='bold 13px system-ui,sans-serif';ctx.fillStyle='#f8fff0';ctx.textAlign='center';ctx.strokeStyle='#152331';ctx.lineWidth=3;
    ctx.strokeText(marker.name,marker.x,marker.y-25);ctx.fillText(marker.name,marker.x,marker.y-25);
  }
}
const authoredReliefCache=new WeakMap();
function drawAuthoredRelief(ctx,doc){
  const field=doc.terrainHeight;
  if(!field||typeof document==='undefined'||typeof ctx.drawImage!=='function')return;
  let layer=authoredReliefCache.get(field);
  if(!layer){
    layer=document.createElement('canvas');layer.width=layer.height=field.size;
    const g=layer.getContext('2d');if(!g)return;
    const n=field.size,v=field.values,pixels=g.createImageData(n,n);
    const dx=doc.world.width/(n-1),dy=doc.world.height/(n-1);
    const sample=(x,y)=>v[Math.max(0,Math.min(n-1,y))*n+Math.max(0,Math.min(n-1,x))];
    for(let y=0;y<n;y++)for(let x=0;x<n;x++){
      const gx=(sample(x+1,y)-sample(x-1,y))/(2*dx),gy=(sample(x,y+1)-sample(x,y-1))/(2*dy);
      const norm=Math.hypot(gx,gy,1),sun=Math.hypot(.65,.76,.75);
      const shade=Math.max(-.5,Math.min(.4,((gx*.65+gy*.76+.75)/norm-.75)/sun));
      const i=(y*n+x)*4;
      pixels.data[i]=shade>0?247:19;pixels.data[i+1]=shade>0?228:31;pixels.data[i+2]=shade>0?184:44;pixels.data[i+3]=Math.round(Math.abs(shade)*160);
    }
    g.putImageData(pixels,0,0);authoredReliefCache.set(field,layer);
  }
  ctx.save();
  // Water remains visually flat; clip the overlay to the latest land areas.
  ctx.beginPath();ctx.rect(0,0,doc.world.width,doc.world.height);
  for(const region of doc.regions)if(['lake','ocean'].includes(region.biome)&&region.points.length){
    ctx.moveTo(region.points[0].x,region.points[0].y);for(const p of region.points.slice(1))ctx.lineTo(p.x,p.y);ctx.closePath();
  }
  ctx.clip('evenodd');ctx.drawImage(layer,0,0,doc.world.width,doc.world.height);ctx.restore();
}
export function drawWorld(ctx,doc,options={}){
  const bounds=options.bounds||null,quality=options.quality??1;
  ctx.save();
  rect(ctx,0,0,doc.world.width,doc.world.height,
    options.runtimePreview?(GAME_BIOME_COLORS[doc.world.base]||BIOME_COLORS[doc.world.base]):BIOME_COLORS[doc.world.base]);
  const texturedBase=textureTerrainRect(ctx,doc.world.base,0,0,doc.world.width,doc.world.height);
  if(quality&&!options.runtimePreview&&!texturedBase){
    const rand=seeded(doc.world.seed+17);
    const step=65;
    for(let y=22;y<doc.world.height;y+=step)for(let x=25;x<doc.world.width;x+=step){
      const px=x+(rand()-.5)*step,py=y+(rand()-.5)*step;
      if(bounds && (px<bounds.minX||px>bounds.maxX||py<bounds.minY||py>bounds.maxY))continue;
      circle(ctx,px,py,1+rand()*4,rand()>.5?'#afba8652':'#254d364a');
    }
  }
  if(options.showTerrain!==false){
    const drawEdited=(region,sourceTerrain=null)=>options.runtimePreview
      ? drawRuntimeEditedRegion(ctx,region,bounds,sourceTerrain)
      : drawRegion(ctx,region,doc.world.seed,quality,bounds);
    if(!options.runtimePreview||
      !drawRuntimeTerrain(ctx,options.runtimePreview,doc,drawEdited))
      for(const region of doc.regions.slice().sort((a,b)=>(a.drawOrder??0)-(b.drawOrder??0)))drawEdited(region);
    if(options.runtimePreview)drawRuntimeExpansion(ctx,options.runtimePreview,doc);
    drawAuthoredRelief(ctx,doc);
  }
  if(options.showRoads!==false){
    const visibleRoads=roadsOnLayer(doc.roads,options.roadLayer??'all');
    drawRoads(ctx,visibleRoads,bounds,{...options,doc});
  }
  const undergroundProps=[];
  if(options.showScenery!==false){
    const ground=p=>p.type==="parking"||p.type==="forecourt"?0:1;
    const ordered=doc.props.slice().sort((a,b)=>(a.drawOrder??0)-(b.drawOrder??0)||ground(a)-ground(b));
    const drawAuthored=prop=>{

      if(prop.hidden)return;
      if(prop.type!=="guardrail"&&options.roadLayer!==undefined&&options.roadLayer!=="all"&&(prop.roadLayer??0)!==options.roadLayer)return;
      if(prop.type==="guardrail"&&prop.guardrailLayers&&options.roadLayer!==undefined&&options.roadLayer!=="all"&&!prop.guardrailLayers.includes(options.roadLayer)&&prop.guardrailArtLayer!==options.roadLayer)return;
      const boundSize=prop.type==='guardrail'&&prop.assetSize
        ?Math.max(...prop.assetSize)*prop.scale*Math.max(prop.scaleX??1,prop.scaleY??1)*.5+10:200;
      if(visible({minX:prop.x-boundSize,minY:prop.y-boundSize,maxX:prop.x+boundSize,maxY:prop.y+boundSize},bounds))
        if((prop.roadLayer??0)<0)undergroundProps.push(prop);
        else drawProp(ctx,prop,doc.assets||[],Boolean(options.runtimePreview),doc);
    };
    for(const prop of ordered)if((prop.drawOrder??0)<0)drawAuthored(prop);
    if(options.runtimePreview&&(options.roadLayer===undefined||options.roadLayer==="all"||options.roadLayer===0))drawRuntimeScenery(ctx,options.runtimePreview,bounds,doc,options.zoom||1);
    for(const prop of ordered)if((prop.drawOrder??0)>=0)drawAuthored(prop);
  }
  if(options.showTerrain!==false)for(const region of doc.regions){
    if(isMountainBarrier(region)&&visible(expand(boundsOf(region.points),40),bounds))drawMountainRegion(ctx,region);
  }
  // Show the excavation footprint over solid mountain artwork in authoring.
  // The production game clips the terrain and collision using the actual
  // finalized curved road; this is a lightweight draft preview.
  if(options.showRoads!==false)for(const road of roadsOnLayer(doc.roads,options.roadLayer??'all')){
    const {start_layer,end_layer}=roadElevation(road);
    if(Math.min(start_layer,end_layer)>=0)continue;
    if(!visible(expand(boundsOf(road.points),road.width+4),bounds))continue;
    const path=denseRoadPath(road,18);
    drawRoadStroke(ctx,path,road.width+2.4,'#655b4f',[],'butt');
    drawRoadStroke(ctx,path,road.width,'#424c52',[],'butt');
    if(road.markings)drawRoadStroke(ctx,path,.15,'#d8c59a',[3,3],'butt');
  }
  for(const prop of undergroundProps)drawProp(ctx,prop,doc.assets||[],Boolean(options.runtimePreview),doc);
  if(options.showMarkers!==false)drawMarkers(ctx,doc.markers.filter(m=>options.roadLayer===undefined||options.roadLayer==="all"||(m.properties?.road_layer??0)===options.roadLayer),bounds,options.zoom||1);
  ctx.restore();
}
/** Metre-space marker geometry mirrors AuthoredMarkerRules. Destination
 * ranges come from the offers that reference them, not the marker icon. */
export function markerInteractionRanges(marker,markers=[]){
  const kind=marker.type,props=marker.properties??{};
  if(['player_spawn','home','traffic_spawn','arrested_spawn'].includes(kind))return [];
  if(['contract_dropoff','robbery_target'].includes(kind)){
    const field=kind==='contract_dropoff'?'destination_marker_id':'robbery_marker_id';
    const ranges=new Set();
    for(const source of markers){
      const info=source.properties??{};
      const offers=source.type==='contract'?[info]:info.offers??[];
      for(const offer of offers)if(offer[field]===marker.id)
        ranges.add(clamp(Number(offer.arrival_radius_m??12),6,30));
    }
    return [...ranges].sort((a,b)=>a-b);
  }
  return [Number(props.radius_m??12)];
}

export function markerInteractionOverlay(ctx,marker,markers,zoom){
  const u=1/Math.max(.003,zoom),tint=marker.properties?.enabled===false?'#a4a8aa':'#78e2d5';
  const label=['contract_dropoff','robbery_target'].includes(marker.type)?'ARRIVAL':'INTERACT';
  ctx.save();
  for(const radius of markerInteractionRanges(marker,markers)){
    ctx.beginPath();ctx.arc(marker.x,marker.y,radius,0,Math.PI*2);
    ctx.fillStyle=tint+'1a';ctx.fill();ctx.strokeStyle='#102326b3';ctx.lineWidth=3.8*u;ctx.stroke();
    ctx.strokeStyle=tint;ctx.lineWidth=1.6*u;ctx.stroke();
    ctx.font=12*u+'px sans-serif';ctx.textAlign='left';ctx.textBaseline='bottom';
    ctx.fillStyle=tint;ctx.fillText(label+' · '+radius+' m',marker.x+6*u,marker.y-radius-6*u);
  }
  ctx.restore();
}

/** Overlays are editor-only; exports intentionally omit editor node handles. */
export function drawEditorOverlay(ctx,doc,{
  selection=null,draft=null,zoom=1,hover=null,insertMode=null,insertHover=null,
  brushPreview=null,roadsidePreview=null,roadSnapPreview=null,
  alignmentPreview=null,showBoundaries=true,auditIssues=[]
}={}){
  const radius=clamp(7/zoom,5,35);
  if(showBoundaries){
    for(const region of doc.regions){
      stroke(ctx,region.points,true);ctx.strokeStyle='#f3e8a03d';ctx.lineWidth=1.3/zoom;ctx.stroke();
    }
  }
  // Checked issue locations are optional, non-exported editor overlays.
  // Radius is in screen pixels so even huge maps keep legible markers.
  for(const issue of auditIssues.slice(0,120)){
    const p=issue.point;
    if(!p)continue;
    const r=clamp(7/zoom,4,50);
    const color=issue.severity==='error'?'#ef6f69':
      issue.severity==='warning'?'#efbb68':'#86cbd3';
    ctx.beginPath();ctx.arc(p.x,p.y,r*1.35,0,Math.PI*2);
    ctx.strokeStyle=color;ctx.lineWidth=Math.max(1.8/zoom,1.3);ctx.stroke();
    ctx.beginPath();ctx.moveTo(p.x-r*.55,p.y-r*.55);ctx.lineTo(p.x+r*.55,p.y+r*.55);
    ctx.moveTo(p.x-r*.55,p.y+r*.55);ctx.lineTo(p.x+r*.55,p.y-r*.55);
    ctx.stroke();
  }
  if(selection){
    const found=getEntity(doc,selection.id);
    if(found){
      const {item,type}=found;
      if(type==='markers'){
        markerInteractionOverlay(ctx,item,doc.markers,zoom);
        circle(ctx,item.x,item.y,radius,'#ffe6bd');
      }else if(type==='regions'){
        stroke(ctx,item.points,true);ctx.strokeStyle='#fdb979';ctx.lineWidth=3/zoom;ctx.stroke();
      }else if(type==='props'&&item.type==='guardrail'){
        const a=item.rotation*Math.PI/180,cos=Math.cos(a),sin=Math.sin(a);
        const sx=item.scale*(item.scaleX??1),sy=item.scale*(item.scaleY??1);
        const points=item.guardrailPoints.map(([dx,dy])=>({
          x:item.x+dx*sx*cos-dy*sy*sin,
          y:item.y+dx*sx*sin+dy*sy*cos
        }));
        stroke(ctx,points);
        ctx.strokeStyle='#b9def2';ctx.lineWidth=Math.max(2/zoom,1.0);ctx.stroke();
        points.forEach((p,i)=>circle(ctx,p.x,p.y,radius+1/zoom,
          i===selection.point?'#ffe6bd':'#527c91'));
      }else if(type==='roads'){
        drawRoadStroke(ctx,sampleRoad(item.points,item.smooth,8),item.width+5/zoom,'#f8ae6350');
      }else if(type==='props'&&['house','building','warehouse','garage','gas_station'].includes(item.type)&&projectArtwork(item)){
        // Draw the same tight, offset opaque box used by browser picking.
        // The full image canvas remains unchanged for drawing and physics.
        const project=projectArtwork(item);
        const bounds=projectVisibleImageBounds(project)||{x:0,y:0,width:1,height:1};
        const sx=project.size[0]*item.scale*(item.scaleX??1);
        const sy=project.size[1]*item.scale*(item.scaleY??1);
        ctx.save();ctx.translate(item.x,item.y);ctx.rotate(item.rotation*Math.PI/180);
        ctx.strokeStyle='#ffc987';ctx.lineWidth=2/zoom;
        ctx.strokeRect((bounds.x-.5)*sx,(bounds.y-.5)*sy,bounds.width*sx,bounds.height*sy);
        ctx.restore();
      }else{
        ctx.beginPath();ctx.arc(item.x,item.y,radius*2,0,Math.PI*2);
        ctx.strokeStyle='#ffc987';ctx.lineWidth=2/zoom;ctx.stroke();
      }
      if(type==='roads'||type==='regions'){
        // Visible insertion affordances at the center of each editable span.
        if(type==='roads'){
          const sampled=sampleRoad(item.points,item.smooth,9);
          let cursor=0;
          for(let i=0;i<item.points.length-1;i++){
            const length=Math.hypot(item.points[i+1].x-item.points[i].x,item.points[i+1].y-item.points[i].y);
            const steps=item.smooth&&item.points.length>2?clamp(Math.ceil(length/9),2,80):1;
            const midpoint=sampled[cursor+Math.ceil(steps/2)];
            cursor+=steps;
            if(!midpoint)continue;
            const small=clamp(4/zoom,3,18);
            ctx.beginPath();ctx.arc(midpoint.x,midpoint.y,small*1.65,0,Math.PI*2);
            ctx.fillStyle='#213d45bb';ctx.fill();ctx.strokeStyle='#9fd8cc';ctx.lineWidth=1.6/zoom;ctx.stroke();
            ctx.beginPath();ctx.moveTo(midpoint.x-small,midpoint.y);ctx.lineTo(midpoint.x+small,midpoint.y);
            ctx.moveTo(midpoint.x,midpoint.y-small);ctx.lineTo(midpoint.x,midpoint.y+small);
            ctx.strokeStyle='#e6ffee';ctx.lineWidth=1.4/zoom;ctx.stroke();
          }
        }
        item.points.forEach((p,i)=>{
          circle(ctx,p.x,p.y,radius+1/zoom,i===selection.point?'#ffe6bd':'#263c46');
          ctx.beginPath();ctx.arc(p.x,p.y,radius+1/zoom,0,Math.PI*2);ctx.lineWidth=2/zoom;
          ctx.strokeStyle=i===selection.point?'#ffe1af':'#82939c';ctx.stroke();
        });
      }
      if(insertHover && (type==='roads'||type==='regions') &&
         insertMode?.id===item.id){
        const point=insertMode.mode==='between'
          ?(type==='roads'?roadInsertCandidate(item,insertHover):regionInsertCandidate(item,insertHover))
          :{x:insertHover.x,y:insertHover.y,distance:0};
        const show=point && (insertMode.mode!=='between'||point.distance<clamp(14/zoom,17,75));
        if(show){
          circle(ctx,point.x,point.y,clamp(9/zoom,7,43),'#bff7e7');
          ctx.beginPath();ctx.arc(point.x,point.y,clamp(9/zoom,7,43),0,Math.PI*2);
          ctx.lineWidth=2/zoom;ctx.strokeStyle='#1c4141';ctx.stroke();
          ctx.beginPath();const size=clamp(5/zoom,4,21);
          ctx.moveTo(point.x-size,point.y);ctx.lineTo(point.x+size,point.y);
          ctx.moveTo(point.x,point.y-size);ctx.lineTo(point.x,point.y+size);
          ctx.lineWidth=2.4/zoom;ctx.strokeStyle='#173932';ctx.stroke();
        }
      }
    }
  }
  if(alignmentPreview?.from&&alignmentPreview?.to){
    const from=alignmentPreview.from,to=alignmentPreview.to;
    const u=1/Math.max(.007,zoom);
    ctx.save();
    ctx.beginPath();ctx.moveTo(from.x,from.y);ctx.lineTo(to.x,to.y);
    ctx.strokeStyle='#e7d89dbb';ctx.lineWidth=1.5*u;
    ctx.setLineDash([6*u,4*u]);ctx.stroke();ctx.setLineDash([]);
    ctx.beginPath();ctx.arc(to.x,to.y,alignmentPreview.radius,0,Math.PI*2);
    ctx.strokeStyle='#b4f0ce';ctx.lineWidth=1.5*u;ctx.stroke();
    ctx.restore();
  }
  if(roadSnapPreview?.from&&roadSnapPreview?.to){
    // A road point will move only when the dedicated snapping toggle is on.
    // Show the exact proposed target BEFORE a click commits it.
    ctx.save();
    const from=roadSnapPreview.from,to=roadSnapPreview.to;
    const r=clamp(5/zoom,3,35);
    ctx.beginPath();ctx.moveTo(from.x,from.y);ctx.lineTo(to.x,to.y);
    ctx.strokeStyle='#ffdf9c';ctx.lineWidth=1.8/zoom;
    ctx.setLineDash([5/zoom,3/zoom]);ctx.stroke();ctx.setLineDash([]);
    ctx.beginPath();ctx.arc(to.x,to.y,r,0,Math.PI*2);
    ctx.strokeStyle='#dffde7';ctx.lineWidth=2/zoom;ctx.stroke();
    ctx.restore();
  }
  if(roadsidePreview){
    // Dashed ghost shows the exact manually requested asset footprint.
    const p=roadsidePreview,r=clamp(p.radius,12,200);
    ctx.save();ctx.translate(p.x,p.y);ctx.rotate(p.rotation*Math.PI/180);
    ctx.beginPath();ctx.arc(0,0,r,0,Math.PI*2);
    ctx.fillStyle='#a8e6bc16';ctx.fill();
    ctx.setLineDash([Math.max(4/zoom,3),Math.max(2/zoom,2)]);
    ctx.strokeStyle='#b9f3cf';ctx.lineWidth=Math.max(1.6/zoom,1.2);ctx.stroke();
    ctx.setLineDash([]);
    const half=clamp(25/zoom,6,r*.85);
    ctx.strokeStyle='#eeffe7';ctx.lineWidth=2/zoom;
    ctx.beginPath();ctx.moveTo(0,-half);ctx.lineTo(0,half);ctx.moveTo(-half*.5,half*.52);
    ctx.lineTo(0,half);ctx.lineTo(half*.5,half*.52);ctx.stroke();
    ctx.restore();
  }
  if(brushPreview?.position && Number.isFinite(brushPreview.radius)){
    ctx.beginPath();ctx.arc(brushPreview.position.x,brushPreview.position.y,brushPreview.radius,0,Math.PI*2);
    ctx.fillStyle=brushPreview.erase?'#ed69531f':'#82d3a51b';ctx.fill();
    ctx.strokeStyle=brushPreview.erase?'#f29986':'#c1ffd4';
    ctx.lineWidth=Math.max(1.5/zoom,.8);
    ctx.setLineDash([Math.max(4/zoom,3),Math.max(3/zoom,2)]);ctx.stroke();ctx.setLineDash([]);
    circle(ctx,brushPreview.position.x,brushPreview.position.y,clamp(3/zoom,2,16),
      brushPreview.erase?'#f29a86':'#d5ffe0');
  }
  if(draft?.points?.length){
    const pts=hover?[...draft.points,hover]:draft.points;
    if(draft.type==='road'){
      drawRoadStroke(ctx,sampleRoad(pts,true,10),draft.width||34,'#ffcd854d');
      drawRoadStroke(ctx,sampleRoad(pts,true,10),Math.max(2,2/zoom),'#ffefcf');
    }else if(draft.type==='guardrail'){
      drawRoadStroke(ctx,pts,draft.width||.65,'#e0eaf2');
      drawRoadStroke(ctx,pts,Math.max(.6,2/zoom),'#8cacc6');
    }else{
      stroke(ctx,pts,true);ctx.fillStyle='#f4ba6c44';ctx.fill();
      stroke(ctx,pts);ctx.strokeStyle='#ffe0ad';ctx.lineWidth=2/zoom;ctx.stroke();
    }
    for(const p of draft.points)circle(ctx,p.x,p.y,radius*.75,'#fff0cb');
  }
}
