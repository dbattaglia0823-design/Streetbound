"""Produce an offline contact index. Optional review media lives outside the game and Git."""
import argparse,base64,hashlib,io,json,re
from pathlib import Path
from PIL import Image
from master import master,ROOT,HERE,UI

def data_uri(data,mime='webp'):
    return 'data:image/'+mime+';base64,'+base64.b64encode(data).decode()

def main(destination,media):
    d=master()
    destination.parent.mkdir(exist_ok=True,parents=True)
    if media:
        for a in d["assets"]:
            extra_file=media/(a["id"]+"-mounts.json")
            if extra_file.is_file() and a["source"].endswith("fleet.py"):
                a["modelFit"]=json.loads(extra_file.read_text())
    if media and (media/"performance.json").exists():
        d["benchmark"]=json.loads((media/"performance.json").read_text())
    destination.with_suffix(".json").write_text(json.dumps(d,ensure_ascii=False,indent=1)+"\n")
    pool={}
    overlay=(ROOT/UI).read_text()
    svg=re.search("var svg := '(.*?)'\\+str.*?\\+'(.*?)'",overlay).groups()
    cache=ROOT/'.runtime/skyline-thumbs'
    cache.mkdir(parents=True,exist_ok=True)
    def image(path,sz=0):
        if not path.is_file():return None
        ref=path.name+str(sz)+hashlib.md5(str(path.relative_to(ROOT) if path.is_relative_to(ROOT) else path.name).encode()).hexdigest()[:8]
        if ref in pool:return ref
        if path.suffix=='.svg':
            pool[ref]=data_uri(path.read_bytes(),'svg+xml')
            return ref
        if path.suffix not in ['.png','.webp','.jpg']:return None
        if not sz:
            with Image.open(path) as media_file:
                media_file.load()
                if media_file.format!='WEBP':raise ValueError('Expected a WebP preview '+str(path))
        if sz:
            c=cache/(ref+str(path.stat().st_mtime_ns)+'.webp')
            if not c.exists():
                with Image.open(path) as im:
                    im.thumbnail((sz,sz),Image.Resampling.LANCZOS)
                    im.save(c,'WEBP',quality=91)
            path=c
        pool[ref]=data_uri(path.read_bytes())
        return ref
    def extra(label):
        if media is None:return None
        return image(media/(label+'.webp'))
    for a in d['assets']:
        k=a['id']
        a.pop('stockDefinition',None)
        if a.get('templates'):a['partNames']=[d['templateIndex'][v]['name'] for v in a['templates']]
        pics={}
        def show(name,photo):
            if photo:pics[name]=photo
        slot=k.split(':')[-1]
        if k.startswith('draw:'):show('Original',extra('original-draw-'+slot))
        if a['path']:
            show('Original',image(ROOT/a['path'],420 if a['created'] or a['active'] or a['category']=='Inventory' else 154))
        if a['category']=='Inventory' and not a['path']:
            shape=re.search('"'+slot+'": \'(.*?)\'',overlay)[1]
            pool[k]=data_uri((svg[0]+shape+svg[1]).encode(),'svg+xml')
            show('Original',k)
        if k.startswith('atlas:'):
            atlas=ROOT/'assets/scenery/morrow-atlas-v1.png'
            with Image.open(atlas) as im:
                t=im.crop(tuple(a['atlasRect']))
                t.thumbnail((256,256))
                b=io.BytesIO();t.save(b,'WEBP',quality=92)
                pool[k]=data_uri(b.getvalue())
                show('Original',k)
        key=a.get('receipt',{}).get('key') or a.get('study') or slot
        if a.get('optionPath'):
            show('Earlier option',image(ROOT/a['optionPath'],560))
            show('Blender · earlier',extra(a['recipe']+'-review'))
            fixture='freight' if a['recipe'] in ['reefer','container'] else 'street' if a['category']=='Buildings' else 'yard'
            for stage in ['before','after']:show('Earlier scene · '+stage,extra(stage+'-'+fixture))
            show('Option footprint',extra(a['recipe']+'-fit'))
        if a.get('runtime'):show('Replacement',image(ROOT/a['runtime']))
        if a.get('receipt',{}).get('finishes'):
            for f in sorted(a['receipt']['finishes']):
                show(f[4:].capitalize(),image(ROOT/('assets/Skyline/'+f+'.webp')))
        if a.get('source','').endswith('motors.py'):
            for label,end in [('Study',''),('Blender','-review'),('Rig','-rig')]:
                show(label,extra(a['recipe']+end))
        if a.get('source','').endswith('coach.py'):
            for v in ['top','front','rear','side','quarter']:show(v.capitalize(),extra(k+'-'+v))
            for phase in ['original','candidate']:
                show('Rig · '+phase,extra(phase+'-fleet'))
                show('Collision · '+phase,extra(phase+'-collision'))
        if a.get('source','').endswith('fleet.py'):
            # Review views are upright. Keep the raw live texture byte-exact.
            show('Original',extra(k+'-stock'))
            show('Fitted render',extra(k+'-upright'))
            for label,v in [('Front','front'),('Rear','rear'),('Side','side'),('Quarter','quarter'),('Rear quarter','aft'),('Channels','mask')]:
                show(label,extra(k+'-'+v))
            show('Blender',extra(k+'-quarter'))
            if not a.get('runtime'):show('Top',extra(k+'-top'))
            for phase in ['original','candidate']:
                for label,v in [('Godot','road'),('Collision','fit'),('Wet','rain'),('Parked','parked')]:
                    show(label+' · '+phase,extra(phase+'-'+k+'-'+v))
        elif a.get('receipt') or a.get('study'):
            if not a.get('runtime'):show('Study',extra(key))
            show('Blender',extra('iso-model' if key=='iso-blue' else key+'-model'))
            if key=='iso-blue' and not a.get('runtime'):
                for col in ('white','green','orange','red','yellow','grey','purple'):show(col.title(),extra('iso-'+col))
            scene='build' if a['category']=='Inventory' else key
            for phase in ['original','candidate']:
                show('Godot · '+phase,extra(phase+'-'+scene))
                if scene=='build':show('Inventory · '+phase,extra(phase+'-inventory'))
            show('Collision',extra(key+'-fit'))
            if key=='iso-blue':
                for paint in ('green','grey','orange','purple','red'):
                    show('Godot · '+paint,extra('candidate-iso-'+paint))
        a['media']=pics
    template=(HERE/'catalog.html').read_text()
    report={'records':d['assets'],'groups':d['groups'],'total':d['total'],'classes':d['gradeCounts'],'pool':pool,
            'active':d['active'],'maps':len(d['maps']),'scanned':len(d['resources']),'audio':len(d['audioOnly'])}
    if 'benchmark' in d:report['profile']=d['benchmark']['summary']
    payload=json.dumps(report,ensure_ascii=False,separators=(',',':')).replace('</','<\\/')
    destination.write_text(template.replace('/*REPORT*/null',payload),encoding='utf8')
    print(destination,len(pool),'embedded images')

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--media',type=Path)
    parser.add_argument('--out',type=Path,default=ROOT/'.runtime/Streetbound_Skyline_Master.html')
    args=parser.parse_args()
    main(args.out,args.media)
