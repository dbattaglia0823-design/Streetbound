"""Eastern Crown V3: a scaled Suzuka-inspired figure-eight race venue.

Reference: official Suzuka venue course guide and course diagram
https://www.suzukacircuit.jp/eng/course_s/pdf/suzuka_courseguide.pdf
and official Formula 1 circuit guide. Original coordinates, fictional venue.
"""
from __future__ import annotations
import math
from copy import deepcopy
from pathlib import Path
from build_custom_test_world import path_of
from road_auto_guardrails import _stations,_slice,_offset
from build_crown_harbor import shape,center,rect_cells
from crown_harbor_east_v2 import index_world
from haven_parking_layout import add,sub,mul,perp,dot,norm,poly_segment,polygon_rectangle,separated

NAME='Crown Eastern Figure-Eight Circuit'
RACE_ID='race-ch-east-figure-eight'
TRACK_WIDTH=13.9 # about 16m actual asphalt after existing width adaptation
X0,X1,Y0,Y1=2710,3790,910,1735
# Ordered ground section: long start straight, tightening T1/T2, alternating
# S bends, Dunlop, two Degners, underneath back straight, hairpin and Spoon.
FIRST=[(3460,1190),(3540,1230),(3620,1270),(3690,1310),(3724,1340),(3732,1380),(3710,1420),(3670,1436),(3635,1420),(3590,1392),(3555,1380),(3525,1400),(3493,1397),(3470,1360),(3435,1348),(3405,1370),(3372,1365),(3355,1320),(3355,1275),(3300,1230),(3250,1250),(3230,1300),(3210,1360),(3190,1415),(3160,1450),(3130,1458),(3110,1435),(3095,1400),(3070,1350),(3040,1290),(3025,1245),(3028,1210),(3012,1192),(2988,1205),(2983,1240),(2986,1285),(2960,1320),(2920,1340),(2870,1340),(2830,1305),(2795,1288),(2768,1312),(2778,1355),(2812,1382),(2870,1395),(2920,1398)]
RAMP_UP=[(2920,1398),(3040,1400)]
DECK=[(3040,1400),(3095,1400),(3130,1400),(3140,1396),(3148,1390),(3152,1380),(3160,1360)]
# Exactly parallel terminal and next flat tangents: native elevation
# sampling clips to both mouth halfplanes, so mismatched headings create
# a support wedge even if the source planner can reach the next grade.
RAMP_DOWN=[(3160,1360),(3200,1260)]
LAST=[(3200,1260),(3206,1245),(3212,1230),(3240,1200),(3280,1170),(3310,1144),(3328,1115),(3345,1112),(3360,1133),(3378,1140),(3395,1134),(3412,1145),(3428,1170),(3460,1190)]
COURSE=(('road-97','Eastern Circuit: opening esses, hairpin and Spoon',FIRST,None),('road-98','Eastern Circuit: back straight ascent',RAMP_UP,(0,1)),('road-99','Eastern Circuit: figure-eight overpass',DECK,(1,1)),('road-100','Eastern Circuit: fast descent',RAMP_DOWN,(1,0)),('road-101','Eastern Circuit: 130R and final chicane',LAST,None))

def xy(p):return {'x':round(p[0],3),'y':round(p[1],3)}
def points(anchors):return [xy(p) for p in anchors]
def road(rid,name,anchors,kind='track',width=TRACK_WIDTH,grade=None):
    r={'id':rid,'name':name,'roadClass':kind,'points':points(anchors),'width':width,'lanes':2,'surface':'track' if kind=='track' else 'asphalt','shoulder':1.2,'sidewalkWidth':0 if kind=='track' else 1.8,'markings':kind!='track','smooth':True,'junctionStyle':'rounded','drawOrder':2}
    if grade:r['elevation']={'start_layer':grade[0],'end_layer':grade[1]}
    return r

