"""Crown Harbor's independently authored northern districts.

Composition order: roads, terrain, events, scenery. All map coordinates are
metres in the 4200×3000 source; connector endpoints are shared with the city's
North Boulevard. No file writes, publication, or runtime-only derived props.
"""
from __future__ import annotations
import math
import random

# Public link coordinates reserved by the master city author.
MOUNTAIN_WEST=(540,900)
MOUNTAIN_EAST=(1260,900)
RALLY_WEST=(1740,900)
RALLY_EAST=(2340,900)
MOTOR_MAIN=(3150,900)
MOTOR_DRAG=(3900,900)

def roads(a):
    # A flowing Alpine-style ascent, with wide, rounded switchbacks and
    # enough separation between parallel arms for landscaping and rails.
    a.road("north-pass","Crown Mountain Pass",[
        MOUNTAIN_WEST,(540,790),(430,744),(262,720),(175,655),
        (175,600),(240,555),(480,545),(650,530),(712,465),
        (686,407),(600,383),(365,389),(236,367),(175,305),
        (215,242),(320,220),(535,219),(630,180),(748,142),
        (865,150),(953,218),(951,286),(872,346),(838,408),
        (907,485),(980,500),(1050,500)],
        "mountain",12,2,"asphalt",0,True)
    a.doc["roads"][-1]["autoGuardrails"]={"left":[5,96],"right":[5,96]}
    # Real 110m / 110m approach ramps, a two-portal covered carriageway
    # under the rocky ridge, and a surface return to the north arterial.
    a.road("north-tunnel-west","Crown Tunnel West Portal",[(1050,500),(1160,500)],
           "mountain",14,2,"asphalt",0,True,(0,-1))
    a.road("north-tunnel","Crown Ridge Tunnel",[(1160,500),(1320,500)],
           "mountain",14,2,"asphalt",0,True,(-1,-1))
    a.road("north-tunnel-east","Crown Tunnel East Portal",[(1320,500),(1430,500)],
           "mountain",14,2,"asphalt",0,True,(-1,0))
    # Keep a full 50 m straight after the ramp before a generous bend;
    # a turn at the cut mouth catches a real vehicle on the trench wall.
    a.road("north-pass-return","Crown Pass East Approach",[(1430,500),(1480,500),(1497,506),(1510,524),(1514,550),(1510,590),(1490,650),(1435,718),(1360,765),(1300,810),MOUNTAIN_EAST],
           "mountain",13,2,"asphalt",0,True)
    # A separate low-speed scenic lookout, no cul-de-sac on the main pass.
    a.road("north-lookout","Summit View Lay-by",[(748,142),(744,83),(900,83),(953,218)],
           "service",9,2,"asphalt",0,True)

    # One long forest dirt circuit and paved staging approaches. The
    # bottom straight is split at two genuine, easily navigated gates.
    loop=[(1740,720),(1910,720),(2130,720),(2340,720),(2490,695),
          (2600,610),(2580,518),(2450,478),(2390,395),(2495,300),
          (2530,205),(2440,140),(2310,128),(2215,194),(2140,290),
          (2040,318),(1950,250),(1890,144),(1770,124),(1650,170),
          (1570,257),(1600,343),(1750,390),(1830,467),(1780,546),
          (1635,565),(1570,630),(1610,692),(1740,720)]
    a.road("north-rally","Crown Forest Rally Course",loop,"country",13,2,"dirt",0,True)
    a.doc["roads"][-1]["trafficEnabled"]=False
    a.road("north-rally-west","Forest Rally West Gate",[RALLY_WEST,(1740,785),(1740,720)],
           "country",12,2,"asphalt",0,True)
    a.road("north-rally-east","Forest Rally Service Entrance",[RALLY_EAST,(2340,810),(2340,720)],
           "country",12,2,"asphalt",0,True)
    # Genuine forestry connector through the forest reserve; both ends meet
    # the circuit rather than creating unconnected decorative road stubs.
    a.road("north-rally-spur","Pine Camp Service Track",[
        (a.checkpoint("north-rally",(1950,250))),(1950,405),(2050,495),(2170,540),
        a.checkpoint("north-rally",(2340,720))],"country",10,2,"gravel",0,True)

    # Purpose-built tarmac circuit, varied flowing bends and one long
    # grandstand/start straight. All race gates sit on the real spline.
    circuit=[(3150,680),(3320,680),(3470,680),(3560,642),(3600,565),
             (3570,500),(3470,460),(3360,468),(3305,418),(3325,345),
             (3460,315),(3580,260),(3565,175),(3470,132),(3280,132),
             (3090,155),(2910,240),(2865,332),(2900,416),(3025,457),
             (3060,520),(2960,585),(2980,638),(3050,680),(3150,680)]
    a.road("north-circuit","Crown Motorsport Grand Prix Circuit",circuit,
           "track",20,2,"track",0,True)
    a.doc["roads"][-1]["trafficEnabled"]=False
    # Actual paddock lane accesses the track at its authored closure; a
    # parallel pit/service return is a second entrance on a straight.
    a.road("north-main-gate","Motorsport Park Main Gate",[MOTOR_MAIN,(3150,800),(3150,680)],
           "service",13,2,"asphalt",0,True)
    a.road("north-pit-lane","Grand Prix Pit Lane",[(3150,800),(3280,790),(3420,790),(3470,740),(3470,680)],
           "service",12,2,"asphalt",0,True)
    a.doc["roads"][-1]["trafficEnabled"]=False

    # The drag straight is completely separate from the circuit, with
    # run-off and a parallel service road to return without crossing racers.
    a.road("north-drag","Crown Quarter Mile Straight",[(3900,740),(3900,120)],
           "track",16,2,"track",0,True)
    a.doc["roads"][-1]["trafficEnabled"]=False
    a.road("north-drag-return","Drag Strip Return Road",[(3900,120),(3985,93),(4060,150),(4060,660),(4040,735),(3980,780),(3900,740)],
           "service",12,2,"asphalt",0,True)
    a.road("north-drag-gate","Drag Strip Entrance",[MOTOR_DRAG,(3900,820),(3900,740)],
           "service",13,2,"asphalt",0,True)
    # The drift arena is a large free-drive slab plus a genuine ring road,
    # so there is also an authored scored drift event on real ground.
    drift=[(3705,738),(3705,691),(3740,659),(3790,659),(3830,691),
           (3830,756),(3790,801),(3740,801),(3705,770),(3705,738)]
    a.road("north-drift","Crown Drift Arena Loop",drift,"track",12,2,"track",0,True)
    a.doc["roads"][-1]["trafficEnabled"]=False
    a.road("north-drift-gate","Drift Arena Access",[(3900,820),(3815,850),(3740,835),(3740,801)],
           "service",10,2,"asphalt",0,True)


