/** Current published map transport. The exact authored source is authoritative;
 * compiled geometry is only the read-only preview. Never follow arbitrary paths. */
import {normalizeWorld} from './world-model.js';
export const MAP_MAX_WIDTH=24000,MAP_MAX_HEIGHT=24000;
export function publishedPaths(value){
  if(value?.format!=='streetbound.active-world'||value.version!==1||value.mode!=='published')
    throw new TypeError('No valid published game map is selected.');
  const match=/^res:\/\/worlds\/published\/world-([a-f0-9]{20})\.world\.json$/.exec(value.archive);
  if(!match||value.source!==`res://worlds/published/source-${match[1]}.world.json`||
    !/^[a-f0-9]{64}$/.test(value.source_sha256)||typeof value.name!=='string'||
    !/^[A-Za-z0-9_.-]{1,100}\.world\.json$/.test(value.id))
    throw new TypeError('Invalid published map manifest.');
  return {archive:'/'+value.archive.slice(6),source:'/'+value.source.slice(6),digest:match[1],sourceSha:value.source_sha256};
}
async function getBytes(fetcher,path){
  const response=await fetcher(path,{cache:'no-store'});
  if(!response.ok)throw new Error('Cannot load published game map: '+path);
  return new Uint8Array(await response.arrayBuffer());
}
const decode=bytes=>JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(bytes));
async function sha(bytes){
  if(!globalThis.crypto?.subtle)throw new Error('Map verification requires a secure browser context or localhost.');
  const digest=await crypto.subtle.digest('SHA-256',bytes);
  return [...new Uint8Array(digest)].map(v=>v.toString(16).padStart(2,'0')).join('');
}
export async function loadPublishedMap(fetcher=fetch){
  const manifest=decode(await getBytes(fetcher,'/worlds/active-world.json')),paths=publishedPaths(manifest);
  const [sourceBytes,archiveBytes]=await Promise.all([getBytes(fetcher,paths.source),getBytes(fetcher,paths.archive)]);
  const [sourceSha,worldSha]=await Promise.all([sha(sourceBytes),sha(archiveBytes)]);
  if(sourceSha!==paths.sourceSha||!worldSha.startsWith(paths.digest))throw new Error('Published map integrity check failed.');
  const source=decode(sourceBytes),raw=decode(archiveBytes);
  if(source.customMap!==true||raw.format!=='streetbound.streamed-world'||raw.version!==1||
    raw.editor_world_id!==manifest.id||raw.editor_source_sha256!==sourceSha||
    raw.name!==manifest.name||source.name!==manifest.name)throw new Error('Published map source/archive identity mismatch.');
  const doc=normalizeWorld(source);
  return {manifest,doc,raw,worldSha};
}
export function expandPublishedWorld(doc,{width,height}){
  if(!doc.customMap)throw new TypeError('Open a custom map before expanding.');
  if(!Number.isInteger(width)||!Number.isInteger(height)||width<doc.world.width||height<doc.world.height||
    width>MAP_MAX_WIDTH||height>MAP_MAX_HEIGHT)throw new RangeError('Only increase the east or south edges within supported map limits.');
  if(width===doc.world.width&&height===doc.world.height)return doc;
  return {...doc,world:{...doc.world,width,height}};
}
