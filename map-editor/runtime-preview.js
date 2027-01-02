/** Read-only production scenery preview. Baked scenery instances remain in spatial buckets instead of masquerading
 * as 19,000 editable procedural source records.
 *
 * Source artwork and region bounds are shared with scripts/world/coast_art.gd.
 */
import {drawParking} from './parking-layout.js';
import {stringSeed} from './world-geometry.js';
import {textureTerrain,textureTerrainRect} from './world-terrain-materials.js';

const ART_ROOT='/game-assets/Map%20Building%20Assets/';
const BUILDINGS={house:['House.png','House2.png','House3.png'],coastal_house:['House.png','House2.png','House3.png'],lodge:['FarmHouse1.png','FarmHouse2.png'],shop:['CornerShop.png','ConnectedBuilding1.png'],cafe:['CornerShop.png','Diner.png'],building:['Apartment.png','Office1.png','Office2.png','Skyscraper.png'],office:['Office1.png','Office2.png'],hotel:['Hotel.png'],warehouse:['Warehouse.png','Barn1.png'],garage:['Service Garage.png'],workshop:['Service Garage.png'],showroom:['Office1.png'],fuel:['Service Garage.png','CornerShop.png']};
const NATURE={tree:'Oak.svg',pine:'Pine.svg',palm:'Palm.svg',rock:'Rock.svg'};
export const GAME_ART = Object.freeze([
  ['game-house','House roof'],['game-coastal_house','Coastal house'],
  ['game-shop','Shop / cafe'],['game-garage','Garage / showroom'],
  ['game-tree','Deciduous tree'],['game-pine','Pine tree'],
  ['game-palm','Palm tree'],['game-rock','Rock formation']
]);
export const GAME_ART_KINDS = Object.freeze({
  oak:['tree','pine','palm'],pine:['tree','pine','palm'],palm:['tree','pine','palm'],
  house:['house','coastal_house'],building:['shop','garage'],
  warehouse:['shop','garage'],garage:['shop','garage'],
  gas_station:['shop','garage'],rock:['rock'],boulder:['rock']
});
export const BASE_SIZE = Object.freeze({
  stunt_ramp:[5,8],
  oak:[7,7],pine:[7,7],palm:[6.5,6.5],bush:[2.5,2.5],
  rock:[3,2.5],boulder:[4.5,3.4],house:[12,17],
  building:[22,29],warehouse:[28,37],garage:[20,21],
  gas_station:[18,17],streetlight:[1.3,1.3],sign:[1.6,1.4],
  barrier:[3,1],parking:[38,28],dock:[3,11],
  parked_car:[1.9,4.6],planter:[2.8,2.8],garden:[8,2.4],
  field:[90,70],island:[23,23],forecourt:[23,16]
});
export const REPLACEABLE_KINDS = Object.freeze({
  tree:'oak',pine:'pine',palm:'palm',rock:'rock',
  house:'house',coastal_house:'house',
  shop:'building',building:'building',warehouse:'warehouse',
  garage:'garage',workshop:'garage',showroom:'building',
  fuel:'gas_station',bush:'bush',lamp:'streetlight',sign:'sign',
  barrier:'barrier',dock:'dock',lot:'parking',forecourt:'forecourt',
  parked_car:'parked_car',planter:'planter',garden:'garden',
  field:'field',island:'island'
});
export function nativeAdoptedRadius(prop){
  if(!prop.replaces)return null;
  const kind=prop.replaces.kind;
  if(['tree','pine','palm'].includes(kind))return .65;
  if(kind==='bush')return 0;
  const size=BASE_SIZE[prop.type]||[3,3];
  return Math.hypot(size[0],size[1])*.5*prop.scale;
}
const trafficFiles=['Electric Traffic.png','Car1.png','Sedan.png','SportSUV.png','SUV.png','Minivan.png','Van.png','Taxi.png','Pickup Truck.png','Box Truck.png'];
const images=new Map();
function imageAt(url){
  if(images.has(url))return images.get(url);
  if(typeof Image==='undefined')return null;
  const img=new Image();
  images.set(url,img);
  img.onload=()=>document.dispatchEvent(new Event('gdt-world-asset-ready'));
  img.onerror=()=>document.dispatchEvent(new Event('gdt-world-asset-ready'));
  img.src=url;
  return img;
}
const ready=img=>!!(img?.complete&&img.naturalWidth);
export function hasGameArt(prop){
  return GAME_ART.some(([id])=>id===prop.assetId);
}
export function gameArtKind(prop){
  if(prop.assetId?.startsWith('game-'))return prop.assetId.slice(5);
  return ({oak:'tree',pine:'pine',palm:'palm',house:'house',
    garage:'garage',building:'building',warehouse:'warehouse',
    gas_station:'fuel',rock:'rock',boulder:'rock'})[prop.type]||'';
}
/** Call within a translation/rotation at the actual footprint and scale. */
export function drawStandaloneArt(ctx,kind,size,seed=0){
  const names=BUILDINGS[kind];
  const file=names?'Buildings/'+names[Math.abs(seed)%names.length]:NATURE[kind]?'Nature/'+NATURE[kind]:null;
  if(!file)return false;
  const img=imageAt(ART_ROOT+file.split('/').map(encodeURIComponent).join('/'));
  if(!ready(img))return false;
  ctx.drawImage(img,-size[0]/2,-size[1]/2,size[0],size[1]);
  return true;
}
export function preloadGameArtwork(){
  for(const file of Object.values(NATURE))imageAt(ART_ROOT+'Nature/'+file);
}
/** Exact metre-based preview primitives for game props without individual art. */
export function drawGameVectorProp(ctx,prop){
  const size=BASE_SIZE[prop.type];
  if(!size)return false;
  const [w,h]=size,type=prop.type;
  ctx.save();
  if(type==='parking'){
    drawParking(ctx,{size:prop.assetSize??size,parking_outline:prop.parkingOutline,
      stall_direction:prop.stallDirection,stall_width:prop.stallWidth,entrance_width:prop.entranceWidth});
  }else if(type==='bush'){
    ctx.fillStyle='#4e8154';ctx.beginPath();
    ctx.ellipse(0,0,w/2,h/2,0,0,Math.PI*2);ctx.fill();
  }else if(type==='streetlight'){
    ctx.fillStyle='#d8c9a4';ctx.beginPath();ctx.arc(0,0,.45,0,Math.PI*2);ctx.fill();
  }else if(type==='sign'){
    ctx.fillStyle='#d9d4b9';ctx.fillRect(-w/2,-h/2,w,h);
  }else if(type==='dock'){
    ctx.fillStyle='#78684b';ctx.fillRect(-w/2,-h/2,w,h);
    for(let y=-h/2;y<h/2;y+=1.2){
      ctx.strokeStyle='#b19b70';ctx.lineWidth=.12;
      ctx.beginPath();ctx.moveTo(-w/2,y);ctx.lineTo(w/2,y);ctx.stroke();
    }
  }else if(type==='barrier'){
    ctx.fillStyle='#d9dbd1';ctx.fillRect(-w/2,-h/2,w,h);
    ctx.fillStyle='#c16559';ctx.fillRect(-w*.25,-h/2,w*.18,h);
    ctx.fillRect(w*.12,-h/2,w*.18,h);
  }else{
    ctx.restore();return false;
  }
  ctx.restore();return true;
}
function bucketKey(x,y,cell){return Math.floor(x/cell)+','+Math.floor(y/cell);}
export function buildRuntimePreview(raw,source=null){
  if(!raw||raw.format!=='streetbound.streamed-world')throw new TypeError('Invalid streamed world');
  const cell=192,buckets=new Map(),props=raw.props||[],roads=new Map();
  const sourceSize=(raw.size||[6400,4800]).map(Number);
  // A single authored road can bake into multiple ordered elevation
  // sections. Numeric source index 0 is valid, and UI keys must remain
  // the string source IDs even when runtime section IDs are appended.
  const roadSourceIndex=index=>raw.roads?.[index]?.editor_grade_source_id??index;
  const roadId=index=>source?.roads?.[roadSourceIndex(index)]?.id??'road-'+roadSourceIndex(index);
  // Use the exact baked intersection polygons instead of inventing wide
  // convex junction aprons that do not exist in the playable game.
  const junctions=(raw.junctions||[]).map(j=>({
    roads:(j.roads||[]).map(roadId),
    polygon:(j.polygon||[]).map(([x,y])=>({x:+x,y:+y})),
    at:{x:+j.p[0],y:+j.p[1]},
    radius:+j.radius||40,control:String(j.control||'none'),kind:j.kind,layer:j.layer??0,street_access:j.street_access===true,alley_access:j.alley_access===true,track_access:j.track_access===true,corner_style:j.corner_style,
    approaches:(j.approaches||[]).map(a=>({...a,roadId:roadId(a.road)})),curbs:j.curbs||[]
  }));
  let sourceRegionIndex=0;
  const sourceTerrain=(raw.terrain||[]).map((t,index)=>({
    index,baseTerrain:t.editor_base_terrain===true,editableSource:Boolean(source&&!t.editor_base_terrain&&!t.generated_extension),editorId:t.editor_base_terrain?'published-base-terrain':t.authoring_id||(source&&!t.generated_extension?source.regions?.[sourceRegionIndex++]?.id:null)||'region-'+index,kind:String(t.kind),color:String(t.color||''),barrier:t.barrier===true,elevation:Number(t.elevation)||0,
    generatedExtension:t.generated_extension===true,drawOrder:t.editor_draw_order??0,
    points:(t.points||[]).map(([x,y])=>({x:+x,y:+y}))
  }));
  const extensionTerrain=(raw.terrain||[]).filter(t=>t.generated_extension);
  for(const [index,road] of (raw.roads||[]).entries()){
    const id=roadId(index),points=(road.points||[]).map(([x,y])=>({x:+x,y:+y}));
    const existing=roads.get(id);
    if(existing){
      // Production emits the first section at the source index, then
      // appends its consecutive continuation sections in route order.
      // Retain each physical piece and stitch its shared endpoint once.
      const prior=existing.points.at(-1),first=points[0];
      existing.points.push(...(prior&&first&&Math.hypot(prior.x-first.x,prior.y-first.y)<.005?points.slice(1):points));
      existing.sections.push(index);
      if(road.junctionEnd!==undefined)existing.junctionEnd=road.junctionEnd;
      continue;
    }
    roads.set(id,{anchors:road.editor_grade_source?.anchors||road.anchors||road.points,
      points,sections:[index],elevation:road.editor_grade_source?.elevation??road.elevation,
      width:+road.width,surface:road.surface,junctionStyle:road.junctionStyle,junctionStart:road.junctionStart,junctionEnd:road.junctionEnd,
      street_access:road.street_access===true||['driveway','gravel'].includes(road.kind)});
  }
  for(const item of props){
    if(!item.p||!item.size)continue;
    const key=bucketKey(+item.p[0],+item.p[1],cell);
    if(!buckets.has(key))buckets.set(key,[]);
    buckets.get(key).push(item);
  }
  // The playable map's scenery does not live in the editable authoring
  // document until an object is deliberately adopted. Preserve a separate
  // lightweight, nearby-first browser of the REAL baked assets so the UI
  // never reports "0 objects" for a populated world.
  const spawn=raw.spawn?.position||[sourceSize[0]*.5,sourceSize[1]*.5];
  const assetBrowser=props.filter(item=>Array.isArray(item.p)&&item.p.length>=2&&
    Array.isArray(item.size)&&item.size.length>=2)
    .sort((a,b)=>{
      const dist=item=>(Number(item.p[0])-Number(spawn[0]))**2+
        (Number(item.p[1])-Number(spawn[1]))**2;
      return dist(a)-dist(b);
    });
  const authoredIds=new Set(props.map(prop=>prop.authoring_id).filter(id=>typeof id==='string'));
  preloadGameArtwork();
  return {cell,buckets,roads,junctions,sourceTerrain,propsCount:props.length,
    assetBrowser,authoredIds,sourceSize,extensionTerrain};
}

