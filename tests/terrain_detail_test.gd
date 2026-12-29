extends SceneTree
## Verify the new terrain presentation is integrated without replacing the
## original surface lookup, road shader or streamed 192m world layout.
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func check(name: String, passed: bool, detail: Variant = "") -> void:
	print("%s %s: %s" % ["PASS" if passed else "FAIL", name, detail])
	if not passed:
		failures.append(name)

func edge_style_at(patches: Array,point: Vector2) -> String:
	for patch in patches:
		if Rect2(patch.rect).has_point(point):return str(patch.kind)
	return ""


func check_edge_extension() -> void:
	var Edge=preload("res://scripts/world/map_edge_terrain.gd")
	var Chunk=preload("res://scripts/world/coast_chunk.gd")
	var extent:=Vector2(250,370) # deliberately not a multiple of 192
	var regions: Array=[
		{"kind":"forest","color":"658768","points":[[0,0],[250,0],[250,370],[0,370]]},
		{"kind":"ocean","color":"82b5b5","points":[[160,0],[250,0],[250,370],[160,370]],"editor_draw_order":-2},
		{"kind":"beach","color":"d7c89b","points":[[160,140],[250,140],[250,180],[160,180]],"editor_draw_order":1}]
	var patches: Array=Edge.build_patches(extent,regions,true,100.0)
	check("ocean_continues_at_east_and_north_edges",edge_style_at(patches,Vector2(280,100))=="ocean" and edge_style_at(patches,Vector2(200,-20))=="ocean")
	check("beach_and_land_continue_without_water_override",edge_style_at(patches,Vector2(280,160))=="beach" and edge_style_at(patches,Vector2(-50,100))=="forest" and edge_style_at(patches,Vector2(80,400))=="forest",[edge_style_at(patches,Vector2(280,160)),edge_style_at(patches,Vector2(-50,100)),edge_style_at(patches,Vector2(80,400))])
	check("corner_water_and_land_remain_consistent",edge_style_at(patches,Vector2(280,400))=="ocean" and edge_style_at(patches,Vector2(-50,-50))=="forest",[edge_style_at(patches,Vector2(280,400)),edge_style_at(patches,Vector2(-50,-50))])
	var ordered: Array=Edge._ordered_regions(regions,true)
	check("edge_base_precedes_negative_and_positive_regions",ordered.size()==3 and ordered[0].kind=="forest" and ordered[1].kind=="ocean" and ordered[2].kind=="beach")
	check("edge_inset_classifies_land_and_water",Edge._material_at(Vector2(.001,.001),ordered).kind=="forest" and Edge._material_at(Vector2(249.999,160),ordered).kind=="beach")
	var sum_area:=0.0
	var no_overlap:=true
	for i in patches.size():
		var rect: Rect2=patches[i].rect
		sum_area+=rect.get_area()
		no_overlap=no_overlap and not rect.intersects(Rect2(Vector2.ZERO,extent))
		for j in range(i+1,patches.size()):
			no_overlap=no_overlap and not rect.intersects(patches[j].rect)
	check("exterior_ring_has_no_gaps_or_interior_overdraw",no_overlap and is_equal_approx(sum_area,(extent+Vector2.ONE*200.0).x*(extent+Vector2.ONE*200.0).y-extent.x*extent.y),sum_area)
	check("partial_boundary_chunk_grass_stops_at_map_edge",Chunk.playable_ground_rect(Vector2(192,192),Vector2(192,192),extent)==Rect2(0,0,58*20,178*20))
	check("entirely_outside_chunk_has_no_default_grass",not Chunk.playable_ground_rect(Vector2(384,0),Vector2(192,192),extent).has_area())
	var blank: Array=Edge.build_patches(extent,[],false,100.0)
	check("unpainted_map_edges_default_to_grass",edge_style_at(blank,Vector2(-20,100))=="grass")


