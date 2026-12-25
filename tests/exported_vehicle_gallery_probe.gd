extends SceneTree
## Runs against the actual exported PCK from outside the checkout. An
## imported texture must be usable even though its raw PNG is not packed.
func _initialize()->void:call_deferred("_run")

func _run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):
		printerr("FAIL isolated packed-gallery QA profile required")
		quit(1);return
	root.size=Vector2i(1440,900)
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	for i in 10:await process_frame
	if not game.ground.initialization_complete:
		printerr("FAIL packed world failed initialization")
		quit(1);return
	game.vehicle.set_physics_process(false)
	game.pause_menu.pause_game()
	var dashboard:Node=game.pause_menu.dashboard
	dashboard.show_section("cars")
	# The real dashboard intentionally loads only one new thumbnail per frame.
	for i in 30:await process_frame
	var visible_area:Rect2=dashboard.car_scroller.get_global_rect().grow(45.0)
	var visible_rows:=0
	var imported_only:=0
	var loaded:=0
	for row in dashboard.car_rows:
		if not row.row.visible or not visible_area.intersects(row.row.get_global_rect()):continue
		visible_rows+=1
		var path:=str(row.entry.texture)
		var resource_exists:=ResourceLoader.exists(path,"Texture2D")
		var raw_exists:=FileAccess.file_exists(path)
		var thumbnail_loaded:bool=row.photo.texture!=null
		if resource_exists:
			if not raw_exists:imported_only+=1
			if thumbnail_loaded:loaded+=1
		print("PACKED GALLERY ",path," resource=",resource_exists," raw=",raw_exists," thumbnail=",thumbnail_loaded)
	var ok:=visible_rows>0 and imported_only>0 and loaded==visible_rows
	print("PACKED GALLERY: ","PASS" if ok else "FAIL"," visible=",visible_rows," imported-only=",imported_only," thumbnails=",loaded)
	quit(0 if ok else 1)
