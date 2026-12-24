"""Attached original skinny storefronts, with actual solid sidewall seams."""
from collections import defaultdict
import hashlib,math
from pathlib import Path
from haven_parking_layout import polygon_rectangle,poly_segment,poly_point,separated,closest,edges,sub,add,mul,norm,perp,dot
from haven_street_frontage import eligible

# Godot's selection_rect/collision_rect on the original imported 1254px
# PNGs, normalized around the authored image center. Last two columns are
# the strong visible alpha (>=.65) sidewall limits, not transparent padding.
# Verified against actual native fitted colliders, not guessed widths.
FITS={
 "ConnectedBuilding1":(-.206539,.202552,-.500000,.496013,-.200957,.200957),
 "ConnectedBuilding2":(-.200159,.202552,-.500000,.496013,-.196970,.196970),
 "ConnectedBuilding3":(-.200159,.202552,-.500000,.500000,-.198565,.199362),
 "ConnectedBuilding4":(-.219298,.221691,-.500000,.496013,-.214514,.215311),
 "ConnectedBuilding5":(-.212919,.215311,-.500000,.500000,-.209729,.209729),
}
# Original art checksums are inserted by the map author from the tracked
# PNGs; refuse silent seam misalignment if any artwork is replaced.
ART_SHA={'ConnectedBuilding1': 'b9d51656b3c15ec61303f538cfc68771e427079b78906f852719489b93a7ef5f', 'ConnectedBuilding2': '7de5ad316d431677216ad811c6c610c16609e5f85d337fbe13836f209de12928', 'ConnectedBuilding3': 'a80848e8c25512bcbdba80ad5e0c450331f62ab0722e02dc10baaaaca04ddd64', 'ConnectedBuilding4': 'd8b8114651bc5f9666226e8fa446ffb320e79bb09f77e4d124dcf713a3503b57', 'ConnectedBuilding5': '5b65de29a17cf279d701ec791f63c4b5fecc8fa435f4a247709a26aeeb3b66de'}
def asset(p):return Path(p.get("assetPath","")).stem
def connected(p):return eligible(p) and asset(p) in FITS
def fitted(p):
    w,h=p["assetSize"];angle=p.get("rotation",0);r=math.radians(angle)
    u=(math.cos(r),math.sin(r));v=perp(u);pos=(p["x"],p["y"]);f=FITS[asset(p)]
    return tuple(add(pos,add(mul(u,x*w),mul(v,y*h))) for x,y in ((f[0],f[2]),(f[1],f[2]),(f[1],f[3]),(f[0],f[3])))


