extends RefCounted
## Deterministic per-vehicle impact damage; independent from the physical collision solver.
## Repeated contact in one crash cannot consume the whole integrity bar.
const MPS_PER_MPH := 0.44704
const MIN_DAMAGING_IMPACT_MPS := 30.0 * MPS_PER_MPH
const FULL_IMPACT_DAMAGE_MPS := 75.0 * MPS_PER_MPH
# Preserve the previous severe-impact curve and cap above highway speeds.
const LEGACY_IMPACT_ORIGIN_MPS := 6.0
const IMPACT_COOLDOWN_SECONDS := 0.25
## Global collision damage tuning: vehicles take 30% of the former impact damage.
const IMPACT_DAMAGE_SCALE := 0.30
## Preserve the existing HP scale and pre-multiplier cap.
const DAMAGE_POINTS_PER_MPS := 36.0
const MAX_BASE_IMPACT_POINTS := 1300.0
## Keep normalized integrity for existing saves, repairs and smoke thresholds.
var integrity := 100.0
var max_health_points: int = 2000
const PLAYER_DAMAGE_COLOR := Color("#ff9d32")
const POLICE_DAMAGE_COLOR := Color("#ff4545")

func current_health_points() -> float:
	return clampf(integrity, 0.0, 100.0) * float(maxi(1, max_health_points)) / 100.0
## All gameplay thresholds use these normalized accessors, never raw HP.
func health_fraction() -> float:
	return clampf(current_health_points() / float(maxi(1, max_health_points)), 0.0, 1.0)

func health_percentage() -> float:
	return health_fraction() * 100.0

var last_impact_at := -INF

## Optional outgoing multiplier is an extension point for future impact upgrades.
## Stock collisions use 1.0; upgrades are not yet equipped or sold.
static func closing_speed(own_mps: Vector2, other_mps: Vector2, normal: Vector2) -> float:
	if not own_mps.is_finite() or not other_mps.is_finite() or not normal.is_finite() or normal.is_zero_approx():
		return 0.0
	return maxf(0.0, -(own_mps - other_mps).dot(normal.normalized()))

static func contact_velocity(collider: Object) -> Vector2:
	if not is_instance_valid(collider):
		return Vector2.ZERO
	if collider.has_method("collision_motion_velocity_mps"):
		return collider.call("collision_motion_velocity_mps")
	return Vector2.ZERO

func register_impact(closing_speed_mps: float, now_seconds: float, outgoing_multiplier: float = 1.0) -> float:
	if not is_finite(closing_speed_mps) or not is_finite(now_seconds) or not is_finite(outgoing_multiplier) or outgoing_multiplier <= 0.0:
		return 0.0
	if closing_speed_mps <= MIN_DAMAGING_IMPACT_MPS or now_seconds - last_impact_at < IMPACT_COOLDOWN_SECONDS:
		return 0.0
	var base_damage := minf(MAX_BASE_IMPACT_POINTS, (closing_speed_mps - LEGACY_IMPACT_ORIGIN_MPS) * DAMAGE_POINTS_PER_MPS)
	if base_damage <= 0.0:
		return 0.0
	var ramp := smoothstep(MIN_DAMAGING_IMPACT_MPS, FULL_IMPACT_DAMAGE_MPS, closing_speed_mps)
	var damage := roundf(base_damage * IMPACT_DAMAGE_SCALE * ramp * clampf(outgoing_multiplier, 0.0, 3.0))
	if damage <= 0.0:
		return 0.0
	last_impact_at = now_seconds
	var capacity := float(maxi(1, max_health_points))
	var remaining := current_health_points()
	var applied := minf(remaining, damage)
	integrity = maxf(0.0, remaining - applied) / capacity * 100.0
	return applied

## Engine health affects performance only in the critical last 20%.
## At 1% health the engine still produces roughly 81% of normal drive force;
## 0% remains a fully disabled vehicle for police/impound gameplay.
const POWER_LOSS_START_HEALTH := 20.0
const MAX_RUNNING_POWER_LOSS := 0.20

func drive_fraction(power_loss_factor: float = 1.0) -> float:
	var percent := health_percentage()
	if percent <= 0.0:
		return 0.0
	if percent >= POWER_LOSS_START_HEALTH:
		return 1.0
	return 1.0 - MAX_RUNNING_POWER_LOSS * clampf(power_loss_factor,0.5,1.0) * (
		(POWER_LOSS_START_HEALTH - percent) / POWER_LOSS_START_HEALTH)

func is_disabled() -> bool:
	return health_fraction() <= 0.0

func repair_cost() -> int:
	return ceili((100.0 - integrity) * 35.0)

func repair() -> void:
	integrity = 100.0
	last_impact_at = -INF

## World-anchored, screen-upright damage text. Reuse one overlay per vehicle.
## The existing impact cooldown bounds concurrent labels; each self-frees.
static func show_damage_number(vehicle: Node2D, points: float, police: bool = false, contact: Vector2 = Vector2.INF) -> Label:
	if not is_instance_valid(vehicle) or not vehicle.is_inside_tree() or points <= 0.0:
		return null
	var overlay := vehicle.get_node_or_null("DamageNumbers") as CanvasLayer
	if overlay == null:
		overlay = CanvasLayer.new()
		overlay.name = "DamageNumbers"
		overlay.layer = 3
		vehicle.add_child(overlay)
	var label := Label.new()
	label.text = "-%d" % maxi(1, roundi(points))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_color", POLICE_DAMAGE_COLOR if police else PLAYER_DAMAGE_COLOR)
	label.add_theme_color_override("font_outline_color", Color("#111719"))
	label.add_theme_constant_override("outline_size", 3)
	label.size = Vector2(70.0, 24.0)
	overlay.add_child(label)
	# Use a local contact offset so text stays anchored to the struck panel
	# rather than occupying the center of the car or the whole screen.
	var local_contact := vehicle.to_local(contact) if contact.is_finite() else Vector2(0.0, -38.0)
	var update := func(progress: float) -> void:
		if not is_instance_valid(vehicle) or not is_instance_valid(label):
			return
		label.position = vehicle.get_global_transform_with_canvas() * local_contact + Vector2(-35.0, -18.0 - 20.0 * progress)
		label.modulate.a = 0.90 * (1.0 - smoothstep(0.25, 1.0, progress))
	update.call(0.0)
	var tween := label.create_tween()
	tween.tween_method(update, 0.0, 1.0, 0.65)
	tween.tween_callback(label.queue_free)
	return label
