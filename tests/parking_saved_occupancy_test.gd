extends SceneTree
## Real native Map Builder save/reopen of an occupied authored parking bay.
## Optional actual display before/after captures; all writes private profile.
const Pub=preload("res://scripts/world/world_publication.gd")
const Access=preload("res://scripts/world/parking_access.gd")
const Session=preload("res://scripts/dev/native_map_edit_session.gd")
const Library=preload("res://scripts/dev/native_map_library.gd")
var failures:=0
var editor:Node
class BakedWorld extends MorrowCoast:
	var fixture:Dictionary
	func _ready()->void:
		_initialize_archive(fixture,true,false)
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->bool:
	print("PASS " if ok else "FAIL ",label," ",detail)
	if not ok:failures+=1
	return ok
func frames(n:int)->void:
	for i in n:await process_frame
func lot_instance(id:String)->Dictionary:
	var g:Node=editor.gizmos
	return g.preview_scenery.prop_list[int(g.preview_indices[id])]
func capture(label:String,at:Vector2)->void:
	var folder:=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
	if folder.is_empty() or DisplayServer.get_name()=="headless":return
	editor.editor_camera.zoom=Vector2.ONE*.64
	editor.editor_camera.global_position=at*20.0
	editor._position_camera_canvas();editor._update_view(true)
	await frames(30);await RenderingServer.frame_post_draw
	check("native_capture_"+label,root.get_texture().get_image().save_png(folder.path_join(label+".png"))==OK)
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").replace("\\","/").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().replace("\\","/").simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	var pointer:=FileAccess.get_sha256(Pub.MANIFEST)
	var args:=OS.get_cmdline_user_args()
	if "--archive" in args:
		await run_baked(args[args.find("--archive")+1],pointer)
		return
	var source_sha:=FileAccess.get_sha256("res://map-editor/maps/haven-reach.world.json")
	OS.set_environment("STREETBOUND_MAP_LIBRARY","user://occupied-parking-qa")
	OS.set_environment("STREETBOUND_EDITOR_RECOVERY_PATH","user://occupied-parking-recovery.json")
	root.size=Vector2i(1440,900)
	var scene:Node=load("res://scenes/world_editor.tscn").instantiate();root.add_child(scene);await frames(18)
	editor=scene.native_world_editor
	if not check("actual_haven_catalog_open",editor.map_switcher.open_catalog(editor,"haven-reach.world.json")):quit(1);return
	await frames(18)
	var lot_id:="prop-hr-2797"
	var lot:=lot_instance(lot_id)
	var before:=Access.stall_layout(lot)
	var center:=Access.v(lot.p);var angle:=float(lot.angle)
	var bay:Dictionary={}
	for candidate in before:
		if int(candidate.column)==0:
			bay=candidate;break
	if not check("actual_existing_painted_bay",not bay.is_empty(),before.size()):quit(1);return
	var car_m:Vector2=center+Vector2(bay.head).lerp(Vector2(bay.open),.5).rotated(angle)
	var bay_m:=car_m
	var entrance:bool="--entrance" in args
	if entrance:
		car_m=center+Access.v(lot.road_access.entry).lerp(Access.v(lot.road_access.road),.5).rotated(angle)
	var turn:=rad_to_deg(Vector2.UP.angle_to((Vector2(bay.head)-Vector2(bay.open)).rotated(angle).normalized()))
	await capture("empty",center)
	var art_before:int=editor.gizmos.scenery_instances_rebuilt
	# Place the same unscaled catalog dimensions used by the actual palette.
	# Player-car display_size_px already applies its own driving scale;
	# passing it as a base would scale the fixture twice and span three
	# parking bays even though a normal scenery placement fits one.
	var asset:Dictionary={}
	for candidate in editor.asset_entries:
		if str(candidate.get("path",""))=="Vehicles/Acura/Integra.png":
			asset=candidate;break
	if not check("actual_scenery_palette_vehicle",not asset.is_empty() and asset.get("world_size",[]).size()==2):quit(1);return
	var size:=Access.v(asset.world_size)
	var id:String=editor.authoring.add_project_prop(str(asset.path),str(asset.kind),car_m,size,str(asset.project_id),asset.region,str(asset.collision),"Occupied QA car")
	if not check("real_editor_vehicle_placed",not id.is_empty() and editor.authoring.edit_entity(id,{"rotation":turn},car_m)):quit(1);return
	var car:Dictionary=editor.authoring.prop_at_id(id)
	check("normal_palette_placement_uses_current_vehicle_scales",Access.v(car.assetSize).is_equal_approx(size)
		and is_equal_approx(float(car.get("scale",0)),Session.DEFAULT_VEHICLE_SCENERY_SCALE)
		and is_equal_approx(float(car.get("scaleX",0)),Session.DEFAULT_VEHICLE_SCENERY_WIDTH_SCALE))
	editor._refresh_authoring();await frames(10)
	check("real_occupying_car_has_physical_preview_shape",not editor.gizmos._collision_shapes.get(id,[]).is_empty())
	var placed:=Access.stall_layout(lot_instance(lot_id))
	if not "--baseline" in OS.get_cmdline_user_args():check("parked_vehicle_does_not_rebuild_unrelated_lot_instances",editor.gizmos.scenery_instances_rebuilt==art_before+1 and is_same(lot,lot_instance(lot_id)))
	var filename:String=editor.map_switcher.current_file
	if not check("native_save",editor.map_switcher.save_current(editor,false)):quit(1);return
	# A fresh editor scene cannot reuse the previous native lot paint cache.
	scene.queue_free();await frames(6)
	scene=load("res://scenes/world_editor.tscn").instantiate();root.add_child(scene);await frames(18)
	editor=scene.native_world_editor
	if not check("fresh_native_reopen",editor.map_switcher.open_saved(editor,filename)):quit(1);return
	await frames(18)
	var reopened:=Access.stall_layout(lot_instance(lot_id))
	var baseline:bool="--baseline" in OS.get_cmdline_user_args()
	check("old_saved_occupancy_failure_reproduced" if baseline else "saved_vehicle_preserves_all_exact_bays",reopened.size()<before.size() if baseline else before==placed and before==reopened,[before.size(),placed.size(),reopened.size()])
	check("vehicle_persists_as_real_solid",not editor.authoring.prop_at_id(id).is_empty() and not editor.gizmos._collision_shapes.get(id,[]).is_empty())
	await capture("occupied-reopened",center)
	if entrance:
		editor.source_id=lot_id;editor._refresh_authoring();await frames(8)
		var advisory_baseline:bool="--advisory-baseline" in args
		var message:String=editor.inspector_parking_access.text
		check("old_false_clear_entrance" if advisory_baseline else "saved_vehicle_entrance_warns",not message.to_lower().contains("vehicle overlaps the entrance") if advisory_baseline else message.to_lower().contains("vehicle overlaps the entrance"),message)
		if not advisory_baseline:check("marked_bays_label_not_false_clear",message.contains("24 full-size marked bays") and not message.contains("clear bays"),message)
		var saved_source:String=ProjectSettings.globalize_path(Library.folder().path_join(filename))
		print("BLOCKED ENTRANCE SOURCE ",saved_source," LOT ",lot_id," CAR ",id)
		if not advisory_baseline:
			check("real_disable_vehicle_collision",editor.authoring.edit_entity(id,{"collisionEnabled":false},car_m))
			editor.source_id=lot_id;editor._refresh_authoring();await frames(8)
			check("noncolliding_vehicle_does_not_warn",not editor.inspector_parking_access.text.to_lower().contains("vehicle overlaps the entrance") and editor.gizmos._collision_shapes.get(id,[]).is_empty(),editor.inspector_parking_access.text)
			check("real_restore_vehicle_collision",editor.authoring.edit_entity(id,{"collisionEnabled":true},car_m))
		check("real_editor_move_car_into_bay",editor.authoring.edit_entity(id,{"rotation":turn},bay_m))
		editor.source_id=lot_id;editor._refresh_authoring();await frames(8)
		message=editor.inspector_parking_access.text
		check("moved_vehicle_entrance_clear",not message.to_lower().contains("vehicle overlaps the entrance"),message)
		if not advisory_baseline:
			check("moved_vehicle_counts_occupied_bay",message.contains("1 occupied by authored vehicles"),message)
			# A deliberately widened car really blocks adjacent bays. The
			# advisory must still count overlapping physical footprints;
			# do not "fix" normal placement by counting only car centers.
			var normal_width:float=float(editor.authoring.prop_at_id(id).scaleX)
			check("real_editor_widen_car",editor.authoring.edit_entity(id,{"scaleX":2.2},bay_m))
			editor.source_id=lot_id;editor._refresh_authoring();await frames(8)
			message=editor.inspector_parking_access.text
			check("oversize_vehicle_counts_multiple_bays",message.contains("3 occupied by authored vehicles"),message)
			check("oversize_vehicle_preserves_all_exact_bays",Access.stall_layout(lot_instance(lot_id))==reopened)
			check("restore_normal_vehicle_width",editor.authoring.edit_entity(id,{"scaleX":normal_width},bay_m))
			editor.source_id=lot_id;editor._refresh_authoring();await frames(8)
			check("restored_width_counts_one_bay",editor.inspector_parking_access.text.contains("1 occupied by authored vehicles"),editor.inspector_parking_access.text)
		check("entrance_and_occupied_bay_exact_paint",Access.stall_layout(lot_instance(lot_id))==reopened)
	if entrance and not baseline:
		var barrier:String=editor.authoring.add_project_prop("Map Building Assets/Buildings/City Buildings/Office1.png","building",car_m,Vector2(4,4),"",[],"solid","Fixed entrance blocker QA")
		editor.source_id=lot_id;editor._refresh_authoring();await frames(8)
		check("fixed_structure_entrance_still_warns",not barrier.is_empty() and editor.inspector_parking_access.text.to_lower().contains("solid scenery overlaps the entrance"),editor.inspector_parking_access.text)
		editor._undo();await frames(8)
		check("undo_fixed_entrance_restores_exact_paint",Access.stall_layout(lot_instance(lot_id))==reopened)
	if not baseline:
		var fixed_bay:Dictionary={}
		for candidate in reopened:
			if candidate.row!=bay.row and candidate.column==bay.column:fixed_bay=candidate;break
		if not fixed_bay.is_empty():
			var at:=center+Vector2(fixed_bay.head).lerp(Vector2(fixed_bay.open),.5).rotated(angle)
			var fixed:String=editor.authoring.add_project_prop("Map Building Assets/Buildings/City Buildings/Office1.png","building",at,Vector2(4,4),"",[],"solid","Fixed blocker QA")
			editor._refresh_authoring();await frames(8)
			check("live_fixed_structure_excludes_bay",not fixed.is_empty() and Access.stall_layout(lot_instance(lot_id)).size()<reopened.size())
			editor._undo();check("undo_fixed_structure_restores_exact_stalls",Access.stall_layout(lot_instance(lot_id))==reopened)
	print("SAVED PRIVATE SOURCE ",ProjectSettings.globalize_path(Library.folder().path_join(filename))," LOT ",lot_id," CAR ",id)
	check("immutable_catalog_and_normal_play_pointer",pointer==FileAccess.get_sha256(Pub.MANIFEST) and source_sha==FileAccess.get_sha256("res://map-editor/maps/haven-reach.world.json"))
	print("PARKING SAVED OCCUPANCY: ","PASS" if failures==0 else "FAIL")
	quit(0 if failures==0 else 1)

