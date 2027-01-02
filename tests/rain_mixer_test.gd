extends SceneTree
## Verify the recorded production rain source plus native looping/mixing.
## A short authorized tire sample is only the playback-timing sentinel.
const Ambient=preload("res://scripts/audio/ambient_audio.gd")
const Fixture=preload("res://assets/audio/tire_screech_sustain_cc0.wav")
class WeatherFixture extends Node:
	var wet:=0.0
	var style:="downtown"
	var observed_position:=Vector2.ZERO
	func environment_style_at(_pos:Vector2,_fallback:String)->String:return style
	func rain_at_position(pos:Vector2)->float:
		observed_position=pos
		return wet
	func get_rain_intensity()->float:return 1.0 # local weather must take priority
class Harness extends "res://scripts/audio/ambient_audio.gd":
	var sentinel:AudioStream
	func _water_proximity(_point_m:Vector2)->float:return 1.0 if world.style=="coastal" else 0.0
	func _ready()->void:
		process_mode=Node.PROCESS_MODE_ALWAYS
		for kind in BEDS:
			var voice:=_voice(kind.capitalize(),sentinel)
			if kind=="rain":_route_rain_voice(voice)
			voices[kind]=voice
			gains[kind]=0.0
			targets[kind]=0.0
			voice.play()
		_update_targets()
		set_process(false)
var failures:=0
func _initialize()->void:call_deferred("run")
func check(label:String,result:bool,detail:Variant="")->void:
	print("PASS " if result else "FAIL ",label," ",detail)
	if not result:failures+=1
func run()->void:
	var recorded:=Ambient.bed_stream("rain")
	check("production rain uses cached, full-length recorded WAV",recorded==Ambient.bed_stream("rain") and recorded.data==Ambient.RAIN_RECORDING.data and recorded.mix_rate==32000 and recorded.get_length()>25.0)
	check("recorded rain loops across all samples",recorded.loop_mode==AudioStreamWAV.LOOP_FORWARD and recorded.loop_begin==0 and recorded.loop_end==recorded.data.size()/2)
	var weather:=WeatherFixture.new()
	root.add_child(weather)
	var listener:=Node2D.new()
	root.add_child(listener)
	listener.global_position=Vector2(240,640)
	var ambient:=Harness.new()
	ambient.world=weather
	ambient.listener=listener
	var stream:=Fixture.duplicate() as AudioStreamWAV
	stream.loop_mode=AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin=0
	stream.loop_end=roundi(stream.get_length()*stream.mix_rate)
	ambient.sentinel=stream
	root.add_child(ambient)
	var rain:AudioStreamPlayer=ambient.voices.rain
	var city:AudioStreamPlayer=ambient.voices.city
	var rain_bus:=AudioServer.get_bus_index(Ambient.RAIN_BUS)
	var baseline_effect_count:=AudioServer.get_bus_effect_count(rain_bus)
	var filter:AudioEffect=AudioServer.get_bus_effect(rain_bus,0)
	check("rain has isolated gentle low pass",rain.bus==Ambient.RAIN_BUS and filter is AudioEffectLowPassFilter and is_equal_approx(filter.cutoff_hz,Ambient.RAIN_CUTOFF_HZ) and AudioServer.get_bus_send(rain_bus)=="Master")
	check("other ambient layers never routed through rain filter",city.bus=="Master" and ambient.voices.wind.bus=="Master" and ambient.voices.surf.bus=="Master")
	ambient._route_rain_voice(rain)
	check("reconfiguration does not stack effects",AudioServer.get_bus_effect_count(rain_bus)==baseline_effect_count and baseline_effect_count==1)
	check("dry local weather wins over global rain",ambient.targets.rain==0.0 and weather.observed_position==listener.global_position)
	weather.wet=.8
	ambient._update_targets()
	check("moderate rain tracks local intensity",is_equal_approx(ambient.targets.rain,.168))
	weather.wet=1.0
	ambient._update_targets()
	check("full rain gain 2.18dB quieter",is_equal_approx(ambient.targets.rain,.21) and absf(linear_to_db(.21/.27)+2.182889)<.01,linear_to_db(.21/.27))
	weather.style="coastal"
	ambient._update_targets()
	check("wet coastline surf recedes behind rain",ambient.targets.surf<ambient.targets.rain*.25)
	weather.wet=0.0
	ambient._update_targets()
	check("dry coastline keeps original surf",is_equal_approx(ambient.targets.surf,.24) and ambient.targets.rain==0.0)
	weather.style="downtown"
	weather.wet=1.0
	ambient._update_targets()
	var playback:=rain.get_stream_playback()
	ambient._process(.1)
	check("weather onset smooth not instant",ambient.gains.rain>0.0 and ambient.gains.rain<.21)
	var prior:=rain.get_playback_position()
	var wraps:=0
	for i in 36:
		ambient._process(.05)
		await create_timer(.05).timeout
		var pos:=rain.get_playback_position()
		if pos+.05<prior:wraps+=1
		prior=pos
	check("sustained rain voice loops without recreating playback",rain.playing and rain.get_stream_playback()==playback and wraps>=2,wraps)
	check("full rain settles to quieter level",absf(rain.volume_db-linear_to_db(.21))<.06,rain.volume_db)
	check("city follows independent 80 percent target",is_equal_approx(city.volume_db,linear_to_db(.25*Ambient.AMBIENT_GAIN_SCALE)),city.volume_db)
	weather.wet=0.0
	ambient._update_targets()
	ambient._process(.1)
	check("rain recedes gradually",ambient.gains.rain>0.0 and ambient.gains.rain<.21)
	for i in 50:ambient._process(.1)
	check("dry weather silent without restarting",rain.volume_db<=-80.0 and rain.get_stream_playback()==playback)
	weather.wet=1.0
	ambient._update_targets()
	paused=true
	ambient._process(.1)
	check("gameplay pause silences every ambient voice",ambient.voices.values().all(func(voice):return voice.volume_db<=-80.0))
	paused=false
	ambient.set_muted(true)
	ambient._process(.1)
	check("mute keeps existing rain playback silent",rain.playing and rain.get_stream_playback()==playback and ambient.voices.values().all(func(voice):return voice.volume_db<=-80.0))
	ambient.set_muted(false)
	ambient._process(.1)
	check("sound resumes same stream after mute",rain.get_stream_playback()==playback and rain.volume_db>-80.0)
	ambient.queue_free()
	listener.queue_free()
	weather.queue_free()
	await process_frame
	print("RAIN MIXER: ","PASS" if failures==0 else "FAIL")
	quit(0 if failures==0 else 1)
