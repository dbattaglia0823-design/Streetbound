extends Node2D
const ObjectiveLayer=preload("res://scripts/world/objective_road_layer.gd")
const RoadJump=preload("res://scripts/world/road_jump.gd")
const MixedRoute=preload("res://scripts/world/mixed_grade_race.gd")
## Ordered checkpoint time trials authored in the map editor. Detours never
## cancel a run; only reaching every gate in order can complete it.
const PPM=20.0
const Definition=preload("res://scripts/world/authored_race_definition.gd")
const StartArea=preload("res://scripts/world/race_start_area.gd")
const Navigation=preload("res://scripts/world/race_navigation.gd")
const Guidance=preload("res://scripts/world/race_guidance.gd")
const Status=preload("res://scripts/ui/race_status_strip.gd")
const ResultsHUD=preload("res://scripts/ui/race_results_hud.gd")
const Planner=preload("res://scripts/world/road_route_planner.gd")
const Grid=preload("res://scripts/world/race_start_grid.gd")
const VehicleScene=preload("res://scenes/vehicle.tscn")
const RivalDriver=preload("res://scripts/world/race_ai_driver.gd")
const Difficulty=preload("res://scripts/world/race_difficulty.gd")
const Parts=preload("res://scripts/vehicle/upgrade_parts.gd")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const OwnershipModel=preload("res://scripts/vehicle/vehicle_ownership.gd")
const EventRules=preload("res://scripts/world/authored_event_rules.gd")
const Competition=preload("res://scripts/world/competition.gd")
const DynamicBonus=preload("res://scripts/world/dynamic_event_bonus.gd")
var drift:=Competition.new()
var next_cut:=0.0
var elimination_line:=""
var cut_place:=1
var definition: Dictionary={}
var world: Node2D
var player: VehicleController2D
var economy: OwnershipModel
var world_id: String=""
var _run_id:=""
var _result_receipt:Dictionary={}
var _result_metadata:Dictionary={}
var _result_outcome:="DNF"
var _result_place:=0
var dynamic_claim_id: String=""
var _dynamic_pursuit_started:=false
var _dynamic_clean_escape:=false
var _displayed_dynamic_id: String=""
var _dynamic_feedback: String=""
var _dynamic_feedback_seconds: float=0.0
var police: Node2D
var awaiting_escape:=false
var escape_remaining:=0.0
var staged_car_id:=""
var network: RefCounted
var state:="idle"
var available:=false
var race_title:="Editor race"
var race_type:="Sprint · Time Trial"
var start_m:=Vector2.ZERO
var interaction_m:=Vector2.ZERO
var interaction_layer:=0
var finish_m:=Vector2.ZERO
var heading:=Vector2.UP
const GateShape=preload("res://scripts/world/race_gate_shape.gd")
var start_radius_m:=8.0
var navigation: RefCounted
var world_guidance: Node2D
var status_strip: Control
var checkpoints:=PackedVector2Array()
var next_checkpoint:=1
var lap:=1
var elapsed:=0.0
var countdown:=0.0
var status_timer:=0.0
var result:=""
var _previous_m:=Vector2.ZERO
var _gate_armed:=true
var _previous_gate_layer_ok:=false
var _draw_clock:=0.0
var _grid_start_m:=Vector2.ZERO
var rivals: Array[VehicleController2D]=[]
var rival_drivers: Array[Node]=[]
var rival_progress: Array[Dictionary]=[]
var selected_difficulty: String=Difficulty.DEFAULT
var run_difficulty: String=Difficulty.DEFAULT
var _run_settings: Dictionary={}
var _rival_build_rng:=RandomNumberGenerator.new()
var rival_surface: String="Paved"

func _ready() -> void:
	if not is_instance_valid(world) or not is_instance_valid(player):return
	if not Definition.valid(definition,float(world.data.size[0]),float(world.data.size[1])):return
	name=str(definition.id);race_title=str(definition.name)
	world_id=str(world.data.get("editor_world_id",preload("res://scripts/world/world_publication.gd").current().id))
	start_radius_m=float(definition.get("start_radius",8))
	var kind: String=str(definition.get("race_kind","circuit" if definition.mode=="circuit" else ("time_trial" if definition.get("enemy_starts",[]).is_empty() else "point_to_point")))
	var type_label: String=str({"circuit":"Circuit","point_to_point":"Point to Point","time_trial":"Time Trial"}.get(kind,"Street Race"))
	if int(definition.get("race_heat",0))>0:type_label="Underground "+type_label
	if definition.has("competition"):type_label=str(definition.competition).capitalize()
	race_type=type_label+(" · SOLO" if definition.get("enemy_starts",[]).is_empty() else " · %d AI Rivals"%definition.enemy_starts.size())
	for p in definition.points:checkpoints.append(Vector2(p.x,p.y))
	start_m=checkpoints[0];finish_m=start_m if definition.mode=="circuit" else checkpoints[-1]
	interaction_m=Definition.signup_position(definition);interaction_layer=Definition.signup_layer(definition)
	heading=(checkpoints[1]-start_m).normalized()
	_grid_start_m=Grid.point(Grid.player_slot(definition))
	navigation=Navigation.new();navigation.setup(checkpoints,definition.mode=="circuit")
	world_guidance=Guidance.new();add_child(world_guidance)
	var layer:=CanvasLayer.new();layer.layer=7;add_child(layer)
	status_strip=Status.new();layer.add_child(status_strip)
	status_strip.call("configure_event",self,{
		"title":race_title,"type":race_type,"format":"Time Trial" if definition.get("enemy_starts",[]).is_empty() else "Grid Race",
		"distance_m":float(navigation.get("length_m"))*float(definition.get("laps",1)),
		"route":navigation.get("points_m"),"closed":definition.mode=="circuit",
		"lap":definition.mode=="circuit",
		"entry":"FREE" if int(definition.get("entry_fee",0))==0 else OwnershipModel.dollars(int(definition.entry_fee)),"rewards":_reward_summary(),
		"description":"Finish every checkpoint in order. Win against the AI to claim rewards." if not definition.get("enemy_starts",[]).is_empty() else "Complete the mapped checkpoints to claim time trial rewards."
	})
	player.vehicle_reset.connect(_on_vehicle_reset)
	available=true;_set_activity_draw_grade();add_to_group("streetbound_race");_refresh();queue_redraw()
func _exit_tree() -> void:
	_end_dynamic(false)
	if is_instance_valid(player):
		player.unlock_race_grid(self)
		if state in ["countdown","running"]:player.remove_from_group("race_participant")
	_clear_rivals()
