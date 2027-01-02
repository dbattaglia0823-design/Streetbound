extends SceneTree
const Session=preload("res://scripts/dev/native_map_edit_session.gd")
const Roads=preload("res://scripts/world/coast_roads.gd")
var failures: Array[String]=[]
func _initialize() -> void:call_deferred("run")
func check(label: String,ok: bool,detail: Variant="") -> void:
	print("%s %s: %s"%["PASS" if ok else "FAIL",label,detail])
	if not ok:failures.append(label)
func pointer(screen: Vector2,pressed: bool) -> InputEventMouseButton:
	var event:=InputEventMouseButton.new()
	event.position=screen;event.button_index=MOUSE_BUTTON_LEFT;event.pressed=pressed
	return event
func wait_for_traffic(editor: Node) -> bool:
	var deadline:=Time.get_ticks_msec()+10000
	while Time.get_ticks_msec()<deadline:
		editor._process(.016)
		if editor.traffic_preview.is_current():return true
		await process_frame
	return false
# Isolated source-only fixture uses the genuine editor picker and
# Select/Edit arbitration. No user map, baked asset or save is edited.
func _road_pick_fixture() -> void:
	var e:=preload("res://scripts/dev/native_world_editor.gd").new()
	e.authoring=Session.new()
	e.source_ready=true
	e.editor_camera=Camera2D.new()
	e.editor_camera.zoom=Vector2.ONE*.168
	e.layer_flags.scenery=false
	e.layer_flags.markers=false
	var mountain:Dictionary={"id":"region-test","biome":"mountain","barrier":true,"drawOrder":-1,"points":[{"x":0.0,"y":0.0},{"x":330.0,"y":0.0},{"x":330.0,"y":250.0},{"x":0.0,"y":250.0}]}
	var underground:Dictionary={"id":"road-test-underground","width":120.0,"roadClass":"local","surface":"asphalt","points":[{"x":30.0,"y":100.0},{"x":300.0,"y":100.0}],"elevation":{"start_layer":-1,"end_layer":-1}}
	var narrow:Dictionary={"id":"road-test-narrow","width":8.0,"roadClass":"local","surface":"asphalt","points":[{"x":30.0,"y":155.0},{"x":300.0,"y":155.0}]}
	var ground:Dictionary={"id":"road-test-ground","width":14.0,"roadClass":"local","surface":"asphalt","points":[{"x":160.0,"y":10.0},{"x":160.0,"y":220.0}]}
	var raised:=ground.duplicate(true);raised.id="road-test-raised";raised.elevation={"start_layer":1,"end_layer":1}
	e.authoring.doc={"roads":[underground],"regions":[mountain],"props":[],"markers":[],"races":[]}
	var interior:=Vector2(110,150)*20.0
	check("wide_underground_road_beats_underlying_mountain_at_16_8_percent",e._selection_hit(interior)==underground.id,e._pick_visible_surface(interior))
	check("automatic_underground_placement_uses_full_width",e._placement_road_level(interior)==-1)
	check("same_wide_road_is_selected_from_visible_outer_edge",e._selection_hit(Vector2(110,159)*20.0)==underground.id)
	check("mountain_remains_selectable_away_from_road",e._selection_hit(Vector2(110,220)*20.0)==mountain.id)
	e.authoring.doc.roads.append(narrow)
	check("paved_footprint_beats_nearer_offroad_centerline",e._selection_hit(interior)==underground.id,e._pick_visible_surface(interior))
	# Genuine overlap uses the visually eligible deck, and selecting an
	# explicit grade always reaches the requested underlying road.
	e.authoring.doc.roads=[underground,ground,raised]
	var crossing:=Vector2(160,100)*20.0
	check("all_objects_prioritizes_visible_raised_deck",e._selection_hit(crossing)==raised.id)
	e.road_selection_layer=0
	check("ground_filter_selects_ground_at_crossing",e._selection_hit(crossing)==ground.id)
	e.road_selection_layer=-1
	check("underground_filter_selects_wide_lower_deck",e._selection_hit(crossing)==underground.id)
	check("explicit_underground_placement_over_surface",e._placement_road_level(crossing)==-1)
	check("road_only_level_does_not_select_terrain",e._selection_hit(Vector2(110,220)*20.0).is_empty())
	e.road_selection_layer=99
	e.authoring.doc.roads=[underground]
	mountain.drawOrder=2
	check("explicit_foreground_terrain_draw_order_respected",e._selection_hit(interior)==mountain.id)
	mountain.drawOrder=-1
	e.layer_flags.roads=false
	check("terrain_selectable_under_road_when_road_layer_hidden",e._selection_hit(interior)==mountain.id)
	e.layer_flags.roads=true
	# Same-grade roads honor authored order rather than center distance.
	narrow.elevation={"start_layer":-1,"end_layer":-1}
	narrow.drawOrder=2
	e.authoring.doc.roads=[underground,narrow]
	check("same_grade_top_draw_order_wins",e._selection_hit(Vector2(110,155)*20.0)==narrow.id)
	e.layer_flags.workspace_excluded={str(narrow.id):true}
	check("workspace_hidden_top_road_does_not_steal_pick",e._selection_hit(Vector2(110,155)*20.0)==underground.id)
	e.editor_camera.free()
	e.free()

