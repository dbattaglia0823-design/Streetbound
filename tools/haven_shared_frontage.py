"""Consolidate only new attached-row pedestrian links into shared sidewalks.

Original streets, old individual walks, buildings and gameplay stay exactly
as authored. Each new multi-unit run receives one existing native sidewalk
ribbon joining every door to the street sidewalk. Rows are split at any
existing storefront or real gap, so no pavement spans a protected entrance.
"""
from collections import defaultdict
import math
from haven_attached_rows import connected,FITS,asset,fitted
from haven_parking_layout import dot,perp,add,mul

PREFIX="prop-city-infill-row-"
SHARED="prop-city-walk-shared-row-"
def center(p):return p["x"],p["y"]
def visible(p,u):
    f=FITS[asset(p)];w=p["assetSize"][0];at=dot(center(p),u)
    return at+f[4]*w,at+f[5]*w
def touching(a,b):
    if abs(a["rotation"]-b["rotation"])>.01:return False
    r=math.radians(a["rotation"]);u=(math.cos(r),math.sin(r));v=perp(u)
    aa,bb=visible(a,u),visible(b,u)
    gap=max(aa[0]-bb[1],bb[0]-aa[1])
    if not -.02<=gap<=.004:return False
    ay=[dot(q,v) for q in fitted(a)];by=[dot(q,v) for q in fitted(b)]
    return min(max(ay),max(by))-max(min(ay),min(by))>8
def points(p):
    return [add(center(p),q) for q in p["sidewalkPoints"]]

def consolidate(doc):
    props=doc["props"];by={p["id"]:p for p in props}
    units=[p for p in props if connected(p) and p["id"].startswith(PREFIX)]
    graph=defaultdict(set)
    for i,p in enumerate(units):
        for q in units[i+1:]:
            if touching(p,q):
                graph[p["id"]].add(q["id"]);graph[q["id"]].add(p["id"])
    seen=set();retire=set();merged=[];runs=[]
    for p in units:
        k=p["id"]
        if k in seen:continue
        todo=[k];members=[]
        while todo:
            key=todo.pop()
            if key in seen:continue
            seen.add(key);members.append(by[key]);todo.extend(sorted(graph[key]-seen))
        if len(members)==1:continue
        r=math.radians(p["rotation"]);u=(math.cos(r),math.sin(r));v=perp(u)
        records=[by["prop-city-walk-"+m["id"]] for m in members]
        all_points=[z for row in records for z in points(row)]
        along=[dot(z,u) for z in all_points];across=[dot(z,v) for z in all_points]
        low,high=min(along),max(along);bottom,top=min(across),max(across)
        # Native paint is 1.12× authored width. Author the measured
        # endpoint span plus 0.10m *painted* allowance, so broad shared
        # ribbons join the curb without painting into a vehicle lane.
        width=math.ceil((top-bottom+.10)/1.12*1000)/1000
        if not .8<=width<=12:raise ValueError("Unexpected shared frontage width")
        mid_v=(bottom+top)*.5
        # End caps remain inside the visible attached frontage, never
        # extend along a parking/access break. Preserve individual door
        # centers by moving a cap inward only as much as strictly needed.
        vis=[visible(m,u) for m in members]
        minimum=min(x[0] for x in vis);maximum=max(x[1] for x in vis)
        cap=width*.56
        low=max(low,minimum+cap+.05);high=min(high,maximum-cap-.05)
        s=add(mul(u,low),mul(v,mid_v));t=add(mul(u,high),mul(v,mid_v))
        if high-low<.8:raise ValueError("Degenerate shared frontage")
        mid=mul(add(s,t),.5)
        # Native path geometry is a thick polyline with circular caps.
        # Its exact rendered-width capsule covers every old door center
        # and street sidewalk endpoint.
        from haven_parking_layout import ds
        if any(ds(z,s,t)>width*.56-.025 for z in all_points):
            raise ValueError("Shared sidewalk fails individual door coverage")
        merged.append({"id":SHARED+min(m["id"].removeprefix(PREFIX) for m in members),
                       "name":"Shared attached storefront sidewalk","type":"sidewalk",
                       "x":round(mid[0],3),"y":round(mid[1],3),"rotation":0,"scale":1,
                       "assetSize":[round(abs(t[0]-s[0])+width,3),round(abs(t[1]-s[1])+width,3)],
                       "sidewalkWidth":width,
                       "sidewalkPoints":[[round(z[0]-mid[0],3),round(z[1]-mid[1],3)] for z in (s,t)]})
        retire.update(row["id"] for row in records);runs.append(len(members))
    doc["props"]=[p for p in props if p["id"] not in retire]+merged
    return {"new_units":len(units),"retired_walks":len(retire),"shared_strips":len(merged),
            "unchanged_single_walks":len(units)-len(retire),"reduction":len(retire)-len(merged),"max_run":max(runs,default=0)}
