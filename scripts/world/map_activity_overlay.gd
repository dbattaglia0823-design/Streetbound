extends Node2D
## Live race starts and user waypoint route, above the cached map artwork.
const GPS_COLOR=Color("ffc866")
const DynamicView=preload("res://scripts/ui/dynamic_event_view.gd")
var dynamic_event:Dictionary={}
var map_view: Control
var waypoints: Node
var races: Array[Node2D]=[]
var contacts: Array[Dictionary]=[]
var atlas_mode:=false
var atlas_entries: Array[Dictionary]=[]
var on_map:=true
var _clock:=0.0
var _draw_center:=Vector2.INF
var _draw_ppm:=-1.0

# Marker and route draw lists update at their original cadence. Between
# redraws simply translate cached geometry, exactly like the road artwork.
func sync_projection()->void:
	if not on_map or not is_instance_valid(map_view):return
	var c:Vector2=map_view.center_m
	var ppm:float=map_view.pixels_per_m
	if not _draw_center.is_finite() or _draw_ppm!=ppm or (c-_draw_center).length()*ppm>16.0:
		_draw_center=c
		_draw_ppm=ppm
		queue_redraw()
	var translated:=(_draw_center-c)*ppm
	if position!=translated:position=translated

func _draw_point(p:Vector2)->Vector2:
	return (p-_draw_center)*_draw_ppm+map_view.custom_minimum_size*.5

func _process(dt: float) -> void:
	_clock-=dt
	if _clock<=0:_clock=.08;queue_redraw()

func mapped(p: Vector2) -> Vector2:
	return (p-map_view.center_m)*map_view.pixels_per_m+map_view.custom_minimum_size*.5

func race_at(local_point: Vector2) -> Node2D:
	var best: Node2D;var distance:=18.0
	for race in races:
		if not is_instance_valid(race) or not bool(race.get("available")):continue
		var at: Vector2=mapped((race.get("interaction_m") if race.get("interaction_m")!=null else race.get("start_m")))
		if at.distance_to(local_point)<distance:distance=at.distance_to(local_point);best=race
	return best

func contact_at(local_point: Vector2) -> Dictionary:
	if not is_instance_valid(map_view):
		return {}
	var closest := 18.0
	var result: Dictionary = {}
	for marker in contacts:
		var p:=mapped(Vector2(float(marker.x),float(marker.y)))
		var dist:=p.distance_to(local_point)
		if dist < closest:
			closest=dist
			result=marker
	return result

func atlas_entry_at(local_point: Vector2) -> Dictionary:
	var best: Dictionary={}
	var distance:=18.0
	for entry in atlas_entries:
		if entry.has("dynamic_event_id") and mapped(entry.point).distance_to(local_point)<18.0:
			return entry
		var gap:=mapped(entry.point).distance_to(local_point)
		if gap<distance:distance=gap;best=entry
	return best

func _draw_atlas(clip: Rect2,density: float) -> void:
	for entry in atlas_entries:
		if entry.has("dynamic_event_id"):continue
		var point:=_draw_point(entry.point)
		if not clip.has_point(point):continue
		var color: Color={"Races":Color("#4edee4"),"Contracts":Color("#dbaa59"),"Garages":Color("#79c4a2"),"Services":Color("#b29ce6"),"Travel":Color("#8eb7ee"),"Places":Color("#c9d7b4")}.get(entry.category,Color.WHITE)
		if entry.state=="locked":color=Color("#9b9185")
		if entry.state=="completed":color=Color("#9bd49d")
		var code: String={"Races":"R","Contracts":"C","Garages":"G","Services":"S","Travel":"T","Places":"P"}.get(entry.category,"?")
		draw_circle(point,11.0*density,Color("#263332"))
		draw_circle(point,9.0*density,color)
		draw_string(ThemeDB.fallback_font,point+Vector2(-4,4)*density,code,HORIZONTAL_ALIGNMENT_LEFT,-1,roundi(12*density),Color("#172528"))
		# Keep overview uncluttered; labels become visible on zoom.
		if map_view.pixels_per_m>map_view.fit_scale*2.5 and (dynamic_event.is_empty() or point.distance_to(_draw_point(dynamic_event.position_m))>18.0*density or not _dynamic_atlas_visible()):
			draw_string_outline(ThemeDB.fallback_font,point+Vector2(12,3)*density,str(entry.title),HORIZONTAL_ALIGNMENT_LEFT,-1,roundi(11*density),3,Color("#172528"))
			draw_string(ThemeDB.fallback_font,point+Vector2(12,3)*density,str(entry.title),HORIZONTAL_ALIGNMENT_LEFT,-1,roundi(11*density),color)

func _dynamic_atlas_visible()->bool:
	for entry in atlas_entries:
		if entry.has("dynamic_event_id") and str(entry.dynamic_event_id)==str(dynamic_event.get("id","")):return true
	return false