def road_layout(world):
    by={r['id']:r for r in world['roads']}
    # All west city lanes, northern arterial, Market Promenade and coastal
    # roads stay intact. Only obsolete EAST grid tails and crescents are
    # retired. Repurpose their numeric slots for native continuous roads.
    for key in ('road-12','road-13','road-14'):
        by[key]['points']=[p for p in by[key]['points'] if p['x']<=2700]
    for key in ('road-18','road-19'):
        by[key]['points']=[p for p in by[key]['points'] if p['y']>=1740]
    new=[road(i,n,p,grade=g) for i,n,p,g in COURSE]
    new.extend((road('road-20','Eastern Motorsport North Gate',[(3600,900),(3600,1030),(3600,1130),(3600,1225)],'city',10.435),
                road('road-102','Eastern Circuit Pit Lane',[(3460,1190),(3485,1174),(3550,1200),(3600,1225),(3660,1256),(3680,1280),(3690,1310)],'service',8.7),
                road('road-103','Eastern Circuit South Paddock Gate',[(3200,1740),(3200,1650),(3200,1580),(3160,1510),(3130,1458)],'city',10.435),
                road('road-105','East Shore Visitor Link',[(3850,1110),(4030,1110)],'city',10.435),
                road('road-106','Eastern Circuit Coast Gate',[(3600,1030),(3690,1030),(3790,1030),(3830,1060),(3850,1110)],'city',10.435)))
    for r in new:by[r['id']].clear();by[r['id']].update(r)

def reserved(p):return X0<=p[0]<=X1 and Y0<=p[1]<=Y1

def relocate(world):
    # Preserve the entire lot/structure/parcel assembly, not merely a lot
    # ID. Align existing local shop properties to the north arterial with
    # a genuine 17m street-center-to-lot edge and their fitted adjacent facade.
    props=world['props'];by={p['id']:p for p in props};named=['coast-convenience','beach-hotel','east-fuel']
    named_keys=[('prop-ch-lot-'+k,k) for k in named]
    local=[(p['id'],p['id'].removeprefix('prop-ch-').removesuffix('-lot')) for p in props if p['type']=='parking' and p['id'].startswith('prop-ch-east-v2-') and reserved(center(p))]
    if len(local)!=9:raise ValueError(('eastern named property count',len(local)))
    groups=named_keys+sorted(local);slots=[2780,2855,2930,3005,3080,3220,3295,3370,3445,3520,3675,3750]
    keep=set();keep_regions=set()
    for (lot_id,key),x in zip(groups,slots):
        lot=by[lot_id];shop_id='prop-ch-site-'+key if key in named else 'prop-ch-'+key+'-shop';shop=by[shop_id]
        origin=center(lot);n=norm(sub(center(shop),origin));delta=math.pi*.5-math.atan2(n[1],n[0]);c,s=math.cos(delta),math.sin(delta)
        target=(x,900+17+lot['assetSize'][1]/2.)
        def trans(p):
            dx,dy=sub(p,origin);return (round(target[0]+dx*c-dy*s,3),round(target[1]+dx*s+dy*c,3))
        members=[lot,shop]+[p for p in props if p['id']=='prop-ch-walk-site-'+key or p['id']=='prop-ch-walk-'+key+'-shop']
        for p in members:
            p.update(xy(trans(center(p))));p['rotation']=round((p.get('rotation',0)+math.degrees(delta))%360,3);keep.add(p['id'])
        for r in world['regions']:
            if key in r['id'] and ('property' in r['id'] or 'parcel' in r['id'] or 'approach-' in r['id']):
                r['points']=[xy(trans(center(p))) for p in r['points']];keep_regions.add(r['id'])
        for m in world['markers']:
            if m['id']=='marker-crown-'+key:
                m.update(xy(trans(center(m))));m['rotation']=round((m.get('rotation',0)+math.degrees(delta))%360,3)
    for m in world['markers']:
        if m['id']=='marker-crown-traffic-east':m.update(x=2800,y=900)
    # Deliberately retain beach visitor parking, shoreline scenery, rails,
    # and every lot ID. Remove only former residential/retail frontage and
    # garden decoration occupying the converted racing district.
    retiring={'building','house','gas_station','sidewalk','streetlight','oak','palm','pine','planter'}
    edge_conflicts={'prop-ch-east-v2-105-5-0','prop-ch-walk-east-v2-105-5-0','prop-ch-09972'} # exact coast-gate swept corridor
    world['props']=[p for p in props if p['id'] not in edge_conflicts and (p['id'] in keep or p['type'] not in retiring or not reserved(center(p)))]
    world['regions']=[r for r in world['regions'] if r['id'] in keep_regions or not (r['id'].startswith('region-east-v2-') and all(reserved(center(p)) for p in r['points']))]
    return keep

