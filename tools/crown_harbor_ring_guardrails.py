"""Generate connected, physically authored waterfront guardrails for Crown V2.

Uses the same spline and miter offset as the native road-linked guardrail
baker, with explicit collision layers on the elevated causeway and both ramp
height bands. Only append ordinary guardrail path props; never publish or
move an existing road/parcel/marker. The shoreline-facing outside rail has
no access gaps; the land-side rail ends well before the actual feeder mouths.
"""
from __future__ import annotations
import math
from build_custom_test_world import path_of
from road_auto_guardrails import _stations,_slice,_offset

PREFIX='Crown Harbor Ring — '
ID_PREFIX='prop-crown-ring-guard-'
WIDTH=.65
OFFSET=11.0  # Actual 21.999m pavement edge. Inner face 10.675m,
             # before elevated vehicle-center support clamps at 10.15m.
MAX_PIECE=120.
NAMES=('East approach','North causeway ramp','Crown Bay causeway',
       'South causeway ramp','Southern expressway','Southwest curve','West straight')


def chain_for(world):
    roads={r['name'].removeprefix(PREFIX):r for r in world['roads'] if r['name'].startswith(PREFIX)}
    path=[];bounds={};station=0.
    for name in NAMES:
        r=roads[name]
        if r['lanes']!=4 or abs(r['width']*.575-11.)>.01:raise ValueError('Crown ring width changed; review rails')
        pts=[tuple(p) for p in path_of([(z['x'],z['y']) for z in r['points']])]
        if path and math.dist(path[-1],pts[0])>.001:raise ValueError('Crown ring centerline join changed')
        start=station;station+=_stations(pts)[-1];bounds[name]=(start,station)
        path.extend(pts[1:] if path else pts)
    # Legacy explicitly authored 170m grade ramps use linear height; fail
    # closed if a future road changes its layers, grade curve, or length.
    for name,layer in (('North causeway ramp',(0,1)),('South causeway ramp',(1,0))):
        r=roads[name];a,b=bounds[name]
        if r.get('elevation')!={'start_layer':layer[0],'end_layer':layer[1]} or abs(b-a-170.)>.001 or r.get('grade_smooth',0):raise ValueError('Crown ramp grade changed; review rail masks')
    if roads['Crown Bay causeway'].get('elevation')!={'start_layer':1,'end_layer':1}:raise ValueError('Crown causeway grade changed')
    return path,_stations(path),bounds


def bands_for(bounds,side):
    east=bounds['East approach'][0]
    n0,n1=bounds['North causeway ramp'];s0,s1=bounds['South causeway ramp']
    start=east+(650.-235. if side=='outer' else 920.-235.)
    end=bounds['West straight'][0]+140. if side=='outer' else bounds['Southern expressway'][0]+760.
    # Runtime collision_bits shares adjacent bands within .4m of the 3m
    # midpoint. A continuous dual-layer seam covers that precise interval.
    north_low=n0+(n1-n0)*(2.6/6.);north_high=n0+(n1-n0)*(3.4/6.)
    south_high=s0+(s1-s0)*(2.6/6.);south_low=s0+(s1-s0)*(3.4/6.)
    # Split at ramp artwork boundaries as well as physical band changes.
    # The lower ramp still collides at ground height, but its rail must be
    # drawn over the ramp's continuous raised pavement art (layer 1).
    return ((start,n0,[0],0),(n0,north_low,[0],1),
            (north_low,north_high,[0,1],1),(north_high,south_high,[1],1),
            (south_high,south_low,[0,1],1),(south_low,s1,[0],1),(s1,end,[0],0))


def _clean_points(points):
    # Source manual-path validator requires at least .5m spacing. Preserve
    # exact ends, and omit only sub-half-metre interior spline subdivisions.
    fixed=[tuple(round(v,3) for v in p) for p in points];out=[fixed[0]]
    for p in fixed[1:-1]:
        if math.dist(out[-1],p)>=.6:out.append(p)
    while len(out)>1 and math.dist(out[-1],fixed[-1])<.6:out.pop()
    out.append(fixed[-1])
    if len(out)>100 or any(math.dist(a,b)<.5 for a,b in zip(out,out[1:])):raise ValueError('Crown rail segment spacing or count')
    return out


def rail_specs(world):
    path,stations,bounds=chain_for(world)
    for side,sign in (('outer',1),('inner',-1)):
        offset=_offset(path,OFFSET*sign)
        if len(offset)!=len(path):raise ValueError('Unexpected miter discontinuity')
        serial=0
        for start,end,layers,art in bands_for(bounds,side):
            # Even partitions avoid very short tail pieces while bounding
            # source prop bbox, local renderer work and per-path point count.
            count=math.ceil((end-start)/MAX_PIECE)
            for i in range(count):
                a=start+(end-start)*i/count;b=start+(end-start)*(i+1)/count
                pts=_clean_points(_slice(offset,stations,a,b))
                yield side,serial,layers,a,b,art,pts
                serial+=1


def add_ring_guardrails(world):
    """Append only real guardrail path props to the V2 authored world."""
    props=world['props']
    if any(p['id'].startswith(ID_PREFIX) for p in props):raise ValueError('Crown ring guardrails already authored')
    for side,serial,layers,a,b,art,pts in rail_specs(world):
        x0,y0=map(min,zip(*pts));x1,y1=map(max,zip(*pts));x=round((x0+x1)/2,3);y=round((y0+y1)/2,3)
        prop=dict(id=f'{ID_PREFIX}{side}-{serial:03d}',name=f'Crown waterfront guardrail ({side})',type='guardrail',assetId='',x=x,y=y,rotation=0,scale=1,assetSize=[round(x1-x0+WIDTH,3),round(y1-y0+WIDTH,3)],guardrailWidth=WIDTH,guardrailLayers=layers,guardrailPoints=[[round(px-x,3),round(py-y,3)] for px,py in pts])
        if art!=max(layers):prop['guardrailArtLayer']=art
        props.append(prop)
    if len(props)>8000:raise ValueError('Crown rail props exceed authored limit')
    return world
