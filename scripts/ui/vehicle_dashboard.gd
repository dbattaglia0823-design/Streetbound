extends Control
## Purpose-built vehicle instrumentation. All readings come from actual vehicle
## physics; no fabricated oil/fuel/temperature data. Optional turbo models use
## the controller's modeled charge pressure.
const Imperial=preload("res://scripts/ui/imperial_units.gd")
const Style=preload("res://scripts/ui/racing_menu_style.gd")
# The primary cluster is deliberately fixed-height at desktop scale, with
# responsive per-viewport scaling and a separately requested telemetry panel.
const BASE_SIZE:=Vector2(250,116)
const SIZE:=Vector2(438,116)
const RPM_STRIP:=Rect2(12,80,231,11)
const AUX_ROW:=Rect2(12,-23,231,23)
const FUEL_CENTER:=Vector2(310,61)
const CONDITION_CENTER:=Vector2(397,61)
const RING_RADIUS:=36.0
const LIGHT:=Color("#fff5df")
const MUTED:=Color("#b9c1c7")
const CYAN:=Style.NITROUS
const GOLD:=Color("#ff8722")
const ALERT:=Style.DANGER
const TRACK:=Color("#444e58")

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
var nitrous_fraction:=0.0
var _backing: GradientTexture2D
var _detail_style: StyleBoxFlat
var diagnostics_panel: Panel
var diagnostics_text: Label
var diagnostic_resources: String = "RESOURCES UNAVAILABLE"
var diagnostics_requested:=false
var boost_meter_label: Label
var boost_meter: ProgressBar
var nitrous_meter_label: Label
var nitrous_meter: ProgressBar
var _auxiliary_mode:=-1
var _nitrous_burning:=false
var timing_flash: Label
var _speed_digits:=0
var engine_label: Label
var fuel_label: Label
var engine_fraction := 1.0
var fuel_fraction := 1.0
var resources_available := false
var electric := false
var boost_visible := false
var boost_fraction := 0.0
var _rpm_fraction := 0.0
var _longitudinal_g := 0.0
var _last_speed_mps := 0.0
var _last_car_config: VehicleConfig
# Never invalidate theme/layout or submit an unchanged vector cluster at
# uncapped render rates. Actual telemetry, labels and smoothing stay live.
var _last_grip_color:=LIGHT
var _last_meter_state:=PackedFloat64Array()
var meter_redraw_requests:=0

