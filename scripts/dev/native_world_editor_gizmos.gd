extends Node2D
## Dev-only drawing of the ACTUAL baked junction polygons and the existing
## Godot traffic graph. No shadow copy of browser road or lane math.
const PPM := 20.0
const ContactVisual=preload("res://scripts/world/contract_contact_visual.gd")
const Art = preload("res://scripts/world/coast_art.gd")
const EditSession=preload("res://scripts/dev/native_map_edit_session.gd")
const DraftSceneryCache=preload("res://scripts/dev/editor_draft_scenery_cache.gd")
var scenery_cache:Node2D
const FitRoadRaster=preload("res://scripts/dev/editor_fit_road_raster.gd")
const MotorFinish=preload("res://scripts/visual/motor_finish.gd")
var fit_road_cache:Node
var fit_diagnostic_cache:Node
var fit_diagnostic_source:Node2D
var _fit_diagnostic_key:Array=[]
var _fit_diagnostic_requested:=false

## Keep traffic/junction inspection visible; only the idle complete-map
## overlay can use a static raster. Selection, edits, layer isolation and
## close inspection retain original vector commands and exact draw order.
func _diagnostic_key()->Array:
	if not custom_terrain or runtime_playtest or not is_visible_in_tree() or DisplayServer.get_name()=="headless" or not bool(layer_flags.get("roads",true)) or not (show_lanes or show_junctions):return []
	if not network_is_draft or not is_instance_valid(network) or preview_network_stamp!=_visual_road_stamp or int(layer_flags.get("road_isolation_layer",99))!=99:return []
	if not selected.is_empty() or not selected_source_id.is_empty() or not group_selected_ids.is_empty() or marquee_active or not pending_shape.is_empty() or not drag_preview.is_empty() or source_anchor_mode:return []
	if zoom_level>=.035 or _draft_road_paint_key.size()<4 or not bool(_draft_road_paint_key[3]):return []
	return [network.get_instance_id(),preview_network_stamp,_visual_road_stamp,_local_visual_valid,show_lanes,show_junctions,_draft_road_paint_view]

func _paint_complete_diagnostic(canvas:Node2D)->void:_paint_diagnostic_ink(canvas,true)

func _use_fit_diagnostics()->bool:
	if not is_instance_valid(fit_diagnostic_source):return false
	var valid:bool=not _fit_diagnostic_key.is_empty() and _diagnostic_key()==_fit_diagnostic_key
	if not valid:
		fit_diagnostic_source.hide()
		if is_instance_valid(fit_diagnostic_cache):
			for entry in fit_diagnostic_cache.entries:entry.sprite.hide()
	return valid

func _update_fit_diagnostics()->void:
	if not is_instance_valid(fit_diagnostic_source):return
	var current:=_diagnostic_key()
	if current!=_fit_diagnostic_key:
		fit_diagnostic_cache.invalidate();_fit_diagnostic_key=current
		fit_diagnostic_source.visible=not current.is_empty()
		fit_diagnostic_source.queue_redraw();queue_redraw()
	if current.is_empty():return
	# A transient selection may hide the cached ink before the process
	# pass sees the key. Restore only the current validated context.
	fit_diagnostic_source.show()
	if fit_diagnostic_cache.ready_cache:
		for entry in fit_diagnostic_cache.entries:entry.sprite.show()
	var stretch:=get_viewport().get_stretch_transform().get_scale()
	var required:float=zoom_level*maxf(1.0,maxf(stretch.x,stretch.y))
	if fit_diagnostic_cache.has_attempt(current,required) or _fit_diagnostic_requested:return
	_fit_diagnostic_requested=true
	_finish_fit_diagnostic_request.call_deferred(current,required)

func _finish_fit_diagnostic_request(key:Array,required:float)->void:
	_fit_diagnostic_requested=false
	if key!=_fit_diagnostic_key or _diagnostic_key()!=key:return
	fit_diagnostic_cache.configure(self,{20:[{"node":fit_diagnostic_source,"paint":_paint_complete_diagnostic}]},key,_draft_road_paint_view,required)

# Close diagnostics remain actual vectors. Pointer edits and small camera
# movements reuse static ink while keeping authoring handles live.
var close_diagnostic_source:Node2D
var _close_diagnostic_key:Array=[]
var _close_diagnostic_view:=Rect2()
var close_diagnostic_redraw_count:=0
var diagnostic_edge_runs:=0
var diagnostic_edge_points:=0
var _live_scenery_view:=Rect2()

## Exact original-vertex runs, with world-station phase and neighboring
## segments for unchanged visible miters. Every crossing segment is kept,
## including a long road whose endpoints and midpoint are outside the view.
static func viewport_runs(path:PackedVector2Array,phase:float,view:Rect2)->Array[Dictionary]:
	if path.size()<2:return []
	if not view.has_area():return [{"path":path,"phase":phase}]
	var ranges:Array[Vector2i]=[]
	var stations:=PackedFloat64Array([phase])
	for i in range(1,path.size()):
		var a:=path[i-1];var b:=path[i]
		stations.append(stations[-1]+a.distance_to(b))
		if not view.intersects(Rect2(a.min(b),(a-b).abs()).grow(.1),true):continue
		var lo:=maxi(0,i-2);var hi:=mini(path.size()-1,i+1)
		if not ranges.is_empty() and lo<=ranges[-1].y:
			ranges[-1]=Vector2i(ranges[-1].x,maxi(ranges[-1].y,hi))
		else:ranges.append(Vector2i(lo,hi))
	var out:Array[Dictionary]=[]
	for r in ranges:out.append({"path":path.slice(r.x,r.y+1),"phase":stations[r.x]})
	return out

static func _cull_region_stale(cached:Rect2,visible:Rect2,padded:Rect2)->bool:
	# A zoom-in must shrink a previously whole-map capture, not just test
	# whether the new smaller viewport was contained in the old rectangle.
	return not cached.has_area() or not cached.encloses(visible) or cached.size.x>padded.size.x*1.4 or cached.size.y>padded.size.y*1.4

func _close_diagnostics_update()->void:
	if not is_instance_valid(close_diagnostic_source):return
	if _use_fit_diagnostics() or runtime_playtest or not bool(layer_flags.get("roads",true)) or not (show_junctions or show_lanes):
		close_diagnostic_source.hide();_close_diagnostic_key=[];return
	var key:Array=[world.get_instance_id() if is_instance_valid(world) else 0,network.get_instance_id() if is_instance_valid(network) else 0,_visual_context_stamp,_baseline_stamp,_visual_road_stamp,preview_network_stamp,_local_visual_valid,network_is_draft,show_lanes,show_junctions,int(layer_flags.get("road_isolation_layer",99)),hash(Roads.editor_hidden),selected.get("kind",""),selected.get("index",-1)]
	var visible:=_camera_paint_rect()
	var padded:=visible.grow(160.0/maxf(.003,zoom_level)+PPM*4.0)
	if _close_diagnostic_key!=key or _cull_region_stale(_close_diagnostic_view,visible,padded):
		_close_diagnostic_key=key;_close_diagnostic_view=padded
		close_diagnostic_redraw_count+=1;close_diagnostic_source.queue_redraw()
	close_diagnostic_source.show()

func _paint_close_diagnostic()->void:
	_paint_diagnostic_ink(close_diagnostic_source,false,_close_diagnostic_view)

func _actual_scenery_view()->Rect2:
	var viewport:=get_viewport();var inverse:=viewport.get_canvas_transform().affine_inverse()
	var screen:=viewport.get_visible_rect();var first:=inverse*screen.position
	var view:=Rect2(first,Vector2.ZERO)
	for p in [Vector2(screen.end.x,screen.position.y),screen.end,Vector2(screen.position.x,screen.end.y)]:view=view.expand(inverse*p)
	return view

func _live_scenery_cull(view:Rect2,enabled:bool)->void:
	if not is_instance_valid(preview_scenery):return
	var padded:=view.grow(240.0/maxf(.003,zoom_level))
	if not enabled:_live_scenery_view=Rect2()
	elif _cull_region_stale(_live_scenery_view,view,padded):_live_scenery_view=padded
	preview_scenery.set_editor_cull(_live_scenery_view,enabled)
	for batch in preview_order_batches:batch.set_editor_cull(_live_scenery_view,enabled)

var _fit_road_context:Array=[]
var _fit_road_requested:=false
var _fit_road_sources:Array=[]
func _fit_road_band_sources()->Dictionary:
	var groups:Dictionary={}
	var source_roads:Dictionary={}
	for road in draft_doc.get("roads",[]):source_roads[int(str(road.id).trim_prefix("road-"))]=road
	var visual_orders:=Roads.visual_road_orders(visual_junctions(),source_roads)
	var junction_bands:Dictionary={}
	for junction in visual_junctions():
		if bool(junction.get("alley_access",false)):continue
		for id in junction.roads:
			if Roads.editor_hidden.has(int(id)) or int(id)>=world.data.roads.size():
				junction_bands[Roads.junction_draw_z(junction,source_roads,visual_orders)]=true;break
	var alley_orders:Dictionary={}
	var has_alley:=false
	for road in draft_doc.get("roads",[]):
		if str(road.get("roadClass",""))=="alley" and EditSession.road_touches_layer(road,0):has_alley=true
		if draft_sidewalk_width(road)>0.0:alley_orders[int(road.get("drawOrder",0))]=true
	for entry in _fit_road_sources:
		var kind:String=entry.kind
		var number:int=entry.order
		if kind=="road" and preview_road_groups.get(number,[]).is_empty():continue
		if kind=="junction" and (not has_visual_topology() or not junction_bands.has(number)):continue
		if kind=="alley" and (not has_alley or not alley_orders.has(number)):continue
		var z:int=entry.node.z_index
		if not groups.has(z):groups[z]=[]
		groups[z].append(entry)
	return groups

func _fit_road_preview_update()->void:
	# Fixed source area: use only complete low-zoom draft paint, never
	# partial camera culling or a dynamic wet/time-varying surface.
	if not is_instance_valid(fit_road_cache):return
	var can_capture:=custom_terrain and not runtime_playtest and is_visible_in_tree() and not draft_doc.is_empty() and bool(layer_flags.get("roads",true)) and int(layer_flags.get("road_isolation_layer",99))==99 and drag_preview.is_empty() and zoom_level<.10 and _draft_road_paint_key.size()>3 and bool(_draft_road_paint_key[3])
	if not can_capture or DisplayServer.get_name()=="headless":
		if fit_road_cache.pending or fit_road_cache.ready_cache:fit_road_cache.invalidate()
		_fit_road_context=[];return
	var material:ShaderMaterial=preload("res://scripts/world/road_surface.tres")
	var rainfall:Variant=material.get_shader_parameter("rainfall")
	var wetness:Variant=material.get_shader_parameter("surface_wetness")
	if (rainfall!=null and float(rainfall)>0.0) or (wetness!=null and float(wetness)>0.0):
		if fit_road_cache.pending or fit_road_cache.ready_cache:fit_road_cache.invalidate()
		_fit_road_context=[];return
	var context:Array=[_draft_road_paint_key,_draft_junction_paint_key,_draft_alley_paint_key,_scenery_context_stamp,MotorFinish.sun,MotorFinish.night,MotorFinish.moisture,MotorFinish.world_detail,material.get_shader_parameter("road_detail"),material.get_shader_parameter("toolkit_detail_strength")]
	var req:=zoom_level*maxf(1.0,maxf(get_viewport().get_stretch_transform().get_scale().x,get_viewport().get_stretch_transform().get_scale().y))
	if _fit_road_context==context and fit_road_cache.has_attempt(context,req):return
	if _fit_road_context!=context:
		_fit_road_context=context.duplicate(true)
		fit_road_cache.invalidate()
	# Deferred allocation avoids changing children while drawing; live art
	# continues until the entire capture has rendered.
	if _fit_road_requested:return
	_fit_road_requested=true
	_finish_fit_road_request.call_deferred(context,req)

func _finish_fit_road_request(context:Array,req:float)->void:
	_fit_road_requested=false
	if context!=_fit_road_context or not is_instance_valid(fit_road_cache):return
	# Source rectangles cover normal overhang; expand for actual unusual
	# curved paths/oversize shoulders rather than clipping distant art.
	var region:=_draft_road_paint_view
	for entries in preview_road_groups.values():
		for entry in entries:
			var points:PackedVector2Array=entry.line
			if points.is_empty():continue
			var bounds:=Rect2(points[0],Vector2.ZERO)
			for point in points:bounds=bounds.expand(point)
			region=region.merge(bounds.grow(maxf(PPM*60.0,float(entry.width)*1.5)))
	fit_road_cache.configure(self,_fit_road_band_sources(),context,region,req)

func _fit_road(canvas:Node2D,order:int)->void:
	_paint_draft_road_band(order,canvas)

func _fit_alley(canvas:Node2D,order:int)->void:
	_paint_draft_alley_access(order,canvas)

func _fit_junction(canvas:Node2D,shoulder:bool,band:int)->void:
	_draw_draft_junctions(shoulder,canvas,band)

var _scenery_cache_rain:=-1.0
var _scenery_context_stamp:=-1
var _walk_junction_stamp:=-1
var _walk_junctions:Array[Dictionary]=[]
var _draft_road_paint_key:Array=[]
var _draft_road_paint_view:=Rect2()
var _draft_road_overlays:Array[Dictionary]=[]
var _draft_junction_paint_key:Array=[]
var _draft_junction_paint_view:=Rect2()
var _draft_alley_paint_view:=Rect2()
var _draft_alley_paint_key:Array=[]
var draft_road_rebuild_count:=0
var draft_junction_redraw_count:=0
var draft_alley_redraw_count:=0
const ParkingReview=preload("res://scripts/dev/native_parking_review.gd")
var selected_parking_review: Dictionary={}
const MarkerRules=preload("res://scripts/world/authored_marker_rules.gd")
const LevelSelection=preload("res://scripts/dev/native_editor_multiselect.gd")
const EDITOR_ANNOTATION_Z:=64
const EDITOR_DRAG_Z:=60
const DealerPavement=preload("res://scripts/world/dealership_pavement.gd")
const RoadJump=preload("res://scripts/world/road_jump.gd")
const Roads=preload("res://scripts/world/coast_roads.gd")
const GroundMaterial=preload("res://scripts/world/coast_chunk.gd")
const TrafficPreviewGeometry=preload("res://scripts/dev/native_traffic_preview.gd")
const Lanes=preload("res://scripts/world/traffic_lane_geometry.gd")
const JunctionFurniture=preload("res://scripts/world/junction_furniture.gd")
const CornerGeometry=preload("res://scripts/world/junction_corner_geometry.gd")
const Sidewalks=preload("res://scripts/dev/sidewalk_topology.gd")
const BuildingSelection=preload("res://scripts/dev/building_selection_footprint.gd")
const Guardrails=preload("res://scripts/world/guardrail_geometry.gd")
const BridgeArt=preload("res://scripts/world/coast_bridges.gd")
const MountainGeometry=preload("res://scripts/world/mountain_barrier_geometry.gd")
const MountainPreview=preload("res://scripts/dev/native_mountain_preview.gd")
var mountain_preview: Node2D
var bridge_overrides: Dictionary={}
var bridge_redraw_roads: Dictionary={}
var preview_body: StaticBody2D
var graded_preview_bodies:Dictionary={}
var preview_scenery: Node2D
var preview_order_batches: Array[Node2D]=[]
var preview_road_canvases: Dictionary={}
var preview_road_groups: Dictionary={}
var preview_junction_canvases: Array[Node2D]=[]
var preview_alley_access: Dictionary={}
var paved_terrain_preview: Node2D
var paved_preview_regions: Array[Dictionary]=[]
var _paved_preview_stamp: int=-1
var original_by_id: Dictionary = {}
var _original_roads: Dictionary={}
var _original_regions: Dictionary={}
var _original_markers: Dictionary={}
var _baseline_stamp:=-1
var preview_collisions_enabled := false

var world
var network
var network_is_draft:=false
var preview_junctions: Array=[]
var preview_network_stamp: int=-1
var _visual_road_stamp: int=-1
var _visual_context_stamp: int=-1
var _local_visual_junctions: Array=[]
var _local_visual_valid:=false
# Geometry only, bounded so huge maps keep the existing asynchronous path.
const LOCAL_JUNCTION_ROAD_LIMIT:=80
const LOCAL_JUNCTION_POINT_LIMIT:=600

func visual_junctions() -> Array:
	if _local_visual_valid:return _local_visual_junctions
	if network_is_draft and preview_network_stamp==_visual_road_stamp:return preview_junctions
	return []

