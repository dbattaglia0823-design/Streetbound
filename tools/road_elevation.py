"""Validation for optional World Forge road elevations (metres, 2.5D)."""

import math

LAYER_HEIGHT_M = 6.0
MAX_SLOPE = .12
MIN_CROSSING_CLEARANCE_M = 4.5
LAYERS = range(-2, 3)
RAIL_EDGE_MIN_M = 10.0
RAIL_EDGE_RAMP_M = 5.0


def set_profile(road, source):
    """Apply an authored profile. Absence and explicit 0-to-0 mean ground."""
    road.pop("elevation", None)
    road.pop("railTunnel", None)
    road.pop("railTunnels", None)
    if "railTunnels" in source:
        records=source["railTunnels"]
        if source.get("roadClass")!="railway" or "elevation" in source or "railTunnel" in source or not isinstance(records,list) or not 1<=len(records)<=16:
            raise ValueError("Invalid railway tunnel sections")
        for r in records:
            if not isinstance(r,dict) or set(r)!={"mode","a","b","access"} or r["mode"] not in ("through","edge","decorative") or type(r["access"]) is not bool or any(type(r[k]) not in (int,float) or not math.isfinite(r[k]) or not 0<=r[k]<=1 for k in ("a","b")):
                raise ValueError("Invalid railway tunnel section")
        road["railTunnels"]=[dict(r) for r in records]
    if "railTunnel" in source:
        settings = source["railTunnel"]
        if (source.get("roadClass") != "railway" or "elevation" in source or
            not isinstance(settings, dict) or set(settings) != {"start","end","blocked"} or
            any(type(value) is not bool for value in settings.values()) or
            not (settings["start"] or settings["end"])):
            raise ValueError("Invalid railway tunnel settings")
        road["railTunnel"] = dict(settings)
    if "elevation" not in source:
        return
    profile = source["elevation"]
    if not isinstance(profile, dict) or set(profile) not in ({"start_layer","end_layer"},{"start_layer","end_layer","point_layers"},{"start_layer","end_layer","point_layers","auto_ramps"}):
        raise ValueError("Road elevation needs start_layer and end_layer")
    layers = [profile[k] for k in ("start_layer", "end_layer")]
    # Godot emits integral JSON numbers as floats.
    if any(type(layer) not in (int, float) or layer not in LAYERS for layer in layers):
        raise ValueError("Road layers must be integers from -2 to 2")
    if "auto_ramps" in profile:
        points=source.get("points",[])
        values=profile.get("point_layers")
        if (profile["auto_ramps"] is not True or layers!=[0,0] or not isinstance(values,list)
                or len(values)!=len(points) or len(points)<3 or values[0]!=0 or values[-1]!=0
                or any(type(v) not in (int,float) or v not in LAYERS for v in values)
                or values[1] not in (-1,1) or any(v!=values[1] for v in values[1:-1])):
            raise ValueError("Invalid automatic road ramp profile")
        if source.get("roadClass") in ("onramp","railway") or source.get("surface") not in ("asphalt","concrete") or "jump" in source or "autoGuardrails" in source:
            raise ValueError("Automatic ramps require a regular paved road")
        length=sum(math.hypot(b["x"]-a["x"],b["y"]-a["y"]) for a,b in zip(points,points[1:]))
        if math.hypot(points[0]["x"]-points[-1]["x"],points[0]["y"]-points[-1]["y"])<.12 or length<110:
            raise ValueError("Automatic ramps need an open road at least 110 m long")
        road["elevation"]={"start_layer":0,"end_layer":0,"point_layers":list(map(int,values)),"auto_ramps":True}
        return
    if "point_layers" in profile:
        values=profile["point_layers"]
        points=source.get("points",[])
        if not isinstance(values,list) or len(values)!=len(points) or len(values)<2 or any(type(v) not in (int,float) or v not in LAYERS for v in values):
            raise ValueError("One signed layer is required per road control point")
        if values[0]!=layers[0] or values[-1]!=layers[1]:
            raise ValueError("Point layers must match the road endpoints")
        for i,(a,b) in enumerate(zip(values,values[1:])):
            p,q=points[i:i+2]
            if abs(a-b)>1 or (a!=b and math.hypot(p["x"]-q["x"],p["y"]-q["y"])<50):
                raise ValueError("Adjacent point layers need at least 50 m per layer change")
        if math.hypot(points[0]["x"]-points[-1]["x"],points[0]["y"]-points[-1]["y"])<.001 and len(set(values))>1:
            raise ValueError("Variable-height closed road is not supported")
        if any(values):
            road["elevation"]={"start_layer":int(values[0]),"end_layer":int(values[-1]),"point_layers":list(map(int,values))}
        return
    if abs(layers[0] - layers[1]) > 1:
        raise ValueError("A ramp can connect only adjacent road layers")
    if any(layers):
        road["elevation"] = dict(start_layer=int(layers[0]), end_layer=int(layers[1]))


