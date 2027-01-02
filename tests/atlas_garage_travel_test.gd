extends SceneTree
## Actual Viewport GUI input, not direct popup callback invocation.
## Select published Testing/Haven in disposable Test Drive profile only.
const Publication=preload("res://scripts/world/world_publication.gd")
const Rules=preload("res://scripts/world/authored_marker_rules.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
var failures:=0
var prior_pointer:=Vector2.ZERO
func _initialize()->void:call_deferred("_run")
func check(label:String,ok:bool,detail:Variant="")->bool:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,str(detail)])
	if not ok:failures+=1
	return ok
func finish()->void:
	print("ATLAS GARAGE TRAVEL: ","PASS" if failures==0 else "FAIL")
	quit(0 if failures==0 else 1)
func frames(count:int=3)->void:
	for i in count:await process_frame
func motion(at:Vector2,drag:bool=false)->void:
	var event:=InputEventMouseMotion.new()
	event.position=at;event.global_position=at
	event.relative=at-prior_pointer
	event.button_mask=MOUSE_BUTTON_MASK_LEFT if drag else 0
	root.push_input(event,true)
	prior_pointer=at
	await frames(2)
func button(at:Vector2,pressed:bool,index:int=MOUSE_BUTTON_LEFT)->void:
	var event:=InputEventMouseButton.new()
	event.button_index=index;event.pressed=pressed
	event.position=at;event.global_position=at
	event.button_mask=MOUSE_BUTTON_MASK_LEFT if pressed and index==MOUSE_BUTTON_LEFT else 0
	root.push_input(event,true)
	await frames(2)
func click(at:Vector2)->void:
	await motion(at)
	await button(at,true)
	await button(at,false)
func action(name:String)->void:
	var event:=InputEventAction.new()
	event.action=name;event.pressed=true
	root.push_input(event,true)
	await frames()
	event.pressed=false
	root.push_input(event,true)
	await frames()
func center(control:Control)->Vector2:
	return control.get_global_transform_with_canvas()*(control.size*.5)
func icon_point(hud:Node,marker:Dictionary)->Vector2:
	var map:Control=hud.full_view
	var point:=Vector2(float(marker.x),float(marker.y))
	var local:Vector2=(point-map.center_m)*map.pixels_per_m+map.custom_minimum_size*.5
	return map.get_global_transform_with_canvas()*local
func hover(hud:Node,marker:Dictionary)->void:
	var map:Control=hud.full_view
	var point:=Vector2(float(marker.x),float(marker.y))
	map.focus_on(point,map.fit_scale*5.0)
	await frames()
	await motion(icon_point(hud,marker))
	await frames(8)
func travel_available_ui(hud:Node)->bool:
	return is_instance_valid(hud.garage_travel_button) and hud.garage_popup.visible and hud.garage_travel_button.visible and not hud.garage_travel_button.disabled
func choose_garages(hud:Node)->void:
	for i in hud.atlas_category.item_count:
		if hud.atlas_category.get_item_text(i)=="Garages":
			hud.atlas_category.select(i)
			hud._filter_atlas()
			break
	await frames()
func reopen(hud:Node)->void:
	if not hud.large:await action("map")
	await frames(5)
	await choose_garages(hud)
func row_button(hud:Node,marker:Dictionary)->Button:
	for child in hud.atlas_destinations.get_children():
		if child is Button and str(marker.name) in child.text:return child
	return null