func has_visual_topology() -> bool:
	return _local_visual_valid or (network_is_draft and preview_network_stamp==_visual_road_stamp)
var selected: Dictionary = {}
var draft_doc: Dictionary = {}
var dealership_records: Array = []
var focused_dealer_id := ""
var draft_initial: Dictionary = {}
var drag_preview: Dictionary = {}
var selected_source_id := ""
var group_selected_ids: Array[String]=[]
var group_selected_lookup: Dictionary={}
var group_drag_offset:=Vector2.ZERO
var marquee_active:=false
var marquee_rect:=Rect2()
var custom_terrain:=false
## Render the saved authoring geometry without editor handles during a drive.
var runtime_playtest:=false
var show_hitboxes:=false
const HitboxScenery=preload("res://scripts/world/coast_scenery.gd")
const HitboxGarage=preload("res://scripts/world/garage_geometry.gd")
var preview_indices: Dictionary={}
var scenery_rebuild_count:=0
var _props_stamp:=-1
var _source_props_by_id:Dictionary={}
var _source_walk_props:Array[Dictionary]=[]
var _scenery_records:Dictionary={}
var _scenery_instances:Dictionary={}
var _parking_solid_signatures:Dictionary={}
var _scenery_instance_context:Array=[]
var scenery_instances_rebuilt:=0
var collision_shapes_rebuilt:=0
var _collision_records:Dictionary={}
var _collision_shapes:Dictionary={}
var _collision_context:Array=[]
var _moving_collision_id:=""
var _parking_road_stamp:=-1
var _auto_rail_stamp:=-1
var _auto_rail_preview: Array[PackedVector2Array]=[]
var auto_rail_scenery:Node2D
var _auto_rail_view:=Rect2()
var _collision_stamp:=-1
var drag_scenery: Node2D
var drag_outline: Node2D
var drag_redraw_count:=0
var static_redraw_count:=0
var selected_anchor_index := -1
var gate_shape_edit_id:=""
var gate_shape_edit_index:=-1
var pending_shape: Array[Vector2] = []
var measurement_points: Array[Vector2]=[]
var angle_guide_degrees:=0.0
var pending_tool := ""
var source_anchor_mode := false
var zoom_level := 1.0
var road_width_scale:=1.0
var pending_sidewalk_width:=3.7
var pending_road_width:=10.0
var pending_road_class:="city"
var pending_road_surface:="asphalt"
const AutoWalkways=preload("res://scripts/world/urban_walkways.gd")
const RailClip=preload("res://scripts/world/road_marking_clip.gd")
var layer_flags: Dictionary={"terrain":true,"roads":true,"scenery":true,"markers":true,"grid":false}

func set_draft(source: Dictionary, baseline: Dictionary, preview: Dictionary = {},
		source_id: String = "", point_index: int = -1) -> void:
	draft_doc = source
	draft_initial = baseline
	var scenery_context:=hash([source.get("world",{}),source.get("regions",[]),source.get("terrainHeight",{}),source.get("rain_intensity",0.0)])
	if scenery_context!=_scenery_context_stamp:
		_scenery_context_stamp=scenery_context
		invalidate_scenery_raster()
	var source_roads: Array=source.get("roads",[])
	var visual_stamp: int=hash(source_roads)
	# Include world/width context to avoid reusing a different map's geometry.
	var context_stamp: int=hash([visual_stamp,world.get_instance_id() if is_instance_valid(world) else 0,baseline.get("roads",[]),road_width_scale])
	if context_stamp!=_visual_context_stamp:
		_visual_context_stamp=context_stamp
		_visual_road_stamp=visual_stamp
		_local_visual_valid=false
		_local_visual_junctions=[]
		var points:=0
		for road in source_roads:points+=road.get("points",[]).size()
		if is_instance_valid(world) and source_roads.size()<=LOCAL_JUNCTION_ROAD_LIMIT and points<=LOCAL_JUNCTION_POINT_LIMIT and (custom_terrain or source_roads!=baseline.get("roads",[])):
			_local_visual_junctions=TrafficPreviewGeometry.visual_junctions(world.data,source_roads,baseline.get("roads",[]),float(source.get("morrowRoadWidthScale",1.0)))
			_local_visual_valid=true
	refresh_auto_rails(source,baseline)
	var baseline_stamp: int=hash(baseline)
	if baseline_stamp!=_baseline_stamp:
		_baseline_stamp=baseline_stamp
		original_by_id.clear();_original_roads.clear();_original_regions.clear();_original_markers.clear()
		for original in baseline.get("props",[]):original_by_id[str(original.id)]=original
		for original in baseline.get("roads",[]):_original_roads[str(original.id)]=original
		for original in baseline.get("regions",[]):_original_regions[str(original.id)]=original
		for original in baseline.get("markers",[]):_original_markers[str(original.id)]=original
	drag_preview = preview
	_refresh_paved_terrain(source,baseline)
	var drag_id:=str(preview.get("id","")) if preview.get("kind","")=="prop" else ""
	# A custom draft already has a live instance for every source asset.
	# Suppressing one for its moving overlay must not rebuild 4,000 props.
	var content_stamp:int=hash([source.get("props",[]),baseline.get("props",[])])
	var props_stamp:int=hash([content_stamp,_baseline_stamp,world.get_instance_id() if is_instance_valid(world) else 0,"" if custom_terrain else drag_id,int(layer_flags.get("road_isolation_layer",99))])
	if props_stamp!=_props_stamp or not is_instance_valid(preview_scenery):
		_props_stamp=props_stamp
		_source_props_by_id.clear();_source_walk_props.clear()
		for prop in source.get("props",[]):
			_source_props_by_id[str(prop.id)]=prop
			if str(prop.get("type","")) in ["sidewalk","guardrail"]:_source_walk_props.append(prop)
		_refresh_preview_scenery()
	elif _parking_road_stamp!=context_stamp:
		_refresh_parking_roads()
	if is_instance_valid(preview_scenery) and preview_scenery.suppressed_preview_id!=drag_id:
		_refresh_drag_canvases()
	_parking_road_stamp=context_stamp
	selected_source_id = source_id
	selected_parking_review={}
	for prop in source.get("props",[]):
		if str(prop.id)!=source_id or str(prop.get("type",""))!="parking":continue
		selected_parking_review=ParkingReview.review(ParkingReview.lot_instance(prop),ParkingReview.road_paths(source_roads),draft_doc.get("props",[]))
		break
	selected_anchor_index = point_index if not source_id.is_empty() else -1
	if not is_instance_valid(mountain_preview):
		mountain_preview=MountainPreview.new();add_child(mountain_preview)
	mountain_preview.visible=bool(layer_flags.get("terrain",true))
	mountain_preview.configure(source,baseline,source_id,preview_collisions_enabled)
	# Collider definitions are independent of the transient dragged ID.
	# Only a changed actual source record creates/replaces shapes.
	var collision_stamp:int=hash([content_stamp,_baseline_stamp,world.get_instance_id() if is_instance_valid(world) else 0])
	if _collision_stamp!=collision_stamp or not is_instance_valid(preview_body):
		_collision_stamp=collision_stamp
		_rebuild_preview_collisions()
	_sync_collision_drag(preview)
	queue_redraw()

func refresh_auto_rails(source: Dictionary,baseline: Dictionary) -> void:
	var source_roads: Array=source.get("roads",[])
	var joins: Array=visual_junctions() if has_visual_topology() else []
	if joins.is_empty() and is_instance_valid(world) and source_roads==baseline.get("roads",[]):joins=world.data.get("junctions",[])
	var rail_stamp: int=hash([source_roads,source.get("world",{}),road_width_scale,_visual_context_stamp,joins])
	if rail_stamp!=_auto_rail_stamp:
		_auto_rail_stamp=rail_stamp
		_auto_rail_preview.clear()
		var roads: Array=source.get("roads",[])
		if roads.any(func(r: Dictionary)->bool:return r.has("autoGuardrails")):
			var paths: Dictionary={}
			for road in roads:paths[str(road.id)]=EditSession.road_path(road)
			var size:=Vector2(float(source.world.width),float(source.world.height))
			_auto_rail_preview=EditSession.AutoRails.preview(roads,paths,Rect2(Vector2.ZERO,size),road_width_scale,joins)

		_refresh_auto_rail_art()

## Render the existing generated safe paths through the exact same artwork
## canvas and real metre width as independent guardrail props. Match the
## compiler's bounded 100-point paint batches, without changing path data.
func _refresh_auto_rail_art()->void:
	if not is_instance_valid(auto_rail_scenery):
		if _auto_rail_preview.is_empty():return
		auto_rail_scenery=Node2D.new()
		auto_rail_scenery.name="AutoGuardrailArtwork"
		auto_rail_scenery.set_script(HitboxScenery)
		auto_rail_scenery.ignore_editor_mask=true
		auto_rail_scenery.z_as_relative=false
		auto_rail_scenery.z_index=Guardrails.artwork_z({})
		add_child(auto_rail_scenery)
	var props:Array[Dictionary]=[]
	for run_index in _auto_rail_preview.size():
		var path:PackedVector2Array=_auto_rail_preview[run_index]
		var serial:=0
		for first in range(0,path.size()-1,99):
			var points:=path.slice(first,mini(first+100,path.size()))
			if points.size()<2:continue
			var bounds:=Rect2(points[0],Vector2.ZERO)
			for point in points:bounds=bounds.expand(point)
			var center:=bounds.get_center()
			var local:Array=[]
			for point in points:local.append([point.x-center.x,point.y-center.y])
			props.append({"kind":"guardrail","authoring_id":"prop-auto-rail-preview-%d-right-%d"%[run_index,serial],"p":[center.x,center.y],"size":[bounds.size.x+EditSession.AutoRails.WIDTH,bounds.size.y+EditSession.AutoRails.WIDTH],"angle":0.0,"guardrail_points":local,"guardrail_width":EditSession.AutoRails.WIDTH,"guardrail_scale":[1.0,1.0]})
			serial+=1
	auto_rail_scenery.guardrail_art_post_phases=Guardrails.auto_art_post_phases(props)
	auto_rail_scenery.prop_list=props
	_refresh_guardrail_terminals()
	_update_auto_rail_view()
	_sync_auto_rail_visibility()
	auto_rail_scenery.queue_redraw()

func _sync_auto_rail_visibility()->void:
	if is_instance_valid(auto_rail_scenery):auto_rail_scenery.visible=not runtime_playtest and bool(layer_flags.get("roads",true)) and not auto_rail_scenery.prop_list.is_empty()

func _update_auto_rail_view()->void:
	if not is_instance_valid(auto_rail_scenery) or not is_inside_tree():return
	var view:=_actual_scenery_view()
	var padded:=view.grow(240.0/maxf(.003,zoom_level))
	if _cull_region_stale(_auto_rail_view,view,padded):_auto_rail_view=padded
	auto_rail_scenery.set_editor_cull(_auto_rail_view,true)


func set_pending_shape(points: Array[Vector2], tool: String) -> void:
	pending_shape = points.duplicate()
	pending_tool = tool
	queue_redraw()


func set_preview_collision_enabled(enabled: bool) -> void:
	preview_collisions_enabled = enabled
	if is_instance_valid(preview_body):
		preview_body.collision_layer = 1 if enabled else 0
	for body in graded_preview_bodies.values():body.collision_layer=int(body.get_meta("active_bits")) if enabled else 0
	if is_instance_valid(mountain_preview) and is_instance_valid(mountain_preview.body):mountain_preview.body.collision_layer=1 if enabled else 0


func _prop_modified(prop: Dictionary) -> bool:
	var previous: Dictionary = original_by_id.get(str(prop.get("id","")),{})
	return previous.is_empty() or previous != prop


## Match Python zlib.crc32(id) & 0x7fffffff for the artwork variant
## that will be generated by Save to Game.
func _source_seed(identity: String) -> int:
	var crc := 0xffffffff
	for value in identity.to_utf8_buffer():
		crc = crc ^ int(value)
		for _bit in 8:
			crc = (crc >> 1) ^ 0xedb88320 if (crc & 1) != 0 else crc >> 1
	return (~crc) & 0x7fffffff


func _refresh_preview_scenery() -> void:
	if is_instance_valid(scenery_cache):scenery_cache.invalidate()
	if not is_instance_valid(preview_scenery):
		preview_scenery = Node2D.new()
		preview_scenery.name = "LiveDraftSceneryArtwork"
		preview_scenery.set_script(preload("res://scripts/world/coast_scenery.gd"))
		preview_scenery.origin_m = Vector2.ZERO
		preview_scenery.z_as_relative=false
		preview_scenery.z_index = 6
		preview_scenery.filter_default_draw_order=true
		preview_scenery.process_mode = Node.PROCESS_MODE_ALWAYS
		preview_scenery.ignore_editor_mask=true
		add_child(preview_scenery)
	var rendered: Array[Dictionary] = []
	var next_records:Dictionary={}
	var next_instances:Dictionary={}
	var context:Array=[world.get_instance_id() if is_instance_valid(world) else 0,_baseline_stamp]
	if context!=_scenery_instance_context:
		_scenery_instance_context=context;_scenery_records.clear();_scenery_instances.clear();_parking_solid_signatures.clear()
	preview_indices.clear();scenery_rebuild_count+=1
	var parking_roads: Array[Dictionary]=[]
	var parking_roads_ready:=false
	var parking_solids:Dictionary={}
	var parking_solids_ready:=false
	var next_parking_signatures:Dictionary={}
	for prop in draft_doc.get("props",[]):
		if bool(prop.get("hidden",false)) or (not runtime_playtest and not LevelSelection.entity_matches_layer("props",prop,int(layer_flags.get("road_isolation_layer",99)))) or (not _prop_modified(prop) and str(prop.id)!=str(drag_preview.get("id",""))):
			continue
		var id:=str(prop.id)
		var prior:Dictionary=_scenery_records.get(id,{})
		var can_reuse:bool=prior==prop and _scenery_instances.has(id)
		if str(prop.get("type",""))=="parking":
			if not parking_solids_ready:
				parking_solids=ParkingReview.solid_index(draft_doc.get("props",[]))
				parking_solids_ready=true
			var signature:=ParkingReview.solid_signature(ParkingReview.lot_instance(prop),parking_solids)
			var old_signature:Array=_parking_solid_signatures.get(id,[])
			can_reuse=can_reuse and _parking_road_stamp==_visual_context_stamp
			next_parking_signatures[id]=old_signature if old_signature==signature else signature.duplicate(true)
			if can_reuse and old_signature!=signature:
				# Existing lot artwork/identity is retained. Only the actual
				# affected derived paint/throat needs a new blocker review.
				if not parking_roads_ready:
					parking_roads=ParkingReview.road_paths(draft_doc.get("roads",[]))
					parking_roads_ready=true
				var existing_lot:Dictionary=_scenery_instances[id]
				var review:=ParkingReview.review(existing_lot,parking_roads,draft_doc.get("props",[]),parking_solids,false)
				existing_lot.erase("road_access")
				if review.has("access"):existing_lot.road_access=review.access
				existing_lot["stall_blockers"]=review.stall_blockers if review.has("stall_blockers") else ParkingReview.source_solids(existing_lot,draft_doc.get("props",[]),parking_solids)
		if can_reuse:
			var cached:Dictionary=_scenery_instances[id]
			next_records[id]=prior;next_instances[id]=cached
			preview_indices[id]=rendered.size();rendered.append(cached)
			continue
		scenery_instances_rebuilt+=1
		var size: Vector2 = _prop_size(prop)/PPM
		var pos := Vector2(float(prop.x),float(prop.y))
		var kind := str(prop.get("type",""))
		match kind:
			"oak":kind="tree"
			"gas_station":kind="fuel"
			"streetlight":kind="lamp"
			"parking":kind="lot"
		var instance: Dictionary = {
			"kind":kind,"p":[pos.x,pos.y],
			"size":[size.x,size.y],
			"angle":deg_to_rad(float(prop.get("rotation",0.0))),
			"seed":_source_seed(str(prop.id)),
			"color":"9dac94","radius":maxf(size.x,size.y)*0.35,
			"solid":kind not in ["tree","pine","palm","bush","field",
				"garden","planter","lamp","sign","dock","lot","forecourt","stunt_ramp"]
		}
		if prop.get("sourceAppearance") is Dictionary:
			var appearance: Dictionary=prop.sourceAppearance.duplicate(true)
			for key in ["p","size","angle"]:appearance[key]=instance[key]
			instance=appearance
		if prop.has("assetPath"):
			instance["asset_path"]=str(prop.assetPath)
			if prop.has("facadePath"):instance["facade_path"]=str(prop.facadePath)
			if prop.has("assetRegion"):instance["asset_region"]=prop.assetRegion
			instance["solid"]=str(prop.get("type",""))=="decorative_vehicle" or str(prop.get("assetCollision","solid"))=="solid"
		elif str(prop.get("assetId","")).begins_with("game-"):
			instance["asset_kind"]=str(prop.assetId).trim_prefix("game-")
		if kind=="sidewalk":
			instance["sidewalk_points"]=prop.sidewalkPoints
			instance["sidewalk_width"]=prop.sidewalkWidth
			instance["sidewalk_scale"]=[float(prop.get("scale",1))*float(prop.get("scaleX",1)),float(prop.get("scale",1))*float(prop.get("scaleY",1))]
		elif kind=="guardrail":
			instance["guardrail_points"]=prop.guardrailPoints
			instance["guardrail_width"]=prop.guardrailWidth
			if prop.has("guardrailLayers"):instance["guardrail_layers"]=prop.guardrailLayers.duplicate()
			if prop.has("guardrailArtLayer"):instance["guardrail_art_layer"]=int(prop.guardrailArtLayer)
			instance["guardrail_scale"]=[float(prop.get("scale",1))*float(prop.get("scaleX",1)),float(prop.get("scale",1))*float(prop.get("scaleY",1))]
		if kind=="lot":
			instance["editor_clip_pavement"]=true
			instance["stall_width"]=float(prop.get("stallWidth",3.0))
			instance["stall_direction"]=str(prop.get("stallDirection","auto"))
			instance["entrance_width"]=float(prop.get("entranceWidth",8.0))
			if prop.has("parkingOutline"):instance["parking_outline"]=prop.parkingOutline
			if not parking_roads_ready:
				parking_roads=ParkingReview.road_paths(draft_doc.get("roads",[]))
				parking_roads_ready=true
			var access_review:=ParkingReview.review(instance,parking_roads,draft_doc.get("props",[]),parking_solids,false)
			instance.erase("road_access")
			if access_review.has("access"):instance["road_access"]=access_review.access
			instance["stall_blockers"]=access_review.stall_blockers if access_review.has("stall_blockers") else ParkingReview.source_solids(instance,draft_doc.get("props",[]),parking_solids)
		instance["editor_draw_order"]=int(prop.get("drawOrder",0))
		instance["road_layer"]=int(prop.get("roadLayer",0))
		instance["editor_source_id"]=str(prop.id)
		next_records[id]=prop.duplicate(true);next_instances[id]=instance
		preview_indices[id]=rendered.size();rendered.append(instance)
	_scenery_records=next_records;_scenery_instances=next_instances;_parking_solid_signatures=next_parking_signatures
	preview_scenery.prop_list = rendered
	for old_batch in preview_order_batches:
		preview_scenery.remove_child(old_batch)
		old_batch.queue_free()
	preview_order_batches.clear()
	var ordered: Dictionary={}
	for instance in rendered:
		var order:=int(instance.get("editor_draw_order",0))
		var raised_rail:=str(instance.kind)=="guardrail" and Guardrails.artwork_layer(instance)>0
		var level:=int(instance.get("road_layer",0))
		if order==0 and str(instance.kind) not in ["lot","forecourt"] and not raised_rail and level==0:continue
		var z:=Guardrails.artwork_z(instance) if raised_rail else Roads.surface_draw_z(order,1 if str(instance.kind) in ["lot","forecourt"] else 6)
		if level!=0:z=(47 if runtime_playtest else 50+level+2) if level<0 else 6+16*level
		if not ordered.has(z):
			var batch: Array[Dictionary]=[]
			ordered[z]=batch
		ordered[z].append(instance)
	for order in ordered:
		var art:=Node2D.new()
		art.set_script(preload("res://scripts/world/coast_scenery.gd"))
		art.ignore_editor_mask=true
		art.z_as_relative=false
		art.z_index=int(order)
		art.prop_list=ordered[order]
		preview_scenery.add_child(art)
		preview_order_batches.append(art)
	_refresh_guardrail_terminals()
	preview_scenery.visible=bool(layer_flags.get("scenery",true))
	_live_scenery_cull(_actual_scenery_view(),custom_terrain and not runtime_playtest)
	preview_scenery.queue_redraw()
	_refresh_drag_canvases()


