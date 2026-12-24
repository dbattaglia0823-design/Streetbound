extends Control
## Purpose-built vehicle instrumentation. All readings come from actual vehicle
## physics; no fabricated oil/fuel/temperature data. Optional turbo models use
## the controller's modeled charge pressure.
const Imperial=preload("res://scripts/ui/imperial_units.gd")
const Style=preload("res://scripts/ui/racing_menu_style.gd")
# Compact digital cluster. Reserve the right corner for race entry/results.
const BASE_SIZE:=Vector2(438,157)
const SIZE:=Vector2(438,197)
const METER_SIZE:=Vector2(11,47)
const LOAD_METER_AT:=Vector2(308,57)
const THROTTLE_METER_AT:=Vector2(356,57)
const BRAKE_METER_AT:=Vector2(406,57)
const BACK:=Style.INK
const LIGHT:=Style.TEXT
const MUTED:=Style.MUTED
const CYAN:=Style.NITROUS
const MINT:=Style.POSITIVE
const GOLD:=Style.ACCENT
const ALERT:=Style.DANGER

var vehicle: VehicleController2D
var race: Node2D
var speed_label: Label
var speed_unit_label: Label
var rpm_label: Label
var gear_label: Label
var mode_label: Label
var model_label: Label
var boost_label: Label
var boost_value: Label
var throttle_value: Label
var brake_value: Label
var tire_value: Label
var surface_value: Label
var race_value: Label
var rpm_bar: ProgressBar
var nitrous_label: Label
var nitrous_fraction:=0.0
var _frame_style: StyleBoxFlat
var engine_label: Label
var fuel_label: Label
var engine_fraction := 1.0
var fuel_fraction := 1.0
var resources_available := false
var electric := false
var boost_visible := false
var boost_fraction := 0.0
var _speed_fraction := 0.0
var _rpm_fraction := 0.0
var _throttle_fraction := 0.0
var _brake_fraction := 0.0
var _tire_fraction := 0.0
var _speed_max_mph := 200.0
var _longitudinal_g := 0.0
var _last_speed_mps := 0.0
var _last_car_config: VehicleConfig
var _last_race_state := ""
var _animation_clock := 0.0
# Never invalidate theme/layout or submit an unchanged vector cluster at
# uncapped render rates. Actual telemetry, labels and smoothing stay live.
var _last_grip_color:=LIGHT
var _last_engine_color:=MINT
var _last_fuel_color:=MINT
var _last_meter_state:=PackedFloat64Array()
var meter_redraw_requests:=0

func _refresh_meters_if_changed()->void:
	var active_segments:=0
	for i in 18:
		if _rpm_fraction>float(i)/18.0:active_segments+=1
	var state:=PackedFloat64Array([size.x,size.y,active_segments,boost_fraction,
		1.0 if boost_visible else 0.0,_throttle_fraction,_brake_fraction,
		1.0 if nitrous_label.visible else 0.0,nitrous_fraction if nitrous_label.visible else 0.0,
		1.0 if resources_available else 0.0,engine_fraction if resources_available else 0.0,
		fuel_fraction if resources_available else 0.0])
	if state==_last_meter_state:return
	_last_meter_state=state
	meter_redraw_requests+=1
	queue_redraw()


func _ready() -> void:
	name = "LiveVehicleDashboard"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = BASE_SIZE
	_last_speed_mps = vehicle.longitudinal_speed
	_build_labels()
	_refresh_vehicle_configuration()
	get_viewport().size_changed.connect(_layout)
	_layout()
	_update_readouts(0.0)


