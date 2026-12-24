"""Crown Harbor: independently authored 4.2 × 3.0 km original-art world.

Native editable source, real connected graded roads, coherent parcels and
physical entrances. The existing author's primitive APIs are reused, never
Haven's map layout. No publication or activation is performed on import.
"""
from __future__ import annotations
import argparse,json,math,random
from collections import defaultdict,Counter
from pathlib import Path
from build_haven_reach import Author as Primitives,xy
from build_custom_test_world import path_of
from authored_map_import import EDITOR_PROP_STYLES as STYLES
from project_asset_catalog import catalog
from haven_attached_rows import FITS
from haven_uniform_buildings import polygon as fitted_polygon,FIT_DATA
from haven_parking_layout import polygon_rectangle,edges,poly_segment,poly_point,separated,closest,ds,sd,point_in,add,sub,mul,perp,dot,norm
import crown_harbor_north as north

ROOT=Path(__file__).resolve().parents[1]
W,H=4200,3000
SEED=726419
STREET=10.435
ARTERIAL=17.391
SERVICE=6.957
# One already-approved physical size per original image in both worlds.
CANONICAL={ "ConnectedBuilding1":(11,11),"ConnectedBuilding2":(11,11),"ConnectedBuilding3":(11,11),"ConnectedBuilding4":(11,11),"ConnectedBuilding5":(11,11),
    "House":(15,15),"House2":(15,15),"House3":(15,15),"House4":(15,15),"House5":(15,15),"House11":(15,15),"House15":(18,12),"CityHouse1":(15,15),
    "Skyscraper":(30,30),"Skyscraper2":(27,27),"Skyscraper4":(36,24),"Large Office":(17,17),"Office1":(26,26),"Office2":(26,26),"Office3":(17,17),"Apartment":(22,22),"Apartment2":(17.5,17.5),"Hotel":(21,21),"CornerShop":(15,15),"Diner":(15,15),
    "Warehouse":(30,30),"Service Garage":(26,26),"Garage2":(17.333,26),"Garage4":(23,15.333),"Garage6":(26,17.333),"Garage7":(32,21.333),"Garage8":(31,20.667),"Garage9":(30,20),"Garage10":(32,21.333),
    "Rivermark Gas Station":(23,23),"03_used_car_dealership":(35,17.5),"06_premium_dealership":(37,18.5),"Jewelry Store1":(20,20),"Bank2":(34,22.667),"PawnShop1":(20,20),"Convenience1":(22,11),"Convenience3":(22,11),"RacingPaddock":(32,16),"Barn1":(20,20),"FarmHouse1":(18,18),"FarmHouse2":(18,18),"Silo1":(17,17),"Silo2":(15,15)}
ATTACHED=tuple("ConnectedBuilding"+str(i) for i in range(1,6))
HOUSES=("House","House2","House3","House4","House5","House11","House15","CityHouse1")
SHOPS=("CornerShop","Diner","Apartment","Apartment2","Office1","Office2","Office3","Large Office")
TOWERS=("Skyscraper","Skyscraper2","Skyscraper4")
XS=[300,540,780,1020,1260,1500,1740,1980,2220,2460,2700]
YS=[900,1110,1320,1530,1740,1950,2160]
# Formal parks remain genuine uninterrupted green, no structures or lots.
PARKS={(1260,1530),(540,1740),(2220,1530),(1740,900),(300,1320)}
COAST=[(3900,900),(4030,1110),(4000,1320),(3860,1530),(3700,1740),(3540,1950),(3370,2160),(3170,2370),(2940,2580),(2700,2700)]
OCEAN=[(4200,1200),(4110,1370),(3970,1560),(3830,1760),(3670,1960),(3500,2190),(3280,2420),(3070,2590),(2790,2810),(2520,2900),(0,2900),(0,3000),(4200,3000)]
def center(p):return p["x"],p["y"]
def rectpts(x0,y0,x1,y1):return [(x0,y0),(x1,y0),(x1,y1),(x0,y1)]
def axis(angle):r=math.radians(angle);return (math.cos(r),math.sin(r))
def facing(front):return (math.degrees(math.atan2(front[1],front[0]))-90)%360
def rect_cells(poly,pad=0):
    for i in range(math.floor((min(p[0] for p in poly)-pad)/64),math.floor((max(p[0] for p in poly)+pad)/64)+1):
        for j in range(math.floor((min(p[1] for p in poly)-pad)/64),math.floor((max(p[1] for p in poly)+pad)/64)+1):yield i,j
def shape(p):
    if p.get("assetPath") in FIT_DATA:return fitted_polygon(p)
    w,h=p.get("assetSize",STYLES[p["type"]][1]);scale=p.get("scale",1)
    return polygon_rectangle(center(p),(w*scale*p.get("scaleX",1),h*scale*p.get("scaleY",1)),p.get("rotation",0))
def point_polygon_distance(poly,p):return poly_point(poly,p)

