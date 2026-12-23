"""Compact pavement corners shared by the baker and width migration.

Geometry only. Approach stations, controls, lane cuts, road/layer IDs and
special road seams are authoritative input and are never changed here.
"""
import math

VERSION = 1
TOLERANCE = .05
SPECIAL_FLAGS = ("continuous_bend", "road_end_join", "tunnel_continuation")
SPECIAL_KINDS = ("merge", "lane_transition")


def _add(a, b):
    return [a[0]+b[0], a[1]+b[1]]


def _sub(a, b):
    return [a[0]-b[0], a[1]-b[1]]


def _scale(a, k):
    return [a[0]*k, a[1]*k]


def _dot(a, b):
    return a[0]*b[0]+a[1]*b[1]


def _cross(a, b):
    return a[0]*b[1]-a[1]*b[0]


def _distance(a, b):
    return math.hypot(*_sub(a, b))


def _dedupe(points):
    result=[]
    for p in points:
        if not result or _distance(result[-1],p)>.001:
            result.append(p)
    return result


def _on_segment(p, a, b):
    v=_sub(b,a); length=math.hypot(*v)
    return (length>.001 and abs(_cross(v,_sub(p,a)))<=.001*length
            and -.001<=_dot(_sub(p,a),v)/length<=length+.001)


def _intersect(a,b,c,d):
    v,w=_sub(b,a),_sub(d,c)
    det=_cross(v,w)
    if abs(det)<1e-9:
        return any(_on_segment(p,c,d) for p in (a,b)) or any(_on_segment(p,a,b) for p in (c,d))
    delta=_sub(c,a)
    t=_cross(delta,w)/det;u=_cross(delta,v)/det
    return -1e-8<=t<=1+1e-8 and -1e-8<=u<=1+1e-8


def valid_polygon(center, polygon):
    """Reject degeneracy, self-crossing/touching and a non-paved center."""
    if len(polygon)<3 or not all(math.isfinite(n) for p in polygon for n in p):
        return False
    edges=list(zip(polygon,polygon[1:]+polygon[:1]))
    if abs(sum(_cross(_sub(a,center),_sub(b,center)) for a,b in edges))<.01:
        return False
    for i,(a,b) in enumerate(edges):
        if _distance(a,b)<=.001:return False
        for j in range(i+2,len(edges)):
            if i==0 and j==len(edges)-1:continue
            if _intersect(a,b,*edges[j]):return False
    # Accept center on boundary (some access joins are exactly an end seam).
    inside=False
    for a,b in edges:
        if _on_segment(center,a,b):return True
        if (a[1]>center[1])!=(b[1]>center[1]):
            x=a[0]+(center[1]-a[1])*(b[0]-a[0])/(b[1]-a[1])
            if center[0]<x:inside=not inside
    return inside


def eligible(junction):
    arms=junction.get("approaches",[])
    return bool((len(arms)>=3 or junction.get("street_access") or junction.get("alley_access"))
            and len(arms)>=2 and (not junction.get("track_access") or len(arms)>=3)
            and junction.get("kind") not in SPECIAL_KINDS
            and not any(junction.get(key) for key in SPECIAL_FLAGS))


def compact(junction, safe_radius=None):
    """Return a complete compact geometry candidate or None, with no input edits.

    safe_radius is the old, conservatively indexed apron radius; candidates
    larger than it (including former two-metre pad) are never installed.
    """
    if not eligible(junction):return None
    try:
        arms=junction["approaches"];center=junction["p"]
        safe_radius=float(junction["radius"] if safe_radius is None else safe_radius)
        if not math.isfinite(safe_radius) or safe_radius<=2:return None
        edges=[];widths=[]
        for arm in arms:
            p,d,w=arm["p"],arm["direction"],float(arm["width"])
            length=math.hypot(*d)
            if not all(math.isfinite(n) for n in [*p,*d,w]) or length<.99 or length>1.01 or w<=0:return None
            d=_scale(d,1/length)
            n=[-d[1]*w*.5,d[0]*w*.5]
            edges.append((_sub(p,n),_add(p,n),d));widths.append(w)
        base=max(widths)*.5+6
        square=junction.get("corner_style")=="square"
        polygon=[];curbs=[]
        for i,(right,start,da) in enumerate(edges):
            j=(i+1)%len(edges);end,_,db=edges[j]
            polygon.append(right)
            det=_cross(da,db);corner=[start,end]
            if abs(det)>.08:
                handle=_add(start,_scale(da,_cross(_sub(end,start),db)/det))
                valid=(all(math.isfinite(n) for n in handle) and
                       _distance(handle,center)<=max(55,base*3) and
                       _dot(_sub(start,handle),da)>=-TOLERANCE and
                       _dot(_sub(end,handle),db)>=-TOLERANCE)
                if valid:
                    if square:corner=[start,handle,end]
                    else:
                        trim=min(1.25,min(widths[i],widths[j])*.12,
                                 _distance(start,handle),_distance(end,handle))
                        if trim<=.001:corner=[start,handle,end]
                        else:
                            first=_add(handle,_scale(da,trim))
                            last=_add(handle,_scale(db,trim))
                            corner=[start]
                            for k in range(13):
                                t=k/12;u=1-t
                                corner.append([u*u*first[n]+2*u*t*handle[n]+t*t*last[n] for n in (0,1)])
                            corner.append(end)
            corner=_dedupe(corner)
            if len(corner)<2:return None
            polygon.extend(corner);curbs.append(corner)
        polygon=_dedupe(polygon)
        if len(polygon)>1 and _distance(polygon[0],polygon[-1])<.001:polygon.pop()
        if not valid_polygon(center,polygon):return None
        if max(_distance(center,p) for p in polygon)+2>safe_radius+.001:return None
        return {"polygon":polygon,"curbs":curbs,"radius":safe_radius,
                "corner_geometry_version":VERSION}
    except (KeyError,ValueError,TypeError,OverflowError):
        return None


