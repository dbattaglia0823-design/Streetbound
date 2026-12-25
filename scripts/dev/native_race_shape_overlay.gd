extends Node2D
## Lightweight world-canvas overlay: edits never rebuild the rest of the map.
const PPM:=20.0
var center:=Vector2.ZERO
var forward:=Vector2.RIGHT
var vertices:=PackedVector2Array()
var circle_radius:=8.0
var finish_radius:=0.0
var zoom:=.35
var selected_vertex:=-1
var valid:=true
var adding:=false
var hover:=Vector2.INF

func update_view(value:float)->void:
	if is_equal_approx(zoom,value):return
	zoom=value
	queue_redraw()

func _draw()->void:
	var stroke:=maxf(.003,zoom)
	var color:=Color("#4ee8dc") if valid else Color("#ff826d")
	var origin:=center*PPM
	var extent:=maxf(circle_radius,finish_radius)
	var poly:=PackedVector2Array()
	for v in vertices:
		extent=maxf(extent,v.length());poly.append((center+v)*PPM)
	if poly.is_empty() and not adding:
		draw_circle(origin,circle_radius*PPM,Color(.22,.85,.82,.12))
		draw_arc(origin,circle_radius*PPM,0,TAU,80,color,2.5/stroke,true)
		if finish_radius>0.0 and not is_equal_approx(finish_radius,circle_radius):draw_arc(origin,finish_radius*PPM,0,TAU,80,Color("#ffcf76"),1.8/stroke,true)
	elif poly.size()>=2:
		if poly.size()>=3 and valid:
			draw_colored_polygon(poly,Color(.22,.85,.82,.14))
		var line:=poly.duplicate()
		if poly.size()>=3:line.append(poly[0])
		draw_polyline(line,color,2.5/stroke,true)
	if adding and not poly.is_empty() and hover.is_finite():
		draw_dashed_line(poly[-1],(center+hover)*PPM,Color("#ffcf76"),1.5/stroke,6/stroke,true)
	# The checkpoint is a directional crossing plane, not a radial hitbox.
	var side:=forward.orthogonal()*(extent+2)*PPM
	draw_line(origin-side,origin+side,Color(.83,.91,.93,.65),1.2/stroke,true)
	var arrow:=forward*22/stroke
	draw_line(origin,origin+arrow,Color("#ffcf76"),2.0/stroke,true)
	var barb:=forward*7/stroke
	var across:=forward.orthogonal()*4/stroke
	draw_line(origin+arrow,origin+arrow-barb+across,Color("#ffcf76"),2.0/stroke,true)
	draw_line(origin+arrow,origin+arrow-barb-across,Color("#ffcf76"),2.0/stroke,true)
	draw_circle(origin,4/stroke,Color.WHITE)
	for i in poly.size():
		var p:=poly[i]
		draw_circle(p,7/stroke,Color("#182a35"))
		draw_circle(p,5/stroke,Color("#ffcf76") if i==selected_vertex else color)
		if i==selected_vertex:
			draw_arc(p,9/stroke,0,TAU,24,Color.WHITE,1.3/stroke,true)