func _refresh_meters_if_changed()->void:
	var active_segments:=ceili(_rpm_fraction*12.0)
	var state:=PackedFloat64Array([size.x,size.y,active_segments,
		1.0 if resources_available else 0.0,
		roundi(engine_fraction*100.0) if resources_available else 0.0,
		roundi(fuel_fraction*100.0) if resources_available else 0.0,
		1.0 if electric else 0.0])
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
	node.add_theme_color_override("font_outline_color",Color(0.02,0.025,0.032,0.88))
	node.add_theme_constant_override("outline_size",2)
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
	# Use the game's standard upright sans-serif without shear or synthetic
	# emboldening. Hierarchy comes from size and color, not stylized digits.
	speed_label=_label("0",Vector2(12,1),Vector2(158,75),64,LIGHT)
	speed_unit_label=_label("MPH",Vector2(65,44),Vector2(58,26),20,LIGHT)
	gear_label=_label("1",Vector2(195,18),Vector2(52,49),43,GOLD,HORIZONTAL_ALIGNMENT_CENTER)
	rpm_label=_label("0 RPM",Vector2(12,92),Vector2(160,22),14,LIGHT)
	fuel_label=_label("—",FUEL_CENTER+Vector2(-35,4),Vector2(70,25),17,LIGHT,HORIZONTAL_ALIGNMENT_CENTER)
	fuel_label.name="FuelLevel"
	engine_label=_label("—",CONDITION_CENTER+Vector2(-35,4),Vector2(70,25),17,LIGHT,HORIZONTAL_ALIGNMENT_CENTER)
	engine_label.name="EngineHealth"
	engine_label.hide()
	fuel_label.hide()
	# Keep both physical boost gauges in the former transient flash row.
	# They use independent ProgressBars so charging doesn't redraw the
	# primary RPM/rings geometry or move any existing instrument.
	boost_meter_label=_label("BOOST",AUX_ROW.position,Vector2(44,21),12,LIGHT)
	boost_meter_label.name="BoostPressureLabel"
	boost_meter=_auxiliary_meter("BoostPressure",GOLD)
	nitrous_meter_label=_label("N2O",AUX_ROW.position,Vector2(62,21),12,CYAN)
	nitrous_meter_label.name="NitrousReserveLabel"
	nitrous_meter=_auxiliary_meter("NitrousReserve",CYAN)
	_layout_auxiliary(false,false)
	timing_flash=_label("",Vector2(12,-46),Vector2(250,23),13,LIGHT)
	timing_flash.hide()
	# Detailed instrumentation still updates from real physics, but remains
	# outside the everyday HUD; the explicit F8 request displays a compact card.
	model_label=_label("",Vector2.ZERO,Vector2(1,1),10,LIGHT)
	mode_label=_label("",Vector2.ZERO,Vector2(1,1),10,LIGHT)
	boost_label=_label("",Vector2.ZERO,Vector2(1,1),10,LIGHT)
	boost_value=_label("",Vector2.ZERO,Vector2(1,1),10,LIGHT)
	throttle_value=_label("",Vector2.ZERO,Vector2(1,1),10,LIGHT)
	brake_value=_label("",Vector2.ZERO,Vector2(1,1),10,LIGHT)
	tire_value=_label("",Vector2.ZERO,Vector2(1,1),10,LIGHT)
	surface_value=_label("",Vector2.ZERO,Vector2(1,1),10,LIGHT)
	race_value=_label("",Vector2.ZERO,Vector2(1,1),10,LIGHT)
	for detail in [model_label,mode_label,boost_label,boost_value,throttle_value,brake_value,tire_value,surface_value,race_value]:detail.hide()
	rpm_bar=ProgressBar.new()
	rpm_bar.name="RPMBar"
	rpm_bar.max_value=100.0
	rpm_bar.show_percentage=false
	rpm_bar.visible=false
	rpm_bar.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(rpm_bar)
	# A soft, transparent local contrast wash, rather than a card outline.
	var gradient:=Gradient.new()
	gradient.offsets=PackedFloat32Array([0.0,.54,.82,1.0])
	gradient.colors=PackedColorArray([Color(.02,.025,.03,.58),Color(.02,.025,.03,.45),Color(.02,.025,.03,.16),Color.TRANSPARENT])
	_backing=GradientTexture2D.new()
	_backing.gradient=gradient
	_backing.width=128
	_backing.height=48
	_backing.fill=GradientTexture2D.FILL_RADIAL
	_backing.fill_from=Vector2(.5,.52)
	_backing.fill_to=Vector2(1.0,.52)
	_detail_style=Style.surface(Color(0.045,0.057,0.071,0.94),Style.EDGE,6)
	diagnostics_panel=Panel.new()
	diagnostics_panel.name="OptionalVehicleTelemetry"
	diagnostics_panel.position=Vector2(0,-260)
	diagnostics_panel.size=Vector2(350,210)
	diagnostics_panel.mouse_filter=Control.MOUSE_FILTER_IGNORE
	diagnostics_panel.add_theme_stylebox_override("panel",_detail_style)
	add_child(diagnostics_panel)
	diagnostics_text=Label.new()
	diagnostics_text.position=Vector2(10,7)
	diagnostics_text.size=Vector2(330,196)
	diagnostics_text.add_theme_font_size_override("font_size",16)
	diagnostics_text.add_theme_color_override("font_color",LIGHT)
	diagnostics_text.mouse_filter=Control.MOUSE_FILTER_IGNORE
	diagnostics_panel.add_child(diagnostics_text)
	diagnostics_panel.hide()

