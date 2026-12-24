extends SceneTree
const Review=preload("res://scripts/dev/native_parking_review.gd")
const Library=preload("res://scripts/dev/native_map_library.gd")
const Session=preload("res://scripts/dev/native_map_edit_session.gd")
var failures:=0
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,str(detail)])
	if not ok:failures+=1

func run()->void:
	OS.set_environment("STREETBOUND_MAP_LIBRARY","user://parking-review-%d"%Time.get_ticks_usec())
	OS.set_environment("STREETBOUND_EDITOR_RECOVERY_PATH","user://parking-review-recovery-%d.json"%Time.get_ticks_usec())
	var pointer_hash:=FileAccess.get_sha256("res://worlds/active-world.json")
	var game:Node=load("res://scenes/world_editor.tscn").instantiate()
	root.add_child(game)
	for i in 6:await process_frame
	var e=game.native_world_editor
	check("actual_native_editor_ready",e.active and e.source_ready)
	var doc:=Library.create("Parking Review Fixture",1000,1000,"grass")
	var session:=Session.new()
	session.doc=doc
	var road_id:=session.add_road_path([Vector2(100,300),Vector2(300,300)],{"width":12,"roadClass":"city","surface":"asphalt"})
	check("fixture_surface_road",not road_id.is_empty())
	for road in session.doc.roads:road.elevation={"start_layer":0,"end_layer":0}
	var rail:Dictionary=session.doc.roads[0].duplicate(true)
	rail.id="road-1";rail.roadClass="railway";rail.name="Rail"
	rail.points=[{"x":100,"y":310},{"x":300,"y":310}]
	session.doc.roads.append(rail)
	var paths:=Review.road_paths(session.doc.roads)
	check("all_zero_road_is_eligible_but_rail_is_not",paths.size()==1 and str(paths[0].id)==road_id)
	var raised:Dictionary=rail.duplicate(true);raised.roadClass="city";raised.elevation={"start_layer":0,"end_layer":0,"point_layers":[0,1,0]}
	check("nonzero_profile_ineligible",Review.road_paths([raised]).is_empty())
	var file:=Library.save(session.doc,"parking-review.world.json")
	check("fixture_saved",not file.is_empty())
	e.map_switcher.activate(e,session.doc,file,false)
	e._parking_tool()
	e._source_click(Vector2(170,315)*20)
	e._source_click(Vector2(230,355)*20)
	e._finish_shape()
	var lot_id:String=e.source_id
	check("native_draw_switches_to_access_inspector",e.tool_name=="move_prop" and e.inspector_parking_panel.visible and e.inspector_parking_access.text.contains("Entrance preview"),e.inspector_parking_access.text)
	check("connected_preview_has_shared_polygon",str(e.gizmos.selected_parking_review.get("road_id",""))==road_id and e.gizmos.selected_parking_review.get("polygon",PackedVector2Array()).size()==4,e.gizmos.selected_parking_review)
	var lot:Dictionary=e.authoring.prop_at_id(lot_id).duplicate(true)
	var plain:=lot.duplicate(true);plain.erase("parkingOutline")
	var review:=Review.review(Review.lot_instance(plain),paths)
	check("rectangular_palette_lot_also_previews",review.status=="candidate")
	var second:Dictionary=session.doc.roads[0].duplicate(true)
	second.id="road-2";second.name="Opposite"
	second.points=[{"x":100,"y":370},{"x":300,"y":370}]
	review=Review.review(Review.lot_instance(lot),Review.road_paths([session.doc.roads[0],second]))
	check("multiple_equal_routes_warn_review",review.status=="review" and review.text.to_lower().contains("another road"),review)
	var near_end:=lot.duplicate(true);near_end.x=100
	review=Review.review(Review.lot_instance(near_end),paths)
	check("road_end_warns",review.status=="review" and review.text.to_lower().contains("road end"))
	e.inspector_y.value=700
	check("move_lot_refreshes_unattached_warning",e.inspector_parking_access.text.contains("No valid ground-road") and e.gizmos.selected_parking_review.status=="unattached",e.inspector_parking_access.text)
	e._undo()
	check("undo_restores_access",e.gizmos.selected_parking_review.status=="candidate")
	var rebuilds:int=e.gizmos.scenery_rebuild_count
	check("road_move_accepted",e.authoring.edit_entity(road_id,{},Vector2(200,200)))
	e._refresh_authoring()
	var rendered:Dictionary=e.gizmos.preview_scenery.prop_list[int(e.gizmos.preview_indices[lot_id])]
	check("road_edit_refreshes_review_and_throat_without_prop_rebuild",e.gizmos.selected_parking_review.status=="unattached" and not rendered.has("road_access") and e.gizmos.scenery_rebuild_count==rebuilds)
	e._undo()
	check("road_undo_restores_throat",e.gizmos.selected_parking_review.status=="candidate" and rendered.has("road_access"))
	check("save_native_map_roundtrip",e.map_switcher.save_current(e,false) and e.map_switcher.open_saved(e,file))
	e.source_id=lot_id;e._refresh_authoring()
	check("reload_restores_exact_authoring_and_live_review",e.authoring.prop_at_id(lot_id)==lot and e.inspector_parking_access.text.contains("Entrance preview") and e.gizmos.selected_parking_review.status=="candidate")
	check("no_saved_access_metadata_or_activation",not e.authoring.prop_at_id(lot_id).has("road_access") and FileAccess.get_sha256("res://worlds/active-world.json")==pointer_hash)
	e.close_editor()
	print("NATIVE PARKING REVIEW: %s"%["PASS" if failures==0 else "FAIL"])
	quit(0 if failures==0 else 1)
