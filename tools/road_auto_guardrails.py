"""Compile road-linked guardrails into ordinary solid guardrail path props.

Percentages refer to baked centreline length, left/right to stored direction.
Use exact baked roads and junctions; never persist derived geometry in the source.
"""
from bisect import bisect_right
from collections import defaultdict
import math

WIDTH = .65
CELL = 64
CLEARANCE = 3.0
DEFAULT_GAP_M = 1.5 - WIDTH/2
MAX_GAP_M = 100.0


def ground(road):
    profile = road.get("elevation", {})
    return all(v == 0 for v in profile.get("point_layers",
        [profile.get("start_layer", 0), profile.get("end_layer", 0)]))


def set_auto_guardrails(road, source):
    if "autoGuardrails" not in source:
        return
    settings = source["autoGuardrails"]
    if not isinstance(settings, dict) or set(settings) - {"left", "right"} or not ground(source):
        raise ValueError("Invalid road-linked guardrail sides or elevation")
    for side, interval in settings.items():
        if (not isinstance(interval, list) or len(interval) not in (2, 3) or
                any(type(v) not in (int, float) or not math.isfinite(v) or not 0 <= v <= 100 for v in interval)
                or interval[0] >= interval[1]):
            raise ValueError("Invalid road-linked guardrail range")
    if settings:
        road["autoGuardrails"] = settings


def point_segment(p, a, b):
    dx, dy = b[0]-a[0], b[1]-a[1]
    t = max(0, min(1, ((p[0]-a[0])*dx+(p[1]-a[1])*dy)/max(1e-12, dx*dx+dy*dy)))
    return math.hypot(p[0]-a[0]-t*dx, p[1]-a[1]-t*dy)


def cells(a, b, pad):
    for x in range(math.floor((min(a[0],b[0])-pad)/CELL), math.floor((max(a[0],b[0])+pad)/CELL)+1):
        for y in range(math.floor((min(a[1],b[1])-pad)/CELL), math.floor((max(a[1],b[1])+pad)/CELL)+1):
            yield x,y


def _stations(path):
    out=[0.]
    for a,b in zip(path,path[1:]):
        out.append(out[-1]+math.dist(a,b))
    return out


def _slice(path, stations, start, end):
    def at(s):
        i=max(0,min(len(path)-2,bisect_right(stations,s)-1))
        t=max(0,min(1,(s-stations[i])/max(.000001,stations[i+1]-stations[i])))
        return tuple(a+(b-a)*t for a,b in zip(path[i],path[i+1]))
    if end-start<.001:
        return []
    return [at(start),*[tuple(p) for p,s in zip(path,stations) if start+.001<s<end-.001],at(end)]


def _clean(path):
    out=[]
    for p in path:
        p=tuple(p)
        if not out or math.dist(p,out[-1])>.001:
            out.append(p)
    return out


def _offset(path, distance):
    # Intersect adjacent offset lines at every vertex. Unlike a sampled
    # centreline normal, the inside miter does not cut into the pavement.
    path=_clean(path)
    if len(path)<2:
        return []
    def normal(a,b):
        dx,dy=b[0]-a[0],b[1]-a[1]
        length=math.hypot(dx,dy)
        return dy/length,-dx/length
    normals=[normal(a,b) for a,b in zip(path,path[1:])]
    closed=math.dist(path[0],path[-1])<.001 and len(path)>3
    out=[]
    for i,p in enumerate(path):
        n=normals[max(0,i-1)]
        m=normals[min(i,len(normals)-1)]
        if closed and i in (0,len(path)-1):
            n,m=normals[-1],normals[0]
        den=1+n[0]*m[0]+n[1]*m[1]
        if den<.12:
            # Near reversal has no finite safe miter. Clearance testing
            # will reject any connecting chord that enters the roadway.
            out.extend([(p[0]+n[0]*distance,p[1]+n[1]*distance),
                        (p[0]+m[0]*distance,p[1]+m[1]*distance)])
        else:
            out.append((p[0]+(n[0]+m[0])*distance/den,p[1]+(n[1]+m[1])*distance/den))
    return _clean(out)


def _side_at_join(side, endpoint):
    # Left/right is relative to stored road direction, not arm direction.
    return side if endpoint==0 else ("right" if side=="left" else "left")


