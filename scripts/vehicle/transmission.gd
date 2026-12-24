class_name VehicleTransmission
extends RefCounted
signal shifted(gear: int)
var automatic := true
var gear := 1
var rpm := 950.0
var shift_timer := 0.0
var last_reversing := false
# RPM used by drivetrain math remains the original coupled solver value.
# This bounded idle governor variation is the actual displayed/sampled
# engine speed, not wheel torque, gear selection, or a sound oscillator.
var _idle_phase := 0.0
var _idle_envelope := 0.0
var _idle_offset_rpm := 0.0
var _electric_stopped := false
var _sampled_coupled_rpm := 950.0

static func idle_character(config: VehicleConfig) -> String:
	if config.audio_family=="electric" or config.audio_induction=="electric":return "electric"
	if config.audio_hybrid_assist>0.2:return "hybrid"
	if config.handling_profile=="muscle":return "muscle"
	return "combustion"

static func idle_amplitude_rpm(config: VehicleConfig) -> float:
	var lope:=clampf(config.audio_lope,0.0,1.0)
	match idle_character(config):
		"muscle":return minf(maxf(0.0,config.idle_rpm)*.11,lerpf(58.0,96.0,lope))
		"combustion":return minf(maxf(0.0,config.idle_rpm)*.045,lerpf(17.0,36.0,lope))
	return 0.0

func running_rpm() -> float:
	# Preserve direct diagnostic RPM assignments used by existing tools;
	# a stale idle phase never modifies an externally supplied manual value.
	if rpm!=_sampled_coupled_rpm:return maxf(0.0,rpm)
	return 0.0 if _electric_stopped else maxf(0.0,rpm+_idle_offset_rpm)

## Replica and preview inputs already contain the displayed RPM. They must
## not reapply a locally generated idle phase on top of the authoritative one.
func set_rendered_rpm(value: float) -> void:
	rpm=value
	_sampled_coupled_rpm=value
	_idle_offset_rpm=0.0
	_idle_envelope=0.0
	_electric_stopped=false

func _update_idle(dt: float, motion_speed: float, throttle: float, config: VehicleConfig) -> void:
	_sampled_coupled_rpm=rpm
	var character:=idle_character(config)
	_electric_stopped=character=="electric" and motion_speed<.15 and throttle<.04
	var amplitude:=idle_amplitude_rpm(config)
	if amplitude<=0.0:
		_idle_offset_rpm=0.0
		_idle_envelope=0.0
		return
	# Real speed includes lateral motion; a sideways slide is not idle.
	# Fade before the drivetrain loads or while the settled RPM is returning.
	var target:float=(1.0-smoothstep(.025,.16,clampf(throttle,0.0,1.0)))* \
		(1.0-smoothstep(.12,1.4,absf(motion_speed)))* \
		(1.0-smoothstep(25.0,190.0,absf(rpm-config.idle_rpm)))
	var delta:=clampf(dt,0.0,.1)
	_idle_envelope=lerpf(_idle_envelope,target,1.0-exp(-delta*(8.0 if target>_idle_envelope else 18.0)))
	if target==0.0 and _idle_envelope<.0001:_idle_envelope=0.0
	var frequency:=1.8+clampf(config.audio_lope,0.0,1.0)*.65 if character=="muscle" else 1.35
	_idle_phase=fposmod(_idle_phase+TAU*frequency*delta,TAU)
	# Sum of zero-mean bounded periodic governor deviations, with the
	# second/third harmonics giving lopey engines their irregular cadence.
	var variation:=.72*sin(_idle_phase)+.20*sin(_idle_phase*2.0)+.08*sin(_idle_phase*3.0)
	_idle_offset_rpm=amplitude*_idle_envelope*variation

func reset(config: VehicleConfig) -> void:
	gear = 1
	rpm = config.idle_rpm
	_sampled_coupled_rpm=rpm
	shift_timer = 0.0
	last_reversing = false
	_idle_phase=0.0
	_idle_envelope=0.0
	_idle_offset_rpm=0.0
	_electric_stopped=idle_character(config)=="electric"

func shift(direction: int, config: VehicleConfig, auto_triggered := false) -> void:
	if shift_timer > 0.0:
		return
	var next := clampi(gear + direction, 1, config.gear_ratios.size())
	if next != gear:
		gear = next
		# Quick automatics keep manual shifts at their chosen duration.
		shift_timer = minf(config.shift_duration, config.auto_shift_duration) if auto_triggered else config.shift_duration
		shifted.emit(gear)

func update(dt: float, speed: float, throttle: float, reversing: bool, config: VehicleConfig, motion_speed: float=-1.0) -> float:
	# Selecting reverse or Drive from a near-stop is a range change, not a
	# long multi-gear shift. Never resume forward driving in 3rd/4th gear
	# after backing up, even if the driver previously stopped in high gear.
	if reversing != last_reversing:
		last_reversing = reversing
		if gear != 1:
			gear = 1
			shifted.emit(gear)
		shift_timer = 0.0
		rpm = maxf(config.idle_rpm, minf(rpm, config.idle_rpm + 450.0))
	shift_timer = maxf(0.0, shift_timer - dt)
	var ratio := config.reverse_ratio if reversing else config.gear_ratios[gear - 1]
	var coupled_rpm := absf(speed) / config.wheel_radius_m * ratio * config.final_drive * 60.0 / TAU
	if automatic and not reversing and shift_timer <= 0.0:
		if coupled_rpm > config.redline_rpm * 0.88 and gear < config.gear_ratios.size():
			shift(1, config, true)
		elif gear > 1 and coupled_rpm < config.redline_rpm * 0.36:
			shift(-1, config, true)
		# Apply the selected gear on this same simulation frame, not a
		# frame later; RPM and delivered torque agree with the selected gear.
		ratio = config.gear_ratios[gear - 1]
		coupled_rpm = absf(speed) / config.wheel_radius_m * ratio * config.final_drive * 60.0 / TAU
	var target_rpm := maxf(config.idle_rpm + throttle * 1300.0, coupled_rpm)
	rpm = lerpf(rpm, clampf(target_rpm, config.idle_rpm, config.redline_rpm),
		1.0 - exp(-22.0 * dt))
	_update_idle(dt,absf(speed) if motion_speed<0.0 else motion_speed,throttle,config)
	return ratio * config.final_drive
