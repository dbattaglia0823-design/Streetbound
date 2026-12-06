extends Control
## Lightweight edge-of-screen awareness for traffic, racing opponents and
## local multiplayer. Positions are computed from the *actual* viewport's
## camera canvas transform, so zoom, follow rotation and split views work.
## This is an informational HUD only: it never modifies vehicle movement.
const PPM := 20.0
const MAX_RANGE_M := 228.60  # 750 ft at 100 mph and faster
const MIN_SPEED_RANGE_M := 106.68  # 350 ft just above 40 mph
const FULL_RANGE_SPEED_MPH := 100.0
const MIN_RANGE_M := 8.0
const MIN_CLOSING_MPS := 1.25
const MPS_TO_MPH := 2.2369362920544
const MIN_PLAYER_SPEED_MPH := 40.0
## A 270-degree forward/side sweep: up to 135 degrees left or right.
## Exclude only the 90-degree sector directly behind the driver. The closing
## speed check still rejects traffic heading away, even in the widened area.
const FORWARD_DOT := -0.7071067811865476
const MAX_MARKERS := 3
const REFRESH_SECONDS := 0.10
# Once a tracked vehicle enters view, let its edge chip fade out smoothly.
# Faster player speeds need a shorter reminder because the car passes sooner.
const MAX_ONSCREEN_HOLD_S := 3.0
const MIN_ONSCREEN_HOLD_S := 1.3
const FORECAST_STEP_S := .25
const FORECAST_STEPS := 24
const MAX_FORECAST_YAW := .65
const VISIBLE_MARGIN_PX := 45.0
const EDGE_MARGIN := Vector2(58.0, 76.0)
# Measure each distance caption instead of reserving a fixed-width box.
const CHIP_FONT_SIZE := 10
const CHIP_PAD_X := 3.0
const CHIP_PAD_Y := 1.5
const CHIP_ARROW_RADIUS := 4.5
const CHIP_ARROW_GAP := 2.5
const CHIP_MAX_SIZE := Vector2(70.0, 19.0)
const INK := Color("#ff646b")
const ARROW := Color("#afb3b7")
const BACKGROUND := Color(.15,.16,.17,.40)
const OUTLINE := Color(.55,.56,.58,.44)

var player: VehicleController2D
var camera: Camera2D
var traffic: Node
var markers: Array[Dictionary] = []
var _clock := 0.0
var _cached_font: Font
var _cached_chip_scale := 1.0


func _ready() -> void:
	name = "OffscreenVehicleAwareness"
	add_to_group("streetbound_vehicle_awareness")
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	set_process(true)


static func player_is_fast_enough(velocity_mps: Vector2) -> bool:
	# The vehicle physics use meters/second, while the HUD shows mph.
	return velocity_mps.length() * MPS_TO_MPH > MIN_PLAYER_SPEED_MPH


static func detection_range_m(player_velocity_mps: Vector2) -> float:
	# At just above 40 mph warn within 350 ft; grow to 750 ft at 100 mph. The separate speed gate
	# prevents any warning at 40 mph or below.
	var speed_mph := player_velocity_mps.length() * MPS_TO_MPH
	var fraction := clampf((speed_mph - MIN_PLAYER_SPEED_MPH) /
		(FULL_RANGE_SPEED_MPH - MIN_PLAYER_SPEED_MPH), 0.0, 1.0)
	return lerpf(MIN_SPEED_RANGE_M, MAX_RANGE_M, fraction)


static func onscreen_hold_seconds(player_velocity_mps: Vector2) -> float:
	# Same 40–100 mph envelope as detection distance: 3 seconds at 40 mph,
	# 2.15 seconds at 70 mph, 1.3 seconds at 100 mph and beyond.
	var speed_mph := player_velocity_mps.length() * MPS_TO_MPH
	var fraction := clampf((speed_mph - MIN_PLAYER_SPEED_MPH) /
		(FULL_RANGE_SPEED_MPH - MIN_PLAYER_SPEED_MPH), 0.0, 1.0)
	return lerpf(MAX_ONSCREEN_HOLD_S, MIN_ONSCREEN_HOLD_S, fraction)


