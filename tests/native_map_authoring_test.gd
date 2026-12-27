extends SceneTree
## Native editor editing uses the authoring overlay, never the baked map.
## The production Python bridge handles actual generation and rollback.
const Session = preload("res://scripts/dev/native_map_edit_session.gd")
var errors: Array[String] = []

func dealership_undo_ok(session,identity: String) -> bool:
	return session.undo() and session.dealership_at_id(identity).get("inventory",[]).is_empty()

func _initialize() -> void:
	call_deferred("_run")

func check(label: String, valid: bool) -> void:
	print("%s %s" % ["PASS" if valid else "FAIL",label])
	if not valid:
		errors.append(label)

func _check_rounded_junctions() -> void:
	var Preview=preload("res://scripts/dev/native_traffic_preview.gd")
	var roads: Array=[
		{"id":0,"name":"Main road","kind":"local","width":12.0,"lanes":2,"surface":"ASPHALT","points":[[0,0],[100,0]]},
		{"id":1,"name":"Track road","kind":"track","width":12.0,"lanes":2,"surface":"ASPHALT","points":[[100,0],[100,100]]}
	]
	var joins: Array=Preview._junctions(roads)
	check("track_access_preview_preserves_track_priority",joins.size()==1 and bool(joins[0].get("track_access",false)) and not bool(joins[0].get("continuous_bend",false)) and joins[0].approaches.all(func(arm: Dictionary)->bool:return arm.control==("none" if int(arm.road)==1 else "yield")))
	roads[1]["junctionStyle"]="square"
	joins=Preview._junctions(roads)
	check("explicit_square_junction_remains_available",joins.size()==1 and str(joins[0].get("corner_style",""))=="square" and not bool(joins[0].get("continuous_bend",false)))
	roads[1].erase("junctionStyle")
	roads[1]["kind"]="driveway"
	joins=Preview._junctions(roads)
	check("access_road_preview_keeps_priority_and_rounded_curbs",joins.size()==1 and bool(joins[0].get("street_access",false)) and str(joins[0].get("control",""))=="priority" and not joins[0].get("curbs",[]).is_empty())
	roads[1]["elevation"]={"start_layer":1,"end_layer":1}
	check("different_road_decks_do_not_connect_in_preview",Preview._junctions(roads).is_empty())

func _check_track_gate_following() -> void:
	var session:=Session.new()
	session.doc={"format":"gdt.racing-world","version":2,"customMap":true,"name":"Gate follow fixture","world":{"width":1200,"height":900,"base":"grass"},"roads":[],"regions":[],"props":[],"markers":[],"assets":[]}
	var road:=session.add_road_path([Vector2(100,200),Vector2(300,200)],{"surface":"track","roadClass":"track","width":16.0})
	var branch:=session.add_road_path([Vector2(300,200),Vector2(500,200)],{"surface":"track","roadClass":"track","width":16.0})
	var other:=session.add_road_path([Vector2(100,400),Vector2(500,400)],{"surface":"asphalt","roadClass":"city","width":12.0})
	var race:=session.save_race([Vector2(140,202),Vector2(260,200),Vector2(450,200)],{"name":"Track race","mode":"sprint","laps":1,"opponent_count":2,"formation":"single_file"})
	var unrelated:=session.save_race([Vector2(140,400),Vector2(450,400)],{"name":"Other race","mode":"sprint","laps":1})
	check("gate_follow_fixture_valid",not road.is_empty() and not branch.is_empty() and not other.is_empty() and not race.is_empty() and not unrelated.is_empty())
	if road.is_empty() or branch.is_empty() or race.is_empty() or unrelated.is_empty():return
	var before:=session.doc.duplicate(true)
	var original:=session.race_at_id(race).duplicate(true)
	var unrelated_before:=session.race_at_id(unrelated).duplicate(true)
	var group: Array[String]=[road,branch]
	var delta:=Vector2(80,70)
	check("group_drag_track_moves_successfully",session.batch_entities(group,delta,"move").size()==2)
	var after:=session.race_at_id(race)
	for i in original.points.size():
		check("track_gate_follows_group_drag_%d"%i,Vector2(after.points[i].x,after.points[i].y).is_equal_approx(Vector2(original.points[i].x,original.points[i].y)+delta))
	check("starting_player_follows_track",Vector2(after.player_start.x,after.player_start.y).is_equal_approx(Vector2(original.player_start.x,original.player_start.y)+delta))
	check("starting_rivals_follow_track",Vector2(after.enemy_starts[0].x,after.enemy_starts[0].y).is_equal_approx(Vector2(original.enemy_starts[0].x,original.enemy_starts[0].y)+delta))
	check("unrelated_race_stays_in_place",session.race_at_id(unrelated)==unrelated_before)
	check("track_move_and_gates_undo_together",session.undo() and session.doc==before)
	check("track_move_and_gates_redo_together",session.redo() and session.race_at_id(race)==after)
	check("individual_gate_can_move_after_track_move",session.move_race_point(race,1,Vector2(350,270)) and Vector2(session.race_at_id(race).points[1].x,session.race_at_id(race).points[1].y)==Vector2(350,270))
	var old_start:=session.race_at_id(race).duplicate(true)
	check("whole_road_drag_moves_linked_start",session.move_shape("roads",road,Vector2(0,20)) and Vector2(session.race_at_id(race).points[0].x,session.race_at_id(race).points[0].y).is_equal_approx(Vector2(old_start.points[0].x,old_start.points[0].y)+Vector2(0,20)))
	var prior:=session.race_at_id(race).duplicate(true)
	check("group_rotation_carries_gate",session.transform_group(group,90.0,1.0))
	var rotated:=session.race_at_id(race)
	check("rotated_grid_preserves_spacing",is_equal_approx(Vector2(rotated.player_start.x,rotated.player_start.y).distance_to(Vector2(rotated.enemy_starts[0].x,rotated.enemy_starts[0].y)),Vector2(prior.player_start.x,prior.player_start.y).distance_to(Vector2(prior.enemy_starts[0].x,prior.enemy_starts[0].y))))
	check("rotated_grid_heading_follows_road",is_equal_approx(wrapf(float(rotated.player_start.rotation)-float(prior.player_start.rotation),-180.0,180.0),90.0))

func _check_edge_transforms() -> void:
	var session:=Session.new()
	session.doc={"format":"gdt.racing-world","version":2,"customMap":true,"name":"Edge fixture","world":{"width":600,"height":600,"base":"grass"},"roads":[],"regions":[],"props":[],"markers":[],"assets":[]}
	var a:=session.add_prop("house",Vector2(10,10))
	var b:=session.add_prop("house",Vector2(30,20))
	var group: Array[String]=[a,b]
	for delta in [Vector2(-40,0),Vector2(0,-50),Vector2(0,60),Vector2(30,0)]:
		var before:=session.doc.duplicate(true)
		var old:=session.prop_at_id(a).duplicate(true)
		check("signed_relative_move_"+str(delta),session.transform_group(group,0.0,1.0,delta))
		var moved:=session.prop_at_id(a)
		check("signed_relative_coordinates_"+str(delta),Vector2(moved.x,moved.y)==Vector2(old.x,old.y)+delta)
		check("signed_relative_undo_"+str(delta),session.undo() and session.doc==before)
		check("signed_relative_redo_"+str(delta),session.redo())
	var river_session:=Session.new()
	river_session.doc={"format":"gdt.racing-world","version":2,"customMap":true,"name":"Corner river","world":{"width":600,"height":600,"base":"grass"},"roads":[],"regions":[],"props":[],"markers":[],"assets":[]}
	var Construction=preload("res://scripts/dev/native_city_construction.gd")
	var route: Array[Vector2]=[Vector2(-80,150),Vector2(55,55),Vector2(150,-80)]
	var plan: Dictionary=Construction.plan_river(river_session.doc,route,24.0,8.0,2.0)
	check("corner_river_can_enter_and_exit_map",not plan.has("error"))
	if not plan.has("error"):
		check("corner_river_source_commits",river_session.apply_construction(plan).size()==2)
		var outside:=false
		for region in river_session.doc.regions:
			for point in region.points:
				if point.x<0 or point.y<0:outside=true
		check("river_preserves_off_map_vertices",outside)
		check("river_reopens_without_boundary_error",river_session._valid_source(river_session.doc))

