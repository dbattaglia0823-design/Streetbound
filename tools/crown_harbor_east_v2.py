"""Curved local streets and small coastal neighborhoods inside Crown's east blocks.

Additive only: all existing map records, service entrances, parking, and coastal
arterials survive unchanged. All new artwork uses established canonical sizes.
"""
from __future__ import annotations
from collections import Counter
import math
from build_crown_harbor import (Crown, HOUSES, CANONICAL, FIT_DATA, shape, center,
    rect_cells, facing, frontage_structure)
from build_custom_test_world import path_of
from haven_parking_layout import (add, sub, mul, perp, dot, norm, sd, ds, edges, closest,
    poly_segment, polygon_rectangle)

XMIN,XMAX,YMIN,YMAX=2730,4000,920,2160
PREFIX='east-v2-'
BLOCKS=((2700,3000,900),(3000,3300,900),(3300,3600,900),
        (2700,3000,1110),(3000,3300,1110),(3300,3600,1110),
        (2700,3000,1320),(3000,3300,1320),(3300,3600,1320),
        (2700,3000,1530),(3000,3300,1530),(3300,3600,1530),
        (2700,3000,1740),(3000,3300,1740),(2700,3000,1950),(3000,3300,1950),
        (3600,3900,900),(3600,3900,1110))

def point(p):return (float(p['x']),float(p['y']))

def relevant(p):return 2610<p[0]<4130 and 800<p[1]<2300

def index_world(world):
    """Reuse original compiler's physical fit, road margin and lot throat rules."""
    a=Crown();a.doc=world
    for r in world['roads']:
        path=[tuple(p) for p in path_of([point(p) for p in r['points']])]
        grade=r.get('elevation',{});low=min(grade.get('start_layer',0),grade.get('end_layer',0));high=max(grade.get('start_layer',0),grade.get('end_layer',0))
        key=r['id'];a.paths[key]=path;a.roads_meta[key]=r
        if low==high==0:a.surface_paths[key]=path
        if high<0 or low>0:continue
        half=r['width']*.575;e=half+r.get('sidewalkWidth',0)
        for p,q in zip(path,path[1:]):
            if max(p[0],q[0])<2610 or min(p[0],q[0])>4130 or max(p[1],q[1])<800 or min(p[1],q[1])>2300:continue
            for cell in rect_cells((p,q),e+5):a.road_grid[cell].append((key,p,q,e,half))
    for p in world['props']:
        if not relevant(center(p)):continue
        if p['type']=='sidewalk' and p.get('sidewalkPoints'):
            pts=[add(center(p),tuple(q)) for q in p['sidewalkPoints']];w=p.get('sidewalkWidth',1.8)*.56
            for s,t in zip(pts,pts[1:]):
                for cell in rect_cells((s,t),w+1):a.walk_grid[cell].append((s,t,w))
            continue
        h=shape(p)
        for cell in rect_cells(h,2):a.object_grid[cell].append((p['id'],h))
        a.props_by[p['id']]=p
    # Old parking entrances are protected even when their apron isn't itself
    # a solid prop. The nearest original surface road is the authority.
    for p in world['props']:
        if p['type']!='parking' or not relevant(center(p)):continue
        h=shape(p);_,key,q=a.nearest_street(center(p))
        if not key:continue
        _,entry,_=min((ds(q,s,t),closest(q,s,t),norm(sub(t,s))) for s,t in edges(h))
        a.access_lanes.append((q,entry,p.get('entranceWidth',8)*.5+1.35))
    for p in world['markers']:
        if not relevant(center(p)):continue
        a.clear_spaces.append((center(p),max(12,p.get('properties',{}).get('radius_m',12))))
    for r in world['races']:
        for p in [r.get('player_start',{}),*r.get('enemy_starts',[])]:
            if 'x' in p and 'y' in p and relevant(point(p)):a.clear_spaces.append((point(p),12))
    return a

# Roads are 12 metres of actual asphalt (10.435 source width * 1.15),
# plus matching public sidewalks. The gentle asymmetric bends create smaller,
# varied parcels and sightlines without disturbing the arterial grid.
WIDTH=10.435
WALK=2.0
EDGE=WIDTH*.575+WALK

def candidate_clear(a,anchors):
    path=[tuple(p) for p in path_of(anchors)]
    ends=(anchors[0],anchors[-1])
    # Only exact endpoints may touch the two original roads. Remain clear of
    # every unrelated road (including service lanes) and all source scenery.
    hosts=[]
    for at in ends:
        host={key for key,s,t,_,_ in a.nearby(a.road_grid,(at,at)) if ds(at,s,t)<.05}
        if not host:return False
        hosts.append(host)
    for s,t in zip(path,path[1:]):
        n=perp(norm(sub(t,s)));corridor=(add(s,mul(n,EDGE+1.5)),sub(s,mul(n,EDGE+1.5)),sub(t,mul(n,EDGE+1.5)),add(t,mul(n,EDGE+1.5)))
        if a.in_water(corridor):return False
        for _,h in {v for cell in rect_cells((s,t),EDGE+2) for v in a.object_grid[cell]}:
            if poly_segment(h,s,t)<EDGE+1.1:return False
        for u,v,w in {item for cell in rect_cells((s,t),EDGE+3) for item in a.walk_grid[cell]}:
            if sd(s,t,u,v)<EDGE+w+.2:return False
        for u,v,w in a.access_lanes:
            if sd(s,t,u,v)<EDGE+w+1:return False
        for p,r in a.clear_spaces:
            if ds(p,s,t)<EDGE+r:return False
        for key,u,v,edge,_ in {item for cell in rect_cells((s,t),EDGE+16) for item in a.road_grid[cell]}:
            if sd(s,t,u,v)>=EDGE+edge+1:continue
            if any(key in hosts[i] and min(math.dist(q,at) for q in (s,t))<EDGE+edge+5 for i,at in enumerate(ends)):continue
            return False
    return True

