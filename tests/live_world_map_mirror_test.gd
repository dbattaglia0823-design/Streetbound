extends SceneTree
## Verify map and minimap reuse current playable drawing geometry, not a
## saved image or approximate second building/road representation.
const Mirror = preload("res://scripts/world/coast_map_world_mirror.gd")
const Chunk = preload("res://scripts/world/coast_chunk.gd")
const Ink=preload("res://scripts/world/coast_map_ink.gd")
const Scenery=preload("res://scripts/world/coast_scenery.gd")
var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("run")


func check(name: String, good: bool, info: Variant = "") -> void:
	print("%s %s: %s" % ["PASS" if good else "FAIL", name, info])
	if not good:
		failures.append(name)


func native_scenery_nodes(node:Node)->Array[Node]:
	var result:Array[Node]=[]
	if node.get_script()==Scenery:result.append(node)
	for child in node.get_children():result.append_array(native_scenery_nodes(child))
	return result


func run() -> void:
	set_meta("streetbound_test_native_minimap",true)
	var static_ground:=PackedFloat32Array([.65,.76,0,0,0,0,1,1])
	var slight_shift:=static_ground.duplicate()
	slight_shift[0]+=.0001
	var changed_ground:=static_ground.duplicate()
	changed_ground[3]=.15
	var quality_change:=static_ground.duplicate()
	quality_change[7]=.5
	check("dry_static_map_avoids_duplicate_full_resolution_render",
		not Ink.ground_requires_repaint(static_ground,static_ground,false) and
		not Ink.ground_requires_repaint(static_ground,slight_shift,false))
	check("minimap_weather_quality_and_accumulated_changes_refresh",
		Ink.ground_requires_repaint(static_ground,changed_ground,false) and
		Ink.ground_requires_repaint(static_ground,quality_change,false) and
		Ink.ground_requires_repaint(PackedFloat32Array(),static_ground,false))
	check("animated_water_and_wet_rain_keep_periodic_map_refresh",
		Ink.ground_requires_repaint(static_ground,static_ground,true))
	var water:={"kind":"lake","points":[[2,2],[8,2],[8,8],[2,8]]}
	check("off_canvas_water_does_not_force_full_minimap_refresh",
		Mirror.animated_terrain_in_area(water,Rect2(0,0,3,3)) and
		not Mirror.animated_terrain_in_area(water,Rect2(9,9,3,3)) and
		not Mirror.animated_terrain_in_area({"kind":"grass","points":water.points},Rect2(0,0,3,3)))
	# The padded surface includes a lake that is outside the displayed crop.
	# Translation can bring water into view without a full recenter.
	var crop:=Ink.new()
	crop.center=Vector2(580.0195,400.4862);crop.ppm=244.0/460.0;crop.viewport_size=Vector2(244,244)
	var lake:={"kind":"lake","points":[[164,73],[335,73],[335,180],[164,180]]}
	var probe:=Mirror.new();probe.animated_water_bounds.append(Mirror.animated_terrain_bounds(lake))
	check("actual_visible_crop_excludes_hidden_padded_lake",not probe.animated_water_visible(crop.visible_terrain_area()) and probe.animated_water_visible(crop.visible_terrain_area().grow(Mirror.CACHE_PADDING_PX/crop.ppm)))
	crop.position=Vector2(30,0)
	check("water_entering_translated_crop_requires_animation",probe.animated_water_visible(crop.visible_terrain_area()))
	crop.free();probe.free()
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	scene.vehicle.set_physics_process(false)
	await process_frame
	var hud: Node
	for node in scene.get_children():
		if node.get_script() == load("res://scripts/world/world_map_hud.gd"):
			hud = node
			break
	check("map_hud_available", hud != null)
	if hud == null:
		quit(1)
		return
	var mini: Control = hud.mini_view
	var atlas: Control = hud.full_view
	var real: MorrowCoast = scene.ground
	preload("res://tests/fixtures/placed_dealers.gd").place_two(real,real.dealerships)
	var live_mirror: Node2D = mini.ink.mirror
	check("same_current_world_data_for_both_maps",
		hud.model.data == real.data and mini.ink.world == real and
		atlas.ink.world == real)
	check("minimap_uses_native_world_art", mini.ink.mirror_enabled and
		live_mirror.available)
	# On the original regression, mirror z=-20 put all colored road/roof
	# artwork BEHIND the field atlas background (z=0). Labels still drew.
	check("actual_map_world_is_above_panel_background_below_labels",
		not live_mirror.z_as_relative and live_mirror.z_index > 0 and
		live_mirror.z_index + 7 < mini.ink.z_index and
		mini.ink.z_index < mini.cursor.z_index,
		[live_mirror.z_index, mini.ink.z_index, mini.cursor.z_index])
	check("atlas_layer_stack_renders_road_then_labels_then_cursor",
		atlas.ink.z_index > atlas.ink.mirror.z_index + 7 and
		atlas.cursor.z_index > atlas.ink.z_index and
		atlas.race_overlay.z_index > atlas.ink.z_index and
		atlas.scale_bar.z_index > atlas.cursor.z_index)
	check("no_persistent_png_cache_required", not FileAccess.file_exists(
		"user://streetbound-map-cache.png"))
	var first := Mirror.region_cells(mini.player_m, mini.pixels_per_m,
		mini.custom_minimum_size, real.chunk_m, hud.model.extent)
	check("bounded_minimap_cell_selection",
		first.size() > 0 and first.size() <= Mirror.MAX_CACHED_CELLS,
		first.size())
	for i in 15:
		await process_frame
	check("real_world_chunks_drawn_in_mini",
		live_mirror.chunks.size() > 0 and live_mirror.built_count > 0,
		live_mirror.chunks.size())
	check("atlas_uses_direct_draw", atlas.ink._surface == null)
	if DisplayServer.get_name() != "headless":
		var surface: SubViewport = mini.ink._surface
		var sheet: Sprite2D = mini.ink._sheet
		check("only_native_minimap_ground_cached",
			live_mirror.get_viewport() == surface and sheet.visible and
			sheet.texture == surface.get_texture() and sheet.z_index == live_mirror.z_index and
			mini.cursor.get_viewport() != surface and
			Vector2(surface.size) * sheet.scale == Vector2(surface.size_2d_override) and
			surface.size.x >= 2 * surface.size_2d_override.x and
			surface.size_2d_override == Vector2i(mini.ink.viewport_size.ceil()) + Vector2i.ONE * int(2 * Mirror.CACHE_PADDING_PX))
		var pixels := surface.get_texture().get_image()
		var has_art := false
		for y in range(0, pixels.get_height(), 8):
			for x in range(0, pixels.get_width(), 8):
				if pixels.get_pixel(x, y) != pixels.get_pixel(0, 0):
					has_art = true
					break
			if has_art: break
		check("minimap_ground_streamed", mini.ink._painted_chunks == live_mirror.built_count and has_art)
	var section_count := 0
	var ordered := true
	for chunk in real.chunks.values():
		for layer in chunk.get_children():
			if layer.get_script() != preload("res://scripts/world/coast_roads.gd") or layer._sections.is_empty():
				continue
			var batches := []
			var joins := []
			for section in layer._sections:
				section_count += 1
				ordered = ordered and section.render_stage == layer.render_stage and \
					section.road_batches.size() + section.junction_list.size() == 1
				if not section.junction_list.is_empty() and not batches.is_empty():
					ordered = false
				batches.append_array(section.road_batches)
				joins.append_array(section.junction_list)
			ordered = ordered and batches == (layer.road_batches if layer.render_stage < 3 else []) and \
				joins == (layer.junction_list if layer.render_stage in [0, 3, 6] else [])
	check("culled_road_passes_preserve_geometry_and_order", ordered and section_count > 0, section_count)
	var visible_roads := 0
	var visible_props := 0
	for chunk in live_mirror.chunks.values():
		visible_roads += chunk.road_batches.size()
		visible_props += chunk.prop_list.size()
	check("mini_contains_real_road_and_building_content_not_only_labels",
		visible_roads > 0 and visible_props > 0,
		[visible_roads, visible_props])
	var render_only := true
	var same_sources := true
	for chunk in live_mirror.chunks.values():
		render_only = render_only and chunk.get_script() == Chunk and \
			bool(chunk.map_render_only) and chunk.collider_body == null
		for batch in chunk.road_batches:
			var road_id: int = int(batch.road.get("id", -1))
			same_sources = same_sources and road_id >= 0 and \
				road_id < real.data.roads.size() and \
				real.data.roads[road_id] == batch.road
		same_sources = same_sources and chunk.prop_list.size() <= \
			chunk.content.get("props", []).size()
	check("map_chunks_do_not_allocate_collision_bodies", render_only)
	check("native_map_road_and_building_sources", same_sources)
	var cull_nodes:=0;var bounds_exact:=true;var scenery_full_sources:=0
	var padded:Rect2=live_mirror._padded_render_area
	for chunk in live_mirror.chunks.values():
		for art in native_scenery_nodes(chunk):
			cull_nodes+=1
			bounds_exact=bounds_exact and art.map_render_cull_enabled and not art.editor_cull_enabled and art.map_render_cull_region==Rect2((padded.position-Vector2(art.origin_m))*Mirror.WORLD_PPM,padded.size*Mirror.WORLD_PPM)
			scenery_full_sources+=art.prop_list.size()
	check("miniature_culling_uses_exact_padded_projection_and_full_source",cull_nodes>0 and scenery_full_sources>0 and bounds_exact,[cull_nodes,scenery_full_sources,padded])
	var before_cull_sources:=scenery_full_sources
	var prior_reuses:int=live_mirror.scenery_cull_reuses
	mini.focus_on(mini.player_m+Vector2(2.0,0),mini.pixels_per_m)
	var moved_exact:=true
	for chunk in live_mirror.chunks.values():
		for art in native_scenery_nodes(chunk):
			moved_exact=moved_exact and art.map_render_cull_region==Rect2((live_mirror._padded_render_area.position-Vector2(art.origin_m))*Mirror.WORLD_PPM,live_mirror._padded_render_area.size*Mirror.WORLD_PPM)
	check("projection_change_updates_retained_native_cull_bounds",moved_exact and before_cull_sources>0 and live_mirror.scenery_cull_reuses>prior_reuses)

	# Full atlas opens on a broad low-cost overview, but zoomed-in images
	# switch to the same native renderer and update from the same world.
	check("full_region_overview_remains_bounded",
		atlas.ink.mirror.chunks.size()<=Mirror.MAX_CACHED_CELLS)
	hud.large=true
	hud._process(0.0)
	atlas.focus_on(Vector2(500,575), atlas.fit_scale * 18.0)
	check("downtown_atlas_switches_to_native_chunk_art",
		atlas.ink.mirror_enabled and atlas.ink.mirror.available,
		atlas.pixels_per_m)
	for i in 15:
		await process_frame
	var downtown_count := 0
	var physical_collision_count := 0
	for chunk in atlas.ink.mirror.chunks.values():
		for prop in chunk.prop_list:
			if prop.has("authoring_id") and str(prop.kind) in ["house","building","warehouse"]:
				downtown_count += 1
		if chunk.collider_body != null:
			physical_collision_count += 1
	var atlas_no_cull:=true
	for chunk in atlas.ink.mirror.chunks.values():
		for art in native_scenery_nodes(chunk):atlas_no_cull=atlas_no_cull and not art.map_render_cull_enabled
	check("full_atlas_keeps_live_authoritative_art_without_miniature_cull",atlas_no_cull)

	check("authored_city_assets_appear_in_rebuilt_atlas",
		downtown_count > 0, downtown_count)
	check("atlas_does_not_duplicate_world_physics",
		physical_collision_count == 0)
	# Authored POI coordinates belong to actual player-placed marker
	# positions, not a map-specific hidden 42m facade offset.
	var anchored:=0
	for poi in real.data.pois:
		var actual: Vector2=hud.model.poi_marker_position(poi)
		var access: Vector2=hud.model.v(poi.position)
		if actual.distance_to(access)<.01:anchored+=1
	check("placed_map_pins_preserve_authored_coordinates",anchored>=real.data.pois.size()-2,anchored)
	var spawn_m: Vector2=real.spawn_position()/20.0
	check("player_start_matches_real_authored_spawn",spawn_m.distance_to(hud.model.v(real.data.spawn.position))<.01,spawn_m)
	check("map_vehicle_cursor_uses_same_metres_as_world",
		mini.player_m.distance_to(scene.vehicle.global_position / 20.0) < 0.01,
		[mini.player_m, scene.vehicle.global_position / 20.0])
	# Independent dealership art is not baked inside CoastChunk. Both
	# original facade and its real asphalt throat are mirrored as render-only
	# nodes and must be free of the showroom's physical collider.
	var dealer_sites: Array[Dictionary] = real.dealerships.sites
	if not dealer_sites.is_empty():
		var site: Dictionary = dealer_sites[0]
		var p := Vector2(float(site.center_m[0]), float(site.center_m[1]))
		atlas.focus_on(p, atlas.fit_scale * 18.0)
		await process_frame
		var pair: Array = atlas.ink.mirror.dealers.get(str(site.id), [])
		check("live_map_includes_real_dealership_and_forecourt",
			pair.size() == 2)
		if pair.size() == 2:
			check("mirrored_dealership_has_no_duplicate_collision",
				bool(pair[1].map_render_only) and
				pair[1].get_node_or_null("DealershipArtwork") != null and
				pair[1].get_node_or_null("BuildingCollision") == null)
	# Player movement across streamed cells must update the actual art,
	# instead of retaining an empty snapshot or leaving drawn roads behind.
	hud.large=false
	hud._process(0.0)
	var previously_built: int = live_mirror.built_count
	scene.vehicle.global_position = Vector2(1060,580) * 20.0
	scene.vehicle.reset_physics_interpolation()
	for i in 30:
		await process_frame
	var active_roads := 0
	for chunk in live_mirror.chunks.values():
		active_roads += chunk.road_batches.size()
	check("minimap_rebuilds_visible_road_chunks_after_driving",
		live_mirror.available and
		live_mirror.built_count > previously_built and active_roads > 0 and
		mini.center_m.distance_to(scene.vehicle.global_position / 20.0) < 0.01,
		[previously_built, live_mirror.built_count, active_roads])
	# A second view reconfiguration after panning reuses cached chunk
	# illustrations, without writing PNGs or requiring a rebuild on disk.
	var prior: int = int(atlas.ink.mirror.built_count)
	atlas.ink.mirror.configure(atlas.center_m, atlas.pixels_per_m,
		atlas.custom_minimum_size, hud.model.extent)
	check("same_view_reuses_loaded_visual_chunks",
		atlas.ink.mirror.built_count == prior)
	atlas.fit_region()
	check("fit_view_keeps_native_mirror_bounded",atlas.ink.mirror.chunks.size()<=Mirror.MAX_CACHED_CELLS)
	# The active map fits below the native cache cap. Exercise the wide
	# cartographic fallback independently with a synthetic extent.
	var detailed: bool=atlas.ink.mirror.configure(Vector2(3200,2400),.1,Vector2(1440,900),Vector2(6400,4800))
	check("oversized_map_overview_releases_high_detail_mirror",not detailed and atlas.ink.mirror.chunks.is_empty())
	atlas.fit_region()
	# The full atlas should cover the vehicle status panel at top center.
	# Its ordinary minimap layer is restored when the atlas closes.
	hud.large = true
	hud._process(0.0)
	check("full_atlas_does_not_hide_under_progression_panel",
		hud.layer > 2, hud.layer)
	hud.large = false
	hud._process(0.0)
	check("small_map_returns_to_normal_hud_layer", hud.layer == 2, hud.layer)
	print("LIVE WORLD MAP MIRROR: ",
		"PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