func check_transition_policy() -> void:
	var Ground=preload("res://scripts/world/coast_chunk.gd")
	var rectangle:=PackedVector2Array([Vector2(0,0),Vector2(60,0),Vector2(60,60),Vector2(0,60)])
	var natural:=PackedVector2Array([Vector2(5,10),Vector2(30,5),Vector2(50,12),Vector2(55,45),Vector2(16,55)])
	var raw: Array=[]
	for point in natural:raw.append([point.x,point.y])
	var base: Dictionary={"kind":"grass","points":[[0,0],[100,0],[100,100],[0,100]],"editor_base_terrain":true}
	var forest: Dictionary={"kind":"forest","points":raw,"editor_draw_order":1}
	check("intentional_hard_ground_and_rectangular_biomes",Ground.terrain_transition_width("grass",rectangle)==0.0 and Ground.terrain_transition_width("forest",rectangle)==0.0 and Ground.terrain_transition_width("dirt",natural)==0.0 and Ground.terrain_transition_width("gravel",natural)==0.0 and Ground.terrain_transition_width("farmland",natural)==0.0 and Ground.terrain_transition_width("city",natural)==0.0)
	check("distinct_natural_boundary_retains_short_feather",Ground.terrain_transition_widths([base,forest])[1]==2.0 and Ground.terrain_transition_width("beach",natural)==1.25)
	var paved:=base.duplicate();paved.kind="city"
	var water:=base.duplicate();water.kind="ocean"
	var duplicate:=base.duplicate();duplicate.kind="forest"
	check("incompatible_and_same_material_underlays_do_not_bleed",Ground.terrain_transition_widths([paved,forest])[1]==0.0 and Ground.terrain_transition_widths([water,forest])[1]==0.0 and Ground.terrain_transition_widths([duplicate,forest])[1]==0.0)
	var later: Dictionary={"kind":"city","points":base.points,"editor_draw_order":2}
	check("later_paint_does_not_affect_boundary_policy",Ground.terrain_transition_widths([base,later,forest])[2]==2.0)
	var crown: Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://worlds/published/world-27a2516999ca967e3cf0.world.json"))
	var policies:=Ground.terrain_transition_widths(crown.terrain)
	var grass_count:=0;var soft_count:=0
	for i in crown.terrain.size():
		if str(crown.terrain[i].kind)=="grass" and float(policies.get(i,-1))==0.0:grass_count+=1
		if float(policies.get(i,0))>0.0:soft_count+=1
	check("production_rectangles_no_longer_fade",grass_count>=88 and soft_count>0 and soft_count<15,[grass_count,soft_count])


func rectangle(a:Vector2,b:Vector2)->Array:
	return [{"x":a.x,"y":a.y},{"x":b.x,"y":a.y},{"x":b.x,"y":b.y},{"x":a.x,"y":b.y}]