class Crown(Primitives):
    def __init__(self):
        self.rng=random.Random(SEED)
        self.doc={"format":"gdt.racing-world","version":2,"customMap":True,"name":"Crown Harbor","world":{"width":W,"height":H,"base":"grass","seed":SEED},"roads":[],"regions":[],"props":[],"markers":[],"races":[],"assets":[],"rain_intensity":0.0}
        self.art={Path(a["path"]).stem:a for a in catalog(ROOT) if a["path"].startswith("Map Building Assets/") and not a.get("hidden") and "/Skyline/" not in a["path"] and "/Breakwater/" not in a["path"]}
        self.paths={};self.surface_paths={};self.road_grid=defaultdict(list);self.object_grid=defaultdict(list);self.walk_grid=defaultdict(list)
        self.clear_spaces=[];self.access_lanes=[];self.roads_meta={};self.serial=0;self.walks=[];self.props_by={};self.row_seams=0;self.shop_links=0;self.lots=0;self.rejects=Counter()
    def road(self,key,name,anchors,kind="city",width=STREET,lanes=2,surface="asphalt",walk=2.4,rounded=False,elevation=None):
        if key in self.paths:raise ValueError("duplicate road "+key)
        r={"id":"road-"+key,"name":name,"points":[xy(p) for p in anchors],"roadClass":kind,"width":width,"lanes":lanes,"surface":surface,"shoulder":1.2,"sidewalkWidth":walk,"markings":surface in ("asphalt","concrete","track") and kind!="service","smooth":True,"junctionStyle":"rounded" if rounded else "square","drawOrder":2}
        if elevation:r["elevation"]={"start_layer":elevation[0],"end_layer":elevation[1]}
        self.doc["roads"].append(r);self.roads_meta[key]=r
        path=path_of(anchors);self.paths[key]=path
        if not elevation or elevation==(0,0):self.surface_paths[key]=path
        if not elevation or max(elevation)>=0:
            e=width*.575+walk
            for a,b in zip(path,path[1:]):
                a,b=tuple(a),tuple(b)
                for c in rect_cells((a,b),e+5):self.road_grid[c].append((key,a,b,e,width*.575))
    def race(self,key,*args,**kwargs):
        super().race(key,*args,**kwargs);r=self.doc["races"][-1];r["id"]="race-ch-"+key
        # Covered/surface grid layer is explicit, not inferred from visual z.
        layer=int(kwargs.get("road_layer",0))
        if layer:
            for p in [r["player_start"]]+r["enemy_starts"]:p["road_layer"]=layer
    def make(self,name,at,kind=None,art=None,size=None,scale=1,rotation=0,key=None):
        asset=self.art.get(art) if art else None
        if art and asset is None:raise ValueError("missing art "+str(art))
        kind=asset["type"] if asset else kind
        if kind is None:raise ValueError("missing kind")
        if asset:
            size=CANONICAL.get(art,size or asset.get("worldSize") or STYLES[kind][1]);scale=1 if art in CANONICAL else scale
        else:size=size or STYLES[kind][1]
        self.serial+=1
        p={"id":"prop-ch-"+(key or f"{self.serial:05d}"),"name":name,"type":kind,**xy(at),"rotation":round(rotation%360,3),"scale":round(scale,3),"assetSize":[round(size[0],3),round(size[1],3)]}
        if asset:
            p.update(assetId=asset["id"],assetPath=asset["path"],assetCollision=asset["collision"])
            if asset.get("region"):p["assetRegion"]=asset["region"]
        if kind=="parking":
            p.update(parkingOutline=[[-.5,-.5],[.5,-.5],[.5,.5],[-.5,.5]],occupancy=0,stallWidth=3.2,stallDirection="horizontal",entranceWidth=8)
        return p
    def nearby(self,grid,h):return set(v for c in rect_cells(h,2) for v in grid[c])
    def clear(self,h,margin=1.,roadclear=0,allow_sidewalk=False,water=False,ignore=(),check_spaces=True):
        if any(z[0]<5 or z[1]<5 or z[0]>W-5 or z[1]>H-5 for z in h):return False,"world edge"
        if not water and self.in_water(h):return False,"water"
        for key,a,b,e,half in self.nearby(self.road_grid,h):
            boundary=half if allow_sidewalk else e
            if poly_segment(h,a,b)<boundary+max(.35,margin)+roadclear:return False,"road edge"
        x0=min(q[0] for q in h);x1=max(q[0] for q in h);y0=min(q[1] for q in h);y1=max(q[1] for q in h)
        if check_spaces:
            for at,r in self.clear_spaces:
                pad=r+1
                if at[0]<x0-pad or at[0]>x1+pad or at[1]<y0-pad or at[1]>y1+pad:continue
                if poly_point(h,at)<pad:return False,"reserved marker/race"
        for a,b,w in self.access_lanes:
            pad=w+margin
            if max(a[0],b[0])<x0-pad or min(a[0],b[0])>x1+pad or max(a[1],b[1])<y0-pad or min(a[1],b[1])>y1+pad:continue
            if poly_segment(h,a,b)<pad:return False,"reserved driveway"
        for k,poly in self.nearby(self.object_grid,h):
            if k not in ignore and not separated(h,poly,margin):return False,"occupied parcel"
        for a,b,w in self.nearby(self.walk_grid,h):
            if poly_segment(h,a,b)<w+.25:return False,"walk"
        return True,""
    def in_water(self,h):
        # General nonconvex shoreline point test (the edge is monotone).
        def inside(p):
            x,y=p;hit=False
            for a,b in zip(OCEAN,OCEAN[1:]+OCEAN[:1]):
                if (a[1]>y)!=(b[1]>y) and x<(b[0]-a[0])*(y-a[1])/(b[1]-a[1])+a[0]:hit=not hit
            return hit
        return any(inside(p) for p in h)
    def install(self,p,h=None):
        h=h or shape(p);self.doc["props"].append(p);self.props_by[p["id"]]=p
        for c in rect_cells(h,2):self.object_grid[c].append((p["id"],h))
        return p
    def prop(self,name,p,kind=None,art=None,size=None,scale=1,rotation=0,strict=False,road_clearance=0):
        row=self.make(name,p,kind,art,size,scale,rotation)
        if row["type"]=="parking":return bool(self.install_parking(row,strict=strict))
        hull=shape(row);ok,reason=self.clear(hull,.5 if row["type"] in ("streetlight","sign") else 1.,road_clearance,allow_sidewalk=row["type"] in ("streetlight","sign"))
        if not ok:
            self.rejects[(row["type"],reason)]+=1
            if strict:raise ValueError((name,p,reason))
            return False
        self.install(row,hull);return True
    def nearest_street(self,pos):
        choices=[]
        for key,path in self.surface_paths.items():
            r=self.roads_meta[key]
            if r["roadClass"] in ("track","railway") or r["surface"] not in ("asphalt","concrete"):continue
            for a,b in zip(path,path[1:]):
                if math.dist(pos,a)>100 and math.dist(pos,b)>100:continue
                q=closest(pos,a,b);choices.append((math.dist(pos,q),key,q))
        return min(choices,default=(math.inf,"",(0,0)))
    def parking_at(self,key,name,foot,normal,size=(42,28),rotation=0,edge=None):
        _,r,_=self.nearest_street(foot)
        if not r:return None
        road=self.roads_meta[r]
        gap=max(road["width"]*.575+road["sidewalkWidth"]+1.,11.) if edge is None else edge
        pos=add(foot,mul(normal,gap+size[1]/2))
        p=self.make(name,pos,kind="parking",size=size,rotation=rotation,key=key)
        return self.install_parking(p)
    def install_parking(self,p,strict=False):
        hull=shape(p);ok,reason=self.clear(hull,1.)
        if not ok:
            if strict:raise ValueError((p["name"],reason))
            return None
        _,key,q=self.nearest_street(center(p))
        if not key:return None
        g,entry,side=min((ds(q,a,b),closest(q,a,b),norm(sub(b,a))) for a,b in edges(hull))
        outward=norm(sub(q,entry))
        if not 1<=g<=25.8 or abs(dot(outward,perp(side)))<.97:
            self.rejects["lot_access"]+=1;return None
        across=perp(outward);half=p["entranceWidth"]*.5;inside=sub(entry,mul(outward,2))
        throat=(sub(inside,mul(across,half)),add(inside,mul(across,half)),add(q,mul(across,half)),sub(q,mul(across,half)))
        if any(not separated(throat,h,1.) for _,h in self.nearby(self.object_grid,throat)):return None
        if any(poly_segment(throat,a,b)<w+.25 for a,b,w in self.nearby(self.walk_grid,throat)):return None
        for at,r in self.clear_spaces:
            if poly_point(throat,at)<r+1:return None
        self.install(p,hull);self.lots+=1;self.access_lanes.append((q,entry,half+1.35))
        for c in rect_cells(throat,2):self.object_grid[c].append(("throat:"+p["id"],throat))
        return p
    def sidewalk(self,key,name,path,width=1.8,ignore=(),reserve=True):
        if len(path)<2 or any(math.dist(a,b)<.505 for a,b in zip(path,path[1:])):return False
        for a,b in zip(path,path[1:]):
            for k,h in self.nearby(self.object_grid,(a,b)):
                if k not in ignore and poly_segment(h,a,b)<width*.56+.16:return False
            for k,s,t,e,half in self.nearby(self.road_grid,(a,b)):
                if sd(a,b,s,t)<half+width*.56-.04:return False
        mid=(sum(z[0] for z in path)/len(path),sum(z[1] for z in path)/len(path))
        p={"id":"prop-ch-walk-"+key,"name":name,"type":"sidewalk",**xy(mid),"rotation":0,"scale":1,"assetSize":[round(max(z[0] for z in path)-min(z[0] for z in path)+width,3),round(max(z[1] for z in path)-min(z[1] for z in path)+width,3)],"sidewalkWidth":width,"sidewalkPoints":[[round(z[0]-mid[0],3),round(z[1]-mid[1],3)] for z in path]}
        self.doc["props"].append(p);self.walks.append(p)
        if reserve:
            for a,b in zip(path,path[1:]):
                for c in rect_cells((a,b),width*.56+1):self.walk_grid[c].append((a,b,width*.56))
        return True

