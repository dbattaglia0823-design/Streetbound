extends SceneTree
## Production world grade and ambient audio test. Native impulse/real engine
## captures optional under WASAPI; no user maps/saves are edited.
const Ambient = preload("res://scripts/audio/ambient_audio.gd")
const Acoustic = preload("res://scripts/audio/environmental_acoustics.gd")
const Catalog = preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Publication = preload("res://scripts/world/world_publication.gd")
var failures := 0
var capture:AudioEffectCapture
var baseline_buses := 0

func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->void:
	print("PASS " if ok else "FAIL ",label," ",detail)
	if not ok:failures+=1

func load_world(archive:String)->Node:
	# Reuse actual runtime custom-test-drive entry with an isolated archive.
	var path := "user://streetbound-maps/qa-environment-%d.json"%OS.get_process_id()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var file:=FileAccess.open(path,FileAccess.WRITE)
	var source:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(archive))
	# Only the isolated copy receives the explicit test-drive marker.
	source.editor_custom_test_drive=true
	file.store_string(JSON.stringify(source))
	file.close()
	set_meta("streetbound_test_drive_archive",path)
	var game:Node=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	AudioServer.set_bus_volume_db(0,-80.0)
	for i in 12:await process_frame
	if not is_instance_valid(game.vehicle):
		push_error("QA world failed to load");quit(1);return null
	game.vehicle.set_physics_process(false)
	return game

func settle(game:Node,point:Vector2,road:int,height:float)->void:
	var car:VehicleController2D=game.vehicle
	car.global_position=point*20.0
	car.linear_velocity=Vector2.ZERO
	car.rotation=PI*.5
	game.ground.stream_at(car.global_position)
	while not game.ground.pending.is_empty():
		game.ground._build_chunk(game.ground.pending.pop_front())
	await physics_frame
	check("valid actual grade contact "+str(road),car.reconcile_road_contact(road,height))
	var ambient:Node=game.ambient_audio
	var ac:Node=ambient.acoustics
	ac.probe_environment()
	ambient._update_targets()
	for i in 60:
		ac.apply_reflections(.05)
		ambient._process(.05)

func metrics(data:PackedByteArray)->Dictionary:
	var peak:=0.0
	var sq:=0.0
	var late_sq:=0.0
	var late_n:=0
	var n:int=data.size()/2
	for i in n:
		var v:=float(data.decode_s16(i*2))/32768.0
		peak=maxf(peak,absf(v))
		sq+=v*v
		# Capture begins just before the test impulse. Later samples quantify
		# diffuse tail and repeated wall returns, not the direct transient.
		if i>roundi(AudioServer.get_mix_rate()*2*.18):
			late_sq+=v*v
			late_n+=1
	return {"peak":peak,"rms":sqrt(sq/maxi(1,n)),"late_rms":sqrt(late_sq/maxi(1,late_n)),"bytes":data.size()}

func drain(out:PackedByteArray)->PackedByteArray:
	var available:=capture.get_frames_available()
	if available<=0:return out
	var samples:=capture.get_buffer(available)
	var off:=out.size()
	out.resize(off+samples.size()*4)
	for i in samples.size():
		out.encode_s16(off+i*4,roundi(clampf(samples[i].x,-1,1)*32767.0))
		out.encode_s16(off+i*4+2,roundi(clampf(samples[i].y,-1,1)*32767.0))
	return out

func save_clip(out:PackedByteArray,label:String)->Dictionary:
	var clip:=AudioStreamWAV.new()
	clip.format=AudioStreamWAV.FORMAT_16_BITS
	clip.stereo=true
	clip.mix_rate=roundi(AudioServer.get_mix_rate())
	clip.data=out
	clip.save_to_wav("user://environment-%s.wav"%label)
	var m:=metrics(out)
	print("NATIVE AUDIO CAPTURE ", label," ",m)
	return m

