extends SceneTree
## Visual/physical alignment audit using the same metres-to-pixels transform
## as rendered world chunks. Does not modify any baked road or collision data.
const Pavement = preload("res://scripts/world/dealership_pavement.gd")
const Scenery = preload("res://scripts/world/coast_scenery.gd")
const Roads = preload("res://scripts/world/coast_roads.gd")
const ParkingAccess = preload("res://scripts/world/parking_access.gd")
const Elevation = preload("res://scripts/world/road_elevation.gd")
const PPM := 20.0
var failed: Array[String] = []


func _initialize() -> void:
	call_deferred("run")


func check(label: String, valid: bool, detail: Variant = "") -> void:
	print("%s %s: %s" % ["PASS" if valid else "FAIL", label, detail])
	if not valid:
		failed.append(label)


func global_point(site: Dictionary, local_m: Vector2) -> Vector2:
	var center := Vector2(float(site.center_m[0]), float(site.center_m[1]))
	return (center + local_m.rotated(float(site.rotation))) * PPM


func run() -> void:
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	await physics_frame
	scene.vehicle.set_physics_process(false)
	var world: MorrowCoast = scene.ground
	var dealer: Node2D = scene.dealership_world
	preload("res://tests/fixtures/placed_dealers.gd").place_two(world,dealer)
	check("two_explicit_fixture_dealerships_present", dealer.sites.size()==2,
		dealer.sites.size())
	for site in dealer.sites:
		var id: String = str(site.id)
		var d: float = float(site.setback_m)
		var lot: Rect2 = Pavement.lot_rect(site)
		var entrance: PackedVector2Array = Pavement.entrance_polygon(site)
		check("valid_painted_lot_" + id,
			lot.has_area() and lot.size.x == 32.0 and
			is_equal_approx(lot.position.y,-9.5-float(site.lot_depth_m)))
		check("entrance_joins_lot_" + id,
			entrance.size() == 4 and entrance[2].y > lot.position.y and
			entrance[0].y < lot.position.y and
			absf(entrance[2].x) < lot.size.x * 0.5)
		for point in [Vector2(0.0, -17.0),
				Vector2(-12.0,lot.position.y+4),
				Vector2(0.0, -d + 1.0),
				Vector2(5.5, -d - 1.0)]:
			var pixel_position := global_point(site, point)
			check("visible_asphalt_is_drivable_" + id + "_" + str(point),
				Pavement.contains_pavement(site, pixel_position) and
				dealer.is_paved_forecourt(pixel_position) and
				str(world.surface_at(pixel_position).name) == "ASPHALT")
		for point in [Vector2(19.0, -17.0),
				Vector2(9.0, -d + 1.0),
				Vector2(0.0, -7.0)]:
			check("no_invisible_dealer_asphalt_" + id + "_" + str(point),
				not Pavement.contains_pavement(site, global_point(site, point)) and
				not dealer.is_paved_forecourt(global_point(site, point)))
		var road_position := Vector2(float(site.road_m[0]),
			float(site.road_m[1])) * PPM
		var accessible := true
		for i in 21:
			var end: Vector2 = global_point(site, Vector2(0.0, -17.0))
			var check_position: Vector2 = road_position.lerp(end, float(i) / 20.0)
			accessible = accessible and str(world.surface_at(check_position).name) == "ASPHALT"
		check("road_to_browse_surface_continuous_" + id, accessible)
	# All ten dealers must get a cut on the matching roadside kerb.
	# The opposite side of that road retains its original sidewalk.
	var road_painter := Node2D.new()
	road_painter.set_script(Roads)
	road_painter.world = world
	for site in dealer.sites:
		var road_id: int = int(site.road_id)
		if road_id < 0 or road_id >= world.data.roads.size():
			check("road_id_valid_" + str(site.id), false, road_id)
			continue
		var roadside: Array = road_painter._dealer_curb_gaps(
			world.data.roads[road_id], float(site.road_side))
		var station: float = float(site.road_station_m)
		var mouth_is_open: bool = roadside.any(func(gap: Array) -> bool:
			return float(gap[0]) <= station and float(gap[1]) >= station)
		check("roadside_curb_break_exists_" + str(site.id),
			mouth_is_open, [road_id, station, roadside])
	road_painter.free()
	# Parking-lot curb cuts must face the nearest road on ALL four sides,
	# including when the author rotated the lot footprint.
	var template := {"p":[100.0, 100.0], "size":[40.0, 28.0],
		"angle":0.0, "entrance_width":8.0}
	for example in [
		{"side":0, "road":Vector2(60, 100)},
		{"side":1, "road":Vector2(140, 100)},
		{"side":2, "road":Vector2(100, 60)},
		{"side":3, "road":Vector2(100, 140)}
	]:
		var sample: Dictionary = template.duplicate(true)
		var access: Dictionary = ParkingAccess.access_for(
			sample, example.road * PPM)
		sample["road_access"] = access
		var aperture: PackedVector2Array = ParkingAccess.polygon(sample)
		var midpoint := Vector2.ZERO
		if not access.is_empty():
			midpoint = (ParkingAccess.v(access.entry) +
				ParkingAccess.v(access.road)) * 0.5
		check("lot_entrance_faces_side_" + str(example.side),
			not access.is_empty() and int(access.side) == int(example.side) and
			aperture.size() == 4 and
			ParkingAccess.contains_pavement(sample, midpoint))
	var rotated: Dictionary = template.duplicate(true)
	rotated["angle"] = PI * .5
	check("lot_entry_honors_rotated_footprint",
		int(ParkingAccess.access_for(rotated,
			Vector2(100,65) * PPM).get("side",-1)) == 0)
	# A closer underground road or rail must never route a surface parking
	# mouth through a deck. A flat authored elevation profile is valid.
	check("parking_access_rejects_non_surface_roads",
		ParkingAccess.road_can_connect({"roadClass":"city","elevation":{"start_layer":0,"end_layer":0,"point_layers":[0,0]}}) and
		not ParkingAccess.road_can_connect({"kind":"local","elevation":{"start_layer":-1,"end_layer":-1}}) and
		not ParkingAccess.road_can_connect({"kind":"local","elevation":{"start_layer":0,"end_layer":0,"point_layers":[0,1,0]}}) and
		not ParkingAccess.road_can_connect({"roadClass":"railway"}))
	var fixture:=MorrowCoast.new()
	fixture.data={"surface_cell":64,"roads":[
		{"name":"Tunnel","kind":"local","surface":"ASPHALT","width":12,"elevation":{"start_layer":-1,"end_layer":-1}},
		{"name":"Surface street","kind":"local","surface":"ASPHALT","width":12}],
		"segments":[{"road":0,"a":[50,120],"b":[150,120]},{"road":1,"a":[50,138],"b":[150,138]}],
		"surface_index":{"1,1":[0],"1,2":[1]}}
	var resolved: Dictionary=preload("res://scripts/world/map_geometry.gd").nearest_road(fixture,Vector2(100,100)*PPM,90.0,
		func(candidate: Dictionary,closest_m: Vector2)->bool:
			return ParkingAccess.road_can_connect(candidate) and not ParkingAccess.access_for(template,closest_m*PPM).is_empty())
	check("parking_resolver_skips_nearer_tunnel",int(resolved.get("road_id",-1))==1,resolved)
	fixture.parking_road_openings={1:[{"road_side":1.0,"station_m":15.0,"half_width_m":5.0}]}
	var no_dealer_painter:=Node2D.new()
	no_dealer_painter.set_script(Roads);no_dealer_painter.world=fixture
	check("parking_curb_cut_without_dealer",no_dealer_painter._dealer_curb_gaps({"id":1},1.0)==[[10.0,20.0]] and no_dealer_painter._dealer_curb_gaps({"id":1},-1.0).is_empty())
	no_dealer_painter.free();fixture.free()
	var access_count := 0
	var mismatched_access: Array[String] = []
	for prop in world.data.props:
		if str(prop.kind) != "lot" or not prop.has("road_access"):
			continue
		access_count += 1
		var a: Dictionary = prop.road_access
		var local_middle: Vector2 = (ParkingAccess.v(a.entry) +
			ParkingAccess.v(a.road)) * .5
		var center_m := Vector2(float(prop.p[0]), float(prop.p[1]))
		var world_pos: Vector2 = (center_m +
			local_middle.rotated(float(prop.angle))) * PPM
		if (not ParkingAccess.contains_pavement(prop, local_middle) and not ParkingAccess.lot_contains(prop,local_middle)) or \
				str(world.surface_at(world_pos).name) not in ["ASPHALT","DIRT","GRAVEL"]:
			print("LOT ACCESS DETAIL ",prop.get("authoring_id","")," local ",local_middle," surface ",world.surface_at(world_pos).name)
			mismatched_access.append(str(prop.get("authoring_id", prop.get("seed","?"))))
	check("all_connected_lots_have_real_paved_access",
		mismatched_access.is_empty(), [access_count, mismatched_access])
	# The spawn cell may have no parking lots. Stream the actual first lot
	# before inspecting chunk draw order; do not assume its location.
	for prop in world.data.props:
		if str(prop.kind) in ["lot", "forecourt"]:
			var location := Vector2(float(prop.p[0]), float(prop.p[1]))
			world.stream_at(location * PPM)
			while not world.pending.is_empty():
				world._build_chunk(world.pending.pop_front())
			break
	# Explicit authored drawOrder is authoritative; default lot layers
	# remain below roads, while clipped parking/guardrail/sidewalk canvases
	# retain their requested z band through their Control wrapper.
	var lower_lots:=0
	var above_scenery:=0
	var incorrect:=0
	var canopy_count:=0
	var canopy_defects: Array=[]
	for chunk in world.chunks.values():
		var renderers: Array=chunk.get_children()
		for child in chunk.get_children():
			if child is Control:
				for nested in child.get_children():
					if nested.get_script()==Scenery:renderers.append(nested)
		for child in renderers:
			if child.get_script()!=Scenery:continue
			var z: int=child.z_index
			if child.get_parent() is Control:z+=child.get_parent().z_index
			for prop in child.prop_list:
				var kind: String=str(prop.kind)
				var lot: bool=kind in ["lot","forecourt"]
				var order:=int(prop.get("editor_draw_order",0))
				var expected:=Roads.surface_draw_z(order,1 if lot else 6)
				if kind=="sidewalk":expected=1
				if kind=="guardrail":expected=6
				var tree_art:bool=str(prop.get("asset_path","")).to_lower() in [
					"map building assets/nature/oaktree.png","map building assets/nature/palmtree.png",
					"map building assets/nature/oak.svg","map building assets/nature/pine.svg","map building assets/nature/palm.svg"]
				var canopy:bool=order>=0 and (kind in ["tree","pine","palm"] or tree_art)
				if canopy:
					expected=Elevation.SURFACE_CANOPY_Z
					canopy_count+=1
				if canopy!=(child.name=="TreeCanopies") or (canopy and child.z_as_relative):
					canopy_defects.append([Scenery.editor_key(prop),child.name,z,order])
				if lot and order==0:lower_lots+=1
				if not lot:above_scenery+=1
				if z!=expected:incorrect+=1
	check("parking_and_scenery_honor_default_and_explicit_draw_bands",incorrect==0 and lower_lots>0 and above_scenery>0,[lower_lots,above_scenery,incorrect])
	check("tree_crowns_use_only_absolute_canopy_band_and_explicit_negative_layers_stay_normal",canopy_count>0 and canopy_defects.is_empty(),[canopy_count,canopy_defects])
	print("MAP PAVEMENT ALIGNMENT: ", "PASS" if failed.is_empty() else "FAIL")
	quit(0 if failed.is_empty() else 1)