def roads(a):
    # Ten neighborhoods, actual connected cross-city grid and major axes.
    for i,x in enumerate(XS):
        name=("Crown Avenue" if x==1260 else "Exchange Parkway" if x==1980 else f"{['Alder','Brick','Market','Founders','Civic','Union','Meridian','Kingston','Willow','Seabrook','Harbor'][i]} Street")
        major=x in (1260,1980)
        a.road(f"city-v{x}",name,[(x,y) for y in YS],width=ARTERIAL if major else STREET,lanes=4 if major else 2,walk=2.8 if major else 2.4)
    names=("North Boulevard","Lantern Avenue","Civic Boulevard","Royal Exchange","Market Promenade","Marina Avenue","Dock Boulevard")
    for i,y in enumerate(YS):
        end=COAST[i][0]
        anchors=[(x,y) for x in XS]+[(x,y) for x in (3000,3300,3600) if x<end]+[(end,y)]
        major=y in (900,1530,2160)
        a.road(f"city-h{y}",names[i],anchors,width=ARTERIAL if major else STREET,lanes=4 if major else 2,walk=2.8 if major else 2.4)
    for x,top,bottom in ((3000,900,2160),(3300,1110,2160),(3600,1110,1740)):
        a.road(f"east-v{x}",{3000:"Eastgate Drive",3300:"Seabreeze Avenue",3600:"Ocean View Street"}[x],[(x,y) for y in YS if top<=y<=bottom],walk=2.)
    # Curving coastline, exact endpoint joins with each east-west street.
    for i,(p,q) in enumerate(zip(COAST,COAST[1:])):
        mid=mul(add(p,q),.5);delta=sub(q,p)
        # Gentle coastal bends with exact shared street endpoints.
        bend=add(mid,mul(norm(perp(delta)),8 if i%2 else -8))
        a.road(f"coast-{i}",f"Crown Ocean Drive {i+1}",[p,bend,q],"country",STREET,2,"asphalt",2.2,True)
    a.road("west-ring-n","West Crown Scenic Road",[(300,900),(180,980),(130,1150),(130,1320)],"highway",19.13,4,"asphalt",0,True)
    a.road("west-ring-m","West Crown Garden Drive",[(130,1320),(110,1530),(150,1740)],"highway",19.13,4,"asphalt",0,True)
    a.road("west-ring-s","West Crown Harbor Approach",[(150,1740),(140,1950),(200,2090),(300,2160)],"highway",19.13,4,"asphalt",0,True)
    a.road("west-link-a","Alder Garden Link",[(130,1320),(300,1320)],width=STREET)
    a.road("west-link-b","South Gardens Link",[(150,1740),(300,1740)],width=STREET)
    for x in (540,1020,1500,1980,2460,2700):
        a.road(f"port-v{x}",f"Freight Avenue {x}",[(x,2160),(x,2370),(x,2580)]+([(x,2760)] if x!=2700 else [(x,2700)]),"city",STREET,2,"asphalt",1.8)
    a.road("port-north","Docklands Freight Boulevard",[(x,2370) for x in (540,1020,1500,1980,2460,2700,3170)],"city",ARTERIAL,4,"asphalt",1.8)
    a.road("port-south","Harbor Loading Road",[(x,2580) for x in (540,1020,1500,1980,2460,2700,2940)],"city",ARTERIAL,4,"asphalt",1.5)
    a.road("port-quay","Crown Working Quay",[(x,2760) for x in (540,1020,1500,1980,2460)],"city",STREET,2,"asphalt",1.4)
    # True block-scale alleys: through, not random stubs.
    for x,y in [(780,1110),(1020,1320),(1500,1320),(1740,1740),(2220,1320),(300,1950)]:
        a.road(f"alley-{x}-{y}",f"{x} Service Alley",[(x+120,y),(x+120,y+210)],"alley",SERVICE,2,"asphalt",.5)
    # Open industrial drifting yard, hidden scoring route remains connected.
    a.road("drift-west","Harbor Drift West Gate",[(1980,2680),(2070,2680)],"service",10.435,2,"asphalt",0,True);a.doc["roads"][-1]["drawOrder"]=-5
    a.road("drift-east","Harbor Drift East Gate",[(2460,2680),(2390,2680)],"service",10.435,2,"asphalt",0,True);a.doc["roads"][-1]["drawOrder"]=-5
    a.road("drift-course","Crown Harbor Container Freestyle",[(2070,2680),(2100,2650),(2160,2648),(2210,2670),(2280,2650),(2340,2655),(2390,2680),(2370,2720),(2300,2730),(2230,2705),(2160,2730),(2100,2720),(2070,2680)],"service",14,2,"asphalt",0,True)
    a.doc["roads"][-1].update(drawOrder=-5,markings=False,trafficEnabled=False,shoulder=0)
    north.roads(a)

