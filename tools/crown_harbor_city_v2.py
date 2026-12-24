"""Organic connected city infill for exact Crown Harbor V1.

Mutates only the supplied authored world; no publication, file IO or active
world changes. Old arterials, event geometry, buildings, lots, frontage and
all original IDs remain intact. New narrow two-lane streets follow physically
free interior corridors, with storefront/office parcels on both sides.
"""
from __future__ import annotations
from collections import Counter,defaultdict
import math
from copy import deepcopy

from build_crown_harbor import (
    Crown,XS,YS,PARKS,STREET,ARTERIAL,HOUSES,SHOPS,TOWERS,
    shape,rect_cells,center,axis,frontage_structure,xy,STYLES,
    poly_segment,poly_point,closest,perp,add,sub,mul,norm,dot,
)
from build_custom_test_world import path_of
from haven_parking_layout import edges,ds,sd

ROAD_MARGIN=9.7 # 6m actual carriageway, 2m walk, 1.7m clear shoulder
MAX_NEW_ROADS=30
MAX_NEW_PROPS=300
# Deliberately emphasize long, nonorthogonal neighborhood boulevards rather
# than extra straight service alleys. Park footprints always exempt.
SIDES=("N","E","S","W")

def _aabb(poly,pad=0):
    return (min(p[0] for p in poly)-pad,min(p[1] for p in poly)-pad,
            max(p[0] for p in poly)+pad,max(p[1] for p in poly)+pad)

def _overlap(a,b):return not (a[2]<b[0] or b[2]<a[0] or a[3]<b[1] or b[3]<a[1])

def _context(world):
    a=Crown()
    a.doc=deepcopy(world);a.doc["props"]=[]
    for r in world["roads"]:
        key=r["id"];pts=[(p["x"],p["y"]) for p in r["points"]]
        path=path_of(pts);a.paths[key]=path;a.roads_meta[key]=r
        elev=r.get("elevation",{});low,high=elev.get("start_layer",0),elev.get("end_layer",0)
        if low==high==0:a.surface_paths[key]=path
        if max(low,high)>=0:
            half=r["width"]*.575;edge=half+r.get("sidewalkWidth",0)
            for p,q in zip(path,path[1:]):
                p,q=tuple(p),tuple(q)
                for c in rect_cells((p,q),edge+5):a.road_grid[c].append((key,p,q,edge,half))
    # Index all authored props (including existing sidewalk ribbons).
    for p in world["props"]:a.install(deepcopy(p))
    for p in world["markers"]:
        a.clear_spaces.append(((p["x"],p["y"]),max(10,p.get("properties",{}).get("radius_m",0))))
    for race in world.get("races",[]):
        for p in race["points"]+[race["player_start"]]+race.get("enemy_starts",[]):
            if not p.get("road_layer",0):a.clear_spaces.append(((p["x"],p["y"]),15))
    # Preserve every existing lot's real nearest road throat. Don't move
    # either the lot or its associated named shop/marker. This mirrors the
    # original road-relative geometry of the city's shared parking planner.
    for p in world["props"]:
        if p["type"]!="parking":continue
        hull=shape(p);_,key,q=a.nearest_street(center(p))
        if not key:continue
        gap,entry,side=min((ds(q,s,t),closest(q,s,t),norm(sub(t,s))) for s,t in edges(hull))
        if gap>26:continue
        out=norm(sub(q,entry));across=perp(out);width=p.get("entranceWidth",8)*.5
        inside=sub(entry,mul(out,2));throat=(sub(inside,mul(across,width)),add(inside,mul(across,width)),
            add(q,mul(across,width)),sub(q,mul(across,width)))
        for c in rect_cells(throat,2):a.object_grid[c].append(("throat:"+p["id"],throat))
        a.access_lanes.append((q,entry,width+1.35))
    return a

def _portal(x,y,side,s):
    if side=="N":return (x+s,y),(0,1)
    if side=="S":return (x+s,y+210),(0,-1)
    if side=="W":return (x,y+s),(1,0)
    return (x+240,y+s),(-1,0)

