extends CharacterBody2D
## Collidable, recoverable traffic vehicles. The ten original top-down PNG
## alpha crops define physical footprints; three commercial slots display
## original clean vector art by default, preserving the same sizing.
## Player impacts can displace cars; TrafficFlow then returns them to a legal
## directional road lane rather than teleporting them to a fixed waypoint.
const PPM := 20.0
const POLICE_CATALOG_PATH := "res://data/police_vehicle_catalog.json"
static var _patrol_models: Array[Dictionary] = []
static var _patrol_catalog_loaded := false
const Locator=preload("res://scripts/world/asset_locator.gd")
const Elevation = preload("res://scripts/world/road_elevation.gd")
const DamageState = preload("res://scripts/vehicle/vehicle_damage.gd")
const Lights = preload("res://scripts/visual/vehicle_lights.gd")
const Slipstream = preload("res://scripts/visual/driving_slipstream.gd")
# Keep existing model slots stable for seeded parked cars and moving traffic.
const MODEL_PATHS := [
	"res://assets/Vehicles/Traffic Vehicles/Electric Traffic.png",
	"res://assets/Vehicles/Traffic Vehicles/Car1.png",
	"res://assets/Vehicles/Traffic Vehicles/Sedan.png",
	"res://assets/Vehicles/Traffic Vehicles/SportSUV.png",
	"res://assets/Vehicles/Traffic Vehicles/SUV.png",
	"res://assets/Vehicles/Traffic Vehicles/Minivan.png",
	"res://assets/Vehicles/Traffic Vehicles/Van.png",
	"res://assets/Vehicles/Traffic Vehicles/Taxi.png",
	"res://assets/Vehicles/Traffic Vehicles/Pickup Truck.png",
	"res://assets/Vehicles/Traffic Vehicles/Box Truck.png"
]
## Original commercial illustrations keep legacy slot/source geometry,
## while replacing only the displayed material. The explicit Skyline preview
## still wins when requested; unavailable artwork safely falls back to PNG.
const COMMERCIAL_ART := {
	6:"res://assets/traffic-original/van.svg",
	8:"res://assets/traffic-original/pickup.svg",
	9:"res://assets/traffic-original/box_truck.svg"
}
static var crop_cache: Dictionary = {}
## Shared once-per-model textures and alpha-trimmed rectangles. Used by both
## moving traffic and static parked cars; each chunk does not rescan PNG data.
static var art_cache: Dictionary = {}
var car_color := Color("718899") # Only used when artwork is unavailable.
var accent_color := Color("e4d5b9")
var model_index := 0
# Separate from civilian slots so parked-car seeding never produces police.
var patrol_model: Dictionary = {}
var patrol_damage: RefCounted
# Restore the pre-overhaul traffic artwork fit and scale its visible body
# by the same factors as the playable fleet. Preserve authored sprite aspect.
const TRAFFIC_SIZE_MULTIPLIER := 1.10 # Original pre-overhaul fit.
const BASE_LENGTH_PX := 76.0
const BASE_WIDTH_PX := 38.0
const Catalog = preload("res://scripts/vehicle/player_vehicle_catalog.gd")
var length_px := BASE_LENGTH_PX * TRAFFIC_SIZE_MULTIPLIER * Catalog.VEHICLE_OVERALL_SCALE
var width_px := BASE_WIDTH_PX * TRAFFIC_SIZE_MULTIPLIER * Catalog.VEHICLE_OVERALL_SCALE * Catalog.VEHICLE_X_SCALE
var recovering := false
var elevation_m := 0.0
var road_layer := 0
var _grade_world: Node2D
var _grade_road := -1
var recovery_velocity := Vector2.ZERO
# Actual forward road speed (m/s); drafting never relies on a traffic
# car's planned cruise speed when it's stopped in a queue or has crashed.
var motion_speed_mps := 0.0
var _motion_velocity_mps := Vector2.ZERO

func collision_motion_velocity_mps() -> Vector2:
	return _motion_velocity_mps
var impact_count := 0
var model_loaded := false
var brake_lights_on := false
var reverse_lights_on := false

static func model_count() -> int:
	return MODEL_PATHS.size()


static func patrol_models() -> Array[Dictionary]:
	if not _patrol_catalog_loaded:
		_patrol_catalog_loaded = true
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(POLICE_CATALOG_PATH))
		if parsed is Dictionary:
			for model in parsed.get("vehicles", []):
				if model is Dictionary and bool(model.get("ambient_patrol", false)) and not Locator.resolve(str(model.get("texture","")),"Texture2D").is_empty():
					_patrol_models.append(model)
	return _patrol_models.duplicate(true)