func _label(value: String, at: Vector2, dimensions: Vector2,
		font_size: int, color: Color, alignment: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var node := Label.new()
	node.position = at
	# Use Godot's normal UI theme font. The emergency fallback font in
	# Godot 4.4 headless advertises a three-em minimum line height (34px
	# digits become 102px-high controls), causing real dashboard overlap.
	# Keep explicit per-label font size, but avoid forcing fallback metrics.
	node.add_theme_font_size_override("font_size",font_size)
	node.add_theme_color_override("font_color",color)
	node.autowrap_mode = TextServer.AUTOWRAP_OFF
	node.text = value
	node.horizontal_alignment = alignment
	node.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.clip_text = true
	node.custom_minimum_size = dimensions
	add_child(node)
	# Recompute from the final theme, then explicitly place the requested
	# rectangle; all dashboard regions rely on these tight layout bounds.
	node.reset_size()
	node.size = dimensions
	# Headless Godot 4.4 reports a three-em Label minimum height even
	# when the glyphs render at the requested font size. If the control
	# inflates, keep the visible text anchored to the authored top edge
	# rather than vertically centering it inside the oversized rectangle.
	if node.size.y > float(font_size) * 2.0:
		node.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	return node


func _build_labels() -> void:
	_label("DRIVE",Vector2(14,5),Vector2(95,20),11,GOLD)
	model_label=_label("VEHICLE",Vector2(140,5),Vector2(284,20),10,LIGHT,HORIZONTAL_ALIGNMENT_RIGHT)
	speed_label=_label("000",Vector2(12,45),Vector2(106,48),37,LIGHT,HORIZONTAL_ALIGNMENT_CENTER)
	speed_unit_label=_label("MPH",Vector2(12,99),Vector2(106,17),11,MUTED,HORIZONTAL_ALIGNMENT_CENTER)
	rpm_label=_label("0950",Vector2(126,50),Vector2(90,32),23,LIGHT,HORIZONTAL_ALIGNMENT_CENTER)
	_label("RPM",Vector2(126,85),Vector2(90,14),10,MUTED,HORIZONTAL_ALIGNMENT_CENTER)
	gear_label=_label("1",Vector2(222,45),Vector2(53,43),34,GOLD,HORIZONTAL_ALIGNMENT_CENTER)
	mode_label=_label("AUTO",Vector2(222,96),Vector2(53,15),10,MUTED,HORIZONTAL_ALIGNMENT_CENTER)
	boost_label=_label("LOAD",Vector2(285,39),Vector2(52,15),10,MUTED,HORIZONTAL_ALIGNMENT_CENTER)
	boost_value=_label("0%",Vector2(285,108),Vector2(52,17),10,LIGHT,HORIZONTAL_ALIGNMENT_CENTER)
	_label("THR",Vector2(340,39),Vector2(43,15),10,MUTED,HORIZONTAL_ALIGNMENT_CENTER)
	throttle_value=_label("0%",Vector2(340,108),Vector2(43,17),10,LIGHT,HORIZONTAL_ALIGNMENT_CENTER)
	_label("BRK",Vector2(387,39),Vector2(44,15),10,MUTED,HORIZONTAL_ALIGNMENT_CENTER)
	brake_value=_label("0%",Vector2(387,108),Vector2(44,17),10,LIGHT,HORIZONTAL_ALIGNMENT_CENTER)
	nitrous_label=_label("N2O",Vector2(126,105),Vector2(36,15),10,CYAN)
	nitrous_label.hide()
	surface_value=_label("GRIP 1.00",Vector2(12,135),Vector2(125,18),10,MUTED)
	tire_value=_label("SPIN 0% / SLIP 0°",Vector2(140,135),Vector2(132,18),10,LIGHT)
	race_value=_label("0.00 G",Vector2(276,135),Vector2(150,18),10,GOLD,HORIZONTAL_ALIGNMENT_RIGHT)
	engine_label=_label("ENGINE",Vector2(12,160),Vector2(204,19),11,MINT)
	engine_label.name="EngineHealth"
	fuel_label=_label("FUEL",Vector2(225,160),Vector2(201,19),11,MINT)
	fuel_label.name="FuelLevel"
	engine_label.hide()
	fuel_label.hide()
	# Compatibility readout retains the exact telemetry; visible segmented
	# rev strip is painted directly, avoiding duplicate controls.
	rpm_bar=ProgressBar.new()
	rpm_bar.name="RPMBar"
	rpm_bar.max_value=100.0
	rpm_bar.show_percentage=false
	rpm_bar.visible=false
	rpm_bar.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(rpm_bar)
	_frame_style=Style.surface(Style.INSTRUMENT,Style.EDGE,4)



func _layout_factor_for(viewport_size: Vector2) -> float:
	return maxf(0.05, minf(1.0, minf(
		(viewport_size.x - 32.0) / size.x,
		(viewport_size.y - 28.0) / size.y)))


func _layout() -> void:
	var viewport_size := get_viewport_rect().size
	var factor := _layout_factor_for(viewport_size)
	scale = Vector2.ONE * factor
	position = Vector2(16.0, maxf(8.0, viewport_size.y - size.y * factor - 12.0))

## Resource readings come exclusively from the single-player condition service.
func update_levels(engine: float, fuel: float, is_electric: bool = false, current_hp: int = 0, max_hp: int = 0) -> void:
	engine_fraction = clampf(engine,0.0,1.0)
	fuel_fraction = clampf(fuel,0.0,1.0)
	electric = is_electric
	if not resources_available:
		resources_available = true
		size = SIZE
		engine_label.show()
		fuel_label.show()
		_layout()
	engine_label.text = "ENGINE  %d / %d HP" % [current_hp,max_hp] if max_hp>0 else "ENGINE  %d%%" % roundi(engine_fraction*100.0)
	fuel_label.text = "%s  %d%%" % ["CHARGE" if electric else "FUEL",roundi(fuel_fraction*100.0)]
	var engine_color:=_condition_color(engine_fraction)
	var fuel_color:=_condition_color(fuel_fraction)
	if engine_color!=_last_engine_color:
		_last_engine_color=engine_color
		engine_label.add_theme_color_override("font_color",engine_color)
	if fuel_color!=_last_fuel_color:
		_last_fuel_color=fuel_color
		fuel_label.add_theme_color_override("font_color",fuel_color)
	_refresh_meters_if_changed()

func _condition_color(fraction: float) -> Color:
	return ALERT if fraction<=0.2 else (GOLD if fraction<=0.5 else MINT)

func _resource_meter(at: Vector2, fraction: float) -> void:
	var bounds := Rect2(at,Vector2(201,6))
	draw_rect(bounds,Style.TRACK)
	draw_rect(Rect2(at,Vector2(bounds.size.x*fraction,bounds.size.y)),_condition_color(fraction))

func _refresh_vehicle_configuration() -> void:
	if not is_instance_valid(vehicle) or vehicle.config == null:
		return
	_last_car_config = vehicle.config
	boost_visible = vehicle.config.boost_max_psi > 0.05
	# Scale the speed dial with the rated vehicle power, not current speed.
	_speed_max_mph = clampf(ceilf(sqrt(vehicle.config.engine_power_kw/130.0)*4.5)*20.0,
		140.0,360.0)
	boost_label.text = "BOOST" if boost_visible else "LOAD"
	_last_speed_mps = vehicle.longitudinal_speed
	_longitudinal_g = 0.0


func _process(dt: float) -> void:
	if not is_instance_valid(vehicle):
		return
	if vehicle.config != _last_car_config:
		_refresh_vehicle_configuration()
	_update_readouts(dt)


func _update_readouts(dt: float) -> void:
	if not is_instance_valid(vehicle) or vehicle.config == null:
		return
	_animation_clock += maxf(0.0,dt)
	var speed_mph := Imperial.speed_mph(vehicle.linear_velocity.length())
	var max_rpm := maxf(1.0,vehicle.config.redline_rpm)
	var target_speed := clampf(speed_mph/_speed_max_mph,0.0,1.0)
	var target_rpm := clampf(vehicle.transmission.running_rpm()/max_rpm,0.0,1.0)
	var smoothing := 1.0 - exp(-14.0*maxf(0.0,dt))
	if dt <= 0.0:
		smoothing = 1.0
	_speed_fraction = lerpf(_speed_fraction,target_speed,smoothing)
	_rpm_fraction = lerpf(_rpm_fraction,target_rpm,smoothing)
	_throttle_fraction = lerpf(_throttle_fraction,clampf(vehicle.throttle,0,1),smoothing)
	_brake_fraction = lerpf(_brake_fraction,clampf(vehicle.brake,0,1),smoothing)
	_tire_fraction = lerpf(_tire_fraction,clampf(vehicle.wheel_spin,0,1),smoothing)
	if dt > 0.001 and dt < 0.25:
		var sampled_g := (vehicle.longitudinal_speed-_last_speed_mps)/dt/9.80665
		_longitudinal_g = lerpf(_longitudinal_g,clampf(sampled_g,-3.0,3.0),
			1.0-exp(-5.0*dt))
	_last_speed_mps = vehicle.longitudinal_speed
	speed_label.text = "%03d" % maxi(0,roundi(speed_mph))
	speed_unit_label.text = "MPH"
	rpm_label.text = "%04d" % roundi(vehicle.transmission.running_rpm())
	gear_label.text = "R" if vehicle.reversing else str(vehicle.transmission.gear)
	mode_label.text = "AUTO" if vehicle.transmission.automatic else "MAN"
	rpm_bar.value = target_rpm * 100.0
	nitrous_label.visible=vehicle.config.nitrous_capacity_seconds>0.0
	nitrous_fraction=clampf(vehicle.nitrous_fuel_seconds/maxf(.001,vehicle.config.nitrous_capacity_seconds),0.0,1.0)
	var grip_color := LIGHT
	if vehicle.wheel_spin >= 0.18 or absf(rad_to_deg(vehicle.slip_angle)) >= 12.0:
		grip_color = ALERT
	elif vehicle.wheel_spin > 0.06:
		grip_color = GOLD
	tire_value.text = "SPIN %d%% / SLIP %.0f°" % [
		roundi(vehicle.wheel_spin*100.0),absf(rad_to_deg(vehicle.slip_angle))]
	if grip_color!=_last_grip_color:
		_last_grip_color=grip_color
		tire_value.add_theme_color_override("font_color",grip_color)
	surface_value.text = "GRIP %.2f / %s" % [
		vehicle.config.tire_grip*vehicle.surface_grip,
		["FWD","RWD","AWD"][clampi(int(vehicle.config.drivetrain),0,2)]]
	throttle_value.text = "%d%%" % roundi(vehicle.throttle*100.0)
	brake_value.text = "%d%%" % roundi(vehicle.brake*100.0)
	if boost_visible:
		var limit := maxf(0.1,vehicle.config.boost_max_psi)
		boost_fraction = clampf(vehicle.boost_psi/limit,0.0,1.0)
		boost_value.text = "%.1f PSI" % vehicle.boost_psi
	else:
		boost_fraction = clampf(vehicle.throttle,0.0,1.0)
		boost_value.text = "%d%%" % roundi(vehicle.throttle*100.0)
	var race_state := ""
	if is_instance_valid(race):
		race_state = str(race.state)
		if race_state == "running":
			race_value.text = "1/4 MILE   %.2f s   /   %.0f m" % [
				float(race.elapsed),maxf(0.0,float(race.progress_m))]
		elif race_state == "countdown":
			race_value.text = "RACE START   /   %d" % maxi(1,ceili(float(race.countdown)))
		elif race_state == "results":
			race_value.text = "FINISH   /   %.2f s" % float(race.elapsed)
		elif race_state == "aborted":
			race_value.text = "RUN INVALID"
		else:
			race_value.text = "%+.2f G   /   %s" % [
				_longitudinal_g,"HANDBRAKE" if vehicle.handbrake > 0.15 else "LIVE"]
	else:
		race_value.text = "%+.2f G   /   %s" % [
			_longitudinal_g,"HANDBRAKE" if vehicle.handbrake > 0.15 else "LIVE"]
	model_label.text = "RACE / LIVE" if race_state == "running" else \
		"%d HP  /  %d LB-FT" % [
			roundi(vehicle.config.engine_power_kw*1.34102),
			roundi(vehicle.config.engine_torque_nm*0.73756)]
	_refresh_meters_if_changed()


func _draw() -> void:
	if _frame_style==null:return
	draw_style_box(_frame_style,Rect2(Vector2.ZERO,size))
	draw_rect(Rect2(Vector2(0,0),Vector2(3,26)),GOLD)
	draw_line(Vector2(12,129),Vector2(426,129),Style.EDGE,1.0,true)
	# Segmented tachometer with a progressive redline band, native vector
	# drawing at every display scale. No per-frame StyleBox allocation.
	for i in 18:
		var lit:=_rpm_fraction>float(i)/18.0
		var tint:=ALERT if i>=16 else GOLD
		draw_rect(Rect2(Vector2(12+i*14.7,29),Vector2(11.7,8)),tint if lit else Style.TRACK)
	_vertical_meter(LOAD_METER_AT,boost_fraction,CYAN if boost_visible else MINT)
	_vertical_meter(THROTTLE_METER_AT,_throttle_fraction,MINT)
	_vertical_meter(BRAKE_METER_AT,_brake_fraction,GOLD)
	if nitrous_label.visible:
		draw_rect(Rect2(164,111,53,5),Style.TRACK)
		draw_rect(Rect2(164,111,53*nitrous_fraction,5),CYAN)
	if resources_available:
		draw_line(Vector2(12,156),Vector2(426,156),Style.EDGE,1.0,true)
		_resource_meter(Vector2(12,183),engine_fraction)
		_resource_meter(Vector2(225,183),fuel_fraction)



func _vertical_meter(at: Vector2, fraction: float, color: Color) -> void:
	draw_rect(Rect2(at,METER_SIZE),Style.TRACK,true)
	var fill_height := METER_SIZE.y * clampf(fraction,0.0,1.0)
	if fill_height > 0.01:
		draw_rect(Rect2(Vector2(at.x,at.y+METER_SIZE.y-fill_height),
			Vector2(METER_SIZE.x,fill_height)),color,true)
	draw_rect(Rect2(at,METER_SIZE),Style.EDGE,false,1.0)

