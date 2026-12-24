extends SceneTree
## Pure conservative render-ink broad phase. Actual native pixel equality
## is separately checked by native_editor_scenery_capture_parity.gd (real GL).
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
	check("uncertain_textured_landmark_and_parking_ink_always_retained",Cache.prop_may_render_in(texture,region) and Cache.prop_may_render_in(poi,region) and Cache.prop_may_render_in(parking,region))
	check("path_crossing_region_from_far_pivot_remains_rendered",Cache.prop_may_render_in(crossing,region) and Cache.prop_may_render_in(rotated,region))
	check("remote_path_safely_excluded",not Cache.prop_may_render_in(remote,region))
	check("nonzero_origin_uses_canvas_local_geometry",Cache.prop_may_render_in(far,region,Vector2(80,80)))
	var source:Array[Dictionary]=[leaves,far,texture,crossing,remote,rotated,parking]
	var snapshot:=source.duplicate(true)
	var captured:=Cache.capture_props(source,region,Vector2.ZERO)
	check("capture_preserves_exact_source_order_and_records",captured==[leaves,texture,crossing,rotated,parking] and source==snapshot)
	print("NATIVE EDITOR SCENERY CAPTURE BOUNDS: ","PASS" if failures==0 else "FAIL")
	quit(0 if failures==0 else 1)
func check(label:String,ok:bool)->void:
	print("%s %s"%["PASS" if ok else "FAIL",label])
	if not ok:failures+=1