## Integrate the direction of travel (not the sprite's heading) in metres.
## Decay the turn rate so a brief steering input doesn't predict endless circles.
static func forecast_path(velocity_mps: Vector2, yaw_rad_s: float) -> PackedVector2Array:
	var points:=PackedVector2Array([Vector2.ZERO])
	var motion:=velocity_mps
	var yaw:=clampf(yaw_rad_s,-MAX_FORECAST_YAW,MAX_FORECAST_YAW)
	var turn:=0.0
	var position_m:=Vector2.ZERO
	for i in range(FORECAST_STEPS):
		var time:=float(i)*FORECAST_STEP_S
		var step_yaw:=clampf(yaw*exp(-time/1.7)*FORECAST_STEP_S,-1.65-turn,1.65-turn)
		position_m+=motion.rotated(step_yaw*.5)*FORECAST_STEP_S
		motion=motion.rotated(step_yaw)
		turn+=step_yaw
		points.append(position_m)
	return points


static func approach_info(player_position: Vector2, player_velocity: Vector2,
		forward: Vector2, other_position: Vector2,
		other_velocity: Vector2, yaw_rad_s: float=0.0,
		path: PackedVector2Array=PackedVector2Array()) -> Dictionary:
	if not player_is_fast_enough(player_velocity):
		return {}
	var delta_m := (other_position - player_position)/PPM
	var distance_m := delta_m.length()
	if distance_m < MIN_RANGE_M or distance_m > detection_range_m(player_velocity):
		return {}
	var direction := delta_m.normalized()
	var closing := (player_velocity - other_velocity).dot(direction)
	# Compare both vehicles at the same future instant, rather than warning
	# merely because another vehicle is near the projected road.
	var projected:=path if path.size()==FORECAST_STEPS+1 else forecast_path(player_velocity,yaw_rad_s)
	var relative_before:=delta_m
	var nearest:=distance_m
	var intercept_time:=INF
	for i in range(1,projected.size()):
		var time:=float(i)*FORECAST_STEP_S
		var relative_after:=delta_m+other_velocity*time-projected[i]
		var segment:=relative_after-relative_before
		var fraction:=clampf(-relative_before.dot(segment)/maxf(.00001,segment.length_squared()),0.0,1.0)
		var separation:=relative_before.lerp(relative_after,fraction).length()
		nearest=minf(nearest,separation)
		# Modest uncertainty increases with time, never a map-wide cone.
		var corridor:=lerpf(5.0,12.0,time/(FORECAST_STEPS*FORECAST_STEP_S))
		if separation<=corridor and separation<distance_m-1.0 and intercept_time==INF:
			intercept_time=(float(i-1)+fraction)*FORECAST_STEP_S
		relative_before=relative_after
	var heading:=forward.normalized()
	var predicted:=intercept_time<INF and (direction.dot(heading)>=FORWARD_DOT or absf(yaw_rad_s)>.10)
	var turn_active:=absf(yaw_rad_s)>.10
	var broad_approach:=direction.dot(heading)>=FORWARD_DOT and closing>=MIN_CLOSING_MPS
	if turn_active:
		var future_heading: Vector2=(projected[mini(8,projected.size()-1)]-projected[0]).normalized()
		# Retain urgent close approaches, but stop warning about distant
		# straight-ahead traffic when the driver is turning away from it.
		broad_approach=broad_approach and (direction.dot(future_heading)>.90 or distance_m/maxf(closing,.01)<1.5)
	if not predicted and not broad_approach:return {}
	return {"distance_m":distance_m,"closing_mps":closing,
		"predicted":predicted,"intercept_s":intercept_time,"closest_m":nearest}


func _forecast_yaw() -> float:
	var yaw:=player.yaw_rate
	if player.config!=null:
		var steer_yaw:=player.linear_velocity.length()/maxf(player.config.wheelbase_m,1.4)*tan(player.steering)
		yaw=lerpf(yaw,clampf(steer_yaw,-MAX_FORECAST_YAW,MAX_FORECAST_YAW),.25)
	return clampf(yaw,-MAX_FORECAST_YAW,MAX_FORECAST_YAW)