func _lock_reason() -> String:
	if int(definition.get("race_heat",0))>0 and not is_instance_valid(police):return "SINGLE-PLAYER UNDERGROUND CAREER ONLY"
	if int(definition.get("entry_fee",0))>0 and (not is_instance_valid(economy) or economy.balance<int(definition.entry_fee)):return "ENTRY FEE "+OwnershipModel.dollars(int(definition.entry_fee))
	return EventRules.lock_reason(definition,economy,world_id)

func _gate_crossed(index:int,previous:Vector2,at:Vector2,radius:float)->bool:
	var point:Dictionary=definition.points[index]
	if point.has("shape"):return GateShape.crosses(point,previous,at,GateShape.forward_for(definition.points,index,definition.mode=="circuit"))
	return Geometry2D.get_closest_point_to_segment(checkpoints[index],previous,at).distance_to(checkpoints[index])<=radius

func _gate_layer(index: int) -> int:
	return ObjectiveLayer.point_layer(definition.points[index])

func _grade_route_supported() -> bool:
	for point in definition.points:
		if not ObjectiveLayer.supported(world,Vector2(point.x,point.y),ObjectiveLayer.point_layer(point)):
			return false
	var layer := _gate_layer(0)
	if layer!=0:
		for slot in [Grid.player_slot(definition)]+definition.get("enemy_starts",[]):
			if not ObjectiveLayer.supported(world,Grid.point(slot),layer):return false
	return true

func _stage_grade(car: VehicleController2D, slot: Dictionary) -> void:
	var layer := _gate_layer(0)
	var grade: Dictionary=ObjectiveLayer.contact(world,Grid.point(slot),layer)
	Grid.teleport(car,slot)
	if layer!=0 and not grade.is_empty():
		car.reconcile_road_contact(int(grade.road),float(grade.height_m))
	elif layer==0:
		car.reconcile_road_contact(-1,0.0)

func _signup_has_priority()->bool:
	if not definition.has("signup") or not is_inside_tree():return true
	var distance:=player.global_position.distance_squared_to(interaction_m*PPM)
	for other in get_tree().get_nodes_in_group("streetbound_race"):
		if other==self or not other.get("definition") is Dictionary or not other.definition.has("signup") or str(other.get("state"))!="idle" or not bool(other.get("available")):continue
		if int(other.get("interaction_layer"))!=interaction_layer or not GateShape.contains(Definition.signup_point(other.definition),player.global_position/PPM,Definition.signup_radius(other.definition)):continue
		var rival_distance:=player.global_position.distance_squared_to(Vector2(other.interaction_m)*PPM)
		if rival_distance<distance or (is_equal_approx(rival_distance,distance) and str(other.definition.id)<str(definition.id)):return false
	return true
func can_stage() -> bool:
	return available and state=="idle" and _lock_reason().is_empty() and not StartArea.busy(self) and is_instance_valid(player) and not player.race_grid_locked() and not player.garage_ghost and ObjectiveLayer.matches(player,interaction_layer) and GateShape.contains(Definition.signup_point(definition),player.global_position/PPM,Definition.signup_radius(definition)) and StartArea.can_stage_at_speed(player.linear_velocity.length()) and _signup_has_priority()
func _dynamic_director() -> Node:
	return get_tree().get_first_node_in_group("dynamic_events") if is_inside_tree() else null

func dynamic_race_offer() -> Dictionary:
	if not DynamicBonus.valid_world(world_id) or not is_instance_valid(police) or not police.has_signal("clean_escape") or state!="idle":return {}
	var director:=_dynamic_director()
	if not is_instance_valid(director):return {}
	return director.call("active_for","race",str(definition.get("id","")))

func dynamic_race_notice() -> String:
	var row:=dynamic_race_offer()
	if row.is_empty():return ""
	var seconds:=ceili(float(row.get("remaining_ms",0))/1000.0)
	return "LIVE EVENT  /  %d:%02d LEFT\n+50%% CASH / DRIVER XP / CAR XP / REP • BETTER PART ODDS • HEAT %d/5"%[seconds/60,seconds%60,DynamicBonus.heat(int(definition.get("race_heat",0)))]

func set_dynamic_race_displayed(identity:String) -> void:
	_displayed_dynamic_id=identity

func dynamic_start_feedback() -> String:
	return _dynamic_feedback if _dynamic_feedback_seconds>0.0 else ""

func set_selected_difficulty(value:String) -> bool:
	if state!="idle" or not Difficulty.valid(value):return false
	selected_difficulty=value
	return true

func difficulty_description(length_m:float=-1.0) -> String:
	return Difficulty.challenge_text(definition,selected_difficulty,length_m if length_m>=0.0 else float(navigation.get("length_m")))

func open_start_selection() -> void:
	_refresh()
	if is_instance_valid(status_strip):status_strip.restore()

func start_displayed_race() -> bool:
	return start_race(_displayed_dynamic_id)

func _dynamic_rejected() -> bool:
	_dynamic_feedback="LIVE EVENT UNAVAILABLE / REFRESH AND CHOOSE AGAIN"
	_dynamic_feedback_seconds=4.0
	_refresh()
	return false

func _effective_heat() -> int:
	var base:=int(definition.get("race_heat",0))
	return DynamicBonus.heat(base) if not dynamic_claim_id.is_empty() else base

func _on_dynamic_clean_escape(heat:int) -> void:
	if not dynamic_claim_id.is_empty() and _dynamic_pursuit_started and heat>0:_dynamic_clean_escape=true

func _end_dynamic(success:bool) -> void:
	if dynamic_claim_id.is_empty():return
	if is_instance_valid(police) and police.is_connected("clean_escape",_on_dynamic_clean_escape):police.disconnect("clean_escape",_on_dynamic_clean_escape)
	_dynamic_pursuit_started=false
	_dynamic_clean_escape=false
	var director:=_dynamic_director()
	if is_instance_valid(director):director.call("complete" if success else "cancel",dynamic_claim_id)
	dynamic_claim_id=""

