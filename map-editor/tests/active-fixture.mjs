import {readFileSync} from 'node:fs';
import {parseWorld} from '../world-model.js';
const root=new URL('../../',import.meta.url);
export const manifest=JSON.parse(readFileSync(new URL('worlds/active-world.json',root),'utf8'));
export const archive=()=>JSON.parse(readFileSync(new URL(manifest.archive.replace(/^res:\/\//,''),root),'utf8'));
export const authored=()=>parseWorld(readFileSync(new URL(manifest.source.replace(/^res:\/\//,''),root),'utf8'));