func _draw_dynamic(clip:Rect2,density:float)->void:
	if dynamic_event.is_empty():return
	var at:=_draw_point(dynamic_event.position_m)
	if not clip.has_point(at):return
	var radius:float=(8.0 if map_view.miniature else 13.0)*density
	var tint:=DynamicView.BONUS_COLOR if dynamic_event.state=="available" else Color("#d3a66c")
	var diamond:=PackedVector2Array([at+Vector2(0,-radius),at+Vector2(radius,0),at+Vector2(0,radius),at+Vector2(-radius,0)])
	draw_colored_polygon(diamond,tint)
	var outline:=diamond.duplicate()
	outline.append(diamond[0])
	draw_polyline(outline,Color("#16191f"),2.0*density,true)
	draw_string(ThemeDB.fallback_font,at+Vector2(-2,4)*density,"!",HORIZONTAL_ALIGNMENT_LEFT,-1,roundi(12*density),Color("#16191f"))
	if not map_view.miniature and map_view.pixels_per_m>map_view.fit_scale*2.0:
		var label:="LIVE • "+DynamicView.status(dynamic_event)
		var font_size:=roundi(13*density)
		draw_string_outline(ThemeDB.fallback_font,at+Vector2(16,17)*density,label,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size,3,Color("#16191f"))
		draw_string(ThemeDB.fallback_font,at+Vector2(16,17)*density,label,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size,tint)

func _draw() -> void:
	if not is_instance_valid(waypoints):return
	var nav: RefCounted=waypoints.navigation
	if not on_map:
		if not waypoints.active or waypoints.suspended or nav==null:return
		var station:=float(nav.station_at(waypoints.player.global_position/20))
		var end:=minf(float(nav.length_m),station+160)
		while station<end:
			var next:=minf(end,station+6)
			var a: Vector2=nav.point_at(station)*20;var b: Vector2=nav.point_at(next)*20
			draw_line(a,b,Color(.08,.09,.05,.65),12,true);draw_line(a,b,GPS_COLOR,5,true)
			station=next
		return
	if not is_instance_valid(map_view):return
	if not _draw_center.is_finite():sync_projection()
	# Only the high-DPI pause map opts into larger screen-space glyphs.
	var density: float = maxf(1.0, float(map_view.get_meta("pause_render_density", 1.0)))
	var clip:=Rect2(Vector2.ZERO,map_view.custom_minimum_size).grow(40)
	if waypoints.active and nav!=null and not waypoints.suspended:
		var points: PackedVector2Array=nav.points_m
		for i in range(1,points.size()):
			var a:=_draw_point(points[i-1]);var b:=_draw_point(points[i])
			if not clip.has_point(a) and not clip.has_point(b) and not Rect2(a,b-a).abs().intersects(clip):continue
			draw_line(a,b,Color("443522"),5.5*density,true);draw_line(a,b,GPS_COLOR,3*density,true)
	if atlas_mode:_draw_atlas(clip,density)
	else:
		for marker in contacts:
			var contact_point:=_draw_point(Vector2(float(marker.x),float(marker.y)))
			if not clip.has_point(contact_point):
				continue
			var glyph_size: float=(5.5 if map_view.miniature else 9.0)*density
			draw_circle(contact_point,glyph_size+2.0*density,Color("262d2b"))
			draw_circle(contact_point,glyph_size,Color("dbaa59"))
			draw_circle(contact_point+Vector2(0,-2)*density,2.2*density,Color("283035"))
			draw_rect(Rect2(contact_point+Vector2(-3,1)*density,Vector2(6,4)*density),Color("283035"))
			if not map_view.miniature:
				var font:=ThemeDB.fallback_font
				var font_size:=maxi(1,roundi(11.0*density))
				draw_string(font,contact_point+Vector2(13,3)*density,
					str(marker.get("name","Contact")),HORIZONTAL_ALIGNMENT_LEFT,-1,
					font_size,Color("f6d49b"))
		for race in races:
			if not is_instance_valid(race) or not bool(race.get("available")):continue
			var p:=_draw_point((race.get("interaction_m") if race.get("interaction_m")!=null else race.get("start_m")))
			if not clip.has_point(p):continue
			var radius: float=(6.0 if map_view.miniature else 10.0)*density
			draw_circle(p,radius+2*density,Color("103c43"));draw_circle(p,radius,Color("4edee4"))
			draw_line(p+Vector2(-3,4)*density,p+Vector2(-3,-5)*density,Color("15373c"),1.5*density,true)
			for x in 3:
				for y in 2:
					if (x+y)%2==0:draw_rect(Rect2(p+Vector2(-2+x*2,-5+y*2)*density,Vector2(2,2)*density),Color("15373c"))
			if not map_view.miniature:
				var font:=ThemeDB.fallback_font
				var title:=str(race.get("race_title"))
				# Text must scale with the map source, not shrink when the
				# high-resolution pause texture is downsampled to a card.
				var font_size := maxi(1, roundi(12.0 * density))
				var at:=p+Vector2(14,4)*density
				draw_string_outline(font,at,title,HORIZONTAL_ALIGNMENT_LEFT,-1,
					font_size,maxi(1,roundi(3.0*density)),Color("15373c"))
				draw_string(font,at,title,HORIZONTAL_ALIGNMENT_LEFT,-1,
					font_size,Color("eaffed"))
	if waypoints.active:
		var p:=_draw_point(waypoints.destination_m)
		if clip.has_point(p):
			draw_circle(p,10*density,Color("443522"));draw_circle(p,7*density,GPS_COLOR)
			draw_arc(p,12*density,0,TAU,32,GPS_COLOR,2*density,true)
	# The live diamond must stay legible above the ordinary GPS pin when
	# pointing to exactly the same event entrance.
	if not atlas_mode or _dynamic_atlas_visible():_draw_dynamic(clip,density)
