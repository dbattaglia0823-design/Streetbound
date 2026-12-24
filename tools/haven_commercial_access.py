"""Functional shop frontage parking and genuine Blackline surface access."""
from collections import defaultdict
import math
from haven_uniform_buildings import polygon,center,cells,dimensions,is_building
from haven_parking_layout import polygon_rectangle,poly_segment,poly_point,separated,closest,edges,sub,add,mul,norm,perp,dot,ds,sd
from haven_shared_frontage import points
from build_custom_test_world import path_of

def gap(a,b):
    # Cardinal rectangles (all named landmarks and marked lot candidates)
    # have an exact fast AABB distance; preserve general convex fallback.
    def cardinal(q):return all(abs(s[0]-t[0])<.00001 or abs(s[1]-t[1])<.00001 for s,t in edges(q))
    if cardinal(a) and cardinal(b):
        dx=max(0.,min(x[0] for x in a)-max(x[0] for x in b),min(x[0] for x in b)-max(x[0] for x in a))
        dy=max(0.,min(x[1] for x in a)-max(x[1] for x in b),min(x[1] for x in b)-max(x[1] for x in a))
        return math.hypot(dx,dy)
    if not separated(a,b):return 0.
    return min(min(poly_segment(a,s,t) for s,t in edges(b)),min(poly_segment(b,s,t) for s,t in edges(a)))
