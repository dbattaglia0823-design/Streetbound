"""Author Haven Reach as an independent, deterministic World Builder map.

Uses existing project art and the same editable source format as Testing Map.
No output or activation occurs on import. Release preparation is separate.
"""
from __future__ import annotations
import argparse
from collections import defaultdict
import json
import math
from pathlib import Path
import random
from build_custom_test_world import path_of
from authored_map_import import EDITOR_PROP_STYLES
from project_asset_catalog import catalog
from haven_parking_layout import plan as parking_access_layout
from haven_street_frontage import plan as align_urban_frontage
from haven_attached_rows import plan as attach_storefronts

ROOT=Path(__file__).resolve().parents[1]
W,H=2900,2000
SEED=410297


def xy(p):
    return {"x":round(p[0],3),"y":round(p[1],3)}


def dist_segment(p,a,b):
    dx,dy=b[0]-a[0],b[1]-a[1]
    t=max(0,min(1,((p[0]-a[0])*dx+(p[1]-a[1])*dy)/max(1e-9,dx*dx+dy*dy)))
    return math.hypot(p[0]-a[0]-t*dx,p[1]-a[1]-t*dy)


class Author:
    def __init__(self):
        self.rng=random.Random(SEED)
        self.doc={"format":"gdt.racing-world","version":2,"customMap":True,
                  "name":"Haven Reach","world":{"width":W,"height":H,"base":"grass","seed":SEED},
                  "roads":[],"regions":[],"props":[],"markers":[],"races":[],"assets":[],"rain_intensity":0.0}
        self.road_grid=defaultdict(list)
        self.object_grid=defaultdict(list)
        self.clear_spaces=[]
        self.access_lanes=[]
        self.art={Path(a["path"]).stem:a for a in catalog(ROOT) if a["path"].startswith("Map Building Assets/")}
        self.paths={}
        self.surface_paths={}

    def cells(self,p,r):
        for i in range(math.floor((p[0]-r)/64),math.floor((p[0]+r)/64)+1):
            for j in range(math.floor((p[1]-r)/64),math.floor((p[1]+r)/64)+1):
                yield i,j

    def road(self,key,name,anchors,kind="city",width=16,lanes=2,surface="asphalt",walk=2,rounded=False,elevation=None):
        self.doc["roads"].append({"id":"road-"+key,"name":name,"points":[xy(p) for p in anchors],
            "roadClass":kind,"width":width,"lanes":lanes,"surface":surface,"shoulder":2,
            "sidewalkWidth":walk,"markings":surface in ("asphalt","concrete","track"),
            "smooth":True,"junctionStyle":"rounded" if rounded else "square","drawOrder":2})
        if elevation is not None:
            first,last=elevation
            self.doc["roads"][-1]["elevation"]={"start_layer":first,"end_layer":last}
        path=path_of(anchors);self.paths[key]=path
        if elevation is None or elevation==(0,0):
            self.surface_paths[key]=path
        # Covered roads are physically below existing surface parcels. Only
        # ground roads and excavated approach ramps reserve surface scenery.
        if elevation is not None and max(elevation)<0:return
        edge=width*.5+walk+3
        for a,b in zip(path,path[1:]):
            mid=((a[0]+b[0])/2,(a[1]+b[1])/2)
            for cell in self.cells(mid,edge+math.dist(a,b)*.5):
                self.road_grid[cell].append((a,b,edge))

    def region(self,key,name,biome,pts,order=-1):
        self.doc["regions"].append({"id":"region-"+key,"name":name,"biome":biome,"drawOrder":order,"points":[xy(p) for p in pts]})

    def rect(self,key,name,biome,x0,y0,x1,y1,order=-1):
        self.region(key,name,biome,[(x0,y0),(x1,y0),(x1,y1),(x0,y1)],order)

    def marker(self,key,name,kind,p,rotation=0,reserve=12,**info):
        identity="marker-"+key
        self.doc["markers"].append({"id":identity,"name":name,"type":kind,**xy(p),"rotation":rotation,
            "properties":{"enabled":True,"traffic_weight":3,**info}})
        self.clear_spaces.append((p,reserve))
        return identity

    def forecourts(self):
        """Reserve car-clear direct access to every off-road service or event
        marker, and grade its frontage with visibly paved terrain."""
        segments=[]
        for path in self.surface_paths.values():
            segments.extend(zip(path,path[1:]))
        service={"garage","dealership","fuel","contract_contact","contract_dropoff","robbery_target"}
        for marker in self.doc["markers"]:
            if marker["type"] not in service:continue
            p=(marker["x"],marker["y"])
            def closest(a,b):
                dx,dy=b[0]-a[0],b[1]-a[1]
                t=max(0,min(1,((p[0]-a[0])*dx+(p[1]-a[1])*dy)/max(1e-9,dx*dx+dy*dy)))
                return a[0]+t*dx,a[1]+t*dy
            candidates=(closest(a,b) for a,b in segments)
            q=min(candidates,key=lambda v:math.dist(p,v))
            d=math.dist(p,q)
            if d<2:continue
            # Pad 2.2m cars on both sides, and keep the marker's parking
            # circle open. The ground layer crosses under the road shoulders.
            self.access_lanes.append((q,p,5))
            dx,dy=(p[0]-q[0])/d,(p[1]-q[1])/d
            # Continuous tapered apron (no disconnected square of pavement).
            start=5;court=12;flare=min(d*.5,15)
            def at(center,along,side):
                return (center[0]+dx*along-dy*side,center[1]+dy*along+dx*side)
            corners=[at(q,0,start),at(p,-flare,court),at(p,8,court),
                     at(p,12,court-4),at(p,12,-court+4),at(p,8,-court),
                     at(p,-flare,-court),at(q,0,-start)]
            self.region("approach-"+marker["id"][7:],marker["name"]+" paved forecourt","asphalt",corners,2)

    def prop(self,name,p,kind=None,art=None,size=None,scale=1,rotation=0,strict=False,road_clearance=0):
        asset=self.art[art] if art else None
        if asset and (not asset["path"].lower().endswith(".png") or
                      "/skyline/" in asset["path"].lower() or "/breakwater/" in asset["path"].lower()):
            raise ValueError("Haven Reach uses original PNG project artwork only: "+asset["path"])
        if asset:kind=asset["type"];size=size or asset.get("worldSize") or EDITOR_PROP_STYLES[kind][1]
        else:size=size or EDITOR_PROP_STYLES[kind][1]
        # Circumscribed clearance is intentionally conservative, independent of rotation.
        radius=math.hypot(*size)*scale*.5
        r=radius+2
        def reject(reason):
            if strict:raise ValueError((name,p,reason))
            return False
        if min(p[0],W-p[0],p[1],H-p[1])<r:return reject("world edge")
        for cell in self.cells(p,r+road_clearance):
            for a,b,edge in self.road_grid[cell]:
                if dist_segment(p,a,b)<r+edge+road_clearance:return reject("road edge")
        for center,rr in self.clear_spaces:
            if math.dist(p,center)<r+rr:return reject("reserved access")
        for start,end,width in self.access_lanes:
            if dist_segment(p,start,end)<r+width:return reject("reserved access lane")
        for cell in self.cells(p,r):
            for center,rr in self.object_grid[cell]:
                if math.dist(p,center)<r+rr:return reject("scenery overlap")
        for cell in self.cells(p,r):self.object_grid[cell].append((p,r))
        row={"id":f"prop-hr-{len(self.doc['props'])+1:04d}","name":name,"type":kind,**xy(p),
             "rotation":rotation,"scale":round(scale,3)}
        if asset:
            row.update(assetId=asset["id"],assetPath=asset["path"],assetCollision=asset["collision"],assetSize=list(size))
        elif kind=="parking":
            row.update(assetSize=list(size),parkingOutline=[[-.5,-.5],[.5,-.5],[.5,.5],[-.5,.5]],
                       occupancy=.28,stallWidth=3.1,stallDirection="horizontal",entranceWidth=7)
        self.doc["props"].append(row)
        return True

    def checkpoint(self,key,near):
        path=self.paths[key]
        return min(path,key=lambda p:math.dist(p,near))

    def race(self,key,name,points,difficulty="rookie",rivals=0,laps=1,level=1,carlevel=1,
             cash=900,xp=120,heat=0,focus="balanced",grade="E",time_limit=0,road_layer=0):
        circuit=laps>1
        start=points[0];nextp=points[1]
        length=math.dist(start,nextp)
        dx,dy=(nextp[0]-start[0])/length,(nextp[1]-start[1])/length
        angle=math.degrees(math.atan2(dx,-dy))
        # Linear grid, tightly on the same actual lane, never through buildings.
        def slot(i):return {**xy((start[0]-dx*i*9,start[1]-dy*i*9)),"rotation":round(angle,4)}
        self.doc["races"].append({"id":"race-hr-"+key,"name":name,"points":[{**xy(p),**({"road_layer":road_layer} if road_layer else {})} for p in points],
            "mode":"circuit" if circuit else "sprint","race_kind":"circuit" if circuit else "point_to_point" if rivals else "time_trial",
            "category":"circuit" if circuit else "street" if rivals else "time_trial",
            "difficulty":difficulty,"laps":laps,"checkpoint_radius":16,"start_radius":12,
            "formation":"single_file","player_start":slot(0),"enemy_starts":[slot(i+1) for i in range(rivals)],
            "required_player_level":level,"required_car_level":carlevel,"repeatable":True,"reward_cash":cash,
            "first_win_reward_cash":cash*2,"reward_car_xp":xp,"reward_player_xp":xp,
            "first_win_reward_car_xp":xp*2,"first_win_reward_player_xp":xp*2,
            "race_heat":heat,"underground_rep_reward":heat*2,"time_limit":time_limit,
            "loot_focus":focus,"loot_min":0,"loot_max":1 if level<5 else 2,"recommended_grade":grade,
            **({"opponent_pool": ["ford-fiesta","ford-focus","dodge-dart","honda-prelude"] if difficulty=="rookie" else ["mazda-rx-8","infiniti-g35","ford-mustang-1965"] if difficulty=="amateur" else ["dodge-viper","ford-mustang-boss-302","ariel-atom-500"]} if rivals else {})})
        for p in points:self.clear_spaces.append((p,3))


