extends SceneTree
## End-to-end settings binding UI, input capture, persistent profiles and
## reserved Escape fallback. Test process has isolated user:// settings.
const ControlBindings = preload("res://scripts/input/controls.gd")
var controls: Variant
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func check(label: String, valid: bool, detail: Variant = "") -> void:
	print("%s %s: %s" % ["PASS" if valid else "FAIL",label,str(detail)])
	if not valid:
		failures.append(label)

func key_input(key_code: int) -> void:
	var event := InputEventKey.new()
	event.pressed = true
	event.keycode = key_code
	event.physical_keycode = key_code
	root.push_input(event)

func typed_input(key_code:int,unicode:int)->void:
	for pressed in [true,false]:
		var event:=InputEventKey.new()
		event.pressed=pressed
		event.keycode=key_code
		event.physical_keycode=key_code
		event.unicode=unicode
		root.push_input(event,true)
		await process_frame


func mouse_input(button_index: int) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button_index
	event.pressed = true
	event.position = Vector2.ZERO
	root.push_input(event)

func controller_button(button_index: int) -> void:
	var event := InputEventJoypadButton.new()
	event.pressed = true
	event.button_index = button_index
	event.device = 0
	root.push_input(event)

func controller_axis(index: int, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = index
	event.axis_value = value
	event.device = 0
	root.push_input(event)

func _run() -> void:
	controls = root.get_node_or_null("Controls")
	if controls == null:
		controls = ControlBindings.new()
		controls.name = "Controls"
		root.add_child(controls)
	controls.restore_defaults()
	check("obsolete_f1_action_not_registered",
		not controls.ACTIONS.has("tuning") and not InputMap.has_action("tuning"))
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var menu: Variant = main.pause_menu
	check("original_driving_bindings_initialized",
		controls.binding_text("throttle","keyboard")=="W" and
		controls.binding("throttle","controller") is InputEventJoypadMotion)
	check("world_shortcuts_registered_as_real_actions",
		controls.ACTIONS.has("map") and controls.ACTIONS.has("garage") and
		controls.ACTIONS.has("upgrades") and controls.ACTIONS.has("pause"))
	check("zoom_has_mouse_wheel_and_controller_defaults",
		controls.ACTIONS.has("zoom_in") and controls.ACTIONS.has("zoom_out") and
		controls.binding_text("zoom_in","keyboard")=="Mouse Wheel Up" and
		controls.binding_text("zoom_out","keyboard")=="Mouse Wheel Down" and
		controls.binding("zoom_in","controller") is InputEventJoypadMotion)
	menu.pause_game()
	menu.open_settings()
	check("settings_have_general_and_controls_tabs",
		menu.general_tab_button != null and menu.controls_tab_button != null and
		menu.settings_tab == "general" and
		menu.settings_screen.controls["sfx_toggle"].visible)
	var sound_toggle: Control=menu.settings_screen.controls["sfx_toggle"]
	var camera_toggle: Control=menu.settings_screen.controls["camera_toggle"]
	check("general_switches_fit_before_context_card",sound_toggle.position.x+sound_toggle.size.x<=546 and camera_toggle.position.x+camera_toggle.size.x<=546 and menu.developer_toggle.position.x+menu.developer_toggle.size.x<=546)
	menu.controls_tab_button.pressed.emit()
	check("controls_footer_does_not_overlap_restore_button",not menu.settings_footer.visible)
	check("controls_tab_replaces_general_settings",
		menu.settings_tab=="controls" and menu.controls_page.visible and
		not menu.settings_screen.controls["volume_slider"].visible and
		menu.binding_rows.size()==controls.ACTIONS.size())
	var brake_kb: Button = menu.binding_rows["brake"]["keyboard"]
	var brake_pad: InputEvent = controls.binding("brake","controller")
	brake_kb.pressed.emit()
	check("capture_prompt_appears",menu.capture_action=="brake" and
		menu.capture_device=="keyboard" and brake_kb.text.contains("PRESS KEY"))
	key_input(KEY_K)
	await process_frame
	check("keyboard_binding_captured_from_real_input",
		menu.capture_action=="" and controls.binding_text("brake","keyboard")=="K")
	check("changing_keyboard_preserves_brake_controller_axis",
		controls.binding("brake","controller") is InputEventJoypadMotion and
		(controls.binding("brake","controller") as InputEventJoypadMotion).axis ==
		(brake_pad as InputEventJoypadMotion).axis)
	var nitrous_pad: Button = menu.binding_rows["nitrous"]["controller"]
	nitrous_pad.pressed.emit()
	controller_button(JOY_BUTTON_RIGHT_STICK)
	await process_frame
	check("controller_button_can_be_remapped_independently",
		controls.binding("nitrous","controller") is InputEventJoypadButton and
		(controls.binding("nitrous","controller") as InputEventJoypadButton).button_index ==
		JOY_BUTTON_RIGHT_STICK and controls.binding_text("nitrous","keyboard")=="N")
	menu.binding_rows["left"]["controller"].pressed.emit()
	controller_axis(JOY_AXIS_RIGHT_X,-1.0)
	await process_frame
	check("controller_axis_and_direction_captured",
		controls.binding("left","controller") is InputEventJoypadMotion and
		(controls.binding("left","controller") as InputEventJoypadMotion).axis ==
		JOY_AXIS_RIGHT_X and
		(controls.binding("left","controller") as InputEventJoypadMotion).axis_value < 0.0)
	menu.binding_rows["zoom_in"]["keyboard"].pressed.emit()
	key_input(KEY_I)
	await process_frame
	var camera: Variant = get_first_node_in_group("player_camera")
	var prior_zoom: float = camera.player_zoom_multiplier
	Input.action_press("zoom_in")
	camera._physics_process(0.15)
	Input.action_release("zoom_in")
	check("rebound_camera_zoom_in_changes_real_game_camera",
		controls.binding_text("zoom_in","keyboard")=="I" and
		camera.player_zoom_multiplier>prior_zoom)
	menu.binding_rows["throttle"]["keyboard"].pressed.emit()
	mouse_input(MOUSE_BUTTON_RIGHT)
	await process_frame
	check("mouse_button_can_replace_keyboard_input",
		controls.binding_text("throttle","keyboard")=="Mouse Right")
	# Real pointer side buttons are not scroll-wheel events, and zoom wheel
	# bindings can be restored individually without resetting all controls.
	menu.binding_rows["nitrous"]["keyboard"].pressed.emit()
	mouse_input(MOUSE_BUTTON_XBUTTON1)
	await process_frame
	check("mouse_back_can_be_bound_from_capture",
		menu.capture_action=="" and controls.binding_text("nitrous","keyboard")=="Mouse Back")
	menu.binding_rows["interact"]["keyboard"].pressed.emit()
	mouse_input(MOUSE_BUTTON_XBUTTON2)
	await process_frame
	check("mouse_forward_can_be_bound_from_capture",
		menu.capture_action=="" and controls.binding_text("interact","keyboard")=="Mouse Forward")
	menu.binding_rows["zoom_in"]["keyboard"].pressed.emit()
	mouse_input(MOUSE_BUTTON_WHEEL_UP)
	await process_frame
	check("wheel_can_be_individually_restored_to_zoom",
		menu.capture_action=="" and controls.binding_text("zoom_in","keyboard")=="Mouse Wheel Up")
	menu.binding_rows["brake"]["keyboard"].pressed.emit()
	mouse_input(MOUSE_BUTTON_WHEEL_DOWN)
	await process_frame
	check("scroll_wheel_does_not_bind_to_brake",
		menu.capture_action=="brake" and controls.binding_text("brake","keyboard")=="K")
	key_input(KEY_ESCAPE)
	await process_frame
	var side_bindings := ConfigFile.new()
	check("side_buttons_and_wheel_persist",side_bindings.load("user://controls.cfg")==OK and
		side_bindings.get_value("bindings","nitrous").any(func(e):return e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_XBUTTON1) and
		side_bindings.get_value("bindings","interact").any(func(e):return e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_XBUTTON2) and
		side_bindings.get_value("bindings","zoom_in").any(func(e):return e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_WHEEL_UP))
	# A swap must not bypass the input restrictions of the receiving action.
	# Before the new guard, rebinding zoom to M injected a wheel event into
	# Transmission; rebinding Pause to F injected Escape into Interact.
	controls.restore_defaults()
	menu.binding_rows["zoom_in"]["keyboard"].pressed.emit()
	key_input(KEY_M)
	await process_frame
	check("swap_cannot_move_wheel_to_driving_action",
		menu.capture_action=="zoom_in" and controls.binding_text("zoom_in","keyboard")=="Mouse Wheel Up" and
		controls.binding_text("transmission","keyboard")=="M")
	if menu.capture_action != "":
		key_input(KEY_ESCAPE)
		await process_frame
	controls.restore_defaults()
	menu.binding_rows["pause"]["keyboard"].pressed.emit()
	key_input(KEY_F)
	await process_frame
	check("swap_cannot_move_reserved_escape_to_interact",
		menu.capture_action=="pause" and (controls.binding("pause","keyboard") as InputEventKey).physical_keycode==KEY_ESCAPE and
		controls.binding_text("interact","keyboard")=="F")
	if menu.capture_action != "":
		key_input(KEY_ESCAPE)
		await process_frame
	controls.restore_defaults()
	menu.binding_rows["brake"]["keyboard"].pressed.emit()
	key_input(KEY_K)
	await process_frame
	# Restore W on throttle, then reassign Brake to W; this swaps Brake's
	# old K binding to Throttle instead of creating duplicate actions.
	menu.binding_rows["throttle"]["keyboard"].pressed.emit()
	key_input(KEY_W)
	await process_frame
	menu.binding_rows["brake"]["keyboard"].pressed.emit()
	key_input(KEY_W)
	await process_frame
	check("key_conflicts_swap_bindings_without_duplicate",
		controls.binding_text("brake","keyboard")=="W" and
		controls.binding_text("throttle","keyboard")=="K")
	var saved := ConfigFile.new()
	check("all_binding_categories_persisted_to_controls_config",
		saved.load("user://controls.cfg")==OK and
		saved.has_section_key("bindings","brake") and
		saved.has_section_key("bindings","nitrous") and
		(saved.get_value("bindings","nitrous") as Array).size()>=2)
	menu.binding_rows["mute"]["controller"].pressed.emit()
	key_input(KEY_BACKSPACE)
	await process_frame
	check("backspace_can_clear_controller_without_erasing_keyboard",
		controls.binding("mute","controller")==null and
		controls.binding_text("mute","keyboard")=="V")
	menu.binding_rows["mute"]["keyboard"].pressed.emit()
	key_input(KEY_BACKSPACE)
	await process_frame
	check("backspace_clears_only_selected_binding",
		controls.binding("mute","keyboard")==null and
		controls.binding("mute","controller")==null)
	menu.binding_rows["map"]["keyboard"].pressed.emit()
	key_input(KEY_ESCAPE)
	await process_frame
	check("escape_cancels_input_capture_without_unpausing",
		menu.capture_action=="" and menu.menu_state=="settings" and
		menu.settings_tab=="controls" and paused)
	menu.reset_bindings_button.pressed.emit()
	await process_frame
	check("restore_defaults_recovers_both_device_columns",
		controls.binding_text("throttle","keyboard")=="W" and
		controls.binding_text("brake","keyboard")=="S" and
		controls.binding("nitrous","controller") is InputEventJoypadButton and
		(controls.binding("nitrous","controller") as InputEventJoypadButton).button_index ==
		JOY_BUTTON_B)
	key_input(KEY_ESCAPE)
	await process_frame
	check("escape_from_controls_returns_to_general",
		menu.settings_tab=="general" and menu.menu_state=="settings" and paused)
	key_input(KEY_ESCAPE)
	await process_frame
	check("escape_from_general_returns_to_pause",
		menu.menu_state=="paused" and paused)
	menu.open_settings()
	menu.graphics_tab_button.pressed.emit()
	check("graphics_tab_is_accessible",menu.settings_tab=="graphics" and menu.graphics_page.visible and not menu.controls_page.visible)
	var saved_graphics: Dictionary={}
	for key in menu.GRAPHICS_DEFAULTS:saved_graphics[key]=menu.settings_store.get_setting(key)
	menu._select_graphics_preset(5)
	check("ultra_enables_2x_aa_and_extra_particles",bool(menu.settings_store.get_setting("edge_aa")) and int(menu.settings_store.get_setting("particles"))==125)
	menu._select_graphics_preset(2)
	check("medium_balances_lamp_and_particle_cost",int(menu.settings_store.get_setting("particles"))==65 and int(menu.settings_store.get_setting("lighting"))==65)
	menu._select_graphics_preset(3)
	check("performance_preset_changes_only_runtime_options",Engine.max_fps==60 and Engine.physics_ticks_per_second==120 and not main.ground.scenery_shadows and main.ground.get_node("AmbientTraffic").user_density_factor==.75)
	menu._select_graphics_preset(4)
	check("high_refresh_preserves_full_quality_and_physics",Engine.max_fps==0 and Engine.physics_ticks_per_second==120 and main.ground.scenery_shadows and main.ground.get_node("AmbientTraffic").user_density_factor==1.0 and not bool(menu.settings_store.get_setting("vsync")) and int(menu.settings_store.get_setting("minimap_fps"))==30)
	for key in saved_graphics:menu.settings_store.set_setting(key,saved_graphics[key])
	menu._apply_graphics_settings()
	key_input(KEY_ESCAPE)
	await process_frame
	check("escape_from_graphics_returns_to_general_like_controller",menu.settings_tab=="general" and menu.menu_state=="settings" and paused)
	menu.back_to_pause()
	menu.resume_game()
	check("pause_menu_resumes_and_does_not_leave_capture",
		not paused and menu.capture_action=="")
	# Actual GUI search receives a printable remapped Map key rather than
	# closing the atlas. The fixed Escape action still closes it.
	var hud:Node=get_first_node_in_group("streetbound_world_map_hud")
	var map_key:=InputEventKey.new()
	map_key.keycode=KEY_T;map_key.physical_keycode=KEY_T
	check("map_defaults_have_live_shortcut_hint",controls.shortcut_hint("map",true)=="Tab / View" and controls.shortcut_hint("interact",true)=="F / R3")
	check("remap_map_to_printable_key_for_search",str(controls.rebind("map","keyboard",map_key).status)=="bound")
	await typed_input(KEY_T,116)
	check("remapped_map_opens_with_updated_hint",hud.large and hud.full.visible and "Map shortcut: T / View" in hud.atlas_control_hint.text and "Esc" in hud.atlas_close_button.text)
	hud.atlas_search.text=""
	hud.atlas_search.grab_focus()
	await process_frame
	await typed_input(KEY_T,116)
	check("atlas_search_receives_remapped_map_key",hud.large and hud.atlas_search.text=="t")
	await typed_input(KEY_ESCAPE,0)
	check("escape_closes_atlas_even_in_search",not hud.large and not hud.full.visible and not root.gui_get_focus_owner()==hud.atlas_search and not paused)
	# A real unpaused menu scope is enough to protect online modal input
	# without creating a network session or granting gameplay privileges.
	var upgrades:Node=main.quick_upgrades
	upgrades.overlay.show()
	await process_frame
	await typed_input(KEY_T,116)
	check("unpaused_modal_owns_input_before_map",not hud.large and upgrades.overlay.visible)
	upgrades.overlay.hide()
	# Verify the shared cached hints refresh when keys change and expose no
	# imaginary shortcuts when both device bindings are cleared.
	var new_key:=InputEventKey.new()
	new_key.keycode=KEY_J;new_key.physical_keycode=KEY_J
	check("rebind_upgrades_hint",str(controls.rebind("upgrades","keyboard",new_key).status)=="bound")
	upgrades._update_launch_shortcut()
	check("upgrades_button_displays_live_binding","J" in upgrades.launch_button.tooltip_text and "[U]" not in upgrades.launch_button.text)
	check("clear_keyboard_and_pad_map_for_no_fake_hint",controls.clear_binding("map","keyboard") and controls.clear_binding("map","controller") and controls.shortcut_hint("map",true).is_empty() and controls.shortcut_suffix("map").is_empty())
	main.queue_free()
	controls.restore_defaults()
	paused = false
	print("REMAP SETTINGS CONTROLS: ",
		"PASS" if failures.is_empty() else "FAIL "+str(failures))
	quit(0 if failures.is_empty() else 1)