def race(world):
    paths=[list(map(tuple,path_of(p))) for _,_,p,_ in COURSE];lengths=[_stations(p)[-1] for p in paths]
    def at(path,meters):
        st=_stations(path);return tuple(_slice(path,st,meters,min(st[-1],meters+.01))[0])
    def gate(p,layer):return dict(xy(p),road_layer=layer)
    # Start well inside the long main straight, with four actual grid slots.
    start_s=90.;start=at(paths[0],start_s);ahead=at(paths[0],start_s+2);u=norm(sub(ahead,start));rot=round(math.degrees(math.atan2(u[0],-u[1])),4)
    g=[gate(start,0)]
    for off in range(45,int(lengths[0]-start_s-12),45):g.append(gate(at(paths[0],start_s+off),0))
    g.append(gate(at(paths[0],lengths[0]-12),0))
    # No gate in a sloped road: each ramp bridges two flat, distinct gates.
    for off in (12,55,95,lengths[2]-12):g.append(gate(at(paths[2],off),1))
    for off in range(12,int(lengths[4]-10),45):g.append(gate(at(paths[4],off),0))
    g.append(gate(at(paths[4],lengths[4]-10),0));g.extend(gate(at(paths[0],off),0) for off in (18,50))
    # The south-paddock split is a genuine navigation junction; keep its
    # gate on the adjacent track leg rather than inside the turn domain.
    g=[p for p in g if p['road_layer']!=0 or math.dist(center(p),(3130,1458))>=20.]
    base=deepcopy(next(r for r in world['races'] if r['id']=='race-ch-crown-grand-prix'))
    def grid(i):return dict(gate(at(paths[0],start_s-9*i),0),rotation=rot)
    base.update(id=RACE_ID,name='Eastern Figure-Eight Grand Prix',points=g,player_start=grid(0),enemy_starts=[grid(i) for i in range(1,4)],laps=3,checkpoint_radius=12,race_heat=0,required_player_level=7,required_car_level=3,reward_cash=6200,first_win_reward_cash=12400)
    world['races'].append(base)
    return sum(lengths)

def venue(world):
    a=index_world(world)
    lots=[]
    for key,foot,n,size in (('pit-west',(3600,1080),(-1,0),(54,28)),('pit-east',(3600,1090),(1,0),(58,32)),('south-west',(3200,1660),(-1,0),(58,34)),('south-east',(3200,1670),(1,0),(42,28))):
        lot=a.parking_at('suzuka-'+key,'Eastern Motorsport '+key+' parking',foot,n,size,90)
        if lot:lots.append((key,lot))
    if len(lots)!=4:raise ValueError(('Eastern Motorsport parking', [x[0] for x in lots]))
    marker=lots[-1][1]
    a.marker('crown-east-circuit-travel','Eastern Motorsport Park','fast_travel',center(marker),rotation=0,reserve=10)
    # Substantial real pit/paddock and spectator areas; use original native
    # art at its existing dimensions, never collide with the race lanes.
    for key,art,size,choices in (
        ('pit-garage-west','Pit Garages',(48,18.1),[(3502,1144,27),(3490,1132,27),(3510,1130,27)]),
        ('pit-garage-east','Pit Garages',(48,18.1),[(3554,1168,27),(3550,1140,27),(3540,1130,27)]),
        ('main-grandstand','Grandstand3',(22,29),[(3615,1180,27),(3640,1190,27),(3630,1160,27)]),
        ('esses-grandstand','Grandstand3',(22,29),[(3438,1430,90),(3465,1450,90),(3495,1450,90)]),
        ('spoon-grandstand','Grandstand3',(22,29),[(2840,1240,0),(2825,1230,0),(2870,1260,0)]),
    ):
        for x,y,rot in choices:
            prop=a.make('Eastern Motorsport '+key,(x,y),art=art,size=size,rotation=rot,key='suzuka-'+key)
            if a.clear(shape(prop),2.)[0]:a.install(prop);break
        else:raise ValueError('Eastern Motorsport landmark '+key)
    a.rect('suzuka-venue-green','Eastern Motorsport Grounds','grass',2725,1000,3760,1700,-2)
    a.rect('suzuka-paddock','Eastern Circuit paved paddock','asphalt',3470,1040,3680,1205,-1)
    a.rect('suzuka-south-parking-plaza','Eastern Circuit spectator plaza','city',3120,1570,3280,1705,-1)
    # Existing race AI/player can take a tight inside apex at normal speed.
    # Real localized paved runoffs replace the previous five decorative
    # gravel patches; no road/gate/grade change or unduly broad shortcut.
    for key,poly in apex_runoff_polygons():
        a.region('suzuka-runoff-'+key,'Eastern Circuit paved apex runoff','asphalt',poly,-1)


