"""Collect measured sockets and matched-scale upright artwork for the offline catalog.
Run from the project root after collecting Blender WebPs and Godot rig output.
"""
import argparse,json,math,re
from pathlib import Path
from PIL import Image
from master import ROOT, master


def extract(logs):
    mounts,rigs={},{}
    for line in logs:
        match=re.search(r'\bSOCKETS ([a-z0-9-]+) (\{.+\})$',line.strip())
        if match:
            mounts[match[1]]=json.loads(match[2])
        match=re.search(r'\bRIG ([a-z0-9-]+) \(([\d.]+), ([\d.]+)\) (.*)',line)
        if match:
            record=(float(match[2]),float(match[3]),match[4].strip())
            if rigs.setdefault(match[1],record)!=record:
                raise ValueError('Rig mismatch for '+match[1])
    return mounts,rigs


def render(row,folder,points,rig):
    key=row['id']
    w,h,_=rig
    wheels=[points['wheel_'+x] for x in ('front_L','front_R','rear_L','rear_R')]
    separation=wheels[0][1]-wheels[2][1]
    assert w>0 and h>0 and separation>0
    for a,b in (wheels[:2],wheels[2:]):
        assert a[0]<0<b[0] and abs(a[1]-b[1])<1e-5 and a[2]>0 and b[2]>0,key
    if row.get('wheelbase_m'):
        assert math.isclose(separation,row['wheelbase_m'],abs_tol=.0001),key
    def open_image(end):
        return Image.open(folder/(key+'-'+end+'.webp')).convert('RGBA')
    top=open_image('top')
    mask=open_image('mask')
    if top.size!=mask.size or not all(b>210 for a,b in mask.getextrema()[:3]):
        raise ValueError('Mask crop or channels '+key)
    if row.get('validated') and (folder/(key+'-top.webp')).read_bytes()!=(ROOT/row['runtime']).read_bytes():
        raise ValueError('Rebuild does not match approved bytes '+key)
    original=Image.open(ROOT/row['path']).convert('RGBA')
    crop=original.getchannel('A').point(lambda v:255 if v>=51 else 0).getbbox()
    angle=0 if key.startswith('traffic-') else row.get('sprite_rotation_degrees',180)
    for im,suffix in [(original.crop(crop),'stock'),(top,'upright')]:
        upright=im.rotate(-angle,expand=True)
        upright.resize((round(480*w/h),480),Image.Resampling.LANCZOS).save(
            folder/(key+'-'+suffix+'.webp'),quality=96)
    data=dict(sockets_m=points,axle_span_m=round(separation,5),display_px=[w,h],
              guide_only=not bool(row.get('wheelbase_m')))
    (folder/(key+'-mounts.json')).write_text(json.dumps(data,indent=2)+'\n')


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('media',type=Path)
    parser.add_argument('logs',type=Path,nargs='+')
    args=parser.parse_args()
    rows={a['id']:a for a in master()['assets']}
    mounts,rigs=extract(line for path in args.logs for line in path.read_text().splitlines())
    if not mounts:raise ValueError('Missing Blender sockets')
    for key,points in mounts.items():
        render(rows[key],args.media,points,rigs[key])
    print('Verified production fits and Blender axle spans',len(mounts))
