extends SceneTree
## Real native mixer, actual transmission signal, decoded PCM and exact compressor
## gain. Optional capture records the same game audio bus without raising speakers.
const Catalog = preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Synth = preload("res://scripts/audio/engine_sound_synthesis.gd")
const Mixer = preload("res://scripts/audio/vehicle_audio.gd")
const EPS := 0.0005
var failures := 0
var capture: AudioEffectCapture

func _initialize() -> void:
	call_deferred("run")

func check(label: String, good: bool, detail: Variant = "") -> void:
	print("PASS " if good else "FAIL ", label, " ", detail)
	if not good:
		failures += 1

func pcm_metrics(w: AudioStreamWAV) -> Dictionary:
	var peak := 0.0
	var sq := 0.0
	var tail := 0.0
	var dc := 0.0
	var n := w.data.size()/2
	var tail_n := mini(n,roundi(w.mix_rate*0.015))
	for i in n:
		var v := float(w.data.decode_s16(i*2))/32768.0
		peak = maxf(peak,absf(v))
		sq += v*v
		dc += v
		if i >= n-tail_n:
			tail += v*v
	return {"peak":peak,"rms":sqrt(sq/maxi(n,1)),"dc":dc/maxi(n,1),"tail":sqrt(tail/maxi(tail_n,1))}

func run() -> void:
	var up := Synth.transient("shift")
	var down := Synth.transient("blip")
	var um := pcm_metrics(up)
	var dm := pcm_metrics(down)
	check("distinct short original shift contacts",up.data != down.data and up.loop_mode == AudioStreamWAV.LOOP_DISABLED and down.loop_mode == AudioStreamWAV.LOOP_DISABLED and up.get_length() < 0.17 and down.get_length() < 0.20)
	for m in [um,dm]:
		check("decoded transients are finite, nonclipping and decay",m.peak < 0.75 and m.rms > 0.02 and absf(m.dc) < 0.025 and m.tail < 0.004,m)
	check("short contacts are cached",up == Synth.transient("shift") and down == Synth.transient("blip"))
	var game: Node = load("res://scenes/proving_ground.tscn").instantiate()
	# This test process is silent outside the recorded mix. System volume untouched.
	AudioServer.set_bus_volume_db(0,-80.0)
	if "--capture" in OS.get_cmdline_user_args():
		capture = AudioEffectCapture.new()
		capture.buffer_length = 0.5
		AudioServer.add_bus_effect(0,capture)
	root.add_child(game)
	await physics_frame
	var car: VehicleController2D = game.vehicle
	var mixer: Node = game.get_node("VehicleAudio")
	car.set_physics_process(false)
	mixer.set_process(false)
	check("real driving mixer sees turbo engine",Catalog.select(car,Catalog.find_by_id("bmw-m3")))
	mixer._process(0.08)
	car.transmission.automatic = false
	car.transmission.gear = 2
	car.transmission.shift_timer = 0.0
	car.transmission.rpm = 5200.0
	car.linear_velocity = Vector2.UP*24.0
	car.throttle = 0.9
	car.boost_psi = car.config.boost_max_psi*0.9
	for i in 14:
		mixer._process(0.1)
	var prior := -26.0+clampf(car.config.audio_turbo_presence,0.0,1.4)*2.5+linear_to_db(0.30+0.70*mixer._filtered_load)
	check("linear turbo gain is exactly 95 percent of previous steady mix",absf(db_to_linear(mixer.turbo.volume_db-prior)-0.95)<EPS,[mixer.turbo.volume_db,prior])
	var turbo_player: AudioStreamPlayer = mixer.turbo
	var spool_stream: AudioStream = mixer.turbo.stream
	var pre_pitch: float = mixer.turbo.pitch_scale
	var pre_up: int = mixer.upshifts_played
	var prior_release: int = mixer.induction_release_events
	car.transmission.shift(1,car.config,true)
	check("one actual upshift produces one mechanical contact",mixer.upshifts_played == pre_up+1 and mixer.shift.playing and not mixer.downshift.playing)
	check("boosted upshift retains one pressure release",mixer.induction_release_events == prior_release+1,mixer.induction_release_events)
	var valve: AudioStreamPlayer = mixer.flutter if mixer.flutter.playing else mixer.blowoff
	var ratio := clampf(car.boost_psi/car.config.boost_max_psi,0.0,1.0)
	var valve_prior: float = -29.0+ratio*11.0+mixer._profile_aggression*1.5
	check("valve gain is also 95 percent without changing pressure timing",absf(db_to_linear(valve.volume_db-valve_prior)-0.95)<EPS)
	check("audio cut duration follows real automatic gearbox timer",absf(mixer._shift_dip_duration-car.transmission.shift_timer)<EPS)
	for i in 12:
		mixer._process(1.0/120.0)
	check("continuous engine and turbo streams are not restarted or replaced",mixer.turbo == turbo_player and mixer.turbo.stream == spool_stream and mixer.turbo.playing and mixer.engine.playing)
	car.transmission.shift_timer = 0.0
	car.transmission.rpm = 3700.0
	car.throttle = 0.04
	mixer._process(0.08)
	var prior_down: int = mixer.downshifts_played
	car.transmission.shift(-1,car.config)
	check("real downshift produces only the downshift contact",mixer.downshifts_played == prior_down+1 and mixer.downshift.playing and not mixer.shift.playing)
	check("rev match uses existing engine beds and never vents boost on downshift",mixer._rev_match_time>0.0 and mixer._rev_match_strength>0.0 and mixer.induction_release_events==prior_release+1)
	check("downshift has a distinct gentle torque interruption",mixer._shift_cut_strength<0.5)
	for i in 6: mixer._process(0.08)
	check("shift state smoothly completes",mixer._shift_dip_time == 0.0 and mixer._rev_match_time == 0.0)
	car.transmission.shift_timer = 0.0
	mixer._on_shift(1)
	check("range reset never emits a shift cue",mixer.downshifts_played == prior_down+1)
	mixer._process(0.1)
	car.boost_psi = 0.0
	car.throttle = 0.0
	for i in 16: mixer._process(0.1)
	check("zero-pressure turbo fades smoothly and remains running",mixer.turbo.volume_db < -77.0 and mixer.turbo.pitch_scale < pre_pitch and mixer.turbo.playing)
	var na := Catalog.find_by_id("ford-mustang")
	check("NA car selection",Catalog.select(car,na))
	mixer._process(0.1)
	check("naturally aspirated has no compressor stream",mixer.turbo.stream == null and mixer.turbo.volume_db == -80.0 and mixer.blowoff.stream == null)
	check("supercharger car selection",Catalog.select(car,Catalog.find_by_id("chevrolet-camaro-zl1")))
	mixer._process(0.1)
	car.transmission.rpm = 5000.0
	car.throttle = 0.9
	car.boost_psi = car.config.boost_max_psi*0.8
	for i in 16: mixer._process(0.1)
	var revs := clampf((5000.0-car.config.idle_rpm)/maxf(1.0,car.config.redline_rpm-car.config.idle_rpm),0.0,1.0)
	var gain: float = smoothstep(0.09,0.9,revs)*(0.18+0.50*mixer._filtered_load+0.32*smoothstep(0.04,0.88,0.8))
	var blower_prior := -27.0+clampf(car.config.audio_turbo_presence,0.0,1.4)*2.0+linear_to_db(gain)
	check("blower independent RPM whine remains, exact 95 percent amplitude",absf(db_to_linear(mixer.turbo.volume_db-blower_prior)-0.95)<EPS and mixer.blowoff.stream==null,[mixer.turbo.volume_db,blower_prior])
	mixer.muted = true
	mixer._process(0.016)
	check("mute immediately clears mechanical contacts and compressor",not mixer.shift.playing and not mixer.downshift.playing and mixer.turbo.volume_db == -80.0)
	if "--capture" in OS.get_cmdline_user_args():
		await capture_mix(game,car,mixer)
	game.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)

