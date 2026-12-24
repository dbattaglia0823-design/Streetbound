extends "res://tests/crown_harbor_drive_test.gd"
## Native authentic-circuit progression + track road, pit and parking proof.
## Optional --full-race drives the complete 9.2km actual three-lap race;
## --race-only runs only that longer test, --pits-only only access legs.
const PreciseDriver=preload("res://tests/helpers/native_precise_route_driver.gd")
const RaceId="race-ch-crown-grand-prix"
const TrackName="Crown Motorsport Grand Prix Circuit"
const PitName="Grand Prix Pit Lane"
const GateName="Motorsport Park Main Gate"
var gate_index:=1
var gate_count:=0
var prev_player_m:=Vector2.ZERO
var observed_rivals:Array=[]
func road_index(name:String)->int:
	for i in world.data.roads.size():
		if str(world.data.roads[i].name)==name:return i
	return -1
func length_m(path:PackedVector2Array)->float:
	var result:=0.0
	for i in range(1,path.size()):result+=path[i-1].distance_to(path[i])
	return result
func trace_ordered_gates(gates:PackedVector2Array)->bool:
	var at:=car.global_position/PPM
	if gate_count<gates.size() and Geometry2D.get_closest_point_to_segment(gates[gate_index],prev_player_m,at).distance_to(gates[gate_index])<16.0:
		gate_count+=1;gate_index=(gate_index+1)%gates.size()
	prev_player_m=at
	return gate_count==gates.size()
func actual_gp_race(race:Node,road:PackedVector2Array,full:bool)->void:
	var wallet:VehicleOwnership=game.vehicle_ownership;var id:="dodge-viper"
	wallet.owned[id]=true;wallet.active_id=id;wallet.player_xp=100000;wallet.car_xp[id]=100000
	if not check("sports_car_selected",Catalog.select(car,Catalog.find_by_id(id))):return
	var slot:=Grid.player_slot(race.definition)
	Grid.teleport(car,slot);world.stream_at(car.global_position);await frames(12)
	var slots:Array=[slot]+race.definition.enemy_starts
	var clear:=true
	for s in slots:clear=clear and clear_slot(s)
	check("four_native_grid_slots_clear_and_ground",clear and slots.size()==4 and race._grade_route_supported(),slots)
	var before:=wallet.balance;car.external_input=true;car.command=Vector4.ZERO;car.set_physics_process(true);seed(1847)
	if not check("actual_gp_can_stage_and_launch",race.can_stage() and race.start_race(),race._lock_reason()):return
	check("three_actual_native_rivals",race.rivals.size()==3 and race.rival_drivers.size()==3)
	for i in 500:
		await physics_frame
		if race.state=="running":break
	if not check("actual_countdown_completes",race.state=="running",race.state):return
	var line:=PackedVector2Array()
	if not full:
		var progress:=0.0
		for point in road:
			if not line.is_empty():progress+=line[-1].distance_to(point)
			line.append(point)
			if progress>=330.0:break
		await physical_route("sports_car_actual_gp_start_smoke",line,id,["ASPHALT"],false,20.0,Callable(),func():return PreciseDriver.new(),5.0)
		var actual_progress:int=race.rival_progress.filter(func(row):return int(row.next)>1).size()
		check("native_player_and_three_rivals_run_real_ordered_gates",race.state=="running" and race.next_checkpoint>=3 and actual_progress==3,[race.state,race.next_checkpoint,race.rival_progress])
		check("abandoned_normal_race_no_reward",race.quit_race() and wallet.balance==before)
		return
	for lap in int(race.definition.laps):
		for p in road:
			if line.is_empty() or line[-1].distance_to(p)>.01:line.append(p)
	var result:=await physical_route("sports_car_actual_three_lap_gp",line,id,["ASPHALT"],false,20.0,func():
		observed_rivals=race.rival_progress.duplicate(true)
		return race.state=="results",func():return PreciseDriver.new(),5.0)
	check("actual_gp_ordered_three_lap_completion",race.state=="results" and race.lap==3 and int(race.next_checkpoint)==0,[race.state,race.lap,race.next_checkpoint,race.result,race.elapsed,wallet.balance-before,observed_rivals])
	var progressed:=0
	for row in observed_rivals:
		if int(row.next)>1 or int(row.lap)>1 or float(row.finished)>=0:progressed+=1
	check("actual_three_rivals_progress_on_native_course",progressed==3,observed_rivals)
	if race.state in ["countdown","running"]:race.quit_race()
