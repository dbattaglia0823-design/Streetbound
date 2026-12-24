"""Crown Harbor V2 coastal perimeter: native roads and grade transitions.

Only append roads to supplied authored map. No publication, source rewrite,
prop removal, or mutation of existing roads, event geometry, or terrain.
"""
from __future__ import annotations
import math
from copy import deepcopy

# 22 m physical running surface after the existing 1.15 runtime widening.
RING_WIDTH=19.13
FEEDER_WIDTH=10.435
# These segments are ordered clockwise. Adjacent boundaries have exactly
# equal end coordinates and the same tangent; the two 170m ramps connect
# ground to the elevated waterfront causeway without at-grade intersections.
MAIN=(
    ('West straight',[(45,2640),(45,2200),(45,1875),(45,1210),(45,900),(45,500),(45,180)],None),
    ('Northwest curve',[(45,180),(52,116),(76,76),(116,52),(180,45)],None),
    ('Northern expressway',[(180,45),(744,45),(1400,45),(2000,45),(2600,45),(3200,45),(3940,45)],None),
    ('Northeast curve',[(3940,45),(4030,52),(4096,86),(4133,147),(4145,235)],None),
    ('East approach',[(4145,235),(4145,600),(4145,805),(4145,1040)],None),
    ('North causeway ramp',[(4145,1040),(4145,1210)],(0,1)),
    ('Crown Bay causeway',[(4145,1210),(4145,1280),(4130,1375),(4055,1560),(3900,1750),(3740,1940),(3560,2190),(3350,2420),(3120,2590),(2890,2790),(2810,2830),(2740,2845),(2630,2845)],(1,1)),
    ('South causeway ramp',[(2630,2845),(2460,2845)],(1,0)),
    ('Southern expressway',[(2460,2845),(2100,2845),(1600,2845),(1020,2845),(440,2845),(180,2845)],None),
    ('Southwest curve',[(180,2845),(116,2838),(76,2814),(52,2774),(45,2710),(45,2640)],None),
)
# Sweeping two-way access spurs with opposite directional approaches. The
# short Summit lay-by connector remains an intentionally slow T junction.
# Existing west scenic road is
# intentionally retained as a parallel local distributor, never overwritten.
FEEDERS=(
    ('Alder west access',[(45,1210),(59,1240),(75,1276),(91,1301),(109,1318),(130,1320)]),
    ('South gardens access',[(45,1875),(65,1838),(85,1803),(111,1760),(130,1742),(150,1740)]),
    ('Summit access',[(744,45),(744,83)]),
    ('East motorsport access',[(4145,805),(4124,845),(4080,880),(4010,900),(3900,900)]),
    ('West quay access',[(440,2845),(472,2833),(505,2805),(531,2783),(540,2760)]),
    ('Central freight access',[(1600,2845),(1568,2833),(1535,2805),(1509,2783),(1500,2760)]),
)

def add_ring(world:dict)->dict:
    """Append a complete four-lane two-way ring and native access roads."""
    roads=world['roads'];prefix='Crown Harbor Ring — '
    if any(r['name'].startswith(prefix) for r in roads):raise ValueError('Crown Harbor ring already authored')
    serial=max((int(r['id'].split('-')[-1]) for r in roads),default=-1)+1
    for label,pts,layers in MAIN+tuple((label,pts,None) for label,pts in FEEDERS):
        feeder=label.endswith('access')
        item={'id':f'road-{serial}','name':prefix+label,'roadClass':'city' if feeder else 'highway','points':[{'x':x,'y':y} for x,y in pts],'width':FEEDER_WIDTH if feeder else RING_WIDTH,'lanes':2 if feeder else 4,'surface':'asphalt','shoulder':1.2,'sidewalkWidth':0,'markings':True,'smooth':True,'junctionStyle':'rounded','drawOrder':2}
        if layers:item['elevation']={'start_layer':layers[0],'end_layer':layers[1]}
        roads.append(item);serial+=1
    return world