/** Return a bounded list of the game's REAL scenery without copying the
 * entire procedural world into the source editor. Include protected landmark
 * objects as read-only rows; adopting one would invalidate gameplay sites.
 * This is UI-only metadata and never changes the baked JSON or overlay.
 */
export function browseRuntimeAssets(preview,doc,limit=180){
  if(!preview)return {total:0,rows:[]};
  const ids=new Set((doc.props||[]).map(p=>p.id));
  const replaced=new Set((doc.props||[]).filter(p=>p.replaces)
    .map(p=>sourceKey(p.replaces)));
  const rows=[];
  for(const prop of preview.assetBrowser||[]){
    if((prop.authoring_id&&ids.has(prop.authoring_id))||
        replaced.has(sourceKey(prop)))continue;
    const editable=Boolean(REPLACEABLE_KINDS[prop.kind]&&!prop.poi&&!prop.authoring_id);
    rows.push({source:prop,editable,
      name:String(prop.poi||('Game '+String(prop.kind||'scenery').replaceAll('_',' '))),
      x:Number(prop.p[0]),y:Number(prop.p[1])});
    if(rows.length>=limit)break;
  }
  return {total:preview.propsCount,rows};
}
function hashColor(prop){
  const n=stringSeed(String(prop.kind)+String(prop.seed));
  return ['#819c78','#778c72','#90a481','#6f8670'][n%4];
}
export function drawNative(ctx,prop,scale){
  const kind=String(prop.kind),seed=Number(prop.seed)||0;
  const size=prop.size.map(Number),w=size[0],h=size[1];
  if(scale<.2 && !['house','lodge','garage','shop','showroom',
    'warehouse','building','fuel','lot','forecourt','parked_car'].includes(kind) &&
    seed % (scale<.10?15:6)!==0)return;
  ctx.save();
  ctx.translate(Number(prop.p[0]),Number(prop.p[1]));
  ctx.rotate(Number(prop.angle)||0);
  if(kind==='sidewalk'){
    const points=prop.sidewalk_points||[],factor=prop.sidewalk_scale||[1,1];
    ctx.scale(factor[0],factor[1]);ctx.lineJoin='round';ctx.lineCap='round';
    for(const [extra,color] of [[.3,'#717873'],[.1,'#c1bfb5'],[-.2,'#aeb0a6']]){
      ctx.beginPath();points.forEach((p,i)=>i?ctx.lineTo(p[0],p[1]):ctx.moveTo(p[0],p[1]));
      ctx.lineWidth=(prop.sidewalk_width||3)*1.12+extra;ctx.strokeStyle=color;ctx.stroke();
    }ctx.restore();return;
  }
  if(kind==='lot'||kind==='forecourt'){
    if(kind==='lot')drawParking(ctx,prop);
    else{ctx.fillStyle='#7e8783';ctx.fillRect(-w/2,-h/2,w,h);}
  }else if(kind==='parked_car'){
    const slot=((seed%trafficFiles.length)+trafficFiles.length)%trafficFiles.length;
    const img=imageAt('/game-assets/Vehicles/Traffic%20Vehicles/'+encodeURIComponent(trafficFiles[slot]));
    ctx.fillStyle='#334449';ctx.fillRect(-w/2,-h/2,w,h);
    if(ready(img))ctx.drawImage(img,-w/2,-h/2,w,h);
  }else if(drawStandaloneArt(ctx,prop.asset_kind||kind,size,seed)){
    if(prop.poi){
      const title=String(prop.poi);
      ctx.font='bold '+Math.max(2,Math.min(3,w*.12))+'px sans-serif';
      ctx.textAlign='center';
      ctx.fillStyle='#eed3a3';
      ctx.fillText(title.slice(0,24),0,h*.33,Math.max(5,w*.86));
    }
  }else if(kind==='field'||kind==='garden'){
    ctx.fillStyle=kind==='field'?'#abb48a':'#67945f';
    ctx.globalAlpha=.7;ctx.fillRect(-w/2,-h/2,w,h);
  }else if(kind==='planter'||kind==='bush'){
    ctx.fillStyle=hashColor(prop);ctx.beginPath();
    ctx.ellipse(0,0,w/2,h/2,0,0,Math.PI*2);ctx.fill();
  }else if(kind==='island'){
    ctx.fillStyle='#688d63';ctx.beginPath();ctx.ellipse(0,0,w/2,h/2,0,0,Math.PI*2);ctx.fill();
  }else if(kind==='lamp'||kind==='sign'||kind==='barrier'){
    ctx.fillStyle=kind==='lamp'?'#e3d7ad':'#d0c6a5';
    ctx.fillRect(-w/2,-h/2,Math.max(w,.5),Math.max(h,.5));
  }else if(kind==='dock'){
    ctx.fillStyle='#876a49';ctx.fillRect(-w/2,-h/2,w,h);
  }else if(['tree','pine','palm'].includes(kind)){
    ctx.fillStyle=hashColor(prop);ctx.beginPath();ctx.arc(0,0,w/2,0,Math.PI*2);ctx.fill();
  }else if(prop.solid){
    ctx.fillStyle='#8b9a8d';ctx.fillRect(-w/2,-h/2,w,h);
  }
  ctx.restore();
}
/** Preserve the full-resolution game coastline and water polygon. Imported
 * editing proxies contain <=180 handles and must not repaint the ocean as a
 * coarse polygon. Only actually edited regions use their editable geometry.
 * Keep the original terrain draw order, including riverbank/foam layers.
 */
