extends SceneTree
## Real GPU-only fit-mode integration test, with isolated authoring profile.
const Pub=preload("res://scripts/world/world_publication.gd")
const Planner=preload("res://scripts/dev/editor_draft_scenery_cache.gd")
const RoadMaterial=preload("res://scripts/world/road_surface.tres")
var failures:=0
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,detail])
	if not ok:failures+=1
func frames(n:int)->void:
	for i in n:await process_frame
func settled(cache:Node)->void:
	await frames(3)
	var until:=Time.get_ticks_msec()+5000
	while not cache.ready_cache and Time.get_ticks_msec()<until:await process_frame
	await frames(5)
func all_live(g:Node)->bool:
	for source in g._fit_road_sources:
		if source.node.visibility_layer==0:return false
	return true
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if DisplayServer.get_name()=="headless" or profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):
		printerr("FAIL actual isolated GPU profile required");quit(1);return
	var manifest:=FileAccess.get_sha256(Pub.MANIFEST)
	OS.set_environment("STREETBOUND_MAP_LIBRARY","user://fit-road-raster-qa")
	OS.set_environment("STREETBOUND_EDITOR_RECOVERY_PATH","user://fit-road-raster-recovery.json")
	root.size=Vector2i(2048,1055)
	var scene:Node=load("res://scenes/world_editor.tscn").instantiate();root.add_child(scene)
	await frames(15)
	var e:Node=scene.native_world_editor
	check("testing_is_live_not_rasterized",not e.gizmos.fit_road_cache.ready_cache and all_live(e.gizmos))
	check("catalog_opens_custom_haven",e.map_switcher.open_catalog(e,"haven-reach.world.json"))
	var deadline:=Time.get_ticks_msec()+30000
	while not e.traffic_preview.is_current() and Time.get_ticks_msec()<deadline:await process_frame
	e._fit_map()
	var g:Node=e.gizmos;var cache:Node=g.fit_road_cache
	await settled(cache)
	check("whole_fit_uses_completed_exact_bands",cache.ready_cache and cache.entries.size()>=2 and not cache.pending,[cache.builds,cache.entries.size()])
	var texels:=0
	var actual_masks:=true
	for entry in cache.entries:
		texels+=entry.viewport.size.x*entry.viewport.size.y
		for source in entry.sources:
			actual_masks=actual_masks and source.node.visibility_layer==0 and source.node.z_index==entry.sprite.z_index and source.node.get_index()<entry.sprite.get_index()
	check("bounded_texels_and_exact_layer_order",actual_masks and texels>0 and texels<=Planner.MAX_TEXELS,texels)
	var count:int=cache.builds
	e.editor_camera.global_position+=Vector2(4000,2400)
	e._position_camera_canvas();e._update_view(true)
	await frames(8)
	check("full_pan_keeps_same_raster",cache.ready_cache and cache.builds==count,[count,cache.builds])
	e._set_zoom(.25,e.canvas_rect.get_center())
	await frames(8)
	check("detail_falls_back_to_all_live",not cache.ready_cache and all_live(g))
	e._fit_map();await settled(cache)
	check("return_to_fit_rebuilds",cache.ready_cache)
	var road:Dictionary=e.authoring.road_at_id("road-67").duplicate(true)
	var point:=Vector2(road.points[0].x,road.points[0].y)+Vector2(2,3)
	count=cache.builds
	check("actual_road_edit",e.authoring.move_road_point("road-67",0,point,0))
	e._refresh_authoring();await settled(cache)
	check("road_edit_recaptures_not_stale",cache.ready_cache and cache.builds>count,[count,cache.builds])
	count=cache.builds
	e._undo();await settled(cache)
	check("actual_undo_recaptures_and_restores_road",cache.ready_cache and cache.builds>count and e.authoring.road_at_id("road-67")==road)
	g.layer_flags["road_isolation_layer"]=-1;g.queue_redraw();await frames(8)
	check("isolated_layer_keeps_exact_live",not cache.ready_cache and all_live(g))
	g.layer_flags["road_isolation_layer"]=99;g.queue_redraw();await settled(cache)
	check("all_layers_reenable_cache",cache.ready_cache)
	var previous:Variant=RoadMaterial.get_shader_parameter("rainfall")
	RoadMaterial.set_shader_parameter("rainfall",.4);await frames(8)
	check("animated_wet_surface_never_frozen",not cache.ready_cache and all_live(g))
	RoadMaterial.set_shader_parameter("rainfall",previous if previous!=null else 0.0)
	g.queue_redraw();await settled(cache)
	check("dry_surface_recovers",cache.ready_cache)
	check("testing_pointer_byte_identical",FileAccess.get_sha256(Pub.MANIFEST)==manifest)
	print("NATIVE EDITOR FIT ROAD RASTER: ","PASS" if failures==0 else "FAIL")
	e.close_editor();scene.queue_free();await process_frame;quit(0 if failures==0 else 1)