def add_connector(a,block,number):
    x0,x1,y0=block;y1=y0+210;mid=(x0+x1)/2
    # Two unequal curves with right-angle arrivals. Search only realistic
    # local alignments; never delete houses or reroute a previous street.
    for ox in (0,-38,38,-76,76,-19,19,-57,57,-95,95):
        for delta in (31,-31,48,-48,19,-19):
            x=mid+ox;target=x+delta
            if min(x,target)<max(x0+30,XMIN) or max(x,target)>x1-30:continue
            anchors=[(x,y0),(x,y0+38),(x+delta*.28,y0+77),(x+delta*.8,y0+127),(target,y1-35),(target,y1)]
            if candidate_clear(a,anchors):
                road_key=str(number);a.road(road_key,f'Seabreeze Crescent {number}',anchors,width=WIDTH,walk=WALK)
                return road_key,anchors
    return None

def road_placements(a,key,road_number):
    path=[tuple(p) for p in a.paths[key]];distance=0;station=30.;records=[]
    for s,t in zip(path,path[1:]):
        length=math.dist(s,t)
        if length<.01:continue
        u=norm(sub(t,s))
        while station<=distance+length:
            if station>=distance:records.append((station,add(s,mul(u,station-distance)),u))
            station+=23
        distance+=length
    records=[r for r in records if r[0]<distance-29]
    counts=Counter()
    # Distinct smaller garden homes and a pair of street-facing local shops.
    # Parking is directly adjacent to the actual facade and has a legal curb
    # throat, not a scattered parking sprite on unrelated land.
    for j,(_,q,u) in enumerate(records):
        for sign in (-1,1):
            n=mul(perp(u),sign);identity=f'{PREFIX}{road_number}-{j}-{sign+1}'
            if (road_number+j)%5==0 and sign==1:
                art='CornerShop' if road_number%2 else 'Diner'
                lot=a.parking_at(identity+'-lot','Seabreeze local shop customer parking',q,n,(26,16),math.degrees(math.atan2(u[1],u[0])),edge=EDGE+1.8)
                if lot:
                    asset=a.art[art];size=CANONICAL[art];fit=FIT_DATA.get(asset['path'],{}).get('fit',[-.5,.5,-.5,.5])
                    lotback=add(center(lot),mul(n,8));at=add(lotback,mul(n,1.05+size[1]*fit[3]))
                    p=a.make('Seabreeze neighborhood '+art,at,art=art,rotation=facing(mul(n,-1)),key=identity+'-shop');h=shape(p)
                    if a.clear(h,1.)[0]:
                        a.install(p,h);counts['shops']+=1;counts['lots']+=1
                        # Matching paved lot-to-facade seam and region under
                        # the building; stall geometry remains the original lot.
                        pts=[*shape(lot),*h];along=[dot(v,u) for v in pts];depth=[dot(v,n) for v in pts]
                        pad=[add(mul(u,i),mul(n,k)) for i,k in ((min(along),min(depth)),(max(along),min(depth)),(max(along),max(depth)),(min(along),max(depth)))]
                        a.region(identity+'-shop-property','Seabreeze connected shop property','asphalt',pad,-1)
                        continue
                    # Roll back only our newly attempted lot rather than leave
                    # an orphan. Its reservations are removed by reindex later.
                    a.doc['props'].remove(lot);a.props_by.pop(lot['id'],None)
                    for cell in list(a.object_grid):a.object_grid[cell]=[(i,h) for i,h in a.object_grid[cell] if i not in (lot['id'],'throat:'+lot['id'])]
                    a.access_lanes.pop();a.lots-=1
            art=HOUSES[(road_number+j*3+(sign+1))%len(HOUSES)]
            if frontage_structure(a,identity,art,q,n,EDGE,2.8,'Seabreeze crescent home'):
                counts['homes']+=1
                # One small purposeful green behind selected houses, with a
                # real unoccupied polygon and no new collision/load burden.
                if j%2==0:
                    c=add(q,mul(n,34));h=polygon_rectangle(c,(16,18),math.degrees(math.atan2(u[1],u[0])))
                    if a.clear(h,1.5)[0]:
                        a.region(identity+'-garden','Seabreeze private garden','grass',h,-1);counts['gardens']+=1
                        tree=a.make('Seabreeze garden palm',c,kind='palm',scale=.85,key=identity+'-palm')
                        if a.clear(shape(tree),1.5)[0]:a.install(tree);counts['garden_palms']+=1
                        # The green parcel is reserved against later solids,
                        # not a physical invisible collider in the game.
                        for cell in rect_cells(h,2):a.object_grid[cell].append(('garden:'+identity,h))
    return counts

def improve_east(world):
    if any(p['id'].startswith('prop-ch-'+PREFIX) for p in world['props']):raise ValueError('East V2 already installed')
    a=index_world(world);initial_roads=len(world['roads']);counts=Counter();chosen=[]
    for block in BLOCKS:
        road_number=len(world['roads']);candidate=add_connector(a,block,road_number)
        if candidate:
            key,anchors=candidate;chosen.append((key,road_number));counts['roads']+=1
    for key,number in chosen:counts.update(road_placements(a,key,number))
    print('EAST V2',dict(counts),'prior roads',initial_roads,flush=True)
    if counts['roads']<5 or counts['homes']<30:raise ValueError(('east insufficient layout',dict(counts)))
    return world