func run_baked(path:String,pointer:String)->void:
	var world:=BakedWorld.new()
	world.fixture=JSON.parse_string(FileAccess.get_file_as_string(path));root.add_child(world)
	if not check("actual_baked_test_drive_initializes",world.initialization_complete):quit(1);return
	var car:Dictionary={};var lot:Dictionary={}
	for prop in world.data.props:
		if str(prop.get("authoring_id",""))=="prop-native-1":car=prop
		elif str(prop.get("authoring_id",""))=="prop-hr-2797":lot=prop
	if not check("saved_baked_vehicle_and_lot_exist",not car.is_empty() and not lot.is_empty() and bool(car.solid)):quit(1);return
	var at:=Access.v(car.p)*20.0
	world.stream_at(at)
	for tick in 30:await physics_frame
	var shape_hit:=false
	for chunk in world.chunks.values():
		if not is_instance_valid(chunk) or not is_instance_valid(chunk.collider_body):continue
		var query:=PhysicsPointQueryParameters2D.new();query.position=at;query.collision_mask=1
		var hits:=world.get_world_2d().direct_space_state.intersect_point(query,32)
		for hit in hits:
			if hit.collider!=chunk.collider_body:continue
			var owner:Node=chunk.collider_body.shape_owner_get_owner(chunk.collider_body.shape_find_owner(int(hit.shape)))
			if is_instance_valid(owner) and str(owner.get_meta("editor_prop_key","")).contains("prop-native-1"):shape_hit=true
	check("baked_occupying_vehicle_remains_real_solid",shape_hit)
	if "--entrance" in OS.get_cmdline_user_args():
		var local:Vector2=(Access.v(car.p)-Access.v(lot.p)).rotated(-float(lot.angle))
		check("baked_solid_vehicle_is_inside_real_entrance",Geometry2D.is_point_in_polygon(local,Access.polygon(lot)))
	var bays:=Access.stall_layout(lot)
	var previous:bool=bool(car.get("editor_collision_enabled",car.solid))
	car.editor_collision_enabled=false
	var clean:=lot.duplicate(true);clean.stall_blockers=Access.archive_blockers(lot,world.data)
	car.editor_collision_enabled=previous
	check("actual_baked_occupancy_retains_exact_paint",not bays.is_empty() and bays==Access.stall_layout(clean),bays.size())
	check("bake_normal_play_pointer_untouched",pointer==FileAccess.get_sha256(Pub.MANIFEST))
	print("PARKING SAVED OCCUPANCY BAKE: ","PASS" if failures==0 else "FAIL")
	quit(0 if failures==0 else 1)
