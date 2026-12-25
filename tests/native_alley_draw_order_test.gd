extends SceneTree
## Actual active Testing PLAY editor regression: edited lower-order access must not overpaint unchanged main street.
const Roads=preload("res://scripts/world/coast_roads.gd")
const Pub=preload("res://scripts/world/world_publication.gd")
var failures:=0
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,extra:Variant="")->void:
	print(("PASS " if ok else "FAIL ")+label+" "+str(extra));if not ok:failures+=1
func capture(e, name:String)->void:
	if DisplayServer.get_name()=="headless" or OS.get_environment("STREETBOUND_CAPTURE_OUTPUT").is_empty():return
	e.editor_camera.zoom=Vector2.ONE*.168
	e.editor_camera.global_position=Vector2(460,565)*20
	e._update_view(true)
	for f in 30:await process_frame
	# Exercise the real flattened overview while detail tiles are unavailable.
	e.render_tiles._suspend_tiles()
	e.overview_sprite.visible=true
	e.overview_renderer.refresh()
	for f in 5:await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OS.get_environment("STREETBOUND_CAPTURE_OUTPUT").path_join(name+".png"))
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	var sha:=FileAccess.get_sha256(Pub.MANIFEST)
	OS.set_environment("STREETBOUND_MAP_LIBRARY","user://streetbound-maps/alley-band-qa")
	OS.set_environment("STREETBOUND_EDITOR_RECOVERY_PATH","user://alley-band-recovery.json")
	var scene:Node=load("res://scenes/world_editor.tscn").instantiate();root.add_child(scene)
	var e:Node=scene.native_world_editor
	for i in 60:
		await process_frame
		if e.active and e.source_ready:break
	check("actual Testing PLAY editor",e.active and e.source_ready and not e.map_switcher.custom)
	if not e.source_ready:quit(1);return
	var original:Dictionary=e.authoring.road_at_id("road-3").duplicate(true)
	var main:Dictionary=e.authoring.road_at_id("road-0").duplicate(true)
	check("authored main height2 and alley",int(main.get("drawOrder",0))==2 and str(original.roadClass)=="alley")
	check("edit actual lower alley height",e.authoring.set_prop_draw_order("road-3",-2))
	e.source_id="road-3";e._refresh_authoring()
	var deadline:=Time.get_ticks_msec()+15000
	while not e.traffic_preview.is_current() and Time.get_ticks_msec()<deadline:await process_frame
	e.gizmos._prepare_static_road_paint()
	print("MASKED ",Roads.editor_hidden)
	check("connected main road enters same live composite",Roads.editor_hidden.has(0) and Roads.editor_hidden.has(3))
	check("unrelated track remains baked",not Roads.editor_hidden.has(1) and not Roads.editor_hidden.has(2))
	var groups:Dictionary=e.gizmos.preview_road_groups
	check("authored higher main band remains higher",groups.get(2,[]).any(func(row):return str(row.id)=="road-0") and groups.get(-2,[]).any(func(row):return str(row.id)=="road-3"))
	await capture(e,"edited-alley-overview")
	e._undo();e.gizmos._prepare_static_road_paint()
	check("undo restores authored and baked road",e.authoring.road_at_id("road-3")==original and not Roads.editor_hidden.has(0) and not Roads.editor_hidden.has(3))
	var synthetic:Dictionary={0:{"roadClass":"alley","drawOrder":-2},1:{"roadClass":"alley","drawOrder":-1},2:{"roadClass":"city","drawOrder":2}}
	check("negative alley junction stays lower",Roads.junction_draw_z({"roads":[0,1]},synthetic)==-1)
	check("ordinary main junction retains highest positive band",Roads.junction_draw_z({"roads":[0,2]},synthetic)==8)
	var baked_negative:=false
	for tile in e.render_tiles.all_tiles()+[e.overview_renderer.full_world]:
		for item in tile.get_children():
			if str(item.name)=="OrderedJunction_-1" and item.z_index==-1:baked_negative=true
	# Actual editor detail tile has the native CoastChunk road bands.
	check("native baked low alley junction uses correct signed z",baked_negative)
	check("manifest untouched",sha==FileAccess.get_sha256(Pub.MANIFEST))
	print("ALLEY DRAW ORDER QA: ", "PASS" if failures==0 else "FAIL")
	e.close_editor();scene.queue_free();await process_frame;quit(0 if failures==0 else 1)
