extends SceneTree
## First commercial city block art pilot. Existing authored world data is the
## source of truth; only textures on a tightly bounded cluster may change.
const Pilot = preload("res://scripts/world/downtown_block_pilot.gd")
const Scenery = preload("res://scripts/world/coast_scenery.gd")
const Shadows = preload("res://scripts/world/coast_shadows.gd")
const PPM := 20.0
var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("run")


func check(label: String, ok: bool, detail: Variant = "") -> void:
	print("%s %s: %s" % ["PASS" if ok else "FAIL", label, detail])
	if not ok:
		failures.append(label)


func run() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(
		"res://worlds/published/world-8cc1cb9d88a1457b9b53.world.json"))
	check("world_json_available", parsed is Dictionary)
	if not parsed is Dictionary:
		quit(1)
		return
	var hotspot:=Vector2(1080,1080)
	var source: Array=[]
	for i in 7:
		source.append({"kind":"building","solid":true,"p":[1040.0+(i%3)*25,1040.0+(i/3)*24],"size":[16.0,18.0],"seed":300+i,"radius":12.1,"angle":0.0,"color":"9b8c7f"})
	# Deliberately exclude landmarks and less dense candidate cells.
	source.append({"kind":"building","solid":true,"p":[1080.0,1080.0],"poi":"Test landmark","size":[16.0,18.0],"seed":501,"radius":12.1,"angle":0.0,"color":"9b8c7f"})
	source.append({"kind":"building","solid":true,"p":[1250.0,1080.0],"size":[16.0,18.0],"seed":502,"radius":12.1,"angle":0.0,"color":"9b8c7f"})
	check("no_implicit_geographic_art_pilot",Pilot.find_block(parsed.props).is_empty())
	var selected: Array[int]=Pilot.find_block(source,hotspot)
	check("downtown_block_contains_three_to_eight_authored_buildings",
		selected.size() >= 3 and selected.size() <= Pilot.MAX_BUILDINGS,
		selected.size())
	var one_cell := true
	var one_commercial_block := true
	var footprint_original := true
	var block_cell := Vector2i(-1, -1)
	var originals: Dictionary = {}
	for index in selected:
		var prop: Dictionary = source[index]
		originals[index] = prop.duplicate(true)
		var location: Vector2 = Pilot._position(prop)
		var cell: Vector2i = Pilot._cell(location)
		if block_cell == Vector2i(-1, -1):
			block_cell = cell
		one_cell = one_cell and cell == block_cell
		one_commercial_block = one_commercial_block and \
			str(prop.kind) in Pilot.TYPES and not prop.has("poi") and \
			location.distance_to(hotspot) <= Pilot.SEARCH_RADIUS_M
	check("pilot_stays_inside_one_downtown_block", one_cell and one_commercial_block,
		block_cell)
	var tagged: Array[int] = Pilot.apply(source,hotspot)
	check("pilot_selection_deterministic", tagged == selected and \
		Pilot.apply(source,hotspot) == tagged)
	var tagged_count := 0
	for i in source.size():
		var prop: Dictionary = source[i]
		if prop.has("downtown_pilot_style"):
			tagged_count += 1
			if originals.has(i):
				var copy: Dictionary = prop.duplicate(true)
				copy.erase("downtown_pilot_style")
				footprint_original = footprint_original and copy == originals[i]
			else:
				footprint_original = false
	check("only_selected_prop_metadata_changes",
		footprint_original and tagged_count == selected.size(),
		[tagged_count, selected.size()])
	var valid_textures := true
	var distinct_paths: Dictionary = {}
	for i in Pilot.SPRITES.size():
		var path: String = Pilot.SPRITES[i]
		distinct_paths[path] = true
		valid_textures = valid_textures and path.begins_with("Map Building Assets/Buildings/") and path.ends_with(".png")
		var image_texture: Texture2D = Pilot.sprite(i)
		if image_texture == null:
			valid_textures = false
			continue
		var image: Image = image_texture.get_image()
		valid_textures = valid_textures and image.get_width() >= 64 and image.get_height() >= 64
		valid_textures = valid_textures and image.get_used_rect().size.x > 16 and image.get_used_rect().size.y > 16
	check("four_existing_raster_city_building_textures",
		valid_textures and Pilot.SPRITES.size() == 4 and distinct_paths.size() == 4)
	# A real streamed chunk should contain the decorated authored props
	# without adding extra collision bodies, scenery nodes or map geometry.
	var game: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await physics_frame
	game.vehicle.set_physics_process(false)
	var world: MorrowCoast = game.ground
	check("active_map_does_not_automatically_replace_original_art",world.data.props.all(func(prop):return not prop.has("downtown_pilot_style")))
	# Stream the deliberately marked fixture using production chunk/scenery
	# code, without changing the immutable map archive.
	for chunk in world.chunks.values():chunk.free()
	world.chunks.clear();world.pending.clear();world.current_cell=Vector2i(-999,-999)
	world.data=world.data.duplicate(true)
	var fixture_start: int=world.data.props.size()
	for prop in source:
		var index: int=world.data.props.size()
		world.data.props.append(prop.duplicate(true))
		var cell: Vector2i=Vector2i((Pilot._position(prop)/world.chunk_m).floor())
		var key: String="%d,%d"%[cell.x,cell.y]
		if not world.data.chunks.has(key):world.data.chunks[key]={"segments":[],"props":[],"walls":[],"terrain":[],"junctions":[],"relief":[],"rails":[]}
		world.data.chunks[key].props.append(index)
	var real_selected:=0
	for prop in world.data.props:
		if prop.has("downtown_pilot_style"):real_selected+=1
	check("explicit_fixture_has_one_bounded_art_block",real_selected==selected.size(),real_selected)
	if not selected.is_empty():
		var chosen_prop: Dictionary = world.data.props[fixture_start+selected[0]]
		var position_px: Vector2 = Pilot._position(chosen_prop) * PPM
		world.stream_at(position_px)
		while not world.pending.is_empty():
			world._build_chunk(world.pending.pop_front())
		var cell := Vector2i((position_px / (PPM * world.chunk_m)).floor())
		var found := false
		var shadowed := false
		if world.chunks.has(cell):
			var chunk: Node2D = world.chunks[cell]
			for node in chunk.get_children():
				if node.get_script() not in [Scenery, Shadows]:
					continue
				for prop in node.prop_list:
					if not prop.has("downtown_pilot_style"):
						continue
					if node.get_script() == Scenery:
						found = found or node.z_index == 6
					elif node.get_script() == Shadows:
						shadowed = shadowed or node.z_index == 5
		check("decorated_buildings_render_in_existing_above_road_scenery_layer", found)
		check("modern_roofs_keep_consistent_projected_shadows", shadowed)
	print("DOWNTOWN PILOT BLOCK: ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