def plan(a,styles,root):
    for key,digest in ART_SHA.items():
        path=root/"assets/Map Building Assets/Buildings/City Buildings"/(key+".png")
        if hashlib.sha256(path.read_bytes()).hexdigest()!=digest:raise ValueError("Attached facade art changed: "+key)
    original=a.doc["props"];targets=[p for p in original if connected(p)]
    ids={p["id"] for p in targets}
    path_ids={"prop-city-walk-"+x for x in ids}
    others=[p for p in original if p["id"] not in ids|path_ids]
    def center(p):return p["x"],p["y"]
    def dims(p):
        w,h=p.get("assetSize",styles[p["type"]][1]);return w*p.get("scale",1)*p.get("scaleX",1),h*p.get("scale",1)*p.get("scaleY",1)
    def shape(p):return fitted(p) if connected(p) else polygon_rectangle(center(p),dims(p),p.get("rotation",0))
    def cells(poly,m=0):
        x0=min(q[0] for q in poly);x1=max(q[0] for q in poly);y0=min(q[1] for q in poly);y1=max(q[1] for q in poly)
        for x in range(math.floor((x0-m)/64),math.floor((x1+m)/64)+1):
            for y in range(math.floor((y0-m)/64),math.floor((y1+m)/64)+1):yield x,y
    og=defaultdict(list);rg=defaultdict(list);stations=[];walks=[];placed=[]
    def index(p):
        hull=shape(p)
        for c in cells(hull,1.5):og[c].append((p,hull))
    for p in others:
        if p["type"]=="sidewalk":
            pts=[add(center(p),q) for q in p["sidewalkPoints"]]
            walks.extend((s,t,p["sidewalkWidth"]*.5+.4) for s,t in zip(pts,pts[1:]))
        else:index(p)
    for idx,path in enumerate(a.paths.values()):
        r=a.doc["roads"][idx];e=r.get("elevation",{})
        if e and max(e["start_layer"],e["end_layer"])<0:continue
        half=r["width"]*.575;side=r["sidewalkWidth"];edge=half+side
        # Rows must follow a straight facade line, not isolated curve samples.
        p0,p1=tuple(path[0]),tuple(path[-1]);axis=norm(sub(p1,p0))
        straight=all(math.dist(tuple(p),closest(p,p0,p1))<.06 for p in path)
        if straight and side>0 and not e and r["roadClass"]=="city" and r["surface"]=="asphalt":
            L=math.dist(p0,p1)
            for st in range(12,int(L)-11,2):
                q=add(p0,mul(axis,st))
                if 330<=q[0]<=1400 and 420<=q[1]<=1350:
                    for sign in (-1,1):stations.append((q,mul(perp(axis),sign),idx,edge,half,side,p0,p1))
        for s,t in zip(path,path[1:]):
            s,t=tuple(s),tuple(t);rec=(idx,s,t,edge)
            for c in cells((s,t),edge+2):rg[c].append(rec)
    fixed=list(a.clear_spaces)
    for race in a.doc["races"]:
        if race["points"][0].get("road_layer",0)==0:fixed.extend((center(p),5) for p in race["points"]+[race["player_start"]]+race["enemy_starts"])
    park_blocks=((660,800),(820,650),(340,950),(980,950))
    def near(poly):return {p["id"]:(p,h) for c in cells(poly,1.5) for p,h in og[c]}.values()
    def check(group,st):
        q,n,idx,edge,half,side,beg,end=st;u=perp(n)
        angle=(math.degrees(math.atan2(-n[1],-n[0]))-90)%360
        widths=[p["assetSize"][0]*(FITS[asset(p)][5]-FITS[asset(p)][4]) for p in group]
        cursor=-(sum(widths)-.012*(len(group)-1))*.5;out=[]
        for p,width in zip(group,widths):
            w,h=p["assetSize"];f=FITS[asset(p)]
            front=add(q,mul(u,cursor-f[4]*w));cursor+=width-.012
            if math.dist(front,closest(front,beg,end))>.08 or min(math.dist(front,beg),math.dist(front,end))<9:return None
            pos=add(front,mul(n,edge+h*.5+1))
            if any(x<pos[0]<x+160 and y<pos[1]<y+150 for x,y in park_blocks):return None
            b=dict(p,x=round(pos[0],3),y=round(pos[1],3),rotation=round(angle,3))
            hull=fitted(b)
            for c in cells(hull,1):
                for rid,s,t,e in rg[c]:
                    if poly_segment(hull,s,t)<e+.40:return None
            if any(poly_point(hull,z)<r+1 for z,r in fixed):return None
            if any(poly_segment(hull,s,t)<r+1 for s,t,r in a.access_lanes):return None
            if any(poly_segment(hull,s,t)<r+.4 for s,t,r in walks):return None
            start=add(front,mul(n,max(a.doc["roads"][idx]["width"]*.5+side*.5,min(a.doc["roads"][idx]["width"]*.5+side+.2,half-.2))))
            door=sub(pos,mul(n,h*.5))
            path=(add(start,mul(u,.9)),sub(start,mul(u,.9)),sub(door,mul(u,.9)),add(door,mul(u,.9)))
            if any(poly_segment(path,s,t)<r for s,t,r in a.access_lanes):return None
            if any(not separated(hull,o,1.5) or not separated(path,o,.4) for _,o in list(near(hull))+list(near(path))):return None
            # Internal row members are allowed to touch only strong side
            # edges. Door paths remain in front, not through adjacent art.
            if any(not separated(path,oldh,.25) or not separated(oldpath,hull,.25) for _,oldh,_,_,oldpath in out):return None
            out.append((b,hull,start,door,path))
        return out
    def install(out):
        for b,hull,s,t,_ in out:
            placed.append(b);index(b);walks.append((s,t,1.5))
            mid=mul(add(s,t),.5)
            placed.append({"id":"prop-city-walk-"+b["id"],"name":b["name"]+" pedestrian entry","type":"sidewalk","x":round(mid[0],3),"y":round(mid[1],3),"rotation":0,"scale":1,"assetSize":[round(abs(t[0]-s[0])+2,3),round(abs(t[1]-s[1])+2,3)],"sidewalkWidth":1.8,"sidewalkPoints":[[round(z[0]-mid[0],3),round(z[1]-mid[1],3)] for z in (s,t)]})
    def try_group(group,maxmove):
        avg=(sum(p["x"] for p in group)/len(group),sum(p["y"] for p in group)/len(group))
        options=[]
        for st in stations:
            q,n,idx,edge,half,side,beg,end=st
            if math.dist(q,avg)>maxmove:continue
            pos=add(q,mul(n,edge+10))
            score=sum(math.dist(pos,center(p)) for p in group)/len(group)
            # Prefer same side as previous buildings and the same district.
            score+=sum(30 for p in group if dot(sub(center(p),q),n)<0)/len(group)
            options.append((score,st))
        for _,st in sorted(options,key=lambda v:v[0]):
            out=check(group,st)
            if out:return out
        return None
    remaining=list(targets);deferred=[]
    while len(remaining)>=3:
        seed=remaining.pop(0)
        nearest=sorted(remaining,key=lambda p:math.dist(center(p),center(seed)))
        count=4 if len(remaining)>=3 and len(remaining)!=4 else 3
        chosen=None
        for size in range(count,2,-1):
            group=[seed]+nearest[:size-1]
            # order by prior positions for coherent artwork variation
            out=try_group(group,170)
            if out:
                install(out);chosen=group;break
        if chosen:
            remove={p["id"] for p in chosen};remaining=[p for p in remaining if p["id"] not in remove]
        else:deferred.append(seed)
    remaining+=deferred
    # Second pass relocated only as needed; no identity or asset discarded.
    while len(remaining)>=3:
        seed=remaining.pop(0);nearest=sorted(remaining,key=lambda p:math.dist(center(p),center(seed)))
        group=[seed]+nearest[:2];out=try_group(group,320)
        if out:
            install(out);remove={p["id"] for p in group};remaining=[p for p in remaining if p["id"] not in remove]
        else:
            deferred_single=seed;out=try_group([deferred_single],320)
            if not out:raise ValueError("No safe attached storefront location for "+seed["id"])
            install(out)
    for p in remaining:
        out=try_group([p],320)
        if not out:raise ValueError("No safe storefront location for "+p["id"])
        install(out)
    a.doc["props"]=others+placed