func _underground_editor_fixture(world:Node)->void:
	var source:=Session.new()
	check("stacked_meet_source_loads",source.load_source("res://tests/fixtures/underground-meet.world.json"))
	check("waterfall_source_has_independent_underground_level",int(source.prop_at_id("prop-waterfall-underground").get("roadLayer",0))==-1 and source.prop_at_id("prop-waterfall-underground").get("assetCollision","")=="none")
	var car_pos:=Vector2(150,210)
	var path:="Vehicles/Acura/Integra Type R.png"
	var underground:=source.add_project_prop(path,"decorative_vehicle",car_pos,Vector2(2,5),"",[],"solid","Underground preview car",Session.ASSET_SIZE_DEFAULTS_PATH,-1)
	var surface:=source.add_project_prop(path,"decorative_vehicle",car_pos,Vector2(2,5),"",[],"solid","Surface preview car",Session.ASSET_SIZE_DEFAULTS_PATH,0)
	check("actual_decorative_cars_at_same_xy_different_grades",not underground.is_empty() and not surface.is_empty())
	var g:=preload("res://scripts/dev/native_world_editor_gizmos.gd").new()
	g.world=world;g.custom_terrain=true
	root.add_child(g);g.visible=true
	g.set_view(car_pos*20,Vector2(1440,900),.168)
	g.layer_flags["road_selection_layer"]=-1
	g.layer_flags["road_isolation_layer"]=-1
	g.set_draft(source.doc,{}, {},underground)
	await process_frame
	var underground_batch:Node2D
	for batch in g.preview_order_batches:
		if batch.prop_list.any(func(prop:Dictionary)->bool:return str(prop.get("editor_source_id",""))==underground):underground_batch=batch
	var tunnel_z:=preload("res://scripts/world/road_elevation.gd").UNDERGROUND_ROAD_Z+3
	check("placed_vehicle_preview_above_tunnel_and_marker_overlay_above_car",is_instance_valid(underground_batch) and underground_batch.z_index>tunnel_z and g.z_index>underground_batch.z_index and not g.z_as_relative)
	check("isolation_hides_surface_preview_car_not_underground",g.preview_indices.has(underground) and not g.preview_indices.has(surface))
	var e:=preload("res://scripts/dev/native_world_editor.gd").new()
	e.authoring=source;e.source_ready=true;e.gizmos=g;e.world=world
	e.editor_camera=Camera2D.new();e.editor_camera.zoom=Vector2.ONE*.168
	e.road_selection_layer=-1
	check("click_selects_underground_car_not_overlapping_surface_car",e._selection_hit(car_pos*20)==underground)
	check("click_selects_underground_contract_not_overlapping_surface_contract",e._selection_hit(Vector2(120,200)*20)=="marker-underground-contact")
	var selected_ids:=preload("res://scripts/dev/native_editor_multiselect.gd").within_rect(source.doc,Rect2(100,180,80,50),g.layer_flags)
	check("box_select_only_matching_grade",underground in selected_ids and surface not in selected_ids and "marker-underground-contact" in selected_ids and "marker-ground-contact" not in selected_ids,selected_ids)
	var drag:Dictionary={"kind":"prop","id":underground,"from":car_pos*20,"to":(car_pos+Vector2(10,2))*20}
	g.update_prop_drag(drag)
	await process_frame
	check("moving_car_ghost_above_tunnel_and_actual_art",g.drag_scenery.visible and not g.drag_scenery.z_as_relative and g.drag_scenery.z_index>underground_batch.z_index and g.drag_scenery.prop_list[0].p==[160.0,212.0])
	g.set_draft(source.doc,{}, {},underground)
	check("drag_release_restores_static_car_only",not g.drag_scenery.visible and g.preview_scenery.suppressed_preview_id.is_empty())
	g.layer_flags["road_selection_layer"]=0;g.layer_flags["road_isolation_layer"]=0
	g.set_draft(source.doc,{}, {},surface)
	e.road_selection_layer=0
	check("switching_grade_reverses_same_xy_selection_and_visibility",e._selection_hit(car_pos*20)==surface and e._selection_hit(Vector2(120,200)*20)=="marker-ground-contact" and g.preview_indices.has(surface) and not g.preview_indices.has(underground))
	g.layer_flags["road_selection_layer"]=99;g.layer_flags["road_isolation_layer"]=99
	g.set_draft(source.doc,{}, {})
	check("all_levels_restores_both_cars",g.preview_indices.has(surface) and g.preview_indices.has(underground))
	e.editor_camera.free();e.free();g.queue_free()
	await process_frame