def terrain(a):
    a.region("bay","Crown Bay","ocean",OCEAN,0)
    a.region("ocean-beach","Crown Beach sand","beach",[(4200,1150),(4060,1330),(3920,1530),(3780,1730),(3620,1930),(3450,2160),(3230,2390),(3020,2560),(2790,2780),(2790,2810),(3070,2590),(3280,2420),(3500,2190),(3670,1960),(3830,1760),(3970,1560),(4110,1370),(4200,1200)],-1)
    a.rect("city","Crown Harbor central city","city",272,870,2728,2180,-3)
    a.region("resort","East Shore resort neighborhoods","grass",[(2700,930),(3880,930),(3970,1130),(3930,1320),(3760,1540),(3600,1740),(3430,1950),(3220,2160),(2700,2160)],-3)
    a.region("coast-promenade","Crown coastal pedestrian precinct","city",[(3915,1110),(3960,1320),(3820,1530),(3660,1740),(3500,1950),(3330,2160),(3130,2370),(2890,2580),(2810,2620),(2920,2630),(3240,2390),(3420,2180),(3590,1980),(3760,1760),(3920,1550),(4070,1340),(4075,1110)],-2)
    a.rect("harbor","Crown industrial harbor","asphalt",510,2220,2735,2790,-3)
    a.rect("container-yard","Crown Harbor drift yard asphalt","asphalt",2040,2624,2418,2748,-2)
    # Paint only short entrance seams to match the existing free-drive
    # asphalt, with real curb cuts at the connected public road.
    a.rect("drift-west-mouth","Freestyle yard west apron","asphalt",1987,2670,2052,2690,1)
    a.rect("drift-east-mouth","Freestyle yard east apron","asphalt",2400,2670,2453,2690,1)
    for i,x in enumerate((580,1055,1535)):
        a.rect(f"port-cargo-{i}","Working harbor storage yard","gravel",x,2610,x+365,2725,-2)
    # Formal centrally located parks have green interiors, real walkways
    # and no buildings/parking on them.
    for x,y in sorted(PARKS):
        a.rect(f"park-{x}-{y}",("Royal Crown Square" if x==1260 else "Crown neighborhood green"),"grass",x+12,y+12,x+228,y+198,-2)
        a.rect(f"parkwalk-v-{x}-{y}","Park pedestrian cross path","city",x+115,y+12,x+125,y+198,-1)
        a.rect(f"parkwalk-h-{x}-{y}","Park pedestrian cross path","city",x+12,y+100,x+228,y+110,-1)
    for x in XS[:-1]:
        for y in YS[:-1]:
            if (x,y) in PARKS:continue
            residential=(x<780 or x>=1980) and (x,y) not in ((540,900),(2220,1320))
            if residential:a.rect(f"garden-{x}-{y}","Residential garden block","grass",x+12,y+12,x+228,y+198,-2)
            else:a.rect(f"court-{x}-{y}","Urban landscaped interior","city",x+58,y+60,x+182,y+150,-2)
    # Marina's working quay remains on land; the actual boats will sit on
    # the water side of the separate shoreline polygon.
    a.region("marina-quay","Crown Marina quay","asphalt",[(3100,2370),(3170,2370),(3250,2420),(3190,2495),(3090,2480),(3010,2410)],-1)
    north.terrain(a)

def site(a,key,name,art,foot,normal=(0,1),lot_size=(46,28),kind=None,marker_key=None,info=None):
    """One real road-relative lot, fitted front, matching walking approach."""
    t=perp(normal);rot=math.degrees(math.atan2(t[1],t[0]))
    # Park frontage is along u/road tangent; actual nearest road selected.
    lot=a.parking_at(f"lot-{key}",name+" customer / staff parking",foot,normal,lot_size,rot,edge=17.)
    if not lot:raise ValueError("mandatory site lot failed "+key)
    asset=a.art[art];w,h=CANONICAL.get(art,tuple(asset.get("worldSize",STYLES[asset["type"]][1])))
    front=mul(normal,-1);theta=facing(front);localfit=FIT_DATA.get(asset["path"],{}).get("fit",[-.5,.5,-.5,.5])
    # Lot backs onto the actual fitted facade; independent true door line.
    lot_back=add(center(lot),mul(normal,lot_size[1]/2))
    door=add(lot_back,mul(normal,2.9))
    at=add(door,mul(normal,h*localfit[3]))
    p=a.make(name,at,art=art,rotation=theta,key="site-"+key)
    ok,reason=a.clear(shape(p),.9)
    if not ok:raise ValueError(("mandatory site shop",key,reason,at))
    a.install(p)
    path=[lot_back,sub(door,mul(normal,1.06))]
    if not a.sidewalk("site-"+key,name+" parking entry",path,1.8,ignore=(p["id"],lot["id"])):raise ValueError("mandatory shop walking link "+key)
    a.shop_links+=1
    if kind:a.marker(marker_key or "crown-"+key,name,kind,center(lot),rotation=facing(normal),reserve=12,**(info or {}))
    return p,lot