def _contains(point, polygon, tolerance=1e-7):
    """Point-in-polygon with optional tiny boundary tolerance."""
    inside=False
    for a,b in zip(polygon,polygon[1:]+polygon[:1]):
        v=_sub(b,a);length=math.hypot(*v)
        if length>1e-8 and abs(_cross(v,_sub(point,a)))<=tolerance*length and -tolerance<=_dot(_sub(point,a),v)/length<=length+tolerance:
            return True
        if (a[1]>point[1])!=(b[1]>point[1]):
            if point[0]<a[0]+(point[1]-a[1])*(b[0]-a[0])/(b[1]-a[1]):inside=not inside
    return inside


def _unit(d):
    length=math.hypot(*d)
    return _scale(d,1/length) if length>1e-8 else [0.,0.]


def _local_path(road, arm):
    """Extract actual sampled centerline from origin to preserved mouth station."""
    points=road["points"];lengths=[0.]
    for a,b in zip(points,points[1:]):lengths.append(lengths[-1]+_distance(a,b))
    end=float(arm["station"]);begin=float(arm.get("origin_station",end-float(arm["side"])*float(arm["setback"])))
    if min(end,begin)<-.1 or max(end,begin)>lengths[-1]+.1:return None
    begin=max(0.,min(lengths[-1],begin));end=max(0.,min(lengths[-1],end))
    if abs(begin-end)<.001:return None
    def sample(s):
        import bisect
        i=max(0,min(len(points)-2,bisect.bisect_right(lengths,s)-1))
        t=(s-lengths[i])/max(lengths[i+1]-lengths[i],1e-9)
        return _add(points[i],_scale(_sub(points[i+1],points[i]),t))
    lo,hi=sorted((begin,end))
    local=[sample(lo)]+[list(p) for p,s in zip(points,lengths) if lo+.001<s<hi-.001]+[sample(hi)]
    if begin>end:local.reverse()
    local=_dedupe(local)
    if len(local)<2 or _distance(local[-1],arm["p"])>.1:return None
    # The existing mouth is authoritative (rounding at archive serialization
    # may differ slightly from interpolation).
    local[-1]=list(arm["p"])
    return local


