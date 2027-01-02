extends SceneTree
var failures: Array[String]=[]
func _initialize() -> void:call_deferred("run")
func check(label: String,ok: bool) -> void:
	print("%s %s"%["PASS" if ok else "FAIL",label])
	if not ok:failures.append(label)
func run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.runtime/race-editor-test"))
	OS.set_environment("STREETBOUND_EDITOR_RECOVERY_PATH","res://.runtime/race-editor-test/recovery.json")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("res://.runtime/race-editor-test/recovery.json"))
	var archive_hash:=FileAccess.get_sha256("res://worlds/published/world-8cc1cb9d88a1457b9b53.world.json")
	var scene=load("res://scenes/world_editor.tscn").instantiate();root.add_child(scene)
	for i in 6:await process_frame
	var e=scene.native_world_editor;var form=e.race_editor
	var original_race_count: int=e.authoring.doc.races.size()
	var metadata=preload("res://scripts/vehicle/vehicle_selection_metadata.gd")
	form.begin_route(e);form.title.text="Editor Fixture Circuit";form.mode.select(1);form.laps.value=3;form.required_level.value=12
	e.draft_points.assign([Vector2(519.43,219.97),Vector2(772.43,217.57),Vector2(791.98,113.10)])
	e._update_context_panels();check("race_drawing_has_finish_control",not e.finish_button.disabled and form.panel.visible)
	e._finish_shape()
	var id: String=e.source_id;var race: Dictionary=e.authoring.race_at_id(id)
	check("editor_creates_named_circuit_with_laps",not race.is_empty() and race.name=="Editor Fixture Circuit" and race.mode=="circuit" and int(race.laps)==3)
	check("race_setup_opens_automatically_after_placement",form.dialog_race_id==id and form.dialog.visible)
	check("required_driver_level_saved_during_creation",int(race.get("required_player_level",1))==12 and int(form.career_level.value)==12)
	# Simulate a legacy authored race: its prize tier is still metadata, not
	# a designer-selected opponent difficulty.
	var legacy_points: Array[Vector2]=[]
	for point in race.points:legacy_points.append(Vector2(float(point.x),float(point.y)))
	check("legacy_race_difficulty_still_valid",e.authoring.save_race(legacy_points,{"difficulty":"pro"},id)==id)
	form.open_for(e,id)
	check("legacy_tier_retained_without_fixed_difficulty_picker",form.legacy_difficulty=="pro" and not form.get("career_difficulty"))
	form.career_level.value=18
	var session_script: GDScript=e.authoring.get_script()
	var start_gate: Dictionary=session_script.race_gate_marker(race,0)
	var checkpoint_gate: Dictionary=session_script.race_gate_marker(race,1)
	check("circuit_start_finish_and_checkpoint_automatically_linked",
		start_gate.type=="race_start" and start_gate.name=="START / FINISH" and
		start_gate.properties.race_id==id and checkpoint_gate.type=="checkpoint" and
		checkpoint_gate.properties.race_id==id and int(checkpoint_gate.properties.gate_index)==1)
	var sprint: Dictionary=race.duplicate(true);sprint.mode="sprint"
	var finish_gate: Dictionary=session_script.race_gate_marker(sprint,sprint.points.size()-1)
	check("sprint_has_explicit_finish_marker",finish_gate.type=="finish" and finish_gate.properties.race_id==id)

	for i in 4:await process_frame
	var available: Vector2=e.get_viewport().get_visible_rect().size
	var target: Vector2i=form.dialog_target_size(available)
	check("race_dialog_targets_compact_viewport_size",
		form.dialog_target_size(Vector2(1920,1080))==Vector2i(980,620) and
		form.dialog_target_size(Vector2(800,600))==Vector2i(720,516))
	check("race_dialog_fits_parent_viewport",
		form.dialog.size.x<=maxi(target.x,int(available.x)) and
		form.dialog.size.y<=maxi(target.y,int(available.y)))
	var pages_scrollable:=true
	for tab in form.dialog_tabs.get_children():
		if not tab is ScrollContainer or tab.vertical_scroll_mode!=ScrollContainer.SCROLL_MODE_AUTO:
			pages_scrollable=false
	check("race_tabs_scroll_independently_with_fixed_save_footer",
		pages_scrollable and not form.dialog_tabs.is_ancestor_of(form.dialog_save_button) and
		form.dialog_save_button.is_visible_in_tree() and form.dialog.get_ok_button().is_visible_in_tree())

	form.dialog_type.select(1)
	form.dialog_opponents.value=3
	form.dialog_cash.value=12500
	form.dialog_driver_xp.value=275
	form.dialog_car_xp.value=150
	var tab_titles: Array[String]=[]
	for index in form.dialog_tabs.get_tab_count():
		tab_titles.append(form.dialog_tabs.get_tab_title(index))
	check("race_editor_has_read_only_multiplayer_rewards_preview",
		tab_titles.has("Race Setup") and tab_titles.has("Career & Unlocks") and
		tab_titles.has("Underground & Stakes") and tab_titles.has("Multiplayer Rewards") and
		not form.get("online_use_custom") and not form.get("online_cash"))
	form.multiplayer_rewards_button.pressed.emit()
	check("multiplayer_rewards_shortcut_opens_correct_tab",
		form.dialog_tabs.get_tab_title(form.dialog_tabs.current_tab)=="Multiplayer Rewards")
	form.dialog_tabs.current_tab=0
	check("multiplayer_preview_uses_same_winner_rewards_and_percentages",
		form.online_preview.text.contains("$12,500") and form.online_preview.text.contains("$8,125") and
		form.online_preview.text.contains("$5,000") and form.online_preview.text.contains("$3,125") and
		form.online_preview.text.contains("65%") and form.online_preview.text.contains("100% PART"))
	form.dialog_cash.value=20000
	check("multiplayer_preview_updates_live",form.online_preview.text.contains("$13,000"))
	form.dialog_cash.value=12500
	check("race_editor_has_dedicated_ai_tab",tab_titles.has("AI Opponents"))
	form.pool_search.clear()
	form.pool_brand.select(0)
	form._refresh_pool()
	form._select_visible_pool()
	check("full_catalog_pool_exceeds_old_limit",form.selected_pool.size()>128 and form.selected_pool.size()==form.pool_list.item_count)
	var definition_script=load("res://scripts/world/authored_race_definition.gd")
	check("full_catalog_pool_validates",definition_script.valid_rewards_and_opponents({"opponent_pool":form.selected_pool}))
	form._clear_pool()
	form.pool_class.select(3)
	form._refresh_pool()
	form._select_visible_pool()
	form.entry_class.select(2)
	form._add_eligible_class()
	form._add_eligible_class()
	var same_class:bool=form.selected_pool.size()>0 and form.selected_pool.size()<128 and form.selected_pool.size()==form._career_car_ids.size()
	for model in form.selected_pool:
		if not form._career_car_ids.has(model) or form._grade(form.Catalog.find_by_id(model))!="C":same_class=false
	check("class_shortcut_matches_ai_pool_and_never_duplicates_models",same_class)
	form._career_car_ids.clear()
	form.career_require_cars.deselect_all()
	form.pool_class.select(0)
	form._clear_pool()
	for index in form.pool_brand.item_count:
		if form.pool_brand.get_item_text(index)=="Audi":form.pool_brand.select(index);break
	form._refresh_pool()
	var only_audi: bool=form.pool_list.item_count>0
	for index in form.pool_list.item_count:
		if not form.pool_list.get_item_text(index).begins_with("Audi "):only_audi=false
	check("manufacturer_filter_limits_visible_models",only_audi)
	form.pool_brand.select(0)
	form._clear_pool()
	for index in form.pool_type.item_count:
		if form.pool_type.get_item_text(index)=="Truck":form.pool_type.select(index);break
	form._refresh_pool()
	var only_trucks: bool=form.pool_list.item_count>0 and form.pool_type.get_selected_metadata()=="Truck"
	for index in form.pool_list.item_count:
		var model: Dictionary=form.Catalog.find_by_id(str(form.pool_list.get_item_metadata(index)))
		only_trucks=only_trucks and "Truck" in metadata.tags(model)
	form._select_visible_pool()
	var trucks: Array[String]=form.selected_pool.duplicate()
	for index in form.pool_type.item_count:
		if form.pool_type.get_item_text(index)=="SUV":form.pool_type.select(index);break
	form._refresh_pool()
	var only_suvs: bool=form.pool_list.item_count>0 and form.pool_type.get_selected_metadata()=="SUV"
	for index in form.pool_list.item_count:
		var model: Dictionary=form.Catalog.find_by_id(str(form.pool_list.get_item_metadata(index)))
		only_suvs=only_suvs and "SUV" in metadata.tags(model)
	form._select_visible_pool()
	var trucks_preserved: bool=trucks.size()>0 and form.selected_pool.size()>trucks.size()
	for model in trucks:trucks_preserved=trucks_preserved and form.selected_pool.has(model)
	check("vehicle_type_filter_selects_trucks_and_suvs_without_losing_hidden_models",only_trucks and only_suvs and trucks_preserved)
	form.pool_type.select(0)
	form._refresh_pool()
	form.pool_selected_only.set_pressed_no_signal(true)
	form._refresh_pool()
	check("selected_only_shows_union_of_type_filters",form.pool_list.item_count==form.selected_pool.size())
	form.pool_selected_only.set_pressed_no_signal(false)
	form._clear_pool()
	for index in form.pool_brand.item_count:
		if form.pool_brand.get_item_text(index)=="Audi":form.pool_brand.select(index);break
	form.pool_sort.select(1)
	form._refresh_pool()
	var descending:=true
	for index in range(1,form.pool_list.item_count):
		if form.pool_list.get_item_text(index-1).to_lower()<form.pool_list.get_item_text(index).to_lower():descending=false
	check("opponent_catalog_descending_sort",descending)
	form.pool_brand.select(0)
	form.pool_sort.select(0)
	form.pool_search.text="Audi RS3";form._refresh_pool()
	var audi_found:=false
	for i in form.pool_list.item_count:
		if str(form.pool_list.get_item_metadata(i))=="audi-rs3":
			form._pool_selected(i,true);audi_found=true;break
	form.pool_search.text="Acura Integra";form._refresh_pool()
	var acura_found:=false
	for i in form.pool_list.item_count:
		if str(form.pool_list.get_item_metadata(i))=="acura-integra":
			form._pool_selected(i,true);acura_found=true;break
	check("race_pool_search_keeps_selection_across_filters",audi_found and acura_found and form.selected_pool.size()==2)
	var history_before: int=e.authoring.history.size()
	form.loot_ui.policy.select(0)
	form.loot_ui.grade.select(3)
	form.loot_ui.mode.select(2)
	form._save_dialog(e)
	var configured: Dictionary=e.authoring.race_at_id(id)
	check("custom_parts_and_class_rule_saved",not configured.has("loot_min") and not configured.has("loot_max") and configured.get("class_rule")=="current" and configured.get("recommended_grade")=="C")
	var saved_ok: bool=e.authoring.history.size()==history_before+1 and configured.enemy_starts.size()==3 and \
		configured.get("opponent_pool",[]).has("audi-rs3") and configured.get("opponent_pool",[]).has("acura-integra") and \
		int(configured.get("reward_cash",0))==12500 and int(configured.get("reward_player_xp",0))==275 and int(configured.get("reward_car_xp",0))==150 and \
		not configured.has("multiplayer_reward_custom") and not configured.has("multiplayer_reward_cash") and not configured.has("_shared_race_rewards")
	if not saved_ok:
		print("RACE SAVE AUDIT: history ",history_before,"=>",e.authoring.history.size(),
			" rivals=",configured.get("enemy_starts",[]).size()," pool=",configured.get("opponent_pool",[]),
			" payout=",configured.get("reward_cash",-1),"/",configured.get("reward_player_xp",-1),"/",
			configured.get("reward_car_xp",-1)," error=",form.dialog_message.text)
	check("edit_race_saves_pool_enemy_count_and_revenue",saved_ok)
	check("legacy_reward_tier_preserved_on_save",configured.get("difficulty","")=="pro")
	check("race_setup_level_edit_saved",int(configured.get("required_player_level",1))==18 and int(form.required_level.value)==18)
	e._undo()
	check("race_edit_settings_are_undoable",not e.authoring.race_at_id(id).has("opponent_pool") or e.authoring.race_at_id(id).get("opponent_pool",[]).is_empty())
	check("undo_restores_original_driver_level",int(e.authoring.race_at_id(id).get("required_player_level",1))==12)
	e._redo()
	form.open_for(e,id)
	check("redo_restores_driver_level_lock",int(form.career_level.value)==18)
	check("race_editor_resets_type_filter_on_reopen",form.pool_type.selected==0)
	check("race_editor_reopens_with_derived_multiplayer_prizes",
		form.online_preview.text.contains("$12,500") and form.online_preview.text.contains("$8,125"))
	check("custom_parts_survive_redo",form.loot_ui.policy.selected==0 and form.loot_ui.mode.selected==2)
	# Leave the shared bake fixture open to the starter car for the driving tests.
	form.loot_ui.grade.select(0)
	form.dialog_type.select(2)
	form._save_dialog(e)
	check("class_filter_can_be_removed",not e.authoring.race_at_id(id).has("class_rule"))
	check("race_type_time_trial_has_zero_ai",e.authoring.race_at_id(id).enemy_starts.is_empty())
	form.open_for(e,id)
	form.dialog_type.select(1)
	form.dialog_opponents.value=3
	form._save_dialog(e)
	check("race_type_circuit_restores_ai",e.authoring.race_at_id(id).enemy_starts.size()==3)
	form.open_for(e,id)
	form.dialog_type.select(0)
	form._save_dialog(e)
	check("race_type_point_to_point_is_sprint",e.authoring.race_at_id(id).mode=="sprint")
	form.open_for(e,id)
	form.dialog_type.select(1)
	form._save_dialog(e)
	check("race_type_circuit_reloads_and_keeps_rewards",
		e.authoring.race_at_id(id).mode=="circuit" and int(e.authoring.race_at_id(id).reward_cash)==12500)
	check("edit_race_button_available_after_placement",not form.edit_button.disabled)
	e._choose_tool("move_prop");e.source_id=id;e.source_anchor=1;e._refresh_authoring()
	check("race_has_checkpoint_picker_and_settings",e.point_picker.visible and not e.split_road_button.visible and form.panel.visible and e.point_picker.item_count==4)
	var nearest_road: Dictionary=e.authoring.doc.roads[0]
	var sample_path: PackedVector2Array=e._source_road_path(nearest_road)
	var road_at: Vector2=sample_path[sample_path.size()/2]
	var snapped: Vector2=e._road_draw_point(road_at+Vector2(2,3),true,true)
	check("race_checkpoints_snap_to_real_roads",snapped.is_finite() and snapped.distance_to(road_at)<20)
	check("race_rejects_off_road_gate_clicks",not e._road_draw_point(Vector2(1,1),true,true).is_finite())
	e._add_point()
	check("add_checkpoint_activates_road_click_mode",e.tool_name=="race_checkpoint" and e.source_id==id and e.source_anchor==1)
	e._source_click(road_at*20)
	check("mapped_checkpoint_added_in_selected_order",e.authoring.race_at_id(id).points.size()==4 and e.source_anchor==2 and Vector2(e.authoring.race_at_id(id).points[2].x,e.authoring.race_at_id(id).points[2].y).distance_to(road_at)<2)
	e._undo();check("checkpoint_add_is_undoable",e.authoring.race_at_id(id).points.size()==3)
	e._choose_tool("move_prop");e.source_id=id;e.source_anchor=1;e._refresh_authoring()
	var gate_before: Dictionary=e.authoring.race_at_id(id).duplicate(true)
	check("race_start_cannot_be_deleted",not e.authoring.change_race_points(id,0,true) and gate_before==e.authoring.race_at_id(id))
	check("cannot_reorder_race_start",not e.authoring.reorder_race_checkpoint(id,0,1))
	check("race_checkpoint_order_can_change",e.authoring.reorder_race_checkpoint(id,1,1) and e.authoring.race_at_id(id).points[1]==gate_before.points[2])
	e._undo()
	form.competition.select(1);form.change_competition(e)
	check("time_trial_removes_all_AI_opponents",e.authoring.race_at_id(id).get("enemy_starts",[]).is_empty())
	form.competition.select(0);form.change_competition(e);form.opponents.value=4
	check("AI_race_can_have_four_opponents",e.authoring.race_at_id(id).get("enemy_starts",[]).size()==4)
	check("native_both_rival_inputs_allow_ten",int(form.opponents.max_value)==10 and int(form.dialog_opponents.max_value)==10)
	var original_four: Array=e.authoring.race_at_id(id).enemy_starts.duplicate(true)
	form.opponents.value=10
	var ten: Dictionary=e.authoring.race_at_id(id)
	check("sidebar_saves_ten_retaining_four_manual_slots",ten.enemy_starts.size()==10 and ten.enemy_starts.slice(0,4)==original_four)
	check("all_eleven_start_slots_editable",form.grid_slot.item_count==11)
	form.open_for(e,id)
	check("dialog_reopens_with_ten_rivals",int(form.dialog_opponents.value)==10)
	form._save_dialog(e)
	var ten_file:=FileAccess.open("res://.runtime/race-editor-test/source-ten.json",FileAccess.WRITE)
	ten_file.store_string(JSON.stringify(e.bridge._python_typed_source(e.authoring.doc)));ten_file.close()
	var ten_reloaded: Variant=e.authoring.get_script().new()
	var ten_loaded: bool=ten_reloaded.load_source("res://.runtime/race-editor-test/source-ten.json")
	var restored_slots: Array=ten_reloaded.race_at_id(id).get("enemy_starts",[])
	var ten_matches: bool=ten_loaded and restored_slots.size()==10
	if ten_matches:
		for i in 10:
			var expected: Dictionary=ten.enemy_starts[i]
			var actual: Dictionary=restored_slots[i]
			ten_matches=ten_matches and is_equal_approx(float(actual.x),float(expected.x)) and is_equal_approx(float(actual.y),float(expected.y)) and is_equal_approx(float(actual.rotation),float(expected.rotation))
	check("ten_grid_round_trips_reopened_native_source",ten_matches)
	form.competition.select(1);form.change_competition(e)
	check("race_can_switch_back_to_solo",e.authoring.race_at_id(id).get("enemy_starts",[]).size()==0)
	e.source_anchor=1;e._refresh_authoring()
	var old: Dictionary=e.authoring.race_at_id(id).duplicate(true)
	e.inspector_x.value=0
	check("checkpoint_coordinates_reject_off_road_edits",e.authoring.race_at_id(id).points==old.points)
	check("race_point_edit_is_undoable",e.authoring.move_race_point(id,1,Vector2(float(old.points[1].x)+2,float(old.points[1].y))))
	e._undo()
	var copy: String=e.authoring.duplicate_entity(id)
	check("race_duplicate_and_delete_are_supported",not copy.is_empty() and e.authoring.delete_entity(copy) and e.authoring.doc.races.size()==original_race_count+1)
	e.source_id=id;e.source_anchor=-1;e._refresh_authoring()
	var found:=false
	for i in e.entity_list.item_count:found=found or str(e.entity_list.get_item_metadata(i))==id
	check("race_is_listed_with_world_objects",found)
	var actual_before:Dictionary=e.authoring.race_at_id(id).duplicate(true)
	form.begin_signup(e)
	check("signup_placement_mode_visible_and_keeps_selected_race",e.tool_name=="race_signup" and e.source_id==id and form.signup_fields.visible)
	var target_signup:=Vector2(12.37,16.94)
	e._source_click(target_signup*20)
	var actual_signup:Dictionary=e.authoring.race_at_id(id)
	check("native_signup_click_is_free_not_snapped_and_preserves_grid",actual_signup.has("signup") and Vector2(actual_signup.signup.x,actual_signup.signup.y).distance_to(target_signup)<.01 and actual_signup.points==actual_before.points and actual_signup.player_start==actual_before.player_start)
	check("native_signup_selected_from_canvas",e._pick_race_handle(target_signup*20).get("kind","")=="race_signup")
	form.signup_radius.value=5
	check("native_signup_radius_control_changes_only_signup",float(e.authoring.race_at_id(id).signup.radius)==5 and e.authoring.race_at_id(id).points==actual_before.points)
	form.open_gate_shape(e,true)
	check("native_signup_shape_board_opens",e.get_children().any(func(node:Node)->bool:return node is AcceptDialog and node.title=="Race signup area"))
	for node in e.get_children():
		if node is AcceptDialog and node.title=="Race signup area":node.hide();node.queue_free()
	var file=FileAccess.open("res://.runtime/race-editor-test/source.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(e.bridge._python_typed_source(e.authoring.doc)));file.close()
	var restored=e.authoring.get_script().new();check("race_source_can_be_reopened",restored.load_source("res://.runtime/race-editor-test/source.json") and restored.race_at_id(id).name==race.name and
		int(restored.race_at_id(id).get("reward_cash",0))==12500 and not restored.race_at_id(id).has("multiplayer_reward_cash") and int(restored.race_at_id(id).get("required_player_level",1))==18)
	var stamp:=JSON.stringify(e.authoring.doc)
	var bad: Array[Vector2]=[Vector2(2000,2000),Vector2(2001,2000)]
	check("invalid_race_does_not_modify_draft",e.authoring.save_race(bad,{"name":"Bad","mode":"sprint"}).is_empty() and stamp==JSON.stringify(e.authoring.doc))
	for i in 3:await process_frame
	check("race_controls_fit_in_settings_sidebar",e.settings_panel.get_rect().end.x<=e.canvas_rect.position.x)
	if DisplayServer.get_name()!="headless":
		e.editor_camera.global_position=Vector2(600,220)*20;e.editor_camera.zoom=Vector2.ONE*.13;e._position_camera_canvas();e._update_view(true)
		for i in 6:await process_frame
		await RenderingServer.frame_post_draw;root.get_texture().get_image().save_png("res://.runtime/race-editor-test/editor.png")
	e._discard_draft();scene.queue_free();await process_frame;await process_frame
	check("race_editor_does_not_write_playable_archive",FileAccess.get_sha256("res://worlds/published/world-8cc1cb9d88a1457b9b53.world.json")==archive_hash)
	print("RACE EDITOR: ","PASS" if failures.is_empty() else str(failures));quit(0 if failures.is_empty() else 1)