func pit_drive()->void:
	var pit:=road_index(PitName);var gate:=road_index(GateName)
	if not check("real_pit_gate_and_track_roads",pit>=0 and gate>=0):return
	var p:=road_path(pit);var main:=road_path(gate)
	var route:=route_between(p[0],p[-1],(p[1]-p[0]).normalized())
	check("real_pit_legal_route",route.size()>1 and length_m(route)>=p[0].distance_to(p[-1])*.9,[length_m(route),p[0],p[-1]])
	await physical_route("actual_pit_lane_compact",p,"acura-integra",["ASPHALT"],true,10.0,Callable(),func():return PreciseDriver.new())
	var track:=road_index(TrackName);var t:=road_path(track)
	var start_idx:=0;var end_idx:=0
	for i in t.size():
		if t[i].distance_squared_to(p[0])<t[start_idx].distance_squared_to(p[0]):start_idx=i
		if t[i].distance_squared_to(p[-1])<t[end_idx].distance_squared_to(p[-1]):end_idx=i
	var legal_ingress:=0;var legal_egress:=0;var legal_gate:=0
	for edge in graph.edges:
		if bool(edge.connector):continue
		for raw in edge.next:
			var target:Dictionary=graph.edges[int(raw)]
			if bool(target.connector) and target.next.size()==1:target=graph.edges[int(target.next[0])]
			if int(edge.road)==track and int(target.road)==pit:legal_ingress+=1
			if int(edge.road)==pit and int(target.road)==track:legal_egress+=1
			if (int(edge.road)==gate and int(target.road)==pit) or (int(edge.road)==pit and int(target.road)==gate):legal_gate+=1
	check("actual_directed_pit_ingress_egress_and_main_gate_connectors",legal_ingress>0 and legal_egress>0 and legal_gate>0,[legal_ingress,legal_egress,legal_gate])
	var connected:=PackedVector2Array()
	for i in range(maxi(0,start_idx-10),start_idx):connected.append(t[i])
	connected.append_array(p)
	for i in range(end_idx+1,mini(t.size(),end_idx+11)):connected.append(t[i])
	await physical_route("actual_track_into_pits_and_back_to_track",connected,"ford-f150",["ASPHALT"],true,8.0,Callable(),func():return PreciseDriver.new(),3.0)
	for prop in world.data.props:
		if not str(prop.get("authoring_id","")).begins_with("prop-ch-north-pit-"):continue
		var access:Dictionary=prop.get("road_access",{});var id:=str(prop.authoring_id)
		if not check("real_connected_gp_paddock_lot_"+id,not access.is_empty() and Access.stall_layout(prop).size()>=2,[access,Access.stall_layout(prop).size()]):continue
		var road:=world_point(prop,v(access.road));var entry:=world_point(prop,v(access.entry));var normal:Vector2=(entry-road).normalized();var inside:=entry+normal*4.0
		var points:=PackedVector2Array([road,entry,inside])
		await physical_route("actual_paddock_entry_"+id,points,"acura-integra",["ASPHALT","CONCRETE"],true,5.0,Callable(),func():return PreciseDriver.new(),1.0)
		points.reverse()
		await physical_route("actual_paddock_exit_"+id,points,"ford-f150",["ASPHALT","CONCRETE"],true,5.0,Callable(),func():return PreciseDriver.new(),1.0)
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):quit(1);return
	original[Publication.MANIFEST]=signature(Publication.MANIFEST)
	for row in Publication.catalog():
		for path in [str(row.source),str(row.archive)]:original[path]=signature(path)
		if str(row.id)==MapId:candidate=row
	if not check("exact_crown_candidate",not candidate.is_empty()):finish();return
	set_meta("streetbound_test_drive_archive",candidate.archive);set_meta("streetbound_test_drive_map",candidate.id)
	game=load("res://scenes/main.tscn").instantiate();root.add_child(game);await frames(25)
	world=game.ground;car=game.vehicle
	if not check("native_game_world_ready",world.initialization_complete and is_instance_valid(car)):finish();return
	game.vehicle_ownership.persist_enabled=false;car.set_physics_process(false)
	var traffic:Node=world.get_node("AmbientTraffic");traffic.enabled=false;traffic.clear_traffic()
	car.crash_contact.connect(func(speed:float,point:Vector2,normal:Vector2,_pre:Vector2):crashes+=1;last_contact={"speed":speed,"point":point/PPM,"normal":normal})
	graph=Network.new();graph.build(world.data,true,false,true);planner=Planner.new();planner.setup(graph,world.data)
	var race:Node=null
	for r in game.extra_races:
		if str(r.definition.id)==RaceId:race=r;break
	var track:=road_index(TrackName)
	if not check("real_native_gp_event_and_track",is_instance_valid(race) and track>=0):finish();return
	var road:=road_path(track);var gates:=PackedVector2Array()
	for p in race.definition.points:gates.append(Vector2(p.x,p.y))
	var route:PackedVector2Array=race.preview_course()
	check("full_gp_native_route_lengths_and_stable_event",length_m(road)>3000 and length_m(road)<3200 and gates.size()>=30 and race.definition.laps==3 and length_m(route)>2900 and length_m(route)<3500,[length_m(road),length_m(route),gates.size(),race.definition.laps])
	if not "--race-only" in OS.get_cmdline_user_args() and not "--pits-only" in OS.get_cmdline_user_args():
		gate_count=0;gate_index=1;prev_player_m=road[0]
		await physical_route("compact_full_native_gp_lap",road,"acura-integra",["ASPHALT"],true,16.0,func():return trace_ordered_gates(gates),func():return PreciseDriver.new(),5.0)
		check("compact_physically_visits_all_ordered_gates",gate_count==gates.size(),[gate_count,gates.size()])
	if not "--race-only" in OS.get_cmdline_user_args():await pit_drive()
	if not "--skip-race" in OS.get_cmdline_user_args() and not "--pits-only" in OS.get_cmdline_user_args():await actual_gp_race(race,road,"--full-race" in OS.get_cmdline_user_args() or "--race-only" in OS.get_cmdline_user_args())
	check("bounded_streaming_no_failed_chunks",peak_active<=9 and peak_resident<=25 and world.failed_chunks.is_empty(),[peak_active,peak_resident,world.failed_chunks])
	check("immutable_play_catalog",original.keys().all(func(path):return signature(path)==original[path]))
	game.queue_free();await frames(3);game=null;print("CROWN HARBOR CIRCUITS: ","PASS" if failures==0 else "FAIL (%d)"%failures);quit(0 if failures==0 else 1)