func run() -> void:
	_road_pick_fixture()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.runtime/native-editor-audit"))
	var scene: Node=load("res://scenes/world_editor.tscn").instantiate()
	root.add_child(scene)
	var editor=scene.native_world_editor
	editor.recovery_path="res://.runtime/native-editor-audit/recovery-test.json"
	if FileAccess.file_exists(editor.recovery_path):DirAccess.remove_absolute(ProjectSettings.globalize_path(editor.recovery_path))
	for i in 6:await process_frame
	check("actual_standalone_editor_opens",editor.active and editor.source_ready)
	check("eight_meet_assets_discovered_in_dedicated_picker_category",editor.asset_entries.filter(func(row:Dictionary)->bool:return row.get("category","")=="underground_meetup").size()==8)
	check("new_waterfall_discovered_by_native_asset_picker",editor.asset_entries.any(func(row:Dictionary)->bool:return row.get("path","")=="Map Building Assets/Nature/Rock Waterfall.webp" and row.get("collision","")=="none"))
	await _underground_editor_fixture(scene.ground)
	var session=editor.authoring
	var baked_before:=JSON.stringify(scene.ground.data.roads)
	var curve: Array=scene.ground.data.roads[6].points
	var curve_at:=Vector2(curve[curve.size()/2][0],curve[curve.size()/2][1])*20
	check("curved_road_selection_uses_rendered_path",editor._pick_source_road(curve_at).get("id","")=="road-6")
	var road: Dictionary=session.road_at_id("road-0").duplicate(true)
	var line:=Session.road_path(road)
	var at: Vector2=line[line.size()/2]*20.0
	editor.editor_camera.position=at
	editor.editor_camera.force_update_scroll()
	editor._source_click(at)
	check("select_tool_picks_whole_road_body",editor.pending_drag.get("kind","")=="road_move",editor.pending_drag)
	var grab: Vector2=editor.pending_drag.get("grab",at)
	var delta:=Vector2(6,4)*20
	var release_position: Vector2=root.canvas_transform*(grab+delta)
	editor._input(pointer(release_position,false))
	var moved: Dictionary=session.road_at_id("road-0")
	check("drag_release_commits_one_undoable_whole_road_move",Vector2(moved.points[0].x,moved.points[0].y).distance_to(Vector2(road.points[0].x,road.points[0].y)+Vector2(6,4))<.01 and session.history.size()==1)
	check("edited_runtime_road_is_hidden_in_preview",Roads.editor_hidden.has(0))
	var refreshed: bool=await wait_for_traffic(editor)
	check("traffic_preview_dynamically_follows_moved_roads",refreshed and editor.gizmos.network_is_draft and Vector2(editor.traffic_preview.data.roads[0].points[0][0],editor.traffic_preview.data.roads[0].points[0][1]).distance_to(Vector2(moved.points[0].x,moved.points[0].y))<.01)
	check("draft_traffic_keeps_gameplay_graph_unchanged",editor.gizmos.network!=editor.traffic_network and editor.traffic_network.source_road_count==scene.ground.data.roads.size())
	editor._undo()
	check("undo_restores_road_and_clears_old_geometry_mask",JSON.stringify(session.road_at_id("road-0"))==JSON.stringify(road) and not Roads.editor_hidden.has(0))
	check("undo_restores_original_traffic_immediately",editor.gizmos.network==editor.traffic_network and not editor.gizmos.network_is_draft)
	editor._redo();editor._undo()
	editor._source_click(at)
	# Release over the bottom toolbar. _unhandled_input cannot see this event;
	# _input must finish the gesture before the GUI consumes it.
	editor._input(pointer(Vector2(700,root.size.y-75),false))
	check("release_over_toolbar_never_leaves_drag_stuck",editor.pending_drag.is_empty() and session.dirty)
	editor._undo()
	editor._source_click(at)
	var cancel:=InputEventKey.new();cancel.keycode=KEY_ESCAPE;cancel.pressed=true
	editor._input(cancel)
	check("escape_cancels_drag_without_changing_source",editor.pending_drag.is_empty() and not session.dirty)
	var migration:=Session.new()
	check("active_source_loads_for_revision_validation",migration.load_source())
	var original: Dictionary=migration.doc.duplicate(true)
	var asset_id:=migration.add_prop("house",Vector2(550,1040),-1)
	check("scenery_road_level_authored",not asset_id.is_empty() and int(migration.prop_at_id(asset_id).get("roadLayer",0))==-1)
	check("scenery_road_level_override",migration.edit_entity(asset_id,{"roadLayer":0},Vector2(550,1040)) and not migration.prop_at_id(asset_id).has("roadLayer"))
	migration.undo()
	check("scenery_road_level_override_undo",int(migration.prop_at_id(asset_id).get("roadLayer",0))==-1)
	migration.undo()
	var contact:=migration.add_marker(Vector2(550,1040),"contract_contact",-1)
	check("contact_road_level_authored",not contact.is_empty() and int(migration.marker_at_id(contact).properties.get("road_layer",0))==-1)
	migration.undo()
	var job:=migration.create_event_contract("courier",Vector2(550,1040),Vector2(590,1040),Vector2.INF,"",[],[-1,0])
	check("guided_contract_road_levels_authored",not job.is_empty() and int(migration.marker_at_id(str(job.get("id",""))).get("properties",{}).get("road_layer",0))==-1)
	if not job.is_empty():migration.undo()
	var custom_id:=migration.add_road(Vector2(550,1040),Vector2(650,1040))
	var remote:=migration.doc.duplicate(true)
	check("immutable_source_revision_rejects_changed_remote",not custom_id.is_empty() and migration.matches_remote(original) and not migration.matches_remote(remote))
	migration.accepted_remote(remote)
	check("accepted_revision_keeps_stable_authored_ids_and_clean_undo_baseline",migration.matches_remote(remote) and not migration.dirty and not migration.road_at_id(custom_id).is_empty())
	editor._choose_tool("draw_road")
	var count: int=session.doc.roads.size()
	var start:=Vector2(road.points[-1].x,road.points[-1].y)
	for p in [start,start+Vector2(60,50),start+Vector2(120,30)]:editor._source_click(p*20)
	check("drawing_multiple_points_waits_for_finish",session.doc.roads.size()==count and editor.draft_points.size()==3 and not editor.finish_button.disabled)
	editor.road_width.value=14
	editor._finish_shape()
	var added: Dictionary=session.road_at_id(editor.source_id)
	check("finish_creates_curved_road_with_chosen_settings",not added.is_empty() and added.points.size()==3 and is_equal_approx(added.width,14))
	check("inspector_tracks_newly_created_road",editor.details.text.contains(str(added.id)))
	editor._choose_tool("move_prop")
	check("combined_road_selector_replaces_independent_controls",editor.road_preset.visible and not editor.road_surface.visible and not editor.road_class.visible)
	editor._select_road_option(editor.road_preset,"sand")
	editor.road_preset.item_selected.emit(editor.road_preset.selected)
	var sand: Dictionary=session.road_at_id(str(added.id))
	check("sand_preset_changes_class_and_surface_together",sand.surface=="sand" and sand.roadClass=="country" and sand.points==added.points and is_equal_approx(float(sand.width),float(added.width)))
	editor._undo()
	check("road_preset_conversion_is_one_undo_step",session.road_at_id(str(added.id)).surface==added.surface and session.road_at_id(str(added.id)).roadClass==added.roadClass)
	editor.road_lanes.value=4
	refreshed=await wait_for_traffic(editor)
	var lanes_on_new_road: Dictionary={}
	if refreshed:
		for edge in editor.gizmos.network.edges:
			if int(edge.road)==int(str(added.id).trim_prefix("road-")) and not bool(edge.connector):
				lanes_on_new_road["%d,%d"%[int(edge.direction),int(edge.lane)]]=true
	check("new_road_traffic_tracks_live_lane_count",refreshed and lanes_on_new_road.size()==4,lanes_on_new_road)
	editor.road_lanes.value=2
	check("new_roads_can_be_deleted_and_undone",session.delete_entity(str(added.id)) and session.doc.roads.size()==count and session.undo())
	editor._choose_tool("draw_terrain")
	editor.terrain_biome.select(1)
	for p in [Vector2(310,320),Vector2(390,320),Vector2(390,370)]:editor._source_click(p*20)
	editor._finish_shape()
	var ids: Dictionary={}
	for region in session.doc.regions:ids[str(region.id)]=true
	check("terrain_uses_unique_ids_material_and_required_metadata",ids.size()==session.doc.regions.size() and session.doc.regions[-1].biome=="forest" and session.doc.regions[-1].has("elevation"))
	var terrain_id: String=str(session.doc.regions[-1].id)
	var original_region: Dictionary=session.doc.regions[-1].duplicate(true)
	var inside:=Vector2(365,330)*20.0
	check("placed_terrain_selectable_from_interior",
		editor._pick_source_region(inside).get("id","")==terrain_id)
	editor._choose_tool("move_prop")
	editor.source_id=terrain_id
	editor._refresh_authoring()
	check("terrain_size_inspector_is_shown",
		editor.terrain_transforms.visible and
		absf(editor.inspector_terrain_width.value-80.0)<.01 and
		absf(editor.inspector_terrain_height.value-50.0)<.01)
	await process_frame
	check("terrain_expand_control_not_clipped_by_inspector",
		editor.terrain_expand_button.get_global_rect().end.x<=
		editor.inspector_panel.get_global_rect().end.x-5.0 and
		editor.terrain_shrink_button.get_global_rect().position.x>=
		editor.inspector_panel.get_global_rect().position.x+5.0)
	var terrain_history: int=session.history.size()
	editor._resize_selected_region(Vector2(1.2,0.8))
	var changed_region: Dictionary={}
	for region in session.doc.regions:
		if str(region.id)==terrain_id:changed_region=region;break
	check("terrain_resizes_both_axes_and_tracks_undo",
		session.history.size()==terrain_history+1 and
		absf(editor._region_bounds(changed_region).size.x-96.0)<.01 and
		absf(editor._region_bounds(changed_region).size.y-40.0)<.01)
	check("terrain_resize_rejects_out_of_bounds_without_mutating",
		not session.resize_region(terrain_id,999.0,999.0) and
		JSON.stringify(changed_region)==JSON.stringify(session.doc.regions[-1]))
	check("terrain_resize_undo_restores_vertices",
		session.undo() and JSON.stringify(session.doc.regions[-1].points)==JSON.stringify(original_region.points))
	check("terrain_resize_percent_control_starts_at_ten",
		is_equal_approx(editor.inspector_terrain_percent.value,10.0))
	editor.inspector_terrain_percent.value=25.0
	var percent_history: int=session.history.size()
	editor.terrain_expand_button.pressed.emit()
	check("terrain_expand_button_uses_entered_percentage",
		session.history.size()==percent_history+1 and
		absf(editor._region_bounds(session.doc.regions[-1]).size.x-100.0)<0.01 and
		absf(editor._region_bounds(session.doc.regions[-1]).size.y-62.5)<0.01)
	session.undo()
	editor._refresh_authoring()
	editor.inspector_terrain_percent.value=12.5
	editor.terrain_shrink_button.pressed.emit()
	check("terrain_shrink_button_uses_changed_percentage",
		absf(editor._region_bounds(session.doc.regions[-1]).size.x-70.0)<0.01 and
		absf(editor._region_bounds(session.doc.regions[-1]).size.y-43.75)<0.01)
	session.undo()
	editor._refresh_authoring()
	editor.inspector_terrain_percent.value=100.0
	editor.terrain_expand_button.pressed.emit()
	check("terrain_expand_supports_full_hundred_percent",
		absf(editor._region_bounds(session.doc.regions[-1]).size.x-160.0)<0.01 and
		absf(editor._region_bounds(session.doc.regions[-1]).size.y-100.0)<0.01)
	session.undo()
	editor._refresh_authoring()
	var before_invalid_shrink: int=session.history.size()
	editor.terrain_shrink_button.pressed.emit()
	check("terrain_shrink_prevents_collapsing_polygon",
		session.history.size()==before_invalid_shrink and
		JSON.stringify(session.doc.regions[-1].points)==JSON.stringify(original_region.points))
	editor.inspector_terrain_percent.value=12.5
	editor._refresh_authoring()
	check("resize_percentage_persists_between_edits",
		is_equal_approx(editor.inspector_terrain_percent.value,12.5))
	check("terrain_move_preserves_shape",
		session.move_shape("regions",terrain_id,Vector2(12,7)) and
		absf(float(session.doc.regions[-1].points[0].x)-float(original_region.points[0].x)-12.0)<.01)
	session.undo()
	editor._refresh_authoring()
	editor._choose_tool("place_marker")
	# Ordinary markers remain independent; race gates are placed by the
	# unified route tool, and must not create orphan standalone markers.
	var traffic_kind_index: int=-1
	var has_loose_race_gate:=false
	for index in editor.marker_kind.item_count:
		var kind:=str(editor.marker_kind.get_item_metadata(index))
		if kind in ["race_start","checkpoint","finish"]:has_loose_race_gate=true
		if kind=="traffic_spawn":traffic_kind_index=index
	check("generic_marker_menu_excludes_race_gates",not has_loose_race_gate and traffic_kind_index>=0)
	if traffic_kind_index>=0:editor.marker_kind.select(traffic_kind_index)
	editor._source_click(Vector2(1050,1050)*20)
	check("marker_tool_respects_marker_type",session.doc.markers[-1].type=="traffic_spawn")
	editor.marker_editor.dialog.hide()
	var marker_count: int=session.doc.markers.size()
	var race_count: int=session.doc.get("races",[]).size()
	var form=editor.race_editor
	form.begin_route(editor)
	form.title.text="Native linked sprint"
	form.required_level.value=17
	form.mode.select(0)
	form.competition.select(1)
	var route: PackedVector2Array=editor._source_road_path(session.road_at_id(str(added.id)))
	editor._source_click(route[0]*20)
	check("race_start_marker_is_pending",editor.draft_points.size()==1 and session.doc.get("races",[]).size()==race_count)
	form.select_checkpoint_gate(editor)
	editor._source_click(route[route.size()/2]*20)
	check("race_checkpoint_marker_is_pending",editor.draft_points.size()==2)
	form.select_finish_gate(editor)
	editor._source_click(route[-1]*20)
	var linked: Dictionary=session.race_at_id(editor.source_id)
	var linked_ok: bool=not linked.is_empty() and linked.points.size()==3 and session.doc.markers.size()==marker_count and session.doc.get("races",[]).size()==race_count+1
	if linked_ok:
		linked_ok=Session.race_gate_marker(linked,0).type=="race_start" and Session.race_gate_marker(linked,1).properties.race_id==linked.id and Session.race_gate_marker(linked,2).type=="finish"
	check("finish_creates_one_race_with_linked_gates",linked_ok)
	form.dialog.hide()
	if linked_ok:
		editor.source_id=""
		var empty_selection: Array[String]=[]
		editor._set_multi(empty_selection)
		editor._refresh_authoring()
		var middle:=Vector2(linked.points[1].x,linked.points[1].y)*20
		var hit: Dictionary=editor._pick_race_handle(middle)
		check("unselected_checkpoint_resolves_owning_race",hit.get("id","")==linked.id and int(hit.get("index",-1))==1)
	else:check("unselected_checkpoint_resolves_owning_race",false)
	editor._choose_tool("draw_road");editor._source_click(Vector2(1000,1050)*20)
	editor._apply_draft()
	check("unfinished_shape_cannot_be_silently_saved",editor.bridge.phase=="" and editor.authoring_notice.text.contains("Finish or cancel"))
	editor._test_drive()
	check("unfinished_shape_cannot_be_lost_to_test_drive",editor.active and editor.draft_points.size()==1 and editor.authoring_notice.text.contains("Finish or cancel"))
	editor._cancel_gesture()
	check("draft_edits_have_a_recovery_copy",FileAccess.file_exists(editor.recovery_path))
	var dirty_source:=JSON.stringify(session.doc)
	session.doc=session.initial.duplicate(true);session.dirty=false
	editor._restore_recovery()
	check("recovery_restores_unsaved_edits",session.dirty and session._fingerprint(session.doc)==session._fingerprint(JSON.parse_string(dirty_source)))
	editor._choose_tool("place:house");editor.asset_search.grab_focus()
	var camera_before: Vector2=editor.editor_camera.position
	var key:=InputEventKey.new();key.physical_keycode=KEY_W;key.keycode=KEY_W;key.pressed=true
	Input.parse_input_event(key);editor._process(.1)
	var released:=key.duplicate() as InputEventKey
	released.pressed=false;Input.parse_input_event(released)
	check("typing_in_asset_search_does_not_pan_camera",editor.editor_camera.position.is_equal_approx(camera_before))
	editor.asset_search.release_focus()
	var wheel:=InputEventMouseButton.new();wheel.button_index=MOUSE_BUTTON_WHEEL_UP;wheel.pressed=true;wheel.position=Vector2(700,300)
	var under_cursor: Vector2=editor._event_world_position(wheel.position)
	editor._unhandled_input(wheel)
	check("zoom_preserves_world_position_under_cursor",under_cursor.distance_to(editor._event_world_position(wheel.position))<.01)
	check("editing_does_not_mutate_the_playable_archive",JSON.stringify(scene.ground.data.roads)==baked_before)
	# Exercise the same recovered JSON conversion as the actual production POST.
	var recovered: Dictionary=JSON.parse_string(JSON.stringify(session.doc))
	var typed: Dictionary=editor.bridge._python_typed_source(recovered)
	var recovered_level_ok:=false
	for race in typed.get("races",[]):
		if str(race.name)=="Native linked sprint":
			recovered_level_ok=typeof(race.get("required_player_level"))==TYPE_INT and int(race.required_player_level)==17
	check("recovered_race_driver_level_export_is_integer",recovered_level_ok)
	var integer_fields:=["laps","reward_cash","reward_player_xp","reward_car_xp","required_player_level",
		"required_car_level","first_win_reward_cash","first_win_reward_player_xp","first_win_reward_car_xp",
		"race_heat","escape_time_limit","entry_fee","underground_rep_reward","required_underground_rep",
		"multiplayer_reward_cash","multiplayer_reward_player_xp","multiplayer_reward_car_xp","multiplayer_reward_part_chance"]
	var probe: Dictionary={"required_player_level":1.5,"required_car_level":true}
	for race_field in integer_fields:
		if not probe.has(race_field):probe[race_field]=2.0
	var normalized: Dictionary=editor.bridge._python_typed_source({"races":[probe]}).races[0]
	var integers_ok:=true
	for race_field in integer_fields:
		if race_field not in ["required_player_level","required_car_level"]:
			integers_ok=integers_ok and typeof(normalized[race_field])==TYPE_INT and normalized[race_field]==2
	check("all_race_integer_fields_retyped_without_truncating_invalid_data",
		integers_ok and typeof(normalized.required_player_level)==TYPE_FLOAT and normalized.required_player_level==1.5 and
		typeof(normalized.required_car_level)==TYPE_BOOL and typeof(probe.laps)==TYPE_FLOAT)
	var output:=FileAccess.open("res://.runtime/native-editor-audit/source.json",FileAccess.WRITE)
	check("native_editor_bake_fixture_opened",output!=null)
	if output==null:quit(1);return
	output.store_string(JSON.stringify(typed))
	check("native_editor_bake_fixture_written",output.get_error()==OK)
	output.close()
	editor._choose_tool("draw_road");editor._source_click(Vector2(1000,1050)*20)
	editor._discard_draft()
	check("discard_clears_shapes_recovery_and_preview_masks",editor.draft_points.is_empty() and not FileAccess.file_exists(editor.recovery_path) and Roads.editor_hidden.is_empty())
	scene.queue_free();await process_frame
	print("NATIVE EDITOR INTERACTIONS: ","PASS" if failures.is_empty() else "FAIL "+str(failures))
	quit(0 if failures.is_empty() else 1)
