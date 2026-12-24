"""Deterministic side/rear parking parcels and short service entrances for Haven.

The source map uses the existing native parking-outline asset. The native
runtime supplies the same asphalt throat and curb cut from the lot to its
nearest flat-ground road. We conservatively fit the ENTIRE mouth, parcel and
any added service spur against original art bounds, roads and reserved access.
No editor-specific or gameplay-only fake roads.
"""
from __future__ import annotations
from collections import defaultdict
import math


def dot(a,b):return a[0]*b[0]+a[1]*b[1]
def sub(a,b):return a[0]-b[0],a[1]-b[1]
def add(a,b):return a[0]+b[0],a[1]+b[1]
def mul(a,s):return a[0]*s,a[1]*s
def norm(a):
    d=math.hypot(*a)
    return (a[0]/d,a[1]/d) if d>1e-9 else (0.,0.)
def perp(a):return -a[1],a[0]
def closest(p,a,b):
    d=sub(b,a)
    return add(a,mul(d,max(0.,min(1.,dot(sub(p,a),d)/max(dot(d,d),1e-9)))))
def ds(p,a,b):return math.dist(p,closest(p,a,b))
def cross(a,b):return a[0]*b[1]-a[1]*b[0]
def edges(poly):return zip(poly,poly[1:]+poly[:1])
def polygon_rectangle(p,size,angle=0):
    r=math.radians(angle);u=(math.cos(r),math.sin(r));v=perp(u)
    return tuple(add(p,add(mul(u,x*size[0]*.5),mul(v,y*size[1]*.5))) for x,y in ((-1,-1),(1,-1),(1,1),(-1,1)))
def separated(a,b,margin=0.):
    """SAT for convex rectangles and driveway quads; true if a safe gap exists."""
    for shape in (a,b):
        for s,t in edges(shape):
            axis=norm(perp(sub(t,s)))
            aa=[dot(p,axis) for p in a];bb=[dot(p,axis) for p in b]
            if max(min(aa)-max(bb),min(bb)-max(aa))>=margin:return True
    return False
def point_in(p,poly):
    return all(cross(sub(t,s),sub(p,s))>=-1e-8 for s,t in edges(poly)) or all(cross(sub(t,s),sub(p,s))<=1e-8 for s,t in edges(poly))
def sd(a,b,c,d):
    if (cross(sub(b,a),sub(c,a))*cross(sub(b,a),sub(d,a))<=0
        and cross(sub(d,c),sub(a,c))*cross(sub(d,c),sub(b,c))<=0
        and max(min(a[0],b[0]),min(c[0],d[0]))<=min(max(a[0],b[0]),max(c[0],d[0]))+1e-8
        and max(min(a[1],b[1]),min(c[1],d[1]))<=min(max(a[1],b[1]),max(c[1],d[1]))+1e-8):return 0.
    return min(ds(a,c,d),ds(b,c,d),ds(c,a,b),ds(d,a,b))
def poly_segment(poly,a,b):
    return 0. if point_in(a,poly) or point_in(b,poly) else min(sd(a,b,c,d) for c,d in edges(poly))
def poly_point(poly,p):
    return 0. if point_in(p,poly) else min(ds(p,a,b) for a,b in edges(poly))


