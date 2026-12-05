extends RefCounted
## Explicit, local, read-only gameplay snapshot. No save data or network identifiers.
static func snapshot(world: Node, pixels_per_metre: float = 20.0) -> Dictionary:
	var player: Node2D = world.vehicle if is_instance_valid(world.vehicle) else null
	var position_m := Vector2.ZERO
	# Morrow Coast uses 20 pixels per metre; passed by caller below.
	if is_instance_valid(player):
		position_m = player.global_position / pixels_per_metre
	var errors: Array = []
	for key in world.failed_chunks:
		if errors.size() >= 20:
			break
		errors.append({"chunk": str(key).left(80), "reason": str(world.failed_chunks[key]).left(300)})
	return {
		"schema_version": 1,
		"captured_utc": Time.get_datetime_string_from_system(true),
		"engine_version": Engine.get_version_info().get("string", "unknown"),
		"headless": DisplayServer.get_name() == "headless",
		"physics_ticks_per_second": Engine.physics_ticks_per_second,
		"player_present": is_instance_valid(player),
		"position_m": [position_m.x, position_m.y],
		"world": {
			"archive_status": str(world.archive_audit.get("status", "NOT INITIALIZED")),
			"roads": world.data.get("roads", []).size(),
			"props": world.data.get("props", []).size(),
			"active_chunks": world.active_chunk_count(),
			"cached_chunks": world.chunks.size(),
			"failed_chunk_count": world.failed_chunks.size(),
			"failed_chunk_sample": errors,
			"world_init_ms": world.world_init_ms,
			"max_chunk_build_ms": float(world.max_chunk_build_usec) / 1000.0,
			"traffic_count": world.get_tree().get_nodes_in_group("traffic_vehicle").size()
		},
		"performance": {
			"fps": Performance.get_monitor(Performance.TIME_FPS),
			"cpu_frame_ms": Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
			"physics_ms": Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
			"draw_calls": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			"texture_bytes": Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED),
			"static_memory_bytes": Performance.get_monitor(Performance.MEMORY_STATIC),
			"node_count": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
			"frame_statistics": world.frame_statistics()
		}
	}

static func export_report(world: Node, directory: String = "user://qa-reports", pixels_per_metre: float = 20.0) -> Dictionary:
	var absolute_dir := ProjectSettings.globalize_path(directory)
	var err := DirAccess.make_dir_recursive_absolute(absolute_dir)
	if err != OK:
		return {"ok": false, "error": error_string(err)}
	var stamp := Time.get_datetime_string_from_system(true).replace(":", "-")
	var path := directory.path_join("streetbound-%s-%d.json" % [stamp, Time.get_ticks_usec()])
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return {"ok": false, "error": error_string(FileAccess.get_open_error())}
	file.store_string(JSON.stringify(snapshot(world, pixels_per_metre), "\t"))
	file.flush()
	err = file.get_error()
	file.close()
	if err != OK:
		return {"ok": false, "error": error_string(err)}
	return {"ok": true, "path": ProjectSettings.globalize_path(path)}
