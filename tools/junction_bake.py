"""Bake at-grade junction mouths, rounded corners, priority and paint exclusions.

Endpoint T joins and centerline crossings use the same geometry when their
road layers agree. Legacy water bridge grades do not affect connectivity.
"""
import bisect
import math
from junction_corner_geometry import compact, track_union

from road_elevation import (
    MIN_CROSSING_CLEARANCE_M, height_at_station, layer_at_join, validate_profile,
)

PRIORITY = {'highway':5,'track':5,'arterial':4,'rural':3,'mountain':3,
            'local':2,'gravel':1,'driveway':0,'alley':0,'onramp':3}


def distance(a,b):
    return math.hypot(a[0]-b[0],a[1]-b[1])


def near(p,a,b):
    d=[b[k]-a[k] for k in (0,1)]
    t=max(0,min(1,sum((p[k]-a[k])*d[k] for k in (0,1))/max(sum(v*v for v in d),1e-12)))
    q=[a[k]+t*d[k] for k in (0,1)]
    return distance(p,q),t


def crossing(a,b,c,d):
    v=[b[k]-a[k] for k in (0,1)]; w=[d[k]-c[k] for k in (0,1)]
    det=v[0]*w[1]-v[1]*w[0]
    if abs(det)<1e-8:return None
    delta=[c[k]-a[k] for k in (0,1)]
    t=(delta[0]*w[1]-delta[1]*w[0])/det
    u=(delta[0]*v[1]-delta[1]*v[0])/det
    if -1e-6<=t<=1.000001 and -1e-6<=u<=1.000001:
        return [a[k]+t*v[k] for k in (0,1)]


def unit(a,b):
    length=max(distance(a,b),1e-9)
    return [(b[k]-a[k])/length for k in (0,1)]


def sample(road,station):
    s=max(0,min(road['_stations'][-1],station))
    i=min(len(road['points'])-2,max(0,bisect.bisect_right(road['_stations'],s)-1))
    a,b=road['points'][i:i+2]
    t=(s-road['_stations'][i])/max(distance(a,b),1e-9)
    return [a[k]+t*(b[k]-a[k]) for k in (0,1)]


def project(road,p):
    best=(float('inf'),0)
    for i,(a,b) in enumerate(zip(road['points'],road['points'][1:])):
        d,t=near(p,a,b)
        if d<best[0]:best=d,road['_stations'][i]+t*distance(a,b)
    return best


def closed_road(road):
    return len(road['points']) >= 4 and distance(road['points'][0], road['points'][-1]) < .12


def end_seam(arms, center):
    """Two road-owned extensions with one identical, material-safe edge."""
    a,b=arms
    da,db=a['direction'],b['direction']
    axis=unit([0,0],[da[k]-db[k] for k in (0,1)])
    if sum(x*x for x in axis)<.5:return None
    normal=[-axis[1],axis[0]]
    cosine=max(.5,abs(sum(axis[k]*da[k] for k in (0,1))))
    half=(a['width']+b['width'])*.25/cosine
    left=[center[k]+normal[k]*half for k in (0,1)]
    right=[center[k]-normal[k]*half for k in (0,1)]
    def mouth(arm):
        d=arm['direction']; n=[-d[1],d[0]]
        return [[arm['p'][k]+side*n[k]*arm['width']*.5 for k in (0,1)] for side in (-1,1)]
    ar,al=mouth(a); br,bl=mouth(b)
    halves=[[ar,al,left,right],[br,bl,right,left]]
    polygon=clean_polygon([ar,al,left,br,bl,right])
    if not simple_polygon(polygon) or not all(simple_polygon(clean_polygon(h)) for h in halves):return None
    return polygon,[[al,left,br],[bl,right,ar]],halves,[left,right]


def clean_polygon(points):
    result=[]
    for p in points:
        if not result or distance(result[-1],p)>.001:result.append(p)
    if len(result)>1 and distance(result[0],result[-1])<.001:result.pop()
    return result


