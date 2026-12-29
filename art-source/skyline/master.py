"""Reconcile authored identities, dynamic slots and repository dependencies, without touching a world."""
from pathlib import Path
from collections import Counter,defaultdict
import argparse,csv,hashlib,io,json,re,subprocess,sys,unicodedata

HERE=Path(__file__).resolve().parent
ROOT=HERE.parents[1]
sys.path.insert(0,str(HERE.parent/'environment'))
from inventory import inventory,read

def norm(s):
    return unicodedata.normalize('NFC',s.removeprefix('res://').removeprefix('assets/'))

def digest(p):
    return hashlib.sha256((ROOT/p).read_bytes()).hexdigest()

def constant(path,key):
    return json.JSONDecoder().raw_decode((ROOT/path).read_text().split('const '+key+' := ',1)[1])[0]

ART='scripts/world/coast_art.gd'
SCENE='scripts/world/coast_scenery.gd'
TRAFFIC='scripts/world/traffic_car.gd'
UP='scripts/vehicle/upgrade_parts.gd'
UI='scripts/ui/quick_upgrades_overlay.gd'
ROUTE='scripts/visual/skyline_assets.gd'
DEFAULT_WORLD=json.loads((ROOT/'worlds/testing-map.json').read_text())['archive'].removeprefix('res://')
SURFACES=set('field sidewalk lot island start_line finish_line forecourt parking guardrail drag_prep drag_lane_mark'.split())
OBJECTS=set('grandstand bush sign barrier garden planter rock dock lamp drag_tree drag_scoreboard stunt_ramp player_garage'.split())
VEHICLES=('Playable','Traffic','Police','Unidentified')
SOURCES=('player_vehicle_catalog','player_vehicle_additions','police_vehicle_catalog','vehicle_asset_exclusions')
GROUPS={'player':'Playable','traffic':'Traffic','police':'Police','unidentified':'Unidentified'}
DYNAMIC={'Playable':['PlayerVehicleCatalog','MotorFinish','VehicleOwnership'],
         'Police':['police_vehicle_catalog.json','PolicePursuit'],
         'Traffic':['TrafficCar'],'Inventory':['UpgradeParts','QuickUpgradesOverlay']}
EXTENSIONS={'.png','.webp','.jpg','.jpeg','.svg','.tga','.glb','.gltf','.blend','.obj','.wav','.ogg','.mp3','.gdshader','.gdshaderinc','.tres','.tscn','.translation','.ttf','.otf'}

