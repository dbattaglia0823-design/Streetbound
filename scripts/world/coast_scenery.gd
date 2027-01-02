extends Node2D
const DetailBatch = preload("res://scripts/world/static_detail_batch.gd")
const Art = preload("res://scripts/world/coast_art.gd")
const TrafficCar = preload("res://scripts/world/traffic_car.gd")
const GarageGeometry = preload("res://scripts/world/garage_geometry.gd")
const DowntownPilot = preload("res://scripts/world/downtown_block_pilot.gd")
const ParkingAccess = preload("res://scripts/world/parking_access.gd")
const Rails=preload("res://scripts/world/guardrail_geometry.gd")
const PPM := 20.0
## Dev-only editor visibility mask; the source and baked files stay unchanged.
static var editor_hidden: Dictionary = {}

static func editor_key(prop: Dictionary) -> String:
	if prop.has("authoring_id"):
		return "authored:"+str(prop.authoring_id)
	return "generated:%s:%s:%s" % [str(prop.get("seed","")),
		str(prop.get("p",[0,0])[0]),str(prop.get("p",[0,0])[1])]

## A tree crown is overhead art, not a roof-sized collision or a raised road.
## Authored original tree images may retain their legacy "building" kind.
static func is_tree_canopy(prop: Dictionary) -> bool:
	if str(prop.get("kind","")) in ["tree","pine","palm"]:return true
	return str(prop.get("asset_path","")).to_lower() in [
		"map building assets/nature/oaktree.png",
		"map building assets/nature/palmtree.png",
		"map building assets/nature/oak.svg",
		"map building assets/nature/pine.svg",
		"map building assets/nature/palm.svg"]

var prop_list: Array[Dictionary] = []:
	set(value):
		prop_list=value
		_editor_bounds_valid=false
var guardrail_art_post_phases:Dictionary={}
var guardrail_art_terminal_ends:Dictionary={}
var ignore_editor_mask:=false
var suppressed_preview_id:=""
## Only the editor uses this filter; runtime batches already contain one layer.
var filter_default_draw_order:=false
var origin_m := Vector2.ZERO:
	set(value):
		origin_m=value
		_editor_bounds_valid=false
# Editor-only render subset; authoritative prop_list and runtime chunks
# remain untouched. Culling is opt-in and overdraws a conservative margin.
var editor_cull_region:=Rect2()
var editor_cull_enabled:=false
var editor_draw_prop_count:=0
var _editor_bounds_valid:=false
var _editor_bounds:Array[Rect2]=[]
var _editor_visible_indices:=PackedInt32Array()
var _editor_visible_props:Array[Dictionary]=[]
var editor_bounds_rebuild_count:=0
# The padded native minimap has its own conservative render-only bounds.
# Never mutate its source prop inventory or the editor/live-world filter.
var map_render_cull_region:=Rect2()
var map_render_cull_enabled:=false
func set_map_render_cull(view:Rect2,enabled:bool)->void:
	if map_render_cull_enabled==enabled and (not enabled or map_render_cull_region==view):return
	map_render_cull_enabled=enabled;map_render_cull_region=view;queue_redraw()
func invalidate_editor_bounds()->void:
	_editor_bounds_valid=false
	if editor_cull_enabled:queue_redraw()

func _update_editor_visible()->bool:
	var rebuilt:=not _editor_bounds_valid
	if rebuilt:
		_editor_bounds.clear()
		for prop in prop_list:_editor_bounds.append(editor_prop_bounds(prop,origin_m))
		_editor_bounds_valid=true
		editor_bounds_rebuild_count+=1
		_editor_visible_indices=PackedInt32Array()
		_editor_visible_props=[]
	var indices:=PackedInt32Array()
	for i in _editor_bounds.size():
		var bounds:Rect2=_editor_bounds[i]
		if not bounds.has_area() or editor_cull_region.intersects(bounds,true):indices.append(i)
	if indices==_editor_visible_indices:return rebuilt
	_editor_visible_indices=indices
	_editor_visible_props=[]
	for i in indices:_editor_visible_props.append(prop_list[i])
	return true

func set_editor_cull(view:Rect2,enabled:bool)->void:
	if editor_cull_enabled==enabled and (not enabled or editor_cull_region==view):return
	var switched:=editor_cull_enabled!=enabled
	editor_cull_enabled=enabled;editor_cull_region=view
	if not enabled or _update_editor_visible() or switched:queue_redraw()

static func editor_prop_may_render_in(prop:Dictionary,region:Rect2,origin:Vector2=Vector2.ZERO)->bool:
	var bounds:=editor_prop_bounds(prop,origin)
	return not bounds.has_area() or region.intersects(bounds,true)

static func editor_prop_bounds(prop:Dictionary,origin:Vector2=Vector2.ZERO)->Rect2:
	var raw:Array=prop.get("p",[])
	if raw.size()!=2:return Rect2()
	var center:Vector2=(Vector2(float(raw[0]),float(raw[1]))-origin)*PPM
	var kind:String=str(prop.get("kind",""))
	var size:Array=prop.get("size",[])
	if size.size()!=2 and kind not in ["sidewalk","guardrail"]:return Rect2()
	var reach:=Vector2(float(size[0]),float(size[1])).length()*PPM+64.0 if size.size()==2 else 0.0
	if prop.has("asset_path") and (str(prop.asset_path).begins_with("Map Building Assets/") or str(prop.asset_path).begins_with("Vehicles/")) and not prop.has("facade_path") and not Art.Skyline.preview_enabled() and Art.Skyline.display_route(str(prop.asset_path)).is_empty():
		# Original artwork draw_rect is exactly the nominal authored rectangle.
		return Rect2(center-Vector2.ONE*reach,Vector2.ONE*reach*2.0)
	if kind in ["tree","pine","palm","lamp"] and not prop.has("asset_path") and not prop.has("poi") and not prop.has("downtown_pilot_style"):
		return Rect2(center-Vector2.ONE*reach,Vector2.ONE*reach*2.0)
	if kind in ["lot","forecourt"] and not prop.has("asset_path"):
		# Include the actual native parking throat as well as rotated apron.
		var bounds:=Rect2(center-Vector2.ONE*reach,Vector2.ONE*reach*2.0)
		var angle:=float(prop.get("angle",0.0))
		for p in ParkingAccess.lot_outline(prop):bounds=bounds.expand(center+(p*PPM).rotated(angle))
		for p in ParkingAccess.polygon(prop):bounds=bounds.expand(center+(p*PPM).rotated(angle))
		return bounds.grow(64.0)
	if kind in ["sidewalk","guardrail"]:
		var raw_points:Array=prop.get(kind+"_points",[])
		var axes:Array=prop.get(kind+"_scale",[1.0,1.0])
		if raw_points.size()<2 or axes.size()!=2:return Rect2()
		var scale_axes:=Vector2(float(axes[0]),float(axes[1]))
		var angle:=float(prop.get("angle",0.0))
		var bounds:=Rect2(center,Vector2.ZERO)
		for raw_point in raw_points:
			if not raw_point is Array or raw_point.size()!=2:return Rect2()
			bounds=bounds.expand((Vector2(float(raw_point[0]),float(raw_point[1]))*PPM*scale_axes).rotated(angle)+center)
		var width:float=float(prop.get(kind+"_width",3.0 if kind=="sidewalk" else .65))
		var margin:float=(absf(width)*PPM*1.12+32.0)*maxf(1.0,maxf(absf(scale_axes.x),absf(scale_axes.y)))
		return bounds.grow(margin)
	# Unknown/pilot or substituted art can have arbitrary visual overhang.
	return Rect2()

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	material = preload("res://scripts/world/scenery_cutout.tres")
func point(raw: Array) -> Vector2:
	return (Vector2(float(raw[0]),float(raw[1]))-origin_m)*PPM