def road_layout(a):
    # Coastal grid: compact streets, regular blocks around Central Square.
    # Through boulevards connect to a single highway, not duplicate carriageways.
    for x,name in [(340,"Founders Street"),(500,"Market Street"),(660,"Civic Avenue"),(820,"Harbor Avenue"),(980,"Exchange Street"),(1140,"Eastgate Avenue")]:
        top=410 if x in (660,1140) else 650
        bottom=1580 if x in (660,980) else 1250
        a.road("city-x"+str(x),name,[(x,top),(x,bottom)],width=22 if x in (660,1140) else 16,
               lanes=4 if x in (660,1140) else 2,walk=2.6)
    for y,name in [(650,"North Avenue"),(800,"Brick Lane"),(950,"Union Boulevard"),(1100,"Marina Street"),(1250,"Dock Road")]:
        a.road("city-y"+str(y),name,[(340,y),(1140,y)],width=22 if y==950 else 16,
               lanes=4 if y==950 else 2,walk=2.4)
    a.road("west","West Shore Drive",[(340,650),(225,615),(150,690),(135,900),(150,1120),(225,1235),(340,1250)],
           "country",16,2,walk=1.4,rounded=True)
    a.road("west-mid","Garden Terrace",[(135,900),(250,935),(340,950)],width=14)
    a.road("west-south","Marina Link",[(150,1120),(265,1100),(340,1100)],width=14)
    # Rural northern plain, both loop branches connect to city and bypass.
    a.road("north-bypass","Haven Parkway",[(150,410),(660,410),(1140,410),(1740,410),(1900,455),(2000,570),(2000,1220),(1920,1360),(1730,1450),(1450,1450)],
           "highway",30,4,walk=0,rounded=True)
    # Pin crossing coordinates on true paved centerline: straight approaches near joins.
    a.road("northwest","Windfield Road",[(150,410),(165,250),(300,145),(600,145),(660,235),(660,410)],
           "country",15,2,walk=0,rounded=True)
    a.road("northfarm","Orchard Ridge Road",[(600,145),(820,130),(1000,155),(1140,280),(1140,410)],
           "country",15,2,walk=0,rounded=True)
    a.road("farm-lane","East Orchard Lane",[(820,130),(820,240),(850,285),(1000,285),(1140,280)],
           "service",10,2,walk=0,rounded=True)
    a.road("northwest-gravel","Quarry Trail",[(300,145),(410,230),(400,330),(400,410)],
           "country",12,2,"gravel",0,True)
    a.road("eastwoods","Pine Ridge Way",[(1140,410),(1240,270),(1400,135),(1650,135),(1740,245),(1740,410)],
           "country",16,2,walk=0,rounded=True)
    a.road("woods-loop","Ridge Rally Loop",[(1400,135),(1370,65),(1510,65),(1640,88),(1650,135)],
           "country",10,2,"dirt",0,True)
    # Eastern recreation area with separate curving circuit and public access.
    a.road("eastlink","Eastway Connector",[(1140,650),(1250,650),(1340,650),(1470,650)],
           "city",16,2,walk=1.5,rounded=True)
    a.road("track","Haven Autodrome",[(1470,650),(1565,580),(1735,575),(1850,630),(1885,715),(1840,770),
      (1750,785),(1740,830),(1840,890),(1815,975),(1700,1015),(1630,1015),
      (1510,935),(1430,850),(1435,735),(1470,650)],"track",20,2,"track",0,True)
    # East ring is continuous; this actual intersection lands on straight segment.
    a.road("east-south","Arena Way",[(1140,1100),(1370,1100),(1560,1100),(1730,1100),(2000,1100)],
           "city",20,2,walk=1.4)
    a.road("track-entry","Paddock Lane",[(1630,1015),(1630,1060),(1630,1100)],"service",12,2,walk=0,rounded=True)
    a.road("east-res","Bayview Drive",[(1140,800),(1270,800),(1320,875),(1300,975),(1323,975),(1355,975)],
           "city",14,2,walk=1.8,rounded=True)
    a.road("bayview-east","Bayview East Street",[(1355,650),(1355,1050),(1370,1100)],"city",14,2,walk=1.8,rounded=True)
    a.road("bayview-square","Bayview Square",[(1140,950),(1230,950),(1300,975)],"city",12,2,walk=1.5)
    a.road("eastern-avenue","Orchard Avenue",[(1310,1100),(1310,1450)],"city",16,2,walk=2)
    a.road("east-crescent","Harbor Hill Crescent",[(1140,1250),(1310,1250),(1440,1285),(1570,1350),(1730,1450)],"country",14,2,walk=1.3,rounded=True)
    a.road("west-lane","West Garden Lane",[(150,690),(225,760),(250,935)],"city",12,2,walk=1.5,rounded=True)
    # Industrial south: two separate freight routes, usable for deliveries and escape.
    a.road("freight","Shipwright Boulevard",[(430,1450),(660,1450),(980,1450),(1140,1450),(1450,1450)],
           "city",24,4,walk=1.2)
    a.road("piers","Port Service Road",[(660,1580),(980,1580),(1140,1580),(1450,1580)],
           "service",16,2,"concrete",1)
    a.road("warehouse-north","Cargo Street",[(1140,1250),(1140,1450),(1140,1580)],
           "city",16,2,walk=1)
    a.road("freight-east","Container Avenue",[(1450,1450),(1450,1580)],
           "city",16,2,walk=1)
    a.road("west-marina","Marina Causeway",[(340,1250),(340,1370),(430,1450),(430,1580)],
           "country",16,2,walk=1.4,rounded=True)
    a.road("marina-quay","Quay Promenade",[(430,1580),(660,1580)],
           "city",14,2,walk=2)
    a.road("waterfront","Haven Waterfront Drive",[(430,1580),(430,1655),(660,1655),(980,1655),(980,1580)],
           "city",13,2,walk=2,rounded=True)
    a.road("harbor-access","Harbor Ferry Access",[(660,1580),(660,1655)],
           "service",12,2,walk=1.5)
    a.road("sand-trail","Salt Flats Trail",[(1450,1580),(1600,1615),(1730,1580),(1850,1530),(1730,1450)],
           "country",12,2,"sand",0,True)
    # Secondary alleys only in large commercial plots. Straight T intersections.
    for key,x,y0,y1 in [("market",580,800,950),("union",900,950,1100),("north",1060,650,800),("dock",740,1100,1250)]:
        a.road("alley-"+key,key.title()+" Service Alley",[(x,y0),(x,y1)],"alley",8,1,walk=0)

def blackline_roads(a):
    # Real two-portal tunnel beneath a new playable surface district.
    # Ramps each span 110m / 6m rise = 5.45% and avoid any surface crossing.
    # The original Haven Parkway centerline is untouched.
    west=a.checkpoint("north-bypass",(2000,720))
    south=a.checkpoint("north-bypass",(2000,1150))
    a.road("blackline-west","Blackline West Approach",[west,(2100,720),(2160,720)],
           "city",18,2,walk=1.5)
    a.road("blackline-ramp-west","Blackline West Portal Ramp",[(2160,720),(2270,720)],
           "city",20,2,walk=0,elevation=(0,-1))
    a.road("blackline-tunnel","Blackline Through Tunnel",[(2270,720),(2400,720),(2680,720)],
           "city",20,2,walk=0,elevation=(-1,-1))
    a.road("blackline-ramp-east","Blackline East Portal Ramp",[(2680,720),(2790,720)],
           "city",20,2,walk=0,elevation=(-1,0))
    # Surface street grid. Covered tracks cross some streets in XY but have
    # six metres of clearance and no phantom grade connection.
    a.road("blackline-outer-west","North Ledger Street",[(2100,470),(2100,720),(2100,900),(2100,1150)],
           "city",16,2,walk=2)
    a.road("blackline-north","Ledger Boulevard",[(2100,470),(2350,470),(2570,470),(2790,470)],
           "city",20,2,walk=2)
    a.road("blackline-outer-east","Blackline East Avenue",[(2790,470),(2790,720),(2790,900),(2790,1150)],
           "city",18,2,walk=2)
    a.road("blackline-south","Blackline Freight Road",[south,(2100,1150),(2350,1150),(2570,1150),(2790,1150)],
           "city",22,4,walk=1.5)
    a.road("blackline-central","Dispatch Avenue",[(2100,900),(2350,900),(2570,900),(2790,900)],
           "city",18,2,walk=1.5)
    a.road("blackline-x2350","East Depot Street",[(2350,470),(2350,1150)],"city",16,2,walk=1.5)
    a.road("blackline-x2570","Switchyard Street",[(2570,470),(2570,1150)],"city",16,2,walk=1.5)
    # Underground club's entry corridor and genuine -1 race course.
    a.road("blackline-clublink","Blackline Club Access",[(2400,720),(2400,840)],
           "city",24,2,walk=0,elevation=(-1,-1))
    a.road("blackline-circuit","Blackline Underground Circuit",
           [(2400,840),(2450,805),(2490,805),(2550,805),(2610,805),(2640,815),(2670,855),(2690,925),(2620,1010),
            (2510,1040),(2410,1010),(2340,945),(2340,885),(2400,840)],
           "track",36,4,"track",0,True,elevation=(-1,-1))
    # Two distinct tunnel/loop junctions divide the closed circuit into
    # traversable directed spans and provide an alternate genuine access.
    service_mouth=a.checkpoint("blackline-circuit",(2550,805))
    a.road("blackline-service","Blackline Service Access",[(2550,720),tuple(service_mouth)],
           "city",20,2,walk=0,elevation=(-1,-1))


def terrain(a):
    a.region("water","Haven Bay","ocean",[(0,1780),(180,1740),(440,1710),(700,1760),(940,1730),(1250,1700),(1550,1750),(1810,1690),(2030,1510),(2200,1400),(2450,1460),(2680,1510),(2900,1550),(2900,2000),(0,2000)],4)
    a.region("shore","Saltwater Shore","beach",[(0,1645),(440,1645),(700,1680),(1200,1640),(1530,1660),(1800,1620),(2020,1450),(2200,1320),(2450,1380),(2680,1430),(2900,1470),(2900,1640),(2200,1510),(2030,1600),(1830,1740),(1550,1800),(0,1820)],1)
    a.rect("city","Old Haven / city blocks","city",292,603,1192,1300,0)
    a.rect("west","West Shore garden district","grass",90,560,290,1260,0)
    a.rect("industrial","Port industrial district","asphalt",450,1390,1505,1630,0)
    for i,(x0,y0,x1,y1) in enumerate([(690,1480,945,1560),(1000,1480,1125,1565),(1165,1480,1420,1565),
       (490,1593,635,1630),(690,1593,945,1630),(1000,1593,1435,1630)]):
        a.rect("cargo-yard-"+str(i),"Port aggregate cargo yard","gravel",x0,y0,x1,y1,1)
    # Residential lots have grass and courtyards, not city paving under every yard.
    for x in range(340,1140,160):
        for y in range(650,1250,150):
            if (x<660 and y>=950) or (x>=980 and y>=950):
                a.rect(f"res-yard-{x}-{y}","Private residential gardens","grass",x+4,y+4,x+156,y+146,1)
            elif (x,y) not in {(660,800),(820,650),(340,950),(980,950)}:
                a.rect(f"central-yard-{x}-{y}","Commercial courtyard","grass",x+42,y+54,x+118,y+96,1)
    a.rect("marina","Marina waterfront","city",370,1440,670,1630,0)
    a.rect("track","Autodrome precinct","grass",1400,535,1910,1065,0)
    a.rect("orchard1","Windfield orchards","farmland",185,88,670,390,0)
    a.rect("orchard2","East orchard","farmland",680,80,1165,385,0)
    a.rect("ridge","Pine Ridge reserve","forest",1200,28,1910,390,0)
    a.region("woodland","East greenway","forest",[(1770,1150),(1980,1160),(1960,1340),(1790,1410),(1550,1415),(1420,1250)],0)
    a.rect("salt","Salt flats","desert",1520,1515,1860,1640,0)
    a.rect("blackline-estate","Blackline freight estate","city",2075,445,2815,1175,0)
    for k,x0,y0,x1,y1 in [("northwest",2120,492,2325,688),("northmid",2370,490,2547,879),
                           ("northeast",2590,490,2765,690),("southwest",2125,920,2325,1125),
                           ("southmid",2375,920,2545,1125),("southeast",2590,920,2765,1125)]:
        a.rect("blackline-yard-"+k,"Blackline freight / workshop yard","asphalt",x0,y0,x1,y1,1)
    a.region("blackline-northwood","Blackline north reserve","forest",
             [(2070,90),(2830,85),(2860,400),(2600,438),(2180,425)],0)
    a.region("blackline-southgreen","Blackline coastal greenway","forest",
             [(2090,1210),(2815,1220),(2860,1435),(2680,1410),(2450,1350),(2200,1290)],0)
    # Distinct green courtyards and waterfront promenades.
    for k,x0,y0,x1,y1 in [("central",690,820,790,930),("campus",850,670,950,780),("market",365,970,475,1080),
       ("residential",1010,970,1110,1080),("dockgreen",500,1280,630,1395)]:
        a.rect("park-"+k,k.title()+" green","grass",x0,y0,x1,y1,1)

