extends SceneTree
## Optional real-renderer regression: compares native viewport RGBA bytes
## against the uncropped source draw list at full fit, close-up and while
## a selected asset is dragged. Run with Dummy audio in an isolated profile.
const Pub=preload("res://scripts/world/world_publication.gd")
const Artwork=preload("res://scripts/world/coast_scenery.gd")
var e:Node
var failures:=0
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,d:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,d]);if not ok:failures+=1
func wait_cache()->bool:
	var deadline:=Time.get_ticks_msec()+12000
	while Time.get_ticks_msec()<deadline:
		await process_frame
		var cache:Node=e.gizmos.scenery_cache
		var required:float=e.editor_camera.zoom.x*maxf(1.0,maxf(root.get_stretch_transform().get_scale().x,root.get_stretch_transform().get_scale().y))
		var inv:=root.get_canvas_transform().affine_inverse()
		var screen:=root.get_visible_rect()
		var view:=Rect2(inv*screen.position,inv*screen.end-inv*screen.position).abs()
		if is_instance_valid(cache) and cache.cache_ready and cache.density+0.000001>=required and cache.cache_region.encloses(view):return true
	return false
func center_at(p:Vector2,zoom:float)->void:
	e.editor_camera.zoom=Vector2.ONE*zoom;e.editor_camera.global_position=p*20.0
	e._position_camera_canvas();e._update_view(true)
func parity(label:String)->void:
	if not await wait_cache():check(label+"_cache_ready",false);return
	var g:Node=e.gizmos;var cache:Node=g.scenery_cache
	var live:Array[Node2D]=[g.preview_scenery]
	for batch in g.preview_order_batches:
		if is_instance_valid(batch) and not batch.prop_list.is_empty():live.append(batch)
	check(label+"_exact_layer_count",live.size()==cache.entries.size(),[live.size(),cache.entries.size()])
	if live.size()!=cache.entries.size():return
	print("CULL_CAPTURE ",label," kept=",cache.capture_prop_count," source=",cache.source_prop_count," ms=",cache.last_build_ms)
	if label!="whole":check(label+"_meaningful_offscreen_reduction",cache.capture_prop_count<cache.source_prop_count*.8)
	var refs:Array[SubViewport]=[]
	for i in live.size():
		var entry:Dictionary=cache.entries[i];var source:Node2D=live[i]
		var original:SubViewport=entry.viewport
		var vp:=SubViewport.new();vp.size=original.size;vp.transparent_bg=true;vp.disable_3d=true;vp.gui_disable_input=true;vp.world_2d=World2D.new();vp.render_target_update_mode=SubViewport.UPDATE_ONCE;vp.render_target_clear_mode=SubViewport.CLEAR_MODE_ALWAYS
		root.add_child(vp);vp.canvas_transform=original.canvas_transform
		var copy:=Node2D.new();copy.set_script(Artwork)
		copy.origin_m=source.origin_m;copy.prop_list=source.prop_list;copy.filter_default_draw_order=source.filter_default_draw_order;copy.ignore_editor_mask=source.ignore_editor_mask;copy.suppressed_preview_id=source.suppressed_preview_id
		vp.add_child(copy);copy.material=source.material;refs.append(vp)
	await RenderingServer.frame_post_draw
	for i in refs.size():
		var a:Image=cache.entries[i].viewport.get_texture().get_image()
		var b:Image=refs[i].get_texture().get_image()
		check(label+"_native_exact_unculled_pixel_parity_"+str(i),a!=null and b!=null and not a.is_empty() and a.get_size()==b.get_size() and a.get_data()==b.get_data(),a.get_size() if a!=null else "missing")
		refs[i].queue_free()
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if DisplayServer.get_name()=="headless" or profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	var manifest_sha:=FileAccess.get_sha256(Pub.MANIFEST)
	OS.set_environment("STREETBOUND_MAP_LIBRARY","user://parity-map-library")
	OS.set_environment("STREETBOUND_EDITOR_RECOVERY_PATH","user://parity-recovery.json")
	root.size=Vector2i(2048,1113)
	var scene:Node=load("res://scenes/world_editor.tscn").instantiate();root.add_child(scene);e=scene.native_world_editor
	for i in 20:await process_frame
	if not e.map_switcher.open_catalog(e,"haven-reach.world.json"):quit(1);return
	e._fit_map()
	await parity("whole")
	center_at(Vector2(775,960),.55)
	await parity("close")
	var g:Node=e.gizmos;var prop:Dictionary=e.authoring.prop_at_id("prop-hr-0237")
	var origin:=Vector2(prop.x,prop.y)*20.0;e.source_id=str(prop.id);e.pending_drag={"kind":"prop","id":prop.id,"from":origin,"to":origin+Vector2(80,60),"grab":origin}
	e._refresh_authoring()
	await parity("drag")
	e._cancel_gesture()
	check("active_map_manifest_unchanged",manifest_sha==FileAccess.get_sha256(Pub.MANIFEST))
	print("SCENERY CULL PIXEL PARITY: ","PASS" if failures==0 else "FAIL")
	quit(0 if failures==0 else 1)