def _clear_segment(a,p,q,objects,space,existing_roads,allow_old_boundary=False):
    bounds=_aabb((p,q),ROAD_MARGIN)
    for ident,h,b in objects:
        if _overlap(bounds,b) and poly_segment(h,p,q)<ROAD_MARGIN:return False
    for point,r in space:
        if ds(point,p,q)<r+ROAD_MARGIN:return False
    if not allow_old_boundary:
        for s,t,edge in existing_roads:
            # No unintended sub-parallel road footprint or internal alley
            # crossing; crossings with existing boundary at endpoints are
            # intentionally handled by the first/last short entry spans.
            if _overlap(bounds,_aabb((s,t),edge)) and sd(p,q,s,t)<edge+ROAD_MARGIN:
                return False
    return True

def _candidate(a,x,y):
    area=(x-20,y-20,x+260,y+230)
    h=((x,y),(x+240,y),(x+240,y+210),(x,y+210))
    objects=[]
    for key,poly in a.nearby(a.object_grid,h):
        b=_aabb(poly)
        if _overlap(b,area):objects.append((key,poly,b))
    spaces=[(p,r) for p,r in a.clear_spaces if x-30<=p[0]<=x+270 and y-30<=p[1]<=y+240]
    roads=[]
    for key,s,t,edge,half in a.nearby(a.road_grid,h):
        # Existing outer boundaries are deliberately excluded, since every
        # new endpoint is a real T-junction on their exact centerline.
        if ((abs(s[0]-x)<.01 and abs(t[0]-x)<.01) or (abs(s[0]-x-240)<.01 and abs(t[0]-x-240)<.01)
            or (abs(s[1]-y)<.01 and abs(t[1]-y)<.01) or (abs(s[1]-y-210)<.01 and abs(t[1]-y-210)<.01)):continue
        roads.append((s,t,edge))
    portals=[]
    for side in SIDES:
        length=240 if side in ("N","S") else 210
        for station in range(36,length-35,8):
            p,n=_portal(x,y,side,station);q=add(p,mul(n,32))
            if _clear_segment(a,p,q,objects,spaces,roads):
                portals.append((side,p,n,q))
    choices=[]
    for i,(s,p,n,q) in enumerate(portals):
        for t,r,m,v in portals[i+1:]:
            if s==t or math.dist(p,r)<142:continue
            opposite=(s,t) in (("N","S"),("E","W"))
            diagonal=abs(p[0]-r[0]) if s=="N" else abs(p[1]-r[1]) if s=="E" else math.dist(p,r)
            if opposite and diagonal<40:continue
            mid=mul(add(q,v),.5);d=norm(sub(v,q));normal=perp(d)
            for bend in (26,-26,13,-13,0):
                # Smooth S or offset curve: straight entry tangent, broad
                # curved interior, sensible opposite/adjacent street mouth.
                wobble=add(mid,mul(normal,bend))
                if not(x+30<=wobble[0]<=x+210 and y+30<=wobble[1]<=y+180):continue
                anchors=[p,q,wobble,v,r]
                path=path_of(anchors)
                if any(not (x-1<=z[0]<=x+241 and y-1<=z[1]<=y+211) for z in path):continue
                if all(_clear_segment(a,b,c,objects,spaces,roads) for b,c in zip(path,path[1:])):
                    score=math.dist(p,r)+abs(bend)*.6+diagonal*.2
                    choices.append((score,anchors))
    if not choices:return None
    return max(choices,key=lambda v:v[0])[1]

def _alley_crescents(a):
    # The dense downtown's existing attached façades fill the perimeter.
    # Re-use six authentic through-alleys as access to new internal
    # crescents instead of deleting or scattering those contiguous rows.
    # Each new pair of junctions is physically clear and at the alley's
    # exact centerline. This creates irregular inner plots.
    result=[]
    for road in list(a.doc["roads"]):
        if road["roadClass"]!="alley":continue
        p,q=road["points"][0],road["points"][-1]
        if p["x"]!=q["x"] or q["y"]-p["y"]!=210:continue
        cx=p["x"];y=p["y"];x=cx-120
        if (x,y) in PARKS:continue
        h=((x,y),(x+240,y),(x+240,y+210),(x,y+210))
        for side in (-1,1):
            objects=[(key,poly,_aabb(poly)) for key,poly in a.nearby(a.object_grid,h)]
            spaces=[(p,r) for p,r in a.clear_spaces if x-30<=p[0]<=x+270 and y-30<=p[1]<=y+240]
            old_roads=[]
            for key,s,t,edge,half in a.nearby(a.road_grid,h):
                if key!=road["id"]:old_roads.append((s,t,edge))
            options=[]
            for near_y in range(y+44,y+80,8):
                for far_y in range(y+130,y+175,8):
                    for reach in (78,67,56,45):
                        a0=(cx,near_y);a1=(cx+side*25,near_y)
                        bend=(cx+side*reach,(near_y+far_y)*.5+side*8)
                        a3=(cx+side*25,far_y);a4=(cx,far_y)
                        anchors=[a0,a1,bend,a3,a4]
                        path=path_of(anchors)
                        if all(_clear_segment(a,b,c,objects,spaces,old_roads) for b,c in zip(path,path[1:])):
                            options.append((reach+far_y-near_y,anchors))
            if not options:continue
            anchors=max(options,key=lambda z:z[0])[1]
            key=f"crown-v2-inner-{int(cx)}-{int(y)}-{side+1}"
            a.road(key,"Foundry Inner Crescent "+str(len(result)+1),anchors,"city",STREET,2,"asphalt",1.8,True)
            result.append((key,x,y))
    return result