def landmarks(a):
    # Fully supported, visible, physically clear interaction points on open forecourts.
    # Reserve access before placing scenery.
    a.marker("spawn","Haven Arrival", "player_spawn",(655.5,710),180,reserve=10)
    a.marker("home","Founders Garage","garage",(690,735),90,garage_default=True,garage_tier="starter",radius_m=16)
    a.marker("starter-dealer","Harbor Used Autos","dealership",(377,695),180,radius_m=20,
             dealer_inventory=["ford-fiesta","ford-focus","dodge-dart","mazda-rx-8","infiniti-g35","honda-prelude","mitsubishi-galant"])
    a.marker("fuel-north","Beacon Fuel","fuel",(690,485),90,radius_m=15)
    a.marker("fuel-port","Dockside Fuel","fuel",(1008,1505),90,radius_m=15)
    a.marker("performance-garage","Vector Performance","garage",(850,1030),90,garage_requires_purchase=True,garage_price=15000,garage_required_level=5,garage_tier="performance",radius_m=16)
    a.marker("port-garage","Freight Workshop","garage",(1170,1510),90,garage_requires_purchase=True,garage_price=6000,garage_required_level=3,garage_tier="street",radius_m=15)
    a.marker("premium-dealer","Meridian Motors","dealership",(1055,825),90,radius_m=20,
             dealer_inventory=["ford-mustang-1965","ford-mustang-boss-302","dodge-viper","ariel-atom-500","ariel-nomad"])
    a.marker("fast-haven","Haven Central","fast_travel",(660,885),180,radius_m=12)
    a.marker("fast-port","Port Exchange","fast_travel",(980,1510),180)
    a.marker("fast-track","Autodrome Travel","fast_travel",(1630,1080),180)
    a.marker("fast-marina","Haven Waterfront","fast_travel",(660,1630),180)
    a.marker("fast-farm","Windfield Stop","fast_travel",a.checkpoint("northwest",(465,145)),90)
    a.marker("arrest","Haven Station","arrested_spawn",(500,1020),180)
    for key,p,angle in [("city-n",(500,700),180),("city-w",(340,870),180),("city-e",(1140,1020),180),
                       ("harbor",(820,1450),90),("parkway",(900,410),90),("ridge",(1650,135),90),("east",a.checkpoint("north-bypass",(2000,1000)),180)]:
        a.marker("traffic-"+key,key.replace("-"," ").title()+" traffic","traffic_spawn",p,angle,reserve=4,traffic_weight=5)
    a.marker("drop-north","Windfield Produce Depot","contract_dropoff",(625,175),90)
    a.marker("drop-port","Dockside Freight Gate","contract_dropoff",(1110,1495),90)
    a.marker("drop-east","Autodrome Dispatch","contract_dropoff",(1600,1080),90)
    a.marker("robbery-jewel","Union Jewelers","robbery_target",(870,847),90)
    a.marker("robbery-bank","Exchange Bank","robbery_target",(1010,1150),90)
    a.marker("robbery-convenience","Founders Convenience","robbery_target",(375,840),90)
    a.marker("robbery-pawn","Market Pawn Shop","robbery_target",(1010,1030),90)
    a.marker("robbery-warehouse","Port Cargo Warehouse","robbery_target",(1340,1485),90)
    a.marker("robbery-east-store","Blackline Convenience","robbery_target",(2130,530),90)
    a.marker("robbery-east-warehouse","Switchyard Cargo Depot","robbery_target",(2600,1030),90)
    a.marker("drop-blackline","Blackline Freight Dispatch","contract_dropoff",(2380,1090),90)
    a.marker("blackline-portal-west","Blackline West Tunnel Portal","custom",(2140,720),90,reserve=4,
             description="Follow the descending road to the covered through tunnel and underground club.")
    a.marker("blackline-portal-east","Blackline East Tunnel Portal","custom",(2790,745),0,reserve=4,
             description="Surface exit from the Blackline through tunnel.")
    a.marker("fast-blackline","Blackline District","fast_travel",(2350,990),180)
    a.marker("traffic-blackline","Blackline Freight Traffic","traffic_spawn",(2350,540),180,reserve=4,traffic_weight=4)
    a.marker("campaign-robbery-contact","Blackline Fixer","contract_contact",(2130,815),90,
             contact_style="racing",radius_m=16,contact_role="Underground organizer",
             contact_greeting="Earn reputation on the track, then choose a job. Meet at the marked property.",
             contact_bio="Organizes Blackline racing and connects established drivers with the local robbery board.",
             offers=[
                 {"id":"job_convenience","title":"Convenience Store Robbery","kind":"robbery","robbery_tier":"convenience",
                  "difficulty":"rookie","description":"Visit a marked convenience store, complete the interactive loot minigame, evade in-game police and deliver to freight dispatch.",
                  "robbery_marker_id":"marker-robbery-convenience",
                  "robbery_marker_ids":["marker-robbery-convenience","marker-robbery-east-store"],
                  "destination_marker_id":"marker-drop-blackline","repeatable":True},
                 {"id":"job_pawn","title":"Pawn Shop Robbery","kind":"robbery","robbery_tier":"pawn","difficulty":"amateur",
                  "description":"Visit the marked pawn shop and complete the interactive collectible puzzle. Escape and deliver to freight dispatch.",
                  "robbery_marker_id":"marker-robbery-pawn","destination_marker_id":"marker-drop-blackline","repeatable":True},
                 {"id":"job_jewelry","title":"Jewelry Store Heist","kind":"robbery","robbery_tier":"jewelry","difficulty":"pro",
                  "description":"Complete the jewelry shop's interactive loot minigame. Escape in-game police and deliver the haul.",
                  "robbery_marker_id":"marker-robbery-jewel","destination_marker_id":"marker-drop-blackline","repeatable":True},
                 {"id":"job_warehouse","title":"Warehouse Heist","kind":"robbery","robbery_tier":"warehouse","difficulty":"elite",
                  "description":"Visit one of the marked cargo yards for the warehouse loot challenge, then escape and deliver to freight dispatch.",
                  "robbery_marker_id":"marker-robbery-warehouse","robbery_marker_ids":["marker-robbery-warehouse","marker-robbery-east-warehouse"],
                  "destination_marker_id":"marker-drop-blackline","repeatable":True},
                 {"id":"job_bank","title":"Bank Heist","kind":"robbery","robbery_tier":"bank","difficulty":"elite",
                  "description":"Visit the marked bank and complete its interactive vault puzzle. Escape the in-game pursuit and deliver to freight dispatch.",
                  "robbery_marker_id":"marker-robbery-bank","destination_marker_id":"marker-drop-blackline","repeatable":True}])
    a.marker("contact-market","Mara / Market Dispatch","contract_contact",(535,723),90,contact_style="business",
        contact_role="Courier coordinator",contact_greeting="Make the handoff before dispatch closes.",offers=[
        {"id":"haven_produce","title":"Fresh off the orchard","kind":"courier","description":"Deliver supplies to the Windfield produce depot.",
         "difficulty":"rookie","destination_marker_id":"marker-drop-north","cash":850,"player_xp":100,"car_xp":100,
         "time_limit_seconds":210,"repeatable":True},
        {"id":"haven_parts","title":"Autodrome parts run","kind":"courier","description":"Carry replacement parts to the circuit paddock.",
         "difficulty":"amateur","destination_marker_id":"marker-drop-east","cash":1600,"player_xp":220,"car_xp":220,
         "required_player_level":3,"time_limit_seconds":180,"repeatable":True,"loot_focus":"transmission"}])
    a.marker("contact-port","Rook / Freight Office","contract_contact",(695,1510),90,contact_style="mechanic",
        contact_role="Port contractor",contact_greeting="Need a driver who knows the backroads.",offers=[
        {"id":"haven_freight","title":"Port to paddock","kind":"smuggling","description":"Move an unmarked crate across the east connector.",
         "difficulty":"amateur","destination_marker_id":"marker-drop-east","cash":2200,"player_xp":250,"car_xp":250,
         "required_player_level":4,"wanted_level":2,"underground_rep":3,"time_limit_seconds":240,"repeatable":True},
        {"id":"haven_heist","title":"Exchange circuit","kind":"robbery","description":"Hit a city target and return to the freight gate.",
         "difficulty":"pro","destination_marker_id":"marker-drop-port","robbery_marker_id":"marker-robbery-bank",
         "robbery_marker_ids":["marker-robbery-bank","marker-robbery-jewel"],"cash":4000,"player_xp":500,"car_xp":400,
         "required_player_level":7,"wanted_level":3,"underground_rep":6,"time_limit_seconds":360,
         "robbery_hold_seconds":8,"repeatable":True,"loot_focus":"escape"}])
    a.forecourts()
    # Actual named art backs every major location. Positions provide an open
    # frontage between marker/road and building, plus clearance around junctions.
    for name,p,art,size in [
        ("Founders Garage",(735,735),"Garage2",(32,26)),
        ("Harbor Used Autos",(421,695),"03_used_car_dealership",(35,23)),
        ("Beacon Fuel",(735,485),"Rivermark Gas Station",(25,24)),
        ("Dockside Fuel",(1055,1505),"Rivermark Gas Station",(25,22)),
        ("Vector Performance",(860,1060),"Garage6",(26,23)),
        ("Freight Workshop",(1220,1510),"Garage8",(31,26)),
        ("Meridian Motors",(1055,875),"06_premium_dealership",(37,26)),
        ("Haven Station",(545,1020),"Large Office",(32,34)),
        ("Union Jewelers",(905,847),"Jewelry Store1",(23,20)),
        ("Exchange Bank",(1055,1150),"Bank2",(34,25)),
        ("Market Dispatch",(575,723),"CornerShop",(20,18)),
        ("Port Exchange Office",(735,1510),"Warehouse",(28,32)),
        ("Windfield Depot",(580,190),"Barn1",(28,22)),
        ("Autodrome Facility",(1575,1050),"RacingPaddock",(32,17)),
        ("Haven Grand Hotel",(735,875),"Hotel",(34,24)),
        ("Grand Exchange",(875,735),"Large Office",(35,33)),
        ("Marina Hotel and Club",(535,1333),"Hotel",(42,30)),
        ("Ridge Farmstead",(1000,225),"FarmHouse2",(20,16)),
        ("North Wind Silo",(505,235),"Silo1",(17,17)),
        ("Waterfront Diner",(540,1620),"Diner",(22,19)),
        ("Founders Convenience Store",(415,840),"Convenience1",(22,20)),
        ("Market Pawn Shop",(1055,1030),"PawnShop1",(22,20)),
        ("Port Cargo Warehouse",(1340,1530),"Warehouse",(34,26)),
        ("Blackline Convenience Store",(2175,530),"Convenience3",(22,20)),
        ("Switchyard Cargo Depot",(2645,1030),"Warehouse",(34,26)),
        ("Blackline Freight Dispatch",(2425,1090),"Office2",(27,24)),
        ("Blackline Fixer / Racing Club",(2176,815),"Garage9",(30,28)),
    ]:
        a.prop(name,p,art=art,size=size,strict=True)

