"""Replace only Crown Harbor's northern Grand Prix venue with a scaled circuit.

Reference: official F1 2026 British Grand Prix circuit (5.891 km real-world)
https://www.formula1.com/en/racing/2026/great-britain
and the actual official Silverstone spectator map graphic:
https://www.silverstone.co.uk/sites/default/files/pdf/F1%20Weekend%20Map%202022.pdf
Independently authored, game-safe centerline and fictional Crown venue; no
official logo, graphic, branding or asset copied. Realistic signature corner
order, enlarged footprint, independently editable centerline and pit roads.
"""
from __future__ import annotations
from copy import deepcopy
import math
from build_custom_test_world import path_of
from crown_harbor_north import _gates
from crown_harbor_city_v2 import _context
from build_crown_harbor import shape,center,rect_cells,facing
from haven_parking_layout import ds,closest,edges,perp,norm,sub,dot,poly_segment

# Independently chosen layout control coordinates in a convenient drawing
# plane. Deliberately broader infield hairpins than true-scale racing to fit
# Crown's 2.5-D vehicle physics and actual width after runtime adaptation.
REF=[
    # Hamilton straight -> Abbey -> Farm -> Village and Loop -> Aintree
    (1140,1075),(1010,970),(990,930),(995,880),(1015,795),(1000,740),
    (930,635),(915,600),(927,570),(975,555),(1035,538),(1065,510),
    (1050,470),(1010,445),(955,454),(895,475),(855,501),
    # Wellington diagonal -> Brooklands, wider Luffield horseshoe, Woodcote
    (620,720),(550,790),(520,835),(530,870),(570,890),(625,915),
    (650,955),(635,1000),(590,1025),(535,1015),(475,970),(425,920),
    (385,860),(375,820),
    # National straight -> Copse -> Maggotts / Becketts / Chapel
    (375,490),(385,450),(445,425),(560,405),(700,400),(790,400),
    (845,375),(880,380),(940,408),(980,405),(1040,375),(1085,390),
    (1115,420),(1140,466),
    # Hangar diagonal -> Stowe -> broad Vale S -> Club -> start/finish
    (1250,550),(1440,680),(1600,800),(1645,835),(1660,880),(1640,925),
    (1560,970),(1450,1068),(1400,1094),(1375,1125),(1390,1155),
    (1370,1190),(1330,1205),(1290,1196),(1245,1165),(1140,1075),
]
GP_ID="road-63"
GATE_ID="road-64"
PIT_ID="road-65"
RACE_ID="race-ch-crown-grand-prix"
LOTS=("prop-ch-north-pit-west","prop-ch-north-pit-east")
VENUE_IDS={f"prop-ch-{n}" for n in range(11049,11056)}
VENUE_IDS.update(f"prop-ch-{n}" for n in range(11062,11066))
VENUE_IDS.update(LOTS)

def _uniform(points,spacing):
    stations=[0.]
    for a,b in zip(points,points[1:]):stations.append(stations[-1]+math.dist(a,b))
    n=math.ceil(stations[-1]/spacing);i=0;out=[]
    for k in range(n):
        d=stations[-1]*k/n
        while stations[i+1]<d:i+=1
        t=(d-stations[i])/max(.000001,stations[i+1]-stations[i])
        out.append(tuple(points[i][j]+t*(points[i+1][j]-points[i][j]) for j in (0,1)))
    return out

def circuit_anchors():
    traced=path_of([(2808+(x-370)*.625,105+(y-370)*.78) for x,y in REF])
    p=_uniform(traced,36)
    # Uniform spacing + local circular fairing prevents short high-curvature
    # kinks introduced by uneven reference anchor spacing.
    for _ in range(3):
        p=[tuple(.2*p[(i-1)%len(p)][j]+.6*a[j]+.2*p[(i+1)%len(p)][j] for j in (0,1)) for i,a in enumerate(p)]
    p=[tuple(round(z,3) for z in a) for a in p]
    # Broaden the tightest infield hairpin (the Loop analogue), ensuring
    # the inner edge of the playable tarmac never folds on itself.
    p[15:19]=[(3227,224),(3234,199),(3216,176),(3181,173)]
    p.append(p[0])
    assert len(p)<=100
    return p

def _xy(points):return [{"x":round(p[0],3),"y":round(p[1],3)} for p in points]

def _safe_relocate(a,p,targets):
    for at,rot in targets:
        trial=deepcopy(p);trial.update(x=round(at[0],3),y=round(at[1],3),rotation=round(rot%360,3))
        if a.clear(shape(trial),1.0)[0]:
            a.install(trial);return trial
    raise ValueError("No clear GP-specific scenery placement for "+p["id"])