func _draw() -> void:
	# One pass per material layer across every authored sidewalk. Rendering
	# each branch's dark border AFTER its neighbor's pale paving would leave
	# an artificial stripe across T and X junctions.
	var visible_props:=prop_list
	if editor_cull_enabled:
		if not _editor_bounds_valid:_update_editor_visible()
		visible_props=_editor_visible_props
	elif map_render_cull_enabled:
		visible_props=[]
		for prop in prop_list:
			if editor_prop_may_render_in(prop,map_render_cull_region,origin_m):visible_props.append(prop)
	editor_draw_prop_count=visible_props.size()
	var walks: Array[Dictionary]=[]
	for prop in visible_props:
		if filter_default_draw_order and (int(prop.get("editor_draw_order",0))!=0 or int(prop.get("road_layer",0))!=0 or str(prop.kind) in ["lot","forecourt"] or (str(prop.kind)=="guardrail" and Rails.artwork_layer(prop)>0)):continue
		if str(prop.get("kind",""))=="sidewalk":
			walks.append(prop)
	for layer_index in 4:
		# Same opaque material per layer and same world-position shader.
		# Combine only non-AA round caps in the miniature draw canvas; keep
		# the original continuous polyline and slab seam geometry unchanged.
		var batch_caps:=map_render_cull_enabled and layer_index<3
		for prop in walks:
			_draw_sidewalk_layer(prop,layer_index,not batch_caps)
		if batch_caps:_draw_map_sidewalk_caps(walks,layer_index)
	for prop in visible_props:
		if filter_default_draw_order and (int(prop.get("editor_draw_order",0))!=0 or int(prop.get("road_layer",0))!=0 or str(prop.kind) in ["lot","forecourt"] or (str(prop.kind)=="guardrail" and Rails.artwork_layer(prop)>0)):continue
		if str(prop.get("kind",""))=="guardrail":
			_draw_guardrail(prop)
		elif str(prop.get("kind",""))!="sidewalk":
			_draw_prop(prop)
	draw_set_transform(Vector2.ZERO)


func _draw_guardrail(prop: Dictionary) -> void:
	# One thin, continuous metal barrier follows the exact authored spline.
	# Renderer and physics share the same centerline and metre scale.
	if not ignore_editor_mask and editor_hidden.has(editor_key(prop)):
		return
	if not suppressed_preview_id.is_empty() and str(prop.get("editor_source_id",""))==suppressed_preview_id:
		return
	var points := PackedVector2Array()
	for raw in prop.get("guardrail_points",[]):
		points.append(Vector2(float(raw[0]),float(raw[1]))*PPM)
	if points.size()<2:
		return
	var center := point(prop.p)
	var axes: Array=prop.get("guardrail_scale",[1.0,1.0])
	var sx := float(axes[0])
	var sy := float(axes[1])
	draw_set_transform(center,float(prop.get("angle",0.0)),Vector2(sx,sy))
	var width_px := float(prop.get("guardrail_width",.65))*PPM
	# Overhead galvanized W-beam: dark folded edge/contact shadow, two
	# silver ridges and recessed middle groove. Retain the three cached
	# polyline passes, with a single low-cost support/splice batch.
	var posts:=Rails.art_post_segments(points,width_px,float(guardrail_art_post_phases.get(str(prop.get("authoring_id","")),0.0)),Vector2(sx,sy))
	var supports:=PackedVector2Array()
	for i in range(0,posts.size(),2):
		var at:=posts[i].lerp(posts[i+1],.5)
		var cross:Vector2=(posts[i+1]-posts[i])*.38
		supports.append(at-cross);supports.append(at+cross)
	draw_polyline(points,Color("#535c5c"),width_px+1.0,true)
	draw_polyline(points,Color("#a8b2b1"),width_px*.74,true)
	draw_polyline(points,Color("#697778"),width_px*.32,true)
	# One splice/support at the exact five-metre station; no per-post
	# antialiased double-bolt meshes, which proved costly in dense scenes.
	if not supports.is_empty():draw_multiline(supports,Color("#596766"),maxf(1.0,width_px*.14),false)
	# Treat generated compiler splits as a continuous section, not a pair
	# of terminal plates at each storage seam. Unindexed auto previews
	# deliberately omit terminals rather than guessing a false ending.
	var id:=Rails.art_id(prop)
	var flags:Vector2i=guardrail_art_terminal_ends.get(id,Vector2i.ZERO if id.begins_with("prop-auto-rail-") else Vector2i.ONE)
	var terminals:=Rails.art_terminal_segments(points,width_px,flags)
	if not terminals.is_empty():draw_multiline(terminals,Color("#bac1bd"),maxf(1.0,width_px*.23),false)
	draw_set_transform(Vector2.ZERO)



func _draw_sidewalk_layer(prop: Dictionary, layer_index: int,draw_caps:bool=true) -> void:
	if not suppressed_preview_id.is_empty() and str(prop.get("editor_source_id",""))==suppressed_preview_id:
		return
	if not ignore_editor_mask and editor_hidden.has(editor_key(prop)):
		return
	var path:=PackedVector2Array()
	for raw in prop.get("sidewalk_points",[]):
		path.append(Vector2(float(raw[0]),float(raw[1]))*PPM)
	if path.size()<2:return
	var center:=point(prop.p)
	var axes: Array=prop.get("sidewalk_scale",[1,1])
	draw_set_transform(center,float(prop.angle),Vector2(float(axes[0]),float(axes[1])))
	var width: float=float(prop.get("sidewalk_width",3))*PPM*1.12
	if layer_index<3:
		var thickness: float=width+[6.0,2.0,-4.0][layer_index]
		var ink: Color=[Color("#717873"),Color("#c1bfb5"),Color("#aeb0a6")][layer_index]
		draw_polyline(path,ink,thickness,true)
		if draw_caps:
			for p in path:draw_circle(p,thickness*.5,ink)
	else:
		var joints := PackedVector2Array()
		for i in range(1,path.size()):
			var d: Vector2=(path[i]-path[i-1]).normalized()
			var n:=Vector2(-d.y,d.x)
			for station in range(20,int(path[i].distance_to(path[i-1])),40):
				var p: Vector2=path[i-1]+d*station
				joints.append(p-n*(width*.5-3))
				joints.append(p+n*(width*.5-3))
		if not joints.is_empty():DetailBatch.draw(self,joints,PackedColorArray([Color("#858d85")]),1.2)