def endpoint_layer(road, end):
    return road.get("elevation", {}).get(end + "_layer", 0)


def layer_at_join(road, station):
    """A sloping road meets other roads only at either authored endpoint."""
    profile = road.get("elevation")
    if not profile:
        return 0
    start, end = profile["start_layer"], profile["end_layer"]
    if start == end or station <= .12:
        return start
    if road["_stations"][-1] - station <= .12:
        return end
    return None


def height_at_station(road, station):
    first = endpoint_layer(road, "start")
    last = endpoint_layer(road, "end")
    fraction = station / max(road["_stations"][-1], .001)
    blend=road.get("grade_smooth",0.0)
    fraction=(1-blend)*fraction+blend*fraction*fraction*(3-2*fraction)
    return (first + (last - first) * fraction) * LAYER_HEIGHT_M


def validate_profile(road, length_m):
    profile = road.get("elevation")
    if not profile:
        return
    if math.dist(road["points"][0], road["points"][-1]) < .12:
        if profile["start_layer"] != profile["end_layer"]:
            raise ValueError("An elevation ramp must have distinct endpoints")
    # Only generated compact railway edge transitions use this arcade grade.
    # Ordinary roads and saved legacy/through railway ramps retain their limits.
    if road.get("kind")=="railway" and road.get("rail_compact_edge") is True and set(profile.values())=={-1,0}:
        if length_m < RAIL_EDGE_RAMP_M-1e-4:
            raise ValueError("Compact railway edge transition needs 5 m")
        return
    rise = abs(profile["start_layer"] - profile["end_layer"]) * LAYER_HEIGHT_M
    if length_m < 4 or rise*(1+.5*road.get("grade_smooth",0.0)) > MAX_SLOPE * length_m+1e-6:
        raise ValueError(f"{road['name']}: ramp needs at least {rise / MAX_SLOPE:g} m for its rise")


