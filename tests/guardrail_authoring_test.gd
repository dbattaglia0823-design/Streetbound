extends SceneTree
## Guardrail authoring, undo/redo, source bounds, chunk ownership and
## vehicle-blocking physics use the real source session and Godot shapes.
const Session=preload("res://scripts/dev/native_map_edit_session.gd")
const PathTools=preload("res://scripts/dev/sidewalk_topology.gd")
const Guardrail=preload("res://scripts/world/guardrail_geometry.gd")
const Elevation=preload("res://scripts/world/road_elevation.gd")
const Chunk=preload("res://scripts/world/coast_chunk.gd")
const Health=preload("res://scripts/world/world_render_health.gd")
const Editor=preload("res://scripts/dev/native_world_editor.gd")
const Overview=preload("res://scripts/dev/editor_world_overview.gd")
const Scenery=preload("res://scripts/world/coast_scenery.gd")
class RailWorld extends MorrowCoast:
	func _ready()->void:pass

var failures: Array[String]=[]

func _initialize() -> void:
	call_deferred("run")

func check(label: String, ok: bool, detail: Variant="") -> void:
	print("%s %s: %s"%["PASS" if ok else "FAIL",label,str(detail)])
	if not ok:failures.append(label)

func _art_post_fixture()->void:
	var straight:=PackedVector2Array([Vector2.ZERO,Vector2(1500,0)])
	var divided:=PackedVector2Array()
	for i in range(51):divided.append(Vector2(i*30,0))
	var manual:=Guardrail.art_post_segments(straight,13.0)
	var sampled:=Guardrail.art_post_segments(divided,13.0)
	var same:=manual.size()==sampled.size() and manual.size()==30
	if same:
		for i in manual.size():same=same and manual[i].distance_to(sampled[i])<.001
	check("art_posts_independent_of_manual_vs_dense_auto_control_points",same,[manual.size(),sampled.size()])
	var scaled:=Guardrail.art_post_segments(straight,13.0,0.0,Vector2(2,1))
	check("art_post_spacing_remains_five_world_metres_even_when_manually_scaled",scaled.size()==60 and scaled[2].lerp(scaled[3],.5).is_equal_approx(Vector2(50,0)))
	var corner:=Guardrail.art_post_segments(PackedVector2Array([Vector2.ZERO,Vector2(150,0),Vector2(150,150)]),13.0)
	check("art_posts_follow_continuous_station_through_bends",corner.size()==6 and corner[4].lerp(corner[5],.5).is_equal_approx(Vector2(150,50)),corner)
	var props:Array=[
		{"kind":"guardrail","authoring_id":"prop-auto-rail-1-right-0","p":[0,0],"guardrail_points":[[0,0],[7.5,0]]},
		{"kind":"guardrail","authoring_id":"prop-auto-rail-1-right-1","p":[7.5,0],"guardrail_points":[[0,0],[8,0]]},
		{"kind":"guardrail","authoring_id":"prop-auto-rail-1-right-2","p":[25,0],"guardrail_points":[[0,0],[8,0]]},
		{"kind":"guardrail","authoring_id":"prop-auto-rail-1-left-0","p":[7.5,0],"guardrail_points":[[0,0],[8,0]]},
		{"kind":"guardrail","authoring_id":"manual-rail","p":[7.5,0],"guardrail_points":[[0,0],[8,0]]}]
	var original:=JSON.stringify(props)
	var terminal_ends:Dictionary={}
	var phases:=Guardrail.auto_art_post_phases(props,terminal_ends)
	check("art_split_phase_continues_only_for_exact_touching_owner_side",phases.get("prop-auto-rail-1-right-0")==0.0 and is_equal_approx(float(phases.get("prop-auto-rail-1-right-1",-1)),50.0) and phases.get("prop-auto-rail-1-right-2")==0.0 and phases.get("prop-auto-rail-1-left-0")==0.0 and not phases.has("manual-rail"),phases)
	var continuation:=Guardrail.art_post_segments(PackedVector2Array([Vector2.ZERO,Vector2(160,0)]),13.0,float(phases.get("prop-auto-rail-1-right-1",0)))
	check("art_split_has_no_duplicate_or_crowded_seam_post",continuation.size()==4 and continuation[0].lerp(continuation[1],.5).is_equal_approx(Vector2(50,0)) and continuation[2].lerp(continuation[3],.5).is_equal_approx(Vector2(150,0)))
	check("art_phase_index_does_not_mutate_source_or_runtime_props",JSON.stringify(props)==original)
	check("real_opening_gets_terminals_and_compiler_split_does_not",terminal_ends.get("prop-auto-rail-1-right-0")==Vector2i(1,0) and terminal_ends.get("prop-auto-rail-1-right-1")==Vector2i(0,1) and terminal_ends.get("prop-auto-rail-1-right-2")==Vector2i.ONE and terminal_ends.get("prop-auto-rail-1-left-0")==Vector2i(0,1) and terminal_ends.get("manual-rail")==Vector2i(0,1),terminal_ends)
	var both:=Guardrail.art_terminal_segments(straight,13.0,Vector2i.ONE)
	var first:=Guardrail.art_terminal_segments(straight,13.0,Vector2i(1,0))
	var none:=Guardrail.art_terminal_segments(straight,13.0,Vector2i.ZERO)
	check("blunt_plates_are_inset_and_within_actual_collision_width",both.size()==4 and first.size()==2 and none.is_empty() and both[0].x>0 and both[2].x<1500 and both[0].distance_to(both[1])<13.0 and both[2].distance_to(both[3])<13.0,both)
	var closed:Array=[
		{"kind":"guardrail","authoring_id":"prop-auto-rail-loop-left-0","p":[0,0],"guardrail_points":[[0,0],[12,0],[12,12]]},
		{"kind":"guardrail","authoring_id":"prop-auto-rail-loop-left-1","p":[12,12],"guardrail_points":[[0,0],[-12,0],[-12,-12]]}]
	var closed_ends:Dictionary={}
	Guardrail.auto_art_post_phases(closed,closed_ends)
	check("closed_split_run_has_no_fake_terminals",closed_ends.size()==2 and closed_ends.values().all(func(flags):return flags==Vector2i.ZERO),closed_ends)
	check("closed_manual_path_has_no_terminal",Guardrail.art_terminal_segments(PackedVector2Array([Vector2.ZERO,Vector2(100,0),Vector2(100,100),Vector2.ZERO]),13.0,Vector2i.ONE).is_empty())
	var touching:Array=[
		{"kind":"guardrail","authoring_id":"ground","p":[0,0],"guardrail_points":[[0,0],[10,0]],"guardrail_layers":[0]},
		{"kind":"guardrail","authoring_id":"ramp","p":[10,0],"guardrail_points":[[0,0],[10,0]],"guardrail_layers":[0,1]},
		{"kind":"guardrail","authoring_id":"upper","p":[20,0],"guardrail_points":[[0,0],[10,0]],"guardrail_layers":[1]},
		{"kind":"guardrail","authoring_id":"other_grade","p":[30,0],"guardrail_points":[[0,0],[10,0]],"guardrail_layers":[0]},
		{"kind":"guardrail","authoring_id":"real_gap","p":[30.08,0],"guardrail_points":[[0,0],[0,10]],"guardrail_layers":[1]}]
	var touching_flags:Dictionary={}
	Guardrail.auto_art_post_phases(touching,touching_flags)
	check("real_authored_grade_continuations_get_no_fake_plate",touching_flags.ground==Vector2i(1,0) and touching_flags.ramp==Vector2i.ZERO and touching_flags.upper==Vector2i(0,1),touching_flags)
	check("same_xy_other_grade_and_actual_opening_keep_real_terminals",touching_flags.other_grade==Vector2i.ONE and touching_flags.real_gap==Vector2i.ONE,touching_flags)
	Guardrail.auto_art_post_phases([],terminal_ends)
	check("clears_derived_terminal_index_after_rail_removal",terminal_ends.is_empty())