func start_race(dynamic_token:String="") -> bool:
	if not can_stage() or get_tree().paused:return false
	if not dynamic_token.is_empty():
		var row:=dynamic_race_offer()
		if row.is_empty() or str(row.get("id",""))!=dynamic_token:return _dynamic_rejected()
	if not _grade_route_supported() or not _prepare_guidance():
		result="UNSUPPORTED OBJECTIVE LAYER OR NO CONNECTED ROUTE"
		_refresh()
		return false
	run_difficulty=selected_difficulty
	_run_settings=Difficulty.challenge_settings(definition,run_difficulty,float(navigation.get("length_m")))
	if not _spawn_rivals():return false
	if not dynamic_token.is_empty():
		var director:=_dynamic_director()
		if not is_instance_valid(director) or not bool(director.call("claim",dynamic_token,"race",str(definition.get("id","")))):
			_clear_rivals();return _dynamic_rejected()
		dynamic_claim_id=dynamic_token
		_dynamic_pursuit_started=false;_dynamic_clean_escape=false
		if not police.is_connected("clean_escape",_on_dynamic_clean_escape):police.connect("clean_escape",_on_dynamic_clean_escape)
	if int(definition.get("entry_fee",0))>0 and not economy.pay_race_entry(definition):
		_end_dynamic(false)
		_clear_rivals();return false
	_dynamic_feedback_seconds=0.0
	_displayed_dynamic_id=""
	awaiting_escape=false;escape_remaining=0.0
	staged_car_id=str(economy.active_id) if is_instance_valid(economy) else ""
	_stage_grade(player,Grid.player_slot(definition))
	if not player.lock_race_grid(self):
		_end_dynamic(false);_clear_rivals();return false
	_grid_start_m=player.global_position/PPM
	_run_id="authored-%s-%s-%d"%[str(definition.id),str(economy.active_id) if is_instance_valid(economy) else "guest",Time.get_ticks_usec()]
	_result_receipt={};_result_metadata={};_result_outcome="DNF";_result_place=0
	drift=Competition.new()
	next_cut=float(definition.get("cut_seconds",30))
	elimination_line=""
	cut_place=1
	state="countdown";countdown=3;elapsed=0;next_checkpoint=1;lap=1;result="";_gate_armed=true
	_previous_m=player.global_position/PPM;player.add_to_group("race_participant");_refresh();return true

func personal_best_seconds()->float:
	if not is_instance_valid(economy) or not economy.workshop.has("records"):return 0.0
	var key:=EventRules.event_key(world_id,str(definition.get("id","")))
	return maxf(0.0,float(economy.workshop.records.get(key,0))*.001)

func _effective_opponent_pool()->Array:
	var explicit:Array=definition.get("opponent_pool",[])
	if not explicit.is_empty():return explicit.duplicate()
	if definition.get("enemy_starts",[]).is_empty() or not is_instance_valid(player):return []
	var entry:=Catalog.find_by_id(str(player.config.audio_sample_id))
	return Difficulty.fallback_opponents(entry,player.config,definition.enemy_starts.size())

func _spawn_rivals() -> bool:
	_clear_rivals()
	if definition.get("enemy_starts",[]).is_empty():return true
	# Shuffle once per race; cycle only when more rivals than catalog choices.
	var pool: Array=_effective_opponent_pool()
	pool.shuffle()
	# Fresh local RNG for every starting grid; no networked or persisted inventory.
	_rival_build_rng.randomize()
	var same_layer:bool=definition.points.all(func(p:Dictionary)->bool:return ObjectiveLayer.point_layer(p)==_gate_layer(0))
	rival_surface=Difficulty.surface_profile(world,navigation.points_m,same_layer and _gate_layer(0)==0,str(definition.get("competition","standard")),_gate_layer(0) if same_layer else 0)
	if not same_layer and not _course_mixed_surface.is_empty():rival_surface=_course_mixed_surface
	for i in definition.enemy_starts.size():
		var enemy: VehicleController2D=VehicleScene.instantiate() as VehicleController2D
		if enemy==null:
			_clear_rivals()
			return false
		enemy.name="MapRaceAI%d"%(i+1)
		enemy.external_input=true
		enemy.surface_provider=world
		enemy.config=player.config.duplicate(true)
		enemy.collision_layer=1
		enemy.collision_mask=3
		enemy.z_index=8
		enemy.add_to_group("race_opponent")
		enemy.add_to_group("race_participant")
		add_child(enemy)
		var catalog_vehicle: Dictionary=Catalog.find_by_id(str(pool[i%pool.size()])) if not pool.is_empty() else {}
		if not catalog_vehicle.is_empty():
			# Match the chosen catalog model's actual physics, visual, and collision size.
			if not Catalog.select(enemy,catalog_vehicle):
				_clear_rivals()
				enemy.queue_free()
				return false
		else:
			# Emergency fallback if no compatible catalog model can be loaded,
			# still starts from stock rather than copying owned upgrades.
			catalog_vehicle=Catalog.find_by_id(str(player.config.audio_sample_id))
			if not catalog_vehicle.is_empty():enemy.config=Catalog.make_configuration(catalog_vehicle)
			else:enemy.config=(load("res://resources/sport_coupe.tres") as VehicleConfig).duplicate(true)
			var player_wheels:=player.get_node_or_null("Art/Wheels")
			var enemy_wheels:=enemy.get_node_or_null("Art/Wheels")
			if player_wheels!=null and enemy_wheels!=null:
				var appearance: Resource=player_wheels.get("appearance") as Resource
				if appearance!=null:enemy_wheels.call("apply_appearance",appearance.duplicate(true))
			var source_shape:=player.get_node_or_null("CollisionShape2D") as CollisionShape2D
			var target_shape:=enemy.get_node_or_null("CollisionShape2D") as CollisionShape2D
			if source_shape!=null and target_shape!=null and source_shape.shape!=null:
				target_shape.shape=source_shape.shape.duplicate(true)
			var sprite:=enemy.get_node_or_null("Art/Sprite") as Sprite2D
			if sprite!=null:sprite.modulate=Color.from_hsv(fmod(0.6+float(i)*.17,1.0),.34,1.0)
		var build:=Difficulty.roll_parts(catalog_vehicle,run_difficulty,rival_surface,definition,_rival_build_rng)
		Parts.apply_to_config(enemy.config,build)
		enemy.reset_vehicle(true)
		enemy.set_meta("race_upgrade_build",build)
		enemy.set_meta("race_difficulty",run_difficulty)
		_stage_grade(enemy,definition.enemy_starts[i])
		if not enemy.lock_race_grid(self):
			enemy.queue_free();_clear_rivals();return false
		var driver:=Node.new()
		driver.name="MapRaceAIDriver%d"%(i+1)
		driver.set_script(RivalDriver)
		add_child(driver)
		driver.call("setup_navigation",enemy,navigation)
		_set_rival_gate(driver,1)
		driver.call("enable_race_traffic",world,world.get_node_or_null("AmbientTraffic"),true)
		# Only native upgrades alter physical capability. Driver skill remains
		# legal pedal and steering requests, never catch-up power or teleport.
		driver.call("configure_driver",str(Difficulty.DRIVER[run_difficulty]),i)
		driver.set("use_race_nitrous",true)
		rivals.append(enemy)
		rival_drivers.append(driver)
		rival_progress.append({"next":1,"lap":1,"armed":true,
			"previous":enemy.global_position/Grid.PPM,"finished":-1.0,"previous_layer_ok":ObjectiveLayer.matches(enemy,_gate_layer(1))})
	return true