def plan(a, styles):
    props=a.doc["props"]
    vegetation={"oak","pine","bush","planter","garden"}
    existing=[p for p in props if p["type"]=="parking"]
    omitted=set()
    road_segments=[]
    road_grid=defaultdict(list)
    object_grid=defaultdict(list)
    lot_reservations=[]
    new_road_count=0
    through_road_ids=set()
    def xy(p):return {"x":round(p[0],3),"y":round(p[1],3)}
    def center(p):return p["x"],p["y"]
    def dims(p):
        size=p.get("assetSize",styles[p["type"]][1])
        return (size[0]*p.get("scale",1)*p.get("scaleX",1),size[1]*p.get("scale",1)*p.get("scaleY",1))
    def obj_poly(p):return polygon_rectangle(center(p),dims(p),p.get("rotation",0))
    def cells_for(poly,margin=0):
        x0,y0=min(x[0] for x in poly),min(x[1] for x in poly)
        x1,y1=max(x[0] for x in poly),max(x[1] for x in poly)
        for x in range(math.floor((x0-margin)/64),math.floor((x1+margin)/64)+1):
            for y in range(math.floor((y0-margin)/64),math.floor((y1+margin)/64)+1):yield x,y
    def add_prop(p):
        if p["type"]=="sidewalk":return
        poly=obj_poly(p)
        for cell in cells_for(poly,2):object_grid[cell].append((p,poly))
    for p in props:
        if p["type"]!="parking":add_prop(p)
    walk_segments=[]
    for p in props:
        if p["type"]=="sidewalk":
            pts=[add(center(p),q) for q in p["sidewalkPoints"]]
            walk_segments.extend((s,t,p["sidewalkWidth"]*.5+.5) for s,t in zip(pts,pts[1:]))
    # Preserve all interaction areas, race checkpoints/grid and access lanes.
    spaces=list(a.clear_spaces)
    for race in a.doc["races"]:
        if race["points"][0].get("road_layer",0)!=0:continue
        for p in race["points"]+[race["player_start"]]+race["enemy_starts"]:
            spaces.append((center(p),5.0))
    def add_road(i,path,r):
        e=r.get("elevation",{})
        if e and max(e["start_layer"],e["end_layer"])<0:return
        half=r["width"]*.575
        flat=not e or e["start_layer"]==e["end_layer"]==0
        link=flat and r["roadClass"] not in ("railway","track") and r["surface"] in ("asphalt","concrete")
        for s,t in zip(path,path[1:]):
            if math.dist(s,t)<1e-4:continue
            s,t=tuple(s),tuple(t)
            seg=(i,s,t,half+r["sidewalkWidth"],link)
            road_segments.append(seg)
            for cell in cells_for((s,t),half+r["sidewalkWidth"]+3):road_grid[cell].append(seg)
    for i,path in enumerate(a.paths.values()):add_road(i,path,a.doc["roads"][i])
    def obstacles(poly,ignore=None):
        hits={}
        for c in cells_for(poly,1.5):
            for p,shape in object_grid[c]:
                if p["id"]==ignore or p["id"] in omitted:continue
                if not separated(poly,shape,1.0):hits[p["id"]]=p
        if any(p["type"] not in vegetation for p in hits.values()):return None
        return set(hits)
    def reserved(poly,margin=1):
        x0,y0=min(p[0] for p in poly),min(p[1] for p in poly)
        x1,y1=max(p[0] for p in poly),max(p[1] for p in poly)
        def near_point(c,r):return x0-r<=c[0]<=x1+r and y0-r<=c[1]<=y1+r
        def near_line(s,t,w):
            return max(s[0],t[0])+w>=x0 and min(s[0],t[0])-w<=x1 and max(s[1],t[1])+w>=y0 and min(s[1],t[1])-w<=y1
        if any(poly_point(poly,c)<r+margin for c,r in spaces if near_point(c,r+margin)):return True
        if any(poly_segment(poly,s,t)<w+margin for s,t,w in a.access_lanes if near_line(s,t,w+margin)):return True
        if any(poly_segment(poly,s,t)<w+margin for s,t,w in walk_segments if near_line(s,t,w+margin)):return True
        if any(not separated(poly,q,margin) for q in lot_reservations):return True
        return False
    def road_conflict(poly,exempt=()):
        keys=set()
        for c in cells_for(poly,2):
            for i,s,t,half,_ in road_grid[c]:
                if i in exempt or (i,s,t) in keys:continue
                keys.add((i,s,t))
                if poly_segment(poly,s,t)<half+1.:return True
        return False
    def nearest(p):
        # Runtime chooses nearest *flat* eligible road.
        best=None
        for i,s,t,h,valid in road_segments:
            if not valid:continue
            q=closest(p,s,t);gap=math.dist(p,q)
            if best is None or gap<best[0]:best=(gap,i,q,s,t,h)
        return best
    def mouth(poly,p,road,width):
        gap,i,q,s,t,h=road
        # Match native ParkingAccess.access_for nearest side exactly.
        best=None
        for u,v in edges(poly):
            at=closest(q,u,v);d=math.dist(q,at)
            if best is None or d<best[0]:best=(d,at,norm(sub(at,p)))
        d,entry,_=best
        # Reject diagonal/corner-only approaches: clean perpendicular
        # curb opening and aisle entry are intentional, not incidental.
        edge=next((norm(sub(v,u)) for u,v in edges(poly) if ds(entry,u,v)<1e-5),None)
        if edge is None:return None
        outward=perp(edge)
        if dot(outward,sub(entry,p))<0:outward=mul(outward,-1)
        if dot(norm(sub(q,entry)),outward)<.98 or d>25.8 or d<h+1.0:return None
        tangent=perp(outward);inside=sub(entry,mul(outward,2.))
        throat=(sub(inside,mul(tangent,width*.5)),add(inside,mul(tangent,width*.5)),
                add(q,mul(tangent,width*.5)),sub(q,mul(tangent,width*.5)))
        return throat,entry,q,i
    def install(row,p,size,angle,kind,ignore=None):
        poly=polygon_rectangle(p,size,angle)
        if reserved(poly) or road_conflict(poly):return False
        h=obstacles(poly,ignore)
        if h is None:return False
        road=nearest(p)
        access=mouth(poly,p,road,float(row.get("entranceWidth",8)))
        if access is None:return False
        throat,entry,q,i=access
        if reserved(throat) or road_conflict(throat,(i,)):return False
        # Curb openings never sit within 12m of another road intersection.
        if any(j!=i and ds(q,s,t)<13 for j,s,t,_,_ in road_segments):return False
        hh=obstacles(throat,ignore)
        if hh is None:return False
        # Align the aisle with its driveway rather than placing a row of
        # parked cars across the entrance. Match ParkingAccess.stall_layout.
        heading=math.radians(angle)
        side_local_x=dot(sub(q,entry),(math.cos(heading),math.sin(heading)))
        side_local_y=dot(sub(q,entry),(-math.sin(heading),math.cos(heading)))
        direction="horizontal" if abs(side_local_y)>abs(side_local_x) else "vertical"
        breadth=size[0] if direction=="horizontal" else size[1]
        length=size[1] if direction=="horizontal" else size[0]
        margin=6 if length>=18.4 else 1
        if breadth<13.5 or math.floor((length-2*margin)/3.2)<2:return False
        omitted.update(h|hh)
        row.update(**xy(p),assetSize=list(size),rotation=angle,scale=1,
                   parkingOutline=[[-.5,-.5],[.5,-.5],[.5,.5],[-.5,.5]],
                   stallDirection=direction,stallWidth=3.2,entranceWidth=row.get("entranceWidth",8),occupancy=0)
        lot_reservations.extend((poly,throat));a.access_lanes.append((entry,q,float(row["entranceWidth"])*.5+1));add_prop(row)
        return True
    # Existing parking identities are not obstacles until fitted; preserve
    # their old positions if actual access can be authored safely.
    def spur(row):
        nonlocal new_road_count
        p=center(row);size=dims(row);angle=row.get("rotation",0)
        poly=polygon_rectangle(p,size,angle)
        if reserved(poly) or road_conflict(poly):return False
        # Keep lot untouched. Test four centered entry rays, each ending
        # outside the outline and connected orthogonally to real pavement.
        for u,v in edges(poly):
            entry=mul(add(u,v),.5);out=norm(sub(entry,p));tip=add(entry,mul(out,5.5))
            candidates=[]
            for i,s,t,half,valid in road_segments:
                if not valid or i>=61:continue
                q=closest(tip,s,t);d=math.dist(q,tip)
                if d<6 or d>72 or dot(norm(sub(q,tip)),out)<.92:continue
                if abs(dot(norm(sub(t,s)),out))>.2:continue
                if any(j!=i and ds(q,m,n)<16 for j,m,n,_,_ in road_segments):continue
                candidates.append((d,i,q))
            for _,i,q in sorted(candidates):
                # Road ribbon & future lot throat: use a generous
                # 5m clearance radius and exact rectangle/SAT.
                tangent=perp(norm(sub(q,tip)));w=5.0
                shape=(sub(q,mul(tangent,w)),add(q,mul(tangent,w)),
                       add(entry,mul(tangent,w)),sub(entry,mul(tangent,w)))
                if reserved(shape) or road_conflict(shape,(i,)):continue
                hits=obstacles(shape,row["id"])
                if hits is None:continue
                # Check existing lot itself against every structure.
                lot_hits=obstacles(poly,row["id"])
                if lot_hits is None:continue
                key=f"parking-lane-{new_road_count+1}"
                a.road(key,row["name"]+" access lane",[q,tip],kind="service",width=6.957,lanes=2,walk=0)
                r=a.doc["roads"][-1];r.update(markings=False,shoulder=0,trafficEnabled=False,smooth=False)
                add_road(len(a.doc["roads"])-1,a.paths[key],r)
                new_road_count+=1
                omitted.update(hits|lot_hits)
                # Exact auto entrance after stub is nearest and perpendicular.
                if not install(row,p,size,angle,"legacy",row["id"]):
                    raise AssertionError("Validated service spur could not connect "+row["id"])
                return True
        return False
    def candidate_places(bounds,sizes,near_point=None):
        x0,y0,x1,y1=bounds
        result=[]
        # Grid samples along existing actual straight road segment stations.
        # Offset center by half lot depth plus 6–12m of frontage.
        for i,s,t,h,valid in road_segments:
            if not valid:continue
            if i>=61 and i not in through_road_ids:continue
            length=math.dist(s,t);direction=norm(sub(t,s))
            # Exact axis alignment keeps parking fields perpendicular to streets.
            if min(abs(direction[0]),abs(direction[1]))>.015:continue
            for q in (s,):
                if not x0-45<=q[0]<=x1+45 or not y0-45<=q[1]<=y1+45:continue
                # Stable 7 metre spacing independent of sampled segment step.
                station=q[0] if abs(direction[0])>.9 else q[1]
                if abs(station-round(station/7)*7)>1.7:continue
                for side in (-1,1):
                    outward=mul(perp(direction),side)
                    for size in sizes:
                        # Size (along road, depth); rotate for vertical street.
                        angle=0 if abs(direction[0])>.9 else 90
                        for extra in (1.,3.,6.,9.):
                            offset=h+size[1]*.5+extra
                            p=add(q,mul(outward,offset))
                            poly=polygon_rectangle(p,size,angle)
                            if any(not (x0<=v[0]<=x1 and y0<=v[1]<=y1) for v in poly):continue
                            target=near_point or ((x0+x1)*.5,(y0+y1)*.5)
                            # Prefer big shared side lots; close access and
                            # local proximity before sacrificing useful area.
                            cost=math.dist(p,target)+extra*2.-size[0]*.12
                            result.append((cost,p,size,angle))
        return sorted(set(result))
    # Fit all legacy parking, preserving identity in same district when
    # a fully clear through-block access lane cannot reach its old position.
    legacy_bounds=[(660,950,820,1100),(820,1100,980,1250),(630,1260,810,1450),
                   (980,1260,1140,1450),(1480,440,1810,563),(1740,1016,1940,1140),
                   (2365,470,2550,690),(2585,470,2768,690)]
    for row,bounds in zip(existing,legacy_bounds):
        p=center(row);size=dims(row);angle=row.get("rotation",0)
        if install(row,p,size,angle,"legacy",row["id"]):continue
        if spur(row):continue
        # Relocate within the same commercial/industrial/spectator parcel.
        choices=candidate_places(bounds,[size,(24,18),(21,18)],p)
        if not any(install(row,pos,sz,rot,"legacy",row["id"]) for _,pos,sz,rot in choices):
            raise ValueError("No safe connected placement for "+row["name"]+" "+str(p))
    # Add one or two genuinely through block alleys only where the full
    # 8m paved strip can occupy an existing gap between building parcels.
    # They connect two distinct public streets, unlike parking spurs.
    through_count=0
    for x,y in ((500,650),(660,650),(820,800),(980,800),(660,1100),(820,950),(340,800)):
        if through_count>=2:break
        found=False
        for axis in (0,1):
            if found:break
            for offset in (48,80,112,60,100,37,123,70,90):
                u=(x+offset,y) if axis==0 else (x,y+offset)
                v=(x+offset,y+150) if axis==0 else (x+160,y+offset)
                ru=nearest(u);rv=nearest(v)
                if ru[0]>.08 or rv[0]>.08 or ru[1]==rv[1] or ru[1]>=61 or rv[1]>=61:continue
                if any(j not in (ru[1],rv[1]) and min(ds(u,s,t),ds(v,s,t))<16 for j,s,t,_,_ in road_segments):continue
                tangent=perp(norm(sub(v,u)));w=5.2
                shape=(sub(u,mul(tangent,w)),add(u,mul(tangent,w)),add(v,mul(tangent,w)),sub(v,mul(tangent,w)))
                if reserved(shape) or road_conflict(shape,(ru[1],rv[1])):continue
                hits=obstacles(shape)
                if hits is None:continue
                key=f"city-service-alley-{through_count+1}"
                a.road(key,["Market Cross Alley","Exchange Service Alley"][through_count],[u,v],kind="alley",width=6.957,lanes=2,walk=0)
                r=a.doc["roads"][-1];r.update(markings=False,shoulder=0,trafficEnabled=False,smooth=False)
                new_id=len(a.doc["roads"])-1
                add_road(new_id,a.paths[key],r)
                through_road_ids.add(new_id)
                omitted.update(hits);through_count+=1;found=True
                break
    # Side/rear shared parking associated with existing urban blocks.
    # Keep designated parks, houses and all service/event marker forecourts.
    parks={(660,800),(820,650),(340,950),(980,950)}
    serial=0
    def add_lot(bounds,label,sizes,near_point=None):
        nonlocal serial
        row={"id":f"prop-access-parking-{serial+1:03d}","name":label,"type":"parking",
             "rotation":0,"scale":1,"entranceWidth":8}
        for _,pos,sz,rot in candidate_places(bounds,sizes,near_point):
            if install(row,pos,sz,rot,label):
                props.append(row);serial+=1;return True
        return False
    for x in range(340,1140,160):
        for y in range(650,1250,150):
            if (x,y) in parks or ((x<660 or x>=980) and y>=950):continue
            add_lot((x+2,y+2,x+158,y+148),"Shared city block parking",[(28,20),(24,18),(18,18)])
    # Mixed-use arrival avenue, neighborhood side lots, workplace loading.
    for bounds,label in [
        ((610,430,660,600),"Civic arrival visitor parking"),((660,430,730,600),"Civic arrival visitor parking"),
        ((1080,430,1140,605),"Eastgate visitor parking"),((1140,430,1210,605),"Eastgate visitor parking"),
        ((1140,650,1355,800),"Bayview shared neighborhood parking"),((1140,800,1355,950),"Bayview shared neighborhood parking"),
        ((1140,950,1355,1100),"Bayview shared neighborhood parking"),((1140,1100,1310,1250),"Harbor Hill neighborhood parking"),
        ((1140,1250,1310,1400),"Harbor Hill neighborhood parking"),
        ((450,1270,650,1450),"Freight staff and loading parking"),((820,1270,980,1450),"Freight staff and loading parking"),
        ((1120,1460,1450,1580),"Port loading parking"),((2110,480,2325,690),"Blackline workshop parking"),
        ((2120,940,2325,1120),"Blackline workshop parking"),((2370,940,2545,1120),"Blackline workshop parking"),
        ((2590,940,2765,1120),"Blackline workshop parking")]:
        add_lot(bounds,label,[(24,18),(21,18),(17,16)])
    # Private driveway parking pads beside homes, not across their front
    # pedestrian walks. Shared side lots above serve tighter parcels.
    houses=[p for p in props if p["type"]=="house" and p["name"].startswith(("Old Haven","Bayview","Harbor Hill","West Shore"))]
    for home in houses:
        p=center(home)
        if serial>=65:break
        add_lot((p[0]-27,p[1]-27,p[0]+27,p[1]+27),home["name"]+" driveway parking",[(14,11),(15,12)],p)
    a.doc["props"]=[p for p in props if p["id"] not in omitted]