## A true circular filled cap (no edge feather) with the original path's
## full affine transform. Adjacent capped paths remain in the same material
## pass, including at authored T/X intersections.
const MAP_CAP_SEGMENTS:=64
func _draw_map_sidewalk_caps(walks:Array[Dictionary],layer_index:int)->void:
	var points:=PackedVector2Array();var triangles:=PackedInt32Array()
	for prop in walks:
		if not suppressed_preview_id.is_empty() and str(prop.get("editor_source_id",""))==suppressed_preview_id:continue
		if not ignore_editor_mask and editor_hidden.has(editor_key(prop)):continue
		var raw:Array=prop.get("sidewalk_points",[])
		if raw.size()<2:continue
		var center:=point(prop.p);var angle:=float(prop.angle);var scale_axes:Array=prop.get("sidewalk_scale",[1,1]);var axes:=Vector2(float(scale_axes[0]),float(scale_axes[1]))
		var radius:float=(float(prop.get("sidewalk_width",3))*PPM*1.12+[6.0,2.0,-4.0][layer_index])*.5
		if radius<=0.0:continue
		for endpoint in raw:
			var local:=Vector2(float(endpoint[0]),float(endpoint[1]))*PPM
			var at:=center+(local*axes).rotated(angle);var start:=points.size();points.append(at)
			for segment in MAP_CAP_SEGMENTS:
				var offset:=Vector2.from_angle(TAU*float(segment)/float(MAP_CAP_SEGMENTS))*radius
				points.append(at+(offset*axes).rotated(angle))
			for segment in MAP_CAP_SEGMENTS:
				triangles.append_array(PackedInt32Array([start,start+1+segment,start+1+(segment+1)%MAP_CAP_SEGMENTS]))
	if triangles.is_empty():return
	draw_set_transform(Vector2.ZERO)
	var ink:Color=[Color("#717873"),Color("#c1bfb5"),Color("#aeb0a6")][layer_index]
	var colors:=PackedColorArray();colors.resize(points.size());colors.fill(ink)
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(),triangles,points,colors)

func _rounded(rect: Rect2, color: Color, radius := 12.0) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(int(radius))
	draw_style_box(style, rect)

## Parked cars share the alpha-trimmed model cache with moving traffic.
## Seed-based choices remain stable across streamed chunk reloads.
static func parked_art_for(seed_value: int) -> Dictionary:
	return TrafficCar.appearance_for(seed_value)


## Fixed metre-sized bays, not a scaled sprite. Keep stalls entirely inside
## the polygon and reserve a six-metre aisle between each pair of rows.
func _draw_polygon_parking(prop: Dictionary) -> void:
	var outline:=ParkingAccess.lot_outline(prop)
	if outline.size()<3:
		var half_size:=ParkingAccess.v(prop.size)*.5
		outline=PackedVector2Array([-half_size,Vector2(half_size.x,-half_size.y),half_size,Vector2(-half_size.x,half_size.y)])
	var pixels:=PackedVector2Array()
	for p in outline:pixels.append(p*PPM)
	draw_colored_polygon(pixels,Color("#464f52"))
	var border:=pixels.duplicate();border.append(pixels[0])
	draw_polyline(border,Color(.075,.078,.085,.44),17.0,true)
	draw_polyline(border,Color("#aaa89f"),10.0,true)
	draw_polyline(border,Color("#cac7b9"),3.0,true)
	var access: Dictionary=prop.get("road_access",{})
	if not access.is_empty():
		var throat:=PackedVector2Array()
		for p in ParkingAccess.polygon(prop):throat.append(p*PPM)
		draw_colored_polygon(throat,Color("#464f52"))
	# Each bay is open toward its own aisle, not toward the back of the row.
	var painted: Dictionary={}
	var lines:=PackedVector2Array()
	var stops:=PackedVector2Array()
	var stains:=PackedVector2Array()
	for stall in ParkingAccess.stall_layout(prop):
		var toward: Vector2=(stall.open-stall.head).normalized()
		var midpoint: Vector2=(stall.head+toward*.54)*PPM
		var along:=toward.orthogonal()*PPM*.72
		stops.append(midpoint-along)
		stops.append(midpoint+along)
		var seed_index:=int(stall.row)*193+int(stall.column)+int(prop.get("seed",0))
		if posmod(seed_index,3)==0:
			stains.append(midpoint+toward*13.0-along*.23)
			stains.append(midpoint+toward*27.0+along*.22)
		var corners: PackedVector2Array=stall.corners
		for i in range(3):
			var a:=corners[i]
			var b:=corners[i+1]
			var first:=Vector2i((a*1000.0).round())
			var last:=Vector2i((b*1000.0).round())
			var key:=str(first)+":"+str(last)
			var reverse_key:=str(last)+":"+str(first)
			if painted.has(key) or painted.has(reverse_key):continue
			painted[key]=true
			lines.append(a*PPM)
			lines.append(b*PPM)
	if not lines.is_empty():
		DetailBatch.draw(self,lines,PackedColorArray([Color("#d6d5ce")]),2.4)
		DetailBatch.draw(self,stops,PackedColorArray([Color(.055,.069,.084,.56)]),7.0)
		DetailBatch.draw(self,stops,PackedColorArray([Color("#c0bcae")]),3.5)
		DetailBatch.draw(self,stains,PackedColorArray([Color(.075,.065,.05,.21)]),11.0)


