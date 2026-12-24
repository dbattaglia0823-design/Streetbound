"""Native barriers for unused storefront gaps; genuine alleys only if feasible."""
from collections import defaultdict
import json,math
from haven_parking_layout import polygon_rectangle,poly_segment,poly_point,separated,closest,edges,sub,add,mul,norm,perp,dot,ds,sd
from haven_attached_rows import connected,fitted
from authored_map_import import EDITOR_PROP_STYLES as STYLES

def center(p):return p["x"],p["y"]
def dims(p):
    w,h=p.get("assetSize",STYLES[p["type"]][1])
    return w*p.get("scale",1)*p.get("scaleX",1),h*p.get("scale",1)*p.get("scaleY",1)
def hull(p):return fitted(p) if connected(p) else polygon_rectangle(center(p),dims(p),p.get("rotation",0))
def points(p,field):return [add(center(p),q) for q in p[field]]
def boxnear(poly,a,b,m):
    return (max(a[0],b[0])+m>=min(x[0] for x in poly) and min(a[0],b[0])-m<=max(x[0] for x in poly)
            and max(a[1],b[1])+m>=min(x[1] for x in poly) and min(a[1],b[1])-m<=max(x[1] for x in poly))

def plan(doc,archive,report=False):
    # Existing exact source and baked route geometry remain unmodified.
    props=doc["props"];roads=archive["roads"];segments=archive["segments"]
    ground=[z for z in segments if not roads[z["road"]].get("elevation") or max(roads[z["road"]]["elevation"]["start_layer"],roads[z["road"]]["elevation"]["end_layer"])>=0]
    flat=[z for z in ground if not roads[z["road"]].get("elevation") and roads[z["road"]]["kind"] not in ("railway","track") and roads[z["road"]]["surface"] in ("ASPHALT","CONCRETE")]
    objects=[(p,hull(p)) for p in props if p["type"] not in ("sidewalk","guardrail")]
    walks=[]
    for p in props:
        if p["type"]!="sidewalk":continue
        q=points(p,"sidewalkPoints")
        walks.extend((s,t,float(p["sidewalkWidth"])*.56) for s,t in zip(q,q[1:]))
    accesses=[]
    for p in props:
        if p["type"]!="parking":continue
        q=min((closest(center(p),z["a"],z["b"]) for z in flat),key=lambda q:math.dist(q,center(p)))
        e=min((closest(q,a,b) for a,b in edges(hull(p))),key=lambda q2:math.dist(q2,q))
        accesses.append((q,e,float(p.get("entranceWidth",8))*.5+1.5))
    # Existing paved forecourt polygons and actual dock turning envelopes
    # protect gameplay and the physical compact/pickup routes proved in QA.
    courts=[tuple((q["x"],q["y"]) for q in r["points"]) for r in doc["regions"] if r["id"].startswith("region-approach-")]
    protected=[((720,1250),15),((900,1250),18)]
    for r in doc["roads"][61:69]:
        for e in (r["points"] if r["id"] in ("road-67","road-68") else r["points"][:1]):
            protected.append((center(e),15))
    for p in doc["markers"]:
        radius=20 if p["type"] in ("garage","fuel","dealership","contract_contact","contract_dropoff","robbery_target") else 8
        protected.append((center(p),max(radius,float(p.get("properties",{}).get("radius_m",0)))))
    for race in doc["races"]:
        if race["points"][0].get("road_layer",0)!=0:continue
        protected.extend((center(q),5) for q in race["points"]+[race["player_start"]]+race["enemy_starts"])
    def safe_line(s,t,margin,ignore=set(),allow_roads=()):
        if any(ds(c,s,t)<r+margin for c,r in protected):return False
        if any(sd(s,t,a,b)<w+margin for a,b,w in accesses):return False
        if any(sd(s,t,a,b)<w+margin for a,b,w in walks):return False
        for court in courts:
            if boxnear(court,s,t,margin) and poly_segment(court,s,t)<margin:return False
        for p,poly in objects:
            if p["id"] not in ignore and boxnear(poly,s,t,margin) and poly_segment(poly,s,t)<margin:return False
        for z in ground:
            if z["road"] in allow_roads:continue
            r=roads[z["road"]];clear=r["width"]*.575+r.get("sidewalk_width_m",0)+margin
            if max(z["a"][0],z["b"][0])+clear<min(s[0],t[0]) or min(z["a"][0],z["b"][0])-clear>max(s[0],t[0]) or max(z["a"][1],z["b"][1])+clear<min(s[1],t[1]) or min(z["a"][1],z["b"][1])-clear>max(s[1],t[1]):continue
            if sd(s,t,z["a"],z["b"])<clear:return False
        return True
    # Audit meaningful through alleys across an actual urban block, only
    # where a 9m clear full corridor + proven 15m junction turning envelope
    # can connect two public roads without removing existing scenery.
    if report:
        safe_alleys=[];attempted=0
        for x in range(340,1140,160):
            for y in range(650,1250,150):
                if (x,y) in {(660,800),(820,650),(340,950),(980,950)}:continue
                for axis in (0,1):
                    for offset in range(28,125,4):
                        s=(x+offset,y) if axis==0 else (x,y+offset)
                        t=(x+offset,y+150) if axis==0 else (x+160,y+offset)
                        a=min((ds(s,z["a"],z["b"]),z["road"]) for z in flat)
                        b=min((ds(t,z["a"],z["b"]),z["road"]) for z in flat)
                        if a[0]>.08 or b[0]>.08 or a[1]==b[1]:continue
                        attempted+=1
                        if not safe_line(s,t,5.5,allow_roads=(a[1],b[1])):continue
                        if any(poly_point(poly,p)<15 for _,poly in objects for p in (s,t)):continue
                        safe_alleys.append((s,t,a[1],b[1]))
        # Through streets are optional: don't cut intentional existing parking,
        # structures, sidewalks or traffic routes to manufacture one.
        # Existing source lot-throat selection must remain exact; a new road
        # could alter nearest lot access even where its footprint fits.
        eligible_alleys=[]
        for s,t,i,j in safe_alleys:
            if any(ds(center(p),s,t)<=min(ds(center(p),z["a"],z["b"]) for z in flat)+1
                   for p in props if p["type"]=="parking"):continue
            eligible_alleys.append((s,t,i,j))
        # Keep old route graph exactly when no safely accessible useful through
        # route exists. Actual native barrier details don't need a fake road.
        if report:print("ALLEY_AUDIT",attempted,"clear corridors",len(safe_alleys),"preserve parking",eligible_alleys)
    # Fill selected short unused gaps between same-facing actual connected
    # facades; their real fitted sidewalls and guardrail collider meet.
    units=[p for p in props if connected(p)]
    candidates=[]
    for i,p in enumerate(units):
        r=math.radians(p["rotation"]);u=(math.cos(r),math.sin(r));v=perp(u)
        for q in units[i+1:]:
            if abs(p["rotation"]-q["rotation"])>.01:continue
            if math.dist(center(p),center(q))>25:continue
            ah,bh=fitted(p),fitted(q)
            ax=[dot(z,u) for z in ah];bx=[dot(z,u) for z in bh]
            ay=[dot(z,v) for z in ah];by=[dot(z,v) for z in bh]
            if abs(max(ay)-max(by))>.4 or min(max(ay),max(by))-max(min(ay),min(by))<8:continue
            left,right=(max(ax),min(bx)) if max(ax)<min(bx) else (max(bx),min(ax))
            gap=right-left
            if not 1.8<=gap<=7.:continue
            # Keep it visibly behind the sidewalk, at a common sidewall
            # station. Endpoints nearly touch real native fitted facades.
            depth=min(max(ay),max(by))-2.0
            s=add(mul(u,left+.025),mul(v,depth));t=add(mul(u,right-.025),mul(v,depth))
            mid=mul(add(s,t),.5)
            if not (340<mid[0]<1140 and 650<mid[1]<1250):continue
            # Exclude any actual parking/foreground access or third asset.
            if not safe_line(s,t,.65,ignore={p["id"],q["id"]}):continue
            candidates.append((gap,s,t,p["id"],q["id"]))
    # Long, visible gaps first; spread across blocks rather than crowding
    # one facade. Cap artwork count conservatively for the dense city.
    picked=[];blocks=defaultdict(int)
    for gap,s,t,a,b in sorted(candidates,reverse=True):
        mid=mul(add(s,t),.5);block=(math.floor((mid[0]-340)/160),math.floor((mid[1]-650)/150))
        if blocks[block]>=3 or any(math.dist(mid,z[0])<28 for z in picked):continue
        picked.append((mid,s,t,a,b));blocks[block]+=1
        if len(picked)>=24:break
    for idx,(mid,s,t,a,b) in enumerate(picked,1):
        props.append({"id":f"prop-city-gap-rail-{idx:03d}","name":"Storefront gap guardrail","type":"guardrail","assetId":"",
                      "x":round(mid[0],3),"y":round(mid[1],3),"rotation":0,"scale":1,
                      "assetSize":[round(abs(s[0]-t[0])+.65,3),round(abs(s[1]-t[1])+.65,3)],
                      "guardrailWidth":.65,"guardrailPoints":[[round(z[0]-mid[0],3),round(z[1]-mid[1],3)] for z in (s,t)]})
    if report:
        print("RAIL_AUDIT candidates",len(candidates),"selected",len(picked),"metres",round(sum(math.dist(s,t) for _,s,t,_,_ in picked),2))
        print(json.dumps([{"id":f"prop-city-gap-rail-{i:03d}","mid":mid,"s":s,"t":t,"between":[a,b]} for i,(mid,s,t,a,b) in enumerate(picked,1)]))
    return doc