def events(a):
    a.marker("crown-spawn","Crown Harbor Arrival","player_spawn",(710,900),90,reserve=11)
    site(a,"founders-garage","Crown Starter Garage","Garage2",(660,900),kind="garage",marker_key="crown-home",
         info={"garage_default":True,"garage_tier":"starter","radius_m":16})
    site(a,"starter-dealer","Alder Used Autos","03_used_car_dealership",(420,1110),kind="dealership",info={"radius_m":20,"dealer_inventory":["ford-fiesta","ford-focus","dodge-dart","mazda-rx-8","infiniti-g35","honda-prelude"]})
    site(a,"north-fuel","Crown North Fuel","Rivermark Gas Station",(420,900),kind="fuel",info={"radius_m":15})
    site(a,"market-contact","Market Dispatch","CornerShop",(855,1110),kind="contract_contact",marker_key="crown-market-contact",
         info={"contact_style":"business","contact_role":"Local courier and contract coordinator","contact_greeting":"Take a job, meet at the marked site, and return to dispatch.","radius_m":16,"offers":[
            {"id":"crown_courier","title":"Cross-town delivery","kind":"courier","description":"Deliver a package to Crown Freight Dispatch.","difficulty":"rookie","destination_marker_id":"marker-crown-market-drop","cash":850,"player_xp":100,"car_xp":100,"time_limit_seconds":240,"repeatable":True},
            *[{"id":"crown_"+tier,"title":name,"kind":"robbery","robbery_tier":tier,"difficulty":difficulty,"description":"Complete the in-game site challenge and return to dispatch.","robbery_marker_id":"marker-crown-"+target,"destination_marker_id":"marker-crown-market-drop","repeatable":True,**({"robbery_marker_ids":["marker-crown-convenience","marker-crown-coast-convenience"]} if tier=="convenience" else {"robbery_marker_ids":["marker-crown-port-warehouse","marker-crown-south-warehouse"]} if tier=="warehouse" else {})}
            for tier,name,difficulty,target in [
                ("convenience","Convenience Store Robbery","rookie","convenience"),
                ("pawn","Pawn Shop Robbery","amateur","pawn"),
                ("jewelry","Jewelry Store Heist","pro","jewelry"),
                ("warehouse","Warehouse Heist","elite","port-warehouse"),
                ("bank","Bank Heist","elite","bank")]] ]})
    site(a,"convenience","Royal Convenience","Convenience1",(1380,1110),kind="robbery_target",marker_key="crown-convenience")
    site(a,"market-drop","Crown Freight Dispatch","Office2",(1860,1110),kind="contract_dropoff",marker_key="crown-market-drop")
    site(a,"jewelry","Royal Crown Jewelers","Jewelry Store1",(1080,1320),kind="robbery_target",marker_key="crown-jewelry")
    site(a,"pawn","Meridian Pawn Shop","PawnShop1",(1560,1320),kind="robbery_target",marker_key="crown-pawn")
    site(a,"bank","Royal Exchange Bank","Bank2",(1380,1740),kind="robbery_target",marker_key="crown-bank")
    site(a,"performance","Crown Performance Garage","Garage6",(1620,1740),kind="garage",marker_key="crown-performance",info={"garage_requires_purchase":True,"garage_price":15000,"garage_required_level":5,"garage_tier":"performance","radius_m":16})
    site(a,"premium","Kingston Motors","06_premium_dealership",(2100,1320),kind="dealership",info={"radius_m":20,"dealer_inventory":["ford-mustang-1965","ford-mustang-boss-302","dodge-viper","ariel-atom-500","ariel-nomad"]})
    site(a,"station","Crown Station","Large Office",(1140,1950),marker_key=None)
    a.marker("crown-arrest","Crown Station","arrested_spawn",(1140,1950),90,reserve=5)
    site(a,"port-garage","Dockworks Garage","Garage8",(780,2370),kind="garage",marker_key="crown-port-garage",info={"garage_requires_purchase":True,"garage_price":6000,"garage_required_level":3,"garage_tier":"street","radius_m":15})
    site(a,"port-warehouse","Crown Cargo Warehouse","Warehouse",(1260,2370),kind="robbery_target",marker_key="crown-port-warehouse")
    site(a,"port-fuel","Crown Dock Fuel","Rivermark Gas Station",(1740,2370),kind="fuel",info={"radius_m":15})
    site(a,"south-warehouse","South Quay Cargo Warehouse","Warehouse",(1740,2580),kind="robbery_target",marker_key="crown-south-warehouse")
    site(a,"coast-convenience","Seabreeze Convenience","Convenience3",(3150,1530),kind="robbery_target",marker_key="crown-coast-convenience")
    site(a,"beach-hotel","Ocean View Hotel","Hotel",(3450,1530),lot_size=(52,28))
    site(a,"beach-pavilion","Crown Beach Pavilion","Waterfront Pavilion",(3450,1950),lot_size=(42,28))
    site(a,"marina-pavilion","Crown Marina Pavilion","Waterfront Pavilion",(3060,2370),lot_size=(42,28))
    site(a,"east-fuel","Seabreeze Fuel","Rivermark Gas Station",(2850,1320),kind="fuel",info={"radius_m":15})
    site(a,"marina-contact","Marina Freight Office","Office2",(3030,2370),normal=(0,-1),kind="contract_contact",marker_key="crown-marina-contact",info={"contact_style":"mechanic","contact_role":"Marina courier coordinator","offers":[{"id":"crown_parts_run","title":"Coastal delivery","kind":"courier","description":"Bring a parts package to the Crown Freight Dispatch office.","difficulty":"amateur","destination_marker_id":"marker-crown-market-drop","cash":1600,"player_xp":180,"car_xp":180,"required_player_level":3,"time_limit_seconds":280,"repeatable":True}]})
    # Starter and career event sites now hold their own real car-clear
    # parking markers, no disconnected distant kiosk or faux garage.
    for key,p in [("city-west",(420,1320)),("city-north",(900,900)),("city-center",(1380,1530)),("city-south",(1620,2160)),("east",(2850,1530)),("coast",(3450,1950)),("port",(1140,2370)),("freight",(2100,2580)),("coast-north",(3850,1110)),("north-link",(2550,900))]:
        a.marker("crown-traffic-"+key,"Crown traffic "+key,"traffic_spawn",p,90,reserve=4,traffic_weight=5)
    for key,p in [("downtown",(1140,1530)),("harbor",(1380,2580)),("ocean",(3480,1950)),("north",(2550,900)),("marina",(2920,2370))]:
        a.marker("crown-travel-"+key,"Crown "+key.title()+" travel","fast_travel",p,90,reserve=8)
    # Flat native ordinary races. Straight and clear grid preceding first
    # gate; circuit passes actual junction centerlines, not arbitrary dots.
    a.race("downtown-circuit","Royal Exchange Circuit",[(880,1320),(1020,1320),(1260,1320),(1260,1530),(1260,1740),(1020,1740),(780,1740),(780,1530),(780,1320)],"rookie",rivals=3,laps=2,level=1,cash=1800,xp=180,grade="E")
    a.race("harbor-sprint","Docklands Freight Sprint",[(680,2370),(900,2370),(1200,2370),(1500,2370),(1800,2370),(2100,2370),(2450,2370)],"rookie",rivals=3,level=1,cash=1700,xp=160,grade="E")
    a.race("coastal-sprint","Ocean Boulevard Sprint",[(2850,1740),(3100,1740),(3450,1740),(3700,1740)]+[tuple(a.checkpoint(f"coast-{i}",COAST[i+1])) for i in (4,5,6)],"amateur",rivals=2,level=3,cash=2600,xp=260,grade="D")
    a.race("west-tour","West Garden Time Trial",[tuple(a.checkpoint("west-ring-n",(200,960))),tuple(a.checkpoint("west-ring-n",(130,1150))),(130,1320),tuple(a.checkpoint("west-ring-m",(110,1530))),(150,1740),tuple(a.checkpoint("west-ring-s",(140,1950))),(300,2160)],"amateur",level=2,cash=2000,xp=220,focus="tires",grade="D",time_limit=130)
    gates=north._gates(a.paths["drift-course"],(2160,2648),45)
    a.race("container-drift","Crown Quay Container Freestyle",gates,"rookie",laps=2,cash=1400,xp=160,focus="drift",grade="E")
    a.doc["races"][-1].update(competition="drift",drift_from=0,drift_to=100,drift_goal=700)
    north.events(a)
    a.forecourts()
    # Approach regions sit under road and prop artwork, not higher positive
    # art bands that could obscure actual scenery.
    for r in a.doc["regions"]:
        if r["id"].startswith("region-approach-"):r["drawOrder"]=-1

def faces(x0,y0,x1,y1):
    return [(f"north",(x0,y0),(x1,y0),(0,1)),(f"south",(x0,y1),(x1,y1),(0,-1)),(f"west",(x0,y0),(x0,y1),(1,0)),(f"east",(x1,y0),(x1,y1),(-1,0))]

def frontage_structure(a,key,art,q,normal,road_edge,margin=1.5,name=None):
    asset=a.art[art];w,h=CANONICAL.get(art,tuple(asset.get("worldSize",STYLES[asset["type"]][1])))
    front=mul(normal,-1);theta=facing(front)
    fit=FIT_DATA.get(asset["path"],{}).get("fit",[-.5,.5,-.5,.5])
    at=add(q,mul(normal,road_edge+margin+h*fit[3]))
    p=a.make(name or art,at,art=art,rotation=theta,key=key);hull=shape(p)
    ok,_=a.clear(hull,1.0)
    if not ok:return False
    # A real door path reaches from the actual frontage to the street's
    # sidewalk, not through a neighbor or into a traffic lane.
    s=add(q,mul(normal,road_edge-.35));t=add(q,mul(normal,road_edge+margin-1.06))
    if not a.sidewalk(key,p["name"]+" front walk",[s,t],1.8):return False
    a.install(p,hull);return True