## Resolve the fixed civilian and configured patrol art caches before the
## loading screen leaves. First-use PNG decompression, alpha bounds scans
## and GPU image readback must not occur while a car spawns mid-physics tick.
static func prepare_spawn_art() -> void:
	for index in MODEL_PATHS.size():
		appearance_for(index)
	for model in patrol_models():
		patrol_appearance(model)


static func civilian_display_size_px(index: int) -> Vector2:
	var original := Vector2(BASE_WIDTH_PX,BASE_LENGTH_PX)*TRAFFIC_SIZE_MULTIPLIER
	var art := appearance_for(index)
	if not art.is_empty():
		var aspect: Vector2=art.aspect
		original=aspect*minf(original.x/aspect.x,original.y/aspect.y)
	return Catalog.scale_vehicle_footprint(original)


func _ready() -> void:
	var civilian_size: Vector2 = civilian_display_size_px(model_index)
	length_px=civilian_size.y
	width_px=civilian_size.x
	if not patrol_model.is_empty():
		var display_size := Catalog.display_size_px(patrol_model)
		length_px = display_size.y
		width_px = display_size.x
		add_to_group("police_patrol")
		patrol_damage=DamageState.new()
		patrol_damage.set("max_health_points",maxi(1,int(patrol_model.get("max_health_points",2000))))
	# Player layer=2/mask=1; world obstacles layer=1. Traffic collides with
	# both, and the player can push it instead of driving through a sprite.
	collision_layer = 1
	collision_mask = 3
	add_to_group("traffic_vehicle")
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	# Traffic is nested under AmbientTraffic; use absolute canvas order.
	z_as_relative = false
	z_index = Elevation.SURFACE_VEHICLE_Z
	var shape_node := CollisionShape2D.new()
	shape_node.name = "VehicleCollider"
	# Hide the debug shape without removing its physics registration.
	shape_node.visible = false
	var shape := CapsuleShape2D.new()
	shape.radius = width_px * 0.43
	shape.height = length_px * 0.94
	shape_node.shape = shape
	add_child(shape_node)
	_add_sprite()
	var lights := Node2D.new()
	lights.name = "RearLights"
	lights.set_script(Lights)
	add_child(lights)
	var wake := Node2D.new()
	wake.name = "Slipstream"
	wake.set_script(Slipstream)
	add_child(wake)
	queue_redraw()


static func appearance_for(index: int) -> Dictionary:
	var slot := posmod(index,MODEL_PATHS.size())
	if art_cache.has(slot):
		return art_cache[slot]
	var path: String = MODEL_PATHS[slot]
	var resolved:=Locator.resolve(path,"Texture2D")
	var texture: Texture2D=load(resolved) as Texture2D if not resolved.is_empty() else null
	if texture == null:
		push_warning("Traffic artwork unavailable: " + path)
		return {}
	var rect: Rect2i
	if crop_cache.has(path):
		rect = crop_cache[path]
	else:
		var pixels: Image = texture.get_image()
		if pixels == null:
			return {}
		rect = _visible_alpha_bounds(pixels)
		crop_cache[path] = rect
	if rect.size.x < 2 or rect.size.y < 2:
		return {}
	var degrees := 0.0
	var aspect := Vector2(rect.size)
	if aspect.x > aspect.y * 1.08:
		degrees = -PI / 2.0
		aspect = Vector2(aspect.y, aspect.x)
	var art := {
		"texture": texture, "region": rect, "rotation": degrees,
		"aspect": aspect, "source_aspect": Vector2(rect.size)
	}
	# The imported source crop still controls civilian and seeded parked sizes.
	# Replace only the region being sampled, never the authored aspect.
	var override_texture:=preload("res://scripts/visual/skyline_assets.gd").vehicle(path.trim_prefix("res://assets/"))
	if override_texture!=null:
		art.texture=override_texture
		art.region=Rect2i(Vector2i.ZERO,Vector2i(override_texture.get_size()))
	elif COMMERCIAL_ART.has(slot):
		var replacement_path: String=COMMERCIAL_ART[slot]
		var replacement:=load(replacement_path) as Texture2D if ResourceLoader.exists(replacement_path,"Texture2D") else null
		# Godot versions/importers can move the sampled alpha edge by a
		# few pixels (4.4.1 pickup/box truck crops are 4 px wider than
		# 4.6.3). Keep source_aspect and aspect from the real original
		# crop. The moving and parked draw paths already fit a replacement
		# region to that unchanged footprint. Reject genuinely different
		# proportions or orientation, not a small import rounding change.
		if replacement!=null and is_zero_approx(degrees) and replacement.get_height()>0 and replacement.get_width()>0:
			var ratio: float=replacement.get_width()/float(replacement.get_height())
			if absf(ratio/(aspect.x/aspect.y)-1.0)<=0.05:
				art.texture=replacement
				art.region=Rect2i(Vector2i.ZERO,Vector2i(replacement.get_size()))
	art_cache[slot] = art
	return art


