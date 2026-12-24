"""Canonical original building sizes and safe same-facing row relayout.

This is a deterministic revision of the bundled Haven only. Original fitted
PNG bounds are measured using the native alpha-fit algorithm and SHA pinned.
All route, parking, marker, and terrain records stay untouched.
"""
from collections import defaultdict,Counter
from pathlib import Path
import copy,hashlib,json,math,statistics
from haven_parking_layout import polygon_rectangle,poly_segment,poly_point,separated,closest,edges,sub,add,mul,norm,perp,dot,ds
from haven_attached_rows import connected,FITS,asset
from haven_street_frontage import eligible
from haven_shared_frontage import touching,visible,points,consolidate,SHARED
from authored_map_import import EDITOR_PROP_STYLES as STYLES

ROOT=Path(__file__).resolve().parents[1]
BASE="ced8f632375d8c385318"
TYPES={"building","house","garage","warehouse","gas_station"}
FIT_DATA=json.loads((ROOT/"data/haven_building_fits.json").read_text())
def center(p):return p["x"],p["y"]
def dimensions(p):
    w,h=p.get("assetSize",STYLES[p["type"]][1])
    return (w*p.get("scale",1)*p.get("scaleX",1),h*p.get("scale",1)*p.get("scaleY",1))
def axis(p):
    r=math.radians(p.get("rotation",0));u=(math.cos(r),math.sin(r));return u,perp(u)
def is_building(p):return p["type"] in TYPES and p.get("assetPath") in FIT_DATA
def polygon(p):
    w,h=dimensions(p);u,v=axis(p)
    fit=FIT_DATA[p["assetPath"]]["fit"] if is_building(p) else (-.5,.5,-.5,.5)
    return tuple(add(center(p),add(mul(u,x*w),mul(v,y*h))) for x,y in ((fit[0],fit[2]),(fit[1],fit[2]),(fit[1],fit[3]),(fit[0],fit[3])))
def cells(poly,pad=0):
    for x in range(math.floor((min(z[0] for z in poly)-pad)/48),math.floor((max(z[0] for z in poly)+pad)/48)+1):
        for y in range(math.floor((min(z[1] for z in poly)-pad)/48),math.floor((max(z[1] for z in poly)+pad)/48)+1):yield x,y
def resized(p,w,h,at):
    b=dict(p,x=round(at[0],3),y=round(at[1],3),assetSize=[round(w,3),round(h,3)],scale=1)
    b.pop("scaleX",None);b.pop("scaleY",None)
    return b
def sidewalk_id(p):return ("prop-front-walk-" if p["type"]=="house" else "prop-city-walk-")+p["id"]
def walk_record(p,s,t,old=None):
    mid=mul(add(s,t),.5)
    return {"id":sidewalk_id(p),"name":old["name"] if old else p["name"]+" pedestrian entry","type":"sidewalk","x":round(mid[0],3),"y":round(mid[1],3),"rotation":0,"scale":1,"assetSize":[round(abs(t[0]-s[0])+2,3),round(abs(t[1]-s[1])+2,3)],"sidewalkWidth":1.8,"sidewalkPoints":[[round(z[0]-mid[0],3),round(z[1]-mid[1],3)] for z in (s,t)]}
def groups_for(units):
    graph=defaultdict(set)
    for i,p in enumerate(units):
        for q in units[i+1:]:
            if math.dist(center(p),center(q))<30 and touching(p,q):
                graph[p["id"]].add(q["id"]);graph[q["id"]].add(p["id"])
    by={p["id"]:p for p in units};seen=set();groups=[]
    for p in units:
        if p["id"] in seen:continue
        todo=[p["id"]];g=[]
        while todo:
            k=todo.pop()
            if k in seen:continue
            seen.add(k);g.append(by[k]);todo+=sorted(graph[k]-seen)
        u,_=axis(p);groups.append(sorted(g,key=lambda x:dot(center(x),u)))
    return groups