def simple_polygon(points):
    for i,a in enumerate(points):
        b=points[(i+1)%len(points)]
        for k in range(i+2,len(points)):
            if i==0 and k==len(points)-1:continue
            c,d=points[k],points[(k+1)%len(points)]
            p=crossing(a,b,c,d)
            if p is not None and min(distance(p,q) for q in [a,b,c,d])>.001:return False
    return True


def rounded_hull(points, square=False):
    points=sorted(set(tuple(p) for p in points))
    def cross(a,b,c):return (b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0])
    lower=[]; upper=[]
    for p in points:
        while len(lower)>1 and cross(lower[-2],lower[-1],p)<=0:lower.pop()
        lower.append(p)
    for p in reversed(points):
        while len(upper)>1 and cross(upper[-2],upper[-1],p)<=0:upper.pop()
        upper.append(p)
    hull=lower[:-1]+upper[:-1]
    if square:return [list(p) for p in hull]
    rounded=[]
    for i,p in enumerate(hull):
        before,after=hull[i-1],hull[(i+1)%len(hull)]
        cut=min(2,distance(before,p)*.15,distance(p,after)*.15)
        a=[p[k]+(before[k]-p[k])*cut/max(distance(before,p),.001) for k in (0,1)]
        b=[p[k]+(after[k]-p[k])*cut/max(distance(after,p),.001) for k in (0,1)]
        for step in range(6):
            t=step/5
            rounded.append([(1-t)**2*a[k]+2*t*(1-t)*p[k]+t*t*b[k] for k in (0,1)])
    return rounded


def is_street(road):
    return road.get('street_access',False) or road.get('kind')=='driveway'


def flat_surface(road):
    profile = road.get('elevation', {})
    return not any([profile.get('start_layer', 0), profile.get('end_layer', 0),
                    *profile.get('point_layers', [])])


def endpoint_mode(road, end):
    mode=road.get('junctionEnd' if end else 'junctionStart','auto')
    # A two-way ramp is a grade transition, not a one-way merge arm.
    if road['kind']=='onramp' and road.get('lanes',1)==2:
        return 'intersection' if mode=='merge' else 'auto' if mode=='auto' else mode
    return ('merge' if end and road['kind']=='onramp' else 'auto') if mode=='auto' else mode


def ramp_merge(roads, arms):
    """A single forward ramp end merging into an uninterrupted through road.
    Reject wrong-side, perpendicular and ambiguous joins at bake time."""
    ramps=[]
    for a in arms:
        road=roads[a['road']]
        end=a['side']==-1
        if endpoint_mode(road,end)=='merge' and abs(a['origin_station']-(road['_stations'][-1] if end else 0))<.15:
            ramps.append(a)
    if not ramps:
        return None
    if len(ramps)!=1 or len(arms)!=3:
        raise ValueError('On-ramp end must join the interior of one through road')
    ramp=ramps[0]
    main=[a for a in arms if a is not ramp]
    if any(roads[a['road']]['kind'] not in ('highway','arterial','rural','local') or roads[a['road']]['surface'] in ('GRAVEL','DIRT','SAND') for a in main):
        raise ValueError('On-ramp needs a paved through road')
    if sum(main[0]['direction'][k]*main[1]['direction'][k] for k in (0,1))>-.85:
        raise ValueError('On-ramp needs two opposing through-road approaches')
    incoming=[-v for v in ramp['direction']]
    # In screen coordinates positive cross means the branch is on the right.
    candidates=[a for a in main if a['direction'][0]*ramp['direction'][1]-a['direction'][1]*ramp['direction'][0]>.087]
    if not candidates:
        raise ValueError('On-ramp must approach from the right')
    target=max(candidates,key=lambda a:sum(incoming[k]*a['direction'][k] for k in (0,1)))
    direction=target['direction']
    dot=sum(incoming[k]*direction[k] for k in (0,1))
    side=direction[0]*ramp['direction'][1]-direction[1]*ramp['direction'][0]
    explicit=roads[ramp['road']].get('junctionEnd' if ramp['side']==-1 else 'junctionStart')=='merge'
    if dot<(-.001 if explicit else .7071) or side<.087:
        raise ValueError('On-ramp must approach from the right without doubling back')
    opposite=next(a for a in main if a is not target)
    return dict(ramp_road=ramp['road'],ramp_side=ramp['side'],main_road=target['road'],merge_side=target['side'],
                through_road=opposite['road'],through_side=opposite['side'])