def expand_rail_tunnel(road, roads, nodes):
    """Split the flattened track by station without modifying source anchors."""
    from copy import deepcopy
    original=deepcopy(road)
    cfg=original["railTunnel"]
    path=original["points"]
    stations=[0.0]
    for a,b in zip(path,path[1:]):
        stations.append(stations[-1]+math.dist(a,b))
    length=stations[-1]
    if math.dist(path[0],path[-1])<1 or length<72*(int(cfg["start"])+int(cfg["end"]))+5:
        raise ValueError("Railway tunnel needs 72 m per end plus 5 m of open track")
    cuts=[(0.0,-1 if cfg["start"] else 0)]
    if cfg["start"]:cuts.extend([(12.0,-1),(72.0,0)])
    if cfg["end"]:cuts.extend([(length-72.0,0),(length-12.0,-1)])
    cuts.append((length,-1 if cfg["end"] else 0))
    def at(s):
        for i in range(1,len(path)):
            if stations[i]>=s:
                d=stations[i]-stations[i-1]
                t=(s-stations[i-1])/d if d else 0
                return [path[i-1][k]+t*(path[i][k]-path[i-1][k]) for k in (0,1)]
        return list(path[-1])
    if len(roads)+len(cuts)-2>1800:
        raise ValueError("Runtime grade-section safety limit exceeded")
    for n,((a,first),(b,last)) in enumerate(zip(cuts,cuts[1:])):
        section=deepcopy(original)
        section["id"]=original["id"] if n==0 else len(roads)
        section["points"]=[at(a)]+[p for p,s in zip(path,stations) if a+1e-5<s<b-1e-5]+[at(b)]
        section["anchors"]=[section["points"][0],section["points"][-1]]
        section["start"]=original["start"] if n==0 else f"rail-grade-{original['id']}-{n}"
        section["end"]=original["end"] if n==len(cuts)-2 else f"rail-grade-{original['id']}-{n+1}"
        nodes[section["start"]]=section["points"][0]
        nodes[section["end"]]=section["points"][-1]
        section.pop("elevation",None)
        if first or last:section["elevation"]={"start_layer":first,"end_layer":last}
        if first!=last:
            section["grade_smooth"]=.35
            section["rail_portal_blocked"]=cfg["blocked"]
        section["editor_grade_source_id"]=original["id"]
        if n==0:
            section["editor_grade_source"]={"anchors":original["anchors"],"railTunnel":cfg}
            road.clear();road.update(section)
        else:roads.append(section)


def expand_rail_sections(road,roads,nodes,extent):
    from copy import deepcopy
    original=deepcopy(road)
    path=original["points"]
    stations=[0.0]
    for a,b in zip(path,path[1:]):stations.append(stations[-1]+math.dist(a,b))
    length=stations[-1]
    def at(s):
        for i in range(1,len(path)):
            if stations[i]>=s:
                d=stations[i]-stations[i-1]
                t=(s-stations[i-1])/d if d else 0
                return [path[i-1][k]+t*(path[i][k]-path[i-1][k]) for k in (0,1)]
        return list(path[-1])
    spans=[]
    # Nonoverlapping intervals: (start, end, first layer, last layer, extras).
    for cfg in original["railTunnels"]:
        a,b=cfg["a"]*length,cfg["b"]*length
        mode=cfg["mode"]
        low,high=sorted((a,b))
        pieces=[]
        if mode=="through":
            if not cfg["access"] or b-a<12 or a<60 or length-b<60:raise ValueError("Through railway tunnel needs 60 m ramps and 12 m covered track")
            pieces=[(a-60,a,0,-1,{"rail_portal_blocked":False}),(a,b,-1,-1,{}),(b,b+60,-1,0,{"rail_portal_blocked":False})]
        else:
            if cfg["b"] not in (0,1):raise ValueError("Rail tunnel must end at track endpoint")
            toward=1 if b>a else -1
            if mode=="edge":
                if extent is None:raise ValueError("Map extent required for edge tunnel")
                eligible=[i for i,p in enumerate((path[0],path[-1])) if min(p[0],p[1],extent[0]-p[0],extent[1]-p[1])<=1]
                selected=(0 if cfg["a"]<=.5 else 1) if len(eligible)==2 else eligible[0] if eligible else -1
                if selected!=cfg["b"] or high-low<RAIL_EDGE_MIN_M-1e-4:raise ValueError("Map-edge railway tunnel needs 10 m total to the boundary")
                mouth=a+RAIL_EDGE_RAMP_M*toward
                terminal_station=b-3*toward
                t=at(terminal_station);q=at(terminal_station+toward)
                extras={"rail_terminal":{"p":t,"toward":[q[k]-t[k] for k in (0,1)],"layer":-1}}
                ramp={"rail_portal_blocked":not cfg["access"],"rail_compact_edge":True}
                pieces=[(a,mouth,0,-1,ramp),(mouth,b,-1,-1,extras)] if toward==1 else [(b,mouth,-1,-1,extras),(mouth,a,-1,0,ramp)]
            else:
                if cfg["access"] or high-low<5:raise ValueError("Decorative portal must block entry and have 5 m of hidden track")
                t=at(a);q=at(a-toward)
                extras={"rail_hidden":True,"rail_terminal":{"p":t,"toward":[q[k]-t[k] for k in (0,1)],"layer":0,"decorative":True}}
                pieces=[(low,high,0,0,extras)]
        lo,hi=pieces[0][0],pieces[-1][1]
        if lo<-.001 or hi>length+.001 or any(lo<y+1 and hi>x-1 for x,y,_ in spans):raise ValueError("Railway tunnel sections overlap or approach exceeds track")
        spans.append((lo,hi,pieces))
    pieces=[];cursor=0.0
    for lo,hi,section in sorted(spans,key=lambda s:s[0]):
        if lo-cursor>.0001:pieces.append((cursor,lo,0,0,{}))
        pieces.extend(section);cursor=hi
    if length-cursor>.0001:pieces.append((cursor,length,0,0,{}))
    if len(roads)+len(pieces)-1>1800:raise ValueError("Runtime grade-section safety limit exceeded")
    for n,(a,b,first,last,extras) in enumerate(pieces):
        section=deepcopy(original)
        section["id"]=original["id"] if n==0 else len(roads)
        section["points"]=[at(a)]+[p for p,s in zip(path,stations) if a+1e-5<s<b-1e-5]+[at(b)]
        section["anchors"]=[section["points"][0],section["points"][-1]]
        section["start"]=original["start"] if n==0 else f"rail-section-{original['id']}-{n}"
        section["end"]=original["end"] if n==len(pieces)-1 else f"rail-section-{original['id']}-{n+1}"
        nodes[section["start"]]=section["points"][0];nodes[section["end"]]=section["points"][-1]
        section.pop("elevation",None)
        if first or last:section["elevation"]={"start_layer":first,"end_layer":last}
        if first!=last:section["grade_smooth"]=.35
        section.update(extras)
        section["editor_grade_source_id"]=original["id"]
        if n==0:
            section["editor_grade_source"]={"anchors":original["anchors"],"railTunnels":original["railTunnels"]}
            road.clear();road.update(section)
        else:roads.append(section)


