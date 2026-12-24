extends CanvasLayer
const DashboardScript = preload("res://scripts/ui/vehicle_dashboard.gd")
const Style=preload("res://scripts/ui/racing_menu_style.gd")
const CareerHUD=preload("res://scripts/ui/driver_car_progress_hud.gd")
var economy:VehicleOwnership
var career_hud:PanelContainer
var vehicle: VehicleController2D
var race: Node2D
var dashboard: Control
var environment_title := "DRIVING LAB / PROTOTYPE 01"
var camera: Camera2D
var speed_label: Label
var speed_unit_label: Label
var gear_label: Label
var rpm_bar: ProgressBar
var status_host: VBoxContainer
var drift_card: PanelContainer
var drift_label: Label
var drift_grip: ProgressBar
var _feedback_clock := 0.0
var _recovery_timer := 0.0
var _was_slipping := false

## Presentation-only score, not a career reward or multiplayer authority.
## Signed actual slip drives transitions; input and assistance modes do not.
class DriftCombo:
	var points := 0.0
	var multiplier := 1
	var last_score := 0
	var display_time := 0.0
	var active_time := 0.0
	var gap := 0.0
	var direction := 0
	var candidate_time := 0.0

	func cancel() -> void:
		points = 0.0
		multiplier = 1
		active_time = 0.0
		gap = 0.0
		direction = 0
		candidate_time = 0.0
		last_score = 0
		display_time = 0.0

	func finish() -> void:
		last_score = roundi(points) if active_time >= 0.25 else 0
		display_time = 1.8 if last_score > 0 else 0.0
		points = 0.0
		multiplier = 1
		active_time = 0.0
		gap = 0.0
		direction = 0
		candidate_time = 0.0

	func step(dt: float, speed: float, slip: float, forward_speed: float, grounded_paved: bool) -> void:
		dt = clampf(dt, 0.0, 0.1)
		display_time = maxf(0.0, display_time - dt)
		var angle := absf(rad_to_deg(slip))
		if not grounded_paved or forward_speed < -1.0 or angle > 70.0:
			cancel()
			return
		var eligible := speed >= 8.0 and forward_speed >= 4.0 and angle >= 12.0
		if not eligible:
			candidate_time = 0.0
			if active_time > 0.0:
				gap += dt
				if gap >= 0.65:
					finish()
			return
		gap = 0.0
		display_time = 0.0
		active_time += dt
		var new_direction := 1 if slip > 0.0 else -1
		if direction == 0:
			direction = new_direction
		elif direction != new_direction:
			candidate_time += dt
			if candidate_time >= 0.18:
				direction = new_direction
				multiplier = mini(5, multiplier + 1)
				candidate_time = 0.0
		else:
			candidate_time = 0.0
		var angle_factor := smoothstep(12.0, 45.0, angle) * (1.0 - 0.5 * smoothstep(55.0, 70.0, angle))
		var speed_factor := lerpf(0.5, 2.0, smoothstep(8.0, 40.0, speed))
		points = minf(9999999.0, points + dt * 100.0 * angle_factor * speed_factor * multiplier)

var drift_combo := DriftCombo.new()

## Shared action cards use the dashboard palette and occupy only visible rows.
static func status_card(parent: Node, accent: Color) -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Style.INSTRUMENT
	style.border_color = accent.darkened(0.5)
	style.set_border_width_all(1)
	style.border_width_left = 3
	style.set_corner_radius_all(3)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 9
	style.content_margin_bottom = 9
	panel.add_theme_stylebox_override("panel",style)
	panel.custom_minimum_size.x = 300
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(panel)
	panel.hide()
	return panel

static func status_text(parent: Node, value: String, font_size: int, tint: Color) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size",font_size)
	label.add_theme_color_override("font_color",tint)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label