func _asphalt_apron(size: Vector2, seed_value: int, parking: bool,
		stall_width_m := 0.0, entrance_width_m := 0.0,
		prop: Dictionary = {}) -> void:
	# Tiny scaled-down aprons cannot fit full-sized parking markings or curbs.
	if minf(size.x,size.y)<100.0:
		draw_rect(Rect2(-size*.5,size),Color("464f52"))
		return
	# Warm rounded concrete curb and actual weathered charcoal asphalt.
	var bounds := Rect2(-size*.5,size)
	var curb := 16.0 if parking else 9.0
	_rounded(bounds,Color("b9b6a6") if parking else Color("a8aaa0"),
		38.0 if parking else 17.0)
	var roadbed := bounds.grow(-curb)
	_rounded(roadbed,Color("464f52"),28.0 if parking else 11.0)
	if parking:
		if ParkingAccess.paints_access(prop):
			# This throat is generated from the actual nearest road and
			# shares its polygon with world.surface_at(), including rotation.
			var join := PackedVector2Array()
			for local_m in ParkingAccess.polygon(prop):
				join.append(local_m * PPM)
			draw_colored_polygon(join, Color("464f52"))
			var access: Dictionary = prop.road_access
			var mouth := ParkingAccess.v(access.entry) * PPM
			var outward := ParkingAccess.v(access.outward)
			var tangent := outward.orthogonal()
			var edge_half := ParkingAccess.width_m(prop) * PPM * .5
			for side in [-1.0, 1.0]:
				var edge_point := mouth + tangent * float(side) * edge_half
				draw_line(edge_point, edge_point - outward * (curb + 16.0),
					Color("cbc7b5"), 5.0, true)
		else:
			# Retain a conservative -X entrance for old distant lots whose
			# nearest road is too far away for a credible connector.
			var opening := clampf(entrance_width_m * PPM, 110.0, size.y * .63) if entrance_width_m > 0.0 else maxf(115.0,minf(size.y*.36,185.0))
			draw_rect(Rect2(-size.x*.5-3.0,-opening*.5,curb+24.0,opening),
				Color("464f52"),true)
			for side in [-1.0,1.0]:
				draw_line(Vector2(-size.x*.5-2.0,side*opening*.5),
					Vector2(-size.x*.5+curb+25.0,side*opening*.5),
					Color("cbc7b5"),5.0,true)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + 918372
	# World-space shader handles fine grain; static oil, cracks and rubber
	# add depth without extra textures, collision or draw nodes.
	for i in (13 if parking else 5):
		var p := Vector2(rng.randf_range(roadbed.position.x+30.0,roadbed.end.x-30.0),
			rng.randf_range(roadbed.position.y+30.0,roadbed.end.y-30.0))
		draw_circle(p,rng.randf_range(8.0,32.0 if parking else 18.0),
			Color(.17,.21,.23,.20))
	for i in (18 if parking else 7):
		var p := Vector2(rng.randf_range(roadbed.position.x+24.0,roadbed.end.x-40.0),
			rng.randf_range(roadbed.position.y+24.0,roadbed.end.y-24.0))
		draw_line(p,p+Vector2(rng.randf_range(7.0,27.0),rng.randf_range(-4.0,4.0)),
			Color(.16,.19,.21,.27),rng.randf_range(1.2,2.6),true)
	if parking:
		var access: Dictionary = prop.get("road_access", {})
		var entry_side: int = int(access.get("side", 0))
		# For an entrance from +/-Y, rotate the bay grid so the central
		# driving aisle faces the real street and stalls stay on its sides.
		var vertical := entry_side >= 2
		var along := Vector2.DOWN if vertical else Vector2.RIGHT
		var across := along.orthogonal()
		var long_px := size.y if vertical else size.x
		var cross_px := size.x if vertical else size.y
		var stalls := clampi(int((long_px*.84)/(stall_width_m*PPM)),3,16) if stall_width_m > 0.0 else clampi(int(long_px/105.0),3,9)
		for side in [-1.0, 1.0]:
			for i in stalls+1:
				var t: float = lerpf(-long_px*.42,long_px*.42,float(i)/float(stalls))
				draw_line(along*t + across*float(side)*cross_px*.44,
					along*t + across*float(side)*cross_px*.22,
					Color("c9c8b4"),3.2,true)
			for i in stalls:
				var t: float = lerpf(-long_px*.42,long_px*.42,
					(float(i)+.5)/float(stalls))
				draw_line(along*(t-15.0)+across*float(side)*cross_px*.395,
					along*(t+15.0)+across*float(side)*cross_px*.395,
					Color("b2ab94"),5.0,true)
		# Entry arrows follow the real road-facing side, not a fixed +X.
		var inward := Vector2.RIGHT
		if not access.is_empty():
			inward = -ParkingAccess.v(access.outward)
		var arrow := inward * (-long_px*.11)
		draw_line(arrow-inward*31.0,arrow+inward*17.0,
			Color(.85,.83,.71,.40),4,true)
		for side in [-1.0,1.0]:
			draw_line(arrow+inward*17.0,arrow+inward*2.0+
				inward.orthogonal()*float(side)*11.0,
				Color(.85,.83,.71,.40),4,true)
	else:
		for i in 3:
			var x := -size.x*.30+float(i)*size.x*.30
			draw_line(Vector2(x,-size.y*.40),Vector2(x,size.y*.40),
				Color(.22,.26,.28,.23),1.8,true)


func _shrub(p: Vector2, radius: float, seed_value: int) -> void:
	# The same standalone vegetation art used for street trees makes the small
	# roadside planting beds fit the existing illustrated buildings.
	var sprite := Art.sprite("pine" if seed_value%4==0 else "tree",seed_value)
	draw_circle(p+Vector2(2.8,4.0),radius*.95,Color(.13,.19,.14,.26))
	draw_circle(p,radius*.92,Color("55734c"))
	if sprite != null:
		var diameter := radius*(1.7 if seed_value%3==0 else 1.9)
		draw_texture_rect(sprite,Rect2(p-Vector2.ONE*diameter*.5,
			Vector2.ONE*diameter),false,Color(.88,.96,.86,1.0))
	else:
		for i in 5:
			var leaf := p+Vector2.from_angle((float(i)+.4)*TAU/5.0)*radius*.43
			draw_circle(leaf,radius*.47,
				Color("769b68") if i%2==0 else Color("83a577"))


func _shrub_bed(size: Vector2, seed_value: int, circular: bool) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + 645192
	if circular:
		var r := minf(size.x,size.y)*.5
		draw_circle(Vector2.ZERO,r+8.0,Color("bcb8a6"))
		draw_circle(Vector2.ZERO,r,Color("6d785b"))
		draw_circle(Vector2.ZERO,r*.87,Color("635e48"))
		var count := clampi(int(r/25.0),3,9)
		for i in count:
			var angle := (float(i)+.15)*TAU/float(count)
			var placement := Vector2.from_angle(angle)*r*(.30 if i%3==0 else .51)
			_shrub(placement,minf(35.0,r*.32)*rng.randf_range(.78,1.18),seed_value+i)
	else:
		_rounded(Rect2(-size*.5,size),Color("bab9a5"),8.0)
		_rounded(Rect2(-size*.5+Vector2.ONE*5.0,
			size-Vector2.ONE*10.0),Color("625e48"),5.0)
		var count := clampi(int(size.x/maxf(25.0,size.y*.85)),2,12)
		for i in count:
			var x := lerpf(-size.x*.39,size.x*.39,(float(i)+.5)/float(count))
			var placement := Vector2(x,rng.randf_range(-size.y*.10,size.y*.10))
			_shrub(placement,minf(23.0,size.y*.30)*rng.randf_range(.8,1.15),seed_value+i)