def terrain(a):
    a.region("north-mountains","Crown Granite Mountains","mountain",[
        (80,80),(1395,80),(1395,650),(1320,810),(1180,835),(930,780),
        (720,820),(450,810),(200,835),(80,760)],-3)
    a.region("north-mountain-forest","Crown lower wooded slopes","forest",[
        (85,700),(220,780),(540,810),(720,750),(960,720),(1190,760),
        (1390,685),(1395,840),(82,840)],-2)
    # A genuine impassable mountain mass over the tunnel bore. Its polygon
    # deliberately leaves all exposed roads clear; open portal ramps carve
    # their own physical trench while the covered tunnel retains the roof.
    a.region("north-ridge-core","Crown Ridge Granite Face","mountain",[
        (1130,340),(1270,310),(1360,360),(1373,530),(1300,580),(1240,552),(1230,455)],-1)
    a.doc["regions"][-1].update(barrier=True,elevation=12)
    for i,poly in enumerate([
        [(90,105),(200,82),(280,100),(260,180),(160,218),(90,195)],
        [(325,273),(565,268),(625,300),(565,338),(325,338)],
        [(270,590),(445,586),(485,630),(410,668),(280,661)],
        [(750,275),(823,256),(848,300),(799,347),(736,324)],
    ]):
        a.region("north-rock-shelf-"+str(i),"Exposed granite shelf","rock",poly,-1)
    a.region("north-forest","Pine Crown Forest","forest",[
        (1450,80),(2700,80),(2700,770),(2550,840),(2350,815),(2070,840),
        (1800,812),(1460,845)],-2)
    # Dirt clearings beside the rally course; never change collision bands.
    for key,box in [("camp",(1810,745,1960,835)),("service",(2380,745,2525,835)),
                    ("inner",(1920,420,2030,475))]:
        a.rect("north-rally-"+key+"-terrain","Rally "+key+" clearing","dirt",*box,0)
    a.region("north-motorsport","Crown Motorsport Park","grass",[
        (2780,80),(4110,80),(4110,790),(4040,855),(2790,855)],-1)
    a.rect("north-paddock","Grand Prix paved paddock","asphalt",3060,728,3515,845,0)
    a.rect("north-drag-staging","Drag staging and return apron","asphalt",3860,700,4080,846,0)
    a.rect("north-drag-runoff","Drag finish escape apron","asphalt",3872,85,3950,160,0)
    a.rect("north-drift-pad","Freestyle drift asphalt plaza","asphalt",3665,630,3855,830,0)
    for i,box in enumerate([(2925,272,3000,365),(3078,200,3290,255),(3380,365,3470,415),(3100,560,3240,615)]):
        a.rect("north-runoff-"+str(i),"Circuit gravel runoff","gravel",*box,0)