def build_junctions(roads,nodes,segments,grid,allow_footprint_joins=False):
    for road in roads:
        stations=[0.0]
        for a,b in zip(road['points'],road['points'][1:]):stations.append(stations[-1]+distance(a,b))
        road['_stations']=stations
        validate_profile(road, stations[-1])
        road['marking_gaps']=[]
        road.pop('bend_gaps',None)
        road.pop('rail_crossings',None)
        road.pop('rail_junctions',None)
    events=[]; cells={}; connections=set(); crossings=[]; alley_events=[]
    def event(p,ids,layer):
        # Access-only connections must never merge into a nearby regular
        # junction: a driveway crossing a corner cannot turn it into a T.
        alleys={i for i in ids if roads[i]['kind']=='alley'}
        ordinary=set(ids)-alleys
        if alleys and ordinary and layer==0:
            for a in sorted(alleys):
                for b in sorted(ordinary):
                    pair={a,b}
                    if not any(e['roads']==pair and distance(e['p'],p)<3 for e in alley_events):
                        alley_events.append(dict(p=list(p),roads=pair,layer=layer,alley_access=True))
            if len(ordinary)>=2:event(p,ordinary,layer)
            if len(alleys)>=2:event(p,alleys,layer)
            return
        cell=(int(p[0]//8),int(p[1]//8))
        for x in range(cell[0]-1,cell[0]+2):
            for y in range(cell[1]-1,cell[1]+2):
                for index in cells.get((x,y),[]):
                    if events[index]['layer']==layer and distance(events[index]['p'],p)<3:
                        events[index]['roads'].update(ids)
                        return
        cells.setdefault(cell,[]).append(len(events))
        events.append(dict(p=list(p),roads=set(ids),layer=layer))

    def join_layer(road_id,p):
        road=roads[road_id]
        return layer_at_join(road,project(road,p)[1]) if 'elevation' in road else 0

    # Preserve rail-only node metadata for future train routing.
    def rail_join(a,b,p,kind):
        for own,other in ((a,b),(b,a)):
            records=roads[own].setdefault('rail_junctions',[])
            if not any(x['rail']==other and distance(x['p'],p)<1 for x in records):
                records.append(dict(p=list(p),rail=other,kind=kind))

    rail_ends={}
    for road in roads:
        if road['kind']!='railway' or road.get('rail_hidden'):continue
        for end in ('start','end'):
            rail_ends.setdefault(road[end],set()).add(road['id'])
    for node,ids in rail_ends.items():
        for a in sorted(ids):
            for b in sorted(ids):
                if a<b:rail_join(a,b,nodes[node],'endpoint')

    # Index endpoints once instead of scanning every road for every node.
    # Preserve original road/node/layer traversal order for legacy archives.
    endpoints={}
    for road in roads:
        if road['kind']=='railway':continue
        for end,station in [('start',0),('end',road['_stations'][-1])]:
            endpoints.setdefault(road[end],{}).setdefault(layer_at_join(road,station),set()).add(road['id'])
    for name,p in nodes.items():
        for layer,ids in endpoints.get(name,{}).items():
            if len(ids)>=2:event(p,ids,layer)
    def check_clearance(ids,p):
        heights = [height_at_station(roads[road_id],project(roads[road_id],p)[1])
                   for road_id in ids]
        if abs(heights[0]-heights[1]) < MIN_CROSSING_CLEARANCE_M:
            names = " / ".join(roads[road_id]["name"] for road_id in ids)
            raise ValueError(f"{names}: grade-separated crossing at "
                             f"{p[0]:.1f}, {p[1]:.1f} needs at least "
                             f"{MIN_CROSSING_CLEARANCE_M:g} m vertical clearance")

    tested=set()
    for indices in grid.values():
        for i in indices:
            for j in indices:
                if j<=i or (i,j) in tested:continue
                tested.add((i,j))
                a,b=segments[i],segments[j]
                if a['road']==b['road'] or roads[a['road']].get('rail_hidden') or roads[b['road']].get('rail_hidden'):continue
                p=crossing(a['a'],a['b'],b['a'],b['b'])
                if p is not None:
                    ids=[a['road'],b['road']]
                    layer=join_layer(ids[0],p)
                    other=join_layer(ids[1],p)
                    if layer is None or layer!=other:
                        check_clearance(ids,p)
                        continue
                    rail_a=roads[ids[0]]['kind']=='railway'
                    rail_b=roads[ids[1]]['kind']=='railway'
                    if rail_a or rail_b:
                        if rail_a and rail_b and layer==0:
                            rail_join(ids[0],ids[1],p,'crossing')
                        # A crossing is not a drivable junction. Record the
                        # level crossing and clear road kerbs/paint across it.
                        if rail_a != rail_b and layer==0:
                            rail_id,road_id=(ids[0],ids[1]) if rail_a else (ids[1],ids[0])
                            rail,street=roads[rail_id],roads[road_id]
                            rail_dir,road_dir=(unit(a['a'],a['b']),unit(b['a'],b['b'])) if rail_a else (unit(b['a'],b['b']),unit(a['a'],a['b']))
                            sine=max(.2,abs(rail_dir[0]*road_dir[1]-rail_dir[1]*road_dir[0]))
                            station=project(street,p)[1]
                            walk=street.get('sidewalk_width_m',3.696) if street['kind'] in ('local','arterial') else 0
                            half=(rail['width']*.5+walk+1)/sine
                            street['marking_gaps'].append([max(0,station-half),min(street['_stations'][-1],station+half)])
                            records=rail.setdefault('rail_crossings',[])
                            if not any(x['road']==road_id and distance(x['p'],p)<1 for x in records):
                                records.append(dict(p=list(p),road=road_id,direction=list(road_dir),width=street['width'],walk=walk))
                        continue
                    crossings.append(dict(p=p,roads=ids))
                    event(p,ids,layer)
    # Match the editor's overlapping endpoint joins on flat custom roads.
    # Keep exact tolerance for ramps and positive decks; flat same-grade
    # underground footprints are ordinary navigable road joins.
    for road in roads:
        if road['kind']=='railway':continue
        for p,station,inner in [(road['points'][0],0,road['points'][1]),
                                (road['points'][-1],road['_stations'][-1],road['points'][-2])]:
            layer=layer_at_join(road,station)
            key=f'{int(p[0]//64)},{int(p[1]//64)}'
            ids={road['id']}
            nearby={}
            outward=unit(inner,p)
            for index in grid.get(key,[]):
                seg=segments[index]
                other=roads[seg['road']]
                if seg['road']==road['id'] or other['kind']=='railway':continue
                gap,t=near(p,seg['a'],seg['b'])
                if gap<.12 and join_layer(seg['road'],p)==layer:
                    ids.add(seg['road'])
                    continue
                underground_join=(layer is not None and layer<0 and all(
                    r.get('elevation',{}).get('start_layer')==layer==r.get('elevation',{}).get('end_layer')
                    for r in (road,other)))
                if layer is None or (('elevation' in road or 'elevation' in other) and not underground_join):continue
                if not allow_footprint_joins:
                    # Production maps use a conservative end-to-end tolerance;
                    # do not join parallel roads merely because shoulders touch.
                    q=[seg['a'][k]+t*(seg['b'][k]-seg['a'][k]) for k in (0,1)]
                    if gap>min(4.0,min(road['width'],other['width'])*.25) or min(distance(q,other['points'][0]),distance(q,other['points'][-1]))>.12:continue
                if gap>road['width']*.5+other['width']*.5:continue
                if underground_join and gap>other['width']*.5+road['width']*.5*.75:continue
                q=[seg['a'][k]+t*(seg['b'][k]-seg['a'][k]) for k in (0,1)]
                if join_layer(seg['road'],q)!=layer:continue
                tangent=unit(seg['a'],seg['b'])
                angle=abs(outward[0]*tangent[1]-outward[1]*tangent[0])
                at_end=min(distance(q,other['points'][0]),distance(q,other['points'][-1]))<.12
                if (road['surface'] in ('DIRT','GRAVEL','SAND')) != (other['surface'] in ('DIRT','GRAVEL','SAND')) and not at_end:continue
                toward=unit(p,q)
                if sum(outward[k]*toward[k] for k in (0,1))<.35:continue
                if not at_end and angle<.27:continue
                if any(road['id'] in e['roads'] and seg['road'] in e['roads'] and e['layer']==layer
                       and distance(e['p'],p)<max(20,min(road['width'],other['width'])*.65) for e in events):continue
                if seg['road'] not in nearby or gap<nearby[seg['road']][0]:
                    nearby[seg['road']]=(gap,q)
            if len(ids)>1:event(p,ids,layer)
            elif nearby:
                target,(gap,q)=min(nearby.items(),key=lambda entry:(entry[1][0],entry[0]))
                event([(p[k]+q[k])*.5 for k in (0,1)],{road['id'],target},layer)
    result=[]; merged_ramps=set()
    for e in events+alley_events:
        ids=sorted(e['roads']); center=e['p']
        alley_access=bool(e.get('alley_access'))
        for a in ids:
            for b in ids:
                if a<b:connections.add((a,b))
        base=max(roads[i]['width'] for i in ids)*.5+6
        arms=[]
        # Two nearly coincident road ends are one corner, not a four-way
        # intersection with tiny unusable legs beyond the meeting point.
        end_join=len(ids)==2 and all(not closed_road(roads[i]) and min(distance(center,roads[i]['points'][0]),distance(center,roads[i]['points'][-1]))<=max(1.0,min(4.0,roads[i]['width']*.25)) for i in ids)
        for road_id in ids:
            road=roads[road_id]; _,station=project(road,center)
            for side in [-1,1]:
                origin=station
                total=road['_stations'][-1]
                # At a closed spline's seam both ends are real approaches.
                if closed_road(road):
                    if station<.12 and side<0:origin=total
                    elif total-station<.12 and side>0:origin=0
                available=origin if side<0 else total-origin
                if available<.5 or (end_join and available<=max(1.0,min(4.0,road['width']*.25))):continue
                out=unit(sample(road,origin),sample(road,origin+side*min(5,available)))
                arms.append(dict(road=road_id,side=side,origin_station=origin,
                                 direction=out,available=available,width=road['width']))
        track_access=any(roads[i]['kind']=='track' for i in ids) and any(roads[i]['kind']!='track' for i in ids)
        merge=None if alley_access or track_access else ramp_merge(roads,arms)
        if merge:merged_ramps.add((merge['ramp_road'],merge['ramp_side']==-1))
        # Coincident route pieces describe one physical approach.
        unique=[]
        for arm in sorted(arms,key=lambda a:-a['width']):
            if not any(sum(arm['direction'][k]*b['direction'][k] for k in (0,1))>.998 for b in unique):unique.append(arm)
        arms=unique
        if len(arms)<2:continue
        dot=sum(arms[0]['direction'][k]*arms[1]['direction'][k] for k in (0,1))
        minor=not track_access and not merge and (alley_access or (any(is_street(roads[a['road']]) for a in arms) and any(not is_street(roads[a['road']]) for a in arms)))
        square=any(roads[a['road']].get('junctionStyle')=='square' or
            (abs(a['origin_station']-(roads[a['road']]['_stations'][-1] if a['side']==-1 else 0))<.15
             and endpoint_mode(roads[a['road']],a['side']==-1)=='square') for a in arms)
        # A lane change is a continuation, not a controlled intersection.
        # Only two genuinely opposing approaches qualify; crossings and
        # T-junctions retain their ordinary control and turning rules.
        # Shallow bends at portals need a paved join rather than separate butt ends.
        tunnel_continuation=(not minor and not merge and len(arms)==2 and dot<-.94
            and arms[0]['road']!=arms[1]['road']
            and any({roads[a['road']].get('elevation',{}).get('start_layer',0),
                     roads[a['road']].get('elevation',{}).get('end_layer',0)}=={-1,0}
                    for a in arms)
            and all(roads[a['road']]['surface'] in ('ASPHALT','CONCRETE') for a in arms))
        lane_transition=(not minor and len(arms)==2 and dot<-.94 and arms[0]['road']!=arms[1]['road']
            and all(roads[a['road']]['kind'] in ('highway','arterial','rural','mountain','local')
                    and roads[a['road']]['surface'] in ('ASPHALT','CONCRETE') for a in arms)
            and max(2,roads[arms[0]['road']].get('lanes',2))!=max(2,roads[arms[1]['road']].get('lanes',2)))
        lane_transition=lane_transition or tunnel_continuation
        continuous_bend=(not track_access and end_join and len(arms)==2 and -.9995<=dot<=.45 and not minor and not merge and not square and e['layer']==0
            and all(flat_surface(roads[a['road']]) for a in arms)
            and (all(roads[a['road']]['surface'] in ('ASPHALT','CONCRETE') for a in arms)
                 or (roads[arms[0]['road']]['surface']==roads[arms[1]['road']]['surface'] and roads[arms[0]['road']]['surface'] in ('DIRT','GRAVEL','SAND')))
            and roads[arms[0]['road']]['lanes']==roads[arms[1]['road']]['lanes']
            and abs(arms[0]['width']-arms[1]['width'])<.1
            and min(a['available'] for a in arms)>=max(a['width'] for a in arms)*1.15)
        if not track_access and len(arms)==2 and dot<-.9995 and abs(arms[0]['width']-arms[1]['width'])<.1 and not lane_transition and not minor:
            if distance(sample(roads[arms[0]['road']],arms[0]['origin_station']),sample(roads[arms[1]['road']],arms[1]['origin_station']))<.12:
                continue  # genuinely coincident straight ends need no patch
        direct_end_join=(end_join and len(arms)==2 and not track_access and not alley_access and not merge and not lane_transition and e['layer']==0 and dot<.45 and all(flat_surface(roads[a['road']]) for a in arms) and (roads[arms[0]['road']]['surface']!=roads[arms[1]['road']]['surface'] or all(roads[a['road']]['kind']=='alley' for a in arms)))
        common_bend_cap=min((min(a['available']*.70,roads[a['road']]['_stations'][-1]*.46) for a in arms),default=0.0) if continuous_bend else 0.0
        for arm in arms:
            clearance=1.0 if minor else base
            if continuous_bend:clearance=max(clearance,arm['width']*1.25+4)
            for other in arms:
                if other is arm:continue
                cosine=sum(arm['direction'][k]*other['direction'][k] for k in (0,1))
                sine=abs(arm['direction'][0]*other['direction'][1]-arm['direction'][1]*other['direction'][0])
                if minor and sine>.15:
                    # Tight mouths: each arm extends only as far as the adjacent strip.
                    clearance=max(clearance,(other['width']*.5+arm['width']*.5*abs(cosine))/sine+1)
                elif not minor and cosine>0 and sine>.025:
                    clearance=max(clearance,(other['width']*.5+arm['width']*.5*cosine)/sine+3)
            if lane_transition and (not tunnel_continuation or roads[arms[0]['road']]['lanes']!=roads[arms[1]['road']]['lanes']):
                # Leave a useful lane-change run before/after the join, but
                # reserve at least 30% of each approach for normal travel.
                difference=abs(roads[arms[0]['road']]['lanes']-roads[arms[1]['road']]['lanes'])
                clearance=max(clearance,18+8*difference)
            arm['setback']=min(60 if lane_transition else 40,clearance,arm['available']*.70)
            road=roads[arm['road']]
            if continuous_bend:arm['setback']=min(arm['setback'],common_bend_cap)
            elif direct_end_join:arm['setback']=min(arm['setback'],max(2.0,arm['width']*.85),arm['available']*.46)
            arm['station']=max(0,min(road['_stations'][-1],arm['origin_station']+arm['side']*arm['setback']))
            arm['p']=sample(road,arm['station'])
            arm['direction']=unit(sample(road,arm['station']-arm['side']*.4),sample(road,arm['station']+arm['side']*.4))
            arm['angle']=math.atan2(arm['p'][1]-center[1],arm['p'][0]-center[0])
            arm['control']='none'
        arms.sort(key=lambda a:a['angle'])
        ranks=[PRIORITY[roads[a['road']]['kind']] for a in arms]
        roundabout=any(roads[a['road']]['name']=='Civic Roundabout' for a in arms)
        control='none'
        if track_access:
            control='priority'
            for arm in arms:arm['control']='none' if roads[arm['road']]['kind']=='track' else 'yield'
        elif lane_transition:
            control='lane_transition'
        elif merge:
            control='merge'
            for arm in arms:arm['control']='yield' if arm['road']==merge['ramp_road'] else 'none'
        elif minor:
            control='priority'
            for arm in arms:
                arm['control']='stop' if is_street(roads[arm['road']]) or (alley_access and roads[arm['road']]['kind']=='alley') else 'none'
        elif len(arms)>=3:
            if roundabout:
                control='roundabout'
                for arm in arms:
                    if roads[arm['road']]['name']!='Civic Roundabout':arm['control']='yield'
            else:
                pairs=[]
                for i,a in enumerate(arms):
                    for j,b in enumerate(arms[i+1:],i+1):
                        dot=sum(a['direction'][k]*b['direction'][k] for k in (0,1))
                        same=roads[a['road']]['name']==roads[b['road']]['name']
                        if dot<-.45 or (same and dot<.3):
                            score=min(ranks[i],ranks[j])*100+(25 if same else 0)-dot*10
                            pairs.append((score,i,j))
                # Equal-rank urban crossroads get an explicit all-way stop.
                all_way=len(arms)>=4 and len(set(ranks))==1 and max(ranks)<=4
                if pairs and not all_way:
                    _,i,j=max(pairs)
                    for k,arm in enumerate(arms):
                        if k not in [i,j]:arm['control']='stop'
                    control='priority'
                else:
                    for arm in arms:arm['control']='stop'
                    control='all_way_stop'
        polygon=[]; curbs=[]
        for i,a in enumerate(arms):
            b=arms[(i+1)%len(arms)]
            da,db=a['direction'],b['direction']
            na,nb=[-da[1],da[0]],[-db[1],db[0]]
            right=[a['p'][k]-na[k]*a['width']*.5 for k in (0,1)]
            start=[a['p'][k]+na[k]*a['width']*.5 for k in (0,1)]
            end=[b['p'][k]-nb[k]*b['width']*.5 for k in (0,1)]
            polygon.append(right)
            det=da[0]*db[1]-da[1]*db[0]
            corner=[]
            if abs(det)>.08:
                delta=[end[k]-start[k] for k in (0,1)]
                t=(delta[0]*db[1]-delta[1]*db[0])/det
                handle=[start[k]+da[k]*t for k in (0,1)]
                if distance(handle,center)>max(55,base*3):handle=[(start[k]+end[k])*.5 for k in (0,1)]
                if square:
                    corner=[start,handle,end]
                else:
                    steps=max(12,min(48,math.ceil((distance(start,handle)+distance(handle,end))/1.0)))
                    for step in range(steps+1):
                        t=step/steps
                        corner.append([(1-t)**2*start[k]+2*t*(1-t)*handle[k]+t*t*end[k] for k in (0,1)])
            else:corner=[start,end]
            polygon.extend(corner)
            curbs.append(corner)
        bend_path=[]
        if continuous_bend:
            # The same sampled quadratic supplies both road edges and the
            # continuous lane paint. Tangent directions match the mouths.
            a,b=arms
            p0,p1=a['p'],b['p']
            da,db=a['direction'],b['direction']
            det=da[0]*db[1]-da[1]*db[0]
            delta=[p1[k]-p0[k] for k in (0,1)]
            h=(delta[0]*db[1]-delta[1]*db[0])/det if abs(det)>.01 else 0.0
            handle=[p0[k]+da[k]*h for k in (0,1)]
            tangent_valid=(abs(det)>.01 and h<0 and sum((p1[k]-handle[k])*db[k] for k in (0,1))>0 and max(distance(handle,p0),distance(handle,p1))<=distance(p0,p1)*1.5)
            left=[];right=[]
            for i in range(25):
                t=i/24
                p=[(1-t)**2*p0[k]+2*t*(1-t)*handle[k]+t*t*p1[k] for k in (0,1)]
                tangent=unit([0,0],[(1-t)*(handle[k]-p0[k])+t*(p1[k]-handle[k]) for k in (0,1)])
                normal=[-tangent[1],tangent[0]]
                half=(a['width']*(1-t)+b['width']*t)*.5
                bend_path.append(p)
                left.append([p[k]+normal[k]*half for k in (0,1)])
                right.append([p[k]-normal[k]*half for k in (0,1)])
            candidate=clean_polygon(right+left[::-1])
            if tangent_valid and simple_polygon(candidate):
                polygon=candidate
                # Arm order matches the standard outward curb convention.
                curbs=[right,left[::-1]]
            else:
                continuous_bend=False
                bend_path=[]
        seam=None
        if direct_end_join and not continuous_bend:
            seam=end_seam(arms,center)
            if seam:polygon,curbs,_,_=seam
        polygon=clean_polygon(polygon)
        if not simple_polygon(polygon):
            # Curved acute approaches can overlap their own tangent mouths.
            # Use a rounded compound apron, with kerbs only outside road lanes.
            polygon=rounded_hull(polygon,square)
            curbs=[]; run=[]
            for a,b in zip(polygon,polygon[1:]+polygon[:1]):
                count=max(1,math.ceil(distance(a,b)))
                for step in range(count):
                    p=[a[k]+(b[k]-a[k])*step/count for k in (0,1)]
                    clear=all(project(roads[road_id],p)[0]>roads[road_id]['width']*.5+.15 for road_id in ids)
                    if clear:run.append(p)
                    else:
                        if len(run)>1:curbs.append(run)
                        run=[]
            if len(run)>1:curbs.append(run)
        for arm in arms:
            road=roads[arm['road']]
            s=arm['origin_station']; end=arm['station']
            if continuous_bend or seam:
                endpoint=0 if arm['side']==1 else road['_stations'][-1]
                road.setdefault('bend_gaps',[]).append([min(endpoint,end),max(endpoint,end)])
                s=endpoint
            if not alley_access:
                road['marking_gaps'].append([max(0,min(s,end)-.5),min(road['_stations'][-1],max(s,end)+.5)])
            for key in ['available','origin_station','angle']:arm.pop(key,None)
        radius=max(distance(center,p) for p in polygon)+2
        junction=dict(p=center,roads=ids,approaches=arms,polygon=polygon,curbs=curbs,
                      radius=radius,control=control,kind='lane_transition' if lane_transition else 'merge' if merge else ('crossroads' if len(arms)>=4 else ('t_junction' if len(arms)==3 else 'bend')),**(merge or {}))
        if track_access:junction['track_access']=True
        if continuous_bend:junction['continuous_bend']=True; junction['bend_path']=bend_path
        if seam:
            junction['road_end_join']=True
            junction['road_end_halves']=seam[2]
            junction['shared_seam']=seam[3]
        if tunnel_continuation:junction['tunnel_continuation']=True
        if minor:junction['street_access']=True
        if alley_access:
            junction['alley_access']=True
            junction['kind']='alley_access'
        if square:junction['corner_style']='square'
        if e['layer']:
            junction['road_layer']=e['layer']
        candidate=compact(junction) or track_union(junction,roads)
        if candidate is not None:junction.update(candidate)
        result.append(junction)
    for road in roads:
        for end in (False,True):
            if endpoint_mode(road,end)=='merge' and (road['id'],end) not in merged_ramps:
                raise ValueError('On-ramp endpoint needs a valid three-arm merge: '+road['name'])
    for road in roads:
        merged=[]
        for a,b in sorted(road['marking_gaps']):
            if merged and a<=merged[-1][1]:merged[-1][1]=max(b,merged[-1][1])
            else:merged.append([a,b])
        road['marking_gaps']=merged
        if 'bend_gaps' in road:road['bend_gaps'].sort()
        road.pop('_stations')
    return result,connections,crossings
