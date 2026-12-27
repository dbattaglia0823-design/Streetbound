extends RefCounted
## Static junction artwork. All lenses are neutral/unlit; no signal phases,
## timers, collision or traffic permissions are introduced by these fixtures.
## Build paint around a local origin: triangulating tiny triangles at large
## absolute canvas coordinates loses precision in Godot's polygon renderer.
static func yield_triangle(outward: Vector2, half_width_m: float, ppm: float) -> PackedVector2Array:
	if not outward.is_finite() or outward.length_squared()<.5 or not is_finite(half_width_m) or half_width_m<=0.0 or not is_finite(ppm) or ppm<=0.0:
		return PackedVector2Array()
	var direction:=outward.normalized()
	var normal:=Vector2(-direction.y,direction.x)
	var points:=PackedVector2Array([(-direction*.25-normal*half_width_m)*ppm,(-direction*.25+normal*half_width_m)*ppm,direction*.35*ppm])
	if Geometry2D.triangulate_polygon(points).size()!=3:return PackedVector2Array()
	return points

static func _road(roads:Variant,id:int)->Dictionary:
	if roads is Dictionary:return roads.get(id,{})
	if roads is Array and id>=0 and id<roads.size():return roads[id]
	return {}


static func _point(value:Variant)->Vector2:
	if value is Vector2:return value
	if value is Dictionary:return Vector2(float(value.get("x",0)),float(value.get("y",0)))
	return Vector2(float(value[0]),float(value[1]))


## Test actual pavement ribbons, not an axis-aligned box or assumed straight
## tangent. Each input is limited to the roads belonging to the junction.
static func _road_contains(road:Dictionary,p:Vector2,margin:float=0.0)->bool:
	var half:=float(road.get("width",0.0))*.5+margin
	if half<=0.0:return false
	var points:Array=road.get("points",[])
	for i in range(1,points.size()):
		var a:=_point(points[i-1])
		var b:=_point(points[i])
		if p.distance_to(Geometry2D.get_closest_point_to_segment(p,a,b))<half:return true
	return false


static func clear_of_other_approaches(junction:Dictionary,roads:Variant,road_id:int,points:PackedVector2Array)->bool:
	for id in junction.get("roads",[]):
		if int(id)==road_id:continue
		var road:=_road(roads,int(id))
		for p in points:
			if _road_contains(road,p,.12):return false
	return true


## Fixtures stand outside the real apron and all approach ribbons. In a
## tight/acute junction, a short outward shift is better than a pole in a lane.
static func pole_anchor(junction:Dictionary,arm:Dictionary,roads:Variant,reach:float=0.0)->Vector2:
	var direction:=_point(arm.direction).normalized()
	if direction.length_squared()<.5:return Vector2.INF
	var normal:=Vector2(-direction.y,direction.x)
	var mouth:=_point(arm.p)
	var polygon:=PackedVector2Array()
	for p in junction.get("polygon",[]):polygon.append(_point(p))
	for extra in [0.0,1.0,2.0,3.0]:
		var at:=mouth+direction*(1.5+float(extra)*.65)-normal*(float(arm.width)*.5+2.1+float(extra))
		var head:=at+normal*reach
		var valid:=true
		for p in [at,head,head+direction*.52,head-direction*.52,head+normal*.52,head-normal*.52]:
			if polygon.size()>=3 and Geometry2D.is_point_in_polygon(p,polygon):valid=false;break
			for id in junction.get("roads",[]):
				if _road_contains(_road(roads,int(id)),p,.16):valid=false;break
			if not valid:break
		if valid:return at
	return Vector2.INF


