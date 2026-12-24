extends SceneTree
const Art=preload("res://scripts/world/coast_art.gd")
const Editor=preload("res://scripts/dev/native_world_editor.gd")
func _initialize()->void:call_deferred("run")
func run()->void:
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	await process_frame
	var editor=game.native_world_editor
	if editor==null:
		editor=Editor.new()
		editor.world=game.ground
		editor.player=game.vehicle
		editor.driving_camera=get_first_node_in_group("player_camera")
		editor.traffic_network=game.ground.get_node("AmbientTraffic").get("network")
		game.add_child(editor)
		await process_frame
	if not editor.open_editor():
		printerr("FAIL editor open");quit(1);return
	var exists:bool=editor.asset_entries.any(func(item:Dictionary)->bool:return str(item.get("path","")).ends_with("Mariner Casino.webp"))
	editor.asset_category.select(0)
	editor.asset_search.text="Mariner Casino"
	editor._filter_assets()
	await process_frame
	var hidden:bool=editor.asset_grid.get_child_count()==0
	var original_entry:Dictionary={}
	for entry in editor.asset_entries:
		if str(entry.get("path","")).ends_with("/CornerShop.png"):original_entry=entry;break
	print("ORIGINAL CATALOG ENTRY ",original_entry.get("name","missing"))
	editor.asset_search.text=str(original_entry.get("name","CornerShop"))
	editor._filter_assets()
	await process_frame
	var visible_original:bool=editor.asset_grid.get_child_count()>0
	var thumbnail_ok:=Art.editor_preview(str(original_entry.get("path","")),Art.project_sprite(str(original_entry.get("path",""))))==Art.project_sprite(str(original_entry.get("path","")))
	for i in game.ground.data.props.size():
		var prop:Dictionary=game.ground.data.props[i]
		if not str(prop.get("asset_path","")).ends_with("OakTree.png"):continue
		editor._update_selection({"kind":"prop","index":i})
		thumbnail_ok=editor.selected_preview.texture==Art.project_sprite(str(prop.asset_path))
		break
	print("NATIVE ART PALETTE ",{"retained_registry":exists,"paused_hidden":hidden,"original_visible":visible_original,"original_selection_thumbnail":thumbnail_ok})
	var legacy_hidden:bool=not editor.asset_entries.any(func(item:Dictionary)->bool:return Art.legacy_map_art_path(str(item.get("path",""))))
	print("LEGACY RESTORED ART HIDDEN FROM NEW PALETTE ",legacy_hidden)
	var okay:=exists and hidden and visible_original and thumbnail_ok and legacy_hidden
	print("NATIVE ORIGINAL ART PALETTE: %s"%["PASS" if okay else "FAIL"])
	game.queue_free()
	await process_frame
	quit(0 if okay else 1)