static func status_bar(parent: Node, tint: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.max_value = 100.0
	bar.show_percentage = false
	bar.custom_minimum_size.y = 7
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var track := StyleBoxFlat.new()
	track.bg_color = Style.TRACK
	track.set_corner_radius_all(3)
	var fill := StyleBoxFlat.new()
	fill.bg_color = tint
	fill.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("background",track)
	bar.add_theme_stylebox_override("fill",fill)
	parent.add_child(bar)
	return bar

func _ready() -> void:
	name = "DrivingHUD"
	status_host = VBoxContainer.new()
	status_host.name = "DynamicStatusStack"
	status_host.position = Vector2(16,16)
	status_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_host.add_theme_constant_override("separation",8)
	add_child(status_host)
	if is_instance_valid(economy):
		career_hud=CareerHUD.new()
		career_hud.economy=economy
		status_host.add_child(career_hud)
	get_viewport().size_changed.connect(_layout_status)
	_layout_status()
	dashboard = Control.new()
	dashboard.set_script(DashboardScript)
	dashboard.set("vehicle",vehicle)
	dashboard.set("race",race)
	add_child(dashboard)
	dashboard.set_process(false)
	speed_label = dashboard.get("speed_label") as Label
	speed_unit_label = dashboard.get("speed_unit_label") as Label
	gear_label = dashboard.get("gear_label") as Label
	rpm_bar = dashboard.get("rpm_bar") as ProgressBar
	drift_card = status_card(status_host, Color("#f6ad55"))
	drift_card.name = "DriftFeedback"
	var content := VBoxContainer.new()
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	drift_card.add_child(content)
	drift_label = status_text(content, "", 16, Color("#f6ad55"))
	drift_grip = status_bar(content, Color("#73d9b2"))
	if is_instance_valid(vehicle):
		vehicle.vehicle_reset.connect(_cancel_drift)
		vehicle.impacted.connect(_on_drift_impact)

func _layout_status() -> void:
	var viewport := get_viewport().get_visible_rect().size
	status_host.custom_minimum_size.x = 320
	status_host.reset_size()
	var factor := minf(1.0,maxf(0.35,(viewport.x-32.0)/750.0))
	status_host.scale = Vector2.ONE*factor

func on_vehicle_selected(_entry: Dictionary) -> void:
	# Dashboard reads the live configuration; the career summary reads the
	# same local economy that committed the equipped vehicle.
	if is_instance_valid(career_hud):career_hud.refresh()

func _process(dt: float) -> void:
	if is_instance_valid(dashboard):
		dashboard.call("_process",dt)
	_update_drift_feedback(dt)


func _cancel_drift() -> void:
	drift_combo.cancel()
	_recovery_timer = 0.0
	_was_slipping = false
	if is_instance_valid(drift_card):
		drift_card.hide()


func _on_drift_impact(strength: float) -> void:
	if strength >= 3.0:
		_cancel_drift()


func _update_drift_feedback(dt: float) -> void:
	if not is_instance_valid(vehicle) or not is_instance_valid(drift_card):
		return
	var paved := vehicle.surface in ["ASPHALT", "CONCRETE"] and not vehicle.is_airborne()
	var speed := vehicle.linear_velocity.length()
	drift_combo.step(dt, speed, vehicle.slip_angle, vehicle.longitudinal_speed, paved)
	var slip := vehicle.tire_feedback_strength() if paved else 0.0
	if not paved or speed < 3.0:
		_was_slipping = false
		_recovery_timer = 0.0
	elif slip >= 0.45:
		_was_slipping = true
		_recovery_timer = 0.0
	elif _was_slipping and slip <= 0.16:
		_was_slipping = false
		_recovery_timer = 0.85
	_recovery_timer = maxf(0.0, _recovery_timer - dt)
	if not vehicle.show_drift_feedback:
		drift_card.hide()
		return
	# Only touch label layout at 10 Hz, not on every rendered or physics frame.
	_feedback_clock += dt
	if _feedback_clock < 0.10:
		return
	_feedback_clock = 0.0
	var show_active := drift_combo.active_time >= 0.15 or slip >= 0.45
	drift_card.visible = show_active or drift_combo.display_time > 0.0 or _recovery_timer > 0.0
	if not drift_card.visible:
		return
	if drift_combo.active_time >= 0.15:
		drift_label.text = "DRIFT  %d°   %d PTS  ×%d" % [roundi(absf(rad_to_deg(vehicle.slip_angle))), roundi(drift_combo.points), drift_combo.multiplier]
	elif drift_combo.display_time > 0.0:
		drift_label.text = "DRIFT COMPLETE  +%d PTS" % drift_combo.last_score
	elif _recovery_timer > 0.0:
		drift_label.text = "TRACTION RECOVERED"
	else:
		drift_label.text = "TIRE SLIP"
	drift_grip.value = (1.0 - slip) * 100.0