func _set_rival_gate(driver:Node,index:int)->void:
	var station:float=_course_gate_stations[index] if index<_course_gate_stations.size() else -1.0
	var point:Dictionary=definition.points[index]
	driver.call("set_checkpoint_hint",checkpoints[index],float(definition.get("checkpoint_radius",16.0)),station,point,GateShape.forward_for(definition.points,index,definition.mode=="circuit"),_course_has_jump_bridge)

func _clear_rivals() -> void:
	for driver in rival_drivers:
		if is_instance_valid(driver):
			driver.call("stop")
			driver.queue_free()
	for rival in rivals:
		if is_instance_valid(rival):
			rival.unlock_race_grid(self)
			rival.collision_layer=0;rival.collision_mask=0
			rival.hide()
			rival.queue_free()
	rivals.clear();rival_drivers.clear();rival_progress.clear()

func _update_rivals() -> void:
	for i in rivals.size():
		var car: VehicleController2D=rivals[i]
		if not is_instance_valid(car):continue
		var progress: Dictionary=rival_progress[i]
		if progress.get("out",false) or float(progress.finished)>=0:continue
		var at:=car.global_position/Grid.PPM
		var previous: Vector2=progress.previous
		var step:=at.distance_to(previous)
		var radius:=float(definition.get("checkpoint_radius",16.0))
		var plausible:=step<=maxf(5.0,car.linear_velocity.length()*.11+4.0)
		var index:=int(progress.next)
		var same_layer:=ObjectiveLayer.matches(car,_gate_layer(index))
		var custom_layer_ok:bool=not definition.points[index].has("shape") or (same_layer and bool(progress.get("previous_layer_ok",false)))
		if not same_layer:progress.armed=false
		elif not GateShape.contains(definition.points[index],at,radius):progress.armed=true
		if bool(progress.armed) and plausible and custom_layer_ok and _gate_crossed(index,previous,at,radius):
			if index==0 or (definition.mode=="sprint" and index==checkpoints.size()-1):
				if definition.mode=="circuit" and int(progress.lap)<int(definition.get("laps",1)):
					progress.lap=int(progress.lap)+1;progress.next=1
				else:
					progress.finished=elapsed
					if i<rival_drivers.size() and is_instance_valid(rival_drivers[i]):rival_drivers[i].call("stop")
			else:progress.next=(index+1)%checkpoints.size()
			progress.armed=false
			if i<rival_drivers.size() and is_instance_valid(rival_drivers[i]) and float(progress.finished)<0.0:
				_set_rival_gate(rival_drivers[i],int(progress.next))
		progress.previous=at
		progress.previous_layer_ok=ObjectiveLayer.matches(car,_gate_layer(int(progress.next)))

func _on_vehicle_reset() -> void:
	if state in ["countdown","running"]:quit_race()

func manages_race_heat() -> bool:
	return true

func _reward_summary() -> String:
	var parts: Array[String]=[]
	if int(definition.get("race_heat",0))>0:parts.append("WANTED %d / ESCAPE TO COLLECT"%int(definition.race_heat))
	parts.append("+%d STREET REP"%maxi(5,int(definition.get("underground_rep_reward",0))))
	parts.append(preload("res://scripts/vehicle/activity_loot.gd").preview(definition,"",true))
	if int(definition.get("reward_cash",0))>0:
		parts.append(OwnershipModel.dollars(int(definition.reward_cash)))
	if int(definition.get("reward_player_xp",0))>0:
		parts.append("%d DRIVER XP"%int(definition.reward_player_xp))
	if int(definition.get("reward_car_xp",0))>0:
		parts.append("%d CAR XP"%int(definition.reward_car_xp))
	if int(definition.get("first_win_reward_cash",0))>0 or int(definition.get("first_win_reward_player_xp",0))>0 or int(definition.get("first_win_reward_car_xp",0))>0:
		parts.append("FIRST WIN BONUS")
	return " / ".join(parts) if not parts.is_empty() else "PRACTICE"

func _award_finish() -> String:
	if not is_instance_valid(economy):return "REWARDS UNAVAILABLE"
	var hud:=ResultsHUD.find_for(self)
	var before:=ResultsHUD.snapshot(economy,staged_car_id if not staged_car_id.is_empty() else economy.active_id)
	if is_instance_valid(hud):hud.begin_receipt()
	var awarded: Dictionary=economy.record_authored_race(_run_id,elapsed,_run_settings if not _run_settings.is_empty() else definition,
		EventRules.event_key(world_id,str(definition.id)),_effective_heat()==0 or (is_instance_valid(police) and int(police.get("wanted_level"))==0 and float(police.get("bust_timer"))<=0.0 and (dynamic_claim_id.is_empty() or _dynamic_clean_escape)),floori(drift.total),cut_place,not dynamic_claim_id.is_empty())
	if is_instance_valid(hud):_result_metadata=hud.end_receipt()
	_result_receipt=ResultsHUD.actual_receipt(awarded,before,economy,staged_car_id if not staged_car_id.is_empty() else economy.active_id)
	if str(awarded.get("result",""))!="completed":
		return "REWARDS NOT SAVED: "+str(awarded.get("result","unknown"))
	var was_dynamic:=not dynamic_claim_id.is_empty()
	_end_dynamic(true)
	var prefix: String="FIRST WIN  " if bool(awarded.get("first_win",false)) else "REWARDS  "
	var result_text := ("LIVE EVENT / " if was_dynamic else "")+prefix+OwnershipModel.dollars(int(awarded.get("cash",0)))+" / %d DRIVER XP / %d CAR XP"%[
		int(awarded.get("player_xp",0)),int(awarded.get("car_xp",0))]+(" / +%d STREET REP"%int(awarded.get("underground_rep",0)) if int(awarded.get("underground_rep",0))>0 else "")
	var part: Dictionary=awarded.get("part",{})
	if not part.is_empty():
		result_text += "\nPART: "+str(part.get("name","UPGRADE"))
	if not str(awarded.get("rank_up","")).is_empty():
		result_text += "\n"+str(awarded["rank_up"])
	return result_text