## Derive the same terminal flags for all source rails and current road-
## linked preview pieces, even when a nearby manual rail remains baked.
## Called only when preview topology or the authored prop set changes.
func _refresh_guardrail_terminals()->void:
	var rails:Array[Dictionary]=[]
	for prop in _source_walk_props:
		if str(prop.get("type",""))!="guardrail" or bool(prop.get("hidden",false)):continue
		var scale_value:=float(prop.get("scale",1.0))
		var row:Dictionary={"kind":"guardrail","authoring_id":str(prop.id),"p":[float(prop.x),float(prop.y)],"angle":deg_to_rad(float(prop.get("rotation",0))),"guardrail_points":prop.guardrailPoints,"guardrail_width":prop.guardrailWidth,"guardrail_scale":[scale_value*float(prop.get("scaleX",1)),scale_value*float(prop.get("scaleY",1))]}
		if prop.has("guardrailLayers"):row.guardrail_layers=prop.guardrailLayers
		if prop.has("guardrailArtLayer"):row.guardrail_art_layer=prop.guardrailArtLayer
		rails.append(row)
	if is_instance_valid(auto_rail_scenery):rails.append_array(auto_rail_scenery.prop_list)
	var flags:Dictionary={}
	Guardrails.auto_art_post_phases(rails,flags)
	if is_instance_valid(preview_scenery):
		preview_scenery.guardrail_art_terminal_ends=flags
		preview_scenery.queue_redraw()
	for batch in preview_order_batches:
		batch.guardrail_art_terminal_ends=flags;batch.queue_redraw()
	if is_instance_valid(auto_rail_scenery):
		auto_rail_scenery.guardrail_art_terminal_ends=flags;auto_rail_scenery.queue_redraw()

# Road edits alter the throat independently of lot placement. Recalculate only
# displayed draft lots, not all prop textures/collision bodies.
func _refresh_parking_roads() -> void:
	if is_instance_valid(scenery_cache):scenery_cache.invalidate()
	if not is_instance_valid(preview_scenery):return
	var paths: Array[Dictionary]=[]
	var indexed:Dictionary={}
	var initialized:=false
	for instance in preview_scenery.prop_list:
		if str(instance.get("kind",""))!="lot":continue
		if not initialized:
			paths=ParkingReview.road_paths(draft_doc.get("roads",[]))
			indexed=ParkingReview.solid_index(draft_doc.get("props",[]));initialized=true
		instance.erase("road_access")
		var review:=ParkingReview.review(instance,paths,draft_doc.get("props",[]),indexed,false)
		if review.has("access"):instance.road_access=review.access
		instance["stall_blockers"]=review.stall_blockers if review.has("stall_blockers") else ParkingReview.source_solids(instance,draft_doc.get("props",[]),indexed)
	if initialized:
		preview_scenery.invalidate_editor_bounds();preview_scenery.queue_redraw()
		for art in preview_order_batches:art.invalidate_editor_bounds();art.queue_redraw()


func _refresh_drag_canvases() -> void:
	if is_instance_valid(scenery_cache) and is_instance_valid(preview_scenery) and preview_scenery.suppressed_preview_id!=str(drag_preview.get("id","") if drag_preview.get("kind","")=="prop" else ""):scenery_cache.invalidate()
	if not is_instance_valid(drag_scenery):
		drag_scenery=Node2D.new();drag_scenery.set_script(preload("res://scripts/world/coast_scenery.gd"))
		drag_scenery.ignore_editor_mask=true;drag_scenery.z_index=7;add_child(drag_scenery)
		drag_outline=Node2D.new();add_child(drag_outline);drag_outline.draw.connect(_draw_drag_outline)
	var id:=str(drag_preview.get("id","")) if drag_preview.get("kind","")=="prop" else ""
	preview_scenery.suppressed_preview_id=id
	preview_scenery.queue_redraw()
	for art in preview_order_batches:
		art.suppressed_preview_id=id
		art.queue_redraw()
	var moving: Array[Dictionary]=[]
	if preview_indices.has(id):
		var instance:Dictionary=preview_scenery.prop_list[int(preview_indices[id])].duplicate(true)
		var at:Vector2=Vector2(drag_preview.get("to",Vector2(instance.p[0],instance.p[1])*PPM))/PPM
		instance.p=[at.x,at.y]
		if drag_preview.has("rotation"):instance.angle=deg_to_rad(float(drag_preview.rotation))
		moving.append(instance)
	drag_scenery.prop_list=moving
	if not moving.is_empty():
		drag_scenery.z_as_relative=false
		var instance: Dictionary=moving[0]
		drag_scenery.z_index=Guardrails.artwork_z(instance) if str(instance.kind)=="guardrail" else Roads.surface_draw_z(int(instance.get("editor_draw_order",0)),1 if str(instance.kind) in ["lot","forecourt"] else 6)
		if not runtime_playtest:drag_scenery.z_index=EDITOR_DRAG_Z
	drag_scenery.visible=bool(layer_flags.get("scenery",true)) and not drag_scenery.prop_list.is_empty()
	drag_scenery.queue_redraw();drag_outline.queue_redraw()

func _draw_drag_outline() -> void:
	if drag_preview.get("kind","")!="prop" or not layer_flags.get("scenery",true):return
	var id:=str(drag_preview.id)
	if not preview_indices.has(id):return
	var instance: Dictionary=drag_scenery.prop_list[0] if not drag_scenery.prop_list.is_empty() else preview_scenery.prop_list[int(preview_indices[id])]
	var half:=Vector2(instance.size[0],instance.size[1])*PPM*.5
	var line:=PackedVector2Array([Vector2(-half.x,-half.y),Vector2(half.x,-half.y),half,Vector2(-half.x,half.y),Vector2(-half.x,-half.y)])
	drag_outline.draw_set_transform(Vector2(drag_preview.to),float(instance.angle))
	drag_outline.draw_polyline(line,Color("#ff6868") if bool(drag_preview.get("invalid",false)) else Color("#8effbf"),2/maxf(.003,zoom_level),true)
	drag_outline.draw_set_transform(Vector2.ZERO)

func update_prop_drag(preview: Dictionary) -> void:
	drag_preview=preview
	var id:=str(preview.get("id",""))
	if not preview_indices.has(id):_refresh_preview_scenery()
	if not is_instance_valid(drag_scenery) or preview_scenery.suppressed_preview_id!=id:_refresh_drag_canvases()
	if is_instance_valid(drag_scenery) and not drag_scenery.prop_list.is_empty():
		var at:Vector2=preview.to/PPM
		var instance:Dictionary=drag_scenery.prop_list[0]
		instance.p=[at.x,at.y]
		if preview.has("rotation"):instance.angle=deg_to_rad(float(preview.rotation))
		drag_redraw_count+=1;drag_scenery.queue_redraw();drag_outline.queue_redraw()
	if show_hitboxes:queue_redraw()
	_sync_collision_drag(preview)
	# The static road, lane and junction canvas stays cached during a house drag.

## Draw true metre-space boundaries, not the zoom-scaled picking icon.
func _interaction_circle(at: Vector2, radius_m: float, label: String, enabled: bool=true) -> void:
	var radius:=radius_m*PPM
	var tint:=Color("#78e2d5") if enabled else Color("#a4a8aa")
	var u:=1.0/maxf(.003,zoom_level)
	draw_circle(at,radius,Color(tint,.10))
	draw_arc(at,radius,0,TAU,80,Color(.04,.12,.14,.70),3.8*u,true)
	draw_arc(at,radius,0,TAU,80,tint,1.6*u,true)
	if label.is_empty():return
	draw_set_transform(at+Vector2(0,-radius-6*u),0,Vector2.ONE*u)
	draw_string(ThemeDB.fallback_font,Vector2(6,-2),label+" · "+str(snappedf(radius_m,.01))+" m",HORIZONTAL_ALIGNMENT_LEFT,-1,12,tint)
	draw_set_transform(Vector2.ZERO)


static func anchor_style(road_id: String, selected_id: String, index: int, selected_index: int) -> String:
	if road_id!=selected_id:return "neutral"
	return "active" if index==selected_index else "selected"


# Map fit is around 1.7% on Haven Reach. Keep world-scale views free
# of fixed-pixel labels; reveal concise names only at neighborhood scale.
const RACE_NAME_ZOOM:=0.065
const RACE_DETAIL_ZOOM:=0.12
const RACE_LABEL_FONT:=10

static func race_gate_label(race: Dictionary,index: int,focused: bool,zoom: float) -> String:
	if zoom<RACE_NAME_ZOOM:return ""
	if index==0:return "GRID" if race.has("signup") and focused else "" if race.has("signup") else str(race.get("name",""))
	if not focused or zoom<RACE_DETAIL_ZOOM:return ""
	if str(race.get("mode",""))!="circuit" and index==race.get("points",[]).size()-1:return "FIN"
	return str(index)


const GateShape=preload("res://scripts/world/race_gate_shape.gd")

func _draw_races() -> void:
	for race in draft_doc.get("races",[]):
		var line:=PackedVector2Array()
		for p in race.points:line.append(Vector2(p.x,p.y)*PPM)
		if line.size()<2:continue
		var focused: bool=str(race.id)==selected_source_id
		var route:=line.duplicate()
		if race.mode=="circuit":route.append(line[0])
		draw_polyline(route,Color(.2,.85,.9,.8 if focused else .28),2/maxf(.003,zoom_level),true)
		if race.has("signup"):
			var point:Dictionary=race.signup.duplicate(true)
			var pos:=Vector2(point.x,point.y)*PPM
			if str(drag_preview.get("kind",""))=="race_signup" and str(drag_preview.get("id",""))==str(race.id):
				pos=Vector2(drag_preview.get("to",pos));point.x=pos.x/PPM;point.y=pos.y/PPM
			var level:=int(layer_flags.get("road_isolation_layer",99))
			if (level==99 or level==int(point.get("road_layer",0))) and (focused or _visible_point(pos)):
				if focused:
					if point.has("shape"):GateShape.draw_gate(self,point,PPM,Color("#ffbf63"),2/maxf(.003,zoom_level))
					else:_interaction_circle(pos,float(point.get("radius",8)),"SIGNUP")
					draw_dashed_line(pos,line[0],Color("#ffbf63"),1.5/maxf(.003,zoom_level),7/maxf(.003,zoom_level))
				draw_set_transform(pos,0,Vector2.ONE/maxf(.003,zoom_level))
				draw_circle(Vector2.ZERO,8,Color("#41321a"));draw_arc(Vector2.ZERO,7,0,TAU,24,Color("#ffbf63"),2,true)
				if zoom_level>=RACE_NAME_ZOOM:draw_string(ThemeDB.fallback_font,Vector2(10,-4),str(race.name),HORIZONTAL_ALIGNMENT_LEFT,-1,RACE_LABEL_FONT,Color("#ffdfaf"))
				draw_set_transform(Vector2.ZERO)
		for i in line.size():
			var level:=int(layer_flags.get("road_isolation_layer",99))
			if level!=99 and int(race.points[i].get("road_layer",0))!=level:continue
			if not focused and not _visible_point(line[i]):continue
			if focused and not runtime_playtest and (selected_anchor_index<0 or selected_anchor_index==i) and not (gate_shape_edit_id==str(race.id) and gate_shape_edit_index==i):
				var caption:=("START" if i==0 else "GATE") if zoom_level>=RACE_DETAIL_ZOOM and selected_anchor_index==i else ""
				if race.points[i].has("shape"):GateShape.draw_gate(self,race.points[i],PPM,Color("#4ee8dc"),2/maxf(.003,zoom_level))
				else:_interaction_circle(line[i],float(race.get("start_radius",8)) if i==0 else float(race.get("checkpoint_radius",16)),caption)
				if i==0 and not race.points[i].has("shape") and str(race.mode)=="circuit" and float(race.get("start_radius",8))!=float(race.get("checkpoint_radius",16)):
					_interaction_circle(line[i],float(race.get("checkpoint_radius",16)),"FINISH" if not caption.is_empty() else "")
			draw_set_transform(line[i],0,Vector2.ONE/maxf(.003,zoom_level))
			draw_circle(Vector2.ZERO,7,Color("#163537"));draw_arc(Vector2.ZERO,6,0,TAU,24,Color("#4ee8dc"),2,true)
			var label:=race_gate_label(race,i,focused,zoom_level)
			if not label.is_empty():draw_string(ThemeDB.fallback_font,Vector2(9,-4),label,HORIZONTAL_ALIGNMENT_LEFT,-1,RACE_LABEL_FONT,Color("#defdf5"))
			draw_set_transform(Vector2.ZERO)
		# Race grids are not generic gameplay markers; they belong to the
		# currently selected race and are never rendered as stale asset boxes.
		if focused and not runtime_playtest:
			var slot_list: Array=[]
			var player_slot: Dictionary=race.get("player_start",{})
			if player_slot.is_empty():player_slot=preload("res://scripts/world/race_start_grid.gd").default_player(race.points)
			slot_list.append(player_slot)
			slot_list.append_array(race.get("enemy_starts",[]))
			for i in slot_list.size():
				var slot: Dictionary=slot_list[i]
				var point_m:=Vector2(float(slot.x),float(slot.y))
				var world_px:=point_m*PPM
				if str(drag_preview.get("kind",""))=="race_grid" and str(drag_preview.get("id",""))==str(race.id) and int(drag_preview.get("index",-99))==i-1:
					world_px=Vector2(drag_preview.get("to",world_px))
				var forward:=Vector2.UP.rotated(deg_to_rad(float(slot.get("rotation",0))))
				var tint:=Color("#7ff0ff") if i==0 else Color("#ffbf63")
				var radius:=8.0/maxf(.003,zoom_level)
				draw_circle(world_px,radius*.95,Color("#162735"))
				draw_arc(world_px,radius,0,TAU,32,tint,2.5/maxf(.003,zoom_level),true)
				draw_line(world_px,world_px+forward*radius*1.9,tint,2.5/maxf(.003,zoom_level),true)
				draw_set_transform(world_px,0,Vector2.ONE/maxf(.003,zoom_level))
				if zoom_level>=RACE_DETAIL_ZOOM:draw_string(ThemeDB.fallback_font,Vector2(13,5),"PLAYER" if i==0 else "AI %d"%i,HORIZONTAL_ALIGNMENT_LEFT,-1,RACE_LABEL_FONT,tint)
				draw_set_transform(Vector2.ZERO)