def improve_city(world):
    """Return supplied source with organic interior streets and parcels."""
    if world.get("name")!="Crown Harbor" or (world["world"]["width"],world["world"]["height"])!=(4200,3000):
        raise ValueError("Crown Harbor V1 source required")
    if any(p["id"].startswith("prop-ch-v2-") for p in world["props"]):raise ValueError("City V2 already applied")
    original_road_count=len(world["roads"])
    next_road_id=max(int(r["id"].removeprefix("road-")) for r in world["roads"])+1
    a=_context(world)
    nprops=len(a.doc["props"])
    # Woven city network: alternate block directions, prioritizing near
    # downtown before less dense gardens while leaving whole formal parks.
    cells=[(x,y) for x in XS[:-1] for y in YS[:-1] if (x,y) not in PARKS]
    cells.sort(key=lambda p:(0 if 780<=p[0]<1740 else 1,(p[0]//240+p[1]//210)%2,p[1],p[0]))
    added=[]
    for x,y in cells:
        if len(added)>=MAX_NEW_ROADS:break
        anchors=_candidate(a,x,y)
        if not anchors:continue
        key=f"crown-v2-{x}-{y}"
        a.road(key,f"{['Garden Crescent','Foundry Curve','Market Crescent','Exchange Lane','Civic Link'][(x//240+y//210)%5]} {len(added)+1}",anchors,"city",STREET,2,"asphalt",1.8,True)
        # Existing source uses exact numeric road IDs; new source also
        # remains editable using stable prefixed IDs until finalizer.
        added.append((key,x,y))
    added.extend(_alley_crescents(a))
    # Build plausible street-facing parcels on the curved lanes: shops or
    # offices in the downtown, garden houses outside. Existing stock
    # dimensions are canonical in the Crown Author; front walks are genuine.
    # Allocate scarce geometry budget to the dense core first, not only
    # detached neighborhoods. Large canonical office/apartment footprints
    # are selected in the inner downtown before small residential houses.
    for key,x,y in sorted(added,key=lambda item:(0 if 780<=item[1]<1980 else 1,item[2],item[1])):
        path=a.paths[key];distance=0.;station=46.;count=0
        for s,t in zip(path,path[1:]):
            L=math.dist(s,t)
            if L<.01:continue
            u=norm(sub(t,s))
            while station<=distance+L:
                if len(a.doc["props"])-nprops>=MAX_NEW_PROPS:break
                q=add(s,mul(u,station-distance))
                if x+28<q[0]<x+212 and y+28<q[1]<y+182:
                    for sign in (-1,1):
                        n=mul(perp(u),sign)
                        palette=(("Office1","Office2","Office3","Apartment","Apartment2","CornerShop","Diner","Large Office") if 780<=x<1980 else HOUSES)
                        art=palette[(count+x//240+y//210)%len(palette)]
                        frontage_structure(a,f"v2-{key}-{count}-{sign}",art,q,n,STREET*.575+1.8,2.0,
                                           "Crown crescent "+art)
                    count+=1
                station+=29.
            distance+=L
    # The original editable source uses numeric IDs; all original IDs and
    # index ordering stay exact. This allows the ring/resort modules to
    # allocate subsequent IDs independently without reassigning old roads.
    for i,r in enumerate(a.doc["roads"][original_road_count:]):
        r["id"]=f"road-{next_road_id+i}"
    world.clear();world.update(a.doc)
    return world
