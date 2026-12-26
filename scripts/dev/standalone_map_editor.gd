extends Node2D
## Native world-authoring scene. No vehicle, traffic AI, race, gameplay HUD,
## or live physical chunks are instantiated here.
const Coast = preload("res://scripts/world/morrow_coast.gd")
const Editor = preload("res://scripts/dev/native_world_editor.gd")
const Tiles = preload("res://scripts/dev/editor_render_tiles.gd")
const Dealers = preload("res://scripts/world/dealership_world.gd")
const Network = preload("res://scripts/world/traffic_network.gd")
const Library = preload("res://scripts/dev/native_map_library.gd")
const Session = preload("res://scripts/dev/native_map_edit_session.gd")
var ground: MorrowCoast
var native_world_editor: CanvasLayer
var map_tiles: Node2D
var editor_origin_camera: Camera2D
var editor_dealerships: Node2D
var lane_geometry: RefCounted


func _ready() -> void:
	if not (OS.has_feature("debug") or OS.has_feature("editor")):
		get_tree().call_deferred("change_scene_to_file","res://scenes/title_menu.tscn")
		return
	name = "StreetboundStandaloneWorldEditor"
	ground = Coast.new()
	ground.editor_render_only = true
	add_child(ground)
	if not ground.initialization_complete:
		_loading().finish()
		push_error("Standalone map failed to load baked world data.")
		return
	editor_dealerships = Node2D.new()
	editor_dealerships.set_script(Dealers)
	editor_dealerships.world = ground
	editor_dealerships.editor_render_only = true
	ground.dealerships = editor_dealerships
	add_child(editor_dealerships)
	map_tiles = Node2D.new()
	map_tiles.name = "CameraBoundEditorTiles"
	map_tiles.set_script(Tiles)
	map_tiles.world = ground
	map_tiles.prewarm_compact_world=true
	add_child(map_tiles)
	editor_origin_camera = Camera2D.new()
	editor_origin_camera.name = "EditorOriginCamera"
	editor_origin_camera.physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF
	editor_origin_camera.position = ground.spawn_position()
	if get_tree().has_meta("streetbound_editor_return_position"):
		var saved: Variant = get_tree().get_meta("streetbound_editor_return_position")
		if saved is Vector2:
			editor_origin_camera.position = saved
		get_tree().remove_meta("streetbound_editor_return_position")
	editor_origin_camera.zoom = Vector2(0.35,0.35)
	add_child(editor_origin_camera)
	editor_origin_camera.make_current()
	native_world_editor = CanvasLayer.new()
	native_world_editor.set_script(Editor)
	native_world_editor.world = ground
	native_world_editor.driving_camera = editor_origin_camera
	# Static lane and junction geometry only; no AI or traffic vehicles.
	lane_geometry = Network.new()
	lane_geometry.build(ground.data)
	native_world_editor.traffic_network = lane_geometry
	native_world_editor.standalone_mode = true
	native_world_editor.render_tiles = map_tiles
	add_child(native_world_editor)
	native_world_editor.call_deferred("open_editor")
	if get_tree().has_meta("streetbound_editor_resume_map"):
		var file := str(get_tree().get_meta("streetbound_editor_resume_map"))
		get_tree().remove_meta("streetbound_editor_resume_map")
		call_deferred("_resume_custom_map",file)
	else:call_deferred("_editor_ready")


func _editor_ready()->void:
	# Small maps fit the existing bounded detail budget in their entirety.
	# Warm the static native canvases under the loading overlay rather than
	# creating them during the first user drag. Larger maps remain streamed.
	# A scene replacement can remove this node before its coroutine resumes.
	# Keep an operation token so returning to the menu or starting Test Drive
	# cannot let an older warmup change or finish the replacement overlay.
	if not is_inside_tree():return
	var tree:=get_tree()
	var loading:=_loading()
	var token:=loading.generation
	var deadline:=Time.get_ticks_msec()+60000
	while is_inside_tree() and is_instance_valid(map_tiles) and map_tiles.compact_world_warming() and Time.get_ticks_msec()<deadline:
		if loading.generation!=token:return
		loading.set_stage("Preparing detailed map artwork.",token)
		await tree.process_frame
	if not is_inside_tree() or loading.generation!=token:return
	loading.scene_ready("res://scenes/world_editor.tscn")

func _resume_custom_map(file: String) -> void:
	# Leave the shield up until the actual saved map and camera are restored.
	call_deferred("_editor_ready")
	if not is_instance_valid(native_world_editor) or not native_world_editor.active:
		return
	var where: Vector2 = native_world_editor.editor_camera.global_position
	var recovery: Dictionary=native_world_editor.map_switcher.recover_source(file)
	if recovery.doc.is_empty():
		native_world_editor._notice(str(recovery.message))
		return
	if not native_world_editor.map_switcher.open_saved(native_world_editor,file):return
	var doc: Dictionary=native_world_editor.authoring.doc
	# Map activation fits the entire map; restore the user's pre-drive editor view.
	native_world_editor.editor_camera.global_position = where
	native_world_editor._update_view(true)
	native_world_editor.map_switcher.reload_list()
	var reason: String=str(get_tree().get_meta("streetbound_test_drive_error",""))
	if not reason.is_empty():
		get_tree().remove_meta("streetbound_test_drive_error")
	if not str(recovery.message).is_empty():
		native_world_editor._notice(str(recovery.message))
	elif not reason.is_empty():
		native_world_editor._notice("Test Drive could not start: "+reason)
	else:
		native_world_editor._notice("Returned from full-game Test Drive. Continue editing "+str(doc.name)+".")

const LoadingScreen=preload("res://scripts/ui/loading_overlay.gd")
func _loading()->LoadingScreen:
	return get_node("/root/LoadingOverlay") as LoadingScreen
