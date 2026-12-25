extends Control
## Local metre drawing board for the selected gate. The arrow shows travel.
const Shape=preload("res://scripts/world/race_gate_shape.gd")
var points:=PackedVector2Array()
var heading:=Vector2.RIGHT
var circle_radius:=16.0
var view_range_m:=20.0
var adding:=false
var dragging:=-1
var change_callback:Callable
func _ready()->void:
	custom_minimum_size=Vector2(480,420)
	mouse_filter=Control.MOUSE_FILTER_STOP
func _scale()->float:return minf(size.x,size.y)/(view_range_m*2.2)
func _screen(p:Vector2)->Vector2:return size*.5+p*_scale()
func _local(p:Vector2)->Vector2:return ((p-size*.5)/_scale()).snapped(Vector2.ONE*(.1 if view_range_m<=10 else .5))
func set_vertices(value:PackedVector2Array)->void:
	points=value.duplicate();adding=false
	view_range_m=20.0
	for v in points:view_range_m=maxf(view_range_m,minf(60.0,ceilf(v.length()/10.0)*10.0))
	_changed()
func rectangle()->void:
	var f:=heading.normalized()
	var side:=f.orthogonal()
	set_vertices(PackedVector2Array([-f*3-side*8,f*3-side*8,f*3+side*8,-f*3+side*8]))
func zoom_grid(factor:float)->void:
	view_range_m=clampf(view_range_m*factor,5.0,60.0)
	queue_redraw()
func begin_polygon()->void:
	points.clear();adding=true;dragging=-1;_changed()
func transform_vertices(angle:float,factor:float)->void:
	var candidate:=points.duplicate()
	for i in candidate.size():
		candidate[i]=candidate[i].rotated(angle)*factor
		if candidate[i].length()>Shape.MAX_RADIUS:return
	points=candidate;_changed()
func encoded()->Array:
	var result:Array=[]
	for p in points:result.append([float(p.x),float(p.y)])
	return result
func _changed()->void:
	queue_redraw()
	if change_callback.is_valid():change_callback.call()
func _gui_input(event:InputEvent)->void:
	if event is InputEventMouseButton:
		if event.button_index==MOUSE_BUTTON_LEFT:
			if not event.pressed:dragging=-1;return
			var at:=_local(event.position)
			if at.length()>Shape.MAX_RADIUS:return
			var nearest:=-1
			for i in points.size():
				if _screen(points[i]).distance_to(event.position)<=10:nearest=i;break
			if nearest>=0:dragging=nearest
			elif adding and points.size()<Shape.MAX_VERTICES:points.append(at);_changed()
			accept_event()
		elif event.button_index==MOUSE_BUTTON_RIGHT and event.pressed:
			for i in points.size():
				if _screen(points[i]).distance_to(event.position)<=10:
					points.remove_at(i);_changed();break
			accept_event()
	elif event is InputEventMouseMotion and dragging>=0:
		var at:=_local(event.position)
		if at.length()<=Shape.MAX_RADIUS:points[dragging]=at;_changed()
		accept_event()
func _draw()->void:
	var center:=size*.5
	draw_rect(Rect2(Vector2.ZERO,size),Color("#12212e"))
	var interval:=10 if view_range_m>30 else 5 if view_range_m>10 else 1
	var extent:=floori(view_range_m/interval)*interval
	for i in range(-extent,extent+1,interval):
		draw_line(_screen(Vector2(i,-view_range_m)),_screen(Vector2(i,view_range_m)),Color("#243b4e"),1)
		draw_line(_screen(Vector2(-view_range_m,i)),_screen(Vector2(view_range_m,i)),Color("#243b4e"),1)
	if view_range_m>=60:draw_arc(center,60*_scale(),0,TAU,96,Color("#4c6070"),1,true)
	draw_string(ThemeDB.fallback_font,Vector2(12,20),"%d m grid · %.1f m snap · max 60 m radius"%[interval,.1 if view_range_m<=10 else .5],HORIZONTAL_ALIGNMENT_LEFT,-1,13,Color("#bbd0de"))
	if points.is_empty() and not adding:
		draw_arc(center,circle_radius*_scale(),0,TAU,64,Color("#4ee8dc"),2,true)
	var poly:=PackedVector2Array()
	for p in points:poly.append(_screen(p))
	if poly.size()>=3 and not Geometry2D.triangulate_polygon(poly).is_empty():draw_colored_polygon(poly,Color(0.2,.85,.9,.16))
	if poly.size()>=2:
		if poly.size()>=3:poly.append(poly[0])
		draw_polyline(poly,Color("#4ee8dc"),2,true)
	for p in points:draw_circle(_screen(p),5,Color("#ffcf76"))
	draw_line(center-heading.orthogonal()*view_range_m*_scale(),center+heading.orthogonal()*view_range_m*_scale(),Color("#a7c4ce"),1,true)
	draw_circle(center,4,Color.WHITE)
	var end:=center+heading*22
	draw_line(center,end,Color("#ffcf76"),2,true)
	draw_line(end,end-heading*7+heading.orthogonal()*5,Color("#ffcf76"),2,true)
	draw_line(end,end-heading*7-heading.orthogonal()*5,Color("#ffcf76"),2,true)
