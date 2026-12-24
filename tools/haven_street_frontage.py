"""Move existing urban buildings to coherent, sidewalk-facing frontages."""
from collections import defaultdict
import math
from haven_parking_layout import polygon_rectangle,poly_segment,poly_point,separated,closest,edges,sub,add,mul,norm,perp,dot,ds

def eligible(p):
    return ((p["type"]=="building" and p["name"].startswith(("Market District ","Market infill ","Market courtyard ","Neighborhood mixed-use ","Eastgate ")))
            or (p["type"]=="house" and p["name"].startswith(("Old Haven","Bayview","Harbor Hill","West Shore"))))

def plan(a,styles):
    props=a.doc["props"]
    targets=[p for p in props if eligible(p)]
    ids={p["id"] for p in targets}
    oldwalks={p["id"]:p for p in props if p["type"]=="sidewalk"}
    walk_ids={prefix+p["id"] for p in targets for prefix in ("prop-city-walk-","prop-front-walk-")}
    others=[p for p in props if p["id"] not in ids|walk_ids]
    def center(p):return p["x"],p["y"]
    def dims(p):
        w,h=p.get("assetSize",styles[p["type"]][1]);return w*p.get("scale",1)*p.get("scaleX",1),h*p.get("scale",1)*p.get("scaleY",1)
    def shape(p):return polygon_rectangle(center(p),dims(p),p.get("rotation",0))
    def cells(poly,m=0):
        x0=min(q[0] for q in poly);x1=max(q[0] for q in poly);y0=min(q[1] for q in poly);y1=max(q[1] for q in poly)
        for x in range(math.floor((x0-m)/64),math.floor((x1+m)/64)+1):
            for y in range(math.floor((y0-m)/64),math.floor((y1+m)/64)+1):yield x,y
    rg=defaultdict(list);og=defaultdict(list);stations=[];removed=set();kept=[];walks=[]
    def obj(p):
        q=shape(p)
        for c in cells(q,1):og[c].append((p,q))
    for p in others:
        if p["type"]=="sidewalk":
            pts=[add(center(p),q) for q in p["sidewalkPoints"]]
            walks.extend((s,t,p["sidewalkWidth"]*.5+.8) for s,t in zip(pts,pts[1:]))
        else:obj(p)
    for idx,path in enumerate(a.paths.values()):
        r=a.doc["roads"][idx];e=r.get("elevation",{})
        if e and max(e["start_layer"],e["end_layer"])<0:continue
        half=r["width"]*.575;side=r["sidewalkWidth"];edge=half+side
        distance=0.;next_station=0.
        for s,t in zip(path,path[1:]):
            s,t=tuple(s),tuple(t);length=math.dist(s,t)
            if length<.001:continue
            rec=(idx,s,t,edge)
            for c in cells((s,t),edge+2):rg[c].append(rec)
            if side>0 and not e and r["surface"]=="asphalt" and r["roadClass"] in ("city","country"):
                while next_station<=distance+length:
                    if next_station>=distance:
                        q=add(s,mul(norm(sub(t,s)),next_station-distance))
                        if (100<=q[0]<=1450 and 410<=q[1]<=1500):stations.append((q,norm(sub(t,s)),idx,edge,half,side))
                    next_station+=3.0
            distance+=length
    # Avoid park parcels and preserve waterfront/industrial identities.
    parks=[(660,800),(820,650),(340,950),(980,950)]
    fixed=list(a.clear_spaces)
    for race in a.doc["races"]:
        if race["points"][0].get("road_layer",0)==0:
            fixed.extend((center(p),5) for p in race["points"]+[race["player_start"]]+race["enemy_starts"])
    soft={"pine","oak","bush","garden","planter","streetlight"}
    def nearby(poly):
        return {p["id"]:(p,q) for c in cells(poly,2) for p,q in og[c] if p["id"] not in removed}.values()
    def candidate(p,st,sign,gap):
        q,t,idx,edge,half,side=st;n=mul(perp(t),sign);w,h=dims(p)
        pos=add(q,mul(n,edge+h/2+gap));angle=(math.degrees(math.atan2(-n[1],-n[0]))-90)%360
        poly=polygon_rectangle(pos,(w,h),angle)
        # The full actual art rectangle must be outside every widened road
        # and sidewalk, not just the selected frontage.
        for c in cells(poly,1):
            for rid,s,v,e in rg[c]:
                if poly_segment(poly,s,v)<e+.4:return None
        if any(x<pos[0]<x+160 and y<pos[1]<y+150 for x,y in parks):return None
        if any(poly_point(poly,z)<r+1 for z,r in fixed):return None
        if any(poly_segment(poly,s,v)<r+1 for s,v,r in a.access_lanes):return None
        if any(poly_segment(poly,s,v)<r+.4 for s,v,r in walks):return None
        start=add(q,mul(n,max(a.doc["roads"][idx]["width"]*.5+side*.5,min(a.doc["roads"][idx]["width"]*.5+side+.2,half-.2))))
        alpha={"House":.964,"House2":.940,"House3":.959,"House4":.958,"House5":.897,"House11":.855,"House15":.982,"CityHouse1":.994,"CityHouse2":.980}
        art=p.get("assetPath","").split("/")[-1].removesuffix(".png")
        door=sub(pos,mul(n,h*(alpha.get(art,1.)-.5)))
        walkshape=(add(start,mul(t,.9)),sub(start,mul(t,.9)),sub(door,mul(t,.9)),add(door,mul(t,.9)))
        hits=set()
        for other,hull in list(nearby(poly))+list(nearby(walkshape)):
            if not separated(poly,hull,1.5) or not separated(walkshape,hull,.5):
                if other["type"] not in soft:return None
                hits.add(other["id"])
        # Do not join a door path through a reserved parking throat.
        if any(poly_segment(walkshape,s,v)<r for s,v,r in a.access_lanes):return None
        return pos,angle,start,door,hits
    # Start with large footprints, reserving the small remaining slots for
    # narrow rowhouses/storefronts. Proximity keeps buildings in their district.
    for p in sorted(targets,key=lambda p:(p["type"]!="house",-dims(p)[0]*dims(p)[1],p["id"])):
        old=center(p);options=[]
        for st in stations:
            q,t,idx,edge,half,side=st;d=math.dist(q,old)
            if d>165:continue
            for sign in (-1,1):
                n=mul(perp(t),sign);pos=add(q,mul(n,edge+dims(p)[1]/2+1.5))
                move=math.dist(pos,old)
                if move>120:continue
                # Prefer same parcel side over crossings of public streets.
                same=dot(sub(old,q),n)>0
                for gap in ((2.,3.,4.) if p["type"]=="house" else (1.,1.8,2.5,3.5)):
                    options.append((move+(0 if same else 70)+gap*8,st,sign,gap))
        selected=None
        for _,st,sign,gap in sorted(options,key=lambda v:v[0]):
            selected=candidate(p,st,sign,gap)
            if selected:break
        if selected is None:
            # Hold an exceptional original parcel only when it is genuinely
            # unobstructed left after the new frontage placements.
            poly=shape(p)
            if all(separated(poly,h,1.5) or o["type"] in soft for o,h in nearby(poly)):
                for o,h in nearby(poly):
                    if not separated(poly,h,1.5) and o["type"] in soft:removed.add(o["id"])
                kept.append(p);obj(p)
            continue
        pos,angle,s,t,hits=selected;removed.update(hits)
        p.update(x=round(pos[0],3),y=round(pos[1],3),rotation=round(angle,3))
        kept.append(p);obj(p)
        mid=mul(add(s,t),.5)
        prefix="prop-front-walk-" if p["type"]=="house" else "prop-city-walk-"
        walk={"id":prefix+p["id"],"name":p["name"]+" pedestrian entry","type":"sidewalk","x":round(mid[0],3),"y":round(mid[1],3),"rotation":0,"scale":1,
              "assetSize":[round(abs(t[0]-s[0])+2,3),round(abs(t[1]-s[1])+2,3)],"sidewalkWidth":1.8,
              "sidewalkPoints":[[round(q[0]-mid[0],3),round(q[1]-mid[1],3)] for q in (s,t)]}
        kept.append(walk);walks.append((s,t,1.5))
    # Move obstructing existing streetlights to available sidewalk gaps.
    # Preserve original lamp identities and art; never locate a pole in
    # the traffic lane, door path, driveway mouth or structure footprint.
    for lamp in [p for p in others if p["type"]=="streetlight" and p["id"] in removed]:
        old=center(lamp);options=[]
        for q,t,idx,edge,half,side in stations:
            if math.dist(q,old)>48 or side<1.3:continue
            for sign in (-1,1):
                n=mul(perp(t),sign)
                if dot(sub(old,q),n)<=0:continue
                for offset in (edge-.85,edge-1.2,half+.85):
                    if offset<half+.7:continue
                    pos=add(q,mul(n,offset))
                    options.append((math.dist(pos,old),pos,idx))
        for _,pos,idx in sorted(options):
            poly=polygon_rectangle(pos,dims(lamp),lamp.get("rotation",0))
            if any(poly_segment(poly,s,t)<a.doc["roads"][rid]["width"]*.575+.15 for c in cells(poly) for rid,s,t,_ in rg[c]):continue
            if any(poly_segment(poly,s,t)<w+.2 for s,t,w in a.access_lanes):continue
            if any(poly_segment(poly,s,t)<w+.2 for s,t,w in walks):continue
            if any(poly_point(poly,p)<r for p,r in fixed):continue
            if any(not separated(poly,hull,.3) for other,hull in nearby(poly) if other["id"]!=lamp["id"]):continue
            oldpoly=shape(lamp)
            for c in cells(oldpoly,1):og[c]=[(p,h) for p,h in og[c] if p["id"]!=lamp["id"]]
            lamp.update(x=round(pos[0],3),y=round(pos[1],3));removed.discard(lamp["id"]);obj(lamp)
            break
    a.doc["props"]=[p for p in others if p["id"] not in removed]+kept

    # Previously paved courtyard fillers have moved to their street edges.
    # Only restore a green courtyard when its whole polygon avoids the
    # actual service roads, parking parcels, entrances and all buildings.
    for region in a.doc["regions"]:
        if not region["id"].startswith("region-central-yard-") or region["biome"]!="city":continue
        poly=tuple((p["x"],p["y"]) for p in region["points"])
        if any(poly_segment(poly,s,t)<w+1 for s,t,w in a.access_lanes):continue
        if any(poly_segment(poly,s,t)<e for c in cells(poly) for _,s,t,e in rg[c]):continue
        if any(not separated(poly,hull,1) for other,hull in nearby(poly)
               if other["type"] in ("house","building","garage","warehouse","parking")):continue
        region.update(name="Shared courtyard green",biome="grass")