def races(a):
    # Explicit authored routes through real roads, checkpoint at every turn.
    a.race("rookie","Founders Street Sprint",[(370,800),(500,800),(660,800),(820,800),(980,800),(1140,800)],
           rivals=2,cash=800,xp=100)
    a.race("central","Central Grid Circuit",[(660,850),(660,1100),(980,1100),(980,800),(660,800)],
           "amateur",rivals=3,laps=2,level=3,cash=1800,xp=220,grade="D")
    a.race("quarry","Windfield Gravel Run",
           [a.checkpoint("northwest-gravel",p) for p in [(306,150),(410,230),(400,330),(400,410)]],
           "amateur",level=2,cash=1300,xp=160,focus="rally",time_limit=85)
    a.race("freight","Port Freight Dash",[(690,1450),(980,1450),(1140,1450),(1450,1450),(1450,1580),(1140,1580),(980,1580)],
           "amateur",rivals=2,level=4,cash=2000,xp=240,heat=1,grade="D")
    a.race("bayview","Bayview Street Loop",
           [(1140,855),(1140,1100),(1310,1100),(1310,1250),(1140,1250),(1140,1100),(1140,950)],
           "amateur",level=3,cash=1350,xp=190,focus="tires",time_limit=90,grade="D")
    a.race("marina","Marina Night Run",
           [(660,1310),(660,1450),(430,1450),(430,1580),(660,1580),(980,1580),(980,1450)],
           "amateur",rivals=2,level=5,cash=2100,xp=240,heat=1,grade="D")
    a.race("waterfront","Waterfront Time Trial",
           [a.checkpoint("waterfront",p) for p in [(430,1580),(430,1655),(660,1655),(980,1655),(980,1580)]],
           "rookie",level=1,cash=800,xp=100,time_limit=65)
    # Start on straight portion; use actual spline samples on curves.
    track=a.paths["track"]
    start_idx=min(range(len(track)),key=lambda i:math.dist(track[i],(1650,585)))
    route=track[start_idx:-1]+track[:start_idx]
    step=max(1,len(route)//28)
    checks=route[::step]
    a.race("autodrome","Haven Autodrome Cup",checks,"pro",rivals=3,laps=3,level=6,carlevel=3,cash=3800,xp=440,grade="B")
    a.race("parkway","Parkway Velocity Trial",
           [a.checkpoint("north-bypass",p) for p in [(710,410),(1080,410),(1220,410),(1680,410),(1810,422),(1900,455),(2000,570),(2000,950),(2000,1220),(1920,1360),(1785,1420)]],
           "pro",level=5,cash=2800,xp=300,focus="drag",grade="C",time_limit=85)
    a.race("salt","Salt Flats Run",
           [a.checkpoint("sand-trail",p) for p in [(1490,1595),(1600,1615),(1730,1580),(1850,1530),(1770,1470)]],
           "elite",level=8,carlevel=4,cash=4000,xp=450,focus="rally",grade="B",time_limit=70)

def blackline_races(a):
    # Ground-level event remains available to the existing multiplayer race
    # protocol; the two covered races explicitly retain layer -1 objectives.
    a.race("blackline-surface","Blackline Freight Circuit",
           [(2140,900),(2350,900),(2570,900),(2790,900),(2790,1150),(2350,1150),(2100,1150),(2100,900)],
           "amateur",rivals=3,laps=2,level=4,carlevel=2,cash=2400,xp=275,grade="D")
    route=a.paths["blackline-circuit"]
    start_index=min(range(len(route)),key=lambda i:math.dist(route[i],(2500,805)))
    path=route[start_index:-1]+route[:start_index]
    step=max(1,len(path)//24)
    mouths=[route[0],a.paths["blackline-service"][-1]]
    # Avoid placing race gates in the wide intersection flares themselves;
    # the actual directed turn connectors still pass through both junctions.
    gates=[p for p in path[::step] if all(math.dist(p,m)>37 for m in mouths)]
    a.race("blackline-cup","Blackline Underground Cup",gates,
           "amateur",rivals=3,laps=2,level=3,carlevel=2,cash=2600,xp=320,heat=0,
           focus="tires",grade="C",road_layer=-1)
    a.race("blackline-tunnel","Blackline Tunnel Sprint",
           [(2300,720),(2380,720),(2480,720),(2580,720),(2650,720)],
           "pro",rivals=2,level=5,carlevel=3,cash=3200,xp=370,heat=2,
           focus="drag",grade="C",road_layer=-1)


def streetscape(a):
    # Planned parcels, not blanket random scattering. Front-to-back rows,
    # mixed storefronts, quiet residential lots, civic courtyards, industrial
    # yards and rural windbreaks. All props project from actual road pavement.
    shops=["ConnectedBuilding1","ConnectedBuilding2","ConnectedBuilding3","ConnectedBuilding4","ConnectedBuilding5","CornerShop","Diner"]
    offices=["Apartment","Apartment2","Hotel","Large Office","Office1","Office2","Skyscraper","Skyscraper2"]
    houses=["House","House3","House4","CityHouse1","House2","House5","House11","House15"]
    parks={(660,800),(820,650),(340,950),(980,950)}
    for x in range(340,1140,160):
        for y in range(650,1250,150):
            if (x,y) in parks:
                for i in range(4):
                    for j in range(4):
                        a.prop("Neighborhood park tree",(x+37+i*29,y+34+j*26),kind="oak",scale=1.0)
                a.prop("Public garden",(x+80,y+75),kind="garden",scale=1.5)
                a.rect(f"parkwalk-{x}-{y}","Park central path","city",x+74,y+22,x+86,y+128,2)
                a.rect(f"parkcross-{x}-{y}","Park cross path","city",x+23,y+69,x+137,y+81,2)
                for xx in (x+23,x+137):
                    for yy in range(y+24,y+130,18):
                        a.prop("Public park planter",(xx,yy),kind="planter",scale=1)
                continue
            upscale=x>=820 and y<950
            residential=x<660 and y>=950 or x>=980 and y>=950
            options=houses if residential else offices if upscale else shops
            district="Eastgate" if upscale else "Old Haven" if residential else "Market District"
            # Street-facing frontage (closer than generic scattered buildings).
            # Reserve a public parking court in commercial blocks before building.
            if not residential:
                a.prop(district+" public parking",(x+80,y+75),kind="parking",size=(30,22),scale=1)
            for yy,rot in [(y+34,180),(y+116,0)]:
                columns=(34,63,96,126) if residential else (34,64,96,126)
                for xx0 in columns:
                    xx=x+xx0
                    art=a.rng.choice(options)
                    size=(12,17) if residential else (18,24) if upscale else (14,19)
                    a.prop(district+" "+art,(xx,yy),art=art,size=size,rotation=rot)
            # Side-facing central infill and shop terraces, not impassable walls.
            for xx,rot in ((x+35,-90),(x+125,90)):
                art=a.rng.choice(options)
                a.prop(district+" "+art,(xx,y+75),art=art,size=(12,16) if residential else (15,19),rotation=rot)
            if residential:
                for xx in (x+62,x+98):
                    a.prop(district+" garden",(xx,y+75),kind="garden",scale=1.25)
            # Landscaped sidewalks and small plazas fill otherwise featureless tile.
            for xx in range(x+25,x+142,16):
                for yy in (y+19,y+131):
                    a.prop(district+" planter",(xx,yy),kind="planter",scale=1)
            for xx in (x+20,x+140):
                for yy in range(y+30,y+126,21):
                    a.prop(district+" street tree",(xx,yy),kind="oak",scale=.9)
            for xx in (x+44,x+116):
                for yy in (y+52,y+98):
                    a.prop(district+" pocket shrub",(xx,yy),kind="bush",scale=1.3)
    # Bayview has smaller residential lots, civic buildings and tree-lined roads
    # rather than open filler between the city grid and the circuit.
    for y in range(690,1090,34):
        for x in (1180,1220,1260,1392):
            a.prop("Bayview residence",(x,y),art=a.rng.choice(houses),size=(14,19),rotation=90 if x>1220 else -90)
    for y in range(1150,1400,38):
        for x in (1182,1222,1262,1355,1393):
            a.prop("Harbor Hill residence",(x,y),art=a.rng.choice(houses),size=(15,20),rotation=90 if x>1310 else -90)
    # Connected West Shore pocket neighborhood, garages and waterside park.
    for y in range(685,1190,41):
        for x in (190,250,298):
            a.prop("West Shore residence",(x,y),art=a.rng.choice(houses),size=(17,22),rotation=90 if x<240 else -90)
    for x in range(80,330,24):
        for y in range(1280,1590,34):
            a.prop("Marina coastal grove",(x,y),kind="oak",scale=a.rng.uniform(.8,1.3))
    # Industrial warehouses with service yards and lined container stacks.
    for x in range(490,1440,100):
        for y in (1340,1405,1540):
            if a.prop("Freight warehouse",(x,y),art=a.rng.choice(["Warehouse","Warehouse"]),size=(38,31)):
                for dx in (-28,28):
                    a.prop("Freight loading bay",(x+dx,y),kind="parking",scale=.55)
        for j in range(3):
            for k in range(3):
                a.prop("Port container storage",(x-26+j*13,1610+k*9),
                       art=a.rng.choice(["Blue Shipping Container","Grey Shipping Container","Red Shipping Container",
                                             "Yellow Shipping Container"]),size=(10,3),rotation=0)
    # Smaller warehouse offices, trailers and real parking/loading courts.
    for x in range(730,1435,52):
        for y in (1485,1542):
            a.prop("Port distribution annex",(x,y),art=a.rng.choice(["Warehouse","Warehouse"]),size=(26,24))
    for x in range(495,1430,105):
        a.prop("Freight staff parking",(x,1368),kind="parking",size=(32,24))
        for y in (1400,1485,1540):
            a.prop("Port loading containers",(x+26,y),art=a.rng.choice(["Grey Shipping Container","Blue Shipping Container"]),size=(10,3))
    # Waterfront is a landscaped promenade with cafés, palm rows and docks on the shore.
    for x in range(455,980,29):
        a.prop("Waterfront palm",(x,1684),kind="palm",scale=1.1)
        if x%2:a.prop("Waterfront planter",(x,1672),kind="planter",scale=1)
    for x in (480,560,750,840,930):
        a.prop("Harbor coffee terrace",(x,1710),art=a.rng.choice(["ConnectedBuilding2","CornerShop","Diner"]),size=(16,20),rotation=180)
    for p in [(460,1735),(590,1740),(765,1760),(890,1738)]:
        a.prop("Marina boardwalk dock",p,kind="dock",scale=1.7)
    # Orchard farmstead clusters: sheds and parking near working orchard roads.
    for name,p,asset,size in [("Windfield barn",(350,180),"Barn2",(26,19)),("Field farmhouse",(280,235),"FarmHouse1",(18,22)),
       ("Orchard tool shed",(870,320),"Barn1",(24,18)),("Orchard silo",(1030,310),"Silo2",(15,15))]:
        a.prop(name,p,art=asset,size=size)
    # Orchard tree rows in deliberately defined farms.
    for x in range(225,630,24):
        for y in range(185,365,24):
            a.prop("Windfield orchard",(x,y),kind="oak",scale=.72)
    for x in range(720,1100,28):
        for y in range(175,375,28):
            a.prop("East orchard",(x,y),kind="oak",scale=.75)
    for x in range(1240,1910,26):
        for y in range(55,380,28):
            if a.rng.random()<.82:
                a.prop("Pine Ridge woodland",(x+a.rng.uniform(-4,4),y+a.rng.uniform(-4,4)),kind="pine",scale=a.rng.uniform(.9,1.5))
    for x in range(1450,1950,29):
        for y in range(1150,1410,30):
            if a.rng.random()<.82:
                a.prop("East Greenway woodland",(x,y),kind="pine",scale=a.rng.uniform(.8,1.4))
    # Track infield landscaping and main grandstands: preserve race run-off.
    for p in [(1550,760),(1730,735),(1620,890),(1750,920)]:
        for dx in range(-32,37,18):
            for dy in range(-32,37,18):
                a.prop("Autodrome landscaped infield",(p[0]+dx,p[1]+dy),kind="oak",scale=.7,road_clearance=7)
    for p in [(1560,526),(1620,526),(1680,526),(1740,526),(1795,535),(1580,1038),(1740,1053)]:
        a.prop("Autodrome viewing stand",p,kind="grandstand",scale=1,road_clearance=2)
    for p in [(1550,480),(1640,480),(1730,480),(1830,1050),(1530,1060),(1660,850)]:
        a.prop("Circuit spectator parking",p,kind="parking",size=(44,26),road_clearance=2)
    for p in [(1560,675),(1600,675),(1640,675),(1680,675)]:
        a.prop("Autodrome pit garage",p,art="Garage4",size=(23,18),rotation=180,road_clearance=8)
    a.rect("track-pit-apron","Circuit pit apron","asphalt",1515,647,1710,708,1)
    # Mark start/finish across actual track width, using a noncolliding road decal.
    start=a.checkpoint("track",(1650,575))
    path=a.paths["track"];at=path.index(start);forward=path[min(at+1,len(path)-1)]
    heading=math.degrees(math.atan2(forward[1]-start[1],forward[0]-start[0]))+90
    a.doc["props"].append({"id":"prop-hr-track-start","name":"Haven Autodrome start / finish",
        "type":"start_line",**xy(start),"rotation":heading,"scale":1.25})
    # Scattered landscape across remaining parcels; deterministic and constrained.
    for x0,y0,x1,y1,district,count in [(120,440,610,600,"West Green",100),(700,450,1130,610,"Haven North",100),
       (1200,445,1410,620,"Circuit Gate",50),(1180,675,1400,1075,"Bayview",70),(1180,1160,1430,1350,"Harbor Hill",80),
       (1520,1510,1840,1630,"Salt Coast",55),(80,80,210,390,"Windfield West",40),(1970,70,2140,460,"East Bluff",60)]:
        for i in range(count):
            p=(a.rng.uniform(x0,x1),a.rng.uniform(y0,y1))
            a.prop(district+" "+("shrub" if district=="Salt Coast" else "tree"),p,
                   kind="bush" if district=="Salt Coast" else "oak",scale=a.rng.uniform(.75,1.2))
    # Street trees and lamps follow pavement but remain outside pedestrian paths.
    for r in a.doc["roads"]:
        if r["roadClass"]!="city" or r.get("elevation"):continue
        pts=r["points"];p,q=(pts[0]["x"],pts[0]["y"]),(pts[-1]["x"],pts[-1]["y"])
        d=math.dist(p,q)
        if d<80:continue
        dir=((q[0]-p[0])/d,(q[1]-p[1])/d)
        for station in range(26,int(d)-20,37):
            for sign in (-1,1):
                offset=r["width"]/2+r["sidewalkWidth"]+7
                pos=(p[0]+dir[0]*station-sign*dir[1]*offset,p[1]+dir[1]*station+sign*dir[0]*offset)
                a.prop(r["name"]+" streetlight",pos,kind="streetlight",scale=1)
                if station+14<d-16:
                    tree=(pos[0]+dir[0]*14-sign*dir[1]*3,pos[1]+dir[1]*14+sign*dir[0]*3)
                    a.prop(r["name"]+" roadside tree",tree,kind="oak",scale=.9)

def blackline_scenery(a):
    # Preserve the original city generator's deterministic RNG sequence:
    # extension scenery is added after all existing Haven Reach districts.
    factory=["Warehouse","Garage7","Garage10","Service Garage","Office2"]
    for x0,x1 in ((2120,2325),(2370,2545),(2590,2765)):
        for y in (575,650,795,845,970,1080):
            for x in range(x0+35,x1-15,67):
                a.prop("Blackline industrial estate "+str(x),(x,y),art=a.rng.choice(factory),
                       size=(32,26),rotation=180 if y in (575,795,970) else 0)
        for y in (525,870,1100):
            a.prop("Blackline worker parking",((x0+x1)/2,y),kind="parking",size=(44,28))
        for y in (605,855,1035):
            for x in range(x0+16,x1-8,22):
                a.prop("Blackline container yard",(x,y),art=a.rng.choice(["Grey Shipping Container","Red Shipping Container",
                     "Blue Shipping Container","Yellow Shipping Container"]),size=(10,3))
    for x in range(2100,2840,32):
        for y in list(range(120,420,34))+list(range(1240,1390,34)):
            if a.rng.random()<.85:
                a.prop("Blackline reserve pines",(x+a.rng.uniform(-4,4),y+a.rng.uniform(-4,4)),
                       kind="pine",scale=a.rng.uniform(.9,1.4))
    for x in (2100,2350,2570,2790):
        for y in range(500,1140,40):
            for side in (-1,1):
                a.prop("Blackline streetlight",(x+side*18,y),kind="streetlight")
                a.prop("Blackline curb planter",(x+side*20,y+12),kind="planter")
    # Above the roof, ordinary surface parcels can still hold scenery.
    for x in range(2140,2780,70):
        for y in (490,890,1140):
            a.prop("Blackline landscaped verge",(x,y),kind="oak",scale=1.1)


def relief(a):
    # Smooth authored visual relief on northern headland only. Exclude
    # actual road corridors including sidewalks and shoulders, so flat
    # road collision profiles, junctions and road routing remain coherent.
    peaks=[(1450,225,140,16),(1680,270,120,20),(1900,175,150,17),(2020,255,135,12)]
    field=[]
    for i in range(129):
        for j in range(129):
            p=(j*W/128,i*H/128)
            z=0
            for x,y,r,height in peaks:
                t=max(0,1-math.dist(p,(x,y))/r)
                z=max(z,height*t*t*(3-2*t))
            if z:
                margin=60
                distance=margin
                for cell in a.cells(p,margin):
                    for start,end,edge in a.road_grid[cell]:
                        distance=min(distance,max(0,dist_segment(p,start,end)-edge-20))
                t=distance/margin
                z*=t*t*(3-2*t)
            field.append(round(z,1))
    a.doc["terrainHeight"]={"size":129,"values":field}

def frontage(a):
    """Refine residential frontage without shifting unrelated seeded art/events.

    Published authored roads currently bake at 1.10 and expand by 1.15 at
    runtime. Set widths against that actual pavement scale, not raw sprite size.
    Keep dedicated circuits, ramps and freight approaches untouched.
    """
    # Every ordinary two-lane asphalt city/country street resolves to
    # exactly 12.000 m in published runtime (round(10.435*1.15,3)).
    # Exclude service alleys, gravel/dirt/sand, dedicated circuit/portal
    # routes, and four-lane arterials; preserve hierarchy and tunnel geometry.
    local={i:10.435 for i,r in enumerate(a.doc["roads"]) if r["roadClass"] in ("city","country")
           and r["lanes"]==2 and r["surface"]=="asphalt" and not r.get("elevation") and i!=44}
    local.update({2:13.8,5:13.8,8:13.8,14:15.0})
    for i,width in local.items():
        a.doc["roads"][i]["width"]=width
    segments=[]
    for i,(key,path) in enumerate(a.paths.items()):
        road=a.doc["roads"][i]
        elev=road.get("elevation",{})
        if elev and max(elev["start_layer"],elev["end_layer"])<0:continue
        for start,end in zip(path,path[1:]):
            if math.dist(start,end)>0.01:segments.append((i,start,end,road))
    def nearest(p,start,end):
        dx,dy=end[0]-start[0],end[1]-start[1]
        t=max(0,min(1,((p[0]-start[0])*dx+(p[1]-start[1])*dy)/(dx*dx+dy*dy)))
        return (start[0]+dx*t,start[1]+dy*t)
    # Keep marker/race coordinates fixed, ensuring existing race grid
    # and marker footprints stay on authored pavement at bake time.
    fixed=[(m["x"],m["y"],0.2) for m in a.doc["markers"]
           if m["type"] in ("player_spawn","traffic_spawn","fast_travel","arrested_spawn")]
    for r in a.doc["races"]:
        if r["points"][0].get("road_layer",0):continue
        fixed.extend((p["x"],p["y"],2.1) for p in r["points"]+[r["player_start"]]+r["enemy_starts"])
    for x,y,margin in fixed:
        i,start,end,road=min(segments,key=lambda seg:dist_segment((x,y),seg[1],seg[2]))
        if i in local:road["width"]=round(max(road["width"],2*(dist_segment((x,y),start,end)+margin)),3)
    # Keep every original house and asset ID. Find a nearby frontage on
    # the true road path and fit the conservative footprint, walks and
    # surrounding landscaping separately from the original RNG sequence.
    props=a.doc["props"]
    houses=[p for p in props if p["type"]=="house" and p["name"].startswith(("Old Haven","Bayview","Harbor Hill","West Shore"))]
    def center(p):return (p["x"],p["y"])
    def rad(p):
        return math.hypot(*p.get("assetSize",EDITOR_PROP_STYLES[p["type"]][1]))*.5*p.get("scale",1)
    grid=defaultdict(list)
    for p in props:
        for c in a.cells(center(p),rad(p)+2):grid[c].append(p)
    def nearby(pos,r):
        out={}
        for c in a.cells(pos,r):
            for p in grid[c]:out[p["id"]]=p
        return out.values()
    def fit(house,old):
        rr=rad(house)
        depth=house["assetSize"][1]*house.get("scale",1)*.5
        by_road={}
        for i,start,end,road in segments:
            if road["sidewalkWidth"]<=0 or road["lanes"]>4:continue
            q=nearest(old,start,end)
            distance=math.dist(q,old)
            if distance<110 and (i not in by_road or distance<by_road[i][0]):
                by_road[i]=(distance,q,start,end,road)
        for distance,q,start,end,road in sorted(by_road.values(),key=lambda x:x[0]):
            if distance<.01:continue
            dx,dy=end[0]-start[0],end[1]-start[1]
            length=math.hypot(dx,dy);tx,ty=dx/length,dy/length
            side=1 if (old[0]-q[0])*(-ty)+(old[1]-q[1])*tx>=0 else -1
            nx,ny=-ty*side,tx*side
            edge=road["width"]*.575 # final widened runtime edge
            walk=road["sidewalkWidth"]
            for extra in (0,2,4,7,10,15,22):
                setback=max(edge+walk+depth+3,edge+rr+1.8)+extra
                for shift in (0,4,-4,8,-8,12,-12,16,-16,20,-20,26,-26,32,-32):
                    front=(q[0]+tx*shift,q[1]+ty*shift)
                    pos=(front[0]+nx*setback,front[1]+ny*setback)
                    if math.dist(old,pos)>85 or min(*pos,W-pos[0],H-pos[1])<rr+1:continue
                    # Require the shifted frontage to remain on that exact road.
                    if min(dist_segment(front,s,e) for _,s,e,r in segments if r is road)>.12:continue
                    if any(dist_segment(pos,s,e)<rr+r["width"]*.575+1.6 for _,s,e,r in segments
                           if abs(pos[0]-s[0])<180 and abs(pos[1]-s[1])<180):continue
                    if any(math.dist(pos,c)<rr+reserve for c,reserve in a.clear_spaces):continue
                    if any(dist_segment(pos,s,e)<rr+w for s,e,w in a.access_lanes):continue
                    start_offset=max(road["width"]*.5+walk*.5,min(road["width"]*.5+walk+.2,edge-.2))
                    walk1=(front[0]+nx*start_offset,front[1]+ny*start_offset)
                    alpha={"House":.964,"House2":.940,"House3":.959,"House4":.958,"House5":.897,"House11":.855,"House15":.982,"CityHouse1":.994,"CityHouse2":.980}
                    porch=depth*(2*alpha.get(Path(house["assetPath"]).stem,.97)-1)
                    walk2=(pos[0]-nx*porch,pos[1]-ny*porch)
                    if math.dist(walk1,walk2)<.8:continue
                    # Never overwrite any neighbor or block a previously
                    # accepted walk; a small amount of obstructing
                    # landscaping may be removed to form a usable frontage.
                    obstacles=[p for p in nearby(pos,rr+50) if p is not house and p["id"] not in remove and
                      (math.dist(pos,center(p))<rr+rad(p)+.8 or
                       dist_segment(center(p),walk1,walk2)<rad(p)+1)]
                    if any(p["type"] not in ("oak","pine","bush","planter","garden") for p in obstacles):continue
                    if any(dist_segment(pos,s,e)<rr+w for s,e,w in walks):continue
                    return pos,walk1,walk2,math.degrees(math.atan2(-ny,-nx))-90,obstacles
        return None
    walks=[];remove=set()
    for house in houses:
        old=center(house)
        chosen=fit(house,old)
        if not chosen:continue
        pos,s,e,angle,obstacles=chosen
        for p in obstacles:remove.add(p["id"])
        # Remove obsolete front-yard bushes/planters only; unrelated
        # structures, props, residential art and all gameplay IDs stay stable.
        for c in a.cells(old,rad(house)+2):grid[c]=[p for p in grid[c] if p is not house and p["id"] not in remove]
        house.update(**xy(pos),rotation=round(angle%360,3))
        for c in a.cells(pos,rad(house)+2):grid[c].append(house)
        walks.append((s,e,1.1))
        midpoint=((s[0]+e[0])/2,(s[1]+e[1])/2)
        props.append({"id":"prop-front-walk-"+house["id"],"name":house["name"]+" front sidewalk","type":"sidewalk",
                      **xy(midpoint),"rotation":0,"scale":1,"assetSize":[round(abs(e[0]-s[0])+2,3),round(abs(e[1]-s[1])+2,3)],
                      "sidewalkWidth":1.8,"sidewalkPoints":[[round(p[0]-midpoint[0],3),round(p[1]-midpoint[1],3)] for p in (s,e)]})
    a.doc["props"]=[p for p in props if p["id"] not in remove]

def container_drift_yard(a):
    """Bluewater freight practice yard with an actual directed drift course.

    Post-layout addition preserves existing RNG, authored stable IDs,
    old race/contract coordinates and underground Blackline routes.
    """
    # Two grade-ground junctions connect to the existing surface freight
    # artery; both loop accesses are physically reachable. Unlike a
    # one-mouth closed road, the lane graph has two distinct loop nodes.
    a.road("drift-west-access","Bluewater Yard West Gate",[(2350,1150),(2350,1195)],
           "service",12,2,"asphalt",0)
    a.road("drift-east-access","Bluewater Yard East Gate",[(2570,1150),(2570,1195)],
           "service",12,2,"asphalt",0)
    a.road("drift-loop","Bluewater Container Drift Course",
      [(2450,1195),(2570,1195),(2650,1195),
       (2700,1220),(2700,1260),(2655,1282),(2590,1270),(2530,1258),(2470,1282),
       (2410,1270),(2350,1258),(2290,1282),(2240,1272),(2220,1245),(2220,1220),
       (2265,1195),(2350,1195),(2450,1195)],
      "service",18,2,"asphalt",0,True)
    for road in a.doc["roads"][-3:]:road.update(markings=False,shoulder=0,drawOrder=-5)
    # This route is for optional scoring/navigation; the continuous asphalt
    # yard above it defines the visible freestyle surface, below all props.
    # Remove only reserve foliage in the new dedicated asphalt yard.
    # Other buildings, original car-safe forecourts and service assets stay.
    a.doc["props"]=[p for p in a.doc["props"] if not
      (p["name"]=="Blackline reserve pines" and 2178<=p["x"]<=2750 and 1163<=p["y"]<=1322)]
    a.rect("bluewater-yard","Bluewater shipping and drift yard","asphalt",2180,1165,2750,1320,2)
    # The native junction pass has a fixed z=4 lower bound, even where
    # both connecting service roads are explicitly beneath the yard.
    # Fill ONLY the empty gate-mouth/crossing envelopes with matching
    # asphalt at a higher author band (final +1 after normalization).
    # This leaves the through-road, existing container art and all
    # collision/routing untouched; the actual vehicle is drawn above it.
    for key,x in (("west",2350),("east",2570)):
        a.rect("bluewater-"+key+"-gate-mouth","Bluewater "+key+" gate curb blend",
               "asphalt",x-7.0,1161.8,x+7.0,1166.5,5)
        a.rect("bluewater-"+key+"-gate-apron","Bluewater "+key+" gate asphalt blend",
               "asphalt",x-19,1177,x+19,1209,5)
    # Testing Map's published yard has original 19.2 x 6.4m containers
    # linked nose-to-tail and angled around the drift line. Build our own
    # continuous curved wall sections from the hidden scoring route. Their
    # nominal art lengths are adjusted to the actual fitted, color-specific
    # collider extents measured in the immutable Testing Map reference.
    path=a.paths["drift-loop"]
    segments=list(zip(path,path[1:]))
    for key in ("drift-west-access","drift-east-access"):
        segments.extend(zip(a.paths[key],a.paths[key][1:]))
    art=("Blue Shipping Container","Orange Shipping Container","Grey Shipping Container",
         "Purple Shipping Container","Red Shipping Container","Green Shipping Container")
    fitted=(14.47956/19.2,16.83094/19.2,16.53923/19.2,16.62762/19.2,14.80663/19.2,14.88619/19.2)
    originals=list(a.doc["props"])
    nearby_roads=[]
    for index,road_path in enumerate(a.paths.values()):
        road=a.doc["roads"][index];grade=road.get("elevation",{})
        if grade and max(grade["start_layer"],grade["end_layer"])<0:continue
        for u,v in zip(road_path,road_path[1:]):
            if max(u[0],v[0])>=2140 and min(u[0],v[0])<=2780 and max(u[1],v[1])>=1120 and min(u[1],v[1])<=1360:
                nearby_roads.append((u,v,road["width"]*.575))
    placed=[]
    def polyline_samples(points,step=16.0):
        out=[points[0]]
        remaining=step
        for start,end in zip(points,points[1:]):
            length=math.dist(start,end)
            if length<1e-8:continue
            dx,dy=(end[0]-start[0])/length,(end[1]-start[1])/length
            station=remaining
            while station<=length:
                out.append((start[0]+station*dx,start[1]+station*dy));station+=step
            remaining=station-length
        return out
    def add_segment(start,end,side,index):
        span=math.dist(start,end)
        if span<10:return
        p=((start[0]+end[0])/2,(start[1]+end[1])/2)
        x,y=p
        # Keep entire 150 x 130m east end open and two wide entry gaps.
        if x>2590 or x<2193 or y<1167 or y>1316:return
        color=len(placed)%len(art)
        # Adjacent collider ends meet within 15cm; angled joints have only
        # a modest corner overlap, unlike deeply stacked physical obstacles.
        size=[round((span+.15)/fitted[color],3),6.4]
        radius=math.hypot(*size)*.5
        if any(dist_segment(p,u,v)<radius+half+4.01 for u,v,half in nearby_roads):return
        if any(math.dist(p,q)<radius+rr+.5 for q,rr,wall,j in placed
               if wall!=side or abs(j-index)>1):return
        if any(math.dist(p,(q["x"],q["y"]))<math.hypot(*q.get("assetSize",EDITOR_PROP_STYLES[q["type"]][1]))*.5*q.get("scale",1)+radius+.5
               for q in originals if abs(q["x"]-x)<50 and abs(q["y"]-y)<50):return
        asset=a.art[art[color]]
        placed.append((p,radius,side,index))
        a.doc["props"].append({"id":f"prop-drift-container-{len(placed):03d}",
            "name":f"Bluewater container wall {side} {index:03d}","type":asset["type"],**xy(p),
            "rotation":round(math.degrees(math.atan2(end[1]-start[1],end[0]-start[0])),3),"scale":1,
            "assetId":asset["id"],"assetPath":asset["path"],"assetCollision":asset["collision"],"assetSize":size})
    # Offset both sides of the true continuous route. Angles follow the
    # sampled wall tangent, not a row of axis-aligned isolated props.
    loop=path[:-1]
    for side in (-1,1):
        offset=[]
        for i,p in enumerate(loop):
            before,after=loop[(i-2)%len(loop)],loop[(i+2)%len(loop)]
            dx,dy=after[0]-before[0],after[1]-before[1];length=math.hypot(dx,dy)
            if length<1e-8:continue
            offset.append((p[0]-side*dy/length*27.0,p[1]+side*dx/length*27.0))
        offset.append(offset[0])
        samples=polyline_samples(offset)
        for i,(u,v) in enumerate(zip(samples,samples[1:])):
            add_segment(u,v,str(side),i)
    # Additional freeform angled islands on the north/south perimeter and
    # inside the broad west pad. Each chain is joined at its true endpoints.
    for label,anchors in (
        ("loading-west",[(2194,1190),(2194,1214),(2208,1228)]),
        ("inner-bend",[(2330,1236),(2362,1236),(2382,1224)]),
        ("inner-slalom",[(2435,1230),(2466,1230),(2482,1245)]),
        ("south-apron",[(2440,1308),(2470,1308),(2490,1295)]),
    ):
        samples=polyline_samples(anchors,14.0)
        for i,(u,v) in enumerate(zip(samples,samples[1:])):add_segment(u,v,label,i)
    # Interrupt the long tidy rows with staggered loading-bay crossovers.
    # Preserve original IDs and colors for remaining walls; the northern
    # and southern mouths are intentionally offset from one another.
    breaks={"-1":{37,38,43,44,49,50}, "1":{3,4,34,35,36,37,38,42,43}}
    def omitted(p):
        if not p["id"].startswith("prop-drift-container-"):return False
        side,index=p["name"].split()[-2:]
        return int(index) in breaks.get(side,set())
    a.doc["props"]=[p for p in a.doc["props"] if not omitted(p)]
    # Two irregular storage pods. Real individual original solid containers
    # are grouped side by side; the top-down original art has no stack sprite.
    # These are physical islands within the level asphalt, not road markings.
    def pod(label,center,angle,layout):
        rad=math.radians(angle);c,s=math.cos(rad),math.sin(rad)
        for i,(u,v,color) in enumerate(layout):
            p=(center[0]+u*c-v*s,center[1]+u*s+v*c)
            size=[round(16.15/fitted[color],3),6.4]
            radius=math.hypot(*size)*.5
            if any(dist_segment(p,x,y)<radius+half+4.01 for x,y,half in nearby_roads):
                raise ValueError(f"pod {label} intersects route: {p}")
            asset=a.art[art[color]]
            a.doc["props"].append({"id":f"prop-drift-container-pod-{label}-{i:02d}",
                "name":f"Bluewater clustered container {label} {i:03d}","type":asset["type"],**xy(p),
                "rotation":angle,"scale":1,"assetId":asset["id"],"assetPath":asset["path"],
                "assetCollision":asset["collision"],"assetSize":size})
    pod("east",(2638,1235),-17,[(-8,0,0),(8,0,1),(-8,5.4,2),(8,5.4,3)])
    pod("loading",(2359,1223),12,[(0,-2.7,4),(0,2.7,5)])
    # A staging and practice pad on both ends of the freight corridor;
    # no obstacle in the actual course or any gate/run-off.
    for x,y in [(2200,1190),(2730,1190),(2200,1298),(2730,1298)]:
        a.doc["props"].append({"id":f"prop-drift-lamp-{x}-{y}","name":"Bluewater yard floodlight",
            "type":"streetlight",**xy((x,y)),"rotation":0,"scale":1})
    start=min(range(len(path)),key=lambda i:math.dist(path[i],(2425,1195)))
    ordered=path[start:-1]+path[:start]
    gates=[p for p in ordered[::max(1,len(ordered)//24)] if
           all(math.dist(p,q)>23 for q in [(2350,1195),(2570,1195)])]
    a.race("container-drift","Bluewater Container Drift",gates,"rookie",laps=2,level=1,
           cash=1200,xp=170,focus="drift",grade="E")
    a.doc["races"][-1].update(competition="drift",drift_from=0,drift_to=100,drift_goal=700)

def city_infill(a):
    """Fill the existing city street grid with walkable mixed-use frontage.

    This is a final, independent, deterministic authoring pass. Existing
    landmark footprints, home walks, parking, service forecourts, roads,
    yards, parks, race starts, tunnels and all event IDs remain protected.
    Only landscaping in a newly occupied commercial parcel is replaced.
    """
    props=a.doc["props"]
    grid=defaultdict(list)
    roads=defaultdict(list)
    frontage_segments=[]
    removed=set()
    def center(p):return (p["x"],p["y"])
    def radius(p):
        return math.hypot(*p.get("assetSize",EDITOR_PROP_STYLES[p["type"]][1]))*.5*p.get("scale",1)
    def add(p):
        for cell in a.cells(center(p),radius(p)+2):grid[cell].append(p)
    def rectangle_overlaps(pos,size,angle,other):
        # Conservative art bounds, not just the fitted collision AABB.
        # Oriented separating-axis test allows adjacent shopfronts to sit
        # shoulder-to-shoulder with a 1.5m gap instead of diagonal circles.
        def axes(rotation):
            r=math.radians(rotation)
            return ((math.cos(r),math.sin(r)),(-math.sin(r),math.cos(r)))
        aa=axes(angle);bb=axes(other.get("rotation",0))
        oo=other.get("assetSize",EDITOR_PROP_STYLES[other["type"]][1])
        ss=other.get("scale",1)
        off=(other["x"]-pos[0],other["y"]-pos[1])
        dot=lambda a,b:a[0]*b[0]+a[1]*b[1]
        for axis in aa+bb:
            ra=sum((size[i]*.5+.75)*abs(dot(aa[i],axis)) for i in range(2))
            rb=sum((oo[i]*ss*.5+.75)*abs(dot(bb[i],axis)) for i in range(2))
            if abs(dot(off,axis))>=ra+rb:return False
        return True
    for p in props:add(p)
    for i,(key,path) in enumerate(a.paths.items()):
        r=a.doc["roads"][i];e=r.get("elevation",{})
        if e and max(e["start_layer"],e["end_layer"])<0:continue
        for s,t in zip(path,path[1:]):
            if math.dist(s,t)<.01:continue
            half=r["width"]*.575
            edge=half+r["sidewalkWidth"]+1.6
            mid=((s[0]+t[0])*.5,(s[1]+t[1])*.5)
            for cell in a.cells(mid,math.dist(s,t)*.5+edge):roads[cell].append((s,t,edge))
            if r["sidewalkWidth"]>0 and not e:frontage_segments.append((s,t,r))
    protected_walks=[]
    for p in props:
        if p["type"]!="sidewalk":continue
        points=[(p["x"]+x,p["y"]+y) for x,y in p["sidewalkPoints"]]
        protected_walks.extend((s,t,p["sidewalkWidth"]*.5+.8) for s,t in zip(points,points[1:]))
    vegetation={"oak","pine","bush","planter","garden"}
    shops=["ConnectedBuilding1","ConnectedBuilding2","ConnectedBuilding3","ConnectedBuilding4",
           "ConnectedBuilding5","CornerShop","Diner"]
    offices=["Apartment","Apartment2","Hotel","Office1","Office2","Office3",
             "Large Office","Skyscraper","Skyscraper2","Skyscraper3","Skyscraper4"]
    # Local RNG, independent of all established authored scenery.
    rng=random.Random(SEED+775)
    serial=125 # never reuse a removed cosmetic prop identity
    accepted=0
    def near(pos,r):
        return {p["id"]:p for c in a.cells(pos,r) for p in grid[c] if p["id"] not in removed}.values()
    def attempt(p,front,normal,road,art,size,label):
        nonlocal serial,accepted
        if accepted>=132:return False
        r=math.hypot(*size)*.5
        nx,ny=normal
        half=road["width"]*.575
        walk=road["sidewalkWidth"]
        # Exact connection to both authored and published sidewalks.
        start_offset=max(road["width"]*.5+walk*.5,min(road["width"]*.5+walk+.2,half-.2))
        s=(front[0]+nx*start_offset,front[1]+ny*start_offset)
        t=(p[0]-nx*size[1]*.5,p[1]-ny*size[1]*.5)
        if math.dist(s,t)<1 or math.dist(s,t)>28:return False
        if any(dist_segment(p,u,v)<r+edge for c in a.cells(p,r) for u,v,edge in roads[c]):return False
        if any(math.dist(p,c)<r+reserve+3 or dist_segment(c,s,t)<reserve+1 for c,reserve in a.clear_spaces):return False
        if any(dist_segment(p,u,v)<r+w+3 for u,v,w in a.access_lanes):return False
        if any(dist_segment(p,u,v)<r+w for u,v,w in protected_walks):return False
        angle=round((math.degrees(math.atan2(-ny,-nx))-90)%360,3)
        obstructed=[]
        for other in near(p,r+35):
            if other["type"]=="sidewalk":continue
            rr=radius(other)
            overlap=(rectangle_overlaps(p,size,angle,other)
                     if other["type"] in ("building","house","garage","warehouse")
                     else math.dist(p,center(other))<r+rr+1.5)
            if overlap or dist_segment(center(other),s,t)<rr+1:
                if other["type"] not in vegetation:return False
                obstructed.append(other)
        # No service driveway is ever converted into a building parcel.
        # Walks remain non-solid and may cross only pedestrian frontage.
        for other in obstructed:removed.add(other["id"])
        serial+=1;accepted+=1
        asset=a.art[art]
        assert asset["path"].endswith(".png") and "/Skyline/" not in asset["path"] and "/Breakwater/" not in asset["path"]
        ident=f"prop-city-infill-{serial:03d}"
        b={"id":ident,"name":label+" "+art,"type":asset["type"],**xy(p),
           "rotation":angle,"scale":1,
           "assetId":asset["id"],"assetPath":asset["path"],"assetCollision":asset["collision"],"assetSize":list(size)}
        props.append(b);add(b)
        mid=((s[0]+t[0])*.5,(s[1]+t[1])*.5)
        props.append({"id":"prop-city-walk-"+ident,"name":label+" pedestrian entry","type":"sidewalk",
                      **xy(mid),"rotation":0,"scale":1,"assetSize":[round(abs(t[0]-s[0])+2,3),round(abs(t[1]-s[1])+2,3)],
                      "sidewalkWidth":1.8,"sidewalkPoints":[[round(z[0]-mid[0],3),round(z[1]-mid[1],3)] for z in (s,t)]})
        protected_walks.append((s,t,1.5))
        return True
    # Preserve exact prior city building identities/positions wherever the
    # new street grid, parking parcels and genuine entrances permit. Only
    # incompatible cosmetic parcels are redesigned; no stale ID is reused.
    prior=json.loads((ROOT/"worlds/published/source-fd481dd3db9f9d16873b.world.json").read_bytes())
    prior_props={p["id"]:p for p in prior["props"]}
    prior_yards={r["id"]:r for r in a.doc["regions"] if r["id"].startswith("region-central-yard-")}
    for b in prior["props"]:
        if not b["id"].startswith("prop-city-infill-"):continue
        p=center(b);size=b["assetSize"];r=radius(b);angle=b["rotation"]
        if any(dist_segment(p,u,v)<r+edge for c in a.cells(p,r) for u,v,edge in roads[c]):continue
        if any(math.dist(p,c)<r+reserve+3 for c,reserve in a.clear_spaces):continue
        if any(dist_segment(p,u,v)<r+w+3 for u,v,w in a.access_lanes):continue
        if any(dist_segment(p,u,v)<r+w for u,v,w in protected_walks):continue
        walk=prior_props.get("prop-city-walk-"+b["id"])
        if walk:
            s,t=[(walk["x"]+q[0],walk["y"]+q[1]) for q in walk["sidewalkPoints"]]
            # An established door path cannot be severed by a new alley,
            # private driveway, parking lot or service route.
            samples=[(s[0]+(t[0]-s[0])*i/20,s[1]+(t[1]-s[1])*i/20) for i in range(21)]
            if any(dist_segment(q,u,v)<w+1 for q in samples for u,v,w in a.access_lanes):continue
            if any(dist_segment(q,u,v)<a.doc["roads"][idx]["width"]*.575+1
                   for idx,path in enumerate(a.paths.values()) if idx>=61
                   for u,v in zip(path,path[1:]) for q in samples):continue
        obstructed=[]
        for other in near(p,r+35):
            if other["type"]=="sidewalk":continue
            rr=radius(other)
            overlap=(rectangle_overlaps(p,size,angle,other) if other["type"] in ("building","house","garage","warehouse")
                     else math.dist(p,center(other))<r+rr+1.5)
            if overlap or (walk and dist_segment(center(other),s,t)<rr+1):
                if other["type"] not in vegetation:break
                obstructed.append(other)
        else:
            for other in obstructed:removed.add(other["id"])
            props.append(b);add(b);accepted+=1
            if walk:
                props.append(walk);protected_walks.append((s,t,1.5))
            else:
                x=340+math.floor((p[0]-340)/160)*160
                y=650+math.floor((p[1]-650)/150)*150
                yard=prior_yards.get(f"region-central-yard-{x}-{y}")
                if yard:yard.update(name="Mixed-use paved courtyard",biome="city")
    parks={(660,800),(820,650),(340,950),(980,950)}
    # Redevelop the vacant perimeter bays of the already-zoned city blocks.
    # More compact storefronts beside existing shopfronts; taller offices and
    # apartments on Eastgate; parks and ordinary homes stay distinguishable.
    blocks=[(x,y,x+160,y+150) for x in range(340,1140,160) for y in range(650,1250,150)
            if (x,y) not in parks]
    # Northern arrival avenue and two residential edges gain mixed-use
    # neighborhood clusters, leaving the actual groves/track reserve intact.
    blocks += [(610,430,660,600),(660,430,730,600),(1080,430,1140,605),
               (1140,430,1210,605),(1140,650,1235,800),(1140,800,1235,950),
               (1140,950,1235,1100)]
    for x0,y0,x1,y1 in blocks:
        mixed=(x0<660 and y0>=950) or (x0>=980 and y0>=950) or x0>=1140
        tower=x0>=820 and y0<950 and x1<=1140
        label="Eastgate infill" if tower else "Neighborhood mixed-use" if mixed else "Market infill"
        # Candidate positions along block face, staggered at about one
        # storefront width. More than one plausible site may fit each gap.
        for axis in (0,1):
            lo,hi=(x0,x1) if axis==0 else (y0,y1)
            nlo,nhi=(y0,y1) if axis==0 else (x0,x1)
            for edge,side in ((nlo,1),(nhi,-1)):
                for v in range(lo+20,hi-18,7):
                    q=(v,edge) if axis==0 else (edge,v)
                    matching=[]
                    for s,t,road in frontage_segments:
                        d=dist_segment(q,s,t)
                        if d<.15:matching.append(road)
                    if not matching:continue
                    road=matching[0]
                    normal=(0,side) if axis==0 else (side,0)
                    # Alternating narrow and deep footprints preserve a
                    # coherent street wall without repeating one big block.
                    choices=offices if tower else shops+offices[:2] if mixed else shops+offices[:4]
                    art=rng.choice(choices)
                    big=art in offices
                    size=(rng.choice((15,17,19)),rng.choice((21,24,26))) if big else (rng.choice((10,12,14)),rng.choice((15,17,19)))
                    radius_m=math.hypot(*size)*.5
                    base=road["width"]*.575+road["sidewalkWidth"]+radius_m+2
                    for extra in (0,4,8,10,12):
                        setback=base+extra
                        p=(q[0]+normal[0]*setback,q[1]+normal[1]*setback)
                        if not x0+radius_m+2<=p[0]<=x1-radius_m-2 or not y0+radius_m+2<=p[1]<=y1-radius_m-2:continue
                        if attempt(p,q,normal,road,art,size,label):break
    # Behind the street-facing shops, the commercial blocks contain
    # usable internal paved courtyards. Fill part of those vacant interiors
    # with rear-facing apartments and small office wings instead of another
    # empty lawn. Preserve the designated park and residential gardens.
    courtyard_ids={r["id"]:r for r in a.doc["regions"] if r["id"].startswith("region-central-yard-")}
    for x0,y0,x1,y1 in blocks:
        yard=courtyard_ids.get(f"region-central-yard-{x0}-{y0}")
        if not yard:continue
        # Keep a continuous 8m central pedestrian spine; do not pave entire
        # private residential blocks. Existing side-facing entries and the
        # new front walks connect to the surrounding public sidewalks.
        added=0
        for py in (y0+51,y0+99,y0+38,y0+112,y0+43,y0+107,y0+30,y0+120):
            for px in (x0+49,x0+80,x0+111,x0+30,x0+130,x0+40,x0+60,x0+70,x0+90,x0+100,x0+120):
                art=rng.choice(offices[:7] if x0>=820 else shops+offices[:4])
                size=(rng.choice((13,15,17)),rng.choice((18,20,22)))
                r=math.hypot(*size)*.5
                pos=(px,py)
                if abs(py-(y0+75))<r+4:continue
                if any(dist_segment(pos,u,v)<r+edge for c in a.cells(pos,r) for u,v,edge in roads[c]):continue
                if any(math.dist(pos,c)<r+reserve+3 for c,reserve in a.clear_spaces):continue
                if any(dist_segment(pos,u,v)<r+w+3 for u,v,w in a.access_lanes):continue
                if any(dist_segment(pos,u,v)<r+w for u,v,w in protected_walks):continue
                angle=0 if py<y0+75 else 180
                overlaps=[o for o in near(pos,r) if o["type"]!="sidewalk" and
                         (rectangle_overlaps(pos,size,angle,o) if o["type"] in ("building","house","garage","warehouse")
                          else math.dist(pos,center(o))<r+radius(o)+1.5)]
                if any(o["type"] not in vegetation for o in overlaps):continue
                for o in overlaps:removed.add(o["id"])
                if accepted>=132:break
                serial+=1;added+=1;accepted+=1
                asset=a.art[art]
                b={"id":f"prop-city-infill-{serial:03d}","name":"Market courtyard "+art,
                   "type":asset["type"],**xy(pos),"rotation":0 if py<y0+75 else 180,"scale":1,
                   "assetId":asset["id"],"assetPath":asset["path"],"assetCollision":asset["collision"],"assetSize":list(size)}
                props.append(b);add(b)
                if added>=6:break
            if added>=6:break
        if added:
            yard.update(name="Mixed-use paved courtyard",biome="city")
    a.doc["props"]=[p for p in props if p["id"] not in removed]

def build_prior_layout():
    a=Author()
    road_layout(a);blackline_roads(a);terrain(a);races(a);blackline_races(a);landmarks(a);streetscape(a);blackline_scenery(a);relief(a)
    frontage(a);container_drift_yard(a);parking_access_layout(a,EDITOR_PROP_STYLES);city_infill(a);align_urban_frontage(a,EDITOR_PROP_STYLES);attach_storefronts(a,EDITOR_PROP_STYLES,ROOT)
    # The native Map Builder maps source IDs to baked road indices. Keep
    # human-readable symbolic keys private to the generator and emit the
    # exact sequential road IDs expected by editor picking and topology.
    for index,road in enumerate(a.doc["roads"]):
        road["id"]=f"road-{index}"
    # Every terrain overlay belongs below the original scenery and actual
    # road artwork. Positive authored layer order is an overpaint band,
    # not merely relative terrain ordering; normalize while retaining the
    # exact order between base, district, parcel, forecourt and coast.
    for region in a.doc["regions"]:
        region["drawOrder"]-=4
    return a.doc

def build_streetwalls():
    """Extend the exact previous immutable world; reconstruct its road and
    access reservations, not thousands of already-approved scenery props."""
    from haven_parking_layout import polygon_rectangle,closest,edges
    a=Author()
    road_layout(a);blackline_roads(a);landmarks(a)
    a.doc=json.loads((ROOT/"worlds/published/source-285660d1210811a058f9.world.json").read_bytes())
    a.paths={}
    for r in a.doc["roads"]:
        a.paths[r["id"]]=path_of([(p["x"],p["y"]) for p in r["points"]])
    flat=[]
    for r,path in zip(a.doc["roads"],a.paths.values()):
        if r.get("elevation") or r["roadClass"] in ("railway","track") or r["surface"] not in ("asphalt","concrete"):continue
        flat.extend(zip(path,path[1:]))
    for p in a.doc["props"]:
        if p["type"]!="parking":continue
        center=(p["x"],p["y"])
        q=min((closest(center,s,t) for s,t in flat),key=lambda z:math.dist(center,z))
        w,h=p["assetSize"];scale=p.get("scale",1)
        hull=polygon_rectangle(center,(w*scale,h*scale),p["rotation"])
        entry=min((closest(q,s,t) for s,t in edges(hull)),key=lambda z:math.dist(q,z))
        a.access_lanes.append((entry,q,p["entranceWidth"]*.5+1))
    attach_storefronts(a,EDITOR_PROP_STYLES,ROOT)
    return a.doc

def build_shared_frontage():
    """Consolidate only new row paths from the exact proven streetwall map."""
    from haven_shared_frontage import consolidate
    doc=json.loads((ROOT/"worlds/published/source-44f9e6378d4922072ad2.world.json").read_bytes())
    consolidate(doc)
    return doc

def build():
    """Normalize same-sprite structures and connect functional frontage parking."""
    from haven_uniform_buildings import normalize,BASE
    from haven_commercial_access import compose
    from haven_pawn_relocation import relocate
    doc=json.loads((ROOT/f"worlds/published/source-{BASE}.world.json").read_bytes())
    archive=json.loads((ROOT/f"worlds/published/world-{BASE}.world.json").read_bytes())
    normalized=normalize(doc,archive)
    commercial=compose(normalized,json.loads((ROOT/"worlds/published/world-e6bea7fb661375ce9602.world.json").read_bytes()))
    return relocate(commercial,json.loads((ROOT/"worlds/published/world-cf1b9c5595966991bbe7.world.json").read_bytes()))

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output",type=Path,default=ROOT/"map-editor/maps/haven-reach.world.json")
    args=parser.parse_args()
    doc=build()
    args.output.parent.mkdir(parents=True,exist_ok=True)
    args.output.write_text(json.dumps(doc,sort_keys=True,separators=(",",":"),allow_nan=False)+"\n",encoding="utf-8")
    print({k:len(doc[k]) for k in ("roads","regions","props","markers","races")})

if __name__=="__main__":main()
