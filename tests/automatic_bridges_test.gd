extends SceneTree
const Geometry=preload("res://scripts/world/road_bridge_geometry.gd")
const Migration=preload("res://scripts/world/automatic_road_bridges.gd")
const Art=preload("res://scripts/world/coast_bridges.gd")
var failures: Array[String]=[]
func _initialize() -> void:call_deferred("run")
func check(label: String,ok: bool,detail: Variant="") -> void:
	print("%s %s: %s"%["PASS" if ok else "FAIL",label,detail])
	if not ok:failures.append(label)
func run() -> void:
	var fixtures: Array=JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/road_bridges.json"))
	for fixture in fixtures:
		var mask:=Geometry.new();mask.prepare(fixture.terrain)
		var path:=PackedVector2Array()
		for p in fixture.path:path.append(Geometry.v(p))
		var wet:=mask.wet_intervals(path);var valid: bool=wet.size()==fixture.wet.size()
		if valid:
			for i in wet.size():valid=valid and wet[i].distance_to(Geometry.v(fixture.wet[i]))<.001
		check(str(fixture.name),valid,wet)
		var spans:=mask.spans_for_road({"id":0,"width":10.0,"kind":"rural","points":fixture.path})
		check(str(fixture.name)+"_bridge_geometry",spans.size()==wet.size() and spans.all(func(span: Dictionary)->bool:return span.points.size()>1 and span.end>span.start))
	var original_hash:=FileAccess.get_sha256("res://worlds/published/world-8cc1cb9d88a1457b9b53.world.json")
	var game: Node=load("res://scenes/main.tscn").instantiate();root.add_child(game)
	for i in 3:await process_frame
	var world: Node=game.ground
	world.set_process(false)
	game.vehicle.set_physics_process(false)
	check("actual_authored_world_has_no_water_crossings",world.data.bridges.is_empty())
	# Add two isolated, synthetic lake regions to the in-memory copy of
	# the real authored dirt straight. No original map bytes are changed.
	var manifest:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://worlds/active-world.json"))
	var source:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(str(manifest.source)))
	for chunk in world.chunks.values():chunk.free()
	world.chunks.clear();world.pending.clear();world.current_cell=Vector2i(-999,-999)
	world.data=world.data.duplicate(true)
	for index in 2:
		var x: float=400.0+index*200.0
		var polygon: Array=[[x,798],[x+60,798],[x+60,854],[x,854]]
		world.data.terrain.append({"kind":"lake","color":"4488a0","points":polygon,"authoring_id":"region-fixture-bridge-%d"%index})
		source.regions.append({"id":"region-fixture-bridge-%d"%index,"name":"Synthetic bridge lake","biome":"lake","elevation":0,"points":polygon.map(func(p):return {"x":p[0],"y":p[1]})})
	var report: Dictionary=Migration.apply(world.data,[])
	check("actual_game_generates_automatic_fixture_spans",world.data.bridges.size()>=2 and report.spans>=2,report)
	var first_spans: Array=world.data.bridges.duplicate(true)
	report=Migration.apply(world.data,first_spans)
	check("derived_bridge_rails_are_replaced_instead_of_duplicated",report.removed_legacy_rails>0 and world.data.bridge_wall_indices.size()>0)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.runtime/bridges-audit"))
	var output:=FileAccess.open("res://.runtime/bridges-audit/runtime-spans.json",FileAccess.WRITE)
	output.store_string(JSON.stringify(world.data.bridges));output.close()
	output=FileAccess.open("res://.runtime/bridges-audit/runtime-source.json",FileAccess.WRITE);output.store_string(JSON.stringify(source));output.close()
	var shape: Shape2D=game.vehicle.get_node("CollisionShape2D").shape
	var blocked: Array=[];var surfaced:=true;var indexed:=true;var drawn:=true
	for id in world.data.bridges.size():
		var bridge: Dictionary=world.data.bridges[id]
		var path:=PackedVector2Array()
		for p in bridge.points:path.append(Geometry.v(p))
		for fraction in [0.0,.2,.4,.6,.8,1.0]:
			var station: float=lerpf(float(bridge.start),float(bridge.end),fraction)
			var tiny:=Geometry.slice_path(path,maxf(0,station-float(bridge.start)-.01),minf(float(bridge.end)-float(bridge.start),station-float(bridge.start)+.02))
			if tiny.size()<2:continue
			var p:=tiny[0]*20;var direction: Vector2=tiny[-1]-tiny[0]
			world.stream_at(p)
			while not world.pending.is_empty():world._build_chunk(world.pending.pop_front())
			await physics_frame
			var cell:=Vector2i((p/20/world.chunk_m).floor());var key: String="%d,%d"%[cell.x,cell.y]
			indexed=indexed and id in world.data.chunks[key].get("bridges",[])
			drawn=drawn and world.chunks[cell].has_node("BridgeDeckClip") and world.chunks[cell].has_node("BridgeRailsClip")
			surfaced=surfaced and str(world.surface_at(p).name) in ["ASPHALT","GRAVEL","DIRT"]
			var query:=PhysicsShapeQueryParameters2D.new();query.shape=shape;query.collision_mask=1
			query.transform=Transform2D(direction.angle()+PI*.5,p)
			if not root.world_2d.direct_space_state.intersect_shape(query,1).is_empty():blocked.append([bridge.road,fraction])
	check("bridge_art_and_data_are_present_in_every_touched_chunk",indexed and drawn)
	check("bridges_keep_the_existing_driving_surface",surfaced)
	check("vehicle_fits_on_bridge_and_both_approaches",blocked.is_empty(),blocked)
	var before:=JSON.stringify(world.data.bridges);var wall_count: int=world.data.walls.size()
	Migration.apply(world.data,world.data.bridges.duplicate(true))
	check("runtime_bridge_migration_is_idempotent",before==JSON.stringify(world.data.bridges) and wall_count==world.data.walls.size())
	var editor=game.native_world_editor
	if not is_instance_valid(editor):
		editor=preload("res://scripts/dev/native_world_editor.gd").new()
		editor.world=world;editor.player=game.vehicle;editor.driving_camera=get_first_node_in_group("player_camera");editor.traffic_network=world.get_node("AmbientTraffic").network
		game.add_child(editor)
		await process_frame
	check("editor_opens_with_automatic_bridges",editor!=null and editor.open_editor())
	var fixture_water: Array[Vector2]=[Vector2(1050,980),Vector2(1130,980),Vector2(1130,1020),Vector2(1050,1020)]
	editor.authoring.add_region(fixture_water,"lake")
	var points: Array[Vector2]=[Vector2(900,1000),Vector2(1300,1000)]
	var identity: String=editor.authoring.add_road_path(points,{"roadClass":"country","surface":"asphalt","width":10,"lanes":2})
	editor.source_id=identity;editor._refresh_authoring()
	var id:=int(identity.trim_prefix("road-"))
	check("new_editor_road_over_water_gets_a_bridge_immediately",not identity.is_empty() and editor.bridge_preview.by_road.get(id,[]).size()>0)
	var generations: int=editor.bridge_preview.generation_count
	editor._refresh_authoring()
	check("unchanged_editor_bridges_are_cached",editor.bridge_preview.generation_count==generations)
	editor.authoring.move_shape("roads",identity,Vector2(0,-100));editor._refresh_authoring()
	check("moving_road_back_onto_land_removes_bridge",editor.bridge_preview.by_road.get(id,[]).is_empty())
	editor._undo()
	check("undo_restores_the_automatic_bridge",editor.bridge_preview.by_road.get(id,[]).size()>0)
	editor._discard_draft()
	var water: Array[Vector2]=[Vector2(280,385),Vector2(340,385),Vector2(340,420),Vector2(280,420)]
	var region_id: String=editor.authoring.add_region(water,"lake");editor._refresh_authoring()
	check("painting_water_under_an_existing_road_adds_a_bridge",not region_id.is_empty() and editor.bridge_preview.by_road.get(0,[]).size()>0 and editor.bridge_preview.redraw_roads.has(0))
	editor._undo()
	check("undoing_water_edit_removes_derived_bridge",not editor.bridge_preview.by_road.has(0))
	editor._fit_map();await process_frame
	check("full_map_editor_includes_bridge_rendering",editor.overview_renderer.full_world.content.bridges.size()==world.data.bridges.size())
	editor._discard_draft();editor.close_editor()
	check("leaving_editor_clears_bridge_preview_masks",Art.editor_hidden.is_empty())
	check("automatic_generation_does_not_write_real_map_files",FileAccess.get_sha256("res://worlds/published/world-8cc1cb9d88a1457b9b53.world.json")==original_hash)
	game.queue_free();await process_frame;await process_frame
	print("AUTOMATIC ROAD BRIDGES: ","PASS" if failures.is_empty() else "FAIL "+str(failures))
	quit(0 if failures.is_empty() else 1)
