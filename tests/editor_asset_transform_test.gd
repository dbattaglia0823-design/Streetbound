extends SceneTree
const Session = preload("res://scripts/dev/native_map_edit_session.gd")
var failures: Array[String]=[]
func _initialize() -> void:call_deferred("run")
func check(label: String,ok: bool) -> void:
	print("%s %s"%["PASS" if ok else "FAIL",label])
	if not ok:failures.append(label)
func _check_vehicle_placement_defaults() -> void:
	# Use the checked-in authoring fixture, not a user's in-progress map.
	var session:=Session.new()
	check("bundled_vehicle_placement_source_loads",session.load_source(Session.SOURCE))
	if session.doc.is_empty():return
	var fixture_path:="res://.runtime/road-edit-audit/size-default-fixture.cfg"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.runtime/road-edit-audit"))
	var fixture:=ConfigFile.new()
	fixture.set_value("sizes","unrelated",{"scale":3.0,"scaleX":1.0,"scaleY":1.0})
	check("write_isolated_default_fixture",fixture.save(fixture_path)==OK)
	var path:="Vehicles/Acura/Integra.png"
	var original:=session.doc.duplicate(true)
	var at:=Vector2(250,250)
	var id:=session.add_project_prop(path,"decorative_vehicle",at,Vector2(2,5),"",[],"none","Test car",fixture_path)
	var car:=session.prop_at_id(id)
	check("fresh_vehicle_uniform_and_width_default",not id.is_empty() and is_equal_approx(float(car.get("scale",0)),1.2) and is_equal_approx(float(car.get("scaleX",0)),1.2) and is_equal_approx(float(car.get("scaleY",1)),1.0))
	check("fresh_vehicle_keeps_solid_collision",str(car.get("assetCollision",""))=="solid")
	check("fresh_vehicle_does_not_resize_existing_props",session.doc.props.slice(0,original.props.size())==original.props)
	check("fresh_vehicle_dimensions_match_preview", (Session.prop_base_size_m(car)*float(car.get("scale",1))*Vector2(float(car.get("scaleX",1)),float(car.get("scaleY",1)))).is_equal_approx(Vector2(2.88,6.0)))
	check("explicit_vehicle_default_can_still_override",Session.save_asset_size_default({"assetPath":path,"scale":1.6,"scaleX":1.1},fixture_path))
	var second:=session.add_project_prop(path,"decorative_vehicle",at+Vector2(10,0),Vector2(2,5),"",[],"solid","Custom car",fixture_path)
	var custom:=session.prop_at_id(second)
	check("manual_saved_scale_override_retained",is_equal_approx(float(custom.get("scale",0)),1.6) and is_equal_approx(float(custom.get("scaleX",0)),1.1))
	check("new_placement_undo_keeps_earlier_vehicle",session.undo() and session.prop_at_id(id)==car and session.prop_at_id(second).is_empty())