def attached_row(a,key,q,normal,road_edge,count,tangent,phase):
    front=mul(normal,-1);angle=facing(front);u=axis(angle)
    # Align actual local x with the positive authored progression.  Tight
    # original alpha side seams remain genuine solid building walls.
    if dot(u,tangent)<0:tangent=mul(tangent,-1)
    members=[];cursor=0.
    for i in range(count):
        art=ATTACHED[(i+phase)%len(ATTACHED)];f=FITS[art];w,h=CANONICAL[art]
        along=cursor-f[4]*w;cursor+=(f[5]-f[4])*w-.012
        at=add(add(q,mul(tangent,along)),mul(normal,road_edge+1+h*.5))
        p=a.make("Crown attached storefront "+art,at,art=art,rotation=angle,key=f"row-{key}-{i}")
        hull=shape(p);ok,_=a.clear(hull,.8)
        if not ok:return False
        members.append((p,hull))
    if len(members)<3:return False
    # Ribbon lies entirely in the 1m front setback and overlaps the
    # original public sidewalk without a copied per-building draw call.
    s=add(add(q,mul(tangent,1.2)),mul(normal,road_edge-.15))
    t=add(add(q,mul(tangent,cursor-1.2)),mul(normal,road_edge-.15))
    if not a.sidewalk("row-"+key,"Shared storefront sidewalk",[s,t],2.25):return False
    for p,h in members:a.install(p,h)
    a.row_seams+=len(members)-1;return True

def block_parking(a,x,y,key):
    # Genuine shared parking in alternating commercial blocks; frontage
    # lanes and driveways are reserved before lining up the city shop rows.
    for side,foot,n,rot in [("south",(x+120,y+210),(0,-1),0),("north",(x+120,y),(0,1),0),("west",(x,y+105),(1,0),90)]:
        lot=a.parking_at("shared-"+key,key+" shared block parking",foot,n,(44,28),rot)
        if lot:return lot
    return None

def block_scenery(a,x,y,index):
    key=f"{x}-{y}"
    if (x,y) in PARKS:
        # Formal parks retain whole green parcel and four tree-bordered
        # quadrants, crossed only by designed pedestrian paths.
        for k,at in enumerate([(x+40,y+40),(x+80,y+40),(x+160,y+40),(x+200,y+40),(x+40,y+78),(x+200,y+78),(x+40,y+135),(x+200,y+135),(x+40,y+170),(x+80,y+170),(x+160,y+170),(x+200,y+170)]):
            a.prop("Park oak",at,kind="oak",scale=1.15)
        for at in [(x+82,y+82),(x+158,y+82),(x+82,y+128),(x+158,y+128)]:
            a.prop("Park planter",at,kind="planter",scale=1.4)
        return
    residential=(x<780 or x>=1980) and (x,y) not in ((540,900),(2220,1320))
    downtown=(780<=x<1740 and 1110<=y<1950)
    # Every third mixed-use block gets actual shared rear/side parking.
    if not residential:block_parking(a,x,y,key)
    # Larger offices/towers directly address the main street, leaving
    # original narrow attached storefront variants in cohesive side rows.
    for side,p0,p1,n in faces(x,y,x+240,y+210):
        tangent=norm(sub(p1,p0));length=math.dist(p0,p1)
        candidate_road=f"city-h{int(p0[1])}" if side in ("north","south") else f"city-v{int(p0[0])}"
        r=a.roads_meta[candidate_road];edge=r["width"]*.575+r["sidewalkWidth"]
        if residential:
            for j,st in enumerate(range(28,int(length)-25,36)):
                q=add(p0,mul(tangent,st));art=HOUSES[(index*3+j+len(side))%len(HOUSES)]
                if frontage_structure(a,f"house-{key}-{side}-{j}",art,q,n,edge,2.5,"Crown garden house"):
                    if j%3==0 and side=="north":
                        a.parking_at(f"drive-{key}-{j}","Private driveway",add(q,mul(tangent,17.5)),n,(14,11),math.degrees(math.atan2(tangent[1],tangent[0])),edge=edge+1.2)
            continue
        # Distinct commercial blocks varied by district and face, not a
        # monotonous unbroken tile. Core tower slots directly face streets.
        if downtown and side in ("north","east"):
            for j,st in enumerate((42,125,190) if length>=240 else (42,113,168)):
                art=TOWERS[(index+j)%len(TOWERS)] if j!=1 else ("Office1" if index%2 else "Office2")
                frontage_structure(a,f"tower-{key}-{side}-{j}",art,add(p0,mul(tangent,st)),n,edge,1.8,"Crown downtown "+art)
        # Distinct mixed-use blocks: primary streets have long attached
        # storefronts, side streets have larger freestanding shops and
        # office/apartment facades, preventing a repetitive sea of row art.
        if not downtown and side in ("west","east"):
            for j,st in enumerate(range(32,int(length)-25,37)):
                art=SHOPS[(index*3+j+len(side))%len(SHOPS)]
                frontage_structure(a,f"mix-side-{key}-{side}-{j}",art,add(p0,mul(tangent,st)),n,edge,1.8)
            continue
        # Long, genuinely abutting rows on remaining clear street stretches.
        # Reserve curb cuts, buildings and junction clearances through the
        # same native-size geometry index. Use a sequence of real groups.
        st=24
        while st<length-30:
            angle=facing(mul(n,-1));u=axis(angle)
            phase=(index+round(st/11)+len(side))%5
            done=False
            for count in (15,12,9,6,4,3):
                row_length=sum((FITS[ATTACHED[(i+phase)%5]][5]-FITS[ATTACHED[(i+phase)%5]][4])*11 for i in range(count))
                if st+row_length>length-22:continue
                base=add(p0,mul(tangent,st))
                if dot(u,tangent)<0:base=add(base,mul(tangent,row_length))
                if attached_row(a,f"{key}-{side}-{st}-{count}",base,n,edge,count,tangent,phase):
                    st+=int(math.ceil(row_length))+9;done=True;break
            if not done:st+=10
        # Freestanding corner shops/office/cafés complement attached strips.
        if not downtown and side=="west":
            for j,st in enumerate((48,150)):
                art=SHOPS[(index+j)%len(SHOPS)]
                frontage_structure(a,f"mix-{key}-{j}",art,add(p0,mul(tangent,st)),n,edge,1.3)
    # Intentional landscaped courtyards rather than random standalone
    # buildings lost in the middle of the block.
    for at in [(x+65,y+65),(x+175,y+65),(x+65,y+145),(x+175,y+145)]:
        a.prop("Crown block tree",at,kind="oak",scale=.85 if not residential else 1.05)
    if residential:
        for at in [(x+75,y+105),(x+165,y+105)]:
            a.prop("Garden shade tree",at,kind="oak",scale=1.25)
    else:
        a.prop("Commercial courtyard planter",(x+120,y+105),kind="planter",scale=1.6)

