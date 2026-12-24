extends SceneTree
## Optional real reliable ENet admission/build smoke for the new shared slot.
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Parts=preload("res://scripts/vehicle/upgrade_parts.gd")
const OnlineWorld=preload("res://scripts/network/online_world.gd")
const Vehicle=preload("res://scenes/vehicle.tscn")
const MODEL:="ford-mustang"
const BLOWER:="supercharger-roots-rare"
const TURBO:="turbo-peak-boost-rare"
var failures:Array[String]=[]
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool)->void:
	print("%s %s"%["PASS" if ok else "FAIL",label])
	if not ok:failures.append(label)
func poll(predicate:Callable)->bool:
	for i in 240:
		if predicate.call():return true
		await create_timer(.05).timeout
	return predicate.call()
func run()->void:
	var args:=OS.get_cmdline_user_args()
	if args.size()!=3 or args[0] not in ["host","guest"]:
		quit(1)
		return
	var s:Node=root.get_node("OnlineSession")
	var invite:=str(args[1])
	var port:=int(args[2])
	var rolled:=Parts.make_item(BLOWER,"up-2","enet-induction")
	var spec:Array=[["up-2",BLOWER,int(rolled.roll_version),int(rolled.roll_seed)]]
	var forged:Array=[["up-1",TURBO,0,0],spec[0]]
	if args[0]=="host":
		check("host_actual_udp",s.host_session("Induction Host",port))
		var f:=FileAccess.open(invite,FileAccess.WRITE)
		if f==null:quit(1);return
		f.store_string(s.get_invite_code())
		f.close()
		check("guest_admitted",await poll(func():return s.players.size()==2))
		var id:=0
		for k in s.players:
			if int(k)!=1:id=int(k)
		check("guest_exists",id!=0)
		# Wait for guest's initial forged RPC to be delivered; marker is a
		# separate file only for test synchronization, never lobby data.
		check("guest_attempted_forged_build",await poll(func():return FileAccess.file_exists(invite+".forged")))
		await create_timer(.25).timeout
		check("host_rejects_dual_induction_rpc_before_admission",str(s.players.get(id,{}).get("car_id","")).is_empty())
		var ack:=FileAccess.open(invite+".denied",FileAccess.WRITE)
		if ack==null:quit(1);return
		ack.store_string("checked")
		ack.close()
		check("host_accepts_valid_rolled_supercharger_rpc",await poll(func():return s.players.get(id,{}).get("car_id","")==MODEL and s.players.get(id,{}).get("spec",[])==spec))
		var car:VehicleController2D=Vehicle.instantiate()
		root.add_child(car)
		car.set_physics_process(false)
		car.config=Catalog.make_configuration(Catalog.find_by_id(MODEL))
		var net:=OnlineWorld.new()
		net._fit_build(car,s.players[id])
		var expected:=Catalog.make_configuration(Catalog.find_by_id(MODEL))
		Parts.apply_to_config(expected,Parts.spec_parts(spec))
		check("host_real_remote_vehicle_config_supercharger",car.config.boost_type=="supercharger" and is_equal_approx(car.config.boost_max_psi,expected.boost_max_psi) and is_equal_approx(car.config.engine_power_kw,expected.engine_power_kw))
		net.free()
		check("guest_received_canonical_roster",await poll(func():return FileAccess.file_exists(invite+".accepted")))
	else:
		check("host_invitation_exists",await poll(func():return FileAccess.file_exists(invite)))
		check("join_real_udp",s.join_invite(FileAccess.get_file_as_string(invite),"Induction Guest"))
		check("session_active",await poll(func():return s.active and s.players.size()==2))
		s._request_car.rpc_id(1,MODEL,forged,0)
		var f:=FileAccess.open(invite+".forged",FileAccess.WRITE)
		if f==null:quit(1);return
		f.store_string("attempted")
		f.close()
		check("host_verified_forged_rejection",await poll(func():return FileAccess.file_exists(invite+".denied")))
		s._request_car.rpc_id(1,MODEL,spec,0)
		check("guest_receives_canonical_supercharger_spec",await poll(func():return s.players.get(s.own_id(),{}).get("spec",[])==spec))
		var ack:=FileAccess.open(invite+".accepted",FileAccess.WRITE)
		if ack!=null:ack.store_string("accepted");ack.close()
		await create_timer(.5).timeout
	s.leave_session()
	print("INDUCTION ENET: %s"%["PASS" if failures.is_empty() else "FAIL"])
	quit(0 if failures.is_empty() else 1)