export function drawRuntimeTerrain(ctx,preview,doc,drawEdited){
  if(!preview?.sourceTerrain)return false;
  const byId=new Map(doc.regions.map(region=>[region.id,region]));
  const sourceHeight=preview.sourceSize[1],sourceWidth=preview.sourceSize[0];
  const clamp=(v,a,b)=>Math.max(a,Math.min(b,v));
  const simplified=(points,max=180)=>{
    const result=points.map(p=>({x:clamp(p.x,0,sourceWidth),y:clamp(p.y,0,sourceHeight)}));
    if(result.length>1&&Math.hypot(result[0].x-result.at(-1).x,result[0].y-result.at(-1).y)<.001)
      result.pop();
    if(result.length<=max)return result;
    return Array.from({length:max},(_,i)=>result[Math.floor(i*result.length/max)]);
  };
  const colors={forest:'#718d70',mountain:'#9baba0',highland:'#9baba0',
    farmland:'#b4bd8a',city:'#b1b6a0',town:'#a3b789',beach:'#e3d4aa',
    ocean:'#82b5b5',water:'#82b5b5',lake:'#82b5b5',
    riverbank:'#c6d9c9',foam:'#c6d9c9'};
  const sourceIds=new Set(preview.sourceTerrain.filter(t=>!t.generatedExtension&&!['foam','riverbank','highland'].includes(t.kind)).map(t=>t.editorId||'region-'+t.index));
  // Collect full-resolution baked polygons before sorting; layer-only edits
  // must never replace an unchanged coastline with simplified edit handles.
  const entries=[];
  for(const terrain of preview.sourceTerrain){
    if(terrain.generatedExtension||terrain.baseTerrain||terrain.editableSource&&!byId.has(terrain.editorId))continue;
    const id=terrain.editorId||'region-'+terrain.index;
    const order=byId.has(id)?(byId.get(id).drawOrder??0):(terrain.drawOrder??0);
    entries.push({terrain,order});
  }
  for(const region of doc.regions)if(!sourceIds.has(region.id))entries.push({region,order:region.drawOrder??0});
  entries.sort((a,b)=>a.order-b.order);
  for(const entry of entries){
    if(entry.region){drawEdited(entry.region);continue;}
    const terrain=entry.terrain;
    const edited=byId.get(terrain.editorId||'region-'+terrain.index);
    if(edited){
      const source=simplified(terrain.points);
      const sameShape=edited.points.length===source.length&&
        edited.points.every((p,i)=>Math.hypot(p.x-source[i].x,p.y-source[i].y)<.025);
      const sourceBiome=terrain.kind==='water'?'lake':
        terrain.kind==='town'?'grass':terrain.kind;
      if(!sameShape||edited.biome!==sourceBiome||Boolean(edited.barrier)!==Boolean(terrain.barrier)||Number(edited.elevation||0)!==Number(terrain.elevation||0)){
        // Changed geometry replaces only this source region in its original
        // draw order; preserve the baked palette for a moved, same-kind coast.
        drawEdited(edited,terrain);
        continue;
      }
    }
    if(terrain.points.length<3)continue;
    ctx.beginPath();
    ctx.moveTo(terrain.points[0].x,terrain.points[0].y);
    for(let i=1;i<terrain.points.length;i++)
      ctx.lineTo(terrain.points[i].x,terrain.points[i].y);
    ctx.closePath();
    ctx.fillStyle=/^[0-9a-f]{6}$/i.test(terrain.color)?'#'+terrain.color:
      colors[terrain.kind]||'#a3b789';
    ctx.fill();
    textureTerrain(ctx,terrain.kind);
  }
  // The ID format alone cannot identify a new region: the editor allocates
  // numeric region-N IDs too. Compare against actual source terrain indices.
  // Derived foam/riverbank/highland are not independent editable regions.
  return true;
}