func _won_course() -> bool:
	for progress in rival_progress:
		if float(progress.finished)>=0 and float(progress.finished)<=elapsed:return false
	return true

func _report_result(phase:String,outcome:String,place:int=0,note:String="")->void:
	var hud:=ResultsHUD.find_for(self)
	if is_instance_valid(hud) and not _run_id.is_empty():hud.present(_run_id,phase,race_title,outcome,place,_result_receipt if phase=="final" else {},note,_result_metadata)

func _completed_outcome()->void:
	_result_place=0
	if definition.get("competition","")=="elimination":
		_result_place=cut_place;_result_outcome="VICTORY" if cut_place==1 else "ELIMINATED"
	elif definition.get("competition","")=="drift":_result_outcome="DRIFT COMPLETE"
	elif definition.get("enemy_starts",[]).is_empty():_result_outcome="TIME TRIAL COMPLETE"
	else:
		_result_place=1+rival_progress.filter(func(row:Dictionary):return float(row.finished)>=0.0 and float(row.finished)<=elapsed).size()
		_result_outcome="VICTORY" if _result_place==1 else "DEFEAT"

func _complete_course() -> void:
	var target:=int(_run_settings.get("drift_goal",definition.get("drift_goal",500)))
	if definition.get("competition","")=="drift" and drift.total<target:
		_finish("DRIFT   %d / %d   TARGET MISSED"%[floori(drift.total),target],"TARGET MISSED",0,"%d / %d DRIFT POINTS · NO REWARDS"%[floori(drift.total),target])
		return
	if cut_place==1 and definition.get("competition")=="elimination":
		cut_place=1+rival_progress.filter(func(row:Dictionary):return row.finished>=0 and row.finished<=elapsed).size()
	_completed_outcome()
	if _effective_heat()>0 and (definition.get("competition")=="elimination" or _won_course()) and is_instance_valid(police) and int(police.get("wanted_level"))>0:
		awaiting_escape=true
		escape_remaining=float(definition.get("escape_time_limit",90))
		_report_result("pending","FINISH VERIFIED",_result_place,"ESCAPE POLICE TO COLLECT · NO REWARDS YET")
		_clear_rivals()
		world_guidance.set_guidance(navigation,player,false)
		return
	_finish(_finish_message(),_result_outcome,_result_place,"%d DRIFT POINTS"%floori(drift.total) if definition.get("competition","")=="drift" else "%.2f SECONDS"%elapsed)

func _finish_message() -> String:
	if cut_place>1:return "ELIMINATION   /   P%d   /   %.2fs\n%s"%[cut_place,elapsed,_award_finish()]
	if definition.get("competition","")=="drift":return "DRIFT   %d POINTS   /   %.2fs\n%s"%[floori(drift.total),elapsed,_award_finish()]
	if rivals.is_empty():
		return "%s / %.2f SECONDS\nTIME TRIAL COMPLETE / %s"%[race_title,elapsed,_award_finish()]
	var fastest:=INF
	for progress in rival_progress:
		if float(progress.finished)>=0:fastest=minf(fastest,float(progress.finished))
	if fastest<=elapsed:
		return "RIVAL WINS / %.2fs  ·  YOU %.2fs\nGRID PRACTICE / NO REWARDS"%[fastest,elapsed]
	return "YOU WIN / %.2fs  ·  RIVALS %s\n%s"%[elapsed,"DNF" if fastest==INF else "%.2fs"%fastest,_award_finish()]

# Preview and gameplay use one road-graph route builder. Cache only the
# immutable authored course in this scene; never change active race state
# just because the player browses the Events menu.
var _preview_route_cache:=PackedVector2Array()
var _preview_route_resolved:=false

# Private material-preview flag only for the just-resolved route. No
# geometry, event gates, timing, reward or enrollment behavior is changed.
var _course_is_ground_only:=false
var _course_has_jump_bridge:=false
var _course_gate_stations:=PackedFloat64Array()
var _course_mixed_surface: String=""
var _verified_mixed_route:Dictionary={}
var _mixed_checked:=false
var _using_mixed_grade_route:=false

## A lane planner can end several metres beside a narrow authored gate.
## Replace only a short local approach/departure with a gradual line through
## its center, rather than adding an abrupt lane-to-center U-turn.
static func _gate_aim(part:PackedVector2Array,a:Vector2,b:Vector2,aim_a:bool,aim_b:bool)->PackedVector2Array:
	if part.size()<2 or not (aim_a or aim_b):return part
	var length:=0.0
	for j in range(1,part.size()):length+=part[j-1].distance_to(part[j])
	var first:=0;var last:=part.size()-1
	if aim_a:
		var trim:=minf(length*.30,maxf(5.0,a.distance_to(part[0])*3.0))
		var traveled:=0.0
		while first<part.size()-2 and traveled<trim:
			traveled+=part[first].distance_to(part[first+1]);first+=1
	if aim_b:
		var trim:=minf(length*.30,maxf(5.0,b.distance_to(part[-1])*3.0))
		var traveled:=0.0
		while last>first+1 and traveled<trim:
			traveled+=part[last].distance_to(part[last-1]);last-=1
	var result:=PackedVector2Array()
	if aim_a:result.append(a)
	for j in range(first,last+1):
		if result.is_empty() or result[-1].distance_to(part[j])>.1:result.append(part[j])
	if aim_b and result[-1].distance_to(b)>.1:result.append(b)
	return result