func record_car(game:Node,label:String)->Dictionary:
	var car:VehicleController2D=game.vehicle
	var mixer:Node=game.get_node("VehicleAudio")
	var ambient:Node=game.ambient_audio
	mixer.set_process(false)
	ambient.set_process(false)
	var grade_id:=car.road_contact_id()
	var height:=car.elevation_m
	var pos:=car.global_position/20.0
	Catalog.select(car,Catalog.find_by_id("bmw-m3"))
	# Model selection resets support contact by design; restore the verified
	# exact grade in this test before comparing the same physical location.
	await settle(game,pos,grade_id,height)
	mixer._process(.1)
	capture.clear_buffer()
	var out:=PackedByteArray()
	for i in 180:
		car.transmission.rpm=2000.0+2600.0*sin(PI*float(i)/180.0)
		car.throttle=.65 if i<140 else .15
		car.boost_psi=car.config.boost_max_psi*.52 if i<140 else 0.0
		mixer._process(1.0/120.0)
		ambient._process(1.0/120.0)
		await process_frame
		out=drain(out)
	mixer.set_process(true)
	ambient.set_process(true)
	var m:=save_clip(out,label+"-engine")
	check("actual "+label+" engine and background PCM, no clipping",m.bytes>20000 and m.rms>.0001 and m.peak<.99,m)
	return m

func record_transition(game:Node,road_id:int)->void:
	# Follow real car integration through the far end of the Blackline
	# tunnel and up its physical ramp, continuous captured mixer output.
	await settle(game,Vector2(2646,720),road_id,-6.0)
	var car:VehicleController2D=game.vehicle
	var mixer:Node=game.get_node("VehicleAudio")
	var ambient:Node=game.ambient_audio
	var ac:Node=ambient.acoustics
	car.transmission.automatic=false
	car.transmission.gear=3
	car.linear_velocity=Vector2.RIGHT*32.0
	car.rotation=PI*.5
	mixer.set_process(false)
	ambient.set_process(false)
	var covered:=false
	var approach:=false
	var surface:=false
	var max_change:=0.0
	var previous_wet:float=ac.reverb.wet
	capture.clear_buffer()
	var out:=PackedByteArray()
	for i in 600:
		car.step_vehicle(1.0/120.0,Vector4(.8,0,0,0))
		mixer._process(1.0/120.0)
		if i%15==0:
			game.ground.stream_at(car.global_position)
			ac.probe_environment()
		ac.apply_reflections(1.0/120.0)
		if i%15==0:ambient._update_targets()
		ambient._process(1.0/120.0)
		covered=covered or ac.context.kind=="tunnel"
		approach=approach or ac.context.kind=="approach"
		surface=surface or car.road_layer>=0
		max_change=maxf(max_change,absf(ac.reverb.wet-previous_wet))
		previous_wet=ac.reverb.wet
		await process_frame
		out=drain(out)
	mixer.set_process(true)
	ambient.set_process(true)
	var m:=save_clip(out,"portal-transition")
	check("actual physical tunnel-to-ramp traversal and smooth acoustic crossfade",covered and approach and surface and max_change<.035 and m.rms>.0001 and m.peak<.99,[covered,approach,surface,max_change,car.global_position/20.0,m])

func record_impulse(game:Node,label:String)->Dictionary:
	# Same scene acoustic bus with isolated non-musical impulse. Stop other
	# voices only for diagnostics; never alter the actual user settings.
	var mixer:Node=game.get_node("VehicleAudio")
	var ambient:Node=game.ambient_audio
	mixer.set_process(false);ambient.set_process(false)
	for v in mixer._all_players:v.stop()
	for v in mixer.generic_recorded_engine.voices:v.stop()
	for v in ambient.voices.values():v.stop()
	var nearby:Node=game.get_node_or_null("NearbyVehicleAudio")
	if is_instance_valid(nearby):
		nearby.set_process(false)
		for v in nearby.voices:v.stop()
	var ac:Node=ambient.acoustics
	ac.set_physics_process(false)
	print("Impulse active geometry ",ac.context," wet ",ac.reverb.wet," side dB ",ac.side_delay.tap1_level_db)
	for i in 180:await process_frame
	var impulse:=AudioStreamWAV.new()
	impulse.format=AudioStreamWAV.FORMAT_16_BITS
	impulse.mix_rate=24000
	var signal_data:=PackedByteArray()
	signal_data.resize(2400)
	for i in 48:
		var value:=.65*sin(TAU*1700.0*float(i)/24000.0)*sin(PI*float(i)/48.0)
		signal_data.encode_s16(i*2,roundi(value*32767.0))
	impulse.data=signal_data
	var v:=AudioStreamPlayer.new()
	v.stream=impulse
	v.bus=ac.bus_name
	game.add_child(v)
	capture.clear_buffer()
	v.play()
	var out:=PackedByteArray()
	for i in 240:
		await process_frame
		out=drain(out)
	v.queue_free()
	var m:=save_clip(out,label+"-impulse")
	check("actual "+label+" reflection impulse decoded without clipping",m.peak>.05 and m.peak<.99,m)
	return m