func _run() -> void:
	_check_edge_transforms()
	_check_track_gate_following()
	_check_rounded_junctions()
	var MarkerRules=preload("res://scripts/world/authored_marker_rules.gd")
	var Gizmos=preload("res://scripts/dev/native_world_editor_gizmos.gd")
	check("marker_default_interaction_radius",MarkerRules.interaction_ranges({"type":"fuel"},[])==[12.0])
	check("marker_configured_radius",MarkerRules.interaction_ranges({"type":"garage","properties":{"radius_m":21}},[])==[21.0])
	check("spawn_has_no_interaction_circle",MarkerRules.interaction_ranges({"type":"player_spawn"},[]).is_empty())
	var target: Dictionary={"id":"target","type":"robbery_target"}
	var contacts: Array=[{"type":"contract_contact","properties":{"offers":[{"robbery_marker_id":"target","arrival_radius_m":20},{"robbery_marker_id":"target","arrival_radius_m":8}]}}]
	check("linked_robbery_uses_offer_arrival_radius",MarkerRules.interaction_ranges(target,contacts)==[8.0,20.0])
	check("road_anchor_selection_scoped_to_owner",Gizmos.anchor_style("road-2","road-1",1,1)=="neutral" and Gizmos.anchor_style("road-1","road-1",1,1)=="active" and Gizmos.anchor_style("road-1","",1,1)=="neutral")
	check("draft_city_sidewalk_default_visible",Gizmos.draft_sidewalk_width({"roadClass":"city"})>0.0)
	check("draft_flat_elevation_metadata_keeps_sidewalk",is_equal_approx(Gizmos.draft_sidewalk_width({"roadClass":"city","sidewalkWidth":5.0,"elevation":{"start_layer":0,"end_layer":0,"point_layers":[0,0]}}),100.0))
	check("draft_disabled_and_nonurban_sidewalks_stay_disabled",Gizmos.draft_sidewalk_width({"roadClass":"city","sidewalkWidth":0.0})==0.0 and Gizmos.draft_sidewalk_width({"roadClass":"highway"})==0.0 and Gizmos.draft_sidewalk_width({"roadClass":"city","surface":"track"})==0.0)
	check("draft_graded_roads_do_not_gain_sidewalks",Gizmos.draft_sidewalk_width({"roadClass":"city","elevation":{"start_layer":0,"end_layer":0,"point_layers":[0,-1,-1,0]}})==0.0)
	check("railway_has_no_automatic_sidewalk",Gizmos.draft_sidewalk_width({"roadClass":"railway"})==0.0)
	var rail_doc: Dictionary={"format":"gdt.racing-world","version":2,"customMap":true,"name":"Rail portal","world":{"width":1200,"height":900,"base":"grass"},"roads":[],"regions":[],"props":[],"markers":[],"assets":[]}
	var transform_session:=Session.new()
	transform_session.doc=rail_doc.duplicate(true)
	var rotated_id:=transform_session.add_road_path([Vector2(100,200),Vector2(200,200),Vector2(200,300)],{"roadClass":"city"})
	check("whole_road_rotates_all_control_points",not rotated_id.is_empty() and transform_session.rotate_road(rotated_id,180.0))
	var rotated: Dictionary=transform_session.road_at_id(rotated_id)
	check("whole_road_rotation_uses_bounds_center",Vector2(rotated.points[0].x,rotated.points[0].y).is_equal_approx(Vector2(200,300)) and Vector2(rotated.points[1].x,rotated.points[1].y).is_equal_approx(Vector2(100,300)))
	check("whole_road_rotation_undo",transform_session.undo() and Vector2(transform_session.road_at_id(rotated_id).points[0].x,transform_session.road_at_id(rotated_id).points[0].y).is_equal_approx(Vector2(100,200)))
	var first_id:=transform_session.add_prop("house",Vector2(400,400))
	var second_id:=transform_session.add_prop("house",Vector2(420,400))
	var group: Array[String]=[first_id,second_id]
	check("group_transform_is_atomic",transform_session.transform_group(group,90.0,1.5,Vector2(5,10)))
	var first: Dictionary=transform_session.prop_at_id(first_id)
	var second: Dictionary=transform_session.prop_at_id(second_id)
	check("group_rotation_and_scale_preserve_relative_layout",Vector2(first.x,first.y).is_equal_approx(Vector2(415,395)) and Vector2(second.x,second.y).is_equal_approx(Vector2(415,425)) and is_equal_approx(float(first.rotation),90.0) and is_equal_approx(float(second.scale),Session.DEFAULT_ASSET_SCALE*1.5))
	# Absolute transforms must not move the group around its shared center.
	var old_first:=Vector2(first.x,first.y)
	var old_second:=Vector2(second.x,second.y)
	check("different_asset_values_before_absolute_edit",transform_session.bulk_properties([first_id],"props",{"rotation":15.0,"scale":.75,"scaleX":.8}))
	var absolute_before: String=JSON.stringify(transform_session.doc)
	check("absolute_group_assigns_exact_values",transform_session.absolute_group_transform(group,{"rotation":45.0,"scale":1.25,"scaleX":1.1,"scaleY":.9}))
	for id in group:
		var prop: Dictionary=transform_session.prop_at_id(id)
		check("absolute_fields_"+id,is_equal_approx(float(prop.rotation),45.0) and is_equal_approx(float(prop.scale),1.25) and is_equal_approx(float(prop.scaleX),1.1) and is_equal_approx(float(prop.scaleY),.9))
	check("absolute_transform_preserves_group_centers",Vector2(transform_session.prop_at_id(first_id).x,transform_session.prop_at_id(first_id).y)==old_first and Vector2(transform_session.prop_at_id(second_id).x,transform_session.prop_at_id(second_id).y)==old_second)
	check("absolute_group_is_one_undo_step",transform_session.undo() and JSON.stringify(transform_session.doc)==absolute_before)
	check("absolute_group_redo",transform_session.redo() and is_equal_approx(float(transform_session.prop_at_id(first_id).scale),1.25))
	# Match differently sized artwork in metres, without changing base artwork.
	var shop_id:=transform_session.add_prop("shop",Vector2(450,400))
	var dimension_group: Array[String]=[first_id,shop_id]
	check("absolute_dimensions_apply_to_different_assets",transform_session.absolute_group_transform(dimension_group,{"width_m":20.0,"depth_m":25.0}))
	for id in dimension_group:
		var prop: Dictionary=transform_session.prop_at_id(id)
		var extent: Vector2=Session.prop_base_size_m(prop)*float(prop.scale)*Vector2(float(prop.scaleX),float(prop.scaleY))
		check("absolute_dimensions_exact_"+id,extent.is_equal_approx(Vector2(20,25)))
	var before_invalid: String=JSON.stringify(transform_session.doc)
	check("absolute_invalid_dimensions_reject_whole_edit",not transform_session.absolute_group_transform(dimension_group,{"width_m":10000.0}) and JSON.stringify(transform_session.doc)==before_invalid)
	check("absolute_conflicting_fields_rejected",not transform_session.absolute_group_transform(dimension_group,{"width_m":20.0,"scaleX":2.0}))
	check("individual_building_snap_preference",transform_session.edit_entity(first_id,{"buildingSnap":false},Vector2(first.x,first.y)) and not transform_session.prop_at_id(first_id).buildingSnap)
	var rectangle_id:=transform_session.add_parking_lot([Vector2(50,50),Vector2(110,90)])
	var lot: Dictionary=transform_session.prop_at_id(rectangle_id)
	check("drawn_rectangular_parking_lot",not rectangle_id.is_empty() and lot.parkingOutline.size()==4 and is_equal_approx(float(lot.scale),1.0) and Vector2(lot.assetSize[0],lot.assetSize[1]).is_equal_approx(Vector2(60,40)))
	var irregular_id:=transform_session.add_parking_lot([Vector2(50,120),Vector2(100,120),Vector2(100,150),Vector2(75,150),Vector2(75,170),Vector2(50,170)])
	check("drawn_polygon_parking_lot",not irregular_id.is_empty() and transform_session.prop_at_id(irregular_id).parkingOutline.size()==6)
	var marker_id:=transform_session.add_marker(Vector2(300,300),"fuel")
	check("marker_shape_saved",transform_session.update_marker(marker_id,{"properties":{"editor_shape":"diamond","radius_m":12.0}}) and transform_session.marker_at_id(marker_id).properties.editor_shape=="diamond")
	var square_info: Dictionary=MarkerRules.area_properties(transform_session.marker_at_id(marker_id).properties,"square",12.0)
	check("square_interaction_area_saved",transform_session.update_marker(marker_id,{"properties":square_info}))
	var square_marker: Dictionary=transform_session.marker_at_id(marker_id)
	var square_poly: PackedVector2Array=MarkerRules.interaction_polygon(square_marker)
	check("square_interaction_polygon_matches_actual_corner",square_poly.size()==4 and square_poly.has(Vector2(12,12)) and MarkerRules.contains_interaction(square_marker,Vector2(311,311)) and not MarkerRules.contains_interaction(square_marker,Vector2(313,300)))
	check("marker_symbol_remains_independent",square_marker.properties.editor_shape=="diamond")
	var custom_info: Dictionary=MarkerRules.area_properties(square_info,"custom",12.0)
	check("custom_area_has_no_size_conflict",not custom_info.has("radius_m") and transform_session.update_marker(marker_id,{"properties":custom_info}))
	check("custom_marker_vertex_drag_commits",transform_session.move_marker_area_point(marker_id,2,Vector2(320,315)))
	var custom_marker: Dictionary=transform_session.marker_at_id(marker_id)
	check("custom_marker_center_unchanged",Vector2(custom_marker.x,custom_marker.y)==Vector2(300,300) and MarkerRules.interaction_polygon(custom_marker)[2]==Vector2(20,15))
	check("custom_marker_rejects_duplicate_vertex",not transform_session.move_marker_area_point(marker_id,2,Vector2(312,288)))
	check("custom_marker_size_disabled_semantics",MarkerRules.area_properties(custom_marker.properties,"custom",50.0).interaction_points==custom_marker.properties.interaction_points)
	# Restore original fixture state for the subsequent editor tests.
	transform_session.update_marker(marker_id,{"properties":{"editor_shape":"diamond","radius_m":12.0}})

	check("unknown_marker_shape_rejected",not transform_session.update_marker(marker_id,{"properties":{"editor_shape":"invalid"}}))
	var rail_session:=Session.new()
	rail_session.doc=rail_doc
	var rail_id:=rail_session.add_road_path([Vector2(100,300),Vector2(500,300)],{"roadClass":"railway"})
	check("railway_end_toggles_keep_original_control_points",not rail_id.is_empty() and rail_session.set_rail_tunnels(rail_id,true,true,true) and rail_session.doc.roads[0].points.size()==2 and rail_session.doc.roads[0].railTunnel.blocked)
	check("railway_toggle_off_restores_flat_track",rail_session.set_rail_tunnels(rail_id,false,false,false) and not rail_session.doc.roads[0].has("railTunnel"))
	check("railway_tunnel_undo_restores_barrier",rail_session.undo() and rail_session.doc.roads[0].railTunnel.blocked)
	var section_session:=Session.new()
	section_session.doc=rail_doc.duplicate(true)
	var section_id:=section_session.add_road_path([Vector2(50,400),Vector2(1200,400)],{"roadClass":"railway"})
	check("new_through_and_decorative_modes_are_retired",not section_session.add_rail_tunnel(section_id,"through",.2,.4,true) and not section_session.add_rail_tunnel(section_id,"decorative",.8,1,false))
	var edge_fraction: float=1.0-10.0/1150.0
	check("railway_edge_accepts_ten_metres_total",section_session.add_rail_tunnel(section_id,"edge",edge_fraction,0,false))
	var section_road: Dictionary=section_session.road_at_id(section_id)
	check("edge_automatically_finds_boundary_and_defaults_to_blocked",section_road.railTunnels.size()==1 and section_road.railTunnels[0].b==1.0 and not section_road.railTunnels[0].access)
	check("saved_edge_access_toggle_keeps_portals",section_session.toggle_rail_tunnel_entry(section_id,0) and section_session.road_at_id(section_id).railTunnels[0].access and is_equal_approx(float(section_session.road_at_id(section_id).railTunnels[0].a),edge_fraction))
	check("overlapping_rail_sections_rejected",not section_session.add_rail_tunnel(section_id,"edge",.8,1,true))
	check("tunnel_removal_keeps_control_points",section_session.remove_rail_tunnel(section_id,0) and section_session.road_at_id(section_id).points.size()==2)
	check("nine_metre_edge_is_rejected",not section_session.add_rail_tunnel(section_id,"edge",1.0-9.0/1150.0,1,true))
	var Elevation=preload("res://scripts/world/road_elevation.gd")
	var DrivingCamera=preload("res://scripts/camera/driving_camera.gd")
	var MarkerEditor=preload("res://scripts/dev/native_marker_editor.gd")
	var sample_road: Dictionary={"roadClass":"city","surface":"asphalt","points":[{"x":100,"y":700},{"x":500,"y":700}]}
	var tunnel: Dictionary=Elevation.whole_tunnel_profile(sample_road)
	check("whole_tunnel_two_portals",not tunnel.has("error") and tunnel.elevation.point_layers==[0,-1,-1,0] and tunnel.points.size()==4 and sample_road.points.size()==2)
	var preset: Dictionary=Elevation.structure_profile(sample_road,"overpass")
	check("automatic_overpass_profile",preset.has("road") and preset.road.elevation.point_layers==[0,1,1,0])
	# Exact geometry of the reported curved 13-point highway. Every
	# original control anchor survives the editor's Apply Road Structure.
	var curved:Dictionary={"roadClass":"highway","surface":"asphalt","points":[{"x":1327,"y":137},{"x":1279,"y":98},{"x":1248,"y":77},{"x":1231,"y":70},{"x":1180,"y":64},{"x":1144,"y":64},{"x":1113,"y":67},{"x":1075,"y":74},{"x":1050,"y":82},{"x":1012,"y":100},{"x":989,"y":116},{"x":983,"y":124},{"x":977,"y":136}],"width":15,"lanes":2,"smooth":true}
	var curved_result:Dictionary=Elevation.structure_profile(curved,"tunnel")
	check("curved_tunnel_preserves_all_anchors",curved_result.has("road") and curved_result.road.points==curved.points and curved_result.road.elevation.get("auto_ramps",false))
	var curve_session=Session.new()
	curve_session.doc=section_session.doc.duplicate(true)
	curve_session.doc.world.width=1800
	curve_session.doc.roads.clear()
	var curve_points:Array[Vector2]=[]
	for p in curved.points:curve_points.append(Vector2(p.x,p.y))
	var curve_id:=curve_session.add_road_path(curve_points,{"roadClass":"highway","surface":"asphalt","width":15,"lanes":2})
	var original_curve:Dictionary=curve_session.road_at_id(curve_id).duplicate(true)
	check("curved_tunnel_apply_editor_preserves_source",not curve_id.is_empty() and curve_session.set_road_structure(curve_id,"tunnel") and curve_session.road_at_id(curve_id).points==original_curve.points and curve_session.road_at_id(curve_id).elevation.auto_ramps)
	# JSON numeric values return as floats in Godot. Saved curved tunnels
	# must validate exactly as the unsaved integer-valued authoring draft.
	var reopened_curve:Dictionary=JSON.parse_string(JSON.stringify(curve_session.doc))
	check("saved_curved_tunnel_round_trip_keeps_entire_map_editable",curve_session._valid_source(reopened_curve) and Elevation.authoring_error(reopened_curve.roads[0]).is_empty() and reopened_curve.roads[0].points.size()==13)
	var invalid_deck:Dictionary=reopened_curve.roads[0].duplicate(true)
	invalid_deck.elevation.point_layers[1]=-.5
	check("saved_curved_tunnel_rejects_fractional_deck",not Elevation.authoring_error(invalid_deck).is_empty())
	check("curved_tunnel_switch_to_overpass_keeps_anchors",curve_session.set_road_structure(curve_id,"overpass") and curve_session.road_at_id(curve_id).points==original_curve.points and Elevation.structure_kind(curve_session.road_at_id(curve_id))=="overpass")
	check("curved_tunnel_reset_undo_preserves_anchors",curve_session.set_road_structure(curve_id,"regular") and curve_session.road_at_id(curve_id).points==original_curve.points and not curve_session.road_at_id(curve_id).has("elevation"))
	var short_curve:=curved.duplicate(true)
	short_curve.points=[{"x":20,"y":20},{"x":40,"y":22},{"x":60,"y":20}]
	check("curved_tunnel_rejects_insufficient_approach",Elevation.structure_profile(short_curve,"tunnel").has("error"))
	var underground: Dictionary=Elevation.structure_profile(sample_road,"underground")
	check("automatic_underground_area",underground.has("road") and underground.road.width>=36 and underground.road.elevation=={"start_layer":-1,"end_layer":-1})
	check("regular_road_removes_height",not Elevation.structure_profile(underground.road,"regular").road.has("elevation"))
	check("tunnel_camera_zoom_and_surface_restore",is_equal_approx(DrivingCamera.tunnel_zoom_for(1.0,0.0),1.0) and is_equal_approx(DrivingCamera.tunnel_zoom_for(1.0,-6.0),1.45) and DrivingCamera.tunnel_zoom_for(1.0,-4.5)>1.0 and DrivingCamera.tunnel_zoom_for(1.0,6.0)==1.0)
	var cars: Array[Dictionary]=[{"id":"b","display_name":"Beta","price_usd":9},{"id":"a","display_name":"alpha","price_usd":100},{"id":"c","display_name":"Gamma","price_usd":9}]
	check("stock_sort_az",MarkerEditor.sorted_stock(cars,0).map(func(car: Dictionary)->String:return str(car.id))==["a","b","c"])
	check("stock_sort_za",MarkerEditor.sorted_stock(cars,1).map(func(car: Dictionary)->String:return str(car.id))==["c","b","a"])
	check("stock_sort_price_high",MarkerEditor.sorted_stock(cars,2).map(func(car: Dictionary)->String:return str(car.id))==["a","b","c"])
	check("stock_sort_price_low",MarkerEditor.sorted_stock(cars,3).map(func(car: Dictionary)->String:return str(car.id))==["b","c","a"] and cars[0].id=="b")
	var session = Session.new()
	check("authored_source_loads",session.load_source("res://worlds/published/source-8cc1cb9d88a1457b9b53.world.json"))
	if session.doc.is_empty():
		quit(1)
		return
	check("authoring_doc_is_world_forge_v2",
		session.doc.format=="gdt.racing-world" and
		int(session.doc.version)==2 and session.doc.roads.size()==29)
	var remote: Variant = JSON.parse_string(FileAccess.get_file_as_string(
		"res://worlds/published/source-8cc1cb9d88a1457b9b53.world.json"))
	check("native_client_source_revision_matches_loaded_authoring_source",
		remote is Dictionary and session.matches_remote(remote))
	var altered_remote: Dictionary = remote.duplicate(true)
	altered_remote["revision_marker"] = "external-change"
	check("external_source_edit_blocks_native_apply",not session.matches_remote(altered_remote))
	var LocalBackend = load("res://scripts/dev/native_map_bridge.gd")
	var backend: Node = LocalBackend.new()
	root.add_child(backend)
	check("stale_running_world_sha_blocks_native_apply_before_network",
		not backend.apply_source(session.doc,session.baseline_hash,
			"0000000000000000000000000000000000000000000000000000000000000000") and
		backend.phase=="")
	backend.queue_free()
	# Custom authored dealership records (rather than retired fixed shops)
	# are independently edited and validated in the same real source session.
	var dealer_session = Session.new()
	var DealerConfig = preload("res://scripts/world/dealership_config.gd")
	var Catalog = preload("res://scripts/vehicle/player_vehicle_catalog.gd")
	check("dealer_editor_loads_source",dealer_session.load_source("res://worlds/published/source-8cc1cb9d88a1457b9b53.world.json"))
	var initial_dealers: int=dealer_session.dealership_list().size()
	check("no_unregistered_legacy_dealers_in_custom_map",initial_dealers==0)
	var dealer_id: String=dealer_session.add_dealership(Vector2(1050,270))
	check("new_dealerships_support_placement_and_undo",not dealer_id.is_empty() and dealer_session.dealership_list().size()==initial_dealers+1 and dealer_session.undo() and dealer_session.dealership_list().size()==initial_dealers and dealer_session.redo())
	var sample_vehicle: Dictionary = Catalog.all()[0]
	var sample_id := str(sample_vehicle.id)
	check("dealer_stock_overrides_are_undoable",
		dealer_session.update_dealership(dealer_id,{"inventory_mode":"manual","inventory":[sample_id],"lot_width_m":40.0,"lot_depth_m":20.0}) and
		DealerConfig.available_inventory(dealer_session.dealership_at_id(dealer_id)).size()==1 and
		DealerConfig.sells(dealer_session.dealership_at_id(dealer_id),sample_id) and dealership_undo_ok(dealer_session,dealer_id))
	check("invalid_dealership_geometry_is_rejected",not dealer_session.update_dealership(dealer_id,{"lot_width_m":200.0}) and dealer_session.dealership_at_id(dealer_id).get("lot_width_m",32.0)==32.0)
	var new_vehicle: Dictionary = sample_vehicle.duplicate(true)
	new_vehicle.id="test-new-catalog-car"
	new_vehicle.dealership_id=dealer_id
	Catalog.all().append(new_vehicle)
	check("automatic_stock_tracks_new_catalog_cars",
		dealer_session.update_dealership(dealer_id,{"inventory_mode":"automatic"}) and DealerConfig.sells(dealer_session.dealership_at_id(dealer_id),str(new_vehicle.id)))
	Catalog.all().erase(new_vehicle)
	var City=preload("res://scripts/dev/native_city_construction.gd")
	var Library=preload("res://scripts/dev/native_map_library.gd")
	var city_session=Session.new()
	city_session.doc=Library.create("City construction test",1800,1800,"grass")
	var city_before: Dictionary=city_session.doc.duplicate(true)
	var config: Dictionary={"columns":2,"rows":2,"block":140,"width":12,"lanes":2,"alleys":true,"density":1.0,"seed":42}
	var plan: Dictionary=City.plan_grid(city_session.doc,Vector2(900,900),config,city_session.road_limit(),city_session.prop_limit())
	check("city_grid_preview_deterministic",not plan.has("error") and plan.roads.size()==8 and plan.props.size()>0
		and plan==City.plan_grid(city_session.doc,Vector2(900,900),config,city_session.road_limit(),city_session.prop_limit())
		and city_session.doc==city_before)
	var generated: Array[String]=city_session.apply_construction(plan)
	check("city_grid_single_undo",generated.size()>8 and city_session.history.size()==1 and city_session.doc.roads.size()==8)
	check("grid_rejects_existing_roads",City.plan_grid(city_session.doc,Vector2(900,900),config,360,8000).has("error"))
	var decoration: Dictionary=City.plan_roadside(city_session.doc,"road-0",{"spacing":35,"decoration":"streetlight"},8000)
	check("roadside_preview_produces_props",not decoration.has("error") and decoration.props.size()>0)
	check("city_grid_undo_restores_document",city_session.undo() and city_session.doc==city_before)
	check("grid_rejects_out_of_bounds",City.plan_grid(city_session.doc,Vector2(10,10),config,360,8000).has("error"))
	var district: Dictionary=City.plan_district(city_session.doc,Vector2(900,900),config,8000)
	check("district_generation",district.props.size()>0 and not city_session.apply_construction(district).is_empty())
	var interchange: Dictionary=City.plan_interchange(city_before,Vector2(900,900),{"interchange":"diamond"},360)
	check("diamond_interchange_has_grade_connectors",not interchange.has("error") and interchange.roads.size()==6 and interchange.roads[0].elevation.start_layer==1)
	var clover: Dictionary=City.plan_interchange(city_before,Vector2(900,900),{"interchange":"cloverleaf foundation"},360)
	check("cloverleaf_foundation_has_loop_connectors",not clover.has("error") and clover.roads.size()==10)
	var trumpet: Dictionary=City.plan_interchange(city_before,Vector2(900,900),{"interchange":"trumpet foundation"},360)
	check("trumpet_foundation_has_loop_connector",not trumpet.has("error") and trumpet.roads.size()==5)
	var complete_grid: Dictionary=City.plan_grid(city_before,Vector2(900,900),config.merged({"sidewalks":true,"plots":true}),360,8000)
	check("grid_generates_sidewalks_and_plots",not complete_grid.has("error") and complete_grid.regions.size()==4 and complete_grid.props.any(func(p: Dictionary)->bool:return p.type=="sidewalk"))
	var property_session=Session.new()
	property_session.doc=Library.create("Property construction test",1800,1800,"grass")
	var frontage: String=property_session.add_road(Vector2(200,900),Vector2(1600,900))
	var property_before: Dictionary=property_session.doc.duplicate(true)
	var property_plan: Dictionary=City.plan_property(property_session.doc,frontage,Vector2(900,1040),{"property":"bank"},360,8000)
	check("property_kit_links_robbery_to_contact_and_dropoff",not property_plan.has("error") and property_plan.markers.size()==3
		and not property_session.apply_construction(property_plan).is_empty()
		and property_session.doc.markers.size()==3 and property_session.undo() and property_session.doc==property_before)
	var Height=preload("res://scripts/world/authored_height_field.gd")
	var landscape=Session.new()
	landscape.doc=Library.create("Terrain brush test",1280,1280,"grass")
	var landscape_before: Dictionary=landscape.doc.duplicate(true)
	var raised: Dictionary=Height.apply({},Vector2(1280,1280),Vector2(640,640),100,50,"raise")
	check("terrain_brush_raises_with_falloff",raised.values[64*129+64]==50.0 and raised.values[0]==0.0)
	var lowered: Dictionary=Height.apply(raised,Vector2(1280,1280),Vector2(640,640),100,20,"lower")
	check("terrain_brush_lowers",lowered.values[64*129+64]==30.0)
	var smooth: Dictionary=Height.apply(raised,Vector2(1280,1280),Vector2(640,640),100,100,"smooth")
	check("terrain_brush_smooths_peak",float(smooth.values[64*129+64])<50.0)
	var flat: Dictionary=Height.apply(raised,Vector2(1280,1280),Vector2(640,640),100,100,"flatten",5)
	check("terrain_flatten_and_undo",flat.values[64*129+64]==5.0 and landscape.set_terrain_height(flat)
		and landscape.history.size()==1 and landscape.undo() and landscape.doc==landscape_before)
	var image:=Image.create(2,2,false,Image.FORMAT_RGB8);image.fill(Color.WHITE)
	var imported: Dictionary=Height.import_image(image,-20,100)
	check("terrain_heightmap_import",Height.valid(imported) and imported.values[0]==100.0)
	var route:=PackedVector2Array([Vector2(300,640),Vector2(980,640)])
	var graded: Dictionary=Height.grade_road(raised,Vector2(1280,1280),route,100,0)
	check("terrain_road_grading",graded.values[64*129+64]==0.0)
	var river_points: Array[Vector2]=[Vector2(200,300),Vector2(640,400),Vector2(1000,300)]
	var river: Dictionary=City.plan_river(landscape.doc,river_points,30,20,8)
	check("river_banks_channel_atomic",not river.has("error") and river.regions.size()==2
		and not landscape.apply_construction(river).is_empty() and landscape.doc.terrainHeight.size==129
		and landscape.undo() and landscape.doc==landscape_before)
	var trees: Dictionary=City.plan_vegetation(landscape.doc,Vector2(640,640),80,.5,"tree",42,8000)
	check("vegetation_brush_deterministic",trees.props.size()>0 and trees==City.plan_vegetation(landscape.doc,Vector2(640,640),80,.5,"tree",42,8000))
	var Workspace=preload("res://scripts/dev/native_editor_workspace.gd")
	var workspace=Session.new()
	workspace.doc=Library.create("Workspace test",1800,1800,"grass")
	var workspace_road: String=workspace.add_road(Vector2(200,500),Vector2(1400,500))
	var workspace_prop: String=workspace.add_prop("house",Vector2(1000,800))
	var draw_order_original: Dictionary=workspace.prop_at_id(workspace_prop).duplicate(true)
	check("asset_draw_order_is_signed_visual_only",workspace.set_prop_draw_order(workspace_prop,-2)
		and int(workspace.prop_at_id(workspace_prop).drawOrder)==-2
		and workspace.set_prop_draw_order(workspace_prop,3)
		and int(workspace.prop_at_id(workspace_prop).drawOrder)==3
		and workspace.undo() and int(workspace.prop_at_id(workspace_prop).drawOrder)==-2
		and workspace.redo() and int(workspace.prop_at_id(workspace_prop).drawOrder)==3
		and not workspace.set_prop_draw_order(workspace_prop,11)
		and workspace.set_prop_draw_order(workspace_prop,0)
		and workspace.prop_at_id(workspace_prop)==draw_order_original)
	var workspace_ids: Array[String]=[workspace_road]
	var layer_data: Array=[{"name":"Main streets","visible":false,"locked":true,"ids":[workspace_road]}]
	check("named_layer_validates_and_hides_only_preview",workspace.set_named_layers(layer_data)
		and Workspace.preview(workspace.doc).roads.is_empty() and workspace.doc.roads.size()==1)
	check("named_layer_blocks_locked_road_edits",not workspace.bulk_properties(workspace_ids,"roads",{"width":20}))
	layer_data[0].locked=false
	layer_data[0].visible=true
	check("named_layer_unlock_allows_edit",workspace.set_named_layers(layer_data) and workspace.bulk_properties(workspace_ids,"roads",{"width":20}))
	var workspace_snapshot: Dictionary=workspace.doc.duplicate(true)
	check("custom_resize_rejects_outside_objects",not workspace.resize_custom_world(800,800) and workspace.doc==workspace_snapshot)
	check("custom_expansion_preserves_coordinates",workspace.resize_custom_world(2400,2000) and workspace.doc.world.width==2400
		and workspace.doc.roads==workspace_snapshot.roads and workspace.undo() and workspace.doc==workspace_snapshot)
	var replace_ids: Array[String]=[workspace_prop]
	check("bulk_asset_replacement_preserves_position",workspace.replace_assets(replace_ids,{"kind":"tree","name":"Tree"})
		and workspace.prop_at_id(workspace_prop).type=="oak" and workspace.prop_at_id(workspace_prop).x==1000)
	check("snapshot_restore_is_undoable",workspace.restore_snapshot(workspace_snapshot) and workspace.doc==workspace_snapshot and workspace.undo()
		and workspace.prop_at_id(workspace_prop).type=="oak")
	var measurement_points: Array[Vector2]=[Vector2.ZERO,Vector2(100,0),Vector2(100,100)]
	var metrics: Dictionary=Workspace.measure(measurement_points)
	check("measurement_distance_area_angle",is_equal_approx(metrics.length,200) and is_equal_approx(metrics.area,5000) and is_equal_approx(metrics.angle,90))
	check("measurement_road_clearance",is_equal_approx(Workspace.crossing_clearance(
		{"points":[{"x":0,"y":100},{"x":200,"y":100}],"elevation":{"start_layer":1,"end_layer":1}},
		{"points":[{"x":100,"y":0},{"x":100,"y":200}]}),6))
	var bulk_session=Session.new()
	check("bulk_fixture_loads",bulk_session.load_source())
	var bulk_ids: Array[String]=["road-0","road-1"]
	var bulk_before: Dictionary=bulk_session.doc.duplicate(true)
	check("bulk_road_width_changes_both_in_one_undo",bulk_session.bulk_properties(bulk_ids,"roads",{"width":14.0})
		and float(bulk_session.road_at_id("road-0").width)==14.0 and float(bulk_session.road_at_id("road-1").width)==14.0
		and bulk_session.history.size()==1 and bulk_session.undo() and bulk_session.doc==bulk_before)
	check("invalid_bulk_edit_is_atomic",not bulk_session.bulk_properties(bulk_ids,"roads",{"width":500.0})
		and bulk_session.doc==bulk_before and bulk_session.history.is_empty())
	check("unknown_bulk_property_is_rejected",not bulk_session.bulk_properties(bulk_ids,"roads",{"points":[]}))
	var clipboard: Dictionary=bulk_session.copy_group(bulk_ids)
	check("clipboard_copies_source_roads",clipboard.get("entries",[]).size()==2)
	var pasted: Array[String]=bulk_session.paste_group(clipboard,Vector2(1000,400))
	check("clipboard_paste_uses_new_ids_and_undo",pasted.size()==2 and pasted[0]!="road-0" and bulk_session.undo() and bulk_session.doc==bulk_before)
	check("clipboard_out_of_bounds_rejected",bulk_session.paste_group(clipboard,Vector2(-10000,-10000)).is_empty() and bulk_session.doc==bulk_before)
	var Select=preload("res://scripts/dev/native_editor_multiselect.gd")
	check("selection_filter_distinguishes_stacked_road_levels",Select.road_matches_layer({"elevation":{"start_layer":1,"end_layer":1}},1) and not Select.road_matches_layer({"elevation":{"start_layer":-1,"end_layer":-1}},1))
	bulk_session.unlocked_road_layer=1
	check("locked_ground_roads_reject_bulk_edit",not bulk_session.bulk_properties(bulk_ids,"roads",{"width":14.0}) and bulk_session.doc==bulk_before)
	bulk_session.unlocked_road_layer=99
	var original_hash: String = session.baseline_hash
	var origin_road: Dictionary = session.road_at_id("road-0")
	check("stable_source_road_id",not origin_road.is_empty())
	# Independent minimal shared-endpoint fixture. Active road-0 is a
	# closed loop and is not supposed to be joined to road-1 at its end.
	var join_session=Session.new()
	join_session.doc=Library.create("Connected endpoints fixture",1000,1000,"grass")
	var first_road: String=join_session.add_road(Vector2(100,100),Vector2(300,100))
	var second_road: String=join_session.add_road(Vector2(300,100),Vector2(500,150))
	var old_end:=Vector2(300,100)
	var new_end:=old_end+Vector2(4,3)
	check("moving_real_road_anchor_is_atomic",join_session.move_road_point(first_road,1,new_end,0.0))
	var joined: Dictionary=join_session.road_at_id(second_road)
	check("shared_endpoint_stays_connected_without_browser_approximation",Vector2(joined.points[0].x,joined.points[0].y).distance_to(new_end)<.01)
	check("road_edit_can_be_undone",join_session.undo() and Vector2(join_session.road_at_id(first_road).points[1].x,join_session.road_at_id(first_road).points[1].y).distance_to(old_end)<.01)
	check("redo_restores_both_joined_road_endpoints",join_session.redo() and Vector2(join_session.road_at_id(second_road).points[0].x,join_session.road_at_id(second_road).points[0].y).distance_to(new_end)<.01)
	# A long move is valid when its destination and the resulting geometry are valid.
	check("reject_nonfinite_road_destination",
		not session.move_road_point("road-0",0,Vector2.INF))
	check("reject_out_of_bounds_edits",
		not session.move_road_point("road-0",0,Vector2(-20,0)))
	var before_count: int = session.doc.props.size()
	var id: String = session.add_prop("house",Vector2(200,1100))
	check("new_game_asset_has_stable_source_id",
		id.begins_with("prop-native-") and
		session.doc.props.size()==before_count+1 and
		session.prop_at_id(id).assetId=="game-house" and
		is_equal_approx(float(session.prop_at_id(id).scale),Session.DEFAULT_ASSET_SCALE))
	var locator=preload("res://scripts/world/asset_locator.gd")
	var canonical: String="Map Building Assets/Buildings/Rural Building-Houses/House.png"
	var old_path: String="res://assets/Map Building Assets/Old Folder/House.png"
	check("exact_filename_recovers_moved_individual_art",locator.resolve(old_path,"Texture2D",true)=="res://assets/"+canonical)
	check("repeated_lookup_reuses_relocated_path",locator.resolve(old_path,"Texture2D",true)=="res://assets/"+canonical)
	check("missing_filename_is_not_substituted",locator.resolve("res://assets/Map Building Assets/NoSuchStreetboundRegression.png","Texture2D",true,false).is_empty())
	var project_id: String = session.add_project_prop("Buildings/House.png",
		"house",Vector2(225,1050),Vector2(12,16))
	check("native_browser_uses_same_project_asset_id_as_python_importer",
		project_id.begins_with("prop-native-") and
		session.prop_at_id(project_id).assetId==
			"project-"+canonical.sha256_text().substr(0,24) and
		session.prop_at_id(project_id).assetPath==canonical and
		is_equal_approx(float(session.prop_at_id(project_id).scale),Session.DEFAULT_ASSET_SCALE))
	check("native_project_asset_is_undoable",session.undo() and
		session.prop_at_id(project_id).is_empty())
	check("native_rejects_untrusted_asset_paths",
		session.add_project_prop("../outside.png","house",
			Vector2(225,1050),Vector2(12,16)).is_empty())
	check("placement_does_not_move_other_objects",
		session.doc.roads.size()==29 and
		session.doc.props.size()==before_count+1)
	check("authored_asset_moves_rotates_and_resizes",
		session.move_prop(id,Vector2(220,1110)) and
		session.rotate_prop(id,15) and
		session.resize_prop(id,1.15) and
		absf(float(session.prop_at_id(id).rotation)-15)<0.01 and
		absf(float(session.prop_at_id(id).scale)-Session.DEFAULT_ASSET_SCALE*1.15)<0.01)
	check("single_asset_can_move_over_350_metres",
		session.move_prop(id,Vector2(820,1110)) and
		Vector2(session.prop_at_id(id).x,session.prop_at_id(id).y)==Vector2(820,1110))
	check("group_asset_can_move_over_350_metres",
		not session.batch_entities([id],Vector2(-600,0),"move").is_empty() and
		Vector2(session.prop_at_id(id).x,session.prop_at_id(id).y)==Vector2(220,1110))
	check("authored_asset_deletion_undo_and_redo",
		session.delete_prop(id) and session.prop_at_id(id).is_empty() and
		session.undo() and not session.prop_at_id(id).is_empty() and
		session.redo() and session.prop_at_id(id).is_empty())
	session.add_prop("tree",Vector2(850,1100))
	check("dirty_state_and_unchanged_source_revision",
		session.dirty and session.baseline_hash==original_hash)
	session.discard_changes()
	check("discard_restores_clean_source_and_ids",
		not session.dirty and session.baseline_hash==original_hash and
		session.doc.props.size()==before_count and
		session.road_at_id("road-0").points==origin_road.points)
	check("runtime_procedural_assets_are_never_editable_by_position",
		session.index_of_runtime_prop({"kind":"tree","p":[200,1100]})=="")
	var adopted: String = session.adopt_runtime_prop({
		"kind":"house","seed":1892,"p":[240.0,1020.0],
		"size":[12.0,17.0],"angle":0.0
	})
	check("replaceable_original_can_be_adopted_by_stable_identity",
		adopted.begins_with("prop-native-") and
		session.prop_at_id(adopted).replaces.kind=="house" and
		int(session.prop_at_id(adopted).replaces.seed)==1892)
	check("duplicate_original_adoption_rejected",
		session.adopt_runtime_prop({
			"kind":"house","seed":1892,"p":[240.0,1020.0],
			"size":[12.0,17.0]})=="")
	check("direct_delete_hides_adopted_original_without_losing_identity",
		session.delete_prop(adopted) and
		bool(session.prop_at_id(adopted).get("hidden",false)) and
		session.undo() and not bool(session.prop_at_id(adopted).get("hidden",false)))
	var poi_prop: String = session.adopt_runtime_prop({"kind":"house","seed":1,
		"p":[240,1020],"poi":"Fixture Service House"})
	check("poi_scenery_is_directly_editable_with_stable_identity",
		poi_prop.begins_with("prop-native-") and
		session.prop_at_id(poi_prop).replaces.kind=="house")
	check("explicitly_protected_and_unstable_props_stay_safe",
		session.adopt_runtime_prop({"kind":"house","seed":2,
			"p":[240,1020],"protected":true})=="" and
		session.adopt_runtime_prop({"kind":"house",
			"p":[240,1020]})=="")
	session.discard_changes()
	var road_count: int = session.doc.roads.size()
	var native_road := session.add_road(Vector2(800,700),Vector2(840,710))
	check("draw_road_uses_unsaved_undoable_browser_source",
		native_road=="road-%d" % road_count and
		session.doc.roads.size()==road_count+1 and session.undo())
	check("road_draw_order_is_visual_and_undoable",session.redo() and
		session.set_prop_draw_order(native_road,-2) and session.road_at_id(native_road).get("drawOrder")==-2 and
		session.set_prop_draw_order(native_road,3) and session.undo() and
		session.road_at_id(native_road).get("drawOrder")==-2 and session.redo() and
		session.road_at_id(native_road).get("drawOrder")==3 and
		not session.set_prop_draw_order(native_road,11) and session.set_prop_draw_order(native_road,0) and
		not session.road_at_id(native_road).has("drawOrder"))
	session.discard_changes()
	var region_count: int = session.doc.regions.size()
	var corners: Array[Vector2] = [Vector2(310,320),Vector2(390,320),Vector2(390,370)]
	var native_region := session.add_region(corners)
	check("terrain_region_is_previewed_without_world_rebake",
		not session.initial.regions.any(func(item: Dictionary)->bool:return str(item.id)==native_region) and
		session.doc.regions.size()==region_count+1 and session.undo())
	check("terrain_draw_order_undo_redo",session.redo() and session.set_prop_draw_order(native_region,-2) and
		session.doc.regions[-1].get("drawOrder")==-2 and session.set_prop_draw_order(native_region,3) and
		session.undo() and session.doc.regions[-1].get("drawOrder")==-2 and
		session.redo() and session.doc.regions[-1].get("drawOrder")==3 and
		not session.set_prop_draw_order(native_region,11) and session.set_prop_draw_order(native_region,0) and
		session.doc.regions[-1].get("drawOrder")==0 and session.set_prop_draw_order(native_region,-1) and
		not session.doc.regions[-1].has("drawOrder"))
	session.discard_changes()
	var vertex_region:=session.add_region(corners)
	var before_vertices: Dictionary=session.region_at_id(vertex_region).duplicate(true)
	var inserted_vertex: int=session.insert_region_point(vertex_region,2,Vector2(350,345))
	check("terrain_vertex_insert_closing_edge_and_undo",
		inserted_vertex==3 and session.region_at_id(vertex_region).points.size()==4 and
		session.undo() and session.region_at_id(vertex_region)==before_vertices and
		session.redo() and session.region_at_id(vertex_region).points.size()==4)
	check("terrain_vertex_move_remove_and_triangle_minimum",
		session.move_region_point(vertex_region,3,Vector2(320,350)) and
		session.remove_region_point(vertex_region,3) and
		not session.remove_region_point(vertex_region,0) and
		session.region_at_id(vertex_region).points.size()==3)
	session.discard_changes()
	var marker_count: int = session.doc.markers.size()
	var native_marker := session.add_marker(Vector2(250,1000))
	check("native_marker_uses_browser_source_contract",
		native_marker.begins_with("marker-") and not session.initial.markers.any(func(m):return str(m.id)==native_marker) and
		session.doc.markers.size()==marker_count+1 and session.undo())
	var game: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	await process_frame
	var editor: Variant = game.native_world_editor
	if editor == null:
		editor = load("res://scripts/dev/native_world_editor.gd").new()
		editor.world = game.ground
		editor.player = game.vehicle
		editor.driving_camera = get_first_node_in_group("player_camera")
		editor.traffic_network = game.ground.get_node("AmbientTraffic").get("network")
		game.add_child(editor)
		await process_frame
	var opened: bool=editor.open_editor()
	check("actual_native_editor_opens_in_game",opened)
	if not opened:
		quit(1);return
	var published_source:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(str(preload("res://scripts/world/world_publication.gd").current().source)))
	check("native_editor_retains_all_saved_races_and_markers",editor.source_ready and editor.authoring.doc.races==published_source.get("races",[]) and editor.authoring.doc.markers==published_source.markers and editor.gizmos.draft_doc.races==published_source.get("races",[]) and editor.gizmos.draft_doc.markers==published_source.markers)
	var editor_before_count:int=editor.authoring.doc.props.size()
	check("draft_sprite_seed_matches_python_world_baker",
		editor.gizmos._source_seed("prop-native-1")==648520850 and
		editor.gizmos._source_seed("prop-native-2")==1068430632)
	check("asset_browser_is_contextual_not_always_on",
		is_instance_valid(editor.asset_dock) and not editor.asset_dock.visible)
	editor._choose_tool("place:house")
	check("asset_browser_appears_only_in_scenery_mode",
		editor.asset_dock.visible)
	editor._choose_tool("move_prop")
	check("asset_browser_hides_for_selection",
		not editor.asset_dock.visible)
	check("draw_order_is_discoverable_even_before_selection",
		editor.inspector_draw_order.visible and not editor.inspector_draw_order.editable and
		editor.inspector_draw_order.name=="DrawOrderZ")
	var terrain_source: Dictionary=editor.authoring.doc.regions[0]
	editor.source_id=str(terrain_source.id)
	editor._refresh_authoring()
	check("draw_order_control_enables_for_terrain",
		editor.inspector_draw_order.editable and
		int(editor.inspector_draw_order.value)==int(terrain_source.get("drawOrder",-1)))
	editor.source_id=""
	editor._refresh_authoring()
	editor._fit_map()
	check("fit_map_can_zoom_far_enough_to_show_the_entire_world",
		editor.editor_camera.zoom.x<0.06)
	editor._recenter()

	check("native_editor_has_searchable_asset_thumbnail_dock",
		is_instance_valid(editor.asset_grid) and
		is_instance_valid(editor.asset_search) and
		editor.asset_entries.size()>=8 and
		editor.asset_entries.any(func(asset: Dictionary) -> bool:
			return str(asset.get("path",""))=="Map Building Assets/Buildings/Rural Building-Houses/House.png"))
	var runtime_road_count: int = game.ground.data.roads.size()
	var runtime_prop_count: int = game.ground.data.props.size()
	editor._choose_tool("place:house")
	editor._source_click(Vector2(200,1100)*20.0)
	check("editor_placement_creates_undoable_source_preview",
		editor.authoring.dirty and editor.authoring.doc.props.size()==editor_before_count+1 and
		editor.gizmos.draft_doc.props.size()==editor_before_count+1)
	check("runtime_map_and_traffic_unchanged_before_rebake",
		game.ground.data.roads.size()==runtime_road_count and
		game.ground.data.props.size()==runtime_prop_count and
		editor.traffic_network.connector_count>0)
	# Existing authored scenery resolves by its authoritative ID without
	# creating a duplicate. Generated-scenery adoption is independently
	# covered with stable synthetic identities above.
	editor._discard_draft()
	var authored_idx: int=-1
	for i in game.ground.data.props.size():
		var item: Dictionary=game.ground.data.props[i]
		if str(item.get("kind","")) in ["tree","pine","palm"] and item.has("authoring_id"):
			authored_idx=i
			break
	check("real_world_has_authored_scenery_to_edit",authored_idx>=0)
	if authored_idx>=0:
		var runtime_asset: Dictionary=game.ground.data.props[authored_idx]
		editor._update_selection({"kind":"prop","index":authored_idx})
		editor._adopt_selected()
		var preview_asset: Dictionary=editor.authoring.prop_at_id(editor.source_id)
		check("authored_scenery_keeps_identity_and_never_duplicates",editor.source_id==str(runtime_asset.authoring_id) and not preview_asset.is_empty() and editor.authoring.doc.props.size()==editor_before_count)
		check("draft_asset_uses_real_game_artwork",editor.gizmos._prop_texture(preview_asset)!=null)
		check("draft_asset_has_collision_preview_node",is_instance_valid(editor.gizmos.preview_body))
		check("selection_does_not_modify_live_tree_traffic_or_physics",game.ground.data.props.size()==runtime_prop_count and editor.traffic_network.connector_count>0)
		editor._discard_draft()
	editor._choose_tool("place:house")
	editor._source_click(Vector2(200,1100)*20.0)
	editor._undo()
	check("native_undo_returns_to_original_authoring_source",
		not editor.authoring.dirty and
		editor.authoring.doc.props.size()==editor_before_count)
	editor._redo()
	check("native_redo_restores_pending_asset",editor.authoring.dirty)
	editor.close_editor()
	check("test_drive_does_not_discard_unsaved_draft",
		not editor.active and editor.authoring.dirty and not paused)
	check("reopen_retains_editable_draft",editor.open_editor() and editor.authoring.dirty)
	editor._discard_draft()
	check("discard_removes_ghosts_and_disables_apply",
		not editor.authoring.dirty and editor.apply_button.disabled and
		editor.authoring.doc.props.size()==editor_before_count)
	editor.close_editor()
	game.queue_free()
	paused = false
	print("NATIVE MAP AUTHORING: ","PASS" if errors.is_empty() else
		"FAIL "+str(errors))
	quit(0 if errors.is_empty() else 1)