## Existing named destinations share the same cached building batch but
## receive recognizable roof silhouettes and business-specific palettes.
static func destination_motif(title: String) -> String:
	var name := title.to_lower()
	if name.contains("motor house"): return "motorhouse"
	if name.contains("performance"): return "tuning"
	if name.contains("auto gallery"): return "showroom"
	if name.contains("fuel") or name.contains("fuel"): return "fuel"
	if name.contains("lodge"): return "lodge"
	if name.contains("marina"): return "marina"
	if name.contains("overlook") or name.contains("lookout"): return "scenic"
	if name.contains("raceworks") or name.contains("drag staging"): return "racing"
	if name.contains("quarry"): return "industrial"
	if name.contains("village") or name.contains("farm"): return "village"
	if name.contains("coastal"): return "coastal"
	return "service"

func _destination_roof_details(size: Vector2, title: String) -> void:
	# Every detail fits within the original static building footprint, so
	# it cannot alter service lanes, parked traffic or solid collisions.
	var theme_name := destination_motif(title)
	var accent := Color("e5ae69") if theme_name == "motorhouse" else Color("8fc0b7")
	if theme_name in ["racing", "industrial"]:
		accent = Color("c9886a")
	elif theme_name in ["scenic", "lodge", "village"]:
		accent = Color("c8bd8e")
	elif theme_name in ["marina", "coastal"]:
		accent = Color("78b4c5")
	var upper_left := Vector2(-size.x * .31, size.y * .12)
	var lower_right := Vector2(size.x * .31, size.y * .31)
	draw_line(upper_left, Vector2(lower_right.x, upper_left.y), accent.darkened(.24), 5.0, true)
	match theme_name:
		"motorhouse", "tuning":
			# Three recognizable orange service-bay canopies.
			for i in 3:
				var x := -size.x * .25 + float(i) * size.x * .18
				draw_rect(Rect2(Vector2(x, size.y * .16),
					Vector2(size.x * .145, size.y * .13)), Color(.14, .24, .27, .82), true)
				draw_line(Vector2(x, size.y * .16),
					Vector2(x + size.x * .145, size.y * .16), accent, 5.0, true)
		"showroom", "coastal":
			draw_rect(Rect2(Vector2(-size.x * .22, size.y * .12),
				Vector2(size.x * .44, size.y * .16)), Color(.36, .58, .63, .82), true)
			for i in 4:
				var x := -size.x * .17 + float(i) * size.x * .11
				draw_line(Vector2(x, size.y * .12), Vector2(x, size.y * .28),
					Color(.82, .94, .90, .62), 2.2, true)
		"fuel":
			for side in [-1.0, 1.0]:
				var x := float(side) * size.x * .14
				draw_rect(Rect2(Vector2(x - 12, size.y * .16),
					Vector2(24, 32)), Color("b9ddd1"), true)
				draw_rect(Rect2(Vector2(x - 7, size.y * .16 + 6),
					Vector2(14, 8)), Color("3f7376"), true)
		"racing":
			for i in 6:
				var x := -size.x * .27 + float(i) * size.x * .09
				draw_rect(Rect2(Vector2(x, size.y * .15),
					Vector2(size.x * .09, size.y * .11)),
					Color("d9d5c7") if i % 2 == 0 else Color("48585a"), true)
		"industrial":
			for i in 4:
				var x := -size.x * .20 + float(i) * size.x * .12
				draw_line(Vector2(x, size.y * .13),
					Vector2(x + 13, size.y * .28), accent, 5.0, true)
		"marina", "scenic":
			draw_arc(Vector2.ZERO + Vector2(0, size.y * .20),
				minf(size.x, size.y) * .12, 0.0, TAU, 18, accent, 3.0, true)
			for direction in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
				draw_line(Vector2(0, size.y * .20),
					Vector2(0, size.y * .20) + direction * minf(size.x, size.y) * .13,
					accent, 2.0, true)
		"lodge", "village":
			for i in 4:
				var y := size.y * (.14 + float(i) * .04)
				draw_line(Vector2(-size.x * .25, y),
					Vector2(size.x * .25, y), accent.darkened(.12), 3.0, true)

func _landmark_sign(kind: String, size: Vector2, title: String) -> void:
	# Every named destination gets a roof fascia and recognizable entrance.
	# Reuses original building art and the static scenery batch.
	var service := kind in ["garage","workshop","fuel","showroom","warehouse"]
	var motif := destination_motif(title)
	var accent := Color("c69a69") if service else Color("7ca49f")
	if motif == "motorhouse":
		accent = Color("e5ae69")
	elif motif in ["racing","industrial"]:
		accent = Color("c9886a")
	elif motif in ["marina","coastal"]:
		accent = Color("78b4c5")
	elif motif in ["scenic","lodge","village"]:
		accent = Color("c8bd8e")
	var width := minf(size.x*.78,410.0)
	var origin := Vector2(-size.x*.40,-size.y*.39)
	draw_rect(Rect2(origin,Vector2(width,36.0)),Color(.14,.22,.24,.80),true)
	draw_line(origin+Vector2(7,31),origin+Vector2(width-7,31),accent,3,true)
	var name := title.to_upper()
	if name.length()>25:
		name=name.substr(0,24)
	draw_string(ThemeDB.fallback_font,origin+Vector2(13,24),name,
		HORIZONTAL_ALIGNMENT_LEFT,int(width-22.0),20,Color("f1ebd9"))
	var entrance := Vector2(-size.x*.48,size.y*.23)
	draw_rect(Rect2(entrance,Vector2(42,54)),
		Color("749995") if service else Color("aeae9b"),true)
	draw_line(entrance+Vector2(8,9),entrance+Vector2(8,45),
		Color(.82,.90,.84,.62),3,true)


