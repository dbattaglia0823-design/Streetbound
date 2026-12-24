extends SceneTree
## Only the existing edited CC0 recording is played by test players. No
## legacy engine synthesis, game scene, or user career is initialized.
const Mixer=preload("res://scripts/audio/vehicle_audio.gd")
const Recorded=preload("res://assets/audio/tire_screech_sustain_cc0.wav")
const Loose=preload("res://assets/audio/tire_loose.wav")
var failures:=0
func _initialize()->void:call_deferred("run")
func check(label:String,result:bool,detail:Variant="")->void:
	print("PASS " if result else "FAIL ",label," ",detail)
	if not result:failures+=1
func run()->void:
	var audio:=Mixer.new()
	for voice in [audio.tires,audio.scrub]:
		root.add_child(voice)
		voice.volume_db=-80.0
	audio.tires.stream=audio._tire_loop(Recorded)
	audio.scrub.stream=audio._tire_loop(Loose)
	check("recorded sustain uses exact uncompressed mono PCM",Recorded.format==AudioStreamWAV.FORMAT_16_BITS and not Recorded.stereo and Recorded.mix_rate==44100)
	var stream:AudioStreamWAV=audio.tires.stream
	check("loop spans exact PCM frames",stream.loop_mode==AudioStreamWAV.LOOP_FORWARD and stream.loop_begin==0 and stream.loop_end==stream.data.size()/2,stream.loop_end)
	check("loop metadata applied only on duplicate",stream!=Recorded and Recorded.loop_mode==AudioStreamWAV.LOOP_DISABLED)
	var samples:=stream.data
	var first:=samples.decode_s16(0)
	var last:=samples.decode_s16(samples.size()-2)
	check("seam naturally matched",absi(first-last)<100,absi(first-last))
	audio.tires.play()
	audio.scrub.play()
	var prior:=0.0
	var wraps:=0
	for i in 36:
		audio._mix_tire_audio(1.0,"ASPHALT",28.0,false,.05)
		await create_timer(.05).timeout
		var position:=audio.tires.get_playback_position()
		if position+.05<prior:wraps+=1
		prior=position
	check("continuous full slip remains active across repeated loop boundaries",audio.tires.playing and wraps>=2,wraps)
	check("held slip reaches sustained non-retriggered level",audio.tires.volume_db>-30.0,audio.tires.volume_db)
	var stream_before:AudioStream=audio.tires.stream
	for i in 30:
		audio._mix_tire_audio(0.0,"ASPHALT",28.0,false,.1)
	check("released slip smoothly fades to idle with same loop",audio.tires.playing and audio.tires.stream==stream_before and audio.tires.volume_db<=-79.0,audio.tires.volume_db)
	for i in 20:
		audio._mix_tire_audio(.75,"DIRT",16.0,false,.1)
	check("loose surface crossfade preserves separate bed",audio.tires.volume_db<=-79.0 and audio.scrub.volume_db>-45.0)
	audio._mix_tire_audio(1.0,"ASPHALT",28.0,true,.1)
	check("airborne silences both tire layers",audio.tires.volume_db==-80.0 and audio.scrub.volume_db==-80.0)
	audio.muted=true
	audio._mix_tire_audio(1.0,"ASPHALT",28.0,false,.1)
	check("mute silences both without restart",audio.tires.playing and audio.scrub.playing and audio.tires.volume_db==-80.0 and audio.scrub.volume_db==-80.0)
	for voice in [audio.engine,audio.low,audio.mid,audio.high,audio.coast_idle,audio.coast_low,audio.coast_mid,audio.coast_high,audio.intake,audio.turbo,audio.gear_whine,audio.wind,audio.road,audio.driveline,audio.recorded_texture,audio.electric_drive,audio.nitrous_rush,audio.shift,audio.blowoff,audio.flutter,audio.pop,audio.impact,audio.ignition,audio.shutdown,audio.downshift,audio.limiter,audio.curb]:
		voice.free()
	for voice in [audio.tires,audio.scrub]:
		voice.stop()
		voice.stream=null
		voice.queue_free()
	audio.free()
	await process_frame
	print("TIRE SUSTAIN PLAYBACK: ","PASS" if failures==0 else "FAIL")
	quit(0 if failures==0 else 1)