def replace_northern_gp(world):
    if world.get("name")!="Crown Harbor":raise ValueError("Crown Harbor source required")
    old=deepcopy(world)
    roads={r["id"]:r for r in world["roads"]}
    if (roads[GP_ID]["name"],roads[GATE_ID]["name"],roads[PIT_ID]["name"])!=("Crown Motorsport Grand Prix Circuit","Motorsport Park Main Gate","Grand Prix Pit Lane"):
        raise ValueError("Crown Grand Prix original road identities required")
    if len(roads[GP_ID]["points"])!=25:raise ValueError("Crown GP already replaced or source differs")
    anchors=circuit_anchors()
    entry=min(anchors[:-1],key=lambda p:math.dist(p,(3365,728)))
    exit=min(anchors[:-1],key=lambda p:math.dist(p,(3201,512)))
    # A real pit/service lane on the outside of the Hamilton straight.
    # Exact shared anchors at both mouths; separate parking approach enters
    # the dedicated pit service lane, never the racing line at speed.
    pit=[entry,(3339,748),(3300,747),(3234,685),(3185,635),(3170,590),(3170,550),(3183,528),exit]
    gate=[(3150,900),(3150,850),(3150,820),(3180,800),(3245,800),(3290,800),(3320,790),(3339,748)]
    roads[GP_ID].update(points=_xy(anchors),width=16.0)
    roads[GATE_ID].update(points=_xy(gate))
    roads[PIT_ID].update(points=_xy(pit))

    race=next(r for r in world["races"] if r["id"]==RACE_ID)
    gates=_gates(path_of(anchors),anchors[0],82)
    start,nextp=gates[:2];d=math.dist(start,nextp);dx,dy=(nextp[0]-start[0])/d,(nextp[1]-start[1])/d
    angle=round(math.degrees(math.atan2(dx,-dy)),4)
    def slot(i):return {"x":round(start[0]-dx*i*9,3),"y":round(start[1]-dy*i*9,3),"rotation":angle}
    race.update(points=_xy(gates),player_start=slot(0),
                enemy_starts=[slot(i+1) for i in range(len(race["enemy_starts"]))])

    # Keep all authored regional IDs, but move the original four runoff
    # pads and paved paddock onto the actual new corner approaches.
    regions={r["id"]:r for r in world["regions"]}
    for key,poly in {
        "region-north-paddock":[(3125,772),(3180,755),(3320,755),(3375,782),(3375,852),(3125,852)],
        "region-north-runoff-0":[(2784,140),(2850,120),(2890,162),(2838,210),(2784,210)],
        "region-north-runoff-1":[(3060,122),(3150,121),(3190,145),(3160,181),(3080,166)],
        "region-north-runoff-2":[(3578,449),(3635,449),(3650,515),(3610,572),(3560,527)],
        "region-north-runoff-3":[(2870,592),(2910,661),(2985,661),(3015,628),(2965,605)],
    }.items():regions[key]["points"]=_xy(poly)

    # Keep every old unrelated authored prop exact. Only the identified GP
    # venue buildings/lots/lamps and local trees physically conflicting with
    # the replacement road envelope can move.
    by={p["id"]:p for p in world["props"]}
    selected=set(VENUE_IDS)
    gp_paths=[(path_of([(p["x"],p["y"]) for p in roads[k]["points"]]),roads[k]["width"]*.575+roads[k].get("sidewalkWidth",0)+1)
              for k in (GP_ID,GATE_ID,PIT_ID)]
    for p in world["props"]:
        if (2780<=p["x"]<=3650 and 80<=p["y"]<=855 and p.get("name")=="OakTree"
            and any(poly_segment(shape(p),s,t)<edge for path,edge in gp_paths for s,t in zip(path,path[1:]))):
            selected.add(p["id"])
    if not VENUE_IDS<=by.keys():raise ValueError("Expected original GP venue props missing")
    world["props"]=[p for p in world["props"] if p["id"] not in selected]
    a=_context(world)

    # Relocate original lots with exact widths/stall fields/IDs, and check
    # the real native-equivalent nearest-road throat before installing.
    for key,at in zip(LOTS,((3210,826),(3280,826))):
        p=deepcopy(by[key]);p.update(x=at[0],y=at[1],rotation=0)
        if not a.install_parking(p):raise ValueError("GP lot lacks actual street throat: "+key)

    # Existing pit garages, paddock, grandstands, and lamps retain exact
    # art and sizes. Place with safe collision clearance on the new venue.
    fixed={
        "prop-ch-11049":[((3290,712),315),((3300,625),315),((3100,710),0)],
        "prop-ch-11050":[((3245,665),315),((3330,655),315),((3070,680),0)],
        "prop-ch-11051":[((2940,132),90),((2870,170),90),((2940,190),90)],
        "prop-ch-11052":[((3180,158),0),((3160,130),0),((3070,165),0)],
        "prop-ch-11053":[((3255,740),315),((3225,725),315),((3200,700),315)],
        "prop-ch-11054":[((3190,680),315),((3160,660),315),((3300,776),0)],
        "prop-ch-11055":[((3080,810),90),((3060,780),90),((3330,835),0)],
        "prop-ch-11062":[((3080,832),0),((3110,813),0)],
        "prop-ch-11063":[((3525,825),0),((3490,810),0)],
        "prop-ch-11064":[((3645,640),0),((3625,650),0)],
        "prop-ch-11065":[((3645,817),0),((3610,835),0)],
    }
    # Deterministic supplemental search remains inside the same racing
    # precinct, not on other districts, and never overwrites source geometry.
    for key,targets in fixed.items():
        at=center(by[key])
        fallback=[((x,y),by[key].get("rotation",0)) for y in range(125,840,22) for x in range(2810,3630,22)]
        fallback.sort(key=lambda row:math.dist(at,row[0]))
        _safe_relocate(a,by[key],targets+fallback)
    # Only trees directly overlapping a new roadway move. Preserve all IDs.
    for key in sorted(selected-VENUE_IDS):
        p=by[key];at=center(p)
        options=[((x,y),p["rotation"]) for y in range(110,847,25) for x in range(2795,3640,25)]
        options.sort(key=lambda row:math.dist(at,row[0]))
        _safe_relocate(a,p,options)
    newby={p["id"]:p for p in a.doc["props"]}
    # Restore exact original prop order, including all moved stable IDs.
    world["props"]=[newby[p["id"]] for p in old["props"]]
    return world