def expand_auto_ramps(road,roads,nodes):
    """Slice the original flattened spline at its two portal stations.

    A 50–75m approach can span any number of bends/control points. The
    precise original flattened path is preserved, with only split samples
    inserted; no source anchor or heading is rewritten.
    """
    from copy import deepcopy
    original=deepcopy(road)
    profile=original["elevation"]
    deck=profile["point_layers"][1]
    path=original["points"]
    stations=[0.0]
    for a,b in zip(path,path[1:]):
        stations.append(stations[-1]+math.dist(a,b))
    length=stations[-1]
    if length<110-1e-5:
        raise ValueError(f"{road['name']}: automatic ramps need 110 m of pavement")
    ramp=min(75.0,(length-10.0)*.5)
    cuts=[(0.0,0),(ramp,deck),(length-ramp,deck),(length,0)]
    def at(s):
        if s<=0:return list(path[0])
        if s>=length:return list(path[-1])
        for i in range(1,len(path)):
            if stations[i]>=s:
                span=stations[i]-stations[i-1]
                t=(s-stations[i-1])/span if span else 0
                return [path[i-1][k]+t*(path[i][k]-path[i-1][k]) for k in (0,1)]
        return list(path[-1])
    if len(roads)+2>1800:
        raise ValueError("Runtime grade-section safety limit exceeded")
    for n,((a,first),(b,last)) in enumerate(zip(cuts,cuts[1:])):
        section=deepcopy(original)
        section["id"]=original["id"] if n==0 else len(roads)
        section["points"]=[at(a)]+[p for p,s in zip(path,stations) if a+1e-5<s<b-1e-5]+[at(b)]
        section["anchors"]=[section["points"][0],section["points"][-1]]
        section["start"]=original["start"] if n==0 else f"auto-grade-{original['id']}-{n}"
        section["end"]=original["end"] if n==2 else f"auto-grade-{original['id']}-{n+1}"
        nodes[section["start"]]=section["points"][0]
        nodes[section["end"]]=section["points"][-1]
        section["elevation"]={"start_layer":first,"end_layer":last}
        section["editor_grade_source_id"]=original["id"]
        if first!=last:
            span=sum(math.dist(p,q) for p,q in zip(section["points"],section["points"][1:]))
            section["grade_smooth"]=max(0.0,min(1.0,2*(MAX_SLOPE*span/LAYER_HEIGHT_M-1)))
        if n!=0:section.pop("junctionStart",None)
        if n!=2:section.pop("junctionEnd",None)
        if n==0:
            section["editor_grade_source"]={"anchors":original["anchors"],"elevation":profile}
            road.clear();road.update(section)
        else:
            roads.append(section)