def props_for(roads, junctions, width, height, width_scale=1.1):
    if not any(r.get("autoGuardrails") for r in roads):
        return []
    records={}
    parent={}
    for road in roads:
        path=_clean(road["points"])
        if len(path)<2:
            continue
        rid=road["id"]
        stations=_stations(path)
        records[rid]=dict(road=road,path=path,stations=stations,low=0.,high=stations[-1])
        parent[rid]=rid
    def root(rid):
        while parent[rid]!=rid:
            parent[rid]=parent[parent[rid]]
            rid=parent[rid]
        return rid
    joins=[]
    occupied=set()
    for j in junctions:
        arms=j.get("approaches",[])
        if j.get("road_layer",0)!=0:
            continue
        for arm in arms:
            occupied.add((arm["road"],0 if arm["side"]>0 else 1))
        if not j.get("continuous_bend") or len(arms)!=2:
            continue
        first,last=arms
        a,b=first["road"],last["road"]
        if a==b or a not in records or b not in records:
            continue
        if not ground(records[a]["road"]) or not ground(records[b]["road"]):
            continue
        bend=_clean(j.get("bend_path",[]))
        if len(bend)<2:
            continue
        ea,eb=(0 if arm["side"]>0 else 1 for arm in arms)
        for rid,endpoint,arm in ((a,ea,first),(b,eb,last)):
            rec=records[rid]
            rec["low" if endpoint==0 else "high"]=max(0.,min(rec["stations"][-1],float(arm["station"])))
        parent[root(a)]=root(b)
        joins.append((a,ea,b,eb,bend))
    # Coincident straight continuations need no junction patch; connect
    # their enabled matching sides without inventing a T-junction closure.
    ends=defaultdict(list)
    for rid,rec in records.items():
        if not ground(rec["road"]):continue
        for endpoint,p in ((0,rec["path"][0]),(1,rec["path"][-1])):
            ends[tuple(round(v,3) for v in p)].append((rid,endpoint))
    for end_list in ends.values():
        if len(end_list)!=2:continue
        (a,ea),(b,eb)=end_list
        if a==b or (a,ea) in occupied or (b,eb) in occupied:continue
        ra,rb=records[a],records[b]
        if abs(ra["road"]["width"]-rb["road"]["width"])>.1:continue
        pa=ra["path"] if ea==0 else ra["path"][::-1]
        pb=rb["path"] if eb==0 else rb["path"][::-1]
        da=(pa[1][0]-pa[0][0],pa[1][1]-pa[0][1])
        db=(pb[1][0]-pb[0][0],pb[1][1]-pb[0][1])
        if sum(x*y for x,y in zip(da,db))/max(.001,math.hypot(*da)*math.hypot(*db))>-.995:continue
        parent[root(a)]=root(b)
        joins.append((a,ea,b,eb,[pa[0],pb[0]]))
    grid=defaultdict(list)
    def index_path(path, rid, half):
        pad=half+CLEARANCE+WIDTH
        for a,b in zip(path,path[1:]):
            for cell in cells(a,b,pad+2):
                grid[cell].append((root(rid),a,b,half,pad))
    for rid,rec in records.items():
        road=rec["road"]
        profile=road.get("elevation",{})
        layers=profile.get("point_layers",[profile.get("start_layer",0),profile.get("end_layer",0)])
        if all(v>0 for v in layers) or all(v<0 for v in layers):continue
        index_path(_slice(rec["path"],rec["stations"],rec["low"],rec["high"]),rid,float(road["width"])*width_scale/2)
    for a,ea,b,eb,bend in joins:
        index_path(bend,a,max(records[a]["road"]["width"],records[b]["road"]["width"])*width_scale/2)
    junction_grid=defaultdict(list)
    for j in junctions:
        if j.get("road_layer",0)!=0 or j.get("continuous_bend"):continue
        pad=float(j["radius"])*width_scale+3
        for cell in cells(j["p"],j["p"],pad+2):
            junction_grid[cell].append((j["p"],pad))
    # One piece per configured side. Join only when BOTH ranges reach the
    # adjoining endpoint and offsets agree; preserve intentional gaps.
    pieces={}
    links={}
    for rid,rec in records.items():
        road=rec["road"]
        settings=road.get("autoGuardrails",{})
        if settings and not ground(road):raise ValueError("Road-linked guardrails require ground level")
        for side,interval in settings.items():
            start,end=(rec["stations"][-1]*v/100 for v in interval[:2])
            path=_slice(rec["path"],rec["stations"],max(start,rec["low"]),min(end,rec["high"]))
            if len(path)<2:continue
            gap=interval[2] if len(interval)==3 else DEFAULT_GAP_M
            pieces[rid,side]=dict(path=path,offset=float(road["width"])*width_scale/2+WIDTH/2+gap,
                                  endpoints=[interval[0]<=.0001,interval[1]>=99.9999])
    for a,ea,b,eb,bend in joins:
        for side in ("left","right"):
            # Arms point outward. The same physical side is opposite
            # relative to the two outward arm directions.
            other=_side_at_join("right" if _side_at_join(side,ea)=="left" else "left",eb)
            ka,kb=(a,side),(b,other)
            if ka not in pieces or kb not in pieces:continue
            pa,pb=pieces[ka],pieces[kb]
            if not pa["endpoints"][ea] or not pb["endpoints"][eb] or abs(pa["offset"]-pb["offset"])>.01:continue
            links[ka,ea]=(kb,eb,bend)
            links[kb,eb]=(ka,ea,bend[::-1])
    output=[]
    visited=set()
    # Open chains start at an unlinked end; closed tracks start anywhere.
    order=sorted(pieces,key=lambda key: (int((key,0) in links and (key,1) in links),str(key)))
    for key in order:
        if key in visited:continue
        entry=1 if (key,0) in links and (key,1) not in links else 0
        current,entrance=key,entry
        center=[]
        offset=pieces[key]["offset"]*(1 if key[1]=="left" else -1)*(1 if entry==0 else -1)
        while current not in visited:
            visited.add(current)
            piece=pieces[current]
            center.extend(piece["path"] if entrance==0 else piece["path"][::-1])
            link=links.get((current,1-entrance))
            if link is None:break
            current,entrance,bend=link
            center.extend(bend)
            if current==key:
                center.append(center[0])
                break
        path=_offset(center,offset)
        rid,side=key
        component=root(rid)
        run=[]
        serial=0
        def flush():
            nonlocal run,serial
            if len(run)>1:
                x0,y0=map(min,zip(*run));x1,y1=map(max,zip(*run))
                x,y=(x0+x1)/2,(y0+y1)/2
                output.append(dict(id=f"prop-auto-rail-{rid}-{side}-{serial}",name="Road-linked guardrail",type="guardrail",
                    assetId="",x=x,y=y,rotation=0,scale=1,
                    assetSize=[x1-x0+WIDTH,y1-y0+WIDTH],guardrailWidth=WIDTH,
                    guardrailPoints=[[a-x,b-y] for a,b in run]))
                serial+=1
            run=[]
        def safe(p):
            if not 3<=p[0]<=width-3 or not 3<=p[1]<=height-3:return False
            cell=math.floor(p[0]/CELL),math.floor(p[1]/CELL)
            if any(math.dist(p,c)<pad+1 for c,pad in junction_grid[cell]):return False
            return not any(point_segment(p,a,b)<(half+WIDTH/2-.0001 if group==component else pad+1)
                           for group,a,b,half,pad in grid[cell])
        def append(p):
            nonlocal run
            if not safe(p):
                flush();return
            if run and math.dist(p,run[-1])<.05:return
            if run:
                a=run[-1]
                count=max(1,math.ceil(math.dist(a,p)/.25))
                if any(not safe(tuple(x+(y-x)*i/count for x,y in zip(a,p))) for i in range(1,count)):
                    flush()
            run.append(p)
            if len(run)==100:
                last=run[-1];flush();run=[last]
        if path:
            append(path[0])
        for a,b in zip(path,path[1:]):
            count=max(1,math.ceil(math.dist(a,b)/1.5))
            for i in range(1,count+1):
                append(tuple(x+(y-x)*i/count for x,y in zip(a,b)))
        flush()
    return output


def with_auto_props(doc, roads, junctions, width, height, width_scale=1.1):
    generated=props_for(roads,junctions,width,height,width_scale)
    if not generated:
        return doc
    return {**doc,"props":[*doc.get("props",[]),*generated]}