func _auxiliary_meter(node_name:String,color:Color)->ProgressBar:
	var meter:=ProgressBar.new()
	meter.name=node_name
	meter.max_value=1.0
	meter.step=0.0
	meter.show_percentage=false
	meter.mouse_filter=Control.MOUSE_FILTER_IGNORE
	var track:=StyleBoxFlat.new()
	track.bg_color=Color("#343e48")
	track.border_color=Color("#87939c")
	track.set_border_width_all(1)
	track.set_corner_radius_all(3)
	track.set_content_margin_all(0)
	var fill:=StyleBoxFlat.new()
	fill.bg_color=color
	fill.set_corner_radius_all(3)
	fill.set_content_margin_all(0)
	meter.add_theme_stylebox_override("background",track)
	meter.add_theme_stylebox_override("fill",fill)
	add_child(meter)
	return meter

func _layout_auxiliary(has_boost:bool,has_nitrous:bool)->void:
	var mode:=(1 if has_boost else 0)+(2 if has_nitrous else 0)
	if mode==_auxiliary_mode:return
	_auxiliary_mode=mode
	boost_meter_label.visible=has_boost
	boost_meter.visible=has_boost
	nitrous_meter_label.visible=has_nitrous
	nitrous_meter.visible=has_nitrous
	boost_meter.position=Vector2(58,-15)
	boost_meter.size=Vector2(65 if has_nitrous else 185,9)
	var nx:=132.0 if has_boost else AUX_ROW.position.x
	nitrous_meter_label.position=Vector2(nx,AUX_ROW.position.y)
	nitrous_meter.position=Vector2(nx+64,-15)
	nitrous_meter.size=Vector2(AUX_ROW.end.x-nitrous_meter.position.x,9)

func set_diagnostics_requested(value: bool) -> void:
	diagnostics_requested=value
	_layout()

func _unhandled_key_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event is InputEventKey:return
	var key:=event as InputEventKey
	if key.pressed and not key.echo and (key.keycode==KEY_F8 or key.physical_keycode==KEY_F8):
		set_diagnostics_requested(not diagnostics_requested)
		get_viewport().set_input_as_handled()


func _layout_factor_for(viewport_size: Vector2) -> float:
	# Reference proportions are maintained in smaller/wider viewport halves.
	# A resource-less cluster is already only 250px wide; do not shrink
	# it again merely because it occupies one half of split screen.
	var preferred:=clampf(viewport_size.x/1150.0,0.69,1.0) if resources_available else 1.0
	return maxf(0.05,minf(preferred,minf((viewport_size.x-36.0)/size.x,(viewport_size.y-32.0)/size.y)))

func _layout() -> void:
	var viewport_size := get_viewport_rect().size
	var factor := _layout_factor_for(viewport_size)
	scale = Vector2.ONE * factor
	var inset := 24.0 if viewport_size.x>=1000.0 else 16.0
	position = Vector2(inset,maxf(8.0,viewport_size.y-size.y*factor-18.0))
	if is_instance_valid(diagnostics_panel):
		diagnostics_panel.visible=diagnostics_requested and position.y+diagnostics_panel.position.y*factor>=122.0 and position.x+diagnostics_panel.size.x*factor<=viewport_size.x-8.0
	_refresh_meters_if_changed()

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
	engine_label.text="%d%%"%roundi(engine_fraction*100.0)
	fuel_label.text="%d%%"%roundi(fuel_fraction*100.0)
	diagnostic_resources=("ENGINE %d / %d HP"%[current_hp,max_hp] if max_hp>0 else "ENGINE %s"%engine_label.text)+"  /  "+("CHARGE " if electric else "FUEL ")+fuel_label.text
	_refresh_meters_if_changed()

func _condition_color(fraction: float) -> Color:
	return ALERT if fraction<=0.2 else GOLD