static func draw_junction(canvas: CanvasItem,junction: Dictionary,origin:=Vector2.ZERO,ppm: float=20,roads: Variant=[]) -> void:
	var junction_control := str(junction.get("control",""))
	if junction_control=="lane_transition":return
	var merge := junction_control=="merge"
	var minor := bool(junction.get("street_access",false))
	var arms: Array=junction.get("approaches",[])
	if arms.size()<3:return # Ordinary bends are not controlled intersections.
	for index in arms.size():
		if junction.get("corner_hidden_arms",[]).has(index):continue
		var arm:Dictionary=arms[index]
		var raw=arm.direction
		var outward: Vector2=(raw if raw is Vector2 else Vector2(raw[0],raw[1])).normalized()
		var normal:=Vector2(-outward.y,outward.x)
		var p:=Vector2(arm.p[0],arm.p[1])-origin
		var width:=float(arm.width)
		if not outward.is_finite() or outward.length_squared()<.5 or not p.is_finite() or not is_finite(width) or width<=0.0:continue
		var control := str(arm.get("control","none"))
		var road_id := int(arm.get("road",-1))
		var road:=_road(roads,road_id)
		var kind:=str(road.get("kind",road.get("roadClass","")))
		# Keep the alley mouth free of stop bars, yield triangles and fixtures.
		if kind=="alley" or str(road.get("surface","ASPHALT")).to_upper() in ["DIRT","GRAVEL","SAND"] or not bool(road.get("markings",true)):continue
		var urban := kind in ["local","arterial","city"]
		var paint := Color("#eeeae0")
		var one_way_ramp := kind=="onramp" and int(road.get("lanes",1))==1
		var incoming_width := width if one_way_ramp else width*.5
		if control in ["stop","signal"] and not merge and incoming_width>1.0:
			var a:=p+outward*.8+normal*(width*.5-incoming_width-.25)
			var b:=p+outward*.8-normal*(width*.5-.35)
			if clear_of_other_approaches(junction,roads,road_id,PackedVector2Array([a+origin,b+origin,(a+b)*.5+origin])):
				canvas.draw_line(a*ppm,b*ppm,paint,.3*ppm,true)
		elif control=="yield" and incoming_width>1.0:
			var count := maxi(1,floori((incoming_width-.7)/.85))
			for i in count:
				var across := -width*.5+.35+(float(i)+.5)*(incoming_width-.7)/float(count)
				var at := p+outward*.8+normal*across
				if not clear_of_other_approaches(junction,roads,road_id,PackedVector2Array([at+origin])):continue
				var half := minf(.27,(incoming_width-.7)/float(count)*.35)
				var triangle:=yield_triangle(outward,half,ppm)
				if triangle.size()!=3:continue
				canvas.draw_set_transform(at*ppm)
				canvas.draw_colored_polygon(triangle,paint)
				canvas.draw_set_transform(Vector2.ZERO)
		var stripe_center:=p-outward*1.25+origin
		var stripe_corners:=PackedVector2Array([stripe_center-normal*(width*.5-.45)-outward*.9,stripe_center-normal*(width*.5-.45)+outward*.9,stripe_center+normal*(width*.5-.45)-outward*.9,stripe_center+normal*(width*.5-.45)+outward*.9,stripe_center])
		if urban and arms.size()>=3 and not minor and not merge and junction_control!="roundabout" and width>3.0 and clear_of_other_approaches(junction,roads,road_id,stripe_corners):
			var count := maxi(2,floori((width-.9)/.85))
			for i in count:
				var across := -width*.5+.45+(float(i)+.5)*(width-.9)/float(count)
				var at := p-outward*1.25+normal*across
				canvas.draw_line((at-outward*.9)*ppm,(at+outward*.9)*ppm,paint,.38*ppm,true)
		# A priority/stop intersection does not carry decorative signal poles.
		if merge or minor or control!="signal":continue
		var anchor:=pole_anchor(junction,arm,roads,1.4)
		if not anchor.is_finite():continue
		var pole:Vector2=anchor-origin
		canvas.draw_line((pole+Vector2(.3,.4))*ppm,(pole+Vector2(1.7,2.2))*ppm,Color(.04,.09,.10,.28),.45*ppm,true)
		canvas.draw_circle(pole*ppm,.22*ppm,Color("#b4beb1"))
		canvas.draw_line(pole*ppm,(pole+normal*1.4)*ppm,Color("#586a69"),.18*ppm,true)
		canvas.draw_set_transform((pole+normal*1.4)*ppm,outward.angle())
		canvas.draw_rect(Rect2(Vector2(-.45,-1.15)*ppm,Vector2(.9,2.3)*ppm),Color("#273435"))
		for i in 3:
			var lens:=Vector2(0,(i-1)*.65)*ppm
			canvas.draw_circle(lens,.25*ppm,Color("#101a1c"))
			canvas.draw_arc(lens,.25*ppm,PI,TAU,8,Color("#637171"),.045*ppm,true)
		canvas.draw_set_transform(Vector2.ZERO)