func _draw_player_garage(size: Vector2) -> void:
	# A genuine roof opening, not a switch-car icon on top of a solid prop.
	# The center drive-in bay is visible beneath the vehicle; roof/walls
	# have exactly the same geometry as the collision carve-out.
	var bounds := Rect2(-size * 0.5, size)
	_rounded(bounds.grow(12.0), Color("b3b7a7"), 16.0)
	_rounded(bounds, Color("26353b"), 11.0)
	var bay: Rect2 = GarageGeometry.bay_rect(size / PPM)
	bay = Rect2(bay.position * PPM, bay.size * PPM)
	_rounded(bay, Color("1c2b2e"), 5.0)
	_rounded(bay.grow(-18.0), Color("34464a"), 4.0)
	# Interior driving lines, wheel guide and target parking pad.
	var parking: Rect2 = GarageGeometry.parking_rect(size / PPM)
	parking = Rect2(parking.position * PPM, parking.size * PPM)
	draw_rect(parking, Color("9eb59c"), false, 5.0, true)
	draw_line(Vector2(parking.end.x - 15.0, parking.position.y + 16.0),
		Vector2(parking.end.x - 15.0, parking.end.y - 16.0),
		Color("c5a46c"), 6.0, true)
	for side in [-1.0, 1.0]:
		var y: float = float(side) * bay.size.y * 0.32
		draw_line(Vector2(bay.position.x - 100.0, y),
			Vector2(bay.position.x + 90.0, y),
			Color("c6ba91"), 4.0, true)
	for wall: Rect2 in GarageGeometry.wall_rects(size / PPM):
		var wall_px := Rect2(wall.position * PPM, wall.size * PPM)
		_rounded(wall_px, Color("6b8284"), 9.0)
		_rounded(wall_px.grow(-17.0), Color("a2b8b1"), 6.0)
		# Painted metal roof ribs communicate solid, roofed side wings.
		for i in int(wall_px.size.x / 90.0):
			var x := wall_px.position.x + 30.0 + float(i) * 90.0
			draw_line(Vector2(x, wall_px.position.y + 15.0),
				Vector2(x, wall_px.end.y - 15.0),
				Color("cadaae"), 4.0, true)
	# Bay posts mark the edge of the wide, physically unobstructed doorway.
	for side in [-1.0, 1.0]:
		var y: float = float(side) * bay.size.y * 0.5
		_rounded(Rect2(Vector2(bay.position.x - 8.0, y - 15.0),
			Vector2(29.0, 30.0)), Color("e6b36b"), 5.0)
	# Sign is on the solid wing, not across the drivable entrance.
	var sign_pos := Vector2(-size.x * 0.35, -size.y * 0.35)
	draw_rect(Rect2(sign_pos, Vector2(size.x * 0.7, 42.0)),
		Color("17282e"), true)
	draw_string(ThemeDB.fallback_font, sign_pos + Vector2(18.0, 29.0),
		"LAUREL MOTOR HOUSE  /  GARAGE", HORIZONTAL_ALIGNMENT_LEFT,
		int(size.x * 0.7 - 20.0), 24, Color("f3dfb7"))