def expand_point_profiles(roads,nodes,extent=None):
    """Keep stable source IDs, append derived sections only in the runtime archive.
    Slice the already flattened full spline, preserving its horizontal tangents.
    Original source anchors/profile are retained for editor round trips.
    """
    from copy import deepcopy
    original_count=len(roads)
    for road in roads[:original_count]:
        if road.get("railTunnels"):
            expand_rail_sections(road,roads,nodes,extent)
            continue
        if road.get("railTunnel"):
            expand_rail_tunnel(road,roads,nodes)
            continue
        profile=road.get("elevation",{})
        if profile.get("auto_ramps"):
            expand_auto_ramps(road,roads,nodes)
            continue
        values=profile.get("point_layers")
        if values is None:
            continue
        original=deepcopy(road)
        anchors=original["anchors"]
        path=original["points"]
        indices=[0]
        for p in anchors[1:-1]:
            candidates=range(indices[-1]+1,len(path)-1)
            idx=min(candidates,key=lambda i:math.dist(path[i],p),default=-1)
            if idx<0 or math.dist(path[idx],p)>.05:
                raise ValueError(f"{road['name']}: control point missing from baked spline")
            indices.append(idx)
        indices.append(len(path)-1)
        runs=[]
        for i,(a,b) in enumerate(zip(values,values[1:])):
            if runs and runs[-1][2]==runs[-1][3]==a==b:
                runs[-1][1]=i+1
            else:
                runs.append([i,i+1,a,b])
        if len(runs)>1 and original.get("kind")=="onramp":
            raise ValueError("Multi-grade on-ramps require a regular road")
        if len(roads)+len(runs)-1>1800:
            raise ValueError("Runtime grade-section safety limit exceeded")
        for n,(first,last,a,b) in enumerate(runs):
            section=deepcopy(original)
            section["id"]=original["id"] if n==0 else len(roads)
            section["anchors"]=anchors[first:last+1]
            section["points"]=path[indices[first]:indices[last]+1]
            section["start"]=original["start"] if first==0 else f"grade-{original['id']}-{first}"
            section["end"]=original["end"] if last==len(anchors)-1 else f"grade-{original['id']}-{last}"
            nodes[section["start"]]=section["points"][0]
            nodes[section["end"]]=section["points"][-1]
            section.pop("elevation",None)
            if a or b:
                section["elevation"]={"start_layer":a,"end_layer":b}
            length=sum(math.dist(p,q) for p,q in zip(section["points"],section["points"][1:]))
            if a!=b:
                section["grade_smooth"]=max(0.0,min(1.0,2*(MAX_SLOPE*length/(abs(a-b)*LAYER_HEIGHT_M)-1)))
            if first!=0:section.pop("junctionStart",None)
            if last!=len(anchors)-1:section.pop("junctionEnd",None)
            section["editor_grade_source_id"]=original["id"]
            if n==0:
                section["editor_grade_source"]={"anchors":anchors,"elevation":profile}
                road.clear();road.update(section)
            else:
                roads.append(section)