/** Existing added terrain masks plus a temporary preview of unsaved growth.
 * Only new ground is painted; old world coordinates/polygons are untouched.
 */
export function drawRuntimeExpansion(ctx,preview,doc){
  if(!preview)return;
  const colors={ocean:'#82b5b5',beach:'#e3d4aa',foam:'#c6d9c9'};
  const polygon=(points,color)=>{
    if(points.length<3)return;
    ctx.beginPath();ctx.moveTo(points[0][0],points[0][1]);
    for(let i=1;i<points.length;i++)ctx.lineTo(points[i][0],points[i][1]);
    ctx.closePath();ctx.fillStyle=color;ctx.fill();
    textureTerrain(ctx,Object.keys(colors).find(key=>colors[key]===color)||'grass');
  };
  for(const terrain of preview.extensionTerrain||[])
    polygon(terrain.points,colors[terrain.kind]||'#a3b789');

}

/** Draw the real baked props (including city, parking and forest details).
 * Authored prop IDs are rendered using live editor state instead to avoid
 * overlapping old and new positions before the next bake.
 */
function sourceKey(prop){
  return String(prop.kind)+'|'+String(prop.seed)+'|'+Number(prop.p[0]).toFixed(3)+','+
    Number(prop.p[1]).toFixed(3);
}
/** Pick an unadopted native game object by its rotated visible footprint.
 * The previous small-center radius rejected clicks on most of a house roof.
 * Prefer the nearest candidate when objects have overlapping silhouettes.
 */
