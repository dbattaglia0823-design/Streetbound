extends SceneTree
## Pure conservative render-ink broad phase. Actual native pixel equality
## is separately checked by native_editor_scenery_capture_parity.gd (real GL).
const Scenery=preload("res://scripts/world/coast_scenery.gd")
const Cache=preload("res://scripts/dev/editor_draft_scenery_cache.gd")
var failures:=0
func _initialize()->void:
	var region:=Rect2(0,0,1000,800)
	var leaves:Dictionary={"kind":"tree","p":[20,20],"size":[7,7]}
	var edge:Dictionary={"kind":"tree","p":[51,20],"size":[7,7]}
	var far:Dictionary={"kind":"pine","p":[100,100],"size":[7,7]}
	var lamp:Dictionary={"kind":"lamp","p":[51,20],"size":[.2,.2]}
	var texture:Dictionary={"kind":"tree","asset_path":"arbitrary-original.png","p":[100,100],"size":[7,7]}
	var poi:Dictionary={"kind":"tree","poi":"label","p":[100,100],"size":[7,7]}
	var parking:Dictionary={"kind":"lot","p":[100,100],"size":[20,25]}
	var crossing:Dictionary={"kind":"guardrail","p":[100,20],"angle":0.0,"guardrail_scale":[1.0,1.0],"guardrail_width":.65,"guardrail_points":[[-90.0,0.0],[-30.0,0.0]]}
	var remote:Dictionary={"kind":"guardrail","p":[100,100],"angle":0.0,"guardrail_scale":[1.0,1.0],"guardrail_width":.65,"guardrail_points":[[0.0,0.0],[20.0,0.0]]}
	var rotated:Dictionary={"kind":"sidewalk","p":[70,20],"angle":PI*.5,"sidewalk_scale":[1.0,2.0],"sidewalk_width":3.0,"sidewalk_points":[[0.0,0.0],[0.0,25.0]]}
	check("known_canopy_and_fixed_lamp_retain_overhanging_visible_ink",Cache.prop_may_render_in(leaves,region) and Cache.prop_may_render_in(edge,region) and Cache.prop_may_render_in(lamp,region))
	check("known_far_ink_skipped_without_touching_collision_or_source",not Cache.prop_may_render_in(far,region))
	check("uncertain_textured_landmark_ink_retained",Cache.prop_may_render_in(texture,region) and Cache.prop_may_render_in(poi,region))
	var authored:Dictionary={"kind":"building","asset_path":"Map Building Assets/Buildings/ConnectedBuilding1.png","p":[100,100],"size":[11,11],"angle":.7}
	var near_art:=authored.duplicate(true);near_art.p=[51,20]
	check("original_sprite_far_culled_but_rotated_edge_retained",not Cache.prop_may_render_in(authored,region) and Cache.prop_may_render_in(near_art,region))
	check("remote_parking_bounds_culled",not Cache.prop_may_render_in(parking,region))
	var near_lot:=parking.duplicate(true);near_lot.p=[70,20];near_lot.road_access={"entry":[-10,0],"road":[-35,0],"outward":[-1,0]}
	check("parking_throat_from_offscreen_pivot_remains",Cache.prop_may_render_in(near_lot,region))
	check("path_crossing_region_from_far_pivot_remains_rendered",Cache.prop_may_render_in(crossing,region) and Cache.prop_may_render_in(rotated,region))
	check("remote_path_safely_excluded",not Cache.prop_may_render_in(remote,region))
	check("nonzero_origin_uses_canvas_local_geometry",Cache.prop_may_render_in(far,region,Vector2(80,80)))
	var source:Array[Dictionary]=[leaves,far,texture,crossing,remote,rotated,parking]
	var snapshot:=source.duplicate(true)
	var captured:=Cache.capture_props(source,region,Vector2.ZERO)
	check("capture_preserves_exact_source_order_and_records",captured==[leaves,texture,crossing,rotated] and source==snapshot)
	var canvas:=Scenery.new()
	canvas.prop_list=source
	canvas.set_editor_cull(region,true)
	check("cached_editor_cull_matches_reference_order",canvas._editor_visible_props==captured)
	var builds:=canvas.editor_bounds_rebuild_count
	canvas.set_editor_cull(region.grow(2),true)
	check("panning_reuses_conservative_bounds",canvas.editor_bounds_rebuild_count==builds and canvas._editor_visible_props==captured)
	canvas.prop_list=[far]
	canvas.set_editor_cull(region.grow(4),true)
	check("new_source_invalidates_render_bounds",canvas.editor_bounds_rebuild_count==builds+1 and canvas._editor_visible_props.is_empty())
	canvas.free()
	print("NATIVE EDITOR SCENERY CAPTURE BOUNDS: ","PASS" if failures==0 else "FAIL")
	quit(0 if failures==0 else 1)
func check(label:String,ok:bool)->void:
	print("%s %s"%["PASS" if ok else "FAIL",label])
	if not ok:failures+=1