func _course_route(for_active_guidance:bool=false) -> PackedVector2Array:
	if for_active_guidance:
		_course_gate_stations.resize(checkpoints.size())
		_course_gate_stations.fill(-1.0)
		_course_is_ground_only=false
		_course_has_jump_bridge=false
		_using_mixed_grade_route=false
		_course_mixed_surface=""
	if MixedRoute.is_mixed(definition) and network!=null:
		if not _mixed_checked:
			_verified_mixed_route=MixedRoute.build(definition,world,network)
			_mixed_checked=true
		if not _verified_mixed_route.is_empty():
			if for_active_guidance:
				_using_mixed_grade_route=true
				for i in _verified_mixed_route.gates.size():
					_course_gate_stations[(i+1)%checkpoints.size()]=float(_verified_mixed_route.gates[i].station)
			return (_verified_mixed_route.navigation.points_m as PackedVector2Array).duplicate()
	if network==null:
		if definition.points.any(func(p: Dictionary)->bool:return ObjectiveLayer.point_layer(p)!=0):
			return PackedVector2Array()
		if for_active_guidance:
			var station:=0.0
			_course_gate_stations[0]=0.0
			for i in range(1,checkpoints.size()):
				station+=checkpoints[i-1].distance_to(checkpoints[i])
				_course_gate_stations[i]=station
			if definition.mode=="circuit":_course_gate_stations[0]=station+checkpoints[-1].distance_to(checkpoints[0])
		return checkpoints.duplicate()
	var planner=Planner.new();planner.setup(network,world.data)
	var route:=PackedVector2Array()
	var traveled:=0.0
	var ground_course:bool=definition.points.all(func(p:Dictionary):return ObjectiveLayer.point_layer(p)==0)
	var verified_ground:=ground_course
	var count:=checkpoints.size() if definition.mode=="circuit" else checkpoints.size()-1
	var plans:Array[Dictionary]=[]
	for i in count:
		var a:=checkpoints[i];var b:=checkpoints[(i+1)%checkpoints.size()]
		plans.append(planner.plan(a,b,(b-a).normalized(),"","",_gate_layer(i),_gate_layer((i+1)%checkpoints.size())))
	for i in count:
		var a:=checkpoints[i];var b:=checkpoints[(i+1)%checkpoints.size()]
		var planned:Dictionary=plans[i]
		# Keep the adjacent true lane geometry instead of snapping to
		# the centre of a wide gate and creating an artificial tight turn.
		if ground_course and (planned.is_empty() or float(planned.get("length_m",INF))>a.distance_to(b)*1.8+20.0):
			var previous:Dictionary=plans[posmod(i-1,count)] if i>0 or definition.mode=="circuit" else {}
			var following:Dictionary=plans[(i+1)%count] if i+1<count or definition.mode=="circuit" else {}
			var p0:Vector2=previous.points_m[-1] if not previous.is_empty() else a
			var p1:Vector2=following.points_m[0] if not following.is_empty() else b
			var radius:=float(definition.get("checkpoint_radius",16.0))
			if p0.distance_to(a)<=radius and p1.distance_to(b)<=radius and RoadJump.race_jump_bridge(world,p0,p1):
				planned={"points_m":PackedVector2Array([p0,p1])}
				verified_ground=false
				if for_active_guidance:_course_has_jump_bridge=true
		if planned.is_empty() and (_gate_layer(i)!=0 or _gate_layer((i+1)%checkpoints.size())!=0):
			return PackedVector2Array()
		if planned.is_empty():verified_ground=false
		for edge_id in planned.get("edges",[]):
			var edge:Dictionary=network.edges[int(edge_id)]
			if bool(edge.get("grade_road",false)) or bool(edge.get("stunt_jump",false)) or absf(float(edge.get("start_height_m",0)))>.01 or absf(float(edge.get("end_height_m",0)))>.01:
				verified_ground=false
		var part: PackedVector2Array=planned.get("points_m",PackedVector2Array([a,b]))
		var endpoint:Dictionary=definition.points[(i+1)%checkpoints.size()]
		part=_gate_aim(part,a,b,definition.points[i].has("shape"),endpoint.has("shape"))
		for p in part:
			if route.is_empty() or route[-1].distance_to(p)>.1:
				if not route.is_empty():traveled+=route[-1].distance_to(p)
				route.append(p)
		if for_active_guidance:_course_gate_stations[(i+1)%checkpoints.size()]=traveled
	if for_active_guidance:
		_course_is_ground_only=verified_ground and route.size()>=2
		if not ground_course and MixedRoute.is_mixed(definition):
			_course_mixed_surface=Difficulty.surface_profile_from_plans(world.data.roads,network.edges,plans,str(definition.get("competition","standard")))
	return route

func preview_course() -> PackedVector2Array:
	if not _preview_route_resolved:
		var route:=_course_route()
		var preview=Navigation.new()
		preview.setup(route,definition.mode=="circuit")
		_preview_route_cache=preview.points_m.duplicate()
		_preview_route_resolved=true
	return _preview_route_cache.duplicate()

func _prepare_guidance() -> bool:
	var route:=_course_route(true)
	if route.size()<2:return false
	navigation.setup(route,definition.mode=="circuit")
	if _course_is_ground_only:navigation.set_ground_surface_provider(world)
	return true

func quit_race() -> bool:
	if state not in ["countdown","running"]:return false
	_result_receipt={};_report_result("final","FORFEIT",0,"RACE LEFT · NO REWARDS")
	_end_dynamic(false)
	state="idle";elapsed=0;countdown=0;result="";awaiting_escape=false
	player.unlock_race_grid(self)
	_clear_rivals()
	player.remove_from_group("race_participant")
	world_guidance.set_guidance(navigation,player,false)
	_refresh();queue_redraw();return true
func _finish(message: String,outcome:String="DNF",place:int=0,note:String="") -> void:
	var status:=str(_result_receipt.get("result",""))
	if status!="completed":
		# Even a win may fail to settle (save failure, invalid or no wallet).
		var reason:=note if not note.is_empty() else message.get_slice("\n",0)
		if "NO REWARD" not in reason:reason+=" · NO REWARDS" if status.is_empty() else " · REWARD NOT PAID"
		note=reason
	_report_result("final",outcome,place,note)
	_end_dynamic(false)
	state="results";result=message;status_timer=8;awaiting_escape=false
	player.unlock_race_grid(self)
	for rival in rivals:
		if is_instance_valid(rival):rival.unlock_race_grid(self)
	for driver in rival_drivers:
		if is_instance_valid(driver):driver.call("stop")
	player.remove_from_group("race_participant")
	world_guidance.set_guidance(navigation,player,false);queue_redraw()