static func patrol_appearance(model: Dictionary) -> Dictionary:
	var path := str(model.get("texture", ""))
	if art_cache.has(path):
		return art_cache[path]
	var resolved:=Locator.resolve(path,"Texture2D")
	if resolved.is_empty():return {}
	var texture := load(resolved) as Texture2D
	if texture == null:
		return {}
	var pixels := texture.get_image()
	if pixels == null:
		return {}
	var rect: Rect2i = _visible_alpha_bounds(pixels)
	if rect.size.x < 2 or rect.size.y < 2:
		return {}
	var angle := deg_to_rad(float(model["sprite_rotation_degrees"]))
	var aspect := Vector2(rect.size)
	if absf(sin(angle))>.5:aspect=Vector2(aspect.y,aspect.x)
	var art := {
		"texture": texture, "region": rect,
		"rotation": angle,
		"aspect": aspect, "source_aspect": Vector2(rect.size)
	}
	art_cache[path] = art
	return art


func _add_sprite() -> void:
	var art := appearance_for(model_index) if patrol_model.is_empty() else patrol_appearance(patrol_model)
	if art.is_empty():
		return
	var sprite := Sprite2D.new()
	sprite.name = "VehicleArtwork"
	sprite.material=preload("res://scripts/visual/motor_finish.gd").enamel()
	sprite.texture = art.texture
	sprite.region_enabled = true
	sprite.region_rect = Rect2(art.region)
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	sprite.rotation = float(art.rotation)
	var aspect: Vector2 = art.aspect
	var fit := Vector2(width_px / aspect.x,length_px / aspect.y)
	var drawn:=Vector2(fit.y,fit.x) if absf(sin(sprite.rotation))>.5 else fit
	sprite.scale=drawn*(Vector2(art.source_aspect)/sprite.region_rect.size)
	# Fit the real alpha-trimmed body rather than a one-size-fits-all hitbox.
	# The capsule stays slightly inside the painted silhouette.
	var shape := ($VehicleCollider as CollisionShape2D).shape as CapsuleShape2D
	var actual_size := aspect * fit
	shape.radius = clampf(actual_size.x * 0.44, 8.0, width_px * 0.45)
	shape.height = maxf(shape.radius * 2.1, actual_size.y * 0.95)
	add_child(sprite)
	model_loaded = true


static func _visible_alpha_bounds(image: Image) -> Rect2i:
	var w := image.get_width()
	var h := image.get_height()
	var x_min := w
	var y_min := h
	var x_max := -1
	var y_max := -1
	# Four-pixel stride keeps one-time per-model analysis fast even for
	# 1254px source PNGs. A generous margin preserves antialiased edges.
	for y in range(0,h,4):
		for x in range(0,w,4):
			if image.get_pixel(x,y).a < 0.17:
				continue
			x_min = mini(x_min,x)
			y_min = mini(y_min,y)
			x_max = maxi(x_max,x)
			y_max = maxi(y_max,y)
	if x_max < x_min:
		return image.get_used_rect()
	var x0 := maxi(0,x_min-12)
	var y0 := maxi(0,y_min-12)
	var x1 := mini(w,x_max+16)
	var y1 := mini(h,y_max+16)
	return Rect2i(x0,y0,maxi(1,x1-x0),maxi(1,y1-y0))


func patrol_disabled() -> bool:
	return patrol_damage!=null and bool(patrol_damage.call("is_disabled"))

func patrol_drive_fraction() -> float:
	return float(patrol_damage.call("drive_fraction")) if patrol_damage!=null else 1.0

func damage_patrol(speed_mps: float, contact: Vector2 = Vector2.INF) -> float:
	if patrol_damage==null:return 0.0
	var applied: float=patrol_damage.call("register_impact",speed_mps,Time.get_ticks_msec()/1000.0)
	if applied>0.0:DamageState.show_damage_number(self,applied,true,contact)
	return applied

func receive_impact(impulse_px_per_sec: Vector2) -> void:
	if impulse_px_per_sec.length_squared() < 1.0:
		return
	recovery_velocity = (recovery_velocity + impulse_px_per_sec).limit_length(PPM * 23.0)
	recovering = true
	impact_count += 1