func _run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").replace("\\","/").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().replace("\\","/").simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	var testing:bool="testing" in OS.get_cmdline_user_args()
	var candidate:Dictionary=Publication.resolve_manifest(JSON.parse_string(FileAccess.get_file_as_string("res://worlds/haven-reach.json")))
	# This test requires two freely selectable garages by design. Use the
	# immutable original Testing Map, not a player's newly priced garages.
	var chosen:Dictionary=Publication.default_world() if testing else candidate
	set_meta("streetbound_test_drive_archive",chosen.archive)
	set_meta("streetbound_test_drive_map",chosen.id)
	var main:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await frames(35)
	var hud:Node=get_first_node_in_group("streetbound_world_map_hud")
	var markers:Node=main.authored_map_markers
	# The redundant driving HUD shortcut is gone entirely, not just hidden.
	check("no_top_left_owned_garage_travel_control",markers.find_child("OwnedGarageTravel",true,false)==null)
	var car:VehicleController2D=main.vehicle
	var wallet=main.vehicle_ownership
	wallet.developer_mode=false
	wallet.owned_garages.clear()
	car.set_physics_process(false)
	Grid.teleport(car,Grid.pose(Vector2(300,300) if testing else Vector2(1800,1500),Vector2.RIGHT))
	var free:Array=[]
	for marker in markers.markers:
		if marker.type=="garage" and markers.travel_entitled(marker,false):free.append(marker)
	if not check("canonical_owned_garages_present",free.size()==(2 if testing else 1),free.size()):finish();return
	var owned:Dictionary=free[0]
	var paid:Dictionary=markers.travel_marker("marker-performance-garage") if not testing else {}
	if not check("actual_atlas_present",is_instance_valid(hud) and is_instance_valid(hud.full_view)):finish();return
	await action("map")
	await frames(5)
	check("actual_map_action_opens_unpaused_atlas",hud.large and hud.full.visible and not paused)
	# Use actual map coordinates, not a hand-invoked popup handler.
	await hover(hud,owned)
	if not check("hover_owned_icon_opens_canonical_card",hud.garage_popup.visible and hud.garage_popup_identity==owned.id and travel_available_ui(hud),hud.garage_popup_identity):finish();return
	var map_zoom:float=hud.full_view.pixels_per_m
	var map_center:Vector2=hud.full_view.center_m
	var origin:Vector2=icon_point(hud,owned)
	await click(origin)
	check("actual_owned_icon_click_pins_card_without_zoom_or_move",hud.garage_popup.visible and hud.garage_popup_identity==owned.id and is_equal_approx(hud.full_view.pixels_per_m,map_zoom) and hud.full_view.center_m==map_center)
	await button(origin,true,MOUSE_BUTTON_RIGHT)
	await button(origin,false,MOUSE_BUTTON_RIGHT)
	check("actual_right_click_clears_pinned_card",not hud.garage_popup.visible and hud.large)
	await hover(hud,owned)
	origin=icon_point(hud,owned)
	var target:=center(hud.garage_travel_button)
	# Cross the icon-to-popup gap across several actual motion events.
	for step in range(1,9):await motion(origin.lerp(target,float(step)/8.0))
	check("actual_pointer_reaches_popup_button_without_card_disappearing",travel_available_ui(hud) and hud.garage_popup_identity==owned.id)
	check("hover_motion_does_not_zoom_pan_or_travel",is_equal_approx(hud.full_view.pixels_per_m,map_zoom) and hud.full_view.center_m==map_center)
	var initial_pose:Transform2D=car.global_transform
	# Conditions can become invalid while the atlas is open; the backend
	# must not trust old hover state on release.
	car.linear_velocity=Vector2(4,0)
	# Status polling runs every 160ms; headless frame counts are not elapsed time.
	await create_timer(.25).timeout
	check("moving_car_blocks_atlas_fast_travel",not travel_available_ui(hud))
	if hud.garage_popup.visible:await click(center(hud.garage_travel_button))
	check("rejected_moving_click_keeps_atlas_open_and_car_in_place",hud.large and car.global_transform==initial_pose)
	car.linear_velocity=Vector2.ZERO
	await hover(hud,owned)
	var police:Node=main.police_pursuit
	police.set_physics_process(false)
	police.wanted_level=1
	await create_timer(.25).timeout
	check("wanted_car_blocks_atlas_action",not travel_available_ui(hud) and car.global_transform==initial_pose and hud.large)
	police.wanted_level=0
	var race:Node=main.extra_races[0]
	race.set_physics_process(false)
	var old_state:Variant=race.state
	race.state="running"
	await hover(hud,owned)
	check("active_race_blocks_atlas_action",not travel_available_ui(hud) and car.global_transform==initial_pose and hud.large)
	race.state=old_state
	# Fixture flag represents an active contract; stop its route simulation
	# while using that minimal test payload, then restore the real director.
	main.driving_contracts.set_process(false)
	main.driving_contracts.set_physics_process(false)
	main.driving_contracts.active={"test":true}
	await hover(hud,owned)
	check("active_contract_blocks_atlas_action",not travel_available_ui(hud) and car.global_transform==initial_pose and hud.large)
	main.driving_contracts.active={}
	main.driving_contracts.set_process(true)
	main.driving_contracts.set_physics_process(true)
	if not testing:
		await hover(hud,paid)
		check("unowned_hover_never_grants_atlas_travel",not travel_available_ui(hud) and hud.large and car.global_transform==initial_pose)
		# Clicking a locked marker may set GPS/focus; it must not teleport.
		await click(icon_point(hud,paid))
		check("unowned_icon_click_no_move",car.global_transform==initial_pose and hud.large)
	await hover(hud,owned)
	if not check("owned_hover_reenabled_after_blocks_clear",travel_available_ui(hud)):finish();return
	var cash:Variant=wallet.balance
	var spawn:Transform2D=car.spawn_transform
	var damage:float=car.damage_drive_fraction
	await click(center(hud.garage_travel_button))
	await frames(12)
	check("actual_mouse_button_safe_owned_arrival_closes_atlas",Rules.contains_interaction(owned,car.global_position/20.0) and not hud.large and not hud.full.visible and car.linear_velocity.length()<.1)
	check("travel_preserves_wallet_spawn_damage",wallet.balance==cash and car.spawn_transform==spawn and car.damage_drive_fraction==damage)
	# Old R picker remains accessible using actual action, not the old
	# callback. Cooldown bypass is fixture-only to avoid wall-clock waiting.
	markers._travel_last_at=-10000
	await action("reset")
	check("actual_old_R_picker_still_lists_owned",markers.panel.visible and markers.destinations.get_child_count()==free.size(),markers.destinations.get_child_count())
	markers._close_travel()
	# Controller/keyboard fallback: select a real row and then activate
	# the focused travel button with the actual ui_accept action.
	var second:Dictionary=free[1] if testing else paid
	if not testing:
		wallet.player_xp=preload("res://scripts/vehicle/race_progression.gd").player_threshold(8)
		wallet.balance=50000
		check("purchase_unlocks_paid_atlas_garage",wallet.purchase_garage(markers.world_id,paid)=="purchased")
	markers._travel_last_at=-10000
	await reopen(hud)
	var row:=row_button(hud,second)
	if not check("real_sidebar_row_found",is_instance_valid(row),second.name):finish();return
	row.grab_focus()
	await action("ui_accept")
	await frames(8)
	if not check("sidebar_focus_pins_owned_card_by_stable_id",hud.garage_popup.visible and hud.garage_popup_identity==second.id and travel_available_ui(hud),hud.garage_popup_identity):finish();return
	check("travel_button_receives_real_focus",hud.garage_travel_button.has_focus())
	await action("ui_accept")
	await frames(12)
	check("focused_travel_button_safe_arrival_closes_atlas",Rules.contains_interaction(second,car.global_position/20.0) and not hud.large and not hud.full.visible)
	# Actual atlas input still pans and zooms; use a non-icon patch.
	await reopen(hud)
	hud.full_view.fit_region()
	await frames()
	var map:Control=hud.full_view
	var pos:Vector2=map.get_global_transform_with_canvas()*Vector2(130,120)
	var prior_center:Vector2=map.center_m
	await motion(pos)
	await button(pos,true)
	await motion(pos+Vector2(30,20),true)
	await button(pos+Vector2(30,20),false)
	check("actual_atlas_drag_still_pans",not map.dragging and map.center_m.distance_to(prior_center)>1.0)
	var prior_zoom:float=map.pixels_per_m
	await button(pos,true,MOUSE_BUTTON_WHEEL_UP)
	check("actual_atlas_wheel_still_zooms",map.pixels_per_m>prior_zoom)
	finish()