def streetscape(a):
    for i,x in enumerate(XS[:-1]):
        for j,y in enumerate(YS[:-1]):block_scenery(a,x,y,i*6+j)
    # Real visible coast-facing neighborhoods: regular frontage with an
    # inland green court, not empty grass between the city and beachfront.
    for i,x in enumerate((2700,3000,3300)):
        for j,y in enumerate((1110,1320,1530,1740,1950)):
            if x==3300 and y>=1740:continue
            x1=x+300;y1=y+210
            for side,p0,p1,n in faces(x,y,x1,y1):
                tangent=norm(sub(p1,p0));length=math.dist(p0,p1)
                rkey=f"city-h{int(p0[1])}" if side in ("north","south") else f"east-v{int(p0[0])}" if p0[0]!=2700 else "city-v2700"
                if rkey not in a.roads_meta:continue
                road=a.roads_meta[rkey]
                for k,st in enumerate(range(32,int(length)-20,38)):
                    art=HOUSES[(i+j+k)%len(HOUSES)] if i==0 or j%2 else ("Hotel" if k%3==0 else "CornerShop")
                    q=add(p0,mul(tangent,st))
                    if a.in_water(polygon_rectangle(q,(25,25))):continue
                    frontage_structure(a,f"east-{x}-{y}-{side}-{k}",art,q,n,road["width"]*.575+road["sidewalkWidth"],2.2,"Seabreeze "+art)
            for p in [(x+85,y+82),(x+215,y+82),(x+85,y+142),(x+215,y+142)]:a.prop("Seabreeze palm grove",p,kind="palm",scale=1.2)
    # Lamps remain beyond pavement and outside all actual driveways.
    for key,r in list(a.roads_meta.items()):
        if not key.startswith(("city-","east-","port-","coast-","west-")) or r["sidewalkWidth"]<=0:continue
        path=a.paths[key];distance=0.;next_station=65.
        for s,t in zip(path,path[1:]):
            L=math.dist(s,t)
            if L<.01:continue
            u=norm(sub(t,s))
            while next_station<=distance+L:
                if next_station>=distance:
                    q=add(s,mul(u,next_station-distance));edge=r["width"]*.575+r["sidewalkWidth"]*.68
                    for sign in (-1,1):a.prop("Crown streetlight",add(q,mul(perp(u),sign*edge)),kind="streetlight")
                next_station+=145.
            distance+=L

def harbor(a):
    # Working freight district: facing the actual street, shared staff lots,
    # real loading yards and deliberately grouped freight, not random boxes.
    for x in (540,1020,1500,1980,2460):
        x1=min(2700,x+(480 if x!=2460 else 240))
        for y0,y1 in ((2370,2580),(2580,2760)):
            if x==1980 and y0==2580:continue
            for side,p0,p1,n in faces(x,y0,x1,y1):
                if side in ("east","west"):continue
                tangent=norm(sub(p1,p0));length=math.dist(p0,p1);edge=10+1.8
                for j,st in enumerate(range(46,int(length)-38,68)):
                    art=("Warehouse","Garage10","Warehouse","Service Garage","Office2")[(j+int(x/100)+int(y0/100))%5]
                    frontage_structure(a,f"port-{x}-{y0}-{side}-{j}",art,add(p0,mul(tangent,st)),n,edge,3.5,"Crown dockland "+art)
            # Staff parking on the side of the actual warehouse block.
            for shift in (-72,72):
                q=(x+(x1-x)*.5+shift,y1)
                a.parking_at(f"port-shared-{x}-{y0}-{shift}","Warehouse staff and loading parking",q,(0,-1),(50,28),0)
    colors=["Blue","Orange","Grey","Red","Purple","Green","Yellow"]
    pallets=["Export Crates","Freight Pallets","Wooden Crates","Oil Drums"]
    for yard,x0 in enumerate((580,1055,1535)):
        # Four orderly banks of genuine cargo storage with broad access
        # lanes separating groups and no spill onto the public streets.
        for row,y in enumerate((2650,2661,2695,2706)):
            for col,x in enumerate(range(x0+22,x0+344,22)):
                name=colors[(yard*3+row+col)%len(colors)]+" Shipping Container"
                if name in a.art:a.prop("Working port stacked cargo row",(x,y),art=name,size=(19.2,6.4),rotation=0)
        for z,x in enumerate(range(x0+30,x0+320,50)):
            art=pallets[z%len(pallets)]
            if art in a.art:a.prop("Dock loading freight supplies",(x,2630),art=art,size=(4,4))
    # Fitted visual container strips around selected drift-yard areas. A
    # long open middle and eastern pocket remain completely freestyle;
    # no race kerbs/paint are visible because the hidden route is under
    # the continuous asphalt pad. Clear entries at both ends.
    fit_ratio={"Blue":14.47956/19.2,"Orange":16.83094/19.2,"Grey":16.53923/19.2,"Purple":16.62762/19.2,"Red":14.80663/19.2,"Green":14.88619/19.2,"Yellow":16.5/19.2}
    chains=[
        ((2088,2633),0,4),((2188,2634),-8,3),((2323,2634),16,3),
        ((2090,2740),-8,4),((2210,2740),0,4),((2350,2740),8,3),
    ]
    for chain,(start,angle,count) in enumerate(chains):
        u=axis(angle);cursor=tuple(start);members=[]
        for j in range(count):
            color=colors[(chain*3+j)%len(colors)];art=color+" Shipping Container"
            if art not in a.art:continue
            length=19.2*fit_ratio[color];at=add(cursor,mul(u,length/2));cursor=add(cursor,mul(u,length-.025))
            p=a.make("Freestyle container boundary "+str(chain),at,art=art,size=(19.2,6.4),rotation=angle,key=f"drift-wall-{chain}-{j}")
            hull=polygon_rectangle(at,(length,5.25),angle)
            ok,_=a.clear(hull,1.,roadclear=2.5)
            if ok:members.append((p,hull))
        for p,h in members:a.install(p,h)
    # Independent paired obstacles to orbit, with wide free lines around.
    for pod,(x,y,angle) in enumerate(((2195,2685,20),(2295,2690,-22))):
        u=axis(angle);n=perp(u);members=[]
        for i in range(2):
            at=add((x,y),mul(n,(i-.5)*5.3));color=colors[(pod*2+i+2)%len(colors)]
            p=a.make("Freestyle paired cargo island",at,art=color+" Shipping Container",size=(19.2,6.4),rotation=angle,key=f"drift-pod-{pod}-{i}")
            h=polygon_rectangle(at,(19.2*fit_ratio[color],5.2),angle)
            ok,_=a.clear(h,1.,roadclear=3.)
            if ok:members.append((p,h))
        if len(members)==2:
            for p,h in members:a.install(p,h)
    for x in (2057,2175,2285,2403):
        for y in (2631,2741):a.prop("Harbor freestyle light",(x,y),kind="streetlight",scale=1.25)
    # These solid harbor cranes sit on actual quay land, away from roadway.
    for i,x in enumerate((700,1170,1690,2340)):
        a.prop("Crown working quayside crane",(x,2820),art="Quayside Crane",rotation=0)
    for x in (610,810,1020,1250,1440,1630,1810,2050,2260,2460):
        a.prop("Port quay light",(x,2805),kind="streetlight")