func _prop_size(prop: Dictionary) -> Vector2:
	return EditSession.prop_base_size_m(prop) * PPM * float(prop.get("scale",1.0)) * Vector2(float(prop.get("scaleX",1)),float(prop.get("scaleY",1)))


func _prop_texture(prop: Dictionary) -> Texture2D:
	if prop.has("assetPath"):
		return Art.project_sprite(str(prop.assetPath),prop.get("assetRegion",[]))
	if prop.get("sourceAppearance") is Dictionary and str(prop.get("assetId",""))=="":
		var appearance: Dictionary=prop.sourceAppearance
		if appearance.has("asset_path"):return Art.project_sprite(str(appearance.asset_path),appearance.get("asset_region",[]))
		return Art.sprite_for_prop(appearance)
	var kind := str(prop.get("assetId","")).trim_prefix("game-")
	if kind in ["","none"]:
		kind=str(prop.get("type",""))
	if kind=="oak":
		kind="tree"
	return Art.sprite(kind,0)


func _rebuild_preview_collisions() -> void:
	if not is_instance_valid(preview_body):
		preview_body = StaticBody2D.new()
		preview_body.name = "UnsavedAssetCollisionPreview"
		preview_body.process_mode = Node.PROCESS_MODE_ALWAYS
		preview_body.collision_mask = 2
		add_child(preview_body)
	preview_body.collision_layer = 1 if preview_collisions_enabled else 0
	var context:Array=[world.get_instance_id() if is_instance_valid(world) else 0,_baseline_stamp]
	if context!=_collision_context:
		_collision_context=context
		for id in _collision_shapes.keys():_remove_collision_shapes(str(id))
		_collision_records.clear()
	var next_records:Dictionary={}
	for prop in draft_doc.get("props",[]):
		if bool(prop.get("hidden",false)) or not _prop_modified(prop):continue
		var id:=str(prop.id)
		var prior:Dictionary=_collision_records.get(id,{})
		if prior==prop and _collision_shapes.has(id):
			next_records[id]=prior;continue
		_remove_collision_shapes(id)
		var owner:=_preview_collision_owner(prop)
		var first:=owner.get_child_count()
		_build_preview_prop_collision(prop,owner)
		var shapes:Array[CollisionShape2D]=[]
		var center:=Vector2(float(prop.x),float(prop.y))*PPM
		var angle:=deg_to_rad(float(prop.get("rotation",0.0)))
		for index in range(first,owner.get_child_count()):
			var shape:CollisionShape2D=owner.get_child(index)
			shape.set_meta("draft_local_offset",(shape.position-center).rotated(-angle))
			shape.set_meta("draft_local_angle",shape.rotation-angle)
			shapes.append(shape)
			collision_shapes_rebuilt+=1
		_collision_shapes[id]=shapes
		next_records[id]=prop.duplicate(true)
	for id in _collision_shapes.keys():
		if not next_records.has(id):_remove_collision_shapes(str(id))
	_collision_records=next_records

func _remove_collision_shapes(id:String)->void:
	for shape in _collision_shapes.get(id,[]):
		if is_instance_valid(shape):
			shape.get_parent().remove_child(shape);shape.queue_free()
	_collision_shapes.erase(id)

func _apply_collision_pose(id:String,point:Vector2,angle:float)->void:
	for shape in _collision_shapes.get(id,[]):
		if not is_instance_valid(shape):continue
		shape.position=point+Vector2(shape.get_meta("draft_local_offset",Vector2.ZERO)).rotated(angle)
		shape.rotation=angle+float(shape.get_meta("draft_local_angle",0.0))

func _sync_collision_drag(preview:Dictionary)->void:
	var id:=str(preview.get("id","")) if str(preview.get("kind",""))=="prop" else ""
	if _moving_collision_id!=id and _collision_records.has(_moving_collision_id):
		var prior:Dictionary=_collision_records[_moving_collision_id]
		_apply_collision_pose(_moving_collision_id,Vector2(float(prior.x),float(prior.y))*PPM,deg_to_rad(float(prior.get("rotation",0.0))))
	_moving_collision_id=id
	if id.is_empty() or not _collision_records.has(id):return
	var prop:Dictionary=_collision_records[id]
	var angle:=deg_to_rad(float(preview.get("rotation",prop.get("rotation",0.0))))
	_apply_collision_pose(id,Vector2(preview.get("to",Vector2(float(prop.x),float(prop.y))*PPM)),angle)

func _preview_collision_owner(prop:Dictionary)->StaticBody2D:
	var meta:Dictionary={"guardrail_layers":prop.get("guardrailLayers",[0])}
	var layer:=int(prop.get("roadLayer",0))
	var bits:=Guardrails.collision_mask_for(meta) if str(prop.type)=="guardrail" else preload("res://scripts/world/road_elevation.gd").collision_bits(1,layer*6.0)
	if bits==1:return preview_body
	if not graded_preview_bodies.has(bits):
		var raised:=StaticBody2D.new()
		raised.name="UnsavedGuardrailLayers_%d"%bits
		raised.process_mode=Node.PROCESS_MODE_ALWAYS
		raised.collision_layer=bits if preview_collisions_enabled else 0
		raised.collision_mask=Guardrails.collision_mask_for(meta,2) if str(prop.type)=="guardrail" else preload("res://scripts/world/road_elevation.gd").collision_bits(2,layer*6.0)
		raised.set_meta("active_bits",bits)
		add_child(raised)
		graded_preview_bodies[bits]=raised
	return graded_preview_bodies[bits]

func _build_preview_prop_collision(prop:Dictionary,owner:StaticBody2D)->void:
	var kind := str(prop.get("type",""))
	if not bool(prop.get("collisionEnabled",true)):
		return
	if kind=="guardrail":
		var path:=PackedVector2Array()
		for point_m in Sidewalks.world_points(prop):path.append(point_m)
		var width:=float(prop.get("guardrailWidth",.65))*float(prop.get("scale",1))
		width*=maxf(float(prop.get("scaleX",1)),float(prop.get("scaleY",1)))
		Guardrails.collision_shapes(owner,path,width,Vector2.ZERO,Rect2(),str(prop.id))
		return
	var is_decoration := kind in ["oak","pine","palm","bush","streetlight",
		"sign","parking","dock","planter","garden","field","forecourt",
		"drag_prep","drag_tree","drag_lane_mark","drag_scoreboard",
		"start_line","finish_line","sidewalk","stunt_ramp"]
	var trunk_radius := 0.0
	# A procedural tree has a small solid trunk. Ordinary placed editor
	# foliage is non-solid; match the source builder rather than placing
	# a canopy-sized collider on every tree.
	if prop.has("replaces") and is_instance_valid(world):
		var prior: Dictionary = prop.replaces
		for original in world.data.get("props",[]):
			var original_pos: Array = original.get("p",[])
			var source_pos: Array = prior.get("p",[])
			if original_pos.size()==2 and source_pos.size()==2 and \
					str(original.get("kind","")) == str(prior.get("kind","")) and \
					int(original.get("seed",-1)) == int(prior.get("seed",-2)) and \
					Vector2(float(original_pos[0]),float(original_pos[1])).distance_to(
						Vector2(float(source_pos[0]),float(source_pos[1]))) < 0.025:
				is_decoration = not bool(original.get("solid",false))
				if kind in ["oak","pine","palm"]:
					trunk_radius = float(original.get("radius",0.65))*PPM
				break
	if prop.has("assetPath"):
		is_decoration=str(prop.get("type",""))!="decorative_vehicle" and str(prop.get("assetCollision","solid"))=="none"
	if str(prop.get("assetPath","")).get_file().to_lower()=="gridlines.png":is_decoration=true
	if is_decoration and not bool(prop.get("collisionEnabled",false)):
		return
	var collider := CollisionShape2D.new()
	var size := _prop_size(prop)
	var offset := Vector2.ZERO
	if BuildingSelection.uses_collision_fit(kind,str(prop.get("assetPath",""))):
		var footprint := BuildingSelection.collision_rect(_prop_texture(prop),size,kind,str(prop.get("assetPath","")))
		size=footprint.size
		offset=footprint.get_center()
	if trunk_radius > 0:
		var circle := CircleShape2D.new()
		circle.radius = trunk_radius
		collider.shape = circle
	else:
		var rect := RectangleShape2D.new()
		rect.size = size
		collider.shape = rect
	collider.position = Vector2(float(prop.x),float(prop.y))*PPM+offset.rotated(deg_to_rad(float(prop.get("rotation",0.0))))
	collider.rotation = deg_to_rad(float(prop.get("rotation",0.0)))
	collider.set_meta("draft_prop_id",str(prop.id))
	preview_body.add_child(collider)


## Preview artwork and collision are independent of editor selection. Show
## selection chrome for exactly one authored scenery asset, including one that
## is already saved and unchanged. The drag canvas draws its own single outline.
func _show_prop_outline(prop: Dictionary) -> bool:
	if runtime_playtest or not bool(layer_flags.get("scenery",true)):
		return false
	if bool(prop.get("hidden",false)) or (selected_source_id.is_empty() and group_selected_ids.is_empty()):
		return false
	if str(prop.get("id",""))!=selected_source_id and not group_selected_lookup.has(str(prop.get("id",""))):
		return false
	return not (str(drag_preview.get("kind",""))=="prop" and
		str(drag_preview.get("id",""))==selected_source_id)


func _draft_anchors(road: Dictionary) -> PackedVector2Array:
	var line := PackedVector2Array()
	for i in road.points.size():
		var point: Dictionary = road.points[i]
		var p := Vector2(float(point.x),float(point.y)) * PPM
		if str(road.id)==str(drag_preview.get("id","")) and \
				int(drag_preview.get("index",-1))==i:
			p = drag_preview.get("to",p)
		elif str(road.id)==str(drag_preview.get("id","")) and drag_preview.get("kind","")=="road_move":
			p+=Vector2(drag_preview.to)-Vector2(drag_preview.from)
		line.append(p)
	return line

func _draft_line(road: Dictionary,use_baked: bool=false) -> PackedVector2Array:
	if use_baked:
		var index:=int(str(road.id).trim_prefix("road-"))
		if index<world.data.roads.size():
			var path:=PackedVector2Array()
			for piece in world.data.roads:
				if int(piece.get("editor_grade_source_id",piece.id))!=index:continue
				for p in piece.points:
					var at:=Vector2(p[0],p[1])*PPM
					if path.is_empty() or path[-1].distance_to(at)>.001:path.append(at)
			return path
	var copy:=road.duplicate(true)
	copy.points=[]
	for point in _draft_anchors(road):copy.points.append({"x":point.x/PPM,"y":point.y/PPM})
	var line:=EditSession.road_path(copy)
	for i in line.size():line[i]*=PPM
	return line

# Source documents sometimes retain an explicit all-zero elevation profile.
# Treat it exactly like an ordinary flat road; ramps/decks remain excluded.
static func draft_sidewalk_width(road: Dictionary) -> float:
	var kind := str(road.get("roadClass",road.get("kind","city")))
	if AutoWalkways.is_loose(road) or kind not in ["city","local","arterial"] or str(road.get("surface","asphalt")).to_lower()=="track":return 0.0
	var profile: Dictionary = road.get("elevation",{})
	if int(profile.get("start_layer",0))!=0 or int(profile.get("end_layer",0))!=0:return 0.0
	for layer in profile.get("point_layers",[]):
		if int(layer)!=0:return 0.0
	return AutoWalkways.width_px(road)


func _draw_preview_sidewalks(line: PackedVector2Array, road_width: float, width: float, canvas: Node2D = null, clip_view:Rect2=Rect2()) -> void:
	if canvas==null:canvas=self
	if width<=0.0 or line.size()<2:return
	for side in [-1.0,1.0]:
		# Compute the true offset curve before clipping it. Slab seams use the
		# cumulative station on that very curve, not the centerline distance.
		# Consequently neither miters nor seam phase jump when panning.
		var walk := AutoWalkways.urban_sidewalk_center(line,road_width,float(side),width)
		var outside := AutoWalkways.urban_sidewalk_outer(line,road_width,float(side),width)
		var runs:=viewport_runs(walk,0.0,clip_view)
		for run in runs:
			canvas.draw_polyline(run.path,AutoWalkways.SIDEWALK_EDGE,width+8.0,true)
			canvas.draw_polyline(run.path,AutoWalkways.SIDEWALK_BASE,width+2.0,true)
		for run in viewport_runs(outside,0.0,clip_view):canvas.draw_polyline(run.path,Color("aaa99e"),3.0,true)
		# At distant zoom the slab seams are subpixel; keep the sidewalk
		# itself visible and add the actual slab spacing when zoomed in.
		if zoom_level<.12 or width<8.0:continue
		var spacing := clampf(width,PPM*1.2,PPM*2.4)
		var seams := PackedVector2Array()
		for run in runs:
			var path:PackedVector2Array=run.path
			var passed:float=run.phase
			for i in range(1,path.size()):
				var length := path[i-1].distance_to(path[i])
				if length<.001:continue
				var tangent := (path[i]-path[i-1])/length
				var normal := tangent.orthogonal()
				for station in Roads.wear_stations(passed,length,spacing):
					var p := path[i-1]+tangent*(station-passed)
					var seam_view:=_draft_junction_paint_view if preview_junction_canvases.has(canvas) else _draft_road_paint_view
					if canvas==self:
						if not _visible_point(p):continue
					elif not seam_view.grow(PPM*5.0+width).has_point(p):continue
					seams.append(p-normal*(width*.5-3.0))
					seams.append(p+normal*(width*.5-3.0))
				passed+=length
		if not seams.is_empty():canvas.draw_multiline(seams,AutoWalkways.SIDEWALK_SEAM,2.4,true)


# Keep rail corridors open through curbs in the live draft.
static func railway_gaps(path: PackedVector2Array, rails: Array, sidewalk: float) -> Array:
	var gaps: Array=[]
	var station := 0.0
	for i in range(1,path.size()):
		var a := path[i-1]
		var b := path[i]
		var length := a.distance_to(b)
		if length<.001:continue
		var tangent := (b-a)/length
		var bounds := Rect2(a.min(b), (a-b).abs()).grow(1.0)
		for rail in rails:
			if not bounds.intersects(rail.bounds):continue
			var line: PackedVector2Array=rail.line
			for k in range(1,line.size()):
				var hit: Variant=Geometry2D.segment_intersects_segment(a,b,line[k-1],line[k])
				if hit==null:continue
				var direction := (line[k]-line[k-1]).normalized()
				var sine := maxf(.2,absf(tangent.cross(direction)))
				var center := station+a.distance_to(Vector2(hit))
				var half := (float(rail.width)*.5+sidewalk+PPM)/sine
				gaps.append([maxf(0.0,center-half)/PPM,(center+half)/PPM])
		station+=length
	gaps.sort_custom(func(a: Array,b: Array)->bool:return float(a[0])<float(b[0]))
	return gaps


