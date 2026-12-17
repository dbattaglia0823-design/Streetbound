extends SceneTree
const Synth = preload("res://scripts/audio/engine_sound_synthesis.gd")
const Exterior = preload("res://scripts/audio/nearby_vehicle_audio.gd")
const Ambient = preload("res://scripts/audio/ambient_audio.gd")
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func check(label: String, ok: bool) -> void:
	if not ok:
		failures.append(label)
		print("FAIL ",label)

func inspect_pcm(label: String, clip: AudioStreamWAV, looped: bool) -> void:
	check(label+"_format",clip != null and clip.format == AudioStreamWAV.FORMAT_16_BITS and clip.mix_rate == Synth.RATE)
	if clip == null:
		return
	var bytes := clip.data
	var frames := bytes.size() >> 1
	check(label+"_frames",frames > 100 and bytes.size()%2 == 0)
	if frames < 2:
		return
	var sum_sq := 0.0
	var mean := 0.0
	var peak := 0.0
	var max_step:=0.0
	for i in frames:
		if i>0:max_step=maxf(max_step,absf(float(bytes.decode_s16(i*2)-bytes.decode_s16(i*2-2)))/32768.0)
		var x := float(bytes.decode_s16(i*2))/32768.0
		sum_sq += x*x
		mean += x
		peak = maxf(peak,absf(x))
	check(label+"_signal",sqrt(sum_sq/frames) > .002 and peak < .98 and absf(mean/frames)<.15)
	if looped:
		check(label+"_loop",clip.loop_mode == AudioStreamWAV.LOOP_FORWARD and clip.loop_begin == 0 and clip.loop_end == frames)
		var seam := absf(float(bytes.decode_s16(0)-bytes.decode_s16((frames-1)*2)))/32768.0
		check(label+"_seam",seam < .55)
		if "_power_" in label or "_coast_" in label:check(label+"_wrap_delta",seam<=max_step*1.01)
	else:
		check(label+"_transient",clip.loop_mode == AudioStreamWAV.LOOP_DISABLED and absf(float(bytes.decode_s16(0))) < 64.0)

func _run() -> void:
	var models: Dictionary = {}
	for path in ["res://data/player_vehicle_catalog.json","res://data/player_vehicle_additions.json"]:
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		check(path+"_catalog",data is Dictionary and data.has("vehicles"))
		if not data is Dictionary:
			continue
		for car in data.get("vehicles",[]):
			var id := str(car.get("id",""))
			check(id+"_unique",not id.is_empty() and not models.has(id))
			models[id] = true
			check(id+"_family",Synth.family_supported(str(car.get("audio_family",""))))
			check(id+"_character",car.has("audio_tone") and car.has("audio_aggression") and car.has("audio_induction"))
	check("full_roster",models.size()>=256)
	for family in Synth.FAMILIES:
		for band in 4:
			var power := Synth.engine_loop(str(family),band,.8,.5,true,.1)
			var coast := Synth.engine_loop(str(family),band,.8,.5,false,.1)
			inspect_pcm(str(family)+"_power_"+str(band),power,true)
			inspect_pcm(str(family)+"_coast_"+str(band),coast,true)
			check(str(family)+"_load_difference_"+str(band),power.data!=coast.data)
	for kind in ["nitrous","turbo","blower","electric_drive"]:
		inspect_pcm(kind,Synth.texture_loop(kind),true)
	for kind in ["pop","flutter","bov","shift","ignition","limiter"]:
		inspect_pcm(kind,Synth.transient(kind),false)
	check("traffic_ev",Exterior.traffic_family(0)=="electric")
	check("traffic_pickup",Exterior.traffic_family(8)=="v8_cross")
	check("patrol_override",Exterior.traffic_family(0,{"audio_family":"v6"})=="v6")
	check("approaching_pitch",Exterior.doppler(Vector2(30,0),Vector2.ZERO,Vector2.RIGHT)>1.0)
	check("receding_pitch",Exterior.doppler(Vector2(-30,0),Vector2.ZERO,Vector2.RIGHT)<1.0)
	check("co_moving_pitch",is_equal_approx(Exterior.doppler(Vector2(30,0),Vector2(30,0),Vector2.RIGHT),1.0))
	var mixer := Exterior.new()
	root.add_child(mixer)
	check("bounded_exterior_voices",mixer.voices.size()==Exterior.MAX_VOICES)
	mixer.queue_free()
	var menu := Ambient.new()
	menu.menu_mode = true
	root.add_child(menu)
	menu.set_process(false)
	check("menu_only_urban_bed",menu.voices.size()==1 and menu.voices.has("city") and not menu.voices.has("wind"))
	check("menu_city_distinct_from_gameplay",Ambient.bed_stream("menu_city")!=Ambient.bed_stream("city"))
	check("menu_first_siren_interval",menu.siren_wait>=8.0 and menu.siren_wait<=16.0)
	for i in 8:
		menu._process(.25)
	check("menu_engine_foreground",menu.idle.volume_db>menu.voices["city"].volume_db+5.0)
	menu.siren_wait=0.0
	menu._tick_siren(.01)
	check("menu_siren_starts",menu.siren_duration>=4.0 and menu.siren_duration<=7.0)
	menu._tick_siren(menu.siren_duration*.5)
	check("menu_siren_below_engine",menu.siren.volume_db<menu.idle.volume_db-10.0)
	menu._tick_siren(menu.siren_duration)
	check("menu_siren_repeats_occasionally",menu.siren_duration==0.0 and menu.siren_wait>=25.0 and menu.siren_wait<=50.0)
	menu.set_muted(true)
	check("menu_mute",menu.idle.volume_db==Ambient.SILENT_DB and menu.voices["city"].volume_db==Ambient.SILENT_DB and not menu.siren.playing)
	menu.queue_free()
	var gameplay := Ambient.new()
	root.add_child(gameplay)
	check("gameplay_beds_preserved",gameplay.voices.size()==4 and gameplay.voices.has("wind") and gameplay.voices.has("surf") and gameplay.voices.has("rain"))
	gameplay.queue_free()
	await process_frame
	print("VEHICLE SOUND DESIGN: ","PASS" if failures.is_empty() else str(failures))
	quit(0 if failures.is_empty() else 1)