static func is_on_screen(point: Vector2, view_size: Vector2,
		margin: float = VISIBLE_MARGIN_PX) -> bool:
	return Rect2(-Vector2.ONE * margin,
		view_size + Vector2.ONE * margin * 2.0).has_point(point)


static func edge_position(from_screen: Vector2, toward_screen: Vector2,
		view_size: Vector2, margin: Vector2 = EDGE_MARGIN) -> Vector2:
	# Ray/rectangle intersection gives a bearing-accurate edge marker. Clamp
	# the origin first because speed-follow cameras can lead far ahead.
	var low := Vector2(minf(margin.x,view_size.x*0.25),
		minf(margin.y,view_size.y*0.25))
	var high := view_size - low
	var origin := Vector2(clampf(from_screen.x,low.x,high.x),
		clampf(from_screen.y,low.y,high.y))
	var delta := toward_screen - from_screen
	if delta.length_squared() < 0.001:
		return origin
	var scale := INF
	if delta.x > 0.0001:
		scale = minf(scale,(high.x-origin.x)/delta.x)
	elif delta.x < -0.0001:
		scale = minf(scale,(low.x-origin.x)/delta.x)
	if delta.y > 0.0001:
		scale = minf(scale,(high.y-origin.y)/delta.y)
	elif delta.y < -0.0001:
		scale = minf(scale,(low.y-origin.y)/delta.y)
	return Vector2(
		clampf(origin.x+delta.x*maxf(0.0,scale),low.x,high.x),
		clampf(origin.y+delta.y*maxf(0.0,scale),low.y,high.y))


static func distance_caption(distance_m: float, _rival: bool = false) -> String:
	# Show only the distance, rounded to individual feet for live updates.
	return "%d FT" % roundi(maxf(0.0,distance_m)*3.28084)


## Font measurement uses the very same font and size as the draw call.
## The arrow fits within its radius at every rotation.
static func natural_chip_size(font: Font, caption: String) -> Vector2:
	var text_width := ceilf(font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, CHIP_FONT_SIZE).x)
	var text_height := ceilf(font.get_height(CHIP_FONT_SIZE))
	return Vector2(
		CHIP_PAD_X * 2.0 + CHIP_ARROW_RADIUS * 2.0 + CHIP_ARROW_GAP + text_width,
		CHIP_PAD_Y * 2.0 + maxf(CHIP_ARROW_RADIUS * 2.0, text_height))


## One uniform scale per font keeps the warning compact on both Godot 4.4
## and 4.6 without clipping glyphs or making shorter captions change font size.
static func chip_scale(font: Font) -> float:
	var widest := Vector2.ZERO
	for caption in ["000 FT", "111 FT", "222 FT", "333 FT", "444 FT",
			"555 FT", "666 FT", "777 FT", "888 FT", "999 FT"]:
		var measured := natural_chip_size(font,caption)
		widest.x = maxf(widest.x, measured.x)
		widest.y = maxf(widest.y, measured.y)
	return minf(1.0, minf(CHIP_MAX_SIZE.x / maxf(1.0,widest.x),
		CHIP_MAX_SIZE.y / maxf(1.0,widest.y)))


static func chip_size(font: Font, caption: String) -> Vector2:
	return natural_chip_size(font,caption) * chip_scale(font)


func _process(dt: float) -> void:
	# Stop warnings immediately when slowing to 40 mph or below instead of
	# leaving a stale chip visible until the next traffic discovery scan.
	if get_tree().paused or not is_instance_valid(player) or \
			not player_is_fast_enough(player.linear_velocity):
		# Recheck traffic immediately upon returning above 40 mph or unpausing.
		_clock = 0.0
		if not markers.is_empty():
			markers.clear()
			queue_redraw()
		return
	# Update active targets and countdowns every frame; a discovery scan must
	# not reset the hold timer of an already-visible vehicle.
	_update_live_markers(dt)
	_clock -= dt
	if _clock <= 0.0:
		# Discover new traffic at 100 ms intervals, but retain live markers.
		_clock = REFRESH_SECONDS
		refresh_markers()