var _prepared_road_key:Array=[]
var _prepared_road_records:Array[Dictionary]=[]
var _prepared_junctions_by_road:Dictionary={}
var _prepared_source_roads:Dictionary={}
var _prepared_source_lines:Dictionary={}
var _prepared_visual_orders:Dictionary={}
var road_plan_rebuild_count:=0

func _prepared_line(road:Dictionary,baked:bool=false)->PackedVector2Array:
	var id:=str(road.id)+("|baked" if baked else "|source")
	if not _prepared_source_lines.has(id):_prepared_source_lines[id]=_draft_line(road,baked)
	return _prepared_source_lines[id]

func _prepare_road_records(key:Array) -> void:
	if _prepared_road_key==key:return
	_prepared_road_key=key
	_prepared_road_records.clear();_prepared_junctions_by_road.clear();_prepared_source_roads.clear();_prepared_source_lines.clear()
	road_plan_rebuild_count+=1
	for road in draft_doc.get("roads",[]):_prepared_source_roads[int(str(road.id).trim_prefix("road-"))]=road
	_prepared_visual_orders=Roads.visual_road_orders(visual_junctions(),_prepared_source_roads)
	for junction in visual_junctions():
		if bool(junction.get("alley_access",false)):continue
		for arm in junction.approaches:
			var id:=int(arm.road)
			if not _prepared_junctions_by_road.has(id):_prepared_junctions_by_road[id]=[]
			_prepared_junctions_by_road[id].append({"junction":junction,"arm":arm})
	var ordered_roads: Array=draft_doc.get("roads",[]).duplicate()
	var road_indices: Array=range(ordered_roads.size())
	road_indices.sort_custom(func(a: int,b: int)->bool:
		var first:=int(_prepared_visual_orders.get(int(str(ordered_roads[a].id).trim_prefix("road-")),Roads.road_order(ordered_roads[a])))
		var second:=int(_prepared_visual_orders.get(int(str(ordered_roads[b].id).trim_prefix("road-")),Roads.road_order(ordered_roads[b])))
		if first!=second:return first<second
		var a_alley:=str(ordered_roads[a].get("roadClass",""))=="alley"
		var b_alley:=str(ordered_roads[b].get("roadClass",""))=="alley"
		if a_alley!=b_alley:return a_alley
		return a<b)
	# Each explicit draw-order layer is staged: all sidewalks/foundations,
	# then pavement, then lane paint. Neighboring sidewalks cannot paint
	# across a road in the same layer at an intersection.
	var rail_paths: Array=[]
	for rail in ordered_roads:
		if str(rail.get("roadClass",""))!="railway":continue
		var line := _prepared_line(rail,false)
		if line.size()<2:continue
		var bounds := Rect2(line[0],Vector2.ZERO)
		for p in line:bounds=bounds.expand(p)
		# Only open, level sections interrupt road sidewalks at crossings.
		var config: Dictionary=rail.get("railTunnel",{})
		var total:=_rail_length(line)
		var gaps: Array=[]
		if bool(config.get("start",false)):gaps.append([0.0,72.0])
		if bool(config.get("end",false)):gaps.append([total-72.0,total])
		for record in rail.get("railTunnels",[]):
			var a:=float(record.a)*total;var b:=float(record.b)*total
			var low:=minf(a,b);var high:=maxf(a,b)
			if record.mode=="through":low-=60.0;high+=60.0
			gaps.append([low,high])
		gaps.sort_custom(func(a: Array,b: Array)->bool:return float(a[0])<float(b[0]))
		for section in RailClip.parts(line,0.0,gaps):
			rail_paths.append({"line":section.path,"width":float(rail.get("width",6))*road_width_scale*PPM,"bounds":bounds.grow(1.0)})
	for road_index in road_indices:
		var road: Dictionary=ordered_roads[road_index]
		if not layer_flags.get("roads",true):continue
		if not EditSession.road_touches_layer(road,int(layer_flags.get("road_isolation_layer",99))):continue
		var id := str(road.id)
		var original: Dictionary = _original_roads.get(id,{})
		var geometry_changed: bool=original.is_empty() or road!=original or str(drag_preview.get("id",""))==id
		var changed: bool=geometry_changed or bridge_redraw_roads.has(int(id.trim_prefix("road-"))) or Roads.editor_hidden.has(int(id.trim_prefix("road-")))
		var focused: bool = selected_source_id == id or group_selected_lookup.has(id)
		if not changed and not focused:continue
		var line := _prepared_line(road,not geometry_changed)
		if line.size()<2:continue
		var road_width := float(road.get("width",10))*road_width_scale*PPM
		var gaps: Array=[]
		if changed and str(road.get("roadClass",""))!="railway" and EditSession.road_touches_layer(road,0) and not road.has("elevation") and not rail_paths.is_empty():
			gaps=railway_gaps(line,rail_paths,draft_sidewalk_width(road))
		var bend_gaps: Array=[]
		var connected_gaps:Array=[]
		if has_visual_topology():
			var numeric_id := int(id.trim_prefix("road-"))
			var total := 0.0
			for i in range(1,line.size()):total+=line[i-1].distance_to(line[i])/PPM
			for pair in _prepared_junctions_by_road.get(numeric_id,[]):
				var junction:Dictionary=pair.junction
				var arm:Dictionary=pair.arm
				var station:=float(arm.station)
				var origin:=float(arm.get("origin_station",-1.0))
				if origin<0.0:
					var center:=Vector2(junction.p[0],junction.p[1])*PPM
					var along:=0.0
					var nearest:=INF
					origin=0.0
					for i in range(1,line.size()):
						var q:=Geometry2D.get_closest_point_to_segment(center,line[i-1],line[i])
						var d:=q.distance_squared_to(center)
						if d<nearest:
							nearest=d
							origin=along+line[i-1].distance_to(q)/PPM
						along+=line[i-1].distance_to(line[i])/PPM
				gaps.append([maxf(0.0,minf(origin,station)-.5),minf(total,maxf(origin,station)+.5)])
				for span in junction.get("surface_intervals",[]):
					if int(span.road)==numeric_id:connected_gaps.append([span.from,span.to])
				if bool(junction.get("continuous_bend",false)) or bool(junction.get("road_end_join",false)):
					bend_gaps.append([0.0,station] if int(arm.side)>0 else [station,total])
		bend_gaps.sort_custom(func(a: Array,b: Array)->bool:return float(a[0])<float(b[0]))
		gaps.append_array(bend_gaps)
		gaps.sort_custom(func(a: Array,b: Array)->bool:return float(a[0])<float(b[0]))
		var record := {"road":road,"id":id,"line":line,"width":road_width,"focused":focused,"rail_gaps":gaps,"bend_gaps":bend_gaps}
		var bounds:=Rect2(line[0],Vector2.ZERO)
		for point in line:bounds=bounds.expand(point)
		record["bounds"]=bounds.grow(road_width*.5+PPM*30.0)
		record["changed"]=changed
		if changed:
			var railway_parts:Array[Dictionary]=[]
			if str(road.get("roadClass",""))=="railway":railway_parts.assign(_visible_rail_parts(road,line))
			var walk_parts:=RailClip.parts(line,0.0,gaps)
			connected_gaps.append_array(bend_gaps)
			connected_gaps.sort_custom(func(a:Array,b:Array)->bool:return float(a[0])<float(b[0]))
			record.merge({"pavement_parts":RailClip.parts(line,0.0,connected_gaps),"bend_parts":RailClip.parts(line,0.0,bend_gaps),"mark_parts":walk_parts,"walk_parts":walk_parts,"railway_parts":railway_parts})
			record["order"]=int(_prepared_visual_orders.get(int(id.trim_prefix("road-")),Roads.road_order(road)))
		_prepared_road_records.append(record)

func _rebuild_draft_road_paint(view:Rect2) -> void:
	draft_road_rebuild_count+=1
	# Selection only affects highlighted records; topology and path station
	# tables remain stable while the camera crosses the map.
	var key:Array=[_road_geometry_key(),selected_source_id,hash(group_selected_ids)]
	_prepare_road_records(key)
	var groups:Dictionary={}
	var overlays:Array[Dictionary]=[]
	var whole:bool=_draft_road_paint_key.size()>3 and bool(_draft_road_paint_key[3])
	for prepared in _prepared_road_records:
		var bounds:Rect2=prepared.bounds
		if not bool(prepared.focused) and not view.intersects(bounds,true):continue
		var record:Dictionary=prepared.duplicate(false)
		if bool(record.changed):
			if not whole:
				var clip_view:=view.grow(float(record.width)*.5+draft_sidewalk_width(record.road)+PPM*10.0)
				for field in ["pavement_parts","bend_parts","mark_parts","railway_parts"]:
					var parts:Array[Dictionary]=[]
					for part in prepared[field]:parts.append_array(viewport_runs(part.path,float(part.phase),clip_view))
					record[field]=parts
				record.walk_clip=clip_view
			var order:int=record.order
			if not groups.has(order):groups[order]=[]
			groups[order].append(record)
		overlays.append(record)
	for order in groups:
		var alley_rows:Array=groups[order].filter(func(row):return str(row.road.get("roadClass",""))=="alley")
		var main_rows:Array=groups[order].filter(func(row):return str(row.road.get("roadClass",""))!="alley")
		groups[order]=alley_rows+main_rows
	preview_road_groups=groups
	_draft_road_overlays=overlays
	for order in preview_road_canvases:
		preview_road_canvases[order].queue_redraw()

func _road_geometry_key()->Array:
	# Exact content/context stamps are already updated by set_draft and the
	# asynchronous lane/topology callback. Camera-independent junction
	# artwork doesn't need reissuing on a pointer move.
	return [_visual_context_stamp,_baseline_stamp,_visual_road_stamp,preview_network_stamp,
		has_visual_topology(),network_is_draft,road_width_scale,bool(layer_flags.get("roads",true)),
		int(layer_flags.get("road_isolation_layer",99)),hash(Roads.editor_hidden),hash(bridge_overrides),hash(bridge_redraw_roads),
		hash(drag_preview) if str(drag_preview.get("kind","")) in ["road","road_move"] else 0]

func _camera_paint_rect()->Rect2:
	return Rect2(camera_center-viewport_extents,viewport_extents*2.0)

func _prepare_static_road_paint()->void:
	var geometry_key:=_road_geometry_key()
	var visible:=_camera_paint_rect()
	var extent:Dictionary=draft_doc.get("world",{})
	var world_rect:=Rect2(Vector2.ZERO,Vector2(float(extent.get("width",0)),float(extent.get("height",0)))*PPM)
	# At full fit, source roads are in the authored extent; retain their
	# complete exact draw list even if the user pans past the map boundary.
	var whole:bool=zoom_level<.10 and world_rect.has_area() and visible.size.x>=world_rect.size.x and visible.size.y>=world_rect.size.y
	var padded:=world_rect.grow(PPM*100.0) if whole else visible.grow(160.0/maxf(.003,zoom_level))
	var junction_key:Array=[geometry_key,zoom_level>=.12,whole]
	# Continuous bend sidewalks only paint their fine slab seams at detail
	# zoom. Their seam coverage uses the same padded rect as road art.
	if _draft_junction_paint_key!=junction_key or (not whole and _cull_region_stale(_draft_junction_paint_view,visible,padded)):
		_draft_junction_paint_key=junction_key
		_draft_junction_paint_view=padded
		draft_junction_redraw_count+=1
		for canvas in preview_junction_canvases:canvas.queue_redraw()
	var alley_key:Array=[geometry_key,whole]
	if _draft_alley_paint_key!=alley_key or (not whole and _cull_region_stale(_draft_alley_paint_view,visible,padded)):
		_draft_alley_paint_key=alley_key
		_draft_alley_paint_view=padded
		draft_alley_redraw_count+=1
		for canvas in preview_alley_access.values():canvas.queue_redraw()
	var paint_key:Array=[geometry_key,zoom_level>=.10,zoom_level>=.12,whole,selected_source_id,hash(group_selected_ids)]
	if _draft_road_paint_key!=paint_key or (not whole and _cull_region_stale(_draft_road_paint_view,visible,padded)):
		_draft_road_paint_key=paint_key
		_draft_road_paint_view=padded
		_rebuild_draft_road_paint(padded)