# Distances are baked centerline stations of the actual five tight corners.
# Both native compact/McLaren completed the lap but took an apex 1–3m off
# the normal road ribbon at these locations. Keep total region count fixed.
APEX_RUNOFFS=(('first-curve',FIRST,423.,451.,9.5),('esses-one',FIRST,616.,651.,10.5),
              ('esses-two',FIRST,766.,805.,10.75),('degner',FIRST,1241.,1290.,11.5),
              ('chicane',LAST,187.,234.,11.0))

def apex_runoff_polygons():
    from junction_corner_geometry import _union_contour
    for key,control,start,end,outside in APEX_RUNOFFS:
        path=list(map(tuple,path_of(control)));st=_stations(path)
        # Positive screen cross is the observed inside edge. Construct a
        # union of short actual ribbon sections and bounded join wedges;
        # never span the corner with a hull that cuts across the bend.
        cuts=sorted({start,end,start+5,end-5,*[z for z in st if start<z<end]})
        pts=[tuple(_slice(path,st,z,z+.01)[0]) for z in cuts]
        widths=[6.2+(outside-6.2)*min(1.,(z-start)/5.,(end-z)/5.) for z in cuts]
        pieces=[];last=None
        for i,(a,b) in enumerate(zip(pts,pts[1:])):
            u=norm(sub(b,a));n=perp(u);aa=add(a,mul(n,widths[i]));bb=add(b,mul(n,widths[i+1]))
            pieces.append([a,b,bb,aa])
            if last is not None and math.dist(last,aa)>.003:pieces.append([a,last,aa])
            last=bb
        h=_union_contour(pieces)
        if not h or len(h)>100:raise ValueError(('Eastern apex runoff contour invalid',key))
        yield key,h


def crossover_rails(world):
    # Native actual physical rail at runtime pavement edge, distinct from
    # ground obstacles under the deck. Both grade boundaries share contact.
    paths=[list(map(tuple,path_of(p))) for _,_,p,_ in COURSE];motion=[];bounds=[];station=0.
    for p in paths:
        start=station;station+=_stations(p)[-1];bounds.append((start,station));motion.extend(p[1:] if motion else p)
    st=_stations(motion);n0,n1=bounds[1];s0,s1=bounds[3]
    nlow=n0+(n1-n0)*2.6/6;nhigh=n0+(n1-n0)*3.4/6;shigh=s0+(s1-s0)*2.6/6;slow=s0+(s1-s0)*3.4/6
    groups=((n0-22,n0,[0],None),(n0,nlow,[0],1),(nlow,nhigh,[0,1],None),(nhigh,shigh,[1],None),(shigh,slow,[0,1],None),(slow,s1,[0],1),(s1,s1+22,[0],None))
    for side,sign in (('left',1),('right',-1)):
        offset=_offset(motion,TRACK_WIDTH*.575*sign);serial=0
        for a,b,layers,art in groups:
            count=math.ceil((b-a)/110.)
            for i in range(count):
                raw=_slice(offset,st,a+(b-a)*i/count,a+(b-a)*(i+1)/count);pts=[tuple(round(v,3) for v in raw[0])]
                for p in raw[1:-1]:
                    q=tuple(round(v,3) for v in p)
                    if math.dist(pts[-1],q)>=.6:pts.append(q)
                last=tuple(round(v,3) for v in raw[-1]);
                while len(pts)>1 and math.dist(pts[-1],last)<.6:pts.pop()
                pts.append(last);x0,y0=map(min,zip(*pts));x1,y1=map(max,zip(*pts));x=round((x0+x1)/2,3);y=round((y0+y1)/2,3)
                prop=dict(id=f'prop-ch-suzuka-crossing-rail-{side}-{serial:02d}',name='Eastern Circuit crossover guardrail',type='guardrail',assetId='',x=x,y=y,rotation=0,scale=1,assetSize=[round(x1-x0+.65,3),round(y1-y0+.65,3)],guardrailWidth=.65,guardrailLayers=layers,guardrailPoints=[[round(px-x,3),round(py-y,3)] for px,py in pts])
                if art is not None:prop['guardrailArtLayer']=art
                world['props'].append(prop);serial+=1


def reclaim_east_for_suzuka(world):
    if any(r['id']==RACE_ID for r in world['races']):raise ValueError('Eastern circuit already installed')
    road_layout(world);relocate(world);race(world);venue(world);crossover_rails(world)
    return world