func capture_mix(game: Node, car: VehicleController2D, mixer: Node) -> void:
	# Capture the private test process Master before fader; no added runtime bus,
	# no audio-device or OS volume changes. Drain bounded buffer every frame.
	game.set_process(false)
	game.set_physics_process(false)
	mixer.muted = false
	Catalog.select(car,Catalog.find_by_id("bmw-m3"))
	mixer._process(0.1)
	car.transmission.automatic = false
	car.transmission.gear = 2
	car.transmission.shift_timer = 0.0
	car.transmission.rpm = 2200.0
	car.linear_velocity = Vector2.UP*12.0
	mixer._process(0.08)
	capture.clear_buffer()
	print("Starting actual mixed PCM capture")
	var data := PackedByteArray()
	for i in 600:
		if i == 240 or i == 420:
			car.transmission.shift_timer = 0.0
			car.transmission.shift(1 if i == 240 else -1,car.config)
		var throttle := 0.85 if i < 330 else (0.0 if i < 490 else 0.70)
		car.step_vehicle(1.0/120.0,Vector4(throttle,0,0,0))
		mixer._process(1.0/120.0)
		await process_frame
		var available := capture.get_frames_available()
		if available > 0:
			var frames := capture.get_buffer(available)
			var offset := data.size()
			data.resize(offset+frames.size()*4)
			for j in frames.size():
				data.encode_s16(offset+j*4,roundi(clampf(frames[j].x,-1.0,1.0)*32767.0))
				data.encode_s16(offset+j*4+2,roundi(clampf(frames[j].y,-1.0,1.0)*32767.0))
		if i%120 == 119:
			print("Capture frames ", i+1, " PCM bytes ",data.size())
	# AudioEffectCapture works only with a driver actively processing audio.
	var clip := AudioStreamWAV.new()
	clip.format = AudioStreamWAV.FORMAT_16_BITS
	clip.stereo = true
	clip.mix_rate = roundi(AudioServer.get_mix_rate())
	clip.data = data
	var m := pcm_metrics(clip)
	check("actual native mix recorded with nonzero nonclipping PCM",clip.data.size()>clip.mix_rate*2 and m.peak < 0.999 and m.rms>0.0001,m)
	if not data.is_empty():
		clip.save_to_wav("user://streetbound-shift-turbo-qa.wav")
		print("QA capture ",OS.get_user_data_dir(),"/streetbound-shift-turbo-qa.wav")