def compose(doc,archive,report=False):
    props=doc["props"];by={p["id"]:p for p in props}
    # Exact canonical native fit audit found the Old Haven House4 side
    # was 0.889m from its old private lot, just under the established
    # 0.9m clearance. Shift only its tangent station and matching door
    # walk by 0.10m; dimensions, sidewalk setback and lot stay exact.
    for key in ("prop-hr-0168","prop-front-walk-prop-hr-0168"):
        by[key]["y"]=round(by[key]["y"]-.1,3)
    # The Blackline estate's scattered scenery boxes are not the working
    # harbor cargo storage or authored Bluewater drift course.
    removed={p["id"] for p in props if p["name"]=="Blackline container yard" and "shipping container" in p.get("assetPath","").lower()}
    assert len(removed)==46
    props[:]=[p for p in props if p["id"] not in removed]
    # A real through service connection addresses the screenshot cluster:
    # west Dispatch to East Depot via its previously inaccessible yards.
    # The middle cross street is at grade, above the independent deep tunnel.
    new_roads=[
        ("Blackline Workshop Access",[(2100,870),(2225,870),(2242,866),(2255,850),(2255,838),(2268,823),(2285,820),(2350,820)]),
        ("Blackline Surface Cross Street",[(2350,720),(2455,720),(2570,720)]),
        ("Marina Hotel Driveway",[(535,1250),(535,1301)]),
    ]
    occupied=[(p,polygon(p)) for p in props if p["type"] not in ("sidewalk","guardrail")]
    walks=[(s,t,p["sidewalkWidth"]*.56) for p in props if p["type"]=="sidewalk" for s,t in zip(points(p),points(p)[1:])]
    roads=archive["roads"];segments=[(z["road"],tuple(z["a"]),tuple(z["b"]),roads[z["road"]]["width"]*.575+roads[z["road"]].get("sidewalk_width_m",0))
        for z in archive["segments"] if not roads[z["road"]].get("elevation") or max(roads[z["road"]]["elevation"]["start_layer"],roads[z["road"]]["elevation"]["end_layer"])>=0]
    flat=[r for r in segments if not rods_elevated(roads[r[0]]) and roads[r[0]]["kind"] not in ("track","railway") and roads[r[0]]["surface"] in ("ASPHALT","CONCRETE")]
    displaced=set()
    for name,anchors in new_roads:
        idx=len(doc["roads"]);path=path_of(anchors)
        # The exact actual sampled road strips must avoid all buildings,
        # parking parcels and pedestrian paths, even through a curved turn.
        width=6.957 if name=="Marina Hotel Driveway" else 10.435;edge=width*.575+1.
        for s,t in zip(path,path[1:]):
            for p,h in occupied:
                if math.dist(center(p),s)>100 and math.dist(center(p),t)>100:continue
                if poly_segment(h,s,t)<edge+.5:
                    if p["type"] in ("streetlight","planter","bush","oak","pine"):displaced.add(p["id"]);continue
                    raise ValueError(f"{name} intersects {p['id']} at {s,t}")
            for a,b,w in walks:
                if sd(s,t,a,b)<edge+w:raise ValueError(f"{name} would cut an existing sidewalk")
        road={"id":f"road-{idx}","name":name,"points":[{"x":x,"y":y} for x,y in anchors],"roadClass":"service","width":width,"lanes":2,"surface":"asphalt","shoulder":0,"sidewalkWidth":1,"markings":False,"smooth":True,"junctionStyle":"rounded","drawOrder":2}
        doc["roads"].append(road)
        for s,t in zip(path,path[1:]):
            z=(idx,tuple(s),tuple(t),edge);segments.append(z);flat.append(z)
    # Re-site only decoration impacted by a real road mouth.
    for p,h in occupied:
        if p["id"] not in displaced:continue
        old=center(p);found=False
        for radius in range(6,31,2):
            for angle in range(0,360,30):
                at=add(old,(radius*math.cos(math.radians(angle)),radius*math.sin(math.radians(angle))))
                candidate=dict(p,x=round(at[0],3),y=round(at[1],3));poly=polygon(candidate)
                if any(poly_segment(poly,s,t)<e+.5 for _,s,t,e in segments if math.dist(at,s)<60 or math.dist(at,t)<60):continue
                if any(not separated(poly,polygon(q),.3) for q,_ in occupied if q["id"]!=p["id"] and math.dist(at,center(q))<60):continue
                if any(poly_segment(poly,s,t)<w+.3 for s,t,w in walks if math.dist(at,s)<60 or math.dist(at,t)<60):continue
                p.update(candidate);found=True;break
            if found:break
        if not found:raise ValueError("Could not relocate approach decoration "+p["id"])
    occupied=[(p,polygon(p)) for p,_ in occupied]
    # Existing paved forecourts can contain a functional interaction marker
    # but are not marked parking. Attach dedicated lots to the actual
    # structures, not solely to the sometimes-distant event marker.
    objgrid=defaultdict(list);rg=defaultdict(list);wg=defaultdict(list)
    def index(p,h):
        for c in cells(h,2):objgrid[c].append((p["id"],h))
    for p,h in occupied:index(p,h)
    for i,s,t,e in segments:
        for c in cells((s,t),e+2):rg[c].append((i,s,t,e))
    for s,t,w in walks:
        for c in cells((s,t),w+1):wg[c].append((s,t,w))
    def near(grid,h):return set(z for c in cells(h,2) for z in grid[c])
    liveprops={p["id"]:p for p in props}
    soft={"streetlight","oak","pine","bush","planter","garden"}
    def conflicts(h,margin=.9,ignore=()):
        return {k for k,o in near(objgrid,h) if k not in ignore and not separated(h,o,margin)}
    def hard_hits(h,margin=.9):
        return {k for k in conflicts(h,margin) if liveprops[k]["type"] not in soft}
    def relocate_decor(k):
        p=liveprops[k];old=center(p);oldh=polygon(p)
        for c in cells(oldh,2):objgrid[c]=[(k2,h) for k2,h in objgrid[c] if k2!=k]
        for radius in range(6,45,2):
            for angle in range(0,360,30):
                at=add(old,(radius*math.cos(math.radians(angle)),radius*math.sin(math.radians(angle))))
                candidate=dict(p,x=round(at[0],3),y=round(at[1],3));poly=polygon(candidate)
                if conflicts(poly,.5):continue
                if any(poly_segment(poly,s,t)<e+.5 for _,s,t,e in near(rg,poly)):continue
                if any(poly_segment(poly,s,t)<w+.3 for s,t,w in near(wg,poly)):continue
                p.update(candidate);index(p,poly);return True
        # A rare landscaping conflict is not permission to erase a prop.
        p.update(x=old[0],y=old[1]);index(p,oldh);return False
    def station_distance(p,site):
        return min((ds(p,s,t),i,closest(p,s,t)) for i,s,t,_ in flat if math.dist(p,s)<150 or math.dist(p,t)<150)
    lots=[p for p in props if p["type"]=="parking"]
    prior_lots=len(lots);added=[];served={};missed=[]
    for prior in lots:
        poly=polygon(prior)
        _,i,q=min((ds(center(prior),s,t),i,closest(center(prior),s,t)) for i,s,t,_ in flat if i<len(roads))
        _,entry,_=min((ds(q,s,t),closest(q,s,t),norm(sub(t,s))) for s,t in edges(poly))
        outward=norm(sub(q,entry));tangent=perp(outward);half=prior["entranceWidth"]*.5;inside=sub(entry,mul(outward,2))
        throat=(sub(inside,mul(tangent,half)),add(inside,mul(tangent,half)),add(q,mul(tangent,half)),sub(q,mul(tangent,half)))
        hold="prior-throat-"+prior["id"];liveprops[hold]={"type":"parking"};index({"id":hold},throat)
    # Functional businesses, garages, banks, roadside/rural service and
    # identifiable stand-alone landmark hotels/diner. The ordinary narrow
    # walking storefront streets retain their existing shared block lots.
    targets=[by[f"prop-hr-{i:04d}"] for i in [1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,20,21,22,23,24,25,26,27]]
    # Additional industrial block properties receive shared front parking
    # in the screenshot's block, at the new actual through-road frontage.
    for name in ("prop-hr-2756","prop-hr-2757","prop-hr-2758","prop-hr-2759"):
        targets.append(by[name])
    def nearby_lot(p):
        options=[(gap(polygon(p),polygon(q)),q["id"],q) for q in lots if "driveway parking" not in q["name"]]
        return min(options,key=lambda z:(z[0],z[1]))
    def candidate(p,at,size,angle,source_road):
        h=polygon_rectangle(at,size,angle)
        if min(z[0] for z in h)<5 or max(z[0] for z in h)>doc["world"]["width"]-5 or min(z[1] for z in h)<5 or max(z[1] for z in h)>doc["world"]["height"]-5:return None
        distance=gap(polygon(p),h)
        if not 1.0<=distance<=15:return None
        if hard_hits(h,.9):return None
        moves=conflicts(h,.9)
        for i,a,b,e in near(rg,h):
            if poly_segment(h,a,b)<e+.6:return None
        for a,b,w in near(wg,h):
            if poly_segment(h,a,b)<w+.15:return None
        try:_,idx,q=station_distance(at,p)
        except ValueError:return None
        if idx!=source_road:return None
        g,entry,side=min((ds(q,a,b),closest(q,a,b),norm(sub(b,a))) for a,b in edges(h))
        if not 1<=g<=25 or dot(norm(sub(q,entry)),perp(side)) not in (-1.,1.) and abs(dot(norm(sub(q,entry)),perp(side)))<.98:return None
        outward=norm(sub(q,entry));tangent=perp(outward);half=4.;inside=sub(entry,mul(outward,2))
        throat=(sub(inside,mul(tangent,half)),add(inside,mul(tangent,half)),add(q,mul(tangent,half)),sub(q,mul(tangent,half)))
        if hard_hits(throat,.9):return None
        moves|=conflicts(throat,.9)
        # Do not place a driveway immediately at a network junction.
        for j in archive["junctions"]:
            if int(j.get("road_layer",0))==0 and math.dist(j["p"],q)<13:return None
        for r in new_roads:
            if math.dist(q,r[1][0])<13 or (r[0]!="Marina Hotel Driveway" and math.dist(q,r[1][-1])<13):return None
        return distance,g,h,entry,q,moves
    for p in targets:
        old=nearby_lot(p)
        if old[0]<=12:
            served[p["id"]]=(old[1],round(old[0],2),"shared")
            if report:print("SHARED",p["id"],served[p["id"]],flush=True)
            continue
        at=center(p);options=[]
        # Author rects perpendicular to the closest physical street at
        # sampled stations. Only genuine access throat <=26m survives.
        stations={}
        for i,s,t,e in flat:
            nearpoint=closest(at,s,t)
            dist=math.dist(at,nearpoint)
            if dist>95:continue
            tangent=norm(sub(t,s))
            if min(abs(tangent[0]),abs(tangent[1]))>.04:continue
            # Deduplicate the many contiguous 3m samples of a straight
            # face before trying parking rectangles.
            key=(i,abs(tangent[0])>.9,round(nearpoint[1] if abs(tangent[0])>.9 else nearpoint[0],1))
            if key not in stations or dist<stations[key][0]:stations[key]=(dist,i,s,t,e,nearpoint,tangent)
        for _,i,s,t,e,nearpoint,tangent in stations.values():
            # Only cardinal street stretches are suitable for rectangular
            # marked stalls in this authored city.
            if min(abs(tangent[0]),abs(tangent[1]))>.04:continue
            tangent=(math.copysign(1,tangent[0]),0) if abs(tangent[0])>.9 else (0,math.copysign(1,tangent[1]))
            n=perp(tangent)
            if dot(sub(at,nearpoint),n)<0:n=mul(n,-1)
            # Exact projected position, wider side/rear lots only when safe.
            for shift in (0,4,-4,8,-8,12,-12,16,-16,20,-20,24,-24):
                q=add(nearpoint,mul(tangent,shift))
                if ds(q,s,t)>1 and min(math.dist(q,k) for k in (s,t))>25:continue
                for length,depth in ((38,24),(32,24),(28,20),(24,20),(44,24),(44,28),(50,28),(60,24),(30,18),(24,18),(20,18),(24,16),(20,16),(36,32),(44,32),(50,36),(60,32)):
                    for approach in (e+1, e+4, 17,20,23,25):
                        if approach<e+.8 or approach>25:continue
                        position=add(q,mul(n,approach+depth*.5))
                        angle=math.degrees(math.atan2(tangent[1],tangent[0]))
                        score=math.dist(position,at)+.12*abs(shift)-.015*length*depth
                        options.append((score,i,position,(length,depth),angle))
        accepted=None
        # Bound repeated samples from adjacent short path segments.
        seen=set()
        for _,i,at,size,angle in sorted(options,key=lambda z:z[0]):
            key=(i,round(at[0],2),round(at[1],2),size,round(angle,2))
            if key in seen:continue
            seen.add(key)
            valid=candidate(p,at,size,angle,i)
            if valid:
                accepted=(i,at,size,angle,valid);break
        if accepted is None:
            missed.append((p["id"],p["name"],round(old[0],1)))
            if report:print("MISSED",missed[-1],flush=True)
            continue
        i,at,size,angle,(distance,g,h,entry,q,moves)=accepted
        lot={"id":"prop-shop-parking-"+p["id"].removeprefix("prop-hr-"),"name":p["name"]+" adjacent customer / staff parking","type":"parking","x":round(at[0],3),"y":round(at[1],3),"rotation":round(angle,3),"scale":1,"assetSize":list(size),"parkingOutline":[[-.5,-.5],[.5,-.5],[.5,.5],[-.5,.5]],"stallWidth":3.2,"stallDirection":"horizontal","entranceWidth":8,"occupancy":0}
        props.append(lot);lots.append(lot);liveprops[lot["id"]]=lot;index(lot,h)
        # Relocate affected decoration outside the new parking parcel AND
        # its real pavement throat, preserving every source identity.
        outward=norm(sub(q,entry));tangent=perp(outward);inside=sub(entry,mul(outward,2));half=4.
        throat=(sub(inside,mul(tangent,half)),add(inside,mul(tangent,half)),add(q,mul(tangent,half)),sub(q,mul(tangent,half)))
        hold="temporary-throat-"+lot["id"]
        liveprops[hold]={"type":"parking"}
        index({"id":hold},throat)
        for k in sorted(moves):
            if not relocate_decor(k):raise ValueError("Cannot relocate parking decoration "+k)
        # Keep driveway reserve in index for future site candidates.
        added.append(lot);served[p["id"]]=(lot["id"],round(distance,2),f"road-{i}")
        if report:print("LOT",p["id"],served[p["id"]],center(lot),size,flush=True)
    # Direct pedestrian links visibly place each commercial facade on its
    # own/shared parking precinct. Existing storefront and house paths
    # remain byte-identical. No path crosses a vehicle lane or a solid.
    linked=[]
    for p in targets:
        if p["id"] not in served:continue
        lot=liveprops[served[p["id"]][0]]
        h=polygon(p);lh=polygon(lot);u,v=(1.,0.),(0.,1.)
        theta=math.radians(p.get("rotation",0));u=(math.cos(theta),math.sin(theta));v=perp(u)
        xlo,xhi=min(dot(z,u) for z in h),max(dot(z,u) for z in h)
        ylo,yhi=min(dot(z,v) for z in h),max(dot(z,v) for z in h)
        midx=(xlo+xhi)*.5
        door=add(mul(u,midx),mul(v,yhi+1.06))
        front_left=add(mul(u,xlo-1.2),mul(v,yhi+1.2));front_right=add(mul(u,xhi+1.2),mul(v,yhi+1.2))
        rear_left=add(mul(u,xlo-1.2),mul(v,ylo-1.2));rear_right=add(mul(u,xhi+1.2),mul(v,ylo-1.2))
        def entry_choices(z):
            candidates=[]
            for a,b in edges(lh):
                p0=closest(z,a,b);axis=norm(sub(b,a))
                candidates.extend(closest(add(p0,mul(axis,step)),a,b) for step in (0,.75,-.75,1.5,-1.5))
            return sorted(set(candidates),key=lambda q:(math.dist(z,q),q))
        paths=[]
        for middle in ([],[front_left],[front_right],[rear_left,front_left],[rear_right,front_right]):
            first=middle[0] if middle else door
            for entry in entry_choices(first):
                route=[entry]+middle+[door]
                if sum(math.dist(a,b) for a,b in zip(route,route[1:]))>45:continue
                if path_clear(route,p,h,lot,near,objgrid,rg):paths.append(route);break
        # If the front door is on the far side of a functional garage or
        # warehouse, provide a clear actual sidewall arrival rather than
        # fabricate a pedestrian route through the artwork.
        if not paths:
            for a,b in edges(h):
                z=closest(center(lot),a,b);direction=norm(perp(sub(b,a)))
                if dot(direction,sub(z,center(p)))<0:direction=mul(direction,-1)
                z=add(z,mul(direction,1.06))
                for entry in entry_choices(z):
                    route=[entry,z]
                    if math.dist(*route)<=16 and path_clear(route,p,h,lot,near,objgrid,rg):paths.append(route);break
        if not paths:continue
        path=min(paths,key=lambda route:sum(math.dist(a,b) for a,b in zip(route,route[1:])))
        # The links use the existing non-solid sidewalk shape and visible
        # 1.8m walkway, no new collision/road class/terrain parser.
        cx=sum(z[0] for z in path)/len(path);cy=sum(z[1] for z in path)/len(path)
        props.append({"id":"prop-shop-walk-"+p["id"].removeprefix("prop-hr-"),"name":p["name"]+" parking pedestrian link","type":"sidewalk","x":round(cx,3),"y":round(cy,3),"rotation":0,"scale":1,"assetSize":[round(max(z[0] for z in path)-min(z[0] for z in path)+1.8,3),round(max(z[1] for z in path)-min(z[1] for z in path)+1.8,3)],"sidewalkWidth":1.8,"sidewalkPoints":[[round(z[0]-cx,3),round(z[1]-cy,3)] for z in path]})
        linked.append(p["id"])
    if report:
        print("PEDESTRIAN",len(linked),"/",len(served),"not linked",sorted(set(served)-set(linked)),flush=True)
        print("COMMERCE",len(targets),len(added),"new parking",len(served),"served",len(removed),"removed containers",len(lots),"lots",flush=True)
        for p in targets:print("SITE",p["id"],p["name"],served.get(p["id"],"UNSERVED"),flush=True)
        print("MISSED",missed,flush=True)
    return doc

def rods_elevated(r):return bool(r.get("elevation"))


def path_clear(route,p,h,lot,near,objgrid,rg):
    for i,(s,t) in enumerate(zip(route,route[1:])):
        if math.dist(s,t)<.505:return False
        if poly_segment(h,s,t)<1.03:return False
        for k,o in near(objgrid,(s,t)):
            if k in (p["id"],lot["id"]):continue
            if k.startswith("prior-throat-") or k.startswith("temporary-throat-"):
                # Do not direct pedestrians through a driveway mouth.
                if poly_segment(o,s,t)<.8:return False
            elif poly_segment(o,s,t)<1.03:return False
        for rid,a,b,e in near(rg,(s,t)):
            # Existing road-edge sidewalks can be joined, but a pedestrian
            # connector must never cross the central driving ribbon.
            if sd(s,t,a,b)<max(2.,e-1.):return False
    return True