func run()->void:
	var args:=OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("Provide an isolated compiled underground meet fixture.");quit(1);return
	var fixture:=args[0]
	check("isolated test fixture exists",FileAccess.file_exists(fixture))
	if not FileAccess.file_exists(fixture):quit(1);return
	AudioServer.set_bus_volume_db(0,-80.0)
	baseline_buses=AudioServer.bus_count
	if "--capture" in args:
		capture=AudioEffectCapture.new();capture.buffer_length=.5;AudioServer.add_bus_effect(0,capture)
	var bytes:Array[PackedByteArray]=[]
	for kind in Ambient.ORIGINAL_BEDS:
		var stream:=Ambient.bed_stream(kind)
		check("original unique cached PCM bed "+kind,stream==Ambient.bed_stream(kind) and stream.format==AudioStreamWAV.FORMAT_16_BITS and stream.mix_rate==24000 and stream.get_length()>=15.99 and stream.loop_mode==AudioStreamWAV.LOOP_FORWARD and not bytes.has(stream.data))
		bytes.append(stream.data)
	var info:=Publication.resolve_manifest(JSON.parse_string(FileAccess.get_file_as_string("res://worlds/haven-reach.json")))
	var game:=await load_world(str(info.archive))
	if not is_instance_valid(game):return
	var ambient:Node=game.ambient_audio
	var ac:Node=ambient.acoustics
	var mixer:Node=game.get_node("VehicleAudio")
	check("actual world owns one bounded acoustic bus",is_instance_valid(ac) and AudioServer.get_bus_effect_count(AudioServer.get_bus_index(ac.bus_name))==3 and AudioServer.get_bus_send(AudioServer.get_bus_index(Acoustic.ENGINE_BUS))==ac.bus_name and mixer.turbo.bus==ac.bus_name and ambient.voices.rain.bus==Ambient.RAIN_BUS)
	check("dry paths remain unity and no delay feedback",ac.side_delay.dry==1.0 and ac.upper_delay.dry==1.0 and ac.reverb.dry==1.0 and not ac.side_delay.feedback_active and not ac.upper_delay.feedback_active)
	check("authored water proximity is actual geometry",ambient._water_proximity(Vector2(440,1706))>.7 and ambient._water_proximity(Vector2(440,800))==0.0,[ambient._water_proximity(Vector2(440,1706)),ambient._water_proximity(Vector2(440,800))])
	check("forest terrain overrides unnamed default",ambient._land_style(Vector2(1500,200))=="rural",ambient._land_style(Vector2(1500,200)))
	check("freight terrain style is industrial",ambient._land_style(Vector2(2450,800))=="industrial",ambient._land_style(Vector2(2450,800)))
	check("city terrain has distinct urban profile",ambient._land_style(Vector2(500,800))=="downtown",ambient._land_style(Vector2(500,800)))
	await settle(game,Vector2(500,800),-1,0.0)
	check("outdoor city does not play water or tunnel noise",ambient.targets.surf==0.0 and ambient.targets.tunnel==0.0 and ambient.targets.city>0.1 and ac.context.kind=="outdoor")
	check("ambient amplitude is exactly 80 percent, weather separate",absf(db_to_linear(ambient.voices.city.volume_db)/ambient.targets.city-.8)<.0005 and Ambient.RAIN_GAIN==.21)
	var dry_m:Dictionary={}
	var wet_m:Dictionary={}
	if capture!=null:await record_car(game,"street")
	var road_id: int = -1
	for road in game.ground.data.roads:
		if str(road.name)=="Blackline Through Tunnel":road_id=int(road.id)
	check("actual covered tunnel id exists",road_id>=0)
	if road_id<0:quit(1);return
	await settle(game,Vector2(2350,720),-1,0.0)
	check("surface over tunnel stays outside",ac.context.kind=="outdoor" and ambient.targets.tunnel==0.0 and ac.reverb.wet<.04,ac.context)
	if capture!=null:
		dry_m=await record_impulse(game,"street")
		# Rebuild the real game scene for the later live engine capture.
		game.queue_free();await process_frame
		game=await load_world(str(info.archive));ambient=game.ambient_audio;ac=ambient.acoustics
	await settle(game,Vector2(2350,720),road_id,-6.0)
	check("same XY below ground selects real tunnel acoustics",ac.context.kind=="tunnel" and ac.context.coverage>.8 and ambient.targets.tunnel>.1 and ambient.targets.city<.07 and ambient.targets.surf==0.0,ac.context)
	check("tunnel delay follows distance and speed of sound",absf(ac.side_delay.tap1_delay_ms-Acoustic.delay_ms(float(ac.context.left_m)))<.2 and absf(ac.side_delay.tap2_delay_ms-Acoustic.delay_ms(float(ac.context.right_m)))<.2,[ac.side_delay.tap1_delay_ms,ac.side_delay.tap2_delay_ms,ac.context])
	check("covered tunnel has bounded early echo and late reflections",ac.side_delay.tap1_level_db>-30.0 and ac.upper_delay.tap2_level_db>-45.0 and ac.reverb.wet>.12 and ac.reverb.wet<.27)
	game.ground.set_rain_intensity(1.0);ambient._update_targets()
	check("covered rain is occluded independently from tunnel ventilation",ambient.targets.rain<.025 and ambient.targets.tunnel>.12)
	game.ground.set_rain_intensity(0.0);ambient._update_targets()
	var road:Dictionary=game.ground.data.roads[road_id]
	var endpoint:=Vector2(road.points[0][0],road.points[0][1])
	var portal_context:=Acoustic.road_context(game.ground,endpoint*20.0,road_id,-1,-6.0,Vector2.DOWN)
	check("real portal geometry gradually opens enclosure",portal_context.coverage<ac.context.coverage and portal_context.portal_m<1.0,portal_context)
	var offset_context:=Acoustic.road_context(game.ground,Vector2(2350,722)*20.0,road_id,-1,-6.0,Vector2.DOWN)
	check("offset listener changes opposite side path lengths",absf(float(offset_context.left_m)-float(offset_context.right_m))>3.0,offset_context)
	var start:=Time.get_ticks_usec()
	var old_count:int=ac.probe_count
	var old_rays:int=ac.ray_queries
	for i in 100: ac.probe_environment()
	var avg:float=float(Time.get_ticks_usec()-start)/100.0
	check("four rays per probe and bounded geometry cost",ac.probe_count-old_count==100 and ac.ray_queries-old_rays==400 and avg<4000.0,[avg,ac.max_probe_us])
	if capture!=null:
		await record_car(game,"tunnel")
		await record_transition(game,road_id)
		await settle(game,Vector2(2350,720),road_id,-6.0)
		wet_m=await record_impulse(game,"tunnel")
		check("tunnel impulse audible decaying tail exceeds street",wet_m.late_rms>maxf(.00005,dry_m.late_rms*1.3),[dry_m,wet_m])
	var old_bus:StringName=ac.bus_name
	game.queue_free();await process_frame
	check("scene teardown removes dedicated acoustic bus and routes engine back",AudioServer.get_bus_index(old_bus)<0 and AudioServer.get_bus_send(AudioServer.get_bus_index(Acoustic.ENGINE_BUS))==&"Master")
	game=await load_world(fixture)
	ambient=game.ambient_audio;ac=ambient.acoustics
	await settle(game,Vector2(120,200),1,-6.0)
	check("actual wide underground meetup acoustics, longer wall echo",ac.context.kind=="room" and ac.context.width_m>=26.0 and ac.reverb.room_size>.8 and ambient.targets.room>.12 and ambient.targets.tunnel==0.0,ac.context)
	check("underground room longer echo than narrow tunnel",ac.side_delay.tap1_delay_ms>65.0 and ac.upper_delay.tap2_delay_ms>100.0)
	if capture!=null:
		await record_car(game,"room")
		await record_impulse(game,"room")
	# Check release into surface using actual road contact, smooth target slew.
	await settle(game,Vector2(120,200),-1,0.0)
	check("leaving room fades wet and ventilation, no false resurfaced echo",ac.context.kind=="outdoor" and ac.reverb.wet<.04 and ambient.targets.room==0.0 and ambient.gains.room<.001)
	ac.clear_wet()
	check("mute/pause bypass has zero reverb and no residual taps",ac.reverb.wet==0.0 and ac.side_delay.tap1_level_db<=-79.0)
	var room_bus:StringName=ac.bus_name
	game.queue_free();await process_frame
	check("repeat scenes have no accumulated acoustic buses",AudioServer.get_bus_index(room_bus)<0 and AudioServer.bus_count<=baseline_buses+2,AudioServer.bus_count)
	print("ENVIRONMENT AUDIO: ","PASS" if failures==0 else "FAIL")
	quit(0 if failures==0 else 1)