func _draw_draft() -> void:
	if draft_doc.is_empty():return
	_prepare_static_road_paint()
	_fit_road_preview_update()
	var overlays:=_draft_road_overlays
	if runtime_playtest:return
	# Only selected source geometry gets a centerline highlight.
	for entry in overlays:
		if not bool(entry.focused):continue
		var road: Dictionary=entry.road
		if road.has("jump"):
			var preview := RoadJump.authoring_preview(road)
			if not preview.is_empty():
				var spec: Dictionary = road.jump.merged(preview,true)
				RoadJump.draw_footprint(self,spec,Vector2(preview.lip)*PPM,preview.direction,true)
		draw_polyline(entry.line,Color("#ffb653"),3.0,true)
	for road in draft_doc.get("roads",[]) if not selected_source_id.is_empty() else []:
		if str(road.id)!=selected_source_id:continue
		if not layer_flags.get("roads",true):continue
		if not EditSession.road_touches_layer(road,int(layer_flags.get("road_isolation_layer",99))):continue
		var handles:=_draft_anchors(road)
		for i in handles.size():
			var active:=anchor_style(str(road.id),selected_source_id,i,selected_anchor_index)=="active"
			draw_circle(handles[i],(7.0 if active else 5.0)/maxf(.003,zoom_level),
				Color("#ffe38a") if active else Color("#82939c"))
	# Anchor mode exposes ALL editable road control points with large,
	# zoom-aware handles; no prior road selection is necessary.
	if source_anchor_mode and zoom_level >= 0.035 and layer_flags.get("roads",true):
		for road in draft_doc.get("roads",[]):
			if not EditSession.road_touches_layer(road,int(layer_flags.get("road_isolation_layer",99))):continue
			if str(road.id)==selected_source_id:continue # Selected handles already drawn above.
			for point in road.get("points",[]):
				var at := Vector2(float(point.x),float(point.y))*PPM
				if not _visible_point(at):
					continue
				var radius := 14.0 / maxf(0.05,zoom_level)
				draw_circle(at,radius+3.0/maxf(0.05,zoom_level),Color("#273237"))
				draw_circle(at,radius,Color("#77858d"))
				draw_circle(at,radius*0.33,Color("#35434b"))
	for region in draft_doc.get("regions",[]):
		if custom_terrain and str(region.get("id",""))!=selected_source_id:continue
		if not layer_flags.get("terrain",true):continue
		var original_region: Dictionary = _original_regions.get(str(region.id),{})
		if not original_region.is_empty() and \
			region == original_region and str(region.id)!=str(drag_preview.get("id","")) and str(region.id)!=selected_source_id:
			continue
		var vertices := PackedVector2Array()
		for point in region.get("points",[]):
			var p:=Vector2(float(point.x),float(point.y))*PPM
			if str(region.id)==str(drag_preview.get("id","")) and drag_preview.get("kind","")!="region_point":p+=Vector2(drag_preview.to)-Vector2(drag_preview.from)
			vertices.append(p)
		if vertices.size() >= 3:
			var color := Color("#84a878")
			match str(region.get("biome","grass")):
				"water","ocean","lake":color=Color("#75afb5")
				"city":color=Color("#a7ada8")
				"beach":color=Color("#d7c89b")
				"forest":color=Color("#658768")
				"mountain","rock":color=Color("#8b9992")
			# Paved regions are opaque, textured ground artwork beneath roads.
			# Never draw the old translucent grass-colored selection fill.
			if not MountainGeometry.solid(region) and not custom_terrain and not GroundMaterial.is_paved_terrain(str(region.get("biome","grass"))):draw_colored_polygon(vertices,Color(color.r,color.g,color.b,0.68))
			vertices.append(vertices[0])
			var focused: bool=str(region.get("id",""))==selected_source_id
			draw_polyline(vertices,Color("#ffe3a3") if focused else Color("#ffb653"),
				(3.5 if focused else 2.0)/maxf(.003,zoom_level),true)
			if focused:
				for i in range(vertices.size()-1):
					draw_circle(vertices[i],(7.0 if i==selected_anchor_index else 5.0)/maxf(.003,zoom_level),Color("#ffe3a3") if i==selected_anchor_index else Color("#ffb653"))
	for marker in draft_doc.get("markers",[]):
		if not layer_flags.get("markers",true) or not LevelSelection.entity_matches_layer("markers",marker,int(layer_flags.get("road_selection_layer",99))):continue
		var unchanged: bool=marker==_original_markers.get(str(marker.id),{})
		if not unchanged or str(marker.id)==selected_source_id or _visible_point(Vector2(marker.x,marker.y)*PPM):
			var at := Vector2(float(marker.get("x",0)),float(marker.get("y",0)))*PPM
			if str(marker.id)==str(drag_preview.get("id","")) and drag_preview.get("kind","")=="marker":at+=Vector2(drag_preview.to)-Vector2(drag_preview.from)
			var focused: bool=str(marker.id)==selected_source_id or group_selected_lookup.has(str(marker.id))
			if focused:
				if group_selected_lookup.has(str(marker.id)):at+=group_drag_offset
				var label: String="ARRIVAL" if str(marker.type) in ["contract_dropoff","robbery_target"] else "INTERACT"
				var polygon:=MarkerRules.interaction_polygon(marker)
				var enabled: bool=bool(marker.get("properties",{}).get("enabled",true))
				if not polygon.is_empty():
					var custom: bool=str(marker.get("properties",{}).get("interaction_shape",""))=="custom"
					for i in polygon.size():
						polygon[i]=at+polygon[i]*PPM
					if custom and str(marker.id)==str(drag_preview.get("id","")) and drag_preview.get("kind","")=="marker_area_point":
						var index:=int(drag_preview.get("index",-1))
						if index>=0 and index<polygon.size():polygon[index]=Vector2(drag_preview.to)
					_interaction_polygon(polygon,label,enabled,custom and str(marker.id)==selected_source_id)
				else:
					for radius in MarkerRules.interaction_ranges(marker,draft_doc.get("markers",[])):
						_interaction_circle(at,radius,label,enabled)
			# Contacts display their real world-space person at detail zoom, not
			# an oversized world sprite. Keep the existing marker and selection
			# symbol at overview zoom; other objective markers are unchanged.
			var marker_color:=Color("#ffe38a") if focused else Color("#ffb653")
			if str(marker.type)=="contract_contact" and ContactVisual.PERSON_SIZE.x*zoom_level>=8.0:
				# Centered ring keeps the existing editor hit target aligned
				# with the person; don't move the icon to an unpickable spot.
				draw_arc(at,maxf(8.5,5.0/maxf(.003,zoom_level)),0.0,TAU,28,marker_color,1.3/maxf(.003,zoom_level),true)
				ContactVisual.draw_person(self,at)
			else:
				_draw_marker_symbol(at,5/maxf(.003,zoom_level),marker_color,str(marker.get("properties",{}).get("editor_shape","circle")))
	# Forecourt footprints use the same local road-facing frame as the real
	# pavement. They are preview-only: collision and driving stay baked.
	if layer_flags.get("scenery",true):
		for dealer in dealership_records:
			var id := str(dealer.get("id",""))
			var center := Vector2.ZERO
			var angle := 0.0
			var setback := 36.0
			var current: Dictionary = {}
			if is_instance_valid(world.dealerships):
				current=world.dealerships.get_site(id)
			if dealer.has("x") and dealer.has("y"):
				center=Vector2(float(dealer.x),float(dealer.y))
				var nearby: Dictionary=world.nearest_road_at(center*PPM,110.0)
				if not nearby.is_empty():
					var outward: Vector2=center-Vector2(nearby.closest_point_px)/PPM
					setback=outward.length()
					if setback>.01:angle=outward.angle()-PI*.5
			elif not current.is_empty():
				center=Vector2(float(current.center_m[0]),float(current.center_m[1]))
				angle=float(current.rotation)
				setback=float(current.setback_m)
			else:
				var near: Array=dealer.get("near_m",[0,0])
				center=Vector2(float(near[0]),float(near[1]))
			var width: float=float(dealer.get("lot_width_m",32.0))
			var depth: float=float(dealer.get("lot_depth_m",setback-14.5))
			var focused:=id==focused_dealer_id
			for marker in draft_doc.get("markers",[]):
				if (str(marker.id)==selected_source_id or group_selected_lookup.has(str(marker.id))) and str(marker.get("properties",{}).get("dealer_id",""))==id:focused=true
			draw_set_transform(center*PPM,angle,Vector2.ONE)
			var lot_m:=DealerPavement.lot_rect({"lot_width_m":width,"lot_depth_m":depth,"setback_m":setback})
			var shape:=Rect2(lot_m.position*PPM,lot_m.size*PPM)
			draw_rect(shape,Color(.93,.68,.24,.19 if focused else .075),true)
			draw_rect(shape,Color("#f8c875") if focused else Color("#779eb5"),false,5.0 if focused else 2.0,true)
			draw_circle(Vector2(0,-17)*PPM,8.0/maxf(.003,zoom_level),
				Color("#f8c875") if focused else Color("#87bdce"))
			draw_set_transform(Vector2.ZERO,0.0,Vector2.ONE)
	# Asset artwork remains visible through preview_scenery, but only the
	# selected source prop gets an editor bounding box or center handle.
	var selected_props:Array[Dictionary]=[]
	var outline_ids:=group_selected_ids.duplicate()
	if not selected_source_id.is_empty() and not outline_ids.has(selected_source_id):outline_ids.append(selected_source_id)
	for id in outline_ids:
		if _source_props_by_id.has(id):selected_props.append(_source_props_by_id[id])
	for prop in selected_props:
		if not _show_prop_outline(prop):continue
		var id := str(prop.id)
		var p := Vector2(float(prop.x),float(prop.y)) * PPM + group_drag_offset
		if str(drag_preview.get("id",""))==id:
			p = drag_preview.get("to",p)
		if not _visible_point(p):
			continue
		var size := _prop_size(prop)
		var angle := deg_to_rad(float(prop.get("rotation",0.0)))
		var texture := _prop_texture(prop)
		var selection_box:=Rect2(-size*0.5,size)
		if BuildingSelection.is_building_kind(str(prop.get("type",""))):
			selection_box=BuildingSelection.selection_rect(texture,size)
		draw_set_transform(p,angle)
		# The real coast_scenery renderer draws the game artwork.
		if not is_instance_valid(preview_scenery):
			if texture != null:
				draw_texture_rect(texture,Rect2(-size*0.5,size),false)
			else:
				draw_rect(Rect2(-size*0.5,size),Color(0.35,0.65,0.52,0.6),true)
		var outline_color := Color("#8effbf")
		draw_rect(selection_box,outline_color,false,3.0,true)
		draw_set_transform(Vector2.ZERO)
		draw_circle(p,4.0,outline_color)
	# Walkway branch anchors remain independent source props. Draw selectable
	# path handles and a compact junction marker where two or more meet.
	if layer_flags.get("scenery",true):
		for node in _cached_walk_junctions():
			if not source_anchor_mode and selected_source_id not in node.get("paths",[]):continue
			var center: Vector2=Vector2(node.position)*PPM
			if not _visible_point(center):continue
			var radius:=maxf(5.0,6.0/maxf(.003,zoom_level))
			draw_circle(center,radius,Color("#61e7c9"))
			draw_arc(center,radius*1.55,0,TAU,22,Color("#183b47"),2.0,true)
		var path_props:Array[Dictionary]=_source_walk_props if source_anchor_mode else selected_props
		for prop in path_props:
			if str(prop.get("type","")) not in ["sidewalk","guardrail"] or bool(prop.get("hidden",false)):
				continue
			if not source_anchor_mode and str(prop.id)!=selected_source_id:
				continue
			var path: Array[Vector2]=Sidewalks.world_points(prop)
			var points:=PackedVector2Array()
			for i in path.size():
				var p: Vector2=path[i]*PPM
				if str(drag_preview.get("kind",""))=="sidewalk_point" and str(drag_preview.get("id",""))==str(prop.id) and int(drag_preview.get("index",-1))==i:
					p=Vector2(drag_preview.to)
				points.append(p)
			if points.size()>=2:
				draw_polyline(points,Color("#b5d4e8") if str(prop.get("type",""))=="guardrail" else Color("#67f4cc"),3.0,true)
			for i in points.size():
				if not _visible_point(points[i]):continue
				var focused:=str(prop.id)==selected_source_id and selected_anchor_index==i
				draw_circle(points[i],9.0 if focused else 5.5,
					Color("#ffc16d") if focused else (Color("#b5d4e8") if str(prop.get("type",""))=="guardrail" else Color("#7df8da")))

	# Native draft sprites and collision footprints update before Save to Game.
var show_junctions := true
var show_lanes := true
var camera_center := Vector2.ZERO
var viewport_extents := Vector2(1100,700)

func _ready() -> void:
	name = "NativeWorldEditorGizmos"
	if not runtime_playtest:z_as_relative=false
	z_index = 20 if runtime_playtest else EDITOR_ANNOTATION_Z
	visible = false
	process_mode = Node.PROCESS_MODE_ALWAYS
	for order in range(-5,11):
		var canvas:=Node2D.new()
		canvas.name="DraftRoadOrder_%s"%str(order)
		canvas.z_as_relative=false
		canvas.z_index=Roads.surface_draw_z(order,3)
		canvas.material=preload("res://scripts/world/road_surface.tres")
		canvas.draw.connect(_paint_draft_road_band.bind(order,canvas))
		add_child(canvas)
		preview_road_canvases[order]=canvas
		_fit_road_sources.append({"kind":"road","order":order,"node":canvas,"paint":_fit_road.bind(order)})
	for band in [-5,-4,-3,-2,-1,4,7,8,9,10,11,12,13,14,15,16]:
		for shoulder in [true,false]:
			var canvas:=Node2D.new()
			canvas.z_as_relative=false
			canvas.z_index=1 if shoulder and band==4 else band
			canvas.material=preload("res://scripts/world/road_surface.tres")
			canvas.draw.connect(_draw_draft_junctions.bind(shoulder,canvas,band))
			add_child(canvas)
			preview_junction_canvases.append(canvas)
			_fit_road_sources.append({"kind":"junction","order":band,"node":canvas,"paint":_fit_junction.bind(shoulder,band)})
	for order in range(-5,11):
		var canvas:=Node2D.new()
		canvas.z_as_relative=false;canvas.z_index=Roads.surface_draw_z(order,5)
		canvas.draw.connect(_paint_draft_alley_access.bind(order,canvas))
		add_child(canvas)
		preview_alley_access[order]=canvas
		_fit_road_sources.append({"kind":"alley","order":order,"node":canvas,"paint":_fit_alley.bind(order)})
	paved_terrain_preview=Node2D.new()
	paved_terrain_preview.name="DraftPavedTerrain"
	paved_terrain_preview.z_as_relative=false
	# Above the cached overview/terrain, below even the lowest road band.
	paved_terrain_preview.z_index=-6
	paved_terrain_preview.material=preload("res://scripts/world/mountain_ground.tres")
	paved_terrain_preview.draw.connect(_paint_paved_terrain)
	add_child(paved_terrain_preview)
	fit_road_cache=FitRoadRaster.new();add_child(fit_road_cache)
	close_diagnostic_source=Node2D.new();close_diagnostic_source.name="CloseDiagnosticInk"
	close_diagnostic_source.z_as_relative=false;close_diagnostic_source.z_index=20
	close_diagnostic_source.show_behind_parent=true
	close_diagnostic_source.draw.connect(_paint_close_diagnostic)
	close_diagnostic_source.hide();add_child(close_diagnostic_source)
	fit_diagnostic_source=Node2D.new();fit_diagnostic_source.name="FitDiagnosticInk"
	fit_diagnostic_source.z_as_relative=false;fit_diagnostic_source.z_index=20
	fit_diagnostic_source.draw.connect(_paint_complete_diagnostic.bind(fit_diagnostic_source))
	fit_diagnostic_source.hide();add_child(fit_diagnostic_source)
	fit_diagnostic_cache=FitRoadRaster.new();add_child(fit_diagnostic_cache)

func set_view(center: Vector2, screen_size: Vector2, zoom_level: float) -> void:
	var extents:=screen_size*.5/maxf(.003,zoom_level)
	if camera_center==center and viewport_extents==extents and self.zoom_level==zoom_level:return
	camera_center = center
	viewport_extents = extents
	self.zoom_level = zoom_level
	_update_auto_rail_view()
	_live_scenery_cull(_actual_scenery_view(),custom_terrain and not runtime_playtest)
	queue_redraw()

func set_selection(info: Dictionary) -> void:
	selected = info.duplicate()
	queue_redraw()

func _cached_walk_junctions()->Array[Dictionary]:
	if not source_anchor_mode and selected_source_id.is_empty():return []
	if not source_anchor_mode and custom_terrain and is_instance_valid(preview_scenery) and preview_indices.has(selected_source_id):
		var selected_prop:Dictionary=preview_scenery.prop_list[int(preview_indices[selected_source_id])]
		if str(selected_prop.kind)!="sidewalk":return []
	if _walk_junction_stamp!=_props_stamp:
		_walk_junction_stamp=_props_stamp
		_walk_junctions=Sidewalks.junctions(draft_doc.get("props",[]))
	return _walk_junctions

func invalidate_scenery_raster()->void:
	if is_instance_valid(scenery_cache):scenery_cache.invalidate()
	if is_instance_valid(preview_scenery):preview_scenery.invalidate_editor_bounds()
	for art in preview_order_batches:art.invalidate_editor_bounds()

func _process(_dt:float)->void:
	_update_fit_diagnostics()
	if is_instance_valid(fit_road_cache) and (fit_road_cache.pending or fit_road_cache.ready_cache):
		_fit_road_preview_update()
	if not custom_terrain or runtime_playtest or not is_visible_in_tree() or not is_instance_valid(preview_scenery):
		if is_instance_valid(scenery_cache) and (scenery_cache.cache_ready or scenery_cache.pending):scenery_cache.invalidate()
		_live_scenery_cull(Rect2(),false)
		return
	if not is_instance_valid(scenery_cache):
		scenery_cache=DraftSceneryCache.new()
		add_child(scenery_cache)
		move_child(scenery_cache,preview_scenery.get_index()+1)
	var rain:=float(draft_doc.get("rain_intensity",0.0))
	if rain!=_scenery_cache_rain:
		_scenery_cache_rain=rain;scenery_cache.invalidate()
	var viewport:=get_viewport()
	var view:=_actual_scenery_view()
	_live_scenery_cull(view,true)
	var scale_factor:=viewport.get_stretch_transform().get_scale()
	scenery_cache.configure(preview_scenery,preview_order_batches,view,zoom_level,maxf(scale_factor.x,scale_factor.y),bool(layer_flags.get("scenery",true)))

func _visible_path(points: PackedVector2Array, margin: float) -> bool:
	return _path_visible_in(points,margin,_camera_paint_rect())

func _path_visible_in(points:PackedVector2Array,margin:float,view:Rect2)->bool:
	if points.is_empty():return false
	var bounds:=Rect2(points[0],Vector2.ZERO)
	for point in points:bounds=bounds.expand(point)
	return view.grow(margin).intersects(bounds.grow(1.0))

func _visible_point(p: Vector2) -> bool:
	return absf(p.x-camera_center.x) < viewport_extents.x + PPM*75.0 and \
		absf(p.y-camera_center.y) < viewport_extents.y + PPM*75.0

