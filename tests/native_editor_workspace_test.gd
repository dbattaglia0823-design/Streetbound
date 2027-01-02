extends SceneTree
## Exercise the real standalone workspace and F6 workspace at both map LODs.
const Native=preload("res://scripts/dev/native_world_editor.gd")
var failures: Array[String]=[]
func _initialize() -> void:call_deferred("run")
func check(label: String,ok: bool,detail: Variant="") -> void:
	print("%s %s: %s"%["PASS" if ok else "FAIL",label,detail])
	if not ok:failures.append(label)

func gpu_overview(e) -> void:
	if DisplayServer.get_name()=="headless":return
	await process_frame;await RenderingServer.frame_post_draw
	var overview=e.overview_renderer
	var image: Image=overview.viewport.get_texture().get_image()
	var opaque:=0
	for y in range(16,image.get_height(),64):
		for x in range(16,image.get_width(),64):
			if image.get_pixel(x,y).a>.95:opaque+=1
	check("gpu_overview_contains_opaque_world_across_entire_texture",opaque>float(image.get_width()*image.get_height())/(64*64)*.90,opaque)
	e._set_layer(false,"roads")
	await process_frame;await RenderingServer.frame_post_draw
	var hidden: Image=overview.viewport.get_texture().get_image()
	var changed:=0
	var samples:=0
	for i in range(0,e.world.data.segments.size(),31):
		var segment: Dictionary=e.world.data.segments[i]
		var pos: Vector2=(Vector2(segment.a[0],segment.a[1])+Vector2(segment.b[0],segment.b[1]))*.5
		var pixel: Vector2i=Vector2i(pos/overview.extent_m*Vector2(image.get_size()))
		pixel=pixel.clamp(Vector2i.ZERO,image.get_size()-Vector2i.ONE)
		var a:=image.get_pixelv(pixel);var b:=hidden.get_pixelv(pixel)
		if absf(a.r-b.r)+absf(a.g-b.g)+absf(a.b-b.b)>.04:changed+=1
		samples+=1
	check("gpu_overview_draws_roads_at_authored_world_positions",changed>samples*.40,[changed,samples])
	e._set_layer(true,"roads")
	await process_frame;await RenderingServer.frame_post_draw
func check_facade() -> void:
	var session:=preload("res://scripts/dev/native_map_edit_session.gd").new()
	var fixture:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/breakwater.world.json"))
	session.doc=fixture
	var source:="Map Building Assets/Buildings/City Buildings/Crown and Chip Casino.webp"
	var identity:=session.add_project_prop(source,"building",Vector2(365,280),Vector2(36,26))
	check("place_legacy_building",not identity.is_empty(),session.last_error)
	if identity.is_empty():return
	var ids:Array[String]=[identity]
	var old:Dictionary=session.doc.props[-1].duplicate(true)
	var skin:={"kind":"building","path":"Map Building Assets/Buildings/Breakwater/Mariner Casino.webp"}
	check("apply_facade_keeps_collision_source",session.replace_facade(ids,skin) and session.doc.props[-1].get("facadePath")==skin.path and session.doc.props[-1].assetPath==source,session.last_error)
	check("facade_undo_reverts_to_original",session.undo() and session.doc.props[-1]==old)
	check("facade_redo_and_restore",session.redo() and session.replace_facade(ids,{}) and session.doc.props[-1]==old)
	check("reject_incompatible_house_facade",not session.replace_facade(ids,{"kind":"house","path":"Map Building Assets/Buildings/Breakwater/Quay House.webp"}) and session.doc.props[-1]==old)

	var cargo:="Map Building Assets/Industrial Cargo/Pallets.png"
	var replacement:={"kind":"industrial_prop","path":"Map Building Assets/Industrial Cargo/Skyline/Freight Pallets.webp"}
	var crate:=session.add_project_prop(cargo,"industrial_prop",Vector2(355,260),Vector2(2,2))
	ids.assign([crate])
	var original:Dictionary=session.doc.props[-1].duplicate(true)
	check("skyline_cargo_keeps_original",not crate.is_empty() and session.replace_facade(ids,replacement) and session.doc.props[-1].get("facadePath")==replacement.path and session.doc.props[-1].assetPath==cargo,session.last_error)
	check("skyline_cargo_undo",session.undo() and session.doc.props[-1]==original)
	check("skyline_rejects_building_on_cargo",not session.replace_facade(ids,skin))