def seafront(a):
    # Original-style waterfront palms and landmark coastal cafés along the
    # genuine diagonal shoreline, leaving its sandy surface free of solids.
    for i,(p,q) in enumerate(zip(COAST[1:],COAST[2:])):
        u=norm(sub(q,p));n=perp(u);L=math.dist(p,q)
        for st in range(28,int(L)-18,32):
            at=add(p,mul(u,st));toward_water=n
            test=add(at,mul(n,120))
            if not a.in_water(polygon_rectangle(test,(12,12))):toward_water=mul(n,-1)
            palm=add(at,mul(toward_water,22))
            a.prop("Crown beach avenue palm",palm,kind="palm",scale=1.25)
            if st%64<32:
                a.prop("Beach promenade lamp",add(at,mul(toward_water,14)),kind="streetlight")
        if i%2==0:
            # Coastal public parking beside the road with actual throat.
            foot=tuple(a.checkpoint(f"coast-{i+1}",mul(add(p,q),.5)))
            away=mul(toward_water,-1)
            a.parking_at(f"beach-visitor-{i}","Beach visitor parking",foot,away,(42,26),math.degrees(math.atan2(u[1],u[0])))
    # A purposeful marina with piers and actual opaque original-style
    # watercraft. These yachts are non-solid and placed entirely at sea.
    for i,y in enumerate((2415,2455,2495)):
        p=a.make("Marina finger dock",(3310-(y-2415)*.7,y),kind="dock",size=(6,65),rotation=90,key=f"marina-dock-{i}")
        if a.clear(shape(p),.8,water=True)[0]:a.install(p)
        for j in range(3):
            at=(3340-(y-2415)*.7+j*15,y+12)
            yacht=a.make("Marina moored yacht",at,art="Marina Yacht",rotation=90,key=f"marina-yacht-{i}-{j}")
            if a.in_water(shape(yacht)) and a.clear(shape(yacht),.8,water=True)[0]:a.install(yacht)
    # Green outer neighborhoods and residual open land get deliberate
    # sparse groves, not millions of objects or an empty blank map.
    for x0,y0,x1,y1 in ((160,940,275,2110),(2800,1000,2980,1270),(2730,1750,2960,2160),(2750,2200,3010,2350),(120,2200,470,2760)):
        for y in range(y0+30,y1-10,43):
            for x in range(x0+22,x1-10,47):
                if a.rng.random()<.28:continue
                at=(x+a.rng.uniform(-9,9),y+a.rng.uniform(-9,9))
                a.prop("Crown coastal grove",at,kind="oak" if x<2800 else "palm",scale=a.rng.uniform(.8,1.3))

def relief(a):
    # Appearance-only height surface; the authentic tunnel/road layer
    # transitions remain exactly authored by the northern module.
    n=129;values=[]
    for j in range(n):
        y=j*H/(n-1)
        for i in range(n):
            x=i*W/(n-1)
            mountain=0.
            if x<1450 and y<850:
                for cx,cy,h,sx,sy in ((285,200,18,210,180),(650,320,13,200,220),(1210,360,20,130,180),(440,680,9,220,150)):
                    mountain+=h*math.exp(-(((x-cx)/sx)**2+((y-cy)/sy)**2))
                mountain*=min(1,(850-y)/140)*min(1,(1450-x)/100)
            forest=3*math.exp(-(((x-2060)/530)**2+((y-390)/300)**2)) if y<850 else 0.
            values.append(round(min(20.,mountain+forest+.2*math.sin(x*.006)*math.sin(y*.005)),3))
    a.doc["terrainHeight"]={"size":n,"values":values}

def courtyard_lawns(a):
    """After every real parcel/path is laid out, green only empty city courts.

    All physical infrastructure and prop identity stay fixed; mature existing
    trees/planters may naturally stand in the lawn. Keep a paved central aisle
    and reserve all actual street, lot throat, markers, gates and pedestrian
    ribbons. Try smaller coherent rectangles only where a central site blocks
    the full lawn; no standalone slivers or fake alleys.
    """
    green_ids=tuple(p["id"] for p in a.doc["props"] if p["type"] in ("oak","pine","palm","planter"))
    greens=set(green_ids);area=0.;count=0
    for x in XS[:-1]:
        for y in YS[:-1]:
            if (x,y) in PARKS:continue
            residential=(x<780 or x>=1980) and (x,y) not in ((540,900),(2220,1320))
            if residential:continue
            # Side-by-side rectangles separated by a broad paved pedestrian
            # courtyard aisle, alternating orientation by civic block.
            if (x//240+y//210)%2:
                bounds=((x+44,y+43,x+115,y+167),(x+125,y+43,x+196,y+167))
            else:
                bounds=((x+44,y+43,x+196,y+100),(x+44,y+110,x+196,y+167))
            for i,(x0,y0,x1,y1) in enumerate(bounds):
                choices=[]
                for l in (0,10,20):
                    for t in (0,10,20):
                        for r in (0,10,20):
                            for b in (0,10,20):
                                w=x1-x0-l-r;h=y1-y0-t-b
                                if min(w,h)<35 or w*h<2500:continue
                                choices.append((-w*h,l+t+r+b,l,t,r,b))
                for neg_ar,_,l,t,r,b in sorted(choices):
                    q=(x0+l,y0+t,x1-r,y1-b);h=tuple(rectpts(*q))
                    ok,_=a.clear(h,2.0,ignore=greens)
                    if not ok:continue
                    a.rect(f"green-court-{x}-{y}-{i}","Landscaped city courtyard","grass",*q,-1)
                    count+=1;area-=neg_ar;break
    return count,area

def build(report=False,landscaped=True):
    a=Crown();roads(a);terrain(a);events(a)
    if report:print("BASE",len(a.doc["roads"]),len(a.doc["markers"]),len(a.doc["races"]),len(a.doc["props"]),flush=True)
    streetscape(a)
    if report:print("CITY",len(a.doc["props"]),Counter(p["type"] for p in a.doc["props"]),a.row_seams,flush=True)
    harbor(a);seafront(a);north.scenery(a);relief(a)
    if landscaped:
        courts,green_area=courtyard_lawns(a)
        if report:print("COURTYARD LAWNS",courts,green_area,flush=True)
    for i,r in enumerate(a.doc["roads"]):r["id"]=f"road-{i}"
    if report:
        print("TOTAL",{k:len(a.doc[k]) for k in ("roads","regions","props","markers","races")},"lots",a.lots,"seams",a.row_seams,"shop links",a.shop_links,"kinds",Counter(p["type"] for p in a.doc["props"]),flush=True)
        print("REJECT",a.rejects.most_common(15),flush=True)
    return a.doc

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output",type=Path,default=ROOT/"map-editor/maps/crown-harbor.world.json")
    args=parser.parse_args()
    doc=build(report=True);args.output.parent.mkdir(parents=True,exist_ok=True)
    args.output.write_text(json.dumps(doc,sort_keys=True,separators=(",",":"),allow_nan=False)+"\n")
if __name__=="__main__":main()