func set_lane_grade(world: Node2D, road: int, height_m: float, graded: bool) -> void:
	var next_road := road if graded else -1
	if next_road == _grade_road and height_m == elevation_m:
		refresh_grade_visibility()
		return
	_grade_world = world if graded else null
	_grade_road = next_road
	elevation_m = height_m
	road_layer = Elevation.layer_for_height(height_m)
	collision_layer = Elevation.collision_bits(1,height_m)
	collision_mask = Elevation.collision_bits(3,height_m)
	z_index = Elevation.SURFACE_VEHICLE_Z+(Elevation.UNDERGROUND_VEHICLE_OFFSET if road_layer<0 else road_layer*16)
	set_meta("traffic_height_m",height_m)
	if graded:
		refresh_grade_visibility()
	else:
		visible = true


func refresh_grade_visibility() -> void:
	if is_instance_valid(_grade_world):
		var viewed := int(_grade_world.get("viewed_road_layer"))
		var surface_layer: int = _grade_world.call("visual_road_layer",_grade_road,road_layer) if _grade_world.has_method("visual_road_layer") else road_layer
		visible = road_layer == viewed if viewed < 0 else surface_layer >= 0


func move_traffic(motion_px: Vector2, dt: float, routed: bool = false) -> KinematicCollision2D:
	# This is an actual swept CharacterBody collision, not a sprite teleport.
	# Knockback is consumed gradually so a collision is visible and cars can
	# rejoin a path without instantly snapping over buildings or sidewalks.
	var motion := motion_px + recovery_velocity * dt
	if _grade_road>=0 and absf(elevation_m)>.15 and is_instance_valid(_grade_world):
		# The traffic graph already validates connected lane and connector
		# pavement. Do not re-project its commanded motion onto the OLD
		# road, whose clipped endpoint may be behind the next lane sample.
		# Crash/recovery motion retains the strict deck containment check.
		if routed:
			if recovery_velocity.length_squared()>.01 and _grade_world.elevation_at(global_position+motion,_grade_road,elevation_m).is_empty():
				recovery_velocity=Vector2.ZERO
				motion=motion_px
		elif _grade_world.elevation_at(global_position+motion,_grade_road,elevation_m).is_empty():
			# A collision impulse cannot push an ambient car off its deck
			# and into a road or prop on a different level.
			motion = Vector2.ZERO
			recovery_velocity = Vector2.ZERO
			recovering = true
	var before := global_position
	var hit := move_and_collide(motion)
	var forward := Vector2.UP.rotated(rotation)
	_motion_velocity_mps = (global_position-before) / (PPM * maxf(dt,.0001))
	motion_speed_mps = maxf(0.0,_motion_velocity_mps.dot(forward))
	if hit:
		var other: Object = hit.get_collider()
		var closing := DamageState.closing_speed(motion/(PPM*maxf(dt,.0001)), DamageState.contact_velocity(other), hit.get_normal())
		if patrol_damage!=null:
			damage_patrol(closing,hit.get_position())
		# An incoming traffic car can hit a stationary player as well. Only
		# actual contact and the shared damage cooldown can consume HP.
		if other is VehicleController2D and not other.garage_ghost:
			other.damage_contact.emit(closing,hit.get_position(),-hit.get_normal(),other.linear_velocity)
		var dynamic_blocker := false
		if other is Node:
			dynamic_blocker = other.is_in_group("traffic_vehicle") or other is VehicleController2D
		# Waiting behind a stopped car is not a crash. Otherwise both
		# drivers keep trying to recover from an ordinary queue, causing jams.
		if not dynamic_blocker or recovery_velocity.length() > PPM * 0.8:
			recovering = true
		recovery_velocity = recovery_velocity.slide(hit.get_normal()) * 0.38
	recovery_velocity = recovery_velocity.move_toward(Vector2.ZERO, PPM * 10.0 * dt)
	return hit


func _draw() -> void:
	# A soft oval shadow follows the silhouette instead of drawing a box
	# around the collision footprint. The physical shape is never rendered.
	for layer in range(3, 0, -1):
		var spread := float(layer) * 0.07
		draw_set_transform(Vector2(2.0, 4.0), 0.0,
			Vector2(width_px * (0.48 + spread), length_px * (0.47 + spread)))
		draw_circle(Vector2.ZERO, 1.0, Color(0.03, 0.04, 0.05, 0.048))
	draw_set_transform(Vector2.ZERO)
	if model_loaded:
		return
	# Emergency fallback keeps traffic visible if an asset is missing,
	# but normally the ten actual vehicle images are displayed instead.
	var w := width_px * .5
	var h := length_px * .5
	draw_rect(Rect2(-w, -h, width_px, length_px), car_color, true)
	draw_rect(Rect2(-w + 5, -h + 14, width_px - 10, 19), Color("293f4a"), true)
	draw_rect(Rect2(-w + 5, h - 27, width_px - 10, 14), Color("455e68"), true)
	draw_line(Vector2(-w + 5, -h + 8), Vector2(w - 5, -h + 8),
		accent_color, 3, true)