func _draw_draft_junctions(shoulder: bool, canvas: Node2D, band: int) -> void:
	if not has_visual_topology() or not layer_flags.get("roads",true):return
	var source_roads:Dictionary=_prepared_source_roads
	for junction in visual_junctions():
		if bool(junction.get("alley_access",false)):continue
		if Roads.junction_draw_z(junction,source_roads,_prepared_visual_orders)!=band:continue
		var filter_layer:=int(layer_flags.get("road_isolation_layer",99))
		if filter_layer!=99 and int(junction.get("road_layer",0))!=filter_layer:continue
		var changed:=false
		for id in junction.roads:
			if Roads.editor_hidden.has(int(id)) or int(id)>=world.data.roads.size():changed=true;break
		if not changed:continue
		var polygon:=PackedVector2Array()
		for p in junction.polygon:polygon.append(Vector2(p[0],p[1])*PPM)
		if polygon.size()<3 or (_draft_junction_paint_view.has_area() and not _path_visible_in(polygon,PPM*30.0,_draft_junction_paint_view)):continue
		var has_loose:=false
		for id in junction.roads:
			if AutoWalkways.is_loose(source_roads.get(int(id),{})):has_loose=true;break
		if bool(junction.get("road_end_join",false)):
			Roads.draw_road_end_join(canvas,junction,source_roads,Vector2.ZERO,shoulder)
			continue
		if shoulder and Roads.connected_alley_shoulder(canvas,polygon,junction,source_roads):continue
		if shoulder and has_loose:
			for outline in Geometry2D.offset_polygon(polygon,Roads.LOOSE_SHOULDER_PX,Geometry2D.JOIN_ROUND):
				Roads.junction_pavement(canvas,outline,junction,source_roads,Vector2.ZERO,true)
			if bool(junction.get("continuous_bend",false)):continue
		if bool(junction.get("continuous_bend",false)):
			var main:Dictionary=source_roads.get(int(junction.approaches[0].road),{})
			var bend:=PackedVector2Array()
			for p in junction.bend_path:bend.append(Vector2(p[0],p[1])*PPM)
			var width:=float(junction.approaches[0].width)*PPM
			if shoulder:
				var walk:=draft_sidewalk_width(main)
				if walk>0.0:_draw_preview_sidewalks(bend,width,walk,canvas)
				elif str(main.get("roadClass","city"))=="alley" and bend.size()>=2:
					canvas.draw_polyline(bend,Color("#77736b"),width+10.0,true)
				elif str(main.get("roadClass","city"))!="city" and bend.size()>=2:
					canvas.draw_polyline(bend,Color("#777a70"),width+35.0,true)
					canvas.draw_polyline(bend,Color("#96958a"),width+23.0,true)
			else:
				Roads.junction_pavement(canvas,polygon,junction,source_roads)
				Roads.paint_lane_lines(canvas,bend,main,width)
			continue
		if bool(junction.get("track_access",false)):
			if not shoulder:Roads.junction_pavement(canvas,polygon,junction,source_roads)
			continue
		if shoulder:
			for run in CornerGeometry.curb_runs(junction):
				var arms: Array=junction.get("approaches",[])
				if arms.is_empty():continue
				var first: Dictionary=source_roads.get(int(arms[int(run.first)].road),{})
				var second: Dictionary=source_roads.get(int(arms[int(run.second)].road),{})
				var first_walk:=draft_sidewalk_width(first) if bool(run.start) else 0.0
				var second_walk:=draft_sidewalk_width(second) if bool(run.end) else 0.0
				if maxf(first_walk,second_walk)<=0.0:continue
				var corner:=PackedVector2Array()
				for p in run.points:corner.append(Vector2(p[0],p[1])*PPM)
				if corner.size()>=2:Roads.draw_junction_sidewalk(canvas,corner,first_walk,second_walk,false)
		else:Roads.junction_pavement(canvas,polygon,junction,source_roads)
		if not shoulder and not has_loose:JunctionFurniture.draw_junction(canvas,junction,Vector2.ZERO,PPM,source_roads)

# Draw world-space geometry only on this editor canvas. No global physics
# debug flag: Test Drive and ordinary gameplay never inherit the overlay.
func _hitbox_polygon(points: PackedVector2Array) -> void:
	if points.size()<3 or not _visible_path(points,0.0):return
	draw_colored_polygon(points,Color(1.0,.12,.18,.16))
	var closed:=points.duplicate()
	closed.append(points[0])
	draw_polyline(closed,Color("#ff5260"),1.5/maxf(.003,zoom_level),true)


func _hitbox_rect(center: Vector2, size: Vector2, angle: float) -> void:
	var points:=PackedVector2Array()
	for corner in [Vector2(-.5,-.5),Vector2(.5,-.5),Vector2(.5,.5),Vector2(-.5,.5)]:
		points.append(center+(corner*size).rotated(angle))
	_hitbox_polygon(points)


func _hitbox_circle(center: Vector2,radius: float) -> void:
	if radius<=0.0:return
	var points:=PackedVector2Array()
	for i in 32:points.append(center+Vector2.from_angle(TAU*float(i)/32.0)*radius)
	_hitbox_polygon(points)


func _draw_hitbox_view() -> void:
	# Draft shapes are the actual editor collision objects, including rotated
	# and alpha-fitted rectangles. Their collision layer can be zero in the
	# standalone editor; that does not change the intended footprint.
	var owners:Array=graded_preview_bodies.values()
	if is_instance_valid(preview_body):owners.append(preview_body)
	for owner in owners:
		for child in owner.get_children():
			if not child is CollisionShape2D or child.disabled:continue
			var shape: Shape2D=child.shape
			var at: Vector2=to_local(child.global_position)
			if shape is RectangleShape2D:_hitbox_rect(at,shape.size,child.rotation)
			elif shape is CircleShape2D:_hitbox_circle(at,shape.radius)
	# Standalone map editing has no active gameplay physics chunks. Reuse
	# the baked scenery data and the same footprint helper used by CoastChunk.
	for prop in world.data.get("props",[]):
		if HitboxScenery.editor_hidden.has(HitboxScenery.editor_key(prop)):continue
		var kind:=str(prop.get("kind",""))
		var solid:=bool(prop.get("editor_collision_enabled",bool(prop.get("solid",false)) or kind=="guardrail"))
		if not solid or (not prop.has("editor_collision_enabled") and str(prop.get("asset_path","")).get_file().to_lower()=="gridlines.png"):continue
		var center:=Vector2(float(prop.p[0]),float(prop.p[1]))*PPM
		var size:=Vector2(float(prop.size[0]),float(prop.size[1]))*PPM
		var angle:=float(prop.angle)
		var view:=Rect2(camera_center-viewport_extents,viewport_extents*2.0)
		if not view.grow(size.length()*.5+PPM).has_point(center):continue
		if kind=="guardrail":
			var path:=Guardrails.runtime_path_m(prop)
			var rail_scale: Array=prop.get("guardrail_scale",[1.0,1.0])
			var width:=float(prop.get("guardrail_width",.65))*maxf(float(rail_scale[0]),float(rail_scale[1]))
			for i in range(1,path.size()):
				var a:=path[i-1]
				var b:=path[i]
				_hitbox_rect((a+b)*.5*PPM,Vector2(a.distance_to(b)+.04,width)*PPM,(b-a).angle())
		elif kind in ["tree","pine","palm","island"]:
			_hitbox_circle(center,float(prop.radius)*PPM)
		elif HitboxGarage.is_player_garage(prop):
			for wall: Rect2 in HitboxGarage.wall_rects(HitboxGarage.size_of(prop)):
				_hitbox_rect(center+wall.get_center().rotated(angle)*PPM,wall.size*PPM,angle)
		else:
			if BuildingSelection.uses_collision_fit(kind,str(prop.get("asset_path",""))) and not prop.has("downtown_pilot_style"):
				var texture:=Art.project_sprite(str(prop.asset_path),prop.get("asset_region",[])) if prop.has("asset_path") else Art.sprite_for_prop(prop)
				var footprint:=BuildingSelection.collision_rect(texture,size,kind,str(prop.get("asset_path","")))
				center+=footprint.get_center().rotated(angle)
				size=footprint.size
			_hitbox_rect(center,size,angle)


func _draw_selected_parking_access() -> void:
	if runtime_playtest or selected_parking_review.is_empty() or not bool(layer_flags.get("scenery",true)):return
	if str(drag_preview.get("kind",""))=="prop":return
	var polygon: PackedVector2Array=selected_parking_review.get("polygon",PackedVector2Array())
	if polygon.is_empty():return
	var color:=Color("#70f0ac") if str(selected_parking_review.status)=="candidate" else Color("#ffd080")
	var fill:=color;fill.a=.28
	draw_colored_polygon(polygon,fill)
	polygon.append(polygon[0])
	draw_polyline(polygon,color,2.5/maxf(.003,zoom_level),true)


func _draw() -> void:
	static_redraw_count+=1
	if not is_instance_valid(world) or world.data.is_empty():
		return
	if is_instance_valid(paved_terrain_preview):paved_terrain_preview.visible=bool(layer_flags.get("terrain",true)) and not custom_terrain
	if layer_flags.get("grid",false):_draw_grid()
	if not measurement_points.is_empty():
		var measuring:=PackedVector2Array()
		for point in measurement_points:measuring.append(point*PPM)
		if measuring.size()>1:draw_polyline(measuring,Color("#ffd266"),2.0/maxf(.003,zoom_level),true)
		for point in measuring:draw_circle(point,4.0/maxf(.003,zoom_level),Color("#ffd266"))
	if layer_flags.get("markers",true):_draw_races()
	_draw_draft()
	_draw_selected_parking_access()
	if show_hitboxes and not runtime_playtest and layer_flags.get("scenery",true):_draw_hitbox_view()
	_sync_auto_rail_visibility()
	if zoom_level<.035:
		# Preserve the original full-fit vector/raster compositing order;
		# close-only optimization must not alter the established fit view.
		close_diagnostic_source.hide();_close_diagnostic_key=[]
		if not _use_fit_diagnostics():_paint_diagnostic_ink(self,false,_camera_paint_rect().grow(PPM*75.0))
	else:_close_diagnostics_update()
	if selected.get("kind","")=="road" and selected_source_id.is_empty() and not runtime_playtest:
		var index := int(selected.get("index",-1))
		if index>=0 and index<world.data.roads.size():
			var path := PackedVector2Array()
			for raw in world.data.roads[index].points:
				path.append(Vector2(float(raw[0]),float(raw[1]))*PPM)
			if path.size()>=2:
				draw_polyline(path,Color(1.0,0.92,0.28,0.91),6.0,true)
	# Group selection and drag rectangle are purely editor overlays.
	if not runtime_playtest:
		for category in (["roads","regions","markers"] if not group_selected_lookup.is_empty() else []):
			var layer_name: String={"roads":"roads","regions":"terrain","markers":"markers"}[category]
			if not bool(layer_flags.get(layer_name,true)):continue
			for item in draft_doc.get(category,[]):
				if not group_selected_lookup.has(str(item.get("id",""))) or bool(item.get("hidden",false)):continue
				var path:=PackedVector2Array()
				if item.has("points"):
					for point in item.points:
						path.append(Vector2(float(point.x),float(point.y))*PPM+group_drag_offset)
					if category=="regions" and path.size()>=3:path.append(path[0])
					if path.size()>=2:draw_polyline(path,Color("#8effbf"),3.0/maxf(.003,zoom_level),true)
				else:
					var pos:=Vector2(float(item.x),float(item.y))*PPM+group_drag_offset
					draw_arc(pos,9.0/maxf(.003,zoom_level),0,TAU,28,Color("#8effbf"),2.0/maxf(.003,zoom_level),true)
		if marquee_active:
			draw_rect(marquee_rect,Color(0.45,0.87,0.69,0.14),true)
			draw_rect(marquee_rect,Color("#8effbf"),false,2.0/maxf(.003,zoom_level),true)
	if not pending_shape.is_empty():
		if pending_tool=="draw_road" and angle_guide_degrees>0.0:
			var anchor: Vector2=pending_shape[-1]*PPM
			var length_px:=140.0/maxf(.003,zoom_level)
			var step:=deg_to_rad(angle_guide_degrees)
			for i in mini(72,ceili(TAU/step)):
				draw_line(anchor,anchor+Vector2.RIGHT.rotated(i*step)*length_px,Color(.53,.82,.93,.28),1.0/maxf(.003,zoom_level),true)
		var path := PackedVector2Array()
		for item in pending_shape:
			path.append(item*PPM)
			draw_circle(item*PPM,7,Color("#ffb653"))
		if path.size() >= 2 and pending_tool!="event_contract":
			if pending_tool=="draw_road" and pending_road_class=="railway":
				Roads.paint_railway(self,path,pending_road_width*road_width_scale*PPM,0.0,true,zoom_level<.10)
				Roads.paint_railway(self,path,pending_road_width*road_width_scale*PPM,0.0,false)
			if pending_tool=="draw_road" and pending_road_class=="city" and pending_sidewalk_width>0.0 and pending_road_surface not in ["gravel","dirt","sand"]:
				var sidewalk_px := pending_sidewalk_width*PPM
				_draw_preview_sidewalks(path,pending_road_width*road_width_scale*PPM,sidewalk_px)
				draw_polyline(path,Roads.PREVIEW_PAVEMENT,pending_road_width*road_width_scale*PPM,true)
			if pending_tool=="draw_road" and pending_road_surface in ["gravel","dirt","sand"] and pending_road_class!="railway":
				Roads.draw_loose_shoulder(self,path,pending_road_width*road_width_scale*PPM,pending_road_surface)
				Roads.draw_loose_top(self,path,pending_road_width*road_width_scale*PPM,pending_road_surface)
			draw_polyline(path,Color("#c4d8e5") if pending_tool=="draw_guardrail" else Color("#ffb653"),4,true)
		if pending_tool in ["draw_race","event_contract"]:
			for i in path.size():
				draw_set_transform(path[i],0,Vector2.ONE/maxf(.003,zoom_level))
				draw_circle(Vector2.ZERO,7,Color("#163537"))
				draw_arc(Vector2.ZERO,8,0,TAU,24,Color("#4ee8dc"),2,true)
				if zoom_level>=RACE_DETAIL_ZOOM:draw_string(ThemeDB.fallback_font,Vector2(10,4),("CONTACT" if i==0 else "TARGET %d"%i) if pending_tool=="event_contract" else ("START" if i==0 else str(i)),HORIZONTAL_ALIGNMENT_LEFT,-1,RACE_LABEL_FONT,Color("#defdf5"))
				draw_set_transform(Vector2.ZERO)
		if pending_tool == "draw_terrain" and path.size() >= 3:
			draw_line(path[path.size()-1],path[0],Color("#ffb653"),2,true)
	if selected.get("kind","")=="prop":
		var index := int(selected.get("index",-1))
		if index>=0 and index<world.data.props.size():
			var prop: Dictionary = world.data.props[index]
			var center := Vector2(float(prop.p[0]),float(prop.p[1]))*PPM
			var half := Vector2(float(prop.size[0]),float(prop.size[1]))*PPM*0.5
			var angle := float(prop.get("angle",0.0))
			var points := PackedVector2Array()
			for v in [Vector2(-half.x,-half.y),Vector2(half.x,-half.y),
					Vector2(half.x,half.y),Vector2(-half.x,half.y)]:
				points.append(center+v.rotated(angle))
			draw_polyline(points,Color(1.0,0.9,0.25,1.0),5.0,true)
			draw_line(points[3],points[0],Color(1.0,0.9,0.25,1.0),5.0,true)