## Build once per discovery scan, rather than walking the entire agent
## list for every candidate. The live update still reads current speeds.
func _traffic_index() -> Dictionary:
	var result: Dictionary={}
	if is_instance_valid(traffic):
		var agents: Variant=traffic.get("agents")
		if agents is Array:
			for item in agents:
				if item is Dictionary:
					var node: Node2D=item.get("node") as Node2D
					if is_instance_valid(node):result[node.get_instance_id()]=item
	return result

func _traffic_velocity(node: Node2D,index: Dictionary={},indexed: bool=false) -> Vector2:
	# TrafficFlow moves collidable CharacterBody2Ds using move_and_collide,
	# not CharacterBody2D.velocity. Use its actual agent speed (px/s).
	if indexed and index.has(node.get_instance_id()):
		if bool(node.get("recovering")):return Vector2.ZERO
		return Vector2.UP.rotated(node.global_rotation)*float(index[node.get_instance_id()].get("speed",0.0))/PPM
	if not indexed and is_instance_valid(traffic):
		var agents: Variant = traffic.get("agents")
		if agents is Array:
			for item in agents:
				if item is Dictionary and item.get("node") == node:
					if bool(node.get("recovering")):
						return Vector2.ZERO
					return Vector2.UP.rotated(node.global_rotation) * \
						float(item.get("speed",0.0)) / PPM
	if node is VehicleController2D:
		return (node as VehicleController2D).linear_velocity
	if node is CharacterBody2D:
		return (node as CharacterBody2D).velocity / PPM
	return Vector2.ZERO


func refresh_markers() -> void:
	if not is_instance_valid(player) or not is_instance_valid(camera) or \
			get_tree().paused or not player.is_inside_tree() or \
			not player_is_fast_enough(player.linear_velocity):
		markers.clear()
		queue_redraw()
		return
	var view: Viewport = camera.get_viewport()
	if view == null or view != get_viewport() or not camera.is_current():
		markers.clear()
		queue_redraw()
		return
	var size_px := view.get_visible_rect().size
	if size_px.x < 220.0 or size_px.y < 180.0:
		markers.clear()
		queue_redraw()
		return
	# Preserve previously detected targets through refreshes, including ones
	# now inside the view whose short fade-out has not yet expired.
	_update_live_markers(0.0)
	var canvas_transform := view.get_canvas_transform()
	var player_screen: Vector2 = canvas_transform * player.global_position
	var forward := Vector2.UP.rotated(player.global_rotation)
	if player.linear_velocity.length_squared() >= 9.0:
		forward = player.linear_velocity.normalized()
	var yaw:=_forecast_yaw()
	var forecast:=forecast_path(player.linear_velocity,yaw)
	var matches: Array[Dictionary] = markers.duplicate()
	var seen := {}
	var traffic_index:=_traffic_index()
	var range_sq:=pow(detection_range_m(player.linear_velocity)*PPM,2)
	var minimum_sq:=pow(MIN_RANGE_M*PPM,2)
	for previous in matches:
		var tracked: Node2D = previous.get("target") as Node2D
		if is_instance_valid(tracked):
			seen[tracked.get_instance_id()] = true
	for group_name in ["traffic_vehicle","race_opponent","local_multiplayer_vehicle"]:
		for raw in get_tree().get_nodes_in_group(group_name):
			if not raw is Node2D:
				continue
			var target := raw as Node2D
			if target == player or not is_instance_valid(target) or \
					target.is_queued_for_deletion() or not target.is_visible_in_tree():
				continue
			var key := target.get_instance_id()
			if seen.has(key):
				continue
			seen[key] = true
			var distance_sq:=player.global_position.distance_squared_to(target.global_position)
			if distance_sq<minimum_sq or distance_sq>range_sq:continue
			var target_screen: Vector2 = canvas_transform * target.global_position
			if is_on_screen(target_screen,size_px):continue
			var info := approach_info(player.global_position,
				player.linear_velocity,forward,target.global_position,
				_traffic_velocity(target,traffic_index,true),yaw,forecast)
			if info.is_empty():continue
			var rival: bool = str(group_name) != "traffic_vehicle"
			matches.append({
				"position":edge_position(player_screen,target_screen,size_px),
				"direction":(target_screen-player_screen).normalized(),
				"distance_m":float(info.distance_m),
				"closing_mps":float(info.closing_mps),
				"predicted":bool(info.predicted),
				"intercept_s":float(info.intercept_s),
				"rival":rival,
				"target":target
			})
	# Active offscreen hazards take priority over on-screen fading reminders
	# when all three available marker slots are occupied.
	matches.sort_custom(func(a: Dictionary,b: Dictionary) -> bool:
		var a_holding := bool(a.get("onscreen_hold", false))
		var b_holding := bool(b.get("onscreen_hold", false))
		if a_holding != b_holding:
			return not a_holding
		var ap: bool=bool(a.get("predicted",false))
		var bp: bool=bool(b.get("predicted",false))
		if ap!=bp:return ap
		if ap and not is_equal_approx(float(a.get("intercept_s",INF)),float(b.get("intercept_s",INF))):return float(a.intercept_s)<float(b.intercept_s)
		return float(a.distance_m) < float(b.distance_m))
	markers.clear()
	for entry in matches:
		if markers.size() >= MAX_MARKERS:
			break
		var at: Vector2 = entry.position
		for placed in markers:
			if at.distance_to(placed.position) < 48.0:
				at.y = clampf(at.y + (48.0 if at.y < size_px.y*0.5 else -48.0),
					minf(EDGE_MARGIN.y,size_px.y*0.25),
					maxf(size_px.y*0.75,size_px.y-EDGE_MARGIN.y))
		entry.position = at
		markers.append(entry)
	queue_redraw()


