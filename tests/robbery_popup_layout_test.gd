extends SceneTree
## Popup visual/layout regression. No changes to scoring or gameplay rules.
const RobberyPopup=preload("res://scripts/robbery/robbery_popup.gd")
var failures:=0
func _initialize()->void:call_deferred("_run")
func check(label:String,ok:bool,detail:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,str(detail)])
	if not ok:failures+=1
func _run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):
		printerr("FAIL isolated profile required");quit(1);return
	var screenshot_folder:=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
	for dims in [Vector2i(1440,900),Vector2i(960,600)]:
		root.size=dims
		for i in 4:await process_frame
		var popup:CanvasLayer=RobberyPopup.new()
		root.add_child(popup)
		check("popup_opens_at_"+str(dims),popup.start({"robbery_tier":"bank","robbery_risk":"maximum"},250000,42,1.0,"Blackline Exchange Bank"))
		for i in 8:await process_frame
		var score:Label=popup.score_label
		var header:HBoxContainer=score.get_parent()
		var font:Font=score.get_theme_font("font")
		var size:int=score.get_theme_font_size("font_size")
		var expected:=font.get_string_size(score.text,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x
		check("full_score_width_"+str(dims),score.size.x>=expected-1.0, [score.size.x,expected,score.text])
		check("compact_single_line_header_"+str(dims),score.get_line_count()==1 and header.size.y<45 and score.autowrap_mode==TextServer.AUTOWRAP_OFF, header.size)
		check("body_and_loot_controls_remain_visible_"+str(dims),popup.content.size.y>100 and is_instance_valid(popup.bag_items),popup.content.size)
		if not screenshot_folder.is_empty() and DisplayServer.get_name()!="headless":
			await RenderingServer.frame_post_draw
			var image:=root.get_texture().get_image()
			check("gpu_layout_capture_"+str(dims),not image.is_empty() and image.save_png(screenshot_folder.path_join("Robbery_Popup_%dx%d.png"%[dims.x,dims.y]))==OK,image.get_size())
		popup.cancel()
		for i in 3:await process_frame
	print("ROBBERY POPUP LAYOUT: %s"%["PASS" if failures==0 else "FAIL"])
	quit(0 if failures==0 else 1)