func check_editor_incremental_terrain()->void:
	var Terrain=preload("res://scripts/dev/custom_map_terrain.gd")
	var terrain:=Terrain.new();root.add_child(terrain)
	var source:Dictionary={"world":{"width":1000,"height":800,"base":"grass"},"regions":[
		{"id":"lake","biome":"lake","points":rectangle(Vector2(100,100),Vector2(200,200))},
		{"id":"remote","biome":"dirt","points":rectangle(Vector2(300,300),Vector2(330,330))},
		{"id":"shore","biome":"dirt","points":rectangle(Vector2(190,110),Vector2(210,150))}
	]}
	# Compare the actual scanline masks before/after filtering a remote hole.
	var layers:Array=source.regions
	var bounds:Array[Rect2]=[]
	for layer in layers:bounds.append(Terrain.polygon_bounds(layer.points))
	var filtered:Array=Terrain.water_holes(layers,bounds,0)
	var full:=PackedFloat32Array();full.resize(120*120);full.fill(0)
	var origin:=Vector2(90,90)
	terrain.fill_mask(full,120,120,origin,1.0,layers[0].points,100000.0)
	var reduced:=full.duplicate()
	for hole in [layers[1].points,layers[2].points]:terrain.fill_mask(full,120,120,origin,1.0,hole,0.0)
	for hole in filtered:terrain.fill_mask(reduced,120,120,origin,1.0,hole,0.0)
	check("filtered_shore_holes_keep_exact_scanline_seed_pixels",filtered.size()==1 and full==reduced)
	terrain.update_map(source)
	var first_lake:Node2D=terrain.region_canvases.lake.canvas
	var first_remote:Node2D=terrain.region_canvases.remote.canvas
	var first_shore:Node2D=terrain.region_canvases.shore.canvas
	var start_count:int=terrain.canvas_rebuild_count
	var first_cache:int=terrain.water_cache.size()
	source.regions[1].points=rectangle(Vector2(310,300),Vector2(340,330))
	terrain.update_map(source)
	check("remote_drag_reuses_unrelated_canvases_and_water_material",terrain.region_canvases.lake.canvas==first_lake and terrain.region_canvases.shore.canvas==first_shore and terrain.region_canvases.remote.canvas!=first_remote and terrain.canvas_rebuild_count==start_count+1 and terrain.water_cache.size()==first_cache)
	# Move the dirt rectangle over the lake; exact lake hole and changed
	# rectangle now require fresh geometry/material. The third plot stays.
	source.regions[1].points=rectangle(Vector2(155,145),Vector2(175,175))
	terrain.update_map(source)
	check("intersecting_land_invalidates_shore_distance",terrain.region_canvases.lake.canvas!=first_lake and terrain.region_canvases.shore.canvas==first_shore and terrain.water_cache.size()==first_cache+1)
	var current_lake:Node2D=terrain.region_canvases.lake.canvas
	# Same-layer ordering is preserved even when unchanged draw records move.
	var swapped:Dictionary=source.regions[1];source.regions[1]=source.regions[2];source.regions[2]=swapped
	terrain.update_map(source)
	check("same_z_source_order_preserved",terrain.region_canvases.shore.canvas.get_index()<terrain.region_canvases.remote.canvas.get_index() and terrain.region_canvases.shore.canvas==first_shore)
	source.regions.remove_at(2)
	terrain.update_map(source)
	check("deleted_region_canvas_removed",not terrain.region_canvases.has("remote") and terrain.get_child_count()==3 and terrain.region_canvases.lake.canvas!=current_lake)
	terrain.queue_free()