def _gates(path,start,spacing):
    """Distance-spaced checkpoints sampled along the actual editable spline."""
    points=[tuple(p) for p in path]
    if points[0]==points[-1]:points=points[:-1]
    first=min(range(len(points)),key=lambda i:math.dist(points[i],start))
    route=points[first:]+points[:first]+[points[first]]
    stations=[0.]
    for p,q in zip(route,route[1:]):stations.append(stations[-1]+math.dist(p,q))
    count=max(5,math.ceil(stations[-1]/spacing))
    out=[];i=0
    for n in range(count):
        at=stations[-1]*n/count
        while stations[i+1]<at:i+=1
        t=(at-stations[i])/max(.001,stations[i+1]-stations[i])
        out.append(tuple(route[i][k]+t*(route[i+1][k]-route[i][k]) for k in (0,1)))
    return out


def events(a):
    # Timed runs and real grid-defined races. Mountain sprint ends before the
    # portal; the independent underground event stays exclusively layer -1.
    mp=a.paths["north-pass"]
    path=[tuple(p) for p in mp]
    start=min(range(len(path)),key=lambda i:math.dist(path[i],(540,820)))
    a.race("crown-pass","Crown Mountain Pass Time Trial",path[start::max(1,(len(path)-start)//26)]+[path[-1]]
           if path[start::max(1,(len(path)-start)//26)][-1]!=path[-1] else path[start::max(1,(len(path)-start)//26)],
           "amateur",level=4,cash=2200,xp=260,focus="tires",grade="D",time_limit=190)
    a.race("crown-tunnel","Crown Ridge Tunnel Sprint",[(1190,500),(1240,500),(1290,500)],
           "amateur",rivals=2,level=4,cash=1500,xp=180,focus="drag",grade="D",road_layer=-1)
    # Insert a known straight start anchor into the sampled path so a grid
    # never backs up onto a turn, gate connection, or outside the road.
    rally=_gates(a.paths["north-rally"],(1910,720),105)
    a.race("crown-rally","Crown Forest Rally",rally,"amateur",laps=2,level=3,cash=2800,xp=310,focus="rally",grade="D")
    circuit=_gates(a.paths["north-circuit"],(3320,680),105)
    a.race("crown-grand-prix","Crown Grand Prix",circuit,"pro",rivals=3,laps=3,level=6,carlevel=3,cash=5100,xp=550,grade="B")
    # 402m authentic quarter-mile with a 100m braking area beyond finish.
    # Two opponents have equal station, separate lanes and real runoff.
    a.race("crown-quarter-mile","Crown Quarter Mile Drag",[(3900,650),(3900,550),(3900,450),(3900,350),(3900,248)],
           "rookie",rivals=1,cash=1100,xp=140,focus="drag",time_limit=0,grade="E")
    a.doc["races"][-1].update(formation="side_by_side",
        player_start={"x":3896.0,"y":650.0,"rotation":0.0},
        enemy_starts=[{"x":3904.0,"y":650.0,"rotation":0.0}])
    drift=_gates(a.paths["north-drift"],(3790,659),38)
    a.race("crown-drift","Crown Drift Arena",drift,"rookie",laps=2,cash=1400,xp=190,focus="drift",grade="E")
    a.doc["races"][-1].update(competition="drift",drift_from=0,drift_to=100,drift_goal=700)
    a.marker("crown-track-travel","Motorsport Park Travel","fast_travel",(3150,850),0)
    a.marker("crown-rally-travel","Crown Forest Rally Travel","fast_travel",(2340,850),0)
    a.marker("crown-mountain-travel","Crown Mountain Pass Travel","fast_travel",(540,850),0)


def scenery(a):
    rng=random.Random(897343)
    # Venue structures use exact original registered artwork. Requested
    # artwork is optional at source-development time, not a fake substitute.
    def art(name,at,rotation=0):
        if name in a.art:
            return a.prop(name,at,art=name,rotation=rotation)
        return False
    for name,at,rot in [
        ("GrandStand1",(3210,626),180),("GrandStand2",(3350,625),180),
        ("Grandstand3",(3100,202),0),("GrandStand1",(3235,198),0),
        ("Pit Garages",(3260,752),0),("Pit Garages",(3395,749),0),
        ("RacingPaddock",(3020,780),90),
    ]:
        art(name,at,rot)
    if hasattr(a,"parking_at"):
        for key,road,p,normal,size,rotation in [
            ("pit-west","north-pit-lane",(3290,790),(0,1),(52,30),0),
            ("pit-east","north-pit-lane",(3370,790),(0,1),(52,30),0),
            ("rally-west","north-rally-west",(1740,790),(1,0),(44,28),90),
            ("rally-east","north-rally-east",(2340,790),(1,0),(44,28),90),
            ("drag-west","north-drag-return",(4060,405),(-1,0),(45,28),90),
            ("drag-east","north-drag-return",(4060,505),(-1,0),(45,28),90),
        ]:
            # A straight spline can have only two stored sample vertices;
            # project to the exact centerline instead of choosing an endpoint.
            candidates=[]
            for start,end in zip(a.paths[road],a.paths[road][1:]):
                dx,dy=end[0]-start[0],end[1]-start[1]
                t=max(0,min(1,((p[0]-start[0])*dx+(p[1]-start[1])*dy)/max(1e-9,dx*dx+dy*dy)))
                q=(start[0]+dx*t,start[1]+dy*t)
                candidates.append((math.dist(p,q),q))
            foot=min(candidates)[1]
            a.parking_at("north-"+key,"Public event parking",foot,normal,size,rotation)
    else:
        # Standalone Author fixture has no city-wide access validator.
        for p,size in [((3550,800),(60,36)),((1830,780),(50,28)),((2440,780),(50,28))]:
            a.prop("Public event parking",p,kind="parking",size=size)
    # Marker-side lights/trees are excluded by the shared Author's road,
    # object, and reserved access clearance checks.
    for p in [(3080,832),(3525,825),(3645,640),(3645,817),(3858,630),(3858,825),
              (3875,675),(3930,675),(3930,260),(3875,260),(1830,825),(2450,825)]:
        a.prop("North venue lamp",p,kind="streetlight")
    # Sparse rocky faces and clustered original pine/oak/boulder scenery.
    # Terrain barrier itself blocks the highest core; solid art is never
    # deliberately placed over any road or portal.
    for at in [(1155,365),(1220,365),(1285,375),(1340,405),(1220,435),(1300,433),(1225,550),(1170,530),
               (250,320),(400,312),(550,312),(350,630),(430,630),(779,300),(790,170)]:
        art("Cliff Ridge",at,rng.choice((0,90,180,270)))
    for y in range(120,810,64):
        for x in range(115,1380,66):
            p=(x+rng.uniform(-16,16),y+rng.uniform(-16,16))
            if rng.random()<.4:continue
            # Keep open-cut portal corridors unoccluded despite underground
            # paths being intentionally absent from shared surface indexing.
            if 1040<p[0]<1375 and 465<p[1]<665:continue
            name=rng.choices(["Boulder","OakTree","Cliff Outcrop"],[.48,.42,.1])[0]
            if name=="Cliff Outcrop" and name not in a.art:name="Boulder"
            art(name,p,rng.randrange(360))
    # Large natural forest stands, not a uniform street tree grid. Keep
    # forest rally staging clear and the winding track visible between trees.
    for y in range(112,750,43):
        for x in range(1475,2690,42):
            p=(x+rng.uniform(-12,12),y+rng.uniform(-12,12))
            if rng.random()<.2:continue
            if rng.random()<.6:
                a.prop("Pine forest",p,kind="pine",scale=rng.uniform(.8,1.16))
            else:art("OakTree",p,rng.randrange(360))
    for y in (105,340,530,815):
        for x in range(2800,4100,78):
            art("OakTree",(x+rng.uniform(-8,8),y),rng.randrange(360))