func _refresh_vehicle_configuration() -> void:
	if not is_instance_valid(vehicle) or vehicle.config == null:
		return
	_last_car_config = vehicle.config
	boost_visible = vehicle.config.boost_max_psi > 0.05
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
	var speed_mph := Imperial.speed_mph(vehicle.linear_velocity.length())
	var max_rpm := maxf(1.0,vehicle.config.redline_rpm)
	var target_rpm := clampf(vehicle.transmission.running_rpm()/max_rpm,0.0,1.0)
	var smoothing := 1.0 - exp(-14.0*maxf(0.0,dt))
	if dt <= 0.0:
		smoothing = 1.0
	_rpm_fraction = lerpf(_rpm_fraction,target_rpm,smoothing)
	if dt > 0.001 and dt < 0.25:
		var sampled_g := (vehicle.longitudinal_speed-_last_speed_mps)/dt/9.80665
		_longitudinal_g = lerpf(_longitudinal_g,clampf(sampled_g,-3.0,3.0),
			1.0-exp(-5.0*dt))
	_last_speed_mps = vehicle.longitudinal_speed
	speed_label.text = str(maxi(0,roundi(speed_mph)))
	var digits:=speed_label.text.length()
	if digits!=_speed_digits:
		_speed_digits=digits
		var font_size:=64 if digits<=3 else maxi(24,roundi(192.0/digits))
		speed_label.add_theme_font_size_override("font_size",font_size)
		var digit_width:=minf(120.0,39.0*digits+3.0)
		speed_label.custom_minimum_size.x=digit_width
		speed_label.size.x=digit_width
		speed_unit_label.position.x=speed_label.position.x+digit_width+4.0
		speed_unit_label.custom_minimum_size.x=50.0
		speed_unit_label.size.x=50.0
	speed_unit_label.text = "MPH"
	rpm_label.text = "%d RPM" % roundi(vehicle.transmission.running_rpm())
	gear_label.text = "R" if vehicle.reversing else str(vehicle.transmission.gear)
	mode_label.text = "AUTO" if vehicle.transmission.automatic else "MAN"
	rpm_bar.value = target_rpm * 100.0
	var has_nitrous:=vehicle.config.nitrous_capacity_seconds>0.0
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
	# Upgrades can change the existing config resource in place.
	boost_visible=vehicle.config.boost_max_psi>0.05
	boost_label.text="BOOST" if boost_visible else "LOAD"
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
	_layout_auxiliary(boost_visible,has_nitrous)
	if boost_visible:boost_meter.value=boost_fraction
	if has_nitrous:
		nitrous_meter.value=nitrous_fraction
		var reserve_text:="N2O %d%%"%roundi(nitrous_fraction*100.0)
		if nitrous_meter_label.text!=reserve_text:nitrous_meter_label.text=reserve_text
	if _nitrous_burning!=vehicle.nitrous_active:
		_nitrous_burning=vehicle.nitrous_active
		nitrous_meter_label.add_theme_color_override("font_color",LIGHT if _nitrous_burning else CYAN)
		var fill:=nitrous_meter.get_theme_stylebox("fill") as StyleBoxFlat
		fill.bg_color=LIGHT if _nitrous_burning else CYAN
	timing_flash.text=race_value.text
	timing_flash.visible=race_state in ["running","countdown","results","aborted"]
	if diagnostics_panel.visible:
		diagnostics_text.text="TELEMETRY   /   F8 CLOSE\n%s  •  %s\n%s  /  %s\nTHR %s   BRK %s\n%s\n%s\n%s\n%s"%[model_label.text,mode_label.text,boost_label.text,boost_value.text,throttle_value.text,brake_value.text,surface_value.text,tire_value.text,diagnostic_resources,race_value.text]
	_refresh_meters_if_changed()


