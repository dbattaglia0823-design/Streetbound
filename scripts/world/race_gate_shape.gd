extends RefCounted
## Optional ordered polygon vertices, in metre offsets from the gate center.
## Absence retains legacy circular gameplay. The center must be strictly inside.
const MAX_VERTICES:=32
const MAX_RADIUS:=60.0

static func vertices(point:Dictionary)->PackedVector2Array:
	var result:=PackedVector2Array()
	for v in point.get("shape",[]):result.append(Vector2(float(v[0]),float(v[1])))
	return result

static func _on(a:Vector2,b:Vector2,p:Vector2)->bool:
	return absf((b-a).cross(p-a))<.000001 and p.x>=minf(a.x,b.x)-.000001 and p.x<=maxf(a.x,b.x)+.000001 and p.y>=minf(a.y,b.y)-.000001 and p.y<=maxf(a.y,b.y)+.000001

static func valid(point:Dictionary,width:float,height:float)->bool:
	if not point.has("shape"):return true
	var raw:Variant=point.shape
	if not raw is Array or raw.size()<3 or raw.size()>MAX_VERTICES:return false
	var poly:=PackedVector2Array()
	var center:=Vector2(point.x,point.y)
	for v in raw:
		if not v is Array or v.size()!=2 or typeof(v[0]) not in [TYPE_FLOAT,TYPE_INT] or typeof(v[1]) not in [TYPE_FLOAT,TYPE_INT]:return false
		var p:=Vector2(float(v[0]),float(v[1]))
		if not p.is_finite() or p.length()>MAX_RADIUS or not Rect2(Vector2.ZERO,Vector2(width,height)).has_point(center+p):return false
		poly.append(p)
	var area:=0.0
	for i in poly.size():
		var a:=poly[i];var b:=poly[(i+1)%poly.size()]
		var prior:=poly[posmod(i-1,poly.size())]
		if absf((a-prior).cross(b-a))<.000001 and (a-prior).dot(b-a)<0:return false
		if a.distance_to(b)<.25 or Geometry2D.get_closest_point_to_segment(Vector2.ZERO,a,b).length()<.25:return false
		area+=a.cross(b)
		for j in range(i+2,poly.size()):
			if i==0 and j==poly.size()-1:continue
			var c:=poly[j];var d:=poly[(j+1)%poly.size()]
			if Geometry2D.segment_intersects_segment(a,b,c,d)!=null or _on(a,b,c) or _on(a,b,d) or _on(c,d,a) or _on(c,d,b):return false
	return absf(area)>=2.0 and Geometry2D.is_point_in_polygon(Vector2.ZERO,poly) and not Geometry2D.triangulate_polygon(poly).is_empty()

static func contains(point:Dictionary,at:Vector2,radius:float)->bool:
	var local:=at-Vector2(point.x,point.y)
	return Geometry2D.is_point_in_polygon(local,vertices(point)) if point.has("shape") else local.length()<=radius

## Directional swept crossing of the gate's centre plane. This tests the
## interpolated contact against the real polygon, never its bounding circle.
static func crosses(point:Dictionary,previous:Vector2,current:Vector2,forward:Vector2)->bool:
	var center:=Vector2(point.x,point.y)
	var a:float=(previous-center).dot(forward)
	var b:float=(current-center).dot(forward)
	if a>=0.0 or b<0.0 or b-a<=.01:return false
	return contains(point,previous.lerp(current,-a/(b-a)),0.0)

static func forward_for(points:Array,index:int,closed:bool)->Vector2:
	var p:=Vector2(points[index].x,points[index].y)
	var prior:Vector2=p if index==0 and not closed else Vector2(points[posmod(index-1,points.size())].x,points[posmod(index-1,points.size())].y)
	var next:Vector2=p if index==points.size()-1 and not closed else Vector2(points[(index+1)%points.size()].x,points[(index+1)%points.size()].y)
	var forward:Vector2=(p-prior).normalized()+(next-p).normalized()
	return forward.normalized() if forward.length_squared()>.01 else (p-prior).normalized()

static func draw_gate(canvas:CanvasItem,point:Dictionary,ppm:float,color:Color,width:float,fill:bool=true)->void:
	var poly:=vertices(point)
	var center:=Vector2(point.x,point.y)
	for i in poly.size():poly[i]=(center+poly[i])*ppm
	if fill:canvas.draw_colored_polygon(poly,Color(color,color.a*.12))
	poly.append(poly[0])
	canvas.draw_polyline(poly,color,width,true)