func _physics_process(dt: float) -> void:
	if not available or not is_instance_valid(player) or dt<=0:return
	_dynamic_feedback_seconds=maxf(0.0,_dynamic_feedback_seconds-dt)
	var at:=player.global_position/PPM
	if state in ["countdown","running"] and is_instance_valid(police):
		if float(police.get("bust_timer"))>0.0 or player.damage_drive_fraction<=0.0 or player.fuel_drive_fraction<=0.0 or (is_instance_valid(economy) and str(economy.active_id)!=staged_car_id):
			_finish("RUN FAILED / VEHICLE DISABLED, CHANGED OR BUSTED")
			return
	if state=="running" and not dynamic_claim_id.is_empty() and _dynamic_pursuit_started and (not is_instance_valid(police) or (int(police.get("wanted_level"))==0 and not _dynamic_clean_escape)):
		_finish("LIVE EVENT FAILED / NO CONFIRMED POLICE ESCAPE")
		return
	if awaiting_escape:
		escape_remaining-=dt
		if not is_instance_valid(police) or escape_remaining<=0.0:
			_finish("ESCAPE FAILED / NO REWARD")
		elif int(police.get("wanted_level"))==0:
			_finish("ESCAPE COMPLETE / "+_award_finish(),_result_outcome,_result_place,"ESCAPE COMPLETE")
		_refresh()
		return
	if state=="countdown":
		if not player.race_grid_owned_by(self) or player.garage_ghost or not ObjectiveLayer.matches(player,_gate_layer(0)) or at.distance_to(_grid_start_m)>maxf(10.0,float(definition.get("start_radius",8))+3) or player.linear_velocity.length()>4:
			_finish("FALSE START / RETURN TO GRID")
		else:
			countdown-=dt
			if countdown<=0:
				if _effective_heat()>0 and (not is_instance_valid(police) or not bool(police.call("start_pursuit",_effective_heat()))):
					_finish("DISPATCH UNAVAILABLE / RUN FAILED");return
				if not dynamic_claim_id.is_empty():_dynamic_pursuit_started=true
				state="running";_previous_m=at;_previous_gate_layer_ok=ObjectiveLayer.matches(player,_gate_layer(next_checkpoint))
				player.unlock_race_grid(self)
				for rival in rivals:
					if is_instance_valid(rival):rival.unlock_race_grid(self)
				for driver in rival_drivers:
					if is_instance_valid(driver):driver.call("launch")
	elif state=="running":
		elapsed+=dt
		_update_rivals()
		if definition.get("competition","")=="drift":drift.tick(player,navigation,definition,lap,dt)
		if definition.get("competition","")=="elimination" and not _eliminate():return
		var radius:=float(definition.get("checkpoint_radius",16))
		var step:=at.distance_to(_previous_m)
		if not ObjectiveLayer.matches(player,_gate_layer(next_checkpoint)):
			_gate_armed=false
		else:
			if step>maxf(5,player.linear_velocity.length()*dt*2+3):_gate_armed=false
			if not GateShape.contains(definition.points[next_checkpoint],at,radius):_gate_armed=true
		var custom_layer_ok:bool=not definition.points[next_checkpoint].has("shape") or (_previous_gate_layer_ok and ObjectiveLayer.matches(player,_gate_layer(next_checkpoint)))
		if _gate_armed and custom_layer_ok and step<=maxf(5,player.linear_velocity.length()*dt*2+3) and _gate_crossed(next_checkpoint,_previous_m,at,radius):
			if next_checkpoint==0 or (definition.mode=="sprint" and next_checkpoint==checkpoints.size()-1):
				if definition.mode=="circuit" and lap<int(definition.get("laps",1)):lap+=1;next_checkpoint=1
				else:_complete_course()
			else:next_checkpoint=(next_checkpoint+1)%checkpoints.size()
			_gate_armed=true;queue_redraw()
		_previous_m=at
		_previous_gate_layer_ok=ObjectiveLayer.matches(player,_gate_layer(next_checkpoint))
		var limit:=float(_run_settings.get("time_limit",definition.get("time_limit",0)))
		if state=="running" and not awaiting_escape and limit>0 and elapsed>limit:_finish("TIME LIMIT REACHED")
	elif state=="results":
		status_timer-=dt
		if status_timer<=0:
			_clear_rivals()
			state="idle";result=""
	if _using_mixed_grade_route:
		_set_activity_draw_grade()
	# The previous XY-only line can select the other branch at a crossover.
	# The verified mixed course retains the correctly layered next checkpoint,
	# minimap route and canonical AI guide; omit that ambiguous world ribbon.
	world_guidance.set_guidance(navigation,player,state in ["countdown","running"] and not awaiting_escape and not _using_mixed_grade_route)
	_draw_clock+=dt
	if _draw_clock>=.1:_draw_clock=0;_refresh();queue_redraw()
func _start_prompt()->String:
	var controls:=get_node_or_null("/root/Controls")
	var hint:=str(controls.call("shortcut_hint","interact",true)) if is_instance_valid(controls) and controls.has_method("shortcut_hint") else "F / R3"
	return "[ "+hint+" ] START" if not hint.is_empty() else "START AVAILABLE"

func _set_activity_draw_grade()->void:
	var level:=interaction_layer if state=="idle" else int(player.road_layer)
	z_index=47 if level<0 else 6+16*level