func _draw_prop(prop: Dictionary) -> void:
	if not suppressed_preview_id.is_empty() and str(prop.get("editor_source_id",""))==suppressed_preview_id:return
	if not ignore_editor_mask and editor_hidden.has(editor_key(prop)):
		return
	var center := point(prop.p)
	var size := Vector2(float(prop.size[0]),float(prop.size[1]))*PPM
	var color := Color(prop.color)
	var kind: String = prop.kind
	var seed_value := int(prop.seed)
	draw_set_transform(center,float(prop.angle))
	if kind=="stunt_ramp":
		# The high orange edge is the actual takeoff lip (local -Y).
		draw_rect(Rect2(-size*.5+Vector2(6,9),size),Color(.04,.06,.08,.32))
		draw_polygon(PackedVector2Array([Vector2(-size.x*.5,-size.y*.5),Vector2(size.x*.5,-size.y*.5),Vector2(size.x*.5,size.y*.5),Vector2(-size.x*.5,size.y*.5)]),PackedColorArray([Color("#c4c7bf"),Color("#9da6a2"),Color("#59676b"),Color("#6f7b7d")]))
		for side in [-1.0,1.0]:
			draw_line(Vector2(side*size.x*.5,-size.y*.5),Vector2(side*size.x*.5,size.y*.5),Color("#38464b"),4,true)
		for i in range(1,6):
			var y:=lerpf(size.y*.5,-size.y*.5,float(i)/6)
			draw_line(Vector2(-size.x*.43,y),Vector2(size.x*.43,y),Color(.10,.14,.17,.25),2,true)
			draw_polyline(PackedVector2Array([Vector2(-size.x*.22,y+5),Vector2(0,y-6),Vector2(size.x*.22,y+5)]),Color("#e6d8a8"),2.5,true)
		draw_line(Vector2(-size.x*.5,-size.y*.5),Vector2(size.x*.5,-size.y*.5),Color("#f1ae5b"),7,true)
		return
	if kind=="sidewalk":
		for layer_index in 4:
			_draw_sidewalk_layer(prop,layer_index)
		return
	if prop.has("asset_path"):
		var project_texture: Texture2D = Art.project_sprite(str(prop.asset_path),prop.get("asset_region",[]))
		if project_texture!=null:
			if prop.has("facade_path") and Art.Skyline.displays_facade(str(prop.facade_path)):
				var skin:=Art.project_sprite(str(prop.facade_path))
				if skin!=null:
					var fitted:=preload("res://scripts/dev/building_selection_footprint.gd").selection_rect(project_texture,size)
					draw_texture_rect(skin,fitted,false)
					return
			# Original sprite bounds remain authoritative for selection and physics.
			var art_key:=preload("res://scripts/visual/skyline_assets.gd").yard_key(str(prop.asset_path))
			if not art_key.is_empty() and prop.get("asset_region",[]).is_empty():
				var updated:=preload("res://scripts/visual/skyline_assets.gd").drawable(art_key)
				if updated!=null:
					var original_box:=preload("res://scripts/dev/building_selection_footprint.gd").collision_rect(project_texture,size,kind,str(prop.asset_path))
					draw_texture_rect(updated,original_box,false)
					return
			if kind=="decorative_vehicle":
				var fleet_texture:=preload("res://scripts/visual/skyline_assets.gd").vehicle(str(prop.asset_path))
				if fleet_texture!=null:
					# Playable exports face down like their source files. The world uses up.
					if not str(prop.asset_path).begins_with("Vehicles/Traffic Vehicles/"):
						draw_set_transform(center,float(prop.angle)+PI)
					draw_texture_rect(fleet_texture,Rect2(-size*.5,size),false,Color(1,.976,1,1))
					return
			var tint:=Color(1,.976,1,1) if kind=="decorative_vehicle" else Color.WHITE
			var display_texture:=Art.display_sprite(str(prop.asset_path),project_texture)
			draw_texture_rect(display_texture,Art.display_rect(str(prop.asset_path),project_texture,display_texture,size,kind),false,tint)
		return
	# Drag-strip fixtures stay in the static chunk draw batch: no extra
	# runtime nodes, animation callbacks, or full-screen overlay sprites.
	if kind == "drag_prep":
		draw_rect(Rect2(-size * .5, size), Color("30383b"))
		for lane: float in [-1.0, 1.0]:
			var stripe_x: float = lane * size.x * 0.24
			draw_line(Vector2(stripe_x,-size.y*.40),Vector2(stripe_x,size.y*.40),Color("202629"),size.x*.12,true)
		return
	if kind == "drag_lane_mark":
		draw_rect(Rect2(-size*.5,size),Color("e9e4d7"))
		return
	if kind == "drag_tree":
		draw_rect(Rect2(Vector2(-size.x*.13,-size.y*.5),Vector2(size.x*.26,size.y)),Color("303637"))
		for side in [-1.0,1.0]:
			for index in 6:
				var lamp_pos: Vector2 = Vector2(side*size.x*.27,-size.y*.39+float(index)*size.y*.15)
				var lamp_color: Color = Color("ddbf74") if index<3 else Color("8eae82") if index==3 else Color("c66b5e")
				draw_circle(lamp_pos,size.x*.095,lamp_color)
		return
	if kind == "drag_scoreboard":
		draw_rect(Rect2(-size*.5,size),Color("263538"))
		draw_rect(Rect2(Vector2(-size.x*.43,-size.y*.38),Vector2(size.x*.86,size.y*.70)),Color("111e23"))
		draw_string(ThemeDB.fallback_font,Vector2(-size.x*.35,0),"ET",HORIZONTAL_ALIGNMENT_LEFT,-1,int(size.x*.30),Color("ecb86c"))
		return
	if GarageGeometry.is_player_garage(prop):
		_draw_player_garage(size)
		return
	# Controlled one-block pilot: original commercial rooftops replace the
	# repeated workshop sprite on a handful of existing downtown props.
	# Footprints, orientation, collision, road/parking layers remain as baked.
	if prop.has("downtown_pilot_style"):
		var pilot_texture: Texture2D = DowntownPilot.sprite(
			int(prop.downtown_pilot_style))
		if pilot_texture != null:
			draw_texture_rect(pilot_texture, Rect2(-size * .5, size), false)
			return
	var sprite: Texture2D = Art.sprite_for_prop(prop)
	if sprite!=null:
		var tint := Color.WHITE
		if kind in ["tree","pine","palm"]:
			# Preserve authored sprites above. Vary neighbouring procedural trees.
			var growth:=float(posmod(seed_value*17,31))/30.0
			tint=Color(.83,.91,.88).lerp(Color(1.0,.985,.87),growth)
		if kind in ["house","building","warehouse"]:
			tint = Color(1.0,0.98,0.94) if seed_value%2==0 else Color(0.94,0.98,1.0)
		var foliage:=Art.foliage_display_sprite(prop,sprite)
		draw_texture_rect(foliage,Art.foliage_display_rect(sprite,foliage,size),false,tint)
		if prop.has("poi"):
			_landmark_sign(kind,size,str(prop.poi))
			_destination_roof_details(size,str(prop.poi))
		return
	if kind in ["tree","pine","palm"]:
		var radius := size.x*.5
		# Top-down overlapping canopies; subtle warm footing, no hard cast shadow.
		draw_circle(Vector2(0,4),radius*1.02,Color("7c956c"))
		if kind == "palm":
			for i in 7:
				var direction := Vector2.from_angle(float(i)*TAU/7)
				draw_line(Vector2.ZERO,direction*radius,color,22,true)
				draw_line(direction*radius*.4,direction.rotated(.32)*radius*.8,color.lightened(.08),10,true)
		else:
			for i in 5:
				var offset := Vector2.from_angle(float(i)*TAU/5)*radius*.33
				draw_circle(offset,radius*.7,color.lightened(float(i%3)*.035))
			draw_circle(Vector2(-radius*.22,-radius*.19),radius*.58,color.lightened(.1))
		return
	if kind == "field":
		_rounded(Rect2(-size/2,size),color,50)
		# Alternating shaded planting ridges and soft crop highlights break up
		# uniform fields without adding thousands of tiny crop sprites.
		for side in [-1.0,1.0]:
			draw_line(Vector2(-size.x*.48,side*size.y*.47),Vector2(size.x*.48,side*size.y*.47),Color("8d9f76"),7,true)
			for post in range(int(size.x/80)):
				var p := Vector2(-size.x*.46+post*80,side*size.y*.47)
				draw_circle(p,4,Color("aeaa87"))
		var crop_rng := RandomNumberGenerator.new()
		crop_rng.seed = seed_value
		for row in range(int(size.y/100)):
			var y := -size.y/2+55+row*100
			var start := Vector2(-size.x/2+35,y)
			var finish := Vector2(size.x/2-35,y)
			draw_line(start,finish,color.darkened(.14 if row%2==0 else .095),23,true)
			draw_line(start+Vector2(0,-7),finish+Vector2(0,-7),color.lightened(.075),4,true)
			if row%2==0:
				for spot in 4:
					var x := lerpf(start.x+24,finish.x-24,(float(spot)+.5)/4.0)
					var p := Vector2(x+crop_rng.randf_range(-18,18),y+crop_rng.randf_range(-8,8))
					draw_circle(p,crop_rng.randf_range(5,9),color.lightened(.14))
		return
	if kind in ["start_line","finish_line"]:
		for row in 2:
			for column in int(size.x/12):
				var p := Vector2(-size.x/2+column*12,-size.y/2+row*12)
				draw_rect(Rect2(p,Vector2(12,12)),Color("e6dec7") if (column+row)%2==0 else Color("536764"))
		return
	if kind == "grandstand":
		_rounded(Rect2(-size/2,size),Color("c2c5b4"),12)
		for row in 5:
			var y := -size.y*.4+row*size.y*.18
			draw_line(Vector2(-size.x*.46,y),Vector2(size.x*.46,y),color.lightened(row*.02),18,true)
		_rounded(Rect2(Vector2(-size.x*.5,-size.y*.5),Vector2(size.x,size.y*.22)),Color("7b9b94"),9)
		return
	if kind == "bush":
		_shrub(Vector2.ZERO,minf(size.x,size.y)*.47,seed_value)
		return
	if kind == "sign":
		draw_line(Vector2(3,6),Vector2(13,16),Color(.12,.17,.18,.23),6,true)
		draw_line(Vector2(-size.x*.4,0),Vector2(size.x*.4,0),Color("d9d5bd"),8,true)
		draw_line(Vector2(-size.x*.33,-2),Vector2(size.x*.33,-2),
			Color("5e8577"),4,true)
		return
	if kind == "barrier":
		_rounded(Rect2(-size*.5,size),Color("c7c4af"),5)
		for i in 4:
			var x := -size.x*.34+size.x*.22*float(i)
			draw_line(Vector2(x,-size.y*.46),Vector2(x+size.x*.12,size.y*.46),
				Color("b97e62"),4,true)
		return
	if kind in ["planter","garden"]:
		var fixture:=preload("res://scripts/visual/skyline_assets.gd").drawable(kind)
		if fixture!=null:
			var span:=Vector2.ONE*(minf(size.x,size.y)+16.0) if kind=="planter" else size
			draw_texture_rect(fixture,Rect2(-span*.5,span),false)
			return
	if kind == "garden":
		_shrub_bed(size,seed_value,false)
		return
	if kind == "planter":
		_shrub_bed(size,seed_value,true)
		return
	if kind == "forecourt":
		_asphalt_apron(size,seed_value,false)
		return
	if kind == "lot":
		if prop.has("parking_outline") or bool(prop.get("editor_clip_pavement",false)):
			_draw_polygon_parking(prop);return
		_asphalt_apron(size,seed_value,true,
			float(prop.get("stall_width",0.0)),
			float(prop.get("entrance_width",0.0)), prop)
		return
	if kind == "parked_car":
		var art := parked_art_for(seed_value)
		# Same top-down models, alpha crop and proportions as moving traffic.
		# Paint into the static chunk draw list to avoid extra parked nodes.
		if not art.is_empty():
			var angle := float(art.rotation)
			var source: Vector2 = art.source_aspect
			var target := Vector2(size.y,size.x) if absf(angle)>0.01 else size
			var fitted := source*minf(target.x/source.x,target.y/source.y)
			_rounded(Rect2(-size*.5+Vector2(4,7),size),
				Color(.06,.09,.10,.22),9.0)
			draw_set_transform(center,float(prop.angle)+angle)
			draw_texture_rect_region(art.texture,Rect2(-fitted*.5,fitted),
				Rect2(art.region),Color(1,.976,1,1))
		else:
			_rounded(Rect2(-size*.5,size),color,9.0)
		return
	if kind == "rock":
		var fixture:=preload("res://scripts/visual/skyline_assets.gd").drawable("rock")
		if fixture!=null:
			# The square render has clear rows around the stone. Fit its actual
			# alpha extent to the local box at any authored width or height.
			draw_texture_rect_region(fixture,Rect2(-size/2,size),Rect2(3,20,250,217))
			return
		_rounded(Rect2(-size/2,size),color.darkened(.07),size.y*.4)
		_rounded(Rect2(-size*.35,size*.68),color.lightened(.09),size.y*.28)
		return
	if kind == "island":
		_shrub_bed(size,seed_value,true)
		return
	if kind == "dock":
		_rounded(Rect2(-size/2,size),color,7)
		for i in range(int(size.y/16)):
			draw_line(Vector2(-size.x/2,-size.y/2+i*16),Vector2(size.x/2,-size.y/2+i*16),color.darkened(.12),2)
		# Small moored boat, a soft rounded hull and warm canvas cabin.
		_rounded(Rect2(Vector2(size.x*.7,-size.y*.1),Vector2(50,155)),Color("e6e0c9"),24)
		_rounded(Rect2(Vector2(size.x*.7+10,0),Vector2(30,60)),Color("6b939a"),10)
		return
	if kind == "lamp":
		var fixture:=preload("res://scripts/visual/skyline_assets.gd").drawable("lamp")
		if fixture!=null:
			draw_texture_rect(fixture,Rect2(-4,-15,31,31),false)
			return
		draw_line(Vector2.ZERO,Vector2(18,0),Color("7a827a"),4,true)
		draw_circle(Vector2(19,0),7,Color("dfd2a9"))
		return
	# Buildings are modular roof illustrations. Palette and layout distinguish
	# town houses, shops, downtown blocks, warehouses and destination facilities.
	_rounded(Rect2(-size/2-Vector2.ONE*9,size+Vector2.ONE*18),Color("b1b59f"),17)
	_rounded(Rect2(-size/2,size),color.darkened(.16),14)
	var inset := Vector2(10,10)
	_rounded(Rect2(-size/2+inset,size-inset*2),color,12)
	if kind in ["house","coastal_house","lodge"]:
		var roof := color.darkened(.10) if kind=="house" else color.lightened(.04)
		_rounded(Rect2(-size/2+Vector2(9,13),size-Vector2(18,26)),roof,11)
		draw_line(Vector2(-size.x*.39,0),Vector2(size.x*.39,0),roof.lightened(.16),9,true)
		for side in [-1.0,1.0]:
			for i in 3:
				var p := Vector2(-size.x*.28+i*size.x*.28,side*size.y*.39)
				_rounded(Rect2(p-Vector2(13,8),Vector2(26,16)),Color("cfdbd4"),3)
		_rounded(Rect2(Vector2(size.x*.2,-size.y*.25),Vector2(25,32)),Color("baaa96"),4)
		for i in range(int(size.y/24)):
			var y := -size.y*.4+float(i)*22
			draw_line(Vector2(-size.x*.4,y),Vector2(size.x*.4,y),Color(0.3,0.3,0.25,.035),2)
	else:
		var roof := color.lightened(.07)
		_rounded(Rect2(-size/2+Vector2.ONE*15,size-Vector2.ONE*30),roof,8)
		var cols := maxi(2,int(size.x/90))
		for i in cols:
			var p := Vector2(-size.x*.32+i*size.x*.64/maxf(cols-1,1),-size.y*.28)
			_rounded(Rect2(p,Vector2(33,45)),Color("93b0af"),5)
		if kind in ["garage","workshop","warehouse","fuel"]:
			for i in 3:
				var y := -size.y*.32+i*size.y*.28
				_rounded(Rect2(Vector2(-size.x/2-4,y),Vector2(24,size.y*.20)),Color("8eaaa5"),4)
			_rounded(Rect2(Vector2(size.x*.12,-size.y*.1),Vector2(48,55)),Color("b5bcb0"),6)
			for i in 5:
				draw_line(Vector2(size.x*.12+8,-size.y*.1+8+i*9),Vector2(size.x*.12+40,-size.y*.1+8+i*9),Color("98a79e"),3)
		else:
			for side in [-1.0,1.0]:
				_rounded(Rect2(Vector2(-size.x*.34,side*size.y*.43),Vector2(size.x*.68,12)),Color("759a9b"),3)
	# Small service apron on the front-facing edge, outside the solid footprint.
	if kind in ["garage","workshop","showroom","fuel","cafe"]:
		_rounded(Rect2(Vector2(-size.x/2-55,-size.y*.3),Vector2(48,size.y*.6)),Color("c4c0ad"),9)
		var stripe := Color("c88e73") if kind in ["garage","workshop"] else Color("89a49b")
		draw_line(Vector2(-size.x/2,-size.y*.36),Vector2(-size.x/2,size.y*.36),stripe,10,true)
	if prop.has("poi"):
		_landmark_sign(kind,size,str(prop.poi))
		_destination_roof_details(size,str(prop.poi))