func _draw() -> void:
	if _backing==null:return
	draw_texture_rect(_backing,Rect2(Vector2.ZERO,size).grow(22.0),false)
	# Narrow separators and a slanted twelve-segment rev strip, no large dial.
	draw_line(Vector2(187,29),Vector2(187,65),Color(0.8,0.82,0.82,.70),1.4,true)
	var active:=ceili(_rpm_fraction*12.0)
	for i in 12:
		var x:=RPM_STRIP.position.x+i*18.55+3.0
		var y:=RPM_STRIP.position.y
		var tint:=ALERT if i>=11 else GOLD
		var color:=tint if i<active else TRACK
		if i==0:draw_circle(Vector2(x+2.5,y+5.5),5.5,color,true,-1.0,true)
		if i==11:draw_circle(Vector2(x+19.0,y+5.5),5.5,color,true,-1.0,true)
		draw_colored_polygon(PackedVector2Array([Vector2(x+4.9,y),Vector2(x+23.0,y),Vector2(x+18.1,y+11),Vector2(x,y+11)]),color)
	if resources_available:
		draw_line(Vector2(261,26),Vector2(261,94),Color(0.72,0.75,0.76,.54),1.2,true)
		_ring(FUEL_CENTER,fuel_fraction)
		_ring(CONDITION_CENTER,engine_fraction)
		if electric:_battery_icon(FUEL_CENTER+Vector2(0,-13))
		else:_pump_icon(FUEL_CENTER+Vector2(0,-13))
		_car_icon(CONDITION_CENTER+Vector2(0,-13))

func _ring(center:Vector2,fraction:float)->void:
	draw_arc(center,RING_RADIUS,-PI*.5,PI*1.5,64,TRACK,4.5,true)
	var displayed:=roundi(fraction*100.0)/100.0
	if displayed>0.0:
		draw_arc(center,RING_RADIUS,-PI*.5,-PI*.5+TAU*displayed,maxi(2,ceili(64*displayed)),_condition_color(displayed),4.5,true)

func _pump_icon(c:Vector2)->void:
	draw_rect(Rect2(c+Vector2(-10,-10),Vector2(13,17)),LIGHT,false,1.8)
	draw_rect(Rect2(c+Vector2(-8,-8),Vector2(9,6)),LIGHT,true)
	draw_line(c+Vector2(-12,8),c+Vector2(5,8),LIGHT,2.0,true)
	draw_polyline(PackedVector2Array([c+Vector2(3,-1),c+Vector2(7,-1),c+Vector2(7,5),c+Vector2(11,5),c+Vector2(11,-5),c+Vector2(7,-9)]),LIGHT,2.0,true)

func _battery_icon(c:Vector2)->void:
	draw_rect(Rect2(c+Vector2(-11,-7),Vector2(21,14)),LIGHT,false,2.0)
	draw_rect(Rect2(c+Vector2(10,-3),Vector2(3,6)),LIGHT)
	draw_colored_polygon(PackedVector2Array([c+Vector2(1,-5),c+Vector2(-5,1),c+Vector2(0,1),c+Vector2(-2,5),c+Vector2(6,-1),c+Vector2(1,-1)]),LIGHT)

func _car_icon(c:Vector2)->void:
	draw_polyline(PackedVector2Array([c+Vector2(-12,0),c+Vector2(-8,-7),c+Vector2(-5,-9),c+Vector2(5,-9),c+Vector2(8,-7),c+Vector2(12,0)]),LIGHT,2.0,true)
	draw_colored_polygon(PackedVector2Array([c+Vector2(-13,-1),c+Vector2(13,-1),c+Vector2(13,7),c+Vector2(-13,7)]),LIGHT)
	for side in [-1.0,1.0]:
		draw_rect(Rect2(c+Vector2(side*9-2,4),Vector2(4,6)),LIGHT)
		draw_rect(Rect2(c+Vector2(side*8-2,1),Vector2(4,2)),Color("#151a20"))
	draw_line(c+Vector2(-4,4),c+Vector2(4,4),Color("#151a20"),1.5,true)