func _refresh() -> void:
	_set_activity_draw_grade()
	if navigation!=null:
		var index:int=next_checkpoint if state=="running" else 0
		var point:Dictionary=definition.points[index]
		navigation.active_gate_shape=point if state in ["countdown","running"] and not awaiting_escape and point.has("shape") else {}
	if not is_instance_valid(status_strip):return
	var interaction:=Definition.signup_point(definition)
	var nearby: bool=ObjectiveLayer.matches(player,interaction_layer) and player.global_position.distance_to(interaction_m*PPM)<(65 if interaction.has("shape") else maxf(30,Definition.signup_radius(definition)))*PPM and StartArea.can_stage_at_speed(player.linear_velocity.length())
	# Only the nearest eligible signup owns the stage card; adjacent races may
	# intentionally use the same physical starting grid.
	if nearby and state=="idle" and definition.has("signup"):
		var inside:=GateShape.contains(interaction,player.global_position/PPM,Definition.signup_radius(definition))
		for other in get_tree().get_nodes_in_group("streetbound_race"):
			if other==self or not other.has_method("can_stage") or not bool(other.get("available")) or str(other.get("state"))!="idle":continue
			if not other.get("definition") is Dictionary or not other.definition.has("signup") or int(other.get("interaction_layer"))!=interaction_layer:continue
			var their_inside:=GateShape.contains(Definition.signup_point(other.definition),player.global_position/PPM,Definition.signup_radius(other.definition))
			var mine:=player.global_position.distance_squared_to(interaction_m*PPM)
			var theirs:=player.global_position.distance_squared_to(Vector2(other.interaction_m)*PPM)
			if (their_inside and not inside) or (their_inside==inside and (theirs<mine or (is_equal_approx(theirs,mine) and str(other.definition.id)<str(definition.id)))):
				nearby=false;break
	var message:=result
	var restriction: String=_lock_reason() if nearby and state=="idle" else ""
	if awaiting_escape:
		status_strip.set_status("running",false,"%s%s / FINISH COMPLETE\nLOSE POLICE / %ds / REWARDS PENDING"%["LIVE EVENT / " if not dynamic_claim_id.is_empty() else "",race_title,ceili(escape_remaining)])
		return
	match state:
		"idle":message="%s / %s\n%s"%[race_title,race_type,"LOCKED: "+restriction if not restriction.is_empty() else _start_prompt() if nearby and can_stage() else "SLOW TO 15 MPH" if not StartArea.can_stage_at_speed(player.linear_velocity.length()) else "ENTER START AREA"]
		"countdown":message="%s\nWAIT FOR GREEN"%race_title
		"running":message="%s / %.2fs\nLAP %d/%d · NEXT %s · %d AI · Pause to quit"%[race_title,elapsed,lap,int(definition.get("laps",1)),"FINISH" if next_checkpoint==0 or (definition.mode=="sprint" and next_checkpoint==checkpoints.size()-1) else "CHECKPOINT %d"%next_checkpoint,rivals.size()]
	if state=="running" and definition.get("competition","")=="drift":
		var key:=EventRules.event_key(world_id,str(definition.id))+"@"+staged_car_id
		var best:=int(economy.tour.drift.get(key,0)) if is_instance_valid(economy) else 0
		message=drift.hud()+"\nTarget %d   /   PB %d   /   Gate %d"%[_run_settings.get("drift_goal",definition.get("drift_goal",500)),best,next_checkpoint]
	if state=="running" and definition.get("competition","")=="elimination":message=elimination_line+"\n"+message.get_slice("\n",1)
	if state=="running" and definition.get("enemy_starts",[]).is_empty() and definition.get("competition","")!="drift" and float(_run_settings.get("time_limit",0))>0.0:
		message+=" / %ds LEFT"%ceili(maxf(0.0,float(_run_settings.time_limit)-elapsed))
	if state in ["countdown","running"]:message=run_difficulty.to_upper()+" / "+message
	if state in ["countdown","running"] and not dynamic_claim_id.is_empty():message="LIVE EVENT / "+message
	status_strip.set_status(state,nearby,message)
func _draw() -> void:
	if not available:return
	if (not definition.has("signup") or state=="idle") and ObjectiveLayer.matches(player,interaction_layer):
		var point:=Definition.signup_point(definition)
		if point.has("shape"):GateShape.draw_gate(self,point,PPM,Color("#ffcf76"),4)
		else:
			draw_set_transform(interaction_m*PPM)
			StartArea.draw_zone(self,Definition.signup_radius(definition))
			draw_set_transform(Vector2.ZERO)
	if state!="running" or awaiting_escape:return
	if not ObjectiveLayer.matches(player,_gate_layer(next_checkpoint)):return
	var gate: Vector2=checkpoints[next_checkpoint]*PPM
	var radius:=float(definition.get("checkpoint_radius",16))*PPM
	if definition.points[next_checkpoint].has("shape"):GateShape.draw_gate(self,definition.points[next_checkpoint],PPM,Color("#ffcf76"),5)
	else:draw_arc(gate,radius,0,TAU,64,Color("#ffcf76"),5,true)
	draw_circle(gate,10,Color("#ffcf76"))
func _unhandled_input(event: InputEvent) -> void:
	if can_stage() and is_instance_valid(status_strip) and status_strip.start_panel.is_visible_in_tree():
		var choice:=""
		if event is InputEventKey and event.pressed and not event.echo:
			var key:int=event.physical_keycode if event.physical_keycode!=0 else event.keycode
			match key:
				KEY_1:choice="easy"
				KEY_2:choice="medium"
				KEY_3:choice="hard"
		elif event is InputEventJoypadButton and event.pressed and event.button_index==JOY_BUTTON_LEFT_STICK:
			choice=str(Difficulty.CHOICES[(Difficulty.CHOICES.find(selected_difficulty)+1)%Difficulty.CHOICES.size()])
		if not choice.is_empty():
			set_selected_difficulty(choice)
			status_strip.start_panel.call("refresh_difficulty")
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed("interact") and not event.is_echo() and can_stage():
		var requested:=_displayed_dynamic_id
		if start_displayed_race() or not requested.is_empty():get_viewport().set_input_as_handled()

func _rank_at(car:VehicleController2D,gate:int,round_number:int)->float:
	var index:=gate if gate>0 else checkpoints.size()
	return (round_number-1)*checkpoints.size()+index+1.0/(1.0+car.global_position.distance_to(checkpoints[gate]*PPM))

func _eliminate()->bool:
	var progress:={0:_rank_at(player,next_checkpoint,lap)}
	for i in rival_progress.size():
		var row:Dictionary=rival_progress[i]
		if row.get("out",false):continue
		if row.finished>=0:continue
		progress[i+1]=_rank_at(rivals[i],row.next,row.lap)
	var order:=Competition.order(progress)
	var finished:=rival_progress.filter(func(row:Dictionary):return row.finished>=0).size()
	if order.size()==1:
		elimination_line="P%d   /   Finish the course"%(1+finished)
		return true
	var last:=int(order.back())
	elimination_line="P%d / %d   ·   Cut in %ds"%[finished+order.find(0)+1,finished+order.size(),ceili(next_cut-elapsed)]
	for i in rival_drivers.size():
		if is_instance_valid(rival_drivers[i]):rival_drivers[i].set("cut_pressure",i+1==last and next_cut-elapsed<6)
	if elapsed<next_cut:return true
	next_cut+=float(definition.get("cut_seconds",30))
	if last==0:
		if lap==1 and next_checkpoint==1:
			_finish("ELIMINATED   /   P%d   /   NO CHECKPOINT CLEARED"%(finished+order.size()),"ELIMINATED",finished+order.size(),"NO CHECKPOINT CLEARED · NO REWARDS")
		else:
			cut_place=finished+order.size()
			_complete_course()
		return false
	rival_progress[last-1].out=true
	rival_drivers[last-1].call("stop")
	var car:VehicleController2D=rivals[last-1]
	car.collision_mask=0
	car.collision_layer=0
	car.set_physics_process(false)
	rival_drivers[last-1].set_physics_process(false)
	car.hide()
	return true