func _update_live_markers(dt: float = 0.0) -> void:
	if markers.is_empty():
		return
	if not is_instance_valid(player) or not is_instance_valid(camera) or \
			not player.is_inside_tree() or \
			not player_is_fast_enough(player.linear_velocity):
		markers.clear()
		queue_redraw()
		return
	var view: Viewport = camera.get_viewport()
	if view == null or view != get_viewport() or not camera.is_current():
		markers.clear()
		queue_redraw()
		return
	var size_px := view.get_visible_rect().size
	var canvas_transform := view.get_canvas_transform()
	var player_screen: Vector2 = canvas_transform * player.global_position
	var forward := Vector2.UP.rotated(player.global_rotation)
	if player.linear_velocity.length_squared() >= 9.0:
		forward = player.linear_velocity.normalized()
	var yaw:=_forecast_yaw()
	var forecast:=forecast_path(player.linear_velocity,yaw)
	var updated: Array[Dictionary] = []
	for entry in markers:
		var target: Node2D = entry.get("target") as Node2D
		if not is_instance_valid(target) or target.is_queued_for_deletion() or \
				not target.is_visible_in_tree():
			continue
		# A race that ends can remove an opponent from its tracked group while
		# the vehicle node still exists; do not preserve that stale warning.
		if not (target.is_in_group("traffic_vehicle") or \
				target.is_in_group("race_opponent") or \
				target.is_in_group("local_multiplayer_vehicle")):
			continue
		var delta := target.global_position - player.global_position
		var distance_m := delta.length() / PPM
		# A car outside the speed-adaptive warning range is no longer nearby,
		# even if it had started an on-screen transition.
		if distance_m > detection_range_m(player.linear_velocity):
			continue
		var target_screen: Vector2 = canvas_transform * target.global_position
		# Start the grace period on true viewport entry, not the 45px
		# near-edge margin used to suppress acquisition of new warnings.
		var onscreen := is_on_screen(target_screen,size_px,0.0)
		var live_entry: Dictionary = entry.duplicate()
		# Opponents can change group when a race starts or ends, even while
		# the same object is being tracked across discovery passes.
		live_entry.rival = not target.is_in_group("traffic_vehicle")
		live_entry.distance_m = distance_m
		live_entry.direction = (target_screen-player_screen).normalized()
		if onscreen:
			# Only a previously tracked offscreen vehicle may start a hold.
			# Keep the chip at the edge instead of covering the now-visible car.
			if not bool(entry.get("onscreen_hold",false)):
				var hold_seconds := onscreen_hold_seconds(player.linear_velocity)
				live_entry.onscreen_hold = true
				live_entry.hold_elapsed_s = 0.0
				live_entry.hold_remaining_s = hold_seconds
				live_entry.hold_total_s = hold_seconds
			else:
				# Measure time since entry, not since the last 100 ms scan.
				# Acceleration shortens the allowed *total* duration; braking
				# cannot increase an already-started hold.
				var elapsed := float(entry.get("hold_elapsed_s",0.0)) + dt
				var total := minf(float(entry.get("hold_total_s",MAX_ONSCREEN_HOLD_S)),
					onscreen_hold_seconds(player.linear_velocity))
				live_entry.hold_elapsed_s = elapsed
				live_entry.hold_total_s = total
				live_entry.hold_remaining_s = total - elapsed
			if float(live_entry.hold_remaining_s) <= 0.0:
				continue
		else:
			# Once outside view again, restore ordinary closing-traffic rules.
			var info := approach_info(player.global_position,
				player.linear_velocity,forward,target.global_position,
				_traffic_velocity(target),yaw,forecast)
			if info.is_empty():
				continue
			live_entry.onscreen_hold = false
			live_entry.hold_elapsed_s = 0.0
			live_entry.hold_remaining_s = 0.0
			live_entry.closing_mps = float(info.closing_mps)
			live_entry.predicted=bool(info.predicted)
			live_entry.intercept_s=float(info.intercept_s)
			var at := edge_position(player_screen,target_screen,size_px)
			for placed in updated:
				if at.distance_to(placed.position) < 48.0:
					at.y = clampf(at.y + (48.0 if at.y < size_px.y*0.5 else -48.0),
						minf(EDGE_MARGIN.y,size_px.y*0.25),
						maxf(size_px.y*0.75,size_px.y-EDGE_MARGIN.y))
			live_entry.position = at
		updated.append(live_entry)
	markers = updated
	queue_redraw()