def normalize(doc,archive,report=False,row_size=11.):
    for path,fit in FIT_DATA.items():
        if hashlib.sha256((ROOT/"assets"/path).read_bytes()).hexdigest()!=fit["sha256"]:raise ValueError("Original art changed: "+path)
    baseline=copy.deepcopy(doc)
    props=doc["props"];old={p["id"]:p for p in props}
    all_buildings=[p for p in props if p["type"] in TYPES]
    if not all(is_building(p) for p in all_buildings):raise ValueError("Unknown original structure sprite")
    units=[p for p in all_buildings if connected(p)]
    rows=groups_for(units)
    assert len(units)==474 and len(rows)==100
    rowids={p["id"] for p in units}
    old_walk_source=json.loads((ROOT/"worlds/published/source-44f9e6378d4922072ad2.world.json").read_bytes())
    original_walks={p["id"]:p for p in old_walk_source["props"] if p["type"]=="sidewalk"}
    owned_paths={sidewalk_id(p) for p in all_buildings if eligible(p)}
    unchanged_walks=[p for p in props if p["type"]=="sidewalk" and p["id"] not in owned_paths and not p["id"].startswith(SHARED)]
    # Reconstitute old individual paths, including the inputs of shared
    # ribbons, for safe placement and subsequent deterministic consolidation.
    active_walks={p["id"]:p for p in unchanged_walks}
    for p in all_buildings:
        if eligible(p):active_walks[sidewalk_id(p)]=original_walks[sidewalk_id(p)]
    active={p["id"]:p for p in props if p["type"] not in ("sidewalk","guardrail")}
    og=defaultdict(set);walkgrid=defaultdict(set);rg=defaultdict(list);accessgrid=defaultdict(list)
    hulls={}
    def insert(p):
        h=polygon(p);hulls[p["id"]]=h;active[p["id"]]=p
        for cell in cells(h,2):og[cell].add(p["id"])
    def erase(k):
        h=hulls.pop(k);active.pop(k,None)
        for cell in cells(h,2):og[cell].discard(k)
    def w_insert(p):
        active_walks[p["id"]]=p
        for s,t in zip(points(p),points(p)[1:]):
            for cell in cells((s,t),p["sidewalkWidth"]*.56+1):walkgrid[cell].add(p["id"])
    def w_erase(k):
        p=active_walks.pop(k,None)
        if p:
            for s,t in zip(points(p),points(p)[1:]):
                for cell in cells((s,t),p["sidewalkWidth"]*.56+1):walkgrid[cell].discard(k)
    for p in list(active.values()):insert(p)
    for p in list(active_walks.values()):w_insert(p)
    roads=archive["roads"]
    ground=[z for z in archive["segments"] if not roads[z["road"]].get("elevation") or max(roads[z["road"]]["elevation"]["start_layer"],roads[z["road"]]["elevation"]["end_layer"])>=0]
    flat=[z for z in ground if not roads[z["road"]].get("elevation") and roads[z["road"]]["kind"] not in ("railway","track") and roads[z["road"]]["surface"] in ("ASPHALT","CONCRETE")]
    for z in ground:
        r=roads[z["road"]];edge=r["width"]*.575+r.get("sidewalk_width_m",0)
        for cell in cells((z["a"],z["b"]),edge+2):rg[cell].append((tuple(z["a"]),tuple(z["b"]),edge))
    for p in props:
        if p["type"]!="parking":continue
        q=min((closest(center(p),z["a"],z["b"]) for z in flat),key=lambda q:math.dist(q,center(p)))
        e=min((closest(q,a,b) for a,b in edges(polygon(p))),key=lambda q2:math.dist(q2,q))
        w=float(p.get("entranceWidth",8))*.5+1.5
        for cell in cells((q,e),w+2):accessgrid[cell].append((q,e,w))
    protected=[((720,1250),15),((900,1250),18)]
    for r in doc["roads"][61:69]:
        for e in (r["points"] if r["id"] in ("road-67","road-68") else r["points"][:1]):protected.append((center(e),15))
    # Do not move an existing protected POI toward an interaction marker.
    for p in doc["markers"]:
        radius=20 if p["type"] in ("garage","fuel","dealership","contract_contact","contract_dropoff","robbery_target") else 8
        protected.append((center(p),max(radius,float(p.get("properties",{}).get("radius_m",0)))))
    for race in doc["races"]:
        if race["points"][0].get("road_layer",0)!=0:continue
        protected.extend((center(q),5) for q in race["points"]+[race["player_start"]]+race["enemy_starts"])
    courts=[tuple((q["x"],q["y"]) for q in r["points"]) for r in doc["regions"] if r["id"].startswith("region-approach-")]
    def nearby(h):return {k for c in cells(h,2) for k in og[c]}
    def relevant(h,grid):return set(v for c in cells(h,2) for v in grid[c])
    def walk_collision(h):
        for wid in {k for c in cells(h,2) for k in walkgrid[c]}:
            p=active_walks[wid]
            for s,t in zip(points(p),points(p)[1:]):
                if poly_segment(h,s,t)<p["sidewalkWidth"]*.56+.10:return True
        return False
    def safe(p,baseline_h,own_walk=None):
        h=polygon(p)
        if any(z[0]<0 or z[1]<0 or z[0]>doc["world"]["width"] or z[1]>doc["world"]["height"] for z in h):return False
        for s,t,e in relevant(h,rg):
            gap=poly_segment(h,s,t)
            if gap<e+.4 and gap<poly_segment(baseline_h,s,t)-.02:return False
        for s,t,e in relevant(h,accessgrid):
            gap=poly_segment(h,s,t)
            if gap<e and gap<poly_segment(baseline_h,s,t)-.02:return False
        for q,r in protected:
            if math.dist(center(p),q)>r+max(dimensions(p))+5:continue
            gap=poly_point(h,q)
            if gap<r and gap<poly_point(baseline_h,q)-.025:return False
        for court in courts:
            if not separated(h,court,.2) and separated(baseline_h,court,.2):return False
        for k in nearby(h):
            o=hulls[k]
            if not separated(h,o,.35):
                # Only retain a prior overlap if the new fitted rectangle
                # lies inside the old one; never expand into another object.
                from haven_parking_layout import point_in
                if separated(baseline_h,o,.35) or not all(point_in(z,baseline_h) for z in h):return False
        if walk_collision(h):return False
        if own_walk:
            s,t=points(own_walk)
            for k in nearby((s,t)):
                if poly_segment(hulls[k],s,t)<.82:return False
            for a,b,w in relevant((s,t),accessgrid):
                from haven_parking_layout import sd
                if sd(a,b,s,t)<w:return False
        return True
    # Sizing uses true intrinsic aspect, canonical nominal height in metres.
    # Larger tower/office/warehouse art is intentionally much larger than
    # the narrow attached storefronts and modest residential properties.
    grouped=defaultdict(list)
    for p in all_buildings:
        if p["id"] not in rowids:grouped[p["assetPath"]].append(p)
    canonical={}
    def target_height(path,members):
        k=Path(path).stem
        if k.startswith("ConnectedBuilding"):return row_size
        if k.startswith("Skyscraper"):return 30. if k!="Skyscraper4" else 24.
        if k=="Large Office":return 28.
        if k.startswith("Office"):return 26.
        if k.startswith("Apartment"):return 22.
        if k=="Hotel":return 26.
        if k=="Warehouse":return 30.
        if k in ("Diner","CornerShop"):return 15.
        if members[0]["type"]=="house":
            return 12. if k=="House15" else (18. if k.startswith("Farm") else 15.)
        # Functional landmarks and garages retain their existing center
        # and strongest common original-proportion envelope.
        ratio=FIT_DATA[path]["pixels"][0]/FIT_DATA[path]["pixels"][1]
        return statistics.median(min(dimensions(p)[1],dimensions(p)[0]/ratio) for p in members)
    changes={}
    for path,members in sorted(grouped.items(),key=lambda item:(not all(not eligible(p) for p in item[1]),-target_height(*item),item[0])):
        ratio=FIT_DATA[path]["pixels"][0]/FIT_DATA[path]["pixels"][1]
        fit=FIT_DATA[path]["fit"];target=target_height(path,members)
        for p in members:
            erase(p["id"]);w_erase(sidewalk_id(p))
        # Use largest viable common proportion; no hidden per-unit scale.
        solved=None
        hs=[target-i*.5 for i in range(max(0,math.floor((target-7)/.5))+1)]
        for h in hs:
            w=h*ratio;trial=[];ok=True
            for p in members:
                u,v=axis(p);ow,oh=dimensions(p);baseh=polygon(p);oldwalk=original_walks.get(sidewalk_id(p)) if eligible(p) else None
                # Preserve nominal front edge (near existing sidewalk) by
                # bringing the truly opaque fitted facade to that plane.
                front=add(center(p),mul(v,oh*.5))
                offsets=[0,1,-1,2,-2,3,-3,4,-4,6,-6,8,-8,10,-10,12,-12,16,-16] if oldwalk else [0]
                found=None
                for offset in offsets:
                    pos=add(sub(front,mul(v,h*fit[3])),mul(u,offset)) if oldwalk else center(p)
                    new=resized(p,w,h,pos);newwalk=None
                    if oldwalk:
                        s,t=points(oldwalk)
                        s=add(s,mul(u,offset));t=add(center(new),mul(v,h*fit[3]))
                        newwalk=walk_record(new,s,t,oldwalk)
                    if safe(new,baseh,newwalk):found=(new,newwalk);break
                if not found:ok=False;break
                new,newwalk=found;insert(new)
                if newwalk:w_insert(newwalk)
                trial.append(found)
            if ok:solved=trial;canonical[path]=(round(w,3),round(h,3));break
            for p,walk in trial:
                erase(p["id"])
                if walk:w_erase(walk["id"])
        if solved is None:raise ValueError("No uniform safe scale for "+path)
        changes.update((p["id"],p) for p,_ in solved)
    # Reflow existing groups, using the same fixed visible sidewall bounds
    # as the previous native-tested layout. Preserve the old door plane
    # and original unit order. Individual widths are NEVER varied.
    for group in sorted(rows,key=lambda g:(-len(g),g[0]["id"])):
        u,v=axis(group[0]);old_hulls=[polygon(p) for p in group];bygroup={p["id"]:p for p in group}
        fronts=[dot(center(p),v)+dimensions(p)[1]*.5 for p in group]
        front=statistics.median(fronts)
        oldvis=[visible(p,u) for p in group];low=min(v[0] for v in oldvis);high=max(v[1] for v in oldvis)
        total=sum((FITS[asset(p)][5]-FITS[asset(p)][4])*row_size for p in group)-.012*(len(group)-1)
        for p in group:erase(p["id"]);w_erase(sidewalk_id(p))
        # Center in prior row span, extend left/right only through verified free
        # facade slots. Search nearby alternative station shifts deterministically.
        proposed=(low+high-total)*.5
        shifts=[0]+[x for n in range(1,33) for x in (n*.5,-n*.5)]
        solved=None
        for shift in shifts:
            cursor=proposed+shift;trial=[];ok=True
            for p,old_hull in zip(group,old_hulls):
                f=FITS[asset(p)];fit=FIT_DATA[p["assetPath"]]["fit"];w=h=row_size
                along=cursor-f[4]*w;cursor+=(f[5]-f[4])*w-.012
                pos=add(mul(u,along),mul(v,front-h*.5));new=resized(p,w,h,pos)
                sw=original_walks[sidewalk_id(p)];s,_=points(sw)
                s=add(s,mul(u,along-dot(s,u)));t=add(center(new),mul(v,h*fit[3]))
                walk=walk_record(new,s,t,sw)
                # Compare an expanded row member to the entire former occupied
                # row footprint, not just its old little station.
                hpoly=polygon(new)
                nearest=min(old_hulls,key=lambda q:poly_point(q,center(new)))
                if not safe(new,nearest,walk):ok=False;break
                # Check paths don't penetrate neighboring actual building
                # footprint. Row members themselves intentionally touch.
                if any(poly_segment(polygon(n),*points(walk))<.82 or poly_segment(hpoly,*points(ww))<.82 for n,ww in trial):ok=False;break
                trial.append((new,walk))
            if ok:solved=trial;break
        if solved is None:raise ValueError("Could not fit row "+str([p["id"] for p in group]))
        for new,walk in solved:
            insert(new);w_insert(walk);changes[new["id"]]=new;canonical[new["assetPath"]]=(row_size,row_size)
    # Keep exact original IDs, regenerate attached path ribbons, and re-fit
    # physical guard rails to legitimate newly sized gaps.
    doc["props"]=[changes.get(p["id"],p) for p in props if p["type"] not in ("sidewalk","guardrail")]+list(active_walks.values())
    stats=consolidate(doc)
    refit_rails(doc,baseline,ground,roads,accessgrid,protected,courts)
    if report:
        print("CANONICAL",json.dumps({Path(k).stem:v for k,v in canonical.items()},sort_keys=True),flush=True)
        print("ROWS",len(rows),len(units),"total_visible",round(sum(sum((FITS[asset(p)][5]-FITS[asset(p)][4])*row_size for p in group)-.012*(len(group)-1) for group in rows),2),stats,"rails",sum(p["type"]=="guardrail" for p in doc["props"]),flush=True)
    return doc


