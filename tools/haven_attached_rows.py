"""Attached original skinny storefronts, with actual solid sidewall seams."""
from collections import defaultdict
import hashlib,math,json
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
    def seam(a,b):
        if not (connected(a) and connected(b)) or abs(a["rotation"]-b["rotation"])>.01:return False
        r=math.radians(a["rotation"]);u=(math.cos(r),math.sin(r));v=perp(u)
        spans=[]
        for p in (a,b):
            f=FITS[asset(p)];w=p["assetSize"][0];at=dot(center(p),u)
            spans.append((at+f[4]*w,at+f[5]*w))
        gap=max(spans[0][0]-spans[1][1],spans[1][0]-spans[0][1])
        if not -.02<=gap<=.004:return False
        ah,bh=fitted(a),fitted(b)
        ay=[dot(q,v) for q in ah];by=[dot(q,v) for q in bh]
        return min(max(ay),max(by))-max(min(ay),min(by))>8
    def boxes_near(poly,s,t,w):
        x0=min(p[0] for p in poly);x1=max(p[0] for p in poly)
        y0=min(p[1] for p in poly);y1=max(p[1] for p in poly)
        return max(s[0],t[0])+w>=x0 and min(s[0],t[0])-w<=x1 and max(s[1],t[1])+w>=y0 and min(s[1],t[1])-w<=y1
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
            if any(poly_point(hull,z)<r+1 for z,r in fixed if boxes_near(hull,z,z,r+1)):return None
            if any(poly_segment(hull,s,t)<r+1 for s,t,r in a.access_lanes if boxes_near(hull,s,t,r+1)):return None
            if any(poly_segment(hull,s,t)<r+.4 for s,t,r in walks if boxes_near(hull,s,t,r+.4)):return None
            start=add(front,mul(n,max(a.doc["roads"][idx]["width"]*.5+side*.5,min(a.doc["roads"][idx]["width"]*.5+side+.2,half-.2))))
            door=sub(pos,mul(n,h*.5))
            path=(add(start,mul(u,.9)),sub(start,mul(u,.9)),sub(door,mul(u,.9)),add(door,mul(u,.9)))
            if any(poly_segment(path,s,t)<r for s,t,r in a.access_lanes if boxes_near(path,s,t,r)):return None
            if any((not separated(hull,o,1.5) and not seam(b,other)) or not separated(path,o,.4)
                   for other,o in list(near(hull))+list(near(path))):return None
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
    # Reconcile the previous exact authored row publication, rather than
    # re-solving and unintentionally changing established storefront IDs.
    base_og=defaultdict(list,{key:list(value) for key,value in og.items()})
    base_walks=list(walks)
    prior=json.loads((root/"worlds/published/source-285660d1210811a058f9.world.json").read_bytes())
    previous={p["id"]:p for p in prior["props"]}
    assert {p["id"] for p in prior["props"] if connected(p)}==ids
    for p in prior["props"]:
        if not connected(p):continue
        placed.append(p);index(p)
        walk=previous["prop-city-walk-"+p["id"]]
        placed.append(walk)
        s,t=[add(center(walk),q) for q in walk["sidewalkPoints"]]
        walks.append((s,t,1.5))
    # Keep the previous 115 units in their exact deterministic initial
    # rows. Extend their real exposed strong-alpha side edges, rather than
    # tearing down the 29 already-authored streetscape groups.
    baseline=[p for p in placed if connected(p)]
    serial=0
    def new_unit(number,width=14,depth=19,kind=None):
        key=kind or list(FITS)[(number*3)%len(FITS)];art=a.art[key]
        return {"id":f"prop-city-infill-row-{number:04d}","name":"Market infill "+key,"type":"building",
                "x":0,"y":0,"rotation":0,"scale":1,"assetId":art["id"],"assetPath":art["path"],
                "assetCollision":art["collision"],"assetSize":[width,depth]}
    def all_units():return [p for p in placed if connected(p)]
    unique_stations={}
    for st in stations:unique_stations[(st[2],st[1])]=st
    station_cache={}
    def station_for(p):
        if p["id"] in station_cache and not p["id"].endswith("9999"):return station_cache[p["id"]]
        rad=math.radians(p["rotation"]);n=(math.sin(rad),-math.cos(rad))
        best=None
        for q,no,idx,e,h,s,beg,end in unique_stations.values():
            if dot(n,no)<.999:continue
            on=closest(center(p),beg,end)
            if abs(dot(sub(center(p),on),perp(n)))>.08:continue
            gap=abs(dot(sub(center(p),on),n)-(e+p["assetSize"][1]*.5+1))
            if best is None or gap<best[0]:best=(gap,(on,no,idx,e,h,s,beg,end))
        result=best[1] if best and best[0]<=.08 else None
        if not p["id"].endswith("9999"):station_cache[p["id"]]=result
        return result
    def visible_interval(p,u):
        f=FITS[asset(p)];w=p["assetSize"][0];at=dot(center(p),u)
        return at+f[4]*w,at+f[5]*w
    def extend(p,sign,commit=True):
        nonlocal serial
        st=station_for(p)
        if not st:return False
        q,n,idx,e,half,side,beg,end=st;u=perp(n)
        left,right=visible_interval(p,u);wall=right if sign>0 else left
        around=all_units()
        if any(seam(p,b) and (dot(sub(center(b),center(p)),u)*sign)>0 for b in around if b is not p):return False
        # If another row lies immediately ahead, choose an exact bridging
        # width within the existing authored 10–16m size range.
        gaps=[]
        for b in around:
            if b is p or abs(b["rotation"]-p["rotation"])>.01:continue
            bl,br=visible_interval(b,u)
            gap=(bl-wall) if sign>0 else (wall-br)
            if not 0.3<gap<8:continue
            bst=station_for(b)
            if bst and bst[2]==idx and dot(bst[1],n)>.999:gaps.append(gap)
        closest_gap=min(gaps,default=100)
        keys=list(FITS);offset=((serial+1)*3)%len(keys)
        for key in keys[offset:]+keys[:offset]:
            f=FITS[key];ratio=f[5]-f[4]
            choices=[]
            if closest_gap<8:
                exact=(closest_gap+.024)/ratio
                if 9.5<=exact<=16.5:choices.append(round(exact,3))
            choices.extend([15.,14.,12.,10.])
            for depth in dict.fromkeys((p["assetSize"][1],17,15)):
                for width in dict.fromkeys(choices):
                    unit=new_unit(serial+1,width,depth,key)
                    vis=width*ratio
                    at=wall+sign*(vis*.5-.012)
                    anchor=add(q,mul(u,at-dot(q,u)))
                    out=check([unit],(anchor,n,idx,e,half,side,beg,end))
                    if out:
                        if commit:install(out);serial+=1
                        return True
        return False
    def fill_ends(cursor=0):
        # New units are themselves eligible endpoints. A finite street
        # block, junction/parking constraints and actual art widths bound
        # this loop; no arbitrary four-unit cap.
        while cursor<len(all_units()):
            units=all_units();p=units[cursor];cursor+=1
            extend(p,-1);extend(p,1)
    fill_ends()
    # A genuine eligible commercial block face without a prior row can
    # also receive an attached row, provided a three-unit footprint fits.
    # Exclude designated parks, private housing blocks and rural/industrial.
    def commercial(st):
        q,n,*_=st;pos=add(q,mul(n,20))
        x=340+math.floor((pos[0]-340)/160)*160
        y=650+math.floor((pos[1]-650)/150)*150
        return (340<=x<1140 and 650<=y<1250 and (x,y) not in park_blocks
                and not ((x<660 or x>=980) and y>=950))
    for st in stations:
        if not commercial(st):continue
        # Seed only a substantial available interval; never random singles.
        # Prefer the longest coherent seed that fits. Small groups remain
        # legitimate only when a larger seed cannot occupy that frontage.
        for count,width,depth in ((5,13,19),(5,10,19),(5,10,15),(4,13,19),(4,10,19),(4,10,15),(3,13,19),(3,10,15)):
            group=[new_unit(serial+i+1,width,depth) for i in range(count)]
            out=check(group,st)
            if out:
                first=len(all_units());install(out);serial+=count
                fill_ends(first);break
    # Revisit all old ends until no art/width can add or bridge another
    # unit. This prevents order-dependent stranded gaps.
    while True:
        before=serial;fill_ends()
        if serial==before:break
    # Actual compact-car native steering through the Exchange Service
    # Alley 68 south exit demonstrated a swept corner beyond its ordinary
    # road strip. Reserve a 15m clear junction turning envelope at the
    # Dock Road connection and an 18m envelope at the adjacent public
    # parking access road62 (actual F150 turn). Retire conflicting new rows,
    # never move an established storefront or leave detached leftovers.
    turning_envelopes=(((720.,1250.),15.),((900.,1250.),18.))
    units=all_units()
    conflict={p["id"] for p in units if p["id"].startswith("prop-city-infill-row-")
              and any(poly_point(fitted(p),center)<radius for center,radius in turning_envelopes)}
    retire=set(conflict)
    while True:
        before=len(retire)
        for p in units:
            if p["id"] in retire:continue
            if any(seam(p,b) for b in units if b["id"] in retire):retire.add(p["id"])
        if len(retire)==before:break
    if any(not key.startswith("prop-city-infill-row-") for key in retire):
        raise ValueError("Turn envelope unexpectedly intersects a previously approved row")
    placed[:]=[p for p in placed if p["id"] not in retire and p["id"] not in {"prop-city-walk-"+k for k in retire}]
    # The same physical reserve participates in the optional final end audit.
    fixed.extend((center,radius-1) for center,radius in turning_envelopes)
    a.doc["props"]=others+placed
    # Independent geometric opportunity report, opt-in for map QA. Scan a
    # standard 10m-authored original storefront along real commercial
    # sidewalk stations with connected buildings removed, then union the
    # feasible visible-width intervals per road face (no double counting).
    import os
    if os.environ.get("HAVEN_FRONTAGE_REPORT")=="1":
        intervals=defaultdict(list)
        final=all_units()
        def face(p):
            st=station_for(p)
            if not st:return None
            return (st[2],round(st[1][0],3),round(st[1][1],3)),perp(st[1])
        eligible_faces={face(p)[0] for p in baseline if face(p)}
        def record(p):
            f=face(p)
            if f:intervals[f[0]].append(visible_interval(p,f[1]))
        for p in baseline+final:record(p)
        og,walks=base_og,base_walks
        sample=new_unit(9999,10,18)
        for st in stations:
            q,n,idx,*_=st;key=(idx,round(n[0],3),round(n[1],3))
            if key not in eligible_faces and not commercial(st):continue
            # Faces extending beyond established city blocks are excluded.
            if not (340<=q[0]<=1140 and 650<=q[1]<=1250) and not commercial(st):
                if min((math.dist(q,center(p)) for p in baseline if face(p) and face(p)[0]==key),default=999)>75:continue
            out=check([sample],st)
            if out:record(out[0][0])
        def merged(parts):
            out=[]
            for l,r in sorted(parts):
                if out and l<=out[-1][1]:out[-1]=(out[-1][0],max(r,out[-1][1]))
                else:out.append((l,r))
            return out
        def length(parts):return sum(r-l for l,r in merged(parts))
        final_parts=defaultdict(list);base_parts=defaultdict(list)
        for rows,parts in ((baseline,base_parts),(final,final_parts)):
            for p in rows:
                f=face(p)
                if f:parts[f[0]].append(visible_interval(p,f[1]))
        denom=sum(length(parts) for parts in intervals.values())
        multi={key:[(l,r) for l,r in merged(values) if r-l>=12] for key,values in intervals.items()}
        multi_denom=sum(length(parts) for parts in multi.values())
        def occupied(parts):
            return sum(max(0,min(r,y)-max(l,x)) for key,values in parts.items()
                       for l,r in merged(values) for x,y in multi.get(key,[]))
        # restore actual fixed and final obstacles for end saturation
        og=defaultdict(list,{key:list(value) for key,value in base_og.items()})
        walks=list(base_walks)
        for p in final:index(p)
        for p in placed:
            if p["type"]=="sidewalk":
                s,t=[add(center(p),q) for q in p["sidewalkPoints"]];walks.append((s,t,1.5))
        ends=[];open_ends=0
        for p in final:
            rad=math.radians(p["rotation"]);u=(math.cos(rad),math.sin(rad))
            for sign in (-1,1):
                if any(seam(p,b) and dot(sub(center(b),center(p)),u)*sign>0 for b in final if b is not p):continue
                ends.append((p["id"],sign));open_ends+=int(extend(p,sign,False))
        print("FRONTAGE_REPORT",{"eligible_union_m":round(denom,2),"previous_m":round(sum(length(v) for v in base_parts.values()),2),
                                  "final_m":round(sum(length(v) for v in final_parts.values()),2),
                                  "multi_eligible_m":round(multi_denom,2),"multi_previous_m":round(occupied(base_parts),2),"multi_final_m":round(occupied(final_parts),2),
                                  "added":serial-len(retire),"units":len(final),"audited_terminal_ends":len(ends),"open_ends":open_ends})