func _draw() -> void:
	if markers.is_empty() or get_tree().paused:
		return
	var font: Font = ThemeDB.fallback_font
	if _cached_font!=font:
		_cached_font=font
		_cached_chip_scale=chip_scale(font)
	var scale_factor:=_cached_chip_scale
	for entry in markers:
		var position: Vector2 = entry.position
		var color:=ARROW
		var opacity := 1.0
		if bool(entry.get("onscreen_hold",false)):
			opacity = smoothstep(0.0,.65,float(entry.get("hold_remaining_s",0.0)))
		color.a *= opacity
		var caption := distance_caption(
			float(entry.distance_m),bool(entry.rival))
		var dimensions := natural_chip_size(font,caption)
		draw_set_transform(position.round(),0.0,Vector2.ONE * scale_factor)
		var bounds := Rect2(-dimensions * 0.5,dimensions)
		var background:=BACKGROUND
		background.a*=opacity
		var outline:=OUTLINE
		outline.a*=opacity
		draw_rect(bounds,background,true)
		draw_rect(bounds,outline,false,1.0)
		var center_y := bounds.get_center().y
		var tip := Vector2(bounds.position.x + CHIP_PAD_X + CHIP_ARROW_RADIUS,center_y)
		var angle: float = (entry.direction as Vector2).angle() + PI*0.5
		var triangle := PackedVector2Array([
			tip+Vector2(0.0,-CHIP_ARROW_RADIUS).rotated(angle),
			tip+Vector2(-3.0,3.2).rotated(angle),
			tip+Vector2(3.0,3.2).rotated(angle)])
		draw_colored_polygon(triangle,color)
		var ink := INK
		ink.a *= opacity
		var text_x := bounds.position.x + CHIP_PAD_X + CHIP_ARROW_RADIUS * 2.0 + CHIP_ARROW_GAP
		var baseline := center_y - font.get_height(CHIP_FONT_SIZE) * 0.5 + font.get_ascent(CHIP_FONT_SIZE)
		draw_string(font,Vector2(text_x,baseline),
			caption,HORIZONTAL_ALIGNMENT_LEFT,-1,CHIP_FONT_SIZE,ink)
	draw_set_transform(Vector2.ZERO)