func _corner_fixture() -> void:
	var rail:=Session.AutoRails
	var roads: Array=[{"id":"road-20","width":10.0,"autoGuardrails":{"left":[0,100,0],"right":[0,100,0]}},{"id":"road-21","width":10.0,"autoGuardrails":{"left":[0,100,0],"right":[0,100,0]}}]
	var paths: Dictionary={"road-20":PackedVector2Array([Vector2(100,200),Vector2(300,200)]),"road-21":PackedVector2Array([Vector2(300,200),Vector2(300,500)])}
	var curve: Array=[]
	for i in 25:
		var t:=float(i)/24.0
		var p:=Vector2(270,200).lerp(Vector2(300,200),t).lerp(Vector2(300,200).lerp(Vector2(300,230),t),t)
		curve.append([p.x,p.y])
	var joins: Array=[{"p":[300,200],"radius":40.0,"continuous_bend":true,"bend_path":curve,"approaches":[{"road":20,"side":-1,"station":170.0},{"road":21,"side":1,"station":30.0}]}]
	var joined: Array[PackedVector2Array]=rail.preview(roads,paths,Rect2(0,0,800,800),1.0,joins)
	check("both_rails_follow_rounded_road_join",joined.size()==2,joined.size())
	for run in joined:
		check("joined_rail_reaches_both_road_ends",absf(run[0].x-100)<.01 and absf(run[-1].y-500)<.01)
	var corner: Dictionary={"id":"road-22","width":10.0,"autoGuardrails":{"left":[0,100,12],"right":[0,100,12]}}
	var sharp: Dictionary={"road-22":PackedVector2Array([Vector2(100,200),Vector2(300,200),Vector2(300,500)])}
	var sharp_runs: Array[PackedVector2Array]=rail.preview([corner],sharp,Rect2(0,0,800,800),1.0)
	check("wide_offset_sharp_corner_is_continuous_on_both_sides",sharp_runs.size()==2,sharp_runs.size())
	for run in sharp_runs:
		check("sharp_rail_reaches_both_road_ends",absf(run[0].x-100)<.01 and absf(run[-1].y-500)<.01)