def refit_rails(doc,baseline,ground,roads,accessgrid,protected,courts):
    """Keep prior rail IDs at their original pair if still fit; otherwise
    fill nearby genuine unused sidewall gaps with the same native solid."""
    from haven_parking_layout import sd
    oldunits=[p for p in baseline["props"] if connected(p)]
    by={p["id"]:p for p in doc["props"]}
    units=[p for p in doc["props"] if connected(p)]
    solids=[(p,polygon(p)) for p in doc["props"] if p["type"] not in ("sidewalk","guardrail")]
    walks=[(s,t,p["sidewalkWidth"]*.56) for p in doc["props"] if p["type"]=="sidewalk" for s,t in zip(points(p),points(p)[1:])]
    roadgrid=defaultdict(list);objgrid=defaultdict(list);wgrid=defaultdict(list)
    for z in ground:
        r=roads[z["road"]];clear=r["width"]*.575+r.get("sidewalk_width_m",0)
        for c in cells((z["a"],z["b"]),clear+1):roadgrid[c].append((tuple(z["a"]),tuple(z["b"]),clear))
    for p,hull in solids:
        for c in cells(hull,1):objgrid[c].append((p["id"],hull))
    for s,t,w in walks:
        for c in cells((s,t),w+1):wgrid[c].append((s,t,w))
    def near(grid,line):return set(v for c in cells(line,1) for v in grid[c])
    used=[];pairs=set()
    def candidate(p,q):
        if abs(p["rotation"]-q["rotation"])>.01 or math.dist(center(p),center(q))>32:return None
        u,v=axis(p);ah,bh=polygon(p),polygon(q)
        ax=[dot(z,u) for z in ah];bx=[dot(z,u) for z in bh];ay=[dot(z,v) for z in ah];by=[dot(z,v) for z in bh]
        if abs(max(ay)-max(by))>.5 or min(max(ay),max(by))-max(min(ay),min(by))<8:return None
        left,right=(max(ax),min(bx)) if max(ax)<min(bx) else (max(bx),min(ax))
        gap=right-left
        if not 1.8<=gap<=12.:return None
        depth=min(max(ay),max(by))-2.
        s=add(mul(u,left+.025),mul(v,depth));t=add(mul(u,right-.025),mul(v,depth));mid=mul(add(s,t),.5)
        if not (340<mid[0]<1140 and 650<mid[1]<1250):return None
        if any(ds(c,s,t)<r+.65 for c,r in protected):return None
        if any(sd(a,b,s,t)<w+.65 for a,b,w in near(accessgrid,(s,t))):return None
        if any(sd(a,b,s,t)<w+.65 for a,b,w in near(wgrid,(s,t))):return None
        if any(poly_segment(court,s,t)<.65 for court in courts):return None
        if any(k not in {p["id"],q["id"]} and poly_segment(hull,s,t)<.65 for k,hull in near(objgrid,(s,t))):return None
        if any(sd(a,b,s,t)<w+.65 for a,b,w in near(roadgrid,(s,t))):return None
        return gap,s,t,mid,tuple(sorted((p["id"],q["id"])))
    def install(old,record):
        gap,s,t,mid,pair=record
        doc["props"].append(dict(old,x=round(mid[0],3),y=round(mid[1],3),assetSize=[round(abs(s[0]-t[0])+.65,3),round(abs(s[1]-t[1])+.65,3)],guardrailPoints=[[round(z[0]-mid[0],3),round(z[1]-mid[1],3)] for z in (s,t)]))
        used.append(mid);pairs.add(pair)
    remaining=[]
    for rail in [p for p in baseline["props"] if p["type"]=="guardrail"]:
        s,t=[add(center(rail),z) for z in rail["guardrailPoints"]]
        p=min(oldunits,key=lambda a:poly_point(polygon(a),s));q=min(oldunits,key=lambda a:poly_point(polygon(a),t))
        record=candidate(by[p["id"]],by[q["id"]])
        if record:install(rail,record)
        else:remaining.append(rail)
    possibles=[]
    for i,p in enumerate(units):
        for q in units[i+1:]:
            record=candidate(p,q)
            if record and record[-1] not in pairs:possibles.append(record)
    for rail in remaining:
        # Prefer a comparable fitted detail near its previous block.
        choices=[z for z in possibles if z[-1] not in pairs and all(math.dist(z[3],m)>=15 for m in used)]
        if not choices:break
        best=min(choices,key=lambda z:(math.dist(z[3],center(rail)), -z[0],z[-1]))
        install(rail,best)
