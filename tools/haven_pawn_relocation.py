"""Move Market Pawn and its actual parking out of Residential green.

A deterministic geometry search keeps the existing fitted shop, lot, door
path, event identity and street graph. No unrelated prop or park is changed.
"""
import math
from collections import defaultdict
from haven_uniform_buildings import polygon,center,cells
from haven_parking_layout import polygon_rectangle,poly_segment,poly_point,separated,closest,edges,sub,add,mul,norm,perp,dot,ds,sd
from haven_shared_frontage import points
from haven_commercial_access import gap as poly_gap

SHOP="prop-hr-0022";LOT="prop-shop-parking-0022";WALK="prop-shop-walk-0022"
MARKER="marker-robbery-pawn";APPROACH="region-approach-robbery-pawn"
def relocate(doc,archive,report=False):
    props=doc["props"];by={p["id"]:p for p in props}
    shop,lot,walk=(by[k] for k in (SHOP,LOT,WALK))
    marker=next(m for m in doc["markers"] if m["id"]==MARKER)
    approach=next(r for r in doc["regions"] if r["id"]==APPROACH)
    oldcenter=center(shop);roads=archive["roads"]
    ground=[(z["road"],tuple(z["a"]),tuple(z["b"]),roads[z["road"]]["width"]*.575+roads[z["road"]].get("sidewalk_width_m",0)) for z in archive["segments"] if not roads[z["road"]].get("elevation") or max(roads[z["road"]]["elevation"]["start_layer"],roads[z["road"]]["elevation"]["end_layer"])>=0]
    flat=[z for z in ground if not roads[z[0]].get("elevation") and roads[z[0]]["kind"] not in ("railway","track") and roads[z[0]]["surface"] in ("ASPHALT","CONCRETE")]
    og=defaultdict(list);rg=defaultdict(list);wg=defaultdict(list)
    protected=[]
    def index(grid,key,poly,pad=2):
        for c in cells(poly,pad):grid[c].append(key)
    for p in props:
        if p["id"] in (SHOP,LOT,WALK):continue
        if p["type"]=="sidewalk":
            for a,b in zip(points(p),points(p)[1:]):index(wg,(a,b,p["sidewalkWidth"]*.56),(a,b),p["sidewalkWidth"]*.56+1)
        else:
            h=polygon(p);index(og,(p["id"],h),h)
    for i,a,b,e in ground:index(rg,(i,a,b,e),(a,b),e+2)
    for p in props:
        if p["type"]!="parking" or p["id"]==LOT:continue
        h=polygon(p);q=min((closest(center(p),a,b) for _,a,b,_ in flat),key=lambda q:math.dist(q,center(p)))
        _,entry,_=min((ds(q,a,b),closest(q,a,b),norm(sub(b,a))) for a,b in edges(h))
        out=norm(sub(q,entry));t=perp(out);w=p["entranceWidth"]*.5;inside=sub(entry,mul(out,2))
        throat=(sub(inside,mul(t,w)),add(inside,mul(t,w)),add(q,mul(t,w)),sub(q,mul(t,w)))
        index(og,("throat-"+p["id"],throat),throat)
    # Explicit green parks and residential garden interiors are protected,
    # as are all other active marker approach parcels.
    for r in doc["regions"]:
        if r["id"]==APPROACH:continue
        if r["id"].startswith(("region-park-","region-parkwalk-","region-parkcross-","region-res-yard-","region-approach-","region-cargo-yard","region-blackline-yard","region-bluewater")):
            h=tuple((p["x"],p["y"]) for p in r["points"]);protected.append((r["id"],h))
    for m in doc["markers"]:
        if m["id"]==MARKER:continue
        radius=max(12.,float(m.get("properties",{}).get("radius_m",0)))
        protected.append((m["id"],polygon_rectangle(center(m),(radius*2,radius*2))))
    for r in doc["races"]:
        if r["points"][0].get("road_layer",0)!=0:continue
        for p in r["points"]+[r["player_start"]]+r["enemy_starts"]:
            protected.append((r["id"],polygon_rectangle(center(p),(12,12))))
    def near(grid,h):return set(x for c in cells(h,2) for x in grid[c])
    def clear(h,pad=.9,road=True):
        if any(not separated(h,o,pad) for _,o in near(og,h)):return False
        if any(poly_segment(h,a,b)<w+.15 for a,b,w in near(wg,h)):return False
        if any(not separated(h,o,.5) for _,o in protected):return False
        if road and any(poly_segment(h,a,b)<e+.4 for _,a,b,e in near(rg,h)):return False
        return True
    def path_clear(route,h,lh):
        for a,b in zip(route,route[1:]):
            if math.dist(a,b)<.505 or poly_segment(h,a,b)<1.03:return False
            if any(poly_segment(o,a,b)<1.03 for _,o in near(og,(a,b))):return False
            if any(sd(a,b,s,t)<max(2.,e-1.) for _,s,t,e in near(rg,(a,b))):return False
            if any(poly_segment(o,a,b)<1.03 for _,o in protected):return False
        return True
    def holder(q,t,n,d,shift):
        at=add(add(q,mul(t,shift)),mul(n,d+16))
        angle=math.degrees(math.atan2(t[1],t[0]))
        newlot=dict(lot,x=round(at[0],3),y=round(at[1],3),rotation=round(angle,3))
        lh=polygon(newlot)
        if not clear(lh):return None
        # Actual nearest road and exact native side perpendicular mouth.
        _,rid,entryroad=min((ds(at,a,b),i,closest(at,a,b)) for i,a,b,_ in flat)
        gap,entry,side=min((ds(entryroad,a,b),closest(entryroad,a,b),norm(sub(b,a))) for a,b in edges(lh))
        out=norm(sub(entryroad,entry))
        if not 1<=gap<=25.5 or abs(dot(out,perp(side)))<.98:return None
        if any(j.get("road_layer",0)==0 and math.dist(j["p"],entryroad)<15 for j in archive["junctions"]):return None
        across=perp(out);w=lot["entranceWidth"]*.5;inside=sub(entry,mul(out,2))
        throat=(sub(inside,mul(across,w)),add(inside,mul(across,w)),add(entryroad,mul(across,w)),sub(entryroad,mul(across,w)))
        # Connector intentionally crosses only the matching road shoulder.
        if not clear(throat,road=False):return None
        return newlot,lh,rid,entry,entryroad,throat
    # At-grade public/service street-station candidates near the old market,
    # restricted to nonpark commercial land. No changes to other structures.
    stations={}
    for i,a,b,e in flat:
        if i>=44 or min(math.dist(a,oldcenter),math.dist(b,oldcenter))>300:continue
        tangent=norm(sub(b,a))
        if min(abs(tangent[0]),abs(tangent[1]))>.015:continue
        t=(1.,0.) if abs(tangent[0])>.9 else (0.,1.)
        for q in (a,b):
            if not (660<=q[0]<=1400 and 760<=q[1]<=1400):continue
            # Snap only along the sampled actual straight street.
            axis=round(dot(q,t)/3)*3
            q=add(mul(t,axis),mul(perp(t),dot(q,perp(t))))
            if ds(q,a,b)>2:continue
            key=(i,round(q[0],2),round(q[1],2))
            stations[key]=(q,t,e)
    candidates=[]
    for q,t,e in stations.values():
        for sign in (-1,1):
            n=mul(perp(t),sign)
            for depth in (e+1,e+3,14,17,20,23,25):
                if depth<e+.7 or depth>25:continue
                mids=add(q,mul(n,depth+16))
                if math.dist(mids,oldcenter)>290:continue
                candidates.append((math.dist(mids,oldcenter),q,t,n,depth))
    best=None
    for _,q,t,n,depth in sorted(candidates,key=lambda v:v[0]):
        if best and math.dist(add(q,mul(n,depth+16)),oldcenter)>best[0]+60:break
        result=holder(q,t,n,depth,0)
        if not result:continue
        nl,lh,rid,entry,q2,throat=result
        lotcenter=center(nl)
        # Store next to either parking side or its rear, always facing the
        # real lot and preserving all intrinsic artwork dimensions.
        forms=[]
        for gap in (2.5,4.,6.):
            for s in (-1,1):
                for offset in (0,-8,8):forms.append((add(add(lotcenter,mul(t,s*(30+9+gap))),mul(n,offset)),mul(t,-s)))
            for offset in (0,-12,12,-21,21):forms.append((add(add(lotcenter,mul(n,16+9+gap)),mul(t,offset)),mul(n,-1)))
        for at,front in forms:
            if math.dist(at,oldcenter)>300:continue
            angle=math.degrees(math.atan2(front[1],front[0]))-90
            ns=dict(shop,x=round(at[0],3),y=round(at[1],3),rotation=round(angle%360,3))
            h=polygon(ns)
            if not clear(h) or not separated(h,lh,1.0) or not separated(h,throat,1.0):continue
            actual=poly_gap(h,lh)
            if actual>10:continue
            # Front is the actual alpha-fitted opaque side, not the padded
            # image canvas. A 1.06 m centerline keeps the painted cap clear.
            face=max(dot(z,front) for z in h);u=perp(front);along=(min(dot(z,u) for z in h)+max(dot(z,u) for z in h))*.5
            door=add(mul(front,face+1.06),mul(u,along))
            start=min((closest(door,a,b) for a,b in edges(lh)),key=lambda z:math.dist(z,door))
            route=[start,door]
            if not path_clear(route,h,lh):continue
            # Marker sits in the real parking driving aisle. Its old identity
            # remains and normal contract path approaches from the same local
            # public road network; no position unsupported by road grip.
            mpos=lotcenter
            if math.dist(mpos,q2)>55 or poly_point(h,mpos)<10:continue
            if any(poly_point(o,mpos)<10 for _,o in near(og,(mpos,))):continue
            score=math.dist(at,oldcenter)+.25*math.dist(mpos,oldcenter)+.05*actual
            if best is None or score<best[0]:best=(score,ns,nl,route,mpos,q2,rid)
    if best is None:raise ValueError("No nonpark commercial site fits the unchanged Market Pawn and 60x32 parking")
    _,ns,nl,route,mpos,q2,rid=best
    shop.update(ns);lot.update(nl);a,b=route;mid=mul(add(a,b),.5)
    walk.update(x=round(mid[0],3),y=round(mid[1],3),assetSize=[round(abs(a[0]-b[0])+1.8,3),round(abs(a[1]-b[1])+1.8,3)],sidewalkPoints=[[round(z[0]-mid[0],3),round(z[1]-mid[1],3)] for z in route])
    marker.update(x=round(mpos[0],3),y=round(mpos[1],3))
    # Move the prior asphalt forecourt to the exact new street/marker
    # approach, leaving the Residential green and its path polygons intact.
    direction=norm(sub(mpos,q2));side=perp(direction);length=math.dist(mpos,q2)
    outline=[add(q2,mul(side,5)),add(add(q2,mul(direction,min(15,length*.5))),mul(side,12)),add(add(mpos,mul(direction,8)),mul(side,12)),add(add(mpos,mul(direction,12)),mul(side,8)),add(add(mpos,mul(direction,12)),mul(side,-8)),add(add(mpos,mul(direction,8)),mul(side,-12)),add(add(q2,mul(direction,min(15,length*.5))),mul(side,-12)),add(q2,mul(side,-5))]
    approach["points"]=[{"x":round(z[0],3),"y":round(z[1],3)} for z in outline]
    if report:print("MARKET PAWN",center(shop),shop["rotation"],center(lot),lot["rotation"],route,center(marker),"road",rid,"road foot",q2,"actual facade gap",round(poly_gap(polygon(shop),polygon(lot)),3),flush=True)
    return doc