func run() -> void:
	_check_vehicle_placement_defaults()
	if "--vehicle-defaults-only" in OS.get_cmdline_user_args():
		print("SCENERY VEHICLE DEFAULTS: ","PASS" if failures.is_empty() else str(failures))
		quit(0 if failures.is_empty() else 1)
		return
	OS.set_environment("STREETBOUND_EDITOR_RECOVERY_PATH","res://.runtime/road-edit-audit/asset-recovery.json")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("res://.runtime/road-edit-audit/asset-recovery.json"))
	var scene=load("res://scenes/world_editor.tscn").instantiate();root.add_child(scene)
	for i in 6:await process_frame
	var e=scene.native_world_editor
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.runtime/road-edit-audit"))
	var original: Dictionary={}
	for prop in scene.ground.data.props:
		if prop.kind=="house" and prop.has("authoring_id") and not prop.has("poi") and not prop.get("protected",false):
			original=prop.duplicate(true);break
	check("real_authored_house_can_be_selected",not original.is_empty())
	if original.is_empty():quit(1);return
	var id: String=str(original.authoring_id)
	e.source_id=id;e._refresh_authoring()
	var draft: Dictionary=e.authoring.prop_at_id(id)
	var asset_path: String=str(draft.get("assetPath",""))
	var initial_scale: float=float(draft.get("scale",1))
	var initial_x: float=float(draft.get("scaleX",1))
	var initial_y: float=float(draft.get("scaleY",1))
	var initial_size: Vector2=e.gizmos._prop_size(draft)/20.0
	check("selecting_house_preserves_exact_model_and_dimensions",not draft.is_empty() and asset_path==str(original.get("asset_path",asset_path)).trim_prefix("res://assets/") and initial_size.is_equal_approx(Vector2(original.size[0],original.size[1])) and e.gizmos._prop_texture(draft)!=null)
	e.inspector_scale_x.value=.8;e.inspector_scale_y.value=.6
	e._refresh_authoring();draft=e.authoring.prop_at_id(id)
	var size: Vector2=e.gizmos._prop_size(draft)/20.0
	check("independent_xy_resize_is_applied",size.is_equal_approx(initial_size/Vector2(initial_x,initial_y)*Vector2(.8,.6)))
	e.source_id="";e._refresh_authoring();e.source_id=id;e._refresh_authoring()
	check("reselection_keeps_model_and_xy_dimensions",str(e.authoring.prop_at_id(id).get("assetPath",""))==asset_path and is_equal_approx(e.inspector_scale_x.value,.8) and is_equal_approx(e.inspector_scale_y.value,.6))
	var file=FileAccess.open("res://.runtime/road-edit-audit/asset-source.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(e.bridge._python_typed_source(e.authoring.doc)));file.close()
	e.authoring.undo();check("axis_resize_supports_undo",is_equal_approx(float(e.authoring.prop_at_id(id).get("scaleY",1)),initial_y))
	e.authoring.redo();check("axis_resize_supports_redo",is_equal_approx(float(e.authoring.prop_at_id(id).scaleY),.6))
	e.authoring.edit_entity(id,{"rotation":12.345,"scale":.783},Vector2(original.p[0],original.p[1]));e._refresh_authoring()
	e.inspector_name.text="Renamed house";e._commit_inspector()
	check("name_or_focus_changes_do_not_round_other_transform_fields",is_equal_approx(float(e.authoring.prop_at_id(id).rotation),12.345) and is_equal_approx(float(e.authoring.prop_at_id(id).scale),.783))
	e._reset_asset_size()
	check("size_reset_preserves_model_rotation_and_position",is_equal_approx(float(e.authoring.prop_at_id(id).scale),1) and is_equal_approx(float(e.authoring.prop_at_id(id).scaleX),1) and is_equal_approx(float(e.authoring.prop_at_id(id).scaleY),1) and is_equal_approx(float(e.authoring.prop_at_id(id).rotation),12.345) and str(e.authoring.prop_at_id(id).get("assetPath",""))==asset_path)
	e._undo()
	check("size_reset_is_one_undo_step",is_equal_approx(float(e.authoring.prop_at_id(id).scale),.783) and is_equal_approx(float(e.authoring.prop_at_id(id).scaleX),.8) and is_equal_approx(float(e.authoring.prop_at_id(id).scaleY),.6))
	check("small_fractional_sizes_are_not_rounded_in_inspector",is_equal_approx(e.inspector_scale.value,.783))
	check("all_scenery_footprints_match_the_baker",e.gizmos._prop_size({"type":"field"}).is_equal_approx(Vector2(90,70)*20) and e.gizmos._prop_size({"type":"barrier"}).is_equal_approx(Vector2(3,1)*20))
	var roads=preload("res://scripts/world/coast_roads.gd")
	check("signed_road_and_scenery_layers_share_a_band",roads.surface_draw_z(-2,6)<roads.surface_draw_z(-1,3) and roads.surface_draw_z(-1,3)<roads.surface_draw_z(0,3) and roads.surface_draw_z(1,3)>roads.surface_draw_z(0,6) and roads.surface_draw_z(2,6)>roads.surface_draw_z(1,3))
	var line:=PackedVector2Array([Vector2(0,0),Vector2(200,0),Vector2(400,0)])
	var alleys: Array=[{"line":PackedVector2Array([Vector2(200,180),Vector2(200,0)]),"width":40.0}]
	var patches: Array=roads.alley_access_polygons(line,100.0,60.0,alleys)
	var local_cut:=not patches.is_empty()
	for patch in patches:
		for point_px in patch:
			local_cut=local_cut and absf(point_px.x-200.0)<=21.0 and point_px.y>=32.0 and point_px.y<=128.0
	check("alley_access_cuts_only_near_side_sidewalk_not_road_center",local_cut)
	var TrafficPreview=preload("res://scripts/dev/native_traffic_preview.gd")
	var base: Dictionary={"roads":[],"road_width_scale":1.0}
	var short_roads: Array=[]
	var vertices: Array=[[Vector2(0,100),Vector2(100,100)],[Vector2(100,100),Vector2(100,125)],[Vector2(100,125),Vector2(200,125)]]
	for i in vertices.size():
		short_roads.append({"id":"road-%d"%(i*2),"name":"Corner","roadClass":"city","surface":"asphalt","lanes":2,"width":12.0,"smooth":false,"points":[{"x":vertices[i][0].x,"y":vertices[i][0].y},{"x":vertices[i][1].x,"y":vertices[i][1].y}]})
	var joins: Array=TrafficPreview.visual_junctions(base,short_roads,[])
	var cuts: Array[float]=[]
	for junction in joins:
		if not bool(junction.get("continuous_bend",false)):continue
		for arm in junction.approaches:
			if int(arm.road)==2:cuts.append(float(arm.station))
	cuts.sort()
	check("short_connector_retains_pavement_between_rounded_mouths",cuts.size()==2 and cuts[0]<cuts[1] and cuts[1]-cuts[0]>=1.9)
	var moved: Array=short_roads.duplicate(true)
	moved[1].points[1].y=145.0;moved[2].points[0].y=145.0;moved[2].points[1].y=145.0
	var moved_joins: Array=TrafficPreview.visual_junctions(base,moved,[])
	check("dragged_corner_rebuilds_from_current_endpoints",hash(joins)!=hash(moved_joins) and moved_joins.size()==2)
	var Gizmos=preload("res://scripts/dev/native_world_editor_gizmos.gd")
	var square: Array=[{"x":10.0,"y":10.0},{"x":30.0,"y":10.0},{"x":30.0,"y":30.0},{"x":10.0,"y":30.0}]
	var grass: Dictionary={"id":"region-0","biome":"grass","points":square}
	var asphalt: Dictionary={"id":"region-1","biome":"asphalt","points":square,"drawOrder":1}
	var concrete: Dictionary={"id":"region-2","biome":"city","points":square,"drawOrder":2}
	var paving: Array=Gizmos.paved_preview_records({"regions":[grass,concrete,asphalt]},{"regions":[grass]})
	check("draft_paving_uses_opaque_world_material_tags_and_order",paving.size()==2 and paving[0].kind=="asphalt" and paving[1].kind=="city" and paving[0].uvs[0].x==16.0 and paving[1].uvs[0].x==11.0 and paving[0].color.a==1.0 and paving[1].color.a==1.0)
	check("saved_paving_is_not_repainted_as_selection_overlay",Gizmos.paved_preview_records({"regions":[asphalt]},{"regions":[asphalt]}).is_empty())
	check("paving_canvas_renders_below_roads",is_instance_valid(e.gizmos.paved_terrain_preview) and e.gizmos.paved_terrain_preview.z_index<roads.surface_draw_z(-5,3) and e.gizmos.paved_terrain_preview.material==preload("res://scripts/world/mountain_ground.tres"))
	# Exercise the actual cached preview, including both map-type transitions.
	var prior_custom: bool=e.gizmos.custom_terrain
	var prior_draft: Dictionary=e.gizmos.draft_doc
	var prior_baseline: Dictionary=e.gizmos.draft_initial
	var paving_source: Dictionary={"regions":[grass,asphalt,concrete]}
	var paving_baseline: Dictionary={"regions":[grass]}
	e.gizmos.custom_terrain=false
	e.gizmos._refresh_paved_terrain(paving_source,paving_baseline)
	check("original_map_paving_cache_contains_typed_records",e.gizmos.paved_preview_regions.size()==2 and e.gizmos.paved_preview_regions.is_typed())
	e.gizmos.custom_terrain=true
	e.gizmos._refresh_paved_terrain(paving_source,paving_baseline)
	check("custom_map_clears_paving_cache_without_losing_type",e.gizmos.paved_preview_regions.is_empty() and e.gizmos.paved_preview_regions.is_typed())
	e.gizmos.custom_terrain=false
	e.gizmos._refresh_paved_terrain(paving_source,paving_baseline)
	check("return_to_original_map_restores_paving_cache",e.gizmos.paved_preview_regions.size()==2)
	e.gizmos.custom_terrain=prior_custom
	e.gizmos._refresh_paved_terrain(prior_draft,prior_baseline)
	var categories: Dictionary={}
	var vehicle_entry: Dictionary={}
	for entry in e.asset_entries:
		categories[str(entry.category)]=true
		if str(entry.category)=="police_vehicles" and vehicle_entry.is_empty():vehicle_entry=entry
	check("parking_scenery_is_hidden_and_three_vehicle_categories_remain",not categories.has("parking") and categories.has("player_vehicles") and categories.has("traffic_vehicles") and categories.has("police_vehicles"))
	var legacy_parking_visible: bool=e.asset_entries.any(func(entry: Dictionary)->bool:
		var label: String=(str(entry.get("path",""))+"/"+str(entry.get("name",""))).to_lower()
		return "parking" in label and "lot" in label)
	check("legacy_parking_lot_art_is_not_placeable_from_library",not legacy_parking_visible and e.asset_category.is_item_disabled(10))
	var at:=Vector2(float(e.authoring.doc.world.width)*.5,float(e.authoring.doc.world.height)*.5)
	# The dedicated tool delegates to the existing validated procedural drawing path.
	e._parking_tool()
	check("draw_parking_tool_selects_parking_terrain",e.tool_name=="draw_terrain" and e._option_value(e.terrain_biome)=="parking lot")
	e.draft_points.append(at+Vector2(20,20))
	e.draft_points.append(at+Vector2(60,50))
	e._finish_shape()
	var drawn_id: String=e.source_id
	var drawn: Dictionary=e.authoring.prop_at_id(drawn_id)
	check("dedicated_tool_creates_procedural_parking_rectangle",not drawn.is_empty() and str(drawn.get("type",""))=="parking" and str(drawn.get("assetId","")).is_empty() and drawn.get("parkingOutline",[]).size()==4 and is_equal_approx(float(drawn.get("stallWidth",0)),3.0))
	e._choose_tool("move_prop")
	# Retain direct legacy source support; existing maps must still load and resize.
	var parking_id: String=e.authoring.add_prop("parking",at)
	check("legacy_parking_source_is_still_supported",not parking_id.is_empty() and is_equal_approx(float(e.authoring.prop_at_id(parking_id).scale),Session.DEFAULT_ASSET_SCALE))
	if not parking_id.is_empty():
		e.source_id=parking_id;e._refresh_authoring()
		check("parking_direction_dropdown_visible",e.inspector_parking_panel.visible)
		e._select_road_option(e.inspector_parking_direction,"horizontal")
		e._change_parking_direction(e.inspector_parking_direction.selected)
		check("parking_direction_commits",e.authoring.prop_at_id(parking_id).get("stallDirection")=="horizontal")
		check("parking_direction_undo",e.authoring.undo() and e.authoring.prop_at_id(parking_id).get("stallDirection","auto")=="auto")
		e._refresh_authoring()
		e.authoring.edit_entity(parking_id,{"scale":2.0,"scaleX":1.5,"scaleY":.5},at)
		e.authoring.set_prop_draw_order(parking_id,-2)
		e._refresh_authoring()
		check("parking_axes_and_order_persist",e.gizmos._prop_size(e.authoring.prop_at_id(parking_id)).is_equal_approx(Vector2(114,28)*20) and int(e.authoring.prop_at_id(parking_id).drawOrder)==-2)
	if not vehicle_entry.is_empty():
		var size_m: Array=vehicle_entry.world_size
		var car_id: String=e.authoring.add_project_prop(str(vehicle_entry.path),"decorative_vehicle",at+Vector2(3,0),Vector2(size_m[0],size_m[1]),str(vehicle_entry.project_id),[],"none",str(vehicle_entry.name))
		var car:Dictionary=e.authoring.prop_at_id(car_id)
		check("individual_police_car_places_as_solid_scenery",not car_id.is_empty() and str(car.get("assetCollision",""))=="solid")
		var expected:Dictionary={"assetPath":str(vehicle_entry.path),"assetSize":size_m.duplicate(),"scale":1.2,"scaleX":1.2}
		Session.apply_asset_size_default(expected)
		check("vehicle_default_scale_and_width",is_equal_approx(float(car.get("scale",0)),float(expected.scale)) and is_equal_approx(float(car.get("scaleX",0)),float(expected.scaleX)))
		var car_base:=Session.prop_base_size_m(car)
		var rendered:Vector2=e.gizmos._prop_size(car)
		check("vehicle_preview_matches_scaled_width_and_length",rendered.is_equal_approx(Vector2(car_base.x*float(expected.scale)*float(expected.scaleX),car_base.y*float(expected.scale)*float(expected.get("scaleY",1.0)))*20.0))
		check("vehicle_project_texture_is_available",preload("res://scripts/world/coast_art.gd").project_sprite(str(vehicle_entry.path))!=null)
	# Browser and inspector show reviewed art. Bounds still use the original image.
	const Art=preload("res://scripts/world/coast_art.gd")
	const Skyline=preload("res://scripts/visual/skyline_assets.gd")
	for entry in e.asset_entries:
		var relative:=str(entry.get("path",""))
		var key:=str(Skyline.FLEET.get(relative,Skyline.yard_key(relative)))
		if key.is_empty():continue
		var legacy:=Art.project_sprite(relative)
		var thumbnail:=Art.editor_preview(relative,legacy)
		check("reviewed_preview_"+key,legacy!=null and thumbnail!=null and (thumbnail!=legacy)==Skyline.active(key))
		check("original_footprint_"+key,Art.project_sprite(relative)==legacy and Art.editor_preview(relative,legacy,[0,0,8,8])==legacy)
	var a_id: String=e.authoring.add_prop("house",at+Vector2(10,10))
	var b_id: String=e.authoring.add_prop("shop",at+Vector2(35,10))
	var group: Array[String]=[a_id,b_id]
	e._set_multi(group);e._refresh_authoring()
	check("relative_and_absolute_panels_are_visible",e.group_transform_panel.visible and e.absolute_transform_panel.visible)
	check("absolute_apply_requires_explicit_fields",e.absolute_transform_apply.disabled)
	var scale_field: Dictionary=e.absolute_transform_fields["scale"]
	var rotation_field: Dictionary=e.absolute_transform_fields["rotation"]
	scale_field.toggle.button_pressed=true
	scale_field.spin.value=1.25
	rotation_field.toggle.button_pressed=true
	rotation_field.spin.value=45.0
	check("absolute_apply_enabled",not e.absolute_transform_apply.disabled)
	e._commit_absolute_transform()
	var a: Dictionary=e.authoring.prop_at_id(a_id)
	var b: Dictionary=e.authoring.prop_at_id(b_id)
	check("absolute_inspector_assigns_both_assets",is_equal_approx(float(a.scale),1.25) and is_equal_approx(float(b.scale),1.25) and is_equal_approx(float(a.rotation),45.0) and is_equal_approx(float(b.rotation),45.0))
	check("absolute_inspector_keeps_layout",Vector2(a.x,a.y).is_equal_approx(at+Vector2(10,10)) and Vector2(b.x,b.y).is_equal_approx(at+Vector2(35,10)))
	e.absolute_transform_fields["width_m"].toggle.button_pressed=true
	check("absolute_width_disables_conflicting_axis",e.absolute_transform_fields["scaleX"].toggle.disabled)
	e._set_multi([]);e._refresh_authoring()
	check("absolute_inspector_hidden_without_group",not e.absolute_transform_panel.visible)
	e._discard_draft();scene.queue_free();await process_frame;await process_frame
	print("EDITOR ASSET TRANSFORMS: ","PASS" if failures.is_empty() else str(failures))
	quit(0 if failures.is_empty() else 1)
