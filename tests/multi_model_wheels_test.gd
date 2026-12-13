extends SceneTree
## Regression: different artwork sizes/resolutions and normalized axle layouts
## use the same four wheel nodes, without changing physics or collisions.
const Catalog = preload("res://scripts/vehicle/player_vehicle_catalog.gd")
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func check(label: String, ok: bool, detail: Variant = "") -> void:
	print("%s %s: %s" % ["PASS" if ok else "FAIL", label, detail])
	if not ok:
		failures.append(label)

func make_texture(canvas_size: Vector2i, opaque_area: Rect2i) -> ImageTexture:
	var image := Image.create(canvas_size.x, canvas_size.y, false, Image.FORMAT_RGBA8)
	image.fill(Color.TRANSPARENT)
	image.fill_rect(opaque_area, Color.WHITE)
	return ImageTexture.create_from_image(image)

func inset_point(bounds: Rect2, uv: Vector2, track_scale: float) -> Vector2:
	var point := bounds.position + bounds.size * uv
	point.x = bounds.get_center().x + (point.x - bounds.get_center().x) * track_scale
	return point


func run() -> void:
	# Offset axle artwork: different front/rear widths and wheel positions.
	var sample := Image.create(128,256,false,Image.FORMAT_RGBA8)
	sample.fill(Color.TRANSPARENT)
	sample.fill_rect(Rect2i(24,0,80,256),Color.WHITE)
	sample.fill_rect(Rect2i(8,36,16,32),Color("#191919"))
	sample.fill_rect(Rect2i(104,36,16,32),Color("#191919"))
	sample.fill_rect(Rect2i(16,172,8,32),Color("#191919"))
	sample.fill_rect(Rect2i(104,172,8,32),Color("#191919"))
	var rect := Rect2i(0,0,128,256)
	var fit := Catalog.fit_wheel_uvs(sample,rect,Vector2(.3,.3),0.0,Vector2(38.4,76.8),.55)
	# Compare to actual centers of the painted 32px-tall tire regions.
	# The detector samples 128 longitudinal rows and balances shape evidence
	# with the physical wheelbase prior; require agreement within 0.03 UV
	# (less than a quarter of the depicted tire length), not a directional
	# inequality against the nominal physical axle.
	var expected_hubs: Array[Vector2]=[
		Vector2(16.0/128.0,52.0/256.0),Vector2(112.0/128.0,52.0/256.0),
		Vector2(20.0/128.0,188.0/256.0),Vector2(108.0/128.0,188.0/256.0)]
	var hubs_aligned := fit.size()==4
	if hubs_aligned:
		for i in 4:
			hubs_aligned=hubs_aligned and absf(fit[i].x-expected_hubs[i].x)<=.04 and absf(fit[i].y-expected_hubs[i].y)<=.03
	check("artwork_fitting_reads_front_and_rear_contours",hubs_aligned and fit[0].x<fit[2].x and fit[1].x>fit[3].x,fit)
	var flipped := Catalog.fit_wheel_uvs(sample,rect,Vector2(.3,.3),PI,Vector2(38.4,76.8),.55)
	check("artwork_fitting_respects_sprite_orientation",flipped[0].x>flipped[2].x and flipped[0].y<flipped[2].y,flipped)
	var blank := Image.create(128,256,false,Image.FORMAT_RGBA8)
	blank.fill(Color.WHITE)
	var fallback := Catalog.fit_wheel_uvs(blank,rect,Vector2(.3,.3),0.0,Vector2(38.4,76.8),.55)
	check("ambiguous_art_uses_physical_axle_positions",is_equal_approx(fallback[0].y,.225) and is_equal_approx(fallback[2].y,.775),fallback)
	var main: Node = load("res://scenes/proving_ground.tscn").instantiate()
	root.add_child(main)
	await physics_frame
	var car: VehicleController2D = main.vehicle
	car.set_physics_process(false)
	var rig: Node2D = car.get_node("Art/Wheels")
	var body: Sprite2D = car.get_node("Art/Sprite")
	var original_config: VehicleConfig = car.config
	var original_collision: Shape2D = car.get_node("CollisionShape2D").shape
	check("porsche_profile_attached", rig.appearance is VehicleAppearanceProfile and
		rig.appearance.body_texture == body.texture)
	check("porsche_default_four_wheels", rig.get_child_count() == 4)

	var category_profiles := [
		"res://resources/appearance/templates/compact_template.tres",
		"res://resources/appearance/templates/sedan_template.tres",
		"res://resources/appearance/templates/suv_template.tres",
		"res://resources/appearance/templates/pickup_template.tres"
	]
	for path in category_profiles:
		var profile: Resource = load(path)
		check("template_loads_" + path.get_file(), profile is VehicleAppearanceProfile)
		if profile is VehicleAppearanceProfile:
			check("template_has_separate_axles_" + path.get_file(),
				profile.front_left_uv.y < profile.rear_left_uv.y and
				profile.front_left_uv.x < profile.front_right_uv.x)

	var compact := VehicleAppearanceProfile.new()
	compact.body_texture = make_texture(Vector2i(128, 256),
		Rect2i(24, 28, 80, 192))
	compact.sprite_scale = Vector2(0.7, 0.7)
	compact.sprite_rotation_degrees = 180.0
	compact.front_left_uv = Vector2(0.11, 0.22)
	compact.front_right_uv = Vector2(0.89, 0.22)
	compact.rear_left_uv = Vector2(0.11, 0.77)
	compact.rear_right_uv = Vector2(0.89, 0.77)
	compact.tire_width_ratio = 0.18
	compact.tire_length_ratio = 0.22
	compact.minimum_tire_px = Vector2(4.0, 10.0)
	compact.maximum_tire_px = Vector2(26.0, 48.0)
	rig.apply_appearance(compact)
	var compact_bounds: Rect2 = rig.visible_bounds
	var fl: Node2D = rig.get_node("FrontLeft")
	var fr: Node2D = rig.get_node("FrontRight")
	var rl: Node2D = rig.get_node("RearLeft")
	var rr: Node2D = rig.get_node("RearRight")
	var compact_width: float = rig.tire_size.x
	check("trimmed_alpha_bounds",
		compact_bounds.size.x < 65.0 and compact_bounds.size.x > 49.0 and
		compact_bounds.size.y > 120.0 and compact_bounds.size.y < 143.0, compact_bounds)
	check("normalized_front_axle_exact",
		fl.position.distance_to(inset_point(compact_bounds,
			compact.front_left_uv, rig.visual_track_scale)) < 0.01, fl.position)
	check("normalized_rear_axle_exact",
		rr.position.distance_to(inset_point(compact_bounds,
			compact.rear_right_uv, rig.visual_track_scale * rig.rear_track_inset)) < 0.01, rr.position)
	check("rear_wheels_more_inset_than_front",
		absf(rr.position.x - compact_bounds.get_center().x) <
		absf(fr.position.x - compact_bounds.get_center().x),
		[rr.position, fr.position])
	check("four_wheels_reused_on_swap", rig.get_child_count() == 4)
	check("small_car_tires_scale_with_silhouette",
		compact_width > 7.0 and compact_width < 12.0, compact_width)
	check("small_car_tires_are_shorter_than_unscaled_profile",
		rig.tire_size.y < compact_bounds.size.y * compact.tire_length_ratio and
		rig.tire_size.y >= 10.0, rig.tire_size)
	var front_left_before: Vector2 = fl.position
	rig.apply_appearance(compact)
	check("reapplying_profile_does_not_double_inset",
		fl.position.is_equal_approx(front_left_before), fl.position)
	check("narrow_tires_share_centered_track",
		fl.position.x > compact_bounds.position.x +
			compact_bounds.size.x * compact.front_left_uv.x and
		fr.position.x < compact_bounds.position.x +
			compact_bounds.size.x * compact.front_right_uv.x)

	var suv: VehicleAppearanceProfile = compact.duplicate(true) as VehicleAppearanceProfile
	suv.body_texture = make_texture(Vector2i(256, 384),
		Rect2i(45, 40, 160, 280))
	suv.sprite_scale = Vector2(0.8, 0.62)
	suv.front_left_uv = Vector2(0.05, 0.25)
	suv.front_right_uv = Vector2(0.95, 0.25)
	suv.rear_left_uv = Vector2(0.06, 0.79)
	suv.rear_right_uv = Vector2(0.94, 0.79)
	suv.tire_width_ratio = 0.23
	suv.tire_length_ratio = 0.20
	rig.apply_appearance(suv)
	var suv_bounds: Rect2 = rig.visible_bounds
	check("larger_model_has_larger_visual_width",
		suv_bounds.size.x > compact_bounds.size.x, [compact_bounds.size, suv_bounds.size])
	check("tire_size_recalculated_per_model", rig.tire_size.x > compact_width * 1.5,
		[compact_width, rig.tire_size.x])
	check("asymmetric_front_rear_anchors_supported",
		not is_equal_approx(fl.position.x, rl.position.x) and
		not is_equal_approx(fr.position.x, rr.position.x),
		[fl.position, rl.position])
	check("updated_front_anchor_exact", fl.position.distance_to(
		inset_point(suv_bounds, suv.front_left_uv, rig.visual_track_scale)) < 0.01,
		fl.position)
	var sprung_art: Node2D = car.get_node("Art")
	var rest_offset: Vector2 = sprung_art.get("_sprite_rest_position")
	var rest_size: Vector2 = sprung_art.get("_sprite_rest_scale")
	check("swapping_cars_recaptures_artwork_rest_pose",
		rest_offset.is_equal_approx(body.position) and
		rest_size.is_equal_approx(body.scale),
		[rest_offset, rest_size])
	check("no_duplicate_wheels_after_runtime_swap", rig.get_child_count() == 4)
	check("car_appearance_does_not_change_physics",
		car.config == original_config and car.get_node("CollisionShape2D").shape == original_collision)

	car.steering = deg_to_rad(15)
	for i in 15:
		rig._process(1.0 / 60.0)
	check("steering_animates_after_model_swap",
		fl.rotation > deg_to_rad(9) and
		fl.rotation < deg_to_rad(18) and
		is_equal_approx(fl.rotation, fr.rotation),
		rad_to_deg(fl.rotation))
	check("rear_wheels_still_straight", is_zero_approx(rl.rotation) and is_zero_approx(rr.rotation))
	car.reset_vehicle()
	for i in 30:
		rig._process(1.0 / 60.0)
	check("reset_centers_new_car_wheels",
		absf(fl.rotation) < deg_to_rad(0.05) and absf(fr.rotation) < deg_to_rad(0.05))

	var exact: VehicleAppearanceProfile = compact.duplicate(true)
	exact.exact_wheel_anchors=true
	rig.apply_appearance(exact)
	check("calibrated_hubs_are_not_inset_twice",fl.position.distance_to(rig.visible_bounds.position+rig.visible_bounds.size*exact.front_left_uv)<.01 and rr.position.distance_to(rig.visible_bounds.position+rig.visible_bounds.size*exact.rear_right_uv)<.01)
	# Real repaired assets must still use the catalog, not a test-only rig.
	for id: String in ["alfa-romeo-33-stradale", "bentley-bacalar", "hennessey-venom-gt", "honda-civic-type-r", "infiniti-g35", "rolls-royce-spectre"]:
		var entry := Catalog.find_by_id(id)
		if entry.is_empty() or not Catalog.select(car, entry):
			check("reviewed_asset_select_" + id, false)
			continue
		var profile: VehicleAppearanceProfile = rig.appearance
		var image := profile.body_texture.get_image()
		var bounds := Catalog.alpha_bounds(image)
		var size := image.get_size()
		check("reviewed_asset_isolated_" + id, bounds.position.x > 0 and bounds.position.y > 0 and bounds.end.x < size.x and bounds.end.y < size.y and image.get_pixel(0, 0).a < 0.01)
		check("reviewed_asset_wheel_layout_" + id, rig.get_child_count() == 4 and profile.exact_wheel_anchors and profile.front_left_uv.x < profile.front_right_uv.x and profile.rear_left_uv.x < profile.rear_right_uv.x and profile.front_left_uv.y < profile.rear_left_uv.y and profile.front_right_uv.y < profile.rear_right_uv.y)
		var collider := car.get_node("CollisionShape2D") as CollisionShape2D
		var shape := collider.shape as CapsuleShape2D
		check("reviewed_asset_physical_footprint_" + id, shape != null and is_equal_approx(shape.radius, float(entry.width_m) * Catalog.PPM * 0.425) and is_equal_approx(shape.height, maxf(shape.radius * 2.05, float(entry.length_m) * Catalog.PPM * 0.88)))
	print("MULTI-MODEL WHEEL TESTS: ", "PASS" if failures.is_empty() else "FAIL")
	quit(0 if failures.is_empty() else 1)