func _paint_diagnostic_ink(canvas:Node2D,complete:bool,view:Rect2=Rect2())->void:
	if not complete:
		diagnostic_edge_runs=0;diagnostic_edge_points=0
		if not view.has_area():view=_camera_paint_rect()
	if not runtime_playtest and show_lanes and layer_flags.get("roads",true) and is_instance_valid(network) and (not network_is_draft or preview_network_stamp==_visual_road_stamp):
		for edge in network.edges:
			var filter_layer:=int(layer_flags.get("road_isolation_layer",99))
			if filter_layer!=99 and filter_layer not in [roundi(float(edge.get("start_height_m",0))/6.0),roundi(float(edge.get("end_height_m",0))/6.0)]:continue
			if not network_is_draft:
				if Roads.editor_hidden.has(int(edge.road)):continue
				if bool(edge.connector) and not edge.next.is_empty() and Roads.editor_hidden.has(int(network.edges[int(edge.next[0])].road)):continue
			var points: PackedVector2Array = edge.points
			if points.size()<2:
				continue
			var middle := points[points.size()/2]
			var runs:=viewport_runs(points,0.0,Rect2() if complete else view.grow(16.0))
			if runs.is_empty():continue
			var connector := bool(edge.connector)
			var highlighted: bool = selected.get("kind","") == "road" and \
				int(selected.get("index",-1)) == int(edge.road)
			var color := Color(1.0,0.60,0.19,0.91) if connector else \
				(Color(0.27,1.0,0.95,0.95) if highlighted else
				Color(0.35,0.83,0.94,0.70))
			for run in runs:
				canvas.draw_polyline(run.path,color,5.0 if highlighted else 2.8,true)
				if not complete:diagnostic_edge_runs+=1;diagnostic_edge_points+=run.path.size()
			var middle_idx := points.size()/2
			var tangent := (points[mini(middle_idx+1,points.size()-1)]-
				points[maxi(0,middle_idx-1)]).normalized()
			if tangent.length_squared()>0.25 and (complete or view.grow(24.0).has_point(middle)):
				var side := tangent.orthogonal()
				canvas.draw_line(middle-tangent*13.0+side*9.0,middle,color,3.0,true)
				canvas.draw_line(middle-tangent*13.0-side*9.0,middle,color,3.0,true)
	if not runtime_playtest and show_junctions and layer_flags.get("roads",true):
		var junctions: Array=visual_junctions() if has_visual_topology() else ([] if _visual_road_stamp!=hash(draft_initial.get("roads",[])) else world.data.junctions)
		for index in junctions.size():
			var j: Dictionary = junctions[index]
			var filter_layer:=int(layer_flags.get("road_isolation_layer",99))
			if filter_layer!=99 and int(j.get("road_layer",0))!=filter_layer:continue
			var hidden:=false
			for road_id in j.get("roads",[]):
				if not has_visual_topology() and Roads.editor_hidden.has(int(road_id)):hidden=true;break
			if hidden:continue
			var center := Vector2(float(j.p[0]),float(j.p[1]))*PPM
			if not complete and not view.grow(maxf(16.0,float(j.get("radius",0))*PPM+16.0)).has_point(center):continue
			var chosen: bool = selected.get("kind","")=="junction" and \
				int(selected.get("index",-1))==index
			var color := Color(1.0,0.92,0.25,1.0) if chosen else \
				Color(1.0,0.43,0.64,0.76)
			var outline := PackedVector2Array()
			for vertex in j.polygon:
				outline.append(Vector2(float(vertex[0]),float(vertex[1]))*PPM)
			if outline.size()>=3:
				canvas.draw_polyline(outline,color,7.0 if chosen else 2.5,true)
				canvas.draw_line(outline[outline.size()-1],outline[0],color,
					7.0 if chosen else 2.5,true)
			canvas.draw_circle(center,9.0 if chosen else 4.5,color)

func _draw_grid() -> void:
	# Adaptive spacing keeps both the whole map and close-up edits readable.
	var step:=pow(10.0,ceil(log(50.0/(maxf(.003,zoom_level)*PPM))/log(10.0)))*PPM
	var extent:=Vector2(world.data.size[0],world.data.size[1])*PPM
	var first: Vector2=(camera_center-viewport_extents).max(Vector2.ZERO)
	var last: Vector2=(camera_center+viewport_extents).min(extent)
	var color:=Color(.65,.76,.88,.16)
	for x in range(ceili(first.x/step),floori(last.x/step)+1):
		draw_line(Vector2(x*step,first.y),Vector2(x*step,last.y),color,1.0/zoom_level)
	for y in range(ceili(first.y/step),floori(last.y/step)+1):
		draw_line(Vector2(first.x,y*step),Vector2(last.x,y*step),color,1.0/zoom_level)

func _paint_draft_road_band(order: int, canvas: Node2D) -> void:
	var entries: Array=preview_road_groups.get(order,[])
	for entry in entries:
		var road: Dictionary=entry.road
		var line: PackedVector2Array=entry.line
		var road_width: float=entry.width
		for bridge in bridge_overrides.get(int(str(entry.id).trim_prefix("road-")),[]):BridgeArt.draw_span(canvas,bridge,Vector2.ZERO,0)
		if str(road.get("roadClass",""))=="railway":
			for section in entry.railway_parts:Roads.paint_railway(canvas,section.path,road_width,float(section.phase),true,zoom_level<.10)
			continue
		if AutoWalkways.is_loose(road):
			for section in entry.bend_parts:Roads.draw_loose_shoulder(canvas,section.path,road_width,str(road.surface))
			continue
		var alley: bool=str(road.get("roadClass",""))=="alley"
		var sidewalk_px := draft_sidewalk_width(road)
		if sidewalk_px>0.0:
			for section in entry.walk_parts:
				var clip_view:Rect2=entry.get("walk_clip",Rect2())
				if clip_view.has_area() and not _path_visible_in(section.path,road_width*.5+sidewalk_px,clip_view):continue
				_draw_preview_sidewalks(section.path,road_width,sidewalk_px,canvas,clip_view)
		elif alley:
			for section in entry.bend_parts:canvas.draw_polyline(section.path,Color("#77736b"),road_width+10.0,true)
		elif str(road.get("roadClass","city"))!="city":
			for section in entry.bend_parts:
				canvas.draw_polyline(section.path,Color("#777a70"),road_width+35.0,true)
				canvas.draw_polyline(section.path,Color("#96958a"),road_width+23.0,true)
	for entry in entries:
		var road: Dictionary=entry.road
		var line: PackedVector2Array=entry.line
		var road_width: float=entry.width
		if str(road.get("roadClass",""))=="railway":continue
		for section in entry.pavement_parts:
			if AutoWalkways.is_loose(road) and zoom_level>=.10:
				Roads.draw_loose_top(canvas,section.path,road_width,str(road.surface))
			else:
				canvas.draw_polyline(section.path,Roads.pavement_color(str(road.surface)),road_width,true)
	for entry in entries:
		var road: Dictionary=entry.road
		var line: PackedVector2Array=entry.line
		var road_width: float=entry.width
		if str(road.get("roadClass",""))=="railway":continue
		if zoom_level>=.10:
			for section in entry.mark_parts:
				Roads.draw_lane_shading(canvas,section.path,road_width,road)
				if AutoWalkways.is_loose(road):Roads.draw_loose_wear(canvas,section.path,road_width,road)
		if preload("res://scripts/world/track_kerbs.gd").is_track(road) and str(road.surface) not in ["gravel","dirt","sand"]:
			for section in entry.mark_parts:
				preload("res://scripts/world/track_kerbs.gd").paint(canvas,section.path,road_width,float(section.phase))
		elif str(road.get("roadClass",""))!="alley" and str(road.surface) not in ["gravel","dirt","sand"]:
			for section in entry.mark_parts:
				Roads.paint_lane_lines(canvas,section.path,road,road_width,float(section.phase))
		for bridge in bridge_overrides.get(int(str(entry.id).trim_prefix("road-")),[]):BridgeArt.draw_span(canvas,bridge,Vector2.ZERO,1,preview_junctions if network_is_draft else world.data.junctions)
	for entry in entries:
		if str(entry.road.get("roadClass",""))=="railway":
			for section in entry.railway_parts:Roads.paint_railway(canvas,section.path,float(entry.width),float(section.phase),false)
			_paint_rail_portals(canvas,entry.road,entry.line,float(entry.width))


func _paint_draft_alley_access(order: int,canvas: CanvasItem) -> void:
	if draft_doc.is_empty() or not layer_flags.get("roads",true):return
	if int(layer_flags.get("road_isolation_layer",99)) not in [0,99]:return
	var alleys: Array=[]
	for road in draft_doc.get("roads",[]):
		if str(road.get("roadClass",""))!="alley" or not EditSession.road_touches_layer(road,0):continue
		var line:=_prepared_line(road,false)
		var width:=float(road.width)*road_width_scale*PPM
		if line.size()>=2 and _path_visible_in(line,width*.5+PPM*15,_draft_alley_paint_view):alleys.append({"line":line,"width":width})
	if alleys.is_empty():return
	var bends: Array=visual_junctions() if has_visual_topology() else ([] if _visual_road_stamp!=hash(draft_initial.get("roads",[])) else world.data.get("junctions",[]))
	var gaps_by_road: Dictionary={}
	for junction in bends:
		if not bool(junction.get("continuous_bend",false)):continue
		var main:Dictionary=_prepared_source_roads.get(int(junction.approaches[0].road),{})
		if main.is_empty() or int(main.get("drawOrder",0))!=order:continue
		var bend:=PackedVector2Array()
		for raw in junction.bend_path:bend.append(Vector2(raw[0],raw[1])*PPM)
		if bend.size()>=2 and _path_visible_in(bend,PPM*30,_draft_alley_paint_view):
			Roads.paint_alley_access(canvas,bend,float(main.width)*road_width_scale*PPM,draft_sidewalk_width(main),alleys,Roads.PREVIEW_PAVEMENT)
		for arm in junction.approaches:
			var id:=int(arm.road)
			if not gaps_by_road.has(id):gaps_by_road[id]=[]
			gaps_by_road[id].append([0.0,float(arm.station)] if int(arm.side)>0 else [float(arm.station),1.0e8])
	for road in draft_doc.roads:
		if int(road.get("drawOrder",0))!=order:continue
		var walk:=draft_sidewalk_width(road)
		if walk<=0.0:continue
		var line:=_prepared_line(road,false)
		var width:=float(road.width)*road_width_scale*PPM
		if line.size()<2 or not _path_visible_in(line,width*.5+walk,_draft_alley_paint_view):continue
		var gaps: Array=gaps_by_road.get(int(str(road.id).trim_prefix("road-")),[])
		gaps.sort_custom(func(a: Array,b: Array)->bool:return float(a[0])<float(b[0]))
		for section in RailClip.parts(line,0.0,gaps):
			Roads.paint_alley_access(canvas,section.path,width,walk,alleys,Roads.PREVIEW_PAVEMENT)

## Build a cached ground-only draw list from current draft polygons.
## Existing saved paved regions already use the shared shader in chunks.
## Selecting a saved region must not repaint it above roads or buildings.
static func paved_preview_records(source: Dictionary,baseline: Dictionary) -> Array[Dictionary]:
	var originals: Dictionary={}
	for original in baseline.get("regions",[]):originals[str(original.id)]=original
	var regions: Array=source.get("regions",[])
	var indices: Array=range(regions.size())
	indices.sort_custom(func(a: int,b: int)->bool:
		var first:=int(regions[a].get("drawOrder",0))
		var second:=int(regions[b].get("drawOrder",0))
		return a<b if first==second else first<second)
	var records: Array[Dictionary]=[]
	for index in indices:
		var region: Dictionary=regions[index]
		var kind:=str(region.get("biome","grass"))
		if not GroundMaterial.is_paved_terrain(kind) or originals.get(str(region.id),{})==region:continue
		var points:=PackedVector2Array()
		for raw in region.get("points",[]):points.append(Vector2(float(raw.x),float(raw.y))*PPM)
		if points.size()<3 or Geometry2D.triangulate_polygon(points).is_empty():continue
		records.append({"id":str(region.id),"points":points,"kind":kind,"color":GroundMaterial.PAVED_COLORS[kind],"uvs":GroundMaterial.terrain_uvs(points.size(),kind)})
	return records


func _refresh_paved_terrain(source: Dictionary,baseline: Dictionary) -> void:
	if not is_instance_valid(paved_terrain_preview):return
	var stamp: int=hash([source.get("regions",[]),baseline.get("regions",[]),custom_terrain])
	if stamp==_paved_preview_stamp:return
	_paved_preview_stamp=stamp
	# Keep the typed array intact when custom maps use their own terrain canvas.
	paved_preview_regions.clear()
	if not custom_terrain:
		paved_preview_regions.assign(paved_preview_records(source,baseline))
	paved_terrain_preview.queue_redraw()


func _paint_paved_terrain() -> void:
	for record in paved_preview_regions:
		paved_terrain_preview.draw_polygon(record.points,PackedColorArray([record.color]),record.uvs,GroundMaterial.terrain_texture())

static func _rail_length(line: PackedVector2Array) -> float:
	var length:=0.0
	for i in range(1,line.size()):length+=line[i-1].distance_to(line[i])/PPM
	return length


static func _visible_rail_parts(road: Dictionary,line: PackedVector2Array) -> Array[Dictionary]:
	var config: Dictionary=road.get("railTunnel",{})
	var gaps: Array=[]
	var total:=_rail_length(line)
	if bool(config.get("start",false)):gaps.append([0.0,12.0])
	if bool(config.get("end",false)):gaps.append([total-12.0,total])
	for record in road.get("railTunnels",[]):
		var a:=float(record.a)*total
		var b:=float(record.b)*total
		if record.mode=="edge":a+=signf(b-a)*EditSession.RAIL_EDGE_RAMP_M
		gaps.append([minf(a,b),maxf(a,b)])
	gaps.sort_custom(func(a: Array,b: Array)->bool:return float(a[0])<float(b[0]))
	return RailClip.parts(line,0.0,gaps)


func _draw_marker_symbol(at: Vector2,radius: float,color: Color,shape: String) -> void:
	match shape:
		"square":draw_rect(Rect2(at-Vector2.ONE*radius,Vector2.ONE*radius*2),color)
		"diamond":draw_colored_polygon(PackedVector2Array([at+Vector2.UP*radius,at+Vector2.RIGHT*radius,at+Vector2.DOWN*radius,at+Vector2.LEFT*radius]),color)
		"triangle":draw_colored_polygon(PackedVector2Array([at+Vector2.UP*radius,at+Vector2(.9,.7)*radius,at+Vector2(-.9,.7)*radius]),color)
		"cross":
			draw_line(at-Vector2.RIGHT*radius,at+Vector2.RIGHT*radius,color,radius*.6,true)
			draw_line(at-Vector2.DOWN*radius,at+Vector2.DOWN*radius,color,radius*.6,true)
		_:draw_circle(at,radius,color)

func _paint_rail_portals(canvas: CanvasItem,road: Dictionary,line: PackedVector2Array,width: float) -> void:
	var config: Dictionary=road.get("railTunnel",{})
	if line.size()<2:return
	var art=preload("res://scripts/world/coast_tunnel_terrain.gd")
	for record in road.get("railTunnels",[]):
		var forward: bool=float(record.b)>float(record.a)
		var entrance:=float(record.a)
		if record.mode=="edge":entrance+= (1.0 if forward else -1.0)*EditSession.RAIL_EDGE_RAMP_M/maxf(_rail_length(line),.001)
		_rail_portal_at(canvas,line,entrance,not forward,width,not bool(record.access))
		if record.mode=="through":_rail_portal_at(canvas,line,float(record.b),forward,width,false)
	if config.is_empty():return
	for first in [true,false]:
		if not bool(config.get("start" if first else "end",false)):continue
		var path:=line.duplicate()
		if not first:path.reverse()
		var remain:=12.0*PPM
		for i in range(1,path.size()):
			var span:=path[i-1].distance_to(path[i])
			if span<.001:continue
			if span>=remain:
				var direction: Vector2=(path[i]-path[i-1]).normalized()
				var mouth: Vector2=path[i-1]+direction*remain
				art.draw_rail_preview_portal(canvas,mouth,direction,width*.5,bool(config.get("blocked",false)))
				break
			remain-=span

func _rail_portal_at(canvas: CanvasItem,line: PackedVector2Array,fraction: float,outside_forward: bool,width: float,blocked: bool) -> void:
	var remaining:=_rail_length(line)*PPM*fraction
	for i in range(1,line.size()):
		var span:=line[i-1].distance_to(line[i])
		if span<.001:continue
		if span>=remaining or i==line.size()-1:
			var direction: Vector2=(line[i]-line[i-1]).normalized()
			var at: Vector2=line[i-1]+direction*clampf(remaining,0.0,span)
			preload("res://scripts/world/coast_tunnel_terrain.gd").draw_rail_preview_portal(canvas,at,direction if outside_forward else -direction,width*.5,blocked)
			return
		remaining-=span


func _interaction_polygon(vertices: PackedVector2Array,label: String,enabled: bool,handles: bool) -> void:
	if vertices.size()<3:return
	var tint:=Color("#78e2d5") if enabled else Color("#a4a8aa")
	var u:=1.0/maxf(.003,zoom_level)
	var valid:=not Geometry2D.triangulate_polygon(vertices).is_empty()
	if valid:draw_colored_polygon(vertices,Color(tint,.10))
	else:tint=Color("#ff827a")
	var outline:=vertices.duplicate()
	outline.append(vertices[0])
	draw_polyline(outline,Color(.04,.12,.14,.70),3.8*u,true)
	draw_polyline(outline,tint,1.6*u,true)
	var top:=vertices[0]
	for i in vertices.size():
		if vertices[i].y<top.y:top=vertices[i]
		if handles:draw_circle(vertices[i],5.0*u,Color("#ffe3a3") if i==selected_anchor_index else tint)
	draw_set_transform(top+Vector2(0,-6*u),0,Vector2.ONE*u)
	draw_string(ThemeDB.fallback_font,Vector2(6,-2),label+(" · CUSTOM" if handles else " · SQUARE"),HORIZONTAL_ALIGNMENT_LEFT,-1,12,tint)
	draw_set_transform(Vector2.ZERO)