func run() -> void:
	check_facade()
	var world_hash:=FileAccess.get_sha256("res://worlds/published/world-8cc1cb9d88a1457b9b53.world.json")
	var source_hash:=FileAccess.get_sha256("res://worlds/published/source-8cc1cb9d88a1457b9b53.world.json")
	OS.set_environment("STREETBOUND_EDITOR_RECOVERY_PATH","res://.runtime/editor-workspace-recovery.json")
	var scene: Node=load("res://scenes/world_editor.tscn").instantiate();root.add_child(scene)
	for i in 6:await process_frame
	var e=scene.native_world_editor
	check("browser_style_workspace_opens",e.active and e.source_ready and e.mode_buttons.size()==6 and e.mode_buttons.has("move_prop") and e.root_ui.find_child("SelectionToolsMenu",true,false)!=null and e.root_ui.find_child("DrawToolsMenu",true,false)!=null)
	# Transform spinner arrows must be coarse on left click and precise on
	# right click, while keeping fractional text entry and disabled controls.
	var arrows_script=preload("res://scripts/dev/native_transform_arrows.gd")
	var transform_fields: Array[SpinBox]=[e.inspector_x,e.inspector_y,e.inspector_rotation,
		e.inspector_scale,e.inspector_scale_x,e.inspector_scale_y]
	var all_have_arrow_targets:=true
	var coarse_and_fine:=true
	for spin in transform_fields:
		all_have_arrow_targets=all_have_arrow_targets and spin.has_node("TransformArrowHitArea")
		# Without a selected object, the inspector is intentionally read-only.
		# Test the arrow behavior with editability enabled explicitly.
		spin.editable=true
		spin.value=2.25
		arrows_script.nudge(spin,MOUSE_BUTTON_LEFT,true)
		coarse_and_fine=coarse_and_fine and is_equal_approx(spin.value,3.25)
		arrows_script.nudge(spin,MOUSE_BUTTON_RIGHT,false)
		coarse_and_fine=coarse_and_fine and is_equal_approx(spin.value,3.15)
	check("all_transform_fields_have_mouse_arrow_targets",all_have_arrow_targets)
	check("left_arrow_one_right_arrow_point_one_for_position_size_and_rotation",coarse_and_fine)
	var x_spin: SpinBox=e.inspector_x
	var hit: Control=x_spin.get_node("TransformArrowHitArea") as Control
	x_spin.value=100.0
	var pointer_up:=InputEventMouseButton.new()
	pointer_up.button_index=MOUSE_BUTTON_LEFT;pointer_up.pressed=true
	pointer_up.position=Vector2(5,hit.size.y*.25)
	hit.gui_input.emit(pointer_up)
	check("arrow_ui_left_click_increases_position_by_one",is_equal_approx(x_spin.value,101.0))
	var pointer_down:=InputEventMouseButton.new()
	pointer_down.button_index=MOUSE_BUTTON_RIGHT;pointer_down.pressed=true
	pointer_down.position=Vector2(5,hit.size.y*.75)
	hit.gui_input.emit(pointer_down)
	check("arrow_ui_right_click_decreases_position_by_point_one",is_equal_approx(x_spin.value,100.9))
	x_spin.editable=false
	arrows_script.nudge(x_spin,MOUSE_BUTTON_LEFT,true)
	check("read_only_transform_arrow_does_not_change_value",is_equal_approx(x_spin.value,100.9))
	x_spin.editable=true
	e._refresh_inspector()
	check("settings_inspector_and_map_have_separate_space",e.settings_panel.get_rect().end.x<=e.canvas_rect.position.x and e.canvas_rect.end.x<=e.inspector_panel.position.x and e.canvas_bar.get_rect().end.y<=e.canvas_rect.position.y)
	check("editor_history_and_draft_actions_share_map_header",
		e.root_ui.get_node("BuilderHeader").is_ancestor_of(e.map_switcher.selector) and e.root_ui.get_node("BuilderHeader").is_ancestor_of(e.canvas_undo) and e.root_ui.get_node("BuilderHeader").is_ancestor_of(e.finish_button) and
		e.inspector_panel.size.x>=330.0 and
		e.canvas_rect.end.x<=e.inspector_panel.position.x)
	check("all_editor_panels_stay_within_viewport",
		e.inspector_panel.get_rect().end.x<=get_root().get_visible_rect().size.x+0.01 and
		e.settings_panel.get_rect().position.x>=0.0,
		{"inspector_end":e.inspector_panel.get_rect().end.x,
		 "inspector_width":e.inspector_panel.size.x,
		 "inspector_min":e.inspector_panel.get_combined_minimum_size(),
		 "viewport_width":get_root().get_visible_rect().size.x,
		 "inspector_scroll_min":e.inspector_panel.get_child(0).get_combined_minimum_size()})
	check("library_is_integrated_with_tool_settings",e.settings_panel.is_ancestor_of(e.asset_dock))
	check("tool_and_world_settings_are_separate_tabs",
		e.settings_panel.find_child("ToolAndWorldTabs",true,false) is TabContainer)
	check("inspector_layers_objects_are_separate_tabs",
		e.inspector_tabs.get_tab_count()==3 and e.inspector_tabs.get_tab_title(0)=="Inspector"
		and e.inspector_tabs.get_tab_title(1)=="Layers" and e.inspector_tabs.get_tab_title(2)=="Objects")
	for tool in ["draw_road","draw_terrain","place:house","place_marker","pan","draw_sidewalk",
			"draw_guardrail","place_circle_road","draw_race","move_prop"]:
		e._choose_tool(tool)
		check("tool_"+tool,e.tool_name==tool and e.settings_panel.visible and e.inspector_panel.visible)
		check("context_only_"+tool,
			e.road_settings.visible==(tool in ["draw_road","place_circle_road"])
			and e.terrain_settings.visible==(tool=="draw_terrain")
			and e.marker_settings.visible==(tool=="place_marker")
			and e.asset_dock.visible==(tool=="place:house")
			and e.sidewalk_settings.visible==(tool=="draw_sidewalk")
			and e.guardrail_settings.visible==(tool=="draw_guardrail")
			and e.race_settings.visible==(tool=="draw_race"))
		check("empty_inspector_"+tool,not e.selection_fields.visible and not e.prop_transforms.visible)
	check("empty_selection_hides_object_actions",not e.edit_actions.visible)
	# Real popup: switching modes changes visibility immediately, does not
	# activate brushes or alter the draft, and preserves each input value.
	var landscape_before:=JSON.stringify(e.authoring.doc)
	var previous_tool: String=e.tool_name
	e._open_landscape()
	var expected_fields: Dictionary={
		"raise":["radius","amount"],"lower":["radius","amount"],
		"smooth":["radius","amount"],"flatten":["radius","amount","level"],
		"paint":["radius","biome"],"vegetation":["radius","vegetation","density","seed"],
		"grade selected road":["radius","level"],"river":["river_width","bank","depth"],
		"import heightmap":["import_min","import_max"]
	}
	e.landscape_fields.river_width.value=48
	for i in e.landscape_mode.item_count:
		e.landscape_mode.select(i)
		e.landscape_mode.item_selected.emit(i)
		var mode: String=str(e.landscape_mode.get_item_metadata(i))
		var visible_fields: Array=[]
		for field in e.landscape_fields:
			if e.landscape_fields[field].visible:visible_fields.append(field)
		var relevant: Array=expected_fields[mode].duplicate()
		relevant.sort();visible_fields.sort()
		var collected: Dictionary=e._collect_landscape()
		collected.erase("mode")
		var collected_keys: Array=collected.keys()
		collected_keys.sort()
		check("landscape_only_relevant_fields_"+mode,visible_fields==relevant and collected_keys==relevant)
		if mode in ["raise","lower","smooth","flatten"]:
			check("landscape_amount_label_"+mode,str(e.landscape_fields.amount.prefix).begins_with("Height change" if mode in ["raise","lower"] else "Strength"))
		if mode=="river":check("landscape_retains_river_width",float(collected.river_width)==48.0)
		if mode=="import heightmap":check("heightmap_has_dedicated_action",e.landscape_dialog.ok_button_text=="Choose heightmap...")
	e.landscape_dialog.hide()
	check("landscape_switching_does_not_edit_or_activate",JSON.stringify(e.authoring.doc)==landscape_before and e.tool_name==previous_tool)
	check("creation_panels_start_in_tool_settings",e.road_settings.get_parent()==e.tool_options and e.terrain_settings.get_parent()==e.tool_options and e.marker_settings.get_parent()==e.tool_options and e.race_settings.get_parent()==e.tool_options)
	e.source_id="road-0";e.source_anchor=-1;e._refresh_authoring()
	check("selected_road_only_exposes_road_settings",e.road_settings.visible and
		not e.terrain_settings.visible and not e.race_settings.visible and e.selection_fields.visible
		and e.point_picker.visible and not e.prop_transforms.visible)
	var original_road: Dictionary=e.authoring.road_at_id("road-0").duplicate(true)
	check("placed_road_has_visible_type_selector",e.inspector_road_type_fields.visible)
	check("selected_road_has_one_inspector_editor",e.inspector_context_fields.is_ancestor_of(e.road_settings) and e.inspector_panel.is_ancestor_of(e.road_preset) and not e.settings_panel.is_ancestor_of(e.road_settings) and e.inspector_road_type==e.road_preset)
	var track_index := -1
	for i in e.inspector_road_type.item_count:
		if str(e.inspector_road_type.get_item_metadata(i))=="track":track_index=i;break
	check("track_option_available",track_index>=0)
	if track_index<0:
		quit(1);return
	e._change_inspector_road_type(track_index)
	var converted: Dictionary=e.authoring.road_at_id("road-0")
	check("existing_road_converts_to_track_without_geometry_changes",
		converted.roadClass=="track" and converted.surface=="track"
		and converted.points==original_road.points and converted.width==original_road.width
		and converted.lanes==original_road.lanes)
	check("road_type_controls_remain_synchronized",str(e.road_class.get_item_metadata(e.road_class.selected))=="track" and str(e.inspector_road_type.get_item_metadata(e.inspector_road_type.selected))=="track")
	e._change_inspector_road_type(0)
	check("track_can_be_converted_back_to_city",
		e.authoring.road_at_id("road-0").roadClass=="city" and e.authoring.road_at_id("road-0").surface=="asphalt")
	e._undo();e._undo()
	check("road_type_changes_are_undoable",e.authoring.road_at_id("road-0")==original_road)
	var source_before:=JSON.stringify(e.authoring.doc)
	e._choose_tool("draw_road")
	check("drawing_restores_same_road_editor_to_tool_sidebar",e.road_settings.get_parent()==e.tool_options and e.road_preset==e.inspector_road_type and e.road_settings.visible)
	check("switching_panel_context_does_not_modify_map",JSON.stringify(e.authoring.doc)==source_before)
	e._choose_tool("move_prop")
	if not e.authoring.doc.regions.is_empty():
		e.source_id=str(e.authoring.doc.regions[0].id);e._refresh_authoring()
		check("selected_terrain_material_in_inspector",e.inspector_context_fields.is_ancestor_of(e.terrain_settings) and e.terrain_settings.visible and not e.terrain_creation_actions.visible)
	if not e.authoring.doc.markers.is_empty():
		e.source_id=str(e.authoring.doc.markers[0].id);e._refresh_authoring()
		check("selected_marker_settings_in_inspector",e.inspector_context_fields.is_ancestor_of(e.marker_settings) and e.marker_settings.visible and not e.marker_kind.visible)
	var temporary_race := false
	var authored_races: Array = e.authoring.doc.get("races",[])
	if authored_races.is_empty():
		e.open_event_browser()
		check("event_browser_handles_map_without_authored_races",e.event_lists.races.item_count==0)
		var route: Array[Vector2] = [Vector2(100,100),Vector2(300,100)]
		var fixture: String = e.authoring.save_race(route,{"name":"Workspace regression race","mode":"sprint","laps":1,"reward_cash":500,"reward_player_xp":200,"reward_car_xp":100,"category":"street","difficulty":"amateur","repeatable":true,"required_player_level":1,"required_car_level":1,"prerequisite_races":[],"required_vehicle_ids":[]})
		temporary_race = not fixture.is_empty()
		check("race_fixture_created_in_draft_only",temporary_race)
		authored_races = e.authoring.doc.get("races",[])
	if not authored_races.is_empty():
		e.source_id=str(authored_races[0].id);e._refresh_authoring()
		check("selected_race_settings_in_inspector_without_duplicate_name",e.inspector_context_fields.is_ancestor_of(e.race_settings) and e.race_settings.visible and not e.inspector_name_fields.visible and not e.add_point_button.visible)
	e.open_event_browser()
	check("events_tab_lists_races_and_contracts",e.settings_tabs.current_tab==2 and e.event_lists.races.item_count==authored_races.size() and e.event_lists.contracts.item_count==preload("res://scripts/dev/native_editor_workspace.gd").event_entries(e.authoring.doc,"contracts").size())
	if e.event_lists.races.item_count>0:
		var entry: Dictionary=e.event_lists.races.get_item_metadata(0)
		var race: Dictionary=e.authoring.race_at_id(str(entry.id))
		e._event_selected(0,"races")
		check("event_race_focuses_start",e.source_id==entry.id and e.editor_camera.global_position.is_equal_approx(Vector2(race.points[0].x,race.points[0].y)*e.PPM))
	if temporary_race:
		e._undo()
		e._refresh_event_browser(true)
		check("temporary_race_undo_restores_empty_browser",e.event_lists.races.item_count==0)
	e.event_tabs.current_tab=2
	e._refresh_event_browser(true)
	var garage_count: int=e.authoring.doc.markers.filter(func(m: Dictionary):return str(m.type)=="garage").size()
	check("garage_browser_lists_all_authored_garages",e.event_lists.garages.item_count==garage_count)
	if garage_count>0:
		var garage_entry: Dictionary=e.event_lists.garages.get_item_metadata(0)
		var garage_marker: Dictionary=e.authoring.marker_at_id(str(garage_entry.id))
		e._event_selected(0,"garages")
		check("garage_browser_focuses_marker",e.source_id==garage_entry.id and e.editor_camera.global_position.is_equal_approx(Vector2(garage_marker.x,garage_marker.y)*e.PPM))
	e.event_tabs.current_tab=0
	var before_events: String=JSON.stringify(e.authoring.doc)
	var bad: Dictionary=e.authoring.create_event_contract("robbery",Vector2(200,200),Vector2(-10,-10),Vector2(400,400))
	check("invalid_event_placement_is_atomic",bad.is_empty() and JSON.stringify(e.authoring.doc)==before_events)
	var created: Dictionary=e.authoring.create_event_contract("robbery",Vector2(200,200),Vector2(200,200),Vector2(200,200))
	check("guided_event_creates_linked_contact_job",not created.is_empty())
	if not created.is_empty():
		var job: Dictionary=e.authoring.marker_at_id(str(created.id)).properties.offers[0]
		check("overlap_distinct_objective_ids",str(job.destination_marker_id)!=str(job.robbery_marker_id) and str(job.destination_marker_id)!=str(created.id) and str(job.robbery_marker_id)!=str(created.id))
		check("guided_event_creates_both_objective_markers",not e.authoring.marker_at_id(str(job.destination_marker_id)).is_empty() and not e.authoring.marker_at_id(str(job.robbery_marker_id)).is_empty())
		var extra: String=e.authoring.place_contract_objective(str(created.id),str(created.offer_id),"robbery_target",Vector2(200,200))
		check("event_add_robbery_location_links_without_manual_picker",not extra.is_empty() and e.authoring.marker_at_id(str(created.id)).properties.offers[0].robbery_marker_ids.has(extra))
		if not extra.is_empty():e._undo()
		# Select one objective by its stable ID, then drag it without picking
		# the equally positioned contact or other linked objective.
		e._event_focus(str(job.destination_marker_id))
		check("overlap_exact_selection_picks_linked_objective",str(e._pick_source_marker(Vector2(200,200)*e.PPM).get("id",""))==str(job.destination_marker_id))
		check("overlap_can_move_one_objective",e.authoring.move_shape("markers",str(job.destination_marker_id),Vector2(1,0)) and float(e.authoring.marker_at_id(str(created.id)).x)==200.0)
		e._undo()
		var copied:Dictionary=e.authoring.duplicate_event(str(created.id),str(created.offer_id))
		check("overlap_can_duplicate_linked_job",not copied.is_empty() and copied.offer_id!=created.offer_id)
		if not copied.is_empty():e._undo()
		e._undo()
		check("event_undo_removes_linked_markers_and_job",JSON.stringify(e.authoring.doc)==before_events)
	e._choose_tool("pan")
	check("pan_hides_previous_road_settings",not e.road_settings.visible and not e.selection_fields.visible)
	e._choose_tool("move_prop")
	e._set_layer(false,"roads")
	check("hidden_road_layer_hides_road_debug_controls",not e.road_layer_settings.visible)
	e._set_layer(true,"roads")
	check("enabled_road_layer_restores_road_debug_controls",e.road_layer_settings.visible)
	e.marker_editor.type_input.select(e.marker_editor.type_input.item_count-1)
	e.marker_editor._refresh_type_fields()
	check("nontraffic_marker_hides_spawn_priority",not e.marker_editor.weight_input.visible)
	var contains_contacts:=false
	for i in e.marker_kind.item_count:
		if str(e.marker_kind.get_item_metadata(i))=="contract_contact":contains_contacts=true
	check("marker_tool_includes_contract_contacts",contains_contacts)
	e._fit_map();await process_frame
	var overview=e.overview_renderer
	check("full_map_uses_real_archive_artwork",overview.full_world.content.segments.size()==scene.ground.data.segments.size() and overview.prop_count==scene.ground.data.props.size() and overview.road_count>=scene.ground.data.roads.size())
	check("overview_is_bounded_and_collision_free",maxi(overview.viewport.size.x,overview.viewport.size.y)<=4096 and overview.full_world.collider_body==null)
	var extent:=Vector2(scene.ground.data.size[0],scene.ground.data.size[1])*20.0
	var a: Vector2=root.canvas_transform*Vector2.ZERO;var b: Vector2=root.canvas_transform*extent
	check("fit_contains_entire_map_in_unobscured_canvas",e.canvas_rect.has_point(a) and e.canvas_rect.has_point(b),[a,b,e.canvas_rect])
	check("fit_map_retains_real_overview",e.overview_sprite.visible)
	# Stress the same LOD threshold independently of the smaller current
	# map, using only a temporary synthetic extent and no extra map data.
	var original_extent: Array=scene.ground.data.size
	scene.ground.data.size=[6400,4800]
	var detailed: bool=e.render_tiles.configure(Vector2(3200,2400)*20,Vector2(1440,900),.005)
	check("oversized_extent_rejects_unbounded_detail_tiles",not detailed and e.render_tiles.total_visible>64 and not e.render_tiles.visible)
	scene.ground.data.size=original_extent
	e._fit_map()
	await gpu_overview(e)
	var renders: int=overview.refresh_count
	for i in 4:e._update_view(true)
	check("unchanged_overview_is_cached",overview.refresh_count==renders)
	e._set_zoom(.25,e.canvas_rect.get_center())
	check("overview_covers_detail_build_transition",e.render_tiles.ready_to_show or e.overview_sprite.visible)
	for i in 60:
		await process_frame
		if e.render_tiles.ready_to_show:break
	check("near_view_switches_to_completed_real_render_tiles",e.render_tiles.ready_to_show and e.render_tiles.tiles.size()<=64)
	# A draft edit made in detail mode invalidates the overview, but does
	# not need an expensive atlas render until the next overview transition.
	e._update_overview_mask()
	var detail_renders: int=overview.refresh_count
	e._update_view(true)
	check("detail_view_defers_dirty_overview",e._overview_dirty and overview.refresh_count==detail_renders)
	e._fit_map()
	check("zoom_out_refreshes_dirty_overview_immediately",
		not e._overview_dirty and overview.refresh_count==detail_renders+1)
	await process_frame
	check("zoom_out_preserves_every_district_again",e.overview_sprite.visible and overview.prop_count==scene.ground.data.props.size())
	var cached_renders: int=overview.refresh_count
	for i in 4:e._update_view(true)
	check("overview_stays_cached_after_detail_transition",overview.refresh_count==cached_renders)
	check("warm_detail_tiles_are_bounded_and_hidden",e.render_tiles.warm_tiles.size()<=e.render_tiles.MAX_WARM_TILES and e.render_tiles.warm_tiles.values().all(func(tile):return not tile.visible and tile.collider_body==null))
	# The current smaller map fits under MAX_TILES even at overview, so
	# explicitly exercise the warm-cache retirement transition.
	e.render_tiles._suspend_tiles()
	var old_hits: int=e.render_tiles.cache_hits
	e._set_zoom(.25,e.canvas_rect.get_center())
	for i in 70:
		await process_frame
		if e.render_tiles.ready_to_show:break
	check("revisiting_detail_view_reuses_cached_tiles",e.render_tiles.cache_hits>old_hits and e.render_tiles.ready_to_show)
	e._fit_map();await process_frame
	e.minimap.navigate(e.minimap.map_rect().position+e.minimap.map_rect().size*Vector2(.25,.35))
	check("minimap_moves_to_clicked_world_location",e.editor_camera.position.distance_to(extent*Vector2(.25,.35))<1.0)
	var cursor: Vector2=e.canvas_rect.get_center()+Vector2(25,20)
	var before: Vector2=e._event_world_position(cursor)
	e._set_zoom(e.editor_camera.zoom.x*1.4,cursor)
	check("zoom_stays_anchored_with_side_panels",e._event_world_position(cursor).distance_to(before)<.1)
	e._set_layer(false,"scenery")
	var scenery_nodes: Array=overview.full_world.get_children().filter(func(node: Node)->bool:return node.get_script()==preload("res://scripts/world/coast_scenery.gd"))
	check("scenery_layer_applies_to_full_map_and_detail",not scenery_nodes.is_empty() and scenery_nodes.all(func(node: Node)->bool:return not node.visible) and not scene.ground.dealerships.visible)
	e._set_layer(true,"scenery");e._set_layer(false,"roads")
	check("hidden_roads_cannot_be_picked",e._pick_source_road(Vector2(e.authoring.doc.roads[0].points[0].x,e.authoring.doc.roads[0].points[0].y)*20).is_empty())
	e._set_layer(true,"roads");e._set_layer(true,"grid")
	check("grid_layer_is_available",e.gizmos.layer_flags.grid)
	e.source_id="road-0";e.source_anchor=1;e._refresh_authoring()
	var road: Dictionary=e.authoring.road_at_id("road-0").duplicate(true)
	var point:=Vector2(road.points[1].x,road.points[1].y)
	e.inspector_x.value=point.x+3
	check("inspector_moves_selected_road_point",is_equal_approx(float(e.authoring.road_at_id("road-0").points[1].x),point.x+3))
	e._undo()
	e.source_anchor=-1;e._refresh_authoring();e._nudge_selected(Vector2.RIGHT,true)
	check("nudge_moves_whole_road",is_equal_approx(float(e.authoring.road_at_id("road-0").points[0].x),float(road.points[0].x)+10))
	e._undo()
	var source_roads_before:int=e.authoring.doc.roads.size()
	e._duplicate_selected()
	check("duplicate_is_editable_and_undoable",e.authoring.doc.roads.size()==source_roads_before+1 and e.source_id!="road-0" and not e.authoring.road_at_id(e.source_id).is_empty())
	e._undo();e.source_id="road-0";e.source_anchor=-1;e._refresh_authoring()
	e.inspector_name.text="Workspace regression road";e._commit_inspector()
	check("name_property_commits_to_source_draft",e.authoring.road_at_id("road-0").name=="Workspace regression road")
	e._undo();e._discard_draft()
	e.entity_search.text="Main Garage";e._refresh_entity_list(true)
	check("object_search_filters_authored_entities",e.entity_list.item_count>0 and e.entity_list.item_count<e.authoring.doc.roads.size())
	e._select_entity(0)
	check("object_list_selects_and_centers_the_map",not e.source_id.is_empty() and e.editor_camera.position.distance_to(e._record_position(e._selected_record())*20)<.01)
	var focus: Control=root.gui_get_focus_owner()
	if focus!=null:focus.release_focus()
	var space:=InputEventKey.new();space.keycode=KEY_SPACE;space.physical_keycode=KEY_SPACE;space.pressed=true
	Input.parse_input_event(space)
	await process_frame
	var click:=InputEventMouseButton.new();click.button_index=MOUSE_BUTTON_LEFT;click.pressed=true;click.position=e.canvas_rect.get_center()
	e._unhandled_input(click)
	check("space_drag_temporarily_pans_without_changing_tool",e._right_drag and e._space_pan and e.tool_name=="move_prop")
	click.pressed=false;e._input(click)
	var release: InputEventKey=space.duplicate();release.pressed=false;Input.parse_input_event(release)
	check("pan_capture_releases_over_ui",not e._right_drag and not e._space_pan)
	# Empty/missing archive assignments must keep the full-map fallback visible.
	var chunks: Dictionary=scene.ground.data.chunks
	scene.ground.data.chunks={};e.render_tiles.configure(extent*.5,Vector2(1280,720),.2)
	check("missing_detail_assignments_never_replace_overview_with_empty_view",not e.render_tiles.ready_to_show)
	scene.ground.data.chunks=chunks
	scene.queue_free();await process_frame;await process_frame
	OS.unset_environment("STREETBOUND_EDITOR_RECOVERY_PATH")
	var game: Node=load("res://scenes/main.tscn").instantiate();root.add_child(game)
	for i in 3:await process_frame
	e=game.native_world_editor
	if e==null:
		e=Native.new();e.world=game.ground;e.player=game.vehicle
		e.driving_camera=get_first_node_in_group("player_camera");e.traffic_network=game.ground.get_node("AmbientTraffic").network
		game.add_child(e)
	check("in_game_f6_editor_opens",e.open_editor())
	e._fit_map();await process_frame
	check("in_game_editor_also_keeps_full_map_rendered",e.overview_sprite.visible and e.overview_renderer.prop_count==game.ground.data.props.size())
	var original_chunks: Array=game.ground.chunks.values()
	check("gameplay_chunks_are_hidden_while_editor_renders",original_chunks.all(func(node: Node)->bool:return not node.visible))
	e._set_layer(false,"scenery");e.close_editor()
	# An old editor-camera chunk may legitimately have been evicted.
	# Require a real, visible collision-bearing player chunk on return.
	var player_cell:=Vector2i((game.vehicle.global_position/20.0/float(game.ground.chunk_m)).floor())
	var player_chunk: Node=game.ground.chunks.get(player_cell)
	check("leaving_editor_restores_gameplay_and_landmarks",not paused and game.ground.dealerships.visible and is_instance_valid(player_chunk) and player_chunk.visible and player_chunk.stream_active and is_instance_valid(player_chunk.collider_body) and player_chunk.collider_body.collision_layer==1)
	e.open_editor()
	check("reopening_editor_preserves_layer_selection",not game.ground.dealerships.visible and not e.overview_renderer.layer_flags.scenery)
	e.close_editor()
	check("real_map_and_source_files_are_unchanged",FileAccess.get_sha256("res://worlds/published/world-8cc1cb9d88a1457b9b53.world.json")==world_hash and FileAccess.get_sha256("res://worlds/published/source-8cc1cb9d88a1457b9b53.world.json")==source_hash)
	game.queue_free();await process_frame;await process_frame
	print("NATIVE EDITOR WORKSPACE: ","PASS" if failures.is_empty() else "FAIL "+str(failures))
	quit(0 if failures.is_empty() else 1)