func _rail(id:String,center:Vector2,half:float,layers:Variant=null)->Dictionary:
	var prop:Dictionary={"kind":"guardrail","p":[center.x,center.y],"size":[half*2+.65,.65],"angle":0.0,"seed":1,"radius":0,"color":"bdb9a7","solid":false,"authoring_id":id,"guardrail_points":[[-half,0],[half,0]],"guardrail_width":.65,"guardrail_scale":[1,1]}
	if layers!=null:prop.guardrail_layers=layers
	return prop

func _hit_rail(at:Vector2,layer:int,id:String)->bool:
	var query:=PhysicsRayQueryParameters2D.create((at-Vector2(0,1))*20.0,(at+Vector2(0,1))*20.0,Elevation.collision_bits(1,float(layer)*Elevation.HEIGHT_M))
	var hit:=root.world_2d.direct_space_state.intersect_ray(query)
	if hit.is_empty():return false
	var shape:Node=hit.collider.shape_owner_get_owner(hit.collider.shape_find_owner(int(hit.shape)))
	return str(shape.get_meta("draft_prop_id",""))==id

func _graded_chunk_fixture()->void:
	var fixture:=RailWorld.new()
	fixture.chunk_m=192.0
	var props:Array=[_rail("old-ground",Vector2(70,40),16),_rail("dual-ramp",Vector2(70,60),16,[0,1]),_rail("raised",Vector2(192,80),24,[1]),_rail("upper-two",Vector2(70,100),16,[2])]
	var lower_art:=_rail("lower-art",Vector2(70,120),16,[0])
	lower_art.guardrail_art_layer=1
	props.append(lower_art)
	var cells:Dictionary={"0,0":{"props":[0,1,2,3,4]},"1,0":{"props":[2]}}
	fixture.data={"format":"streetbound.streamed-world","version":1,"units":"metres","pixels_per_metre":20,"size":[384,192],"chunk_size":192,"roads":[],"segments":[],"props":props,"chunks":cells,"spawn":[50,120],"junctions":[],"walls":[],"terrain":[],"surface_index":{},"editor_custom_test_drive":true}
	check("native_health_accepts_valid_graded_archive",Health.audit(fixture.data).compatible)
	var invalid:=fixture.data.duplicate(true)
	invalid.props[2].guardrail_layers=[0,2]
	check("native_health_rejects_invalid_graded_archive",not Health.audit(invalid).compatible)
	invalid=fixture.data.duplicate(true)
	invalid.props[2].kind="building"
	check("native_health_rejects_nonrail_layer_metadata",not Health.audit(invalid).compatible)
	invalid=fixture.data.duplicate(true)
	invalid.props[4].guardrail_art_layer=2
	check("native_health_rejects_excessive_art_layer",not Health.audit(invalid).compatible)
	invalid=fixture.data.duplicate(true)
	invalid.props[4].erase("guardrail_layers")
	check("native_health_requires_explicit_collision_layers_for_art_override",not Health.audit(invalid).compatible)
	root.add_child(fixture)
	var chunks:Array=[]
	for cell in [Vector2i(0,0),Vector2i(1,0)]:
		var node:=Chunk.new()
		node.setup(fixture,cell,cells["%d,%d"%[cell.x,cell.y]])
		check("actual_chunk_built_"+str(cell),node.setup_complete,node.setup_error)
		if not node.setup_complete:
			node.free();fixture.queue_free();return
		fixture.add_child(node)
		chunks.append(node)
	for i in 3:await physics_frame
	var lower:Node=chunks[0]
	var upper:Node=chunks[1]
	check("ground_rail_keeps_old_body",lower.collider_body.collision_layer==1 and _hit_rail(Vector2(70,40),0,"old-ground") and not _hit_rail(Vector2(70,40),1,"old-ground"))
	var mask:=Elevation.collision_bits(1,6.0)
	var dual:=mask|1
	var second:=Elevation.collision_bits(1,12.0)
	check("raised_rail_actual_collider_is_independent",lower.graded_guardrail_bodies.has(mask) and upper.graded_guardrail_bodies.has(mask) and lower.graded_guardrail_bodies[mask].get_child_count()+upper.graded_guardrail_bodies[mask].get_child_count()==6 and _hit_rail(Vector2(180,80),1,"raised") and _hit_rail(Vector2(204,80),1,"raised") and not _hit_rail(Vector2(180,80),0,"raised") and not _hit_rail(Vector2(204,80),2,"raised"))
	check("transition_rail_hits_exact_adjacent_grades",lower.graded_guardrail_bodies.has(dual) and _hit_rail(Vector2(70,60),0,"dual-ramp") and _hit_rail(Vector2(70,60),1,"dual-ramp") and not _hit_rail(Vector2(70,60),2,"dual-ramp"))
	check("second_deck_rail_never_blocks_first_or_ground",lower.graded_guardrail_bodies.has(second) and _hit_rail(Vector2(70,100),2,"upper-two") and not _hit_rail(Vector2(70,100),0,"upper-two") and not _hit_rail(Vector2(70,100),1,"upper-two"))
	var ground_art:=lower.get_node_or_null("GuardrailClip")
	var raised_art:=lower.get_node_or_null("GuardrailClipLayer_1")
	var second_art:=lower.get_node_or_null("GuardrailClipLayer_2")
	check("raised_clipped_art_above_correct_deck",is_instance_valid(ground_art) and ground_art.z_index==6 and is_instance_valid(raised_art) and raised_art.z_index==22 and is_instance_valid(second_art) and second_art.z_index==38)
	check("lower_ramp_art_draws_above_deck_but_collides_ground_only",is_instance_valid(raised_art) and raised_art.get_child(0).prop_list.any(func(p):return p.authoring_id=="lower-art") and _hit_rail(Vector2(70,120),0,"lower-art") and not _hit_rail(Vector2(70,120),1,"lower-art"))
	# Draft visibility masks must invalidate real nested ground and elevated
	# canvases and disable the matching baked body shapes only. A mask on an
	# elevated rail must not remove another grade or neighbouring owner.
	var draw_counts:Array[int]=[0,0]
	ground_art.get_child(0).draw.connect(func():draw_counts[0]+=1)
	raised_art.get_child(0).draw.connect(func():draw_counts[1]+=1)
	var hidden:Dictionary={"authored:old-ground":true,"authored:raised":true}
	Scenery.editor_hidden=hidden
	Overview.redraw_scenery(lower);Overview.redraw_scenery(upper)
	Editor.apply_baked_prop_mask(lower,hidden);Editor.apply_baked_prop_mask(upper,hidden)
	for i in 3:await physics_frame
	check("editor_mask_invalidates_nested_rail_art",draw_counts[0]>0 and draw_counts[1]>0,draw_counts)
	check("editor_mask_disables_exact_ground_and_graded_shapes",not _hit_rail(Vector2(70,40),0,"old-ground") and not _hit_rail(Vector2(180,80),1,"raised") and not _hit_rail(Vector2(204,80),1,"raised") and _hit_rail(Vector2(70,60),0,"dual-ramp") and _hit_rail(Vector2(70,60),1,"dual-ramp"))
	Overview.apply_layers(lower,{"terrain":true,"roads":true,"scenery":false})
	check("scenery_visibility_applies_to_all_rail_clip_holders",not ground_art.visible and not raised_art.visible and not second_art.visible)
	Overview.apply_layers(lower,{"terrain":true,"roads":true,"scenery":true})
	check("scenery_toggle_restores_rail_clip_holders",ground_art.visible and raised_art.visible and second_art.visible)
	Scenery.editor_hidden={}
	Overview.redraw_scenery(lower);Overview.redraw_scenery(upper)
	Editor.apply_baked_prop_mask(lower,{},true);Editor.apply_baked_prop_mask(upper,{},true)
	for i in 3:await physics_frame
	check("editor_mask_clear_restores_ground_and_graded_collision",_hit_rail(Vector2(70,40),0,"old-ground") and _hit_rail(Vector2(180,80),1,"raised") and _hit_rail(Vector2(204,80),1,"raised") and not _hit_rail(Vector2(180,80),0,"raised"))
	lower.set_stream_active(false)
	for i in 3:await physics_frame
	check("deactivated_chunk_has_no_graded_collider_but_neighbor_survives",not _hit_rail(Vector2(180,80),1,"raised") and not _hit_rail(Vector2(70,60),0,"dual-ramp") and _hit_rail(Vector2(204,80),1,"raised"))
	lower.set_stream_active(true)
	for i in 3:await physics_frame
	check("reactivated_chunk_restores_exact_grade_masks",_hit_rail(Vector2(180,80),1,"raised") and _hit_rail(Vector2(70,60),0,"dual-ramp") and not _hit_rail(Vector2(180,80),0,"raised"))
	fixture.queue_free()
	for i in 2:await physics_frame

