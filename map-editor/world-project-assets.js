import {originalArtRoutes} from './original-art-routes.js';
const registry=new Map();
let previewEnabled=false;
const pausedPath=path=>path.includes('/Skyline/')||path.includes('/Breakwater/')||path.endsWith('/Crown and Chip Casino.webp');
function routeFor(path){return previewEnabled?null:(originalArtRoutes[path]||null);}
const types=new Set(['house','building','warehouse','garage','gas_station','industrial_prop','road_prop','ground_decal','oak','pine','palm','bush','rock','boulder','decorative_vehicle']);
const sizes={house:[12,17],building:[22,29],warehouse:[28,37],garage:[20,21],gas_station:[18,17],
  industrial_prop:[4,4],road_prop:[3,3],ground_decal:[4,4],oak:[7,7],pine:[7,7],palm:[6.5,6.5],bush:[2.5,2.5],rock:[3,2.5],boulder:[4.5,3.4],decorative_vehicle:[1.9,4.6]};
export const projectAssetId=id=>typeof id==='string'&&/^project-[a-f0-9]{24}$/.test(id);
export const projectAssetPath=path=>typeof path==='string'&&
  (path.startsWith('Buildings/')||path.startsWith('Map Building Assets/')||path.startsWith('Vehicles/'))&&
  !/[\\:\x00-\x1f]/.test(path)&&!path.split('/').some(p=>!p||p==='.'||p==='..')&&/\.(png|webp|svg)$/i.test(path)&&!path.toLowerCase().split('/').includes('sprite sheets');
export const projectAssetUrl=path=>'/game-assets/'+path.split('/').map(encodeURIComponent).join('/');
export const projectAssetTypes=types;
export function setProjectAssets(assets,{reviewedPreview=false}={}){
  registry.clear();
  previewEnabled=reviewedPreview;
  for(const item of assets||[])if(projectAssetId(item.id)&&projectAssetPath(item.path)&&types.has(item.type)&&
    Number.isFinite(item.width)&&item.width>0&&Number.isFinite(item.height)&&item.height>0&&
    !item.region&&(item.path.startsWith('Vehicles/')===(item.type==='decorative_vehicle'))&&
    ['solid','none'].includes(item.collision??'solid'))
    {
      const reviewed=reviewedPreview&&typeof item.preview==='string'&&/^[a-z0-9-]+$/.test(item.preview);
      const route=routeFor(item.path);
      const displayPath=route?.[0]||item.path;
      const stamp=route?item.displayVersion:item.src?.split('?v=')[1];
      const src=reviewed?projectAssetUrl('Skyline/'+item.preview+'.webp')+'?v='+encodeURIComponent(item.previewVersion||''):
        projectAssetUrl(displayPath)+'?v='+encodeURIComponent(stamp||'');
      registry.set(item.id,{...item,src,pausedArt:!reviewedPreview&&pausedPath(item.path),displayQuarterTurns:route?.[1]||0});
    }
}
export const projectAssets=()=>[...registry.values()].filter(item=>!item.pausedArt&&!item.legacyArt);
export function projectArtwork(prop){
  if(!projectAssetId(prop.assetId)||!types.has(prop.type)||prop.assetRegion?.length)return null;
  const known=registry.get(prop.assetId);
  const path=known?.path||prop.assetPath;
  if(!projectAssetPath(path)||path.startsWith('Vehicles/')!==(prop.type==='decorative_vehicle')||(known&&known.type!==prop.type))return null;
  let size=prop.assetSize;
  if(!Array.isArray(size)||size.length!==2||!size.every(v=>Number.isFinite(v)&&v>0&&v<=100)){
    if(!known)return null;
    if(known.worldSize)size=known.worldSize;
    else{
      const base=sizes[prop.type],ratio=Math.min(base[0]/known.width,base[1]/known.height);
      size=[known.width*ratio,known.height*ratio].map(v=>+v.toFixed(6));
    }
  }
  const route=routeFor(path);
  return {id:prop.assetId,path,size,src:known?.src||projectAssetUrl(route?.[0]||path),quarterTurns:known?.displayQuarterTurns??route?.[1]??0,
    region:null,
    collision:['none','solid'].includes(prop.assetCollision)?prop.assetCollision:(known?.collision||'solid')};
}