def _ribbon(path, arm, start_direction=None):
    """Same bounded miter convention used by the authored road offset paths."""
    half=float(arm["width"])*.5
    right=[];left=[]
    for i,p in enumerate(path):
        before=_unit(_sub(p,path[i-1])) if i else _unit(_sub(path[1],p))
        after=_unit(_sub(path[i+1],p)) if i+1<len(path) else _unit(arm["direction"])
        if i==0 and start_direction is not None:
            before=after=_unit(start_direction)
        if i==len(path)-1:
            before=after
        normal=_unit([-before[1]-after[1],before[0]+after[0]])
        side=[-after[1],after[0]]
        if math.hypot(*normal)<.5:normal=side
        miter=max(.55,_dot(normal,side))
        offset=_scale(normal,half/miter)
        right.append(_sub(p,offset));left.append(_add(p,offset))
    polygon=_dedupe(right+left[::-1])
    if not valid_polygon(path[len(path)//2],polygon):return None
    return polygon


def _edge_parameters(a,b,c,d):
    """Intersections incl collinear overlaps, returned as fractions along AB."""
    v,w=_sub(b,a),_sub(d,c);delta=_sub(c,a);det=_cross(v,w)
    if abs(det)>1e-9:
        t=_cross(delta,w)/det;u=_cross(delta,v)/det
        return [max(0.,min(1.,t))] if -1e-8<=t<=1+1e-8 and -1e-8<=u<=1+1e-8 else []
    if abs(_cross(delta,v))>1e-8:return []
    length2=_dot(v,v)
    if length2<1e-12:return []
    values=[_dot(_sub(p,a),v)/length2 for p in (c,d)]
    return [max(0.,min(1.,t)) for t in values if -1e-8<=t<=1+1e-8]


def _union_contour(polygons):
    """Boolean union from exterior boundary fragments, without approximation.

    Split every polygon edge at all intersections. Keep only fragments with
    union interior on exactly one side. Stitch directed exterior fragments.
    Multiple disconnected contours or hole contours are rejected.
    """
    edges=[(a,b) for p in polygons for a,b in zip(p,p[1:]+p[:1])]
    found=set();coordinates={}
    def key(p):return tuple(round(v,6) for v in p)
    for i,(a,b) in enumerate(edges):
        v=_sub(b,a);length=math.hypot(*v)
        if length<1e-8:continue
        times=[0.,1.]
        for j,(c,d) in enumerate(edges):
            if i!=j:times.extend(_edge_parameters(a,b,c,d))
        ts=[]
        for t in sorted(times):
            if not ts or t-ts[-1]>1e-8:ts.append(t)
        normal=[-v[1]/length,v[0]/length]
        for x,y in zip(ts,ts[1:]):
            fragment=(y-x)*length
            if fragment<=1e-5:continue
            mid=_add(a,_scale(v,(x+y)*.5));eps=min(1e-4,fragment*.05)
            plus=any(_contains(_add(mid,_scale(normal,eps)),p) for p in polygons)
            minus=any(_contains(_sub(mid,_scale(normal,eps)),p) for p in polygons)
            if plus==minus:continue
            p,q=_add(a,_scale(v,x)),_add(a,_scale(v,y))
            if minus:p,q=q,p
            u,z=key(p),key(q)
            if u==z:continue
            coordinates[u]=list(u);coordinates[z]=list(z);found.add((u,z))
    if not found:return None
    outgoing={};incoming={}
    for a,b in found:
        if a in outgoing or b in incoming:return None
        outgoing[a]=b;incoming[b]=a
    if set(outgoing)!=set(incoming):return None
    start=min(outgoing);loop=[];current=start
    while current not in loop:
        loop.append(current);current=outgoing[current]
    if current!=start or len(loop)!=len(found):return None
    # Remove almost collinear points while keeping genuine corners.
    contour=[coordinates[k] for k in loop]
    changed=True
    while changed and len(contour)>3:
        changed=False
        for i,p in enumerate(contour):
            a,b=contour[i-1],contour[(i+1)%len(contour)]
            if _on_segment(p,a,b):
                contour.pop(i);changed=True;break
    return contour


def track_union(junction, roads, safe_radius=None):
    """Safe exact ribbon union for cramped track or alley mouths.

    These joins do not need urban corner sidewalks: alley access is drawn
    from actual road strips; all-alley joins have no urban walk foundations.
    """
    if len(junction.get("approaches",[]))<3 or not eligible(junction):return None
    try:
        if not (junction.get("track_access") or junction.get("alley_access") or
                all(roads[int(arm["road"])].get("kind")=="alley" for arm in junction["approaches"])):return None
        safe_radius=float(junction["radius"] if safe_radius is None else safe_radius)
        center=junction["p"];paths=[];ribbons=[]
        for arm in junction["approaches"]:
            road=roads[int(arm["road"])]
            path=_local_path(road,arm)
            if not path:return None
            ribbon=_ribbon(path,arm)
            if not ribbon:return None
            paths.append(path);ribbons.append(ribbon)
        polygon=_union_contour(ribbons)
        if polygon is None:
            # Opposite approaches of a continuous roadway meet at a shared
            # sampled station. Their independently butted ends can differ by
            # a tiny tangent wedge at a curve. Try the actual joined center-
            # line instead of inflating or bridging the geometry.
            combined=[];used=set();arms=junction["approaches"]
            for i,a in enumerate(arms):
                if i in used:continue
                match=next((k for k in range(i+1,len(arms)) if k not in used and
                            int(arms[k]["road"])==int(a["road"]) and
                            int(arms[k]["side"])==-int(a["side"]) and
                            abs(float(a["width"])-float(arms[k]["width"]))<1e-6 and
                            _distance(paths[i][0],paths[k][0])<.001),None)
                if match is None:combined.append(ribbons[i]);continue
                joined=paths[i][::-1]+paths[match][1:]
                ribbon=_ribbon(joined,arms[match],_scale(a["direction"],-1))
                if ribbon is None:combined.append(ribbons[i]);continue
                used.add(match);combined.append(ribbon)
            polygon=_union_contour(combined)
        if polygon is None or not valid_polygon(center,polygon):return None
        if max(_distance(center,p) for p in polygon)+2>safe_radius+.001:return None
        if not all(_contains(p,polygon,1e-4) for path in paths for p in path):return None
        return {"polygon":polygon,"curbs":[],"radius":safe_radius,
                "corner_geometry_version":VERSION,"corner_union_fallback":True}
    except (KeyError,IndexError,ValueError,TypeError,OverflowError):
        return None