func run() -> void:
	_art_post_fixture()
	_corner_fixture()
	var session=Session.new()
	check("loads_existing_source",session.load_source(),session.last_error)
	if session.doc.is_empty():
		quit(1)
		return
	var roads_before: int=session.doc.roads.size()
	var props_before: int=session.doc.props.size()
	var points: Array[Vector2]=[Vector2(300,300),Vector2(340,300),Vector2(370,330)]
	var guard_id: String=session.add_guardrail(points,.65)
	check("draw_like_roads_creates_one_editable_path",not guard_id.is_empty() and
		session.doc.props.size()==props_before+1 and session.doc.roads.size()==roads_before)
	var prop: Dictionary=session.prop_at_id(guard_id)
	check("guardrail_has_real_width_and_three_control_points",
		str(prop.get("type",""))=="guardrail" and
		is_equal_approx(float(prop.get("guardrailWidth",0)),.65) and
		(prop.get("guardrailPoints",[]) as Array).size()==3)
	var geometry: Array[Vector2]=PathTools.world_points(prop)
	check("authored_rail_points_roundtrip_in_world_metres",
		geometry.size()==3 and geometry[0].distance_to(points[0])<.001 and
		geometry[2].distance_to(points[2])<.001)
	check("path_anchor_reshapes_without_changing_roads",
		session.move_sidewalk_point(guard_id,1,Vector2(342,314)) and
		session.doc.roads.size()==roads_before,session.last_error)
	geometry=PathTools.world_points(session.prop_at_id(guard_id))
	check("rail_anchor_changes_saved_geometry",
		geometry[1].distance_to(Vector2(342,314))<.001,geometry)
	check("undo_restores_prior_guardrail_path",session.undo() and
		PathTools.world_points(session.prop_at_id(guard_id))[1].distance_to(points[1])<.001)
	check("redo_restores_guardrail_handle",session.redo() and
		PathTools.world_points(session.prop_at_id(guard_id))[1].distance_to(Vector2(342,314))<.001)
	var duplicate_id: String=session.duplicate_entity(guard_id)
	check("duplicate_retains_independent_solid_path",
		not duplicate_id.is_empty() and
		(session.prop_at_id(duplicate_id).get("guardrailPoints",[]) as Array).size()==3)
	var before_count: int=session.doc.props.size()
	check("rejects_out_of_bounds_guardrails",
		session.add_guardrail([Vector2(-400,20),Vector2(50,20)],.65).is_empty() and
		session.doc.props.size()==before_count)
	check("rejects_invalid_guardrail_width",
		session.add_guardrail(points,3.0).is_empty() and
		session.doc.props.size()==before_count)
	var raised_id:=session.add_guardrail([Vector2(310,360),Vector2(340,360)],.65,[1])
	check("native_add_preserves_explicit_raised_grade",not raised_id.is_empty() and session.prop_at_id(raised_id).guardrailLayers==[1])
	var raised_copy:=session.duplicate_entity(raised_id)
	check("native_duplicate_preserves_grade",not raised_copy.is_empty() and session.prop_at_id(raised_copy).guardrailLayers==[1])
	check("native_rejects_nonadjacent_grade",session.add_guardrail(points,.65,[0,2]).is_empty())
	var lower_art_id:=session.add_guardrail([Vector2(310,380),Vector2(340,380)],.65,[0],1)
	check("native_authoring_keeps_separate_art_level",not lower_art_id.is_empty() and int(session.prop_at_id(lower_art_id).guardrailArtLayer)==1 and session.prop_at_id(lower_art_id).guardrailLayers==[0])
	check("native_authoring_rejects_invalid_art_level",session.add_guardrail(points,.65,[0],2).is_empty() and session.add_guardrail(points,.65,null,1).is_empty())
	var serialized: Variant=JSON.parse_string(JSON.stringify(session.doc))
	check("saved_source_keeps_guardrail_geometry",
		serialized is Dictionary and
		(serialized.get("props",[]) as Array).size()==session.doc.props.size())
	var ground_id: String=""
	for road in session.doc.roads:
		if Session.AutoRails.ground(road):ground_id=str(road.id);break
	check("ground road available",not ground_id.is_empty())
	if not ground_id.is_empty():
		check("road linked left and right ranges",session.set_auto_guardrails(ground_id,{"left":[10,70],"right":[0,100]}),session.last_error)
		check("independent guardrail gaps",session.set_auto_guardrails(ground_id,{"left":[10,70,0],"right":[0,100,25]}) and float(session.road_at_id(ground_id).autoGuardrails.right[2])==25.0)
		check("reject invalid gaps",not session.set_auto_guardrails(ground_id,{"left":[0,100,-1]}) and not session.set_auto_guardrails(ground_id,{"right":[0,100,101]}))
		var preview_road: Dictionary={"id":"test","width":10.0,"autoGuardrails":{"left":[0,100,0],"right":[0,100,25]}}
		var preview_paths: Dictionary={"test":PackedVector2Array([Vector2(100,300),Vector2(200,300)])}
		var runs: Array[PackedVector2Array]=Session.AutoRails.preview([preview_road],preview_paths,Rect2(0,0,800,800),1.0)
		check("preview uses independent physical gaps",runs.size()==2 and is_equal_approx(runs[0][0].y,294.675) and is_equal_approx(runs[1][0].y,330.325))
		check("reject reversed range",not session.set_auto_guardrails(ground_id,{"left":[80,20]}))
		check("remove road linked rails",session.set_auto_guardrails(ground_id,{}))
		check("undo restores ranges",session.undo() and session.road_at_id(ground_id).has("autoGuardrails"))
		check("redo removes ranges",session.redo() and not session.road_at_id(ground_id).has("autoGuardrails"))
	var owner_a:=StaticBody2D.new()
	owner_a.collision_layer=1
	owner_a.collision_mask=0
	root.add_child(owner_a)
	var owner_b:=StaticBody2D.new()
	owner_b.collision_layer=1
	owner_b.collision_mask=0
	root.add_child(owner_b)
	var across:=PackedVector2Array([Vector2(180,310),Vector2(210,310)])
	var count_a: int=Guardrail.collision_shapes(owner_a,across,.65,Vector2.ZERO,
		Rect2(Vector2(0,288),Vector2(192,192)))
	var count_b: int=Guardrail.collision_shapes(owner_b,across,.65,Vector2.ZERO,
		Rect2(Vector2(192,288),Vector2(192,192)))
	check("cross_chunk_rails_have_unique_collision_span_owners",
		count_a+count_b==4 and count_a>0 and count_b>0,[count_a,count_b])
	await physics_frame
	var query:=PhysicsRayQueryParameters2D.create(Vector2(185,309)*20.0,
		Vector2(185,311)*20.0)
	query.collision_mask=1
	var hit: Dictionary=root.world_2d.direct_space_state.intersect_ray(query)
	check("guardrail_hitbox_stops_real_vehicle_collision_ray",
		not hit.is_empty() and hit.collider==owner_a,str(hit))
	owner_a.queue_free()
	owner_b.queue_free()
	await _graded_chunk_fixture()
	print("GUARDRAIL AUTHORING: ","PASS" if failures.is_empty() else "FAIL "+str(failures))
	quit(0 if failures.is_empty() else 1)