func run() -> void:
	check_editor_incremental_terrain()
	check_edge_extension()
	check_transition_policy()
	var feather_parity: Dictionary=preload("res://tests/terrain_feather_parity.gd").run()
	check("rectangle_feather_masks_identical_to_legacy_for_all_pixels",
		feather_parity.failures==0 and feather_parity.case_count==202 and feather_parity.Crown_rectangles==88 and feather_parity.fast_paths>=88,feather_parity)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	var world: MorrowCoast = main.ground
	var ground_material: ShaderMaterial = preload("res://scripts/world/mountain_ground.tres")
	var code: String = ground_material.shader.code.replace("\r\n","\n")
	check("detail_uses_world_meters", code.contains("MODEL_MATRIX") and code.contains("world_m"))
	check("multiple_terrain_scales", code.contains("0.027") and code.contains("0.16"))
	check("water_and_beach_materials", code.contains("bool water = kind==7 || kind==8") and
		code.contains("bool foam = kind==9") and code.contains("kind==6 || kind==12"))
	var Ground=preload("res://scripts/world/coast_chunk.gd")
	check("asphalt_and_city_have_distinct_material_tags",Ground.terrain_uvs(4,"asphalt")[0].x==16.0 and Ground.terrain_uvs(4,"city")[0].x==11.0 and Ground.terrain_uvs(4,"grass")[0].x==2.0)
	var paved_start:=code.find("vec3 paved_surface(")
	var paved_end:=code.find("void vertex()",paved_start)
	var paved_code:=code.substr(paved_start,paved_end-paved_start)
	check("pavement_has_independent_aggregate_and_concrete_joints",paved_start>=0 and paved_end>paved_start and paved_code.contains("grain_coord") and paved_code.contains("slabs = at/vec2(6.0,3.8)") and paved_code.contains("mod(floor(slabs.y),2.0)") and paved_code.contains("bool asphalt = kind==16"))
	check("paving_bypasses_organic_height_and_shadows",code.contains("if (kind==11 || kind==16)") and code.contains("COLOR.a = 1.0;\n        } else {") and not paved_code.contains("texture(relief") and not paved_code.contains("authored_height") and not paved_code.contains("local_hill_light") and not paved_code.contains("grass_tuft"))
	check("mountain_relief_preserved", code.contains("texture(relief") and code.contains("relief_mask"))
	check("blade_shading_present", code.contains("grass_tuft"))
	check("terrain_directional_hills_and_horizon_shadows",code.contains("hill_gradient") and code.contains("local_hill_light") and code.contains("horizon_occlusion") and code.contains("SUN_DIRECTION") and code.contains("if (!water && !foam"))
	check("terrain_shader_avoids_reserved_flat_identifier",not code.contains("float flat=") and code.contains("float level_light"))
	check("terrain_shadows_are_enabled_by_default",code.contains("terrain_shadow_strength : hint_range(0.0, 1.0) = 1.0"))
	check("sub_decimetre_detail_is_filtered",code.contains("world_m*22.0") and code.contains("detail_fade(micro_coord)") and code.contains("fwidth(coord)"))
	check("mid_scale_material_relief",code.contains("surface_visible = detail_fade(surface_coord)") and code.contains("relief_gradient") and code.contains("(relief_value-.5)*surface_visible") and code.contains("swell_phase") and code.contains("short_wave") and not code.contains("crossing_crest"))
	check("mountain_relief_has_slope_and_erosion_detail",code.contains("field.b") and code.contains("ridge_shade") and code.contains("upland"))
	var types: Dictionary = {}
	for polygon in world.data.terrain:
		types[str(polygon.kind)] = true
	check("authored_terrain_materials_preserved",types.has("city") and types.has("mountain") and types.size()>=3,types.keys())

	var exterior: Node2D=world.get_node_or_null("MapEdgeTerrain")
	check("gameplay_uses_static_exterior_terrain",is_instance_valid(exterior) and not exterior.patches.is_empty() and exterior.material is ShaderMaterial and exterior.material.shader==ground_material.shader and exterior.get_child_count()==0)
	var first_chunk: Variant = world.chunks.values()[0]
	check("chunk_uses_ground_material", first_chunk.material is ShaderMaterial and first_chunk.material.shader==ground_material.shader)
	check("cached_foliage_method", first_chunk.has_method("_draw_ground_foliage"))
	var local_point := Vector2(200.0, 200.0)
	check("terrain_classification_stable",
		first_chunk.ground_kind_at(local_point) == first_chunk.ground_kind_at(local_point),
		first_chunk.ground_kind_at(local_point))
	var has_road_material := false
	for node in first_chunk.get_children():
		if node.get_script() == load("res://scripts/world/coast_roads.gd"):
			has_road_material = node.material is ShaderMaterial
			if has_road_material:
				check("roads_keep_original_shader",
					(node.material as ShaderMaterial).shader == preload("res://scripts/world/road_surface.gdshader"))
			break
	check("roads_render_separately", has_road_material)

	# Test real active authored mountain terrain, not absent old ocean.
	var terrain_point:=Vector2(1080,90)*20.0
	world.stream_at(terrain_point)
	while not world.pending.is_empty():world._build_chunk(world.pending.pop_front())
	var index:=Vector2i((terrain_point/20.0/world.chunk_m).floor())
	check("authored_terrain_chunk_streamed",world.chunks.has(index),index)
	if world.chunks.has(index):
		var chunk: Variant=world.chunks[index]
		var kind: String=chunk.ground_kind_at(terrain_point-chunk.position)
		check("authored_non_grass_terrain_classified",kind in ["mountain","rock","forest","city"],kind)
	check("stream_pool_bounded", world.chunks.size() <= 25, world.chunks.size())
	print("TERRAIN DETAIL TESTS: ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