export function pickRuntimeProp(preview,doc,point,radius=12){
  if(!preview)return null;
  const excluded=new Set(doc.props.filter(p=>p.replaces).map(p=>sourceKey(p.replaces)));
  let winner=null,best=Infinity,bestLayer=Infinity;
  const cell=preview.cell,x=Math.floor(point.x/cell),y=Math.floor(point.y/cell);
  for(let ix=x-1;ix<=x+1;ix++)for(let iy=y-1;iy<=y+1;iy++)
    for(const prop of preview.buckets.get(ix+','+iy)||[]){
      if(!REPLACEABLE_KINDS[prop.kind]||prop.poi||prop.authoring_id||
          excluded.has(sourceKey(prop))||!prop.size||!prop.p)continue;
      const dx=point.x-Number(prop.p[0]),dy=point.y-Number(prop.p[1]);
      const width=Number(prop.size[0]),height=Number(prop.size[1]);
      if(!(width>0&&height>0))continue;
      const angle=Number(prop.angle)||0,c=Math.cos(angle),s=Math.sin(angle);
      const localX=dx*c+dy*s,localY=-dx*s+dy*c;
      const isBuilding=['house','coastal_house','shop','building','warehouse',
        'garage','workshop','showroom','fuel','cafe','office','hotel','lodge'].includes(prop.kind);
      const padding=isBuilding?Math.min(.45,Math.max(0,radius)*.2):
        Math.min(8,Math.max(0,radius)*.2);
      if(Math.abs(localX)>width/2+padding ||
          Math.abs(localY)>height/2+padding)continue;
      const distance=Math.hypot(dx,dy);
      // Houses/shops sit on top of large terrain-like props (fields, gardens,
      // lots). Never make a ground-cover center hide a visible house roof.
      const layer=['house','coastal_house','shop','building','warehouse',
        'garage','workshop','showroom','fuel'].includes(prop.kind)?0:
        ['field','garden','forecourt','lot','island'].includes(prop.kind)?2:1;
      if(layer<bestLayer||(layer===bestLayer&&distance<best)){
        winner=prop;best=distance;bestLayer=layer;
      }
    }
  return winner;
}
export function drawRuntimeScenery(ctx,preview,bounds,doc,scale=1){
  if(!preview)return;
  const ids=new Set(doc.props.map(p=>p.id));
  const replaced=new Set(doc.props.filter(p=>p.replaces).map(p=>sourceKey(p.replaces)));
  const cell=preview.cell,area=bounds||{minX:0,minY:0,maxX:doc.world.width,maxY:doc.world.height};
  const x0=Math.max(0,Math.floor(area.minX/cell)-1),y0=Math.max(0,Math.floor(area.minY/cell)-1);
  const x1=Math.min(Math.ceil(doc.world.width/cell),Math.floor(area.maxX/cell)+1);
  const y1=Math.min(Math.ceil(doc.world.height/cell),Math.floor(area.maxY/cell)+1);
  const visibleProps=[];
  for(let x=x0;x<=x1;x++)for(let y=y0;y<=y1;y++){
    for(const prop of preview.buckets.get(x+','+y)||[]){
      if((prop.authoring_id&&ids.has(prop.authoring_id))||replaced.has(sourceKey(prop)))continue;
      const px=Number(prop.p[0]),py=Number(prop.p[1]);
      const pad=Math.max(+prop.size[0],+prop.size[1])*.75+3;
      if(px+pad<area.minX||px-pad>area.maxX||py+pad<area.minY||py-pad>area.maxY)continue;
      visibleProps.push(prop);
    }
  }
  visibleProps.sort((a,b)=>(a.editor_draw_order??0)-(b.editor_draw_order??0));
  for(const prop of visibleProps)drawNative(ctx,prop,scale);
}