ATLAS_KEYS="house cottage cafe workshop oak pine palm rocks".split()
def atlas_region(index):
    # ART_NOTES.md fixes the 4x2 order. Integer edges partition odd-sized rows exactly.
    from PIL import Image
    with Image.open(ROOT/"assets/scenery/morrow-atlas-v1.png") as im:
        x,y=index%4,index//4
        return [x*im.width//4,y*im.height//2,(x+1)*im.width//4,(y+1)*im.height//2]

def identity_issue(key,v):
    if key=='unidentified-lotus':
        return 'Unlabelled Lotus image. No catalog ID, trim, dimensions, or confirmed match among the six registered Lotus models.'
    if key in ('dodge-charger','dodge-challenger'):
        return 'The Scatpack artwork filename conflicts with the 2023 R/T 5.7 HEMI specification. Confirm the represented trim.'
    if key=='audi-rsq5':
        return 'The RSQ5 file and ID carry a provisional 2021 variant with no confirmed production model or trim.'
    if key=='tesla-plaid':
        return 'The Plaid filename does not identify the underlying model. The catalog calls the 2024 variant provisional.'
    return ('Source flagged unverified. The image lacks confirmation of the listed '+str(v.get('reference_year',''))+
            ' '+str(v.get('reference_trim',key))+' configuration. Verify trim and generation before sculpting.')

def tracked():
    return sorted(unicodedata.normalize('NFC',p) for p in subprocess.check_output(
        ['git','ls-files','-z'],cwd=ROOT).decode().split('\0') if p)

def metrics(rows):
    n=len(rows)
    bad=sum(not a['suitable'] for a in rows)
    valid=sum(a['validated'] for a in rows)
    out=dict(total=n,suitable=n-bad,unsuitable=bad,remaining=n-bad-valid,
             completion=round(100*valid/(n-bad),2) if n>bad else None)
    for key in ('source','created','improve','approved','integrated','validated','blocked'):
        out[key]=sum(bool(a.get(key)) for a in rows)
    return out

def master():
    files=tracked()
    stock=read(HERE/'stock.json')
    grades=set()
    registry={}
    for name in SOURCES:
        path='data/'+name+'.json'
        doc=read(ROOT/path)
        for v in doc.get('vehicles',doc.get('assets',[])):
            k=norm(v['texture'])
            assert k not in registry,k
            registry[k]=(path,v.get('role','police' if name.startswith('police') else 'player'),v)
    shops={norm(v['texture']):v for v in read(ROOT/'data/dealerships.json')['shops']}
    traffic=re.findall(r'"(res://assets/Vehicles/Traffic Vehicles/[^"]+)"',(ROOT/TRAFFIC).read_text())
    assert len(traffic)==sum(role=='traffic' for _,role,_ in registry.values())
    templates_by_id={}
    parts=defaultdict(list)
    for p in read(ROOT/'data/upgrade_parts.json')['parts']+list(constant(UP,'BLACK_MARKET').values()):
        assert p['id'] not in templates_by_id
        templates_by_id[p['id']]={'name':p['name'],'slot':p['slot'],'source':UP if p['id'].startswith('bm-') else 'data/upgrade_parts.json'}
        parts[p['slot']].append(p['id'])
    catalog=inventory()['assets']
    old={norm(r['original']):r for r in catalog if r['integration']=='Catalog'}
    rows={}; lookup={}; ids={}; resources={}; unresolved=Counter()
    default=constant(ROUTE,'APPROVED')
    runtime_keys=set()
    ledger=read(HERE/'review.json')
    def add(key,name,cat,path='',suitable=True,**meta):
        if key in rows:raise ValueError(key)
        a=rows[key]=dict(id=key,name=name,category=cat,path=path,suitable=suitable,
            source='',created=False,improve=False,approved=False,integrated=False,validated=False,
            blocked=False,reason='',systems=set(),maps=Counter(),aliases=[],**meta)
        if path:link(a,path)
        return a
    def link(a,path):
        raw=norm(path)
        if raw in lookup and lookup[raw]!=a['id']:raise ValueError(path)
        lookup[raw]=a['id']
        if path.startswith('assets/') or path in files:resources[path]=a['id']
        if path!=a['path']:a['aliases'].append(path)
    for r in catalog:
        rel=norm(r['path']); name=r['name']; key=r['id']; cat=r['category']
        if r['integration']=='Catalog' or rel=='player_car.png':continue
        if 'Shipping Containers/' in rel and not name.startswith('Blue '):continue
        if rel in registry:
            source,role,v=registry[rel]
            cat=GROUPS[role]
            key=v.get('id') or ('traffic-%02d'%v['slot'] if role=='traffic' else 'unidentified-lotus')
            name=v.get('display_name',name)
            if role=='unidentified':name='Lotus · unidentified'
        elif rel.startswith('ui/inventory/'):
            cat='Inventory';key='part:'+name
        elif rel.startswith('ToolkitArt/tree_'):
            cat='Nature';key=name
        elif rel.endswith('warehouse_01.png'):cat='Buildings'
        elif rel.endswith('/Grid Lines.png') or name=='Grid Lines':cat='2D & data'
        elif rel.startswith('audio/'):cat='Audio'
        elif cat=='Other':cat='2D & data'
        ok=cat not in ('Audio','Other','2D & data')
        a=add(key,name,cat,'assets/'+rel,ok,pixels=r['pixels'],worldSize=r['worldSize'],
              collision=r['collision'],kind=r['type'])
        if not ok:a['reason']='Flat graphic, map field, material, reference or sound'
        if key!=r['id'] or key.startswith('project-'):
            a['paletteId']=r['id']
        if r['id'].startswith('project-'):
            ids[r['id']]=key
            a['systems'].update(['tools/project_asset_catalog.py','tools/prepare_scenery.gd',ART,SCENE,
                'map-editor/world-editor.js','scripts/dev/native_map_edit_session.gd','scripts/world/coast_chunk.gd',
                'scripts/world/coast_shadows.gd','scripts/dev/building_selection_footprint.gd'])
        if rel in registry:
            a.update({k:v[k] for k in ('brand','model','kind','length_m','width_m','wheelbase_m','slot',
                'source_model_unverified','dealership_id','required_player_level','price_usd','reference_year',
                'reference_trim','sprite_rotation_degrees','min_wanted') if k in v})
            a['systems'].add(source)
            a['stockDefinition']=v
            if v.get('dealership_id'):
                a['systems'].add('scripts/world/dealership_config.gd')
            if role=='player':
                a['grade'],a['score']=stock[key]
                grades.add(key)
                a['systems'].update(['scripts/visual/motor_finish.gd','scripts/ui/dealership_menu.gd',UP])
            if role=='traffic':
                assert norm(traffic[v['slot']])==rel
                a['systems'].add(TRAFFIC)
            if role=='unidentified' or v.get('source_model_unverified'):
                a.update(blocked=True,reason=identity_issue(key,v))
        if rel in shops:
            a['site']=shops[rel]['id'];a['systems'].add('data/dealerships.json')
        prior=old.get(rel,r)
        if prior.get('source'):
            a.update(source=prior['source'],created=True,improve=True,recipe=prior.get('recipe'),
                     reason='Check silhouette, material detail and in-game fit against original')
            if prior is not r:
                a.update(option=prior['name'],optionId=prior['id'],optionPath='assets/'+prior['path'])
                ids[prior['id']]=key
                link(a,a['optionPath'])
            elif r['integration']=='Prior integration':
                a.update(integrated=True,reason='Earlier integration needs full visual recheck')
    assert grades==set(stock) and set(registry)<=set(lookup) and set(shops)<=set(lookup)
    for r in catalog:
        if 'Shipping Containers/' in r['path'] and not r['name'].startswith('Blue '):
            canonical=lookup['Map Building Assets/Shipping Containers/Blue Shipping Container.png']
            link(rows[canonical],'assets/'+r['path'])
            ids[r['id']]=canonical
    porsche=rows[lookup['Vehicles/Porsche/911 GT3 RS.png']]
    for alias in ['assets/player_car.png','Top-Down Porsche GT3 RS Blueprint.png']:link(porsche,alias)
    for alias in ['art-source/casino/Crown and Chip Casino.blend','art-source/casino/exterior-preview.jpg']:
        link(next(a for a in rows.values() if a['name']=='Crown and Chip Casino'),alias)
    for slot,templates in parts.items():
        key='part:'+slot
        if key not in rows:add(key,slot,'Inventory',origin=UI+'#'+slot)
        a=rows[key]
        a.update(templates=templates,collision='UI only')
        a['systems'].update([UP,UI,ROUTE,'scripts/vehicle/vehicle_ownership.gd'])
        if a['path']:a['systems'].update(['data/upgrade_parts.json','scripts/vehicle/activity_loot.gd','scripts/vehicle/reward_inbox.gd'])
    for path in files:
        ext=Path(path).suffix.lower()
        if ext not in EXTENSIONS or path in resources:continue
        if path.startswith('assets/Skyline/'):continue
        code=ext in ('.tscn','.tres','.translation','.gdshader','.gdshaderinc','.svg')
        a=add('res://'+path,Path(path).stem,'Resources' if code else 'Unclassified',path,not code)
        a.update(blocked=not code,reason='Scene, logic, localization or vector map' if code else 'Classify new file before modeling')
    for k in sorted(OBJECTS|SURFACES):
        a=add('draw:'+k,k,'Surfaces' if k in SURFACES else 'Procedural',suitable=k in OBJECTS)
        a['systems'].add(SCENE)
        a['reason']='Keep parametric surface or marking' if k in SURFACES else 'Capture native draw function and footprint'
    for i,name in enumerate(ATLAS_KEYS):
        a=add('atlas:'+name,'Legacy atlas '+name,'Atlas',blocked_region=name)
        a.update(blocked=True,atlasRect=atlas_region(i),reason='Identified '+name+
                 ' cell. The legacy sheet has no live region consumer. Project scenery requires standalone assets. Match the existing ID before routing.')
        a['systems'].add('assets/scenery/ART_NOTES.md')
        a['systems'].add('assets/scenery/morrow-atlas-v1.png')
    for key,review in ledger.items():
        a=rows[key]
        a.update(source=review['source'],created=True,reason=review['reason'],improve=True)
        if 'study' in review:a['study']=review['study']
        if 'rig' in review:a['rig']=review['rig']
        if 'render' in review:a['render']=review['render']
        if 'sha256' not in review:continue
        k=review.get('key',key.split(':')[-1])
        runtime_keys.add(k)
        a['systems'].add(ROUTE)
        art='assets/Skyline/'+k+'.webp'
        link(a,art)
        exact=digest(art)==review['sha256'] and k in default
        for paint,sha in review.get('finishes',{}).items():
            runtime_keys.add(paint)
            texture='assets/Skyline/'+paint+'.webp'
            link(a,texture)
            exact=exact and digest(texture)==sha and paint in default
        if a['path'] and 'original' in review:
            exact=exact and digest(a['path'])==review['original']
        valid=exact and bool(a['source']) and (ROOT/a['source']).is_file() and all(review.get(v) for v in ('visual','game','geometry','tests'))
        a.update(approved=bool(exact and review.get('visual')),integrated=k in default,
                 validated=bool(valid),improve=not valid,receipt=review,runtime=art)
        if not valid:a['reason']='Recheck replacement and missing or stale evidence'
    assert set(default)==runtime_keys and len(set(default))==len(default)
    assert not [p for p in files if Path(p).suffix.lower() in EXTENSIONS and p not in resources]
    result=finish(rows,files,resources,lookup,ids,traffic,unresolved)
    result['templateIndex']=templates_by_id
    result['paletteIndex']=ids
    return result

def finish(rows,files,resources,lookup,ids,traffic,unresolved):
    # This inventory is generated from the Git index, not the player's local
    # PLAY selection. A locally published map may be private and untracked.
    active=json.loads(subprocess.check_output(
        ['git','show',':worlds/active-world.json'],cwd=ROOT))['archive'].removeprefix('res://')
    building=constant(ART,'BUILDING_ART')
    pilot=constant('scripts/world/downtown_block_pilot.gd','SPRITES')
    variants=defaultdict(Counter)
    maps={}; uses=defaultdict(set); scripts={}; dynamic=[]
    def resolver(p):
        kind=p.get('kind','')
        sprite=p.get('asset_kind',kind)
        seed=int(p.get('seed',0))
        if kind=='garage' and p.get('poi')=='Laurel Motor House':return 'draw:player_garage'
        if 'downtown_pilot_style' in p:return pilot[int(p['downtown_pilot_style'])]
        if kind==sprite and not set(p).intersection(('asset_path','authoring_id','editor_source_id','poi','downtown_pilot_style')):
            if kind=='tree' and seed%4==1:return 'Map Building Assets/Nature/Breakwater/Bay Laurel.webp'
            size=p.get('size',[])
            if seed%4==0 and len(size)==2 and size[1]:
                ratio=size[0]/size[1]
                if kind=='tree' and .8<=ratio<=1.3:return 'ToolkitArt/tree_0%d.png'%(1+seed//4%2)
                if kind=='warehouse' and 1.1<=ratio<=1.65:return 'ToolkitArt/warehouse_01.png'
        if sprite in building:return building[sprite][seed%len(building[sprite])]
        if sprite in ('tree','pine','palm'):return 'ToolkitArt/tree_0%d.png'%(1+seed%2)
        if kind=='parked_car':return norm(traffic[seed%len(traffic)])
        return 'draw:'+kind
    for path in files:
        if path.endswith('.world.json'):
            data=read(ROOT/path)
            if not isinstance(data,dict):continue
            props=data.get('props',[])
            mode='fixture' if 'tests/' in path else 'active' if path==active else 'base' if path==DEFAULT_WORLD else 'archive' if any('kind' in p for p in props) else 'authoring'
            tally=Counter()
            for p in props:
                refs=[norm(p.get(k,'')) for k in ('asset_path','assetPath','facade_path','facadePath') if p.get(k)]
                ident=p.get('assetId',p.get('asset_id'))
                if not refs and ident and ident.startswith('game-') and not p.get('kind'):
                    # Authoring records have no runtime seed. Keep a binding, never guess a variant.
                    tally['binding.'+ident]+=1
                    continue
                if not refs and ident and not ident.startswith('game-'):refs=[ids.get(ident,ident)]
                if not refs and p.get('kind'):refs=[resolver(p)]
                if not refs:
                    tally['authoringDefaults']+=1
                    tally['type.'+str(p.get('type'))]+=1
                for ref in refs:
                    key=lookup.get(ref,ref)
                    if key in rows:
                        rows[key]['maps'][path]+=1
                        variants[ref][path]+=1
                        tally['references']+=1
                    else:
                        unresolved[(path,ref)]+=1
                        tally['unknown']+=1
            maps[path]=dict(mode=mode,props=len(props),**tally)
            continue
        if Path(path).suffix not in {'.gd','.tscn','.tres','.gdshader','.gdshaderinc','.godot','.mjs','.js','.py','.json','.cfg'}:continue
        if path.startswith(('art-source/','tests/','map-editor/tests/')):continue
        code=(ROOT/path).read_text(encoding='utf8')
        scripts[path]=code
        for ref in re.findall(r"""['"]((?:res://|assets/|Map Building Assets/|Vehicles/)[^'"\n]+)['"]""",code):
            key=lookup.get(norm(ref))
            if key:rows[key]['systems'].add(path)
        for i,line in enumerate(code.splitlines(),1):
            if re.search(r'\b(?:load|ResourceLoader\.load|project_sprite|load_threaded_request)\(\s*[^"\s\']',line):
                dynamic.append([path,i,line.strip()[:145]])
    for path,code in scripts.items():
        for ref in re.findall(r"""res://([^"'\n]+?\.(?:gd|tscn|tres|json|gdshader))\b""",code):
            uses[ref].add(path)
    # Named GDScript classes create dependencies without a preload path.
    names={}
    for path,code in scripts.items():
        if path.endswith('.gd'):
            tag=re.search(r'^class_name\s+(\w+)',code,re.M)
            if tag:names[tag[1]]=path
    for path,code in scripts.items():
        if not path.endswith('.gd'):continue
        for word in set(re.findall(r'\b[A-Za-z_]\w*\b',code)) & names.keys():
            if names[word]!=path:uses[names[word]].add(path)
    dynamic_roles={k:{p for p,s in scripts.items() if any(t in s for t in terms)} for k,terms in DYNAMIC.items()}
    audio=read(ROOT/'data/pending_vehicle_audio_profiles.json')
    bindings={}
    for kind in ('tree','pine','palm','rock','house','coastal_house','shop','garage'):
        paths=building.get(kind,['ToolkitArt/tree_01.png','ToolkitArt/tree_02.png'] if kind!='rock' else ['draw:rock'])
        bindings['game-'+kind]=[lookup.get(k,k) for k in paths]
        for ident in bindings['game-'+kind]:
            rows[ident]['systems'].update([SCENE,ART,'scripts/dev/native_map_edit_session.gd','map-editor/runtime-preview.js'])
    for entry in audio['profiles']:
        if entry['id'] in rows:rows[entry['id']]['systems'].add('data/pending_vehicle_audio_profiles.json')
    order=[]
    for a in rows.values():
        a['systems'].update(dynamic_roles.get(a['category'],()))
        if a.get('paletteId','').startswith('project-'):
            a['systems'].update(uses.get(ART,()))
        if a['category'] in VEHICLES:a['systems'].add('scripts/world/asset_locator.gd')
        a['systems'].update(uses.get(a['path'],()))
        a['systems']=sorted(a['systems'])
        a['active']=a['maps'][active]
        a['bundled_default']=a['maps'][DEFAULT_WORLD]
        if not a['suitable']:state='Excluded'
        elif a['blocked']:state='Blocked'
        elif a['validated']:state='Validated'
        elif a['approved']:state='Validate'
        elif a['improve']:state='Revise'
        else:state='Inspect'
        a['state']=state
        a['production']={'Excluded':'Unsuitable','Blocked':'Blocked','Validated':'Validated','Validate':'Integrated' if a['integrated'] else 'Visually approved','Revise':'Requires improvement','Inspect':'Not started'}[state]
        if state=='Revise' and not a['reason']:
            a['production']='Rendered' if a.get('render') else 'Modeling'
        # Never promote a test fixture, archive duplicate or colorway by frequency.
        a['priority']=a['active']*20+min(250,a['bundled_default'])+({'Playable':90,'Traffic':140,'Police':80,'Inventory':160}.get(a['category'],0))
        if state in ('Revise','Inspect','Validate'):order.append(a)
    order.sort(key=lambda a:(-a['priority'],a['id']))
    for i,a in enumerate(order,1):a['rank']=i
    assets=sorted(rows.values(),key=lambda a:(a.get('rank',10**7),a['category'],a['id']))
    return dict(schema=3,objective='All suitable source identities',total=metrics(assets),
        groups={cat:metrics([a for a in assets if a['category']==cat]) for cat in sorted(set(a['category'] for a in assets))},
        gradeCounts=Counter(a['grade'] for a in assets if 'grade' in a),active=active,maps=maps,
        variantUsage={p:dict(counts) for p,counts in sorted(variants.items())},
        unresolved=[[p,k,n] for (p,k),n in unresolved.items()],resources=resources,
        consumers={p:sorted(v) for p,v in sorted(uses.items()) if p in scripts},
        dynamicSites=dynamic,filesScanned=len(files),assets=assets,builtins=bindings,
        audioOnly=[dict(id=p['id'],name=p['display_name']) for p in audio['profiles'] if p['id'] not in rows],
        audioList=dict(total=audio['source_entry_count'],aliases=audio['existing_aliases'],matched=audio['existing_exact_count']),
        shops=read(ROOT/'data/dealerships.json')['shops'],
        scope=['IDs own variants and catalog aliases. Each vehicle stays distinct.',
               'Systems combine literal references and applicable registry consumers. See consumers for reverse dependencies.',
               'Maps are per-file counts. Authored source and compiled archive overlap. Only the active archive drives active counts.',
               'Dynamic sites require runtime confirmation. Fixtures, code and asset files in the Git index are scanned, not personal saves.'])

def queue(data):
    f=io.StringIO()
    fields='rank id name category brand grade score dealership_id state source active bundled_default path production reason'.split()
    w=csv.DictWriter(f,fields,extrasaction='ignore',lineterminator='\n')
    w.writeheader()
    w.writerows(data['assets'])
    return f.getvalue()

def editor_previews(data):
    """Only publish routes whose original and replacement hashes passed review."""
    out={}
    for a in data['assets']:
        if not a['validated'] or not a['path'].startswith(('assets/Map Building Assets/','assets/Vehicles/')):
            continue
        receipt=a['receipt']
        if receipt['key']=='laurel':continue  # Location-specific facade override.
        relative=a['path'].removeprefix('assets/')
        out[relative]=receipt['key']
        for finish in receipt.get('finishes',{}):
            paint=finish.removeprefix('iso-').capitalize()
            out[relative.replace('Blue Shipping Container',paint+' Shipping Container')]=finish
    return json.dumps(out,sort_keys=True,indent=2)+'\n'


if __name__=='__main__':
    cli=argparse.ArgumentParser()
    cli.add_argument('--write',action='store_true')
    cli.add_argument('--check',action='store_true')
    cli.add_argument('--out',type=Path,default=ROOT/'.runtime/skyline-master.json')
    cli.add_argument('--next',type=int,default=8)
    args=cli.parse_args()
    data=master()
    csvpath=HERE/'queue.csv'
    previews=HERE/'previews.json'
    if args.write:
        csvpath.write_text(queue(data),encoding='utf8')
        previews.write_text(editor_previews(data),encoding='utf8')
    if args.check and previews.read_text(encoding='utf8')!=editor_previews(data):
        raise SystemExit('Stale editor previews. Inspect master before refreshing.')
    if args.check and (csvpath.read_text(encoding='utf8')!=queue(data) or data['unresolved']):
        raise SystemExit('Unresolved paths or stale queue. Inspect master before refreshing.')
    args.out.parent.mkdir(exist_ok=True,parents=True)
    args.out.write_text(json.dumps(data,ensure_ascii=False,indent=1)+'\n',encoding='utf8')
    print(data['total'],len(data['unresolved']),'unresolved')
    for a in data['assets']:
        if a.get('rank',10**7)<=args.next:print(a['rank'],a['id'],a['name'],a['state'],a['active'],a['bundled_default'])
