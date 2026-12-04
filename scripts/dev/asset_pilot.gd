extends Node2D
## Isolated art review. No progression, save writes, world edits or gameplay replacements.
const Catalog = preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const VehicleScene = preload("res://scenes/vehicle.tscn")
const Flipbook = preload("res://scripts/dev/asset_pilot_flipbook.gd")
const BASE := "res://.runtime/asset-pilot"
const SCENERY := ["convenience_store_01", "bank_01", "warehouse_01", "tree_01"]
const EFFECTS := ["tire_smoke", "sparks", "nitrous", "rain_spray"]
var ready_for_review := false
var candidate_applied := false
var car: VehicleController2D
var effects: Node2D
var textures: Dictionary = {}
var status: Label

func texture_at(relative: String) -> Texture2D:
	# Runtime PNG decode permits ignored generated assets without requiring an editor import.
	var image := Image.new()
	if image.load(BASE.path_join(relative)) != OK or image.is_empty():
		return null
	return ImageTexture.create_from_image(image)

func read_data(relative: String) -> Dictionary:
	var p := BASE.path_join(relative)
	if not FileAccess.file_exists(p):
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
	return data if data is Dictionary else {}

func caption(value: String, p: Vector2) -> void:
	var label := Label.new()
	label.text = value
	label.position = p
	add_child(label)

func add_sprite(tex: Texture2D, p: Vector2, factor: float = 1.0) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = tex
	sprite.position = p
	sprite.scale = Vector2.ONE * factor
	add_child(sprite)
	return sprite

func _ready() -> void:
	status = Label.new()
	status.position = Vector2(24, 18)
	add_child(status)
	status.text = "Asset pilot: run tools/prepare_asset_pilot.py first."
	if read_data("pilot.json").is_empty():
		return
	for key in ["asphalt", "wet_asphalt", "concrete"]:
		var tex := texture_at("materials/" + key + "/albedo.png")
		if tex == null:
			return
		textures[key] = tex
	for i in 3:
		var key: String = ["asphalt", "wet_asphalt", "concrete"][i]
		var rect := TextureRect.new()
		rect.texture = textures[key]
		rect.position = Vector2(24 + i*260, 90)
		rect.size = Vector2(248, 180)
		rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		rect.stretch_mode = TextureRect.STRETCH_TILE
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(rect)
		caption(key, rect.position + Vector2(0, 182))
	for i in SCENERY.size():
		var id: String = SCENERY[i]
		var data := read_data("scenery/" + id + "/asset.json")
		var tex := texture_at("scenery/" + id + "/body.png")
		var shadow := texture_at("scenery/" + id + "/shadow.png")
		if data.is_empty() or tex == null or shadow == null or float(data.get("pixels_per_meter",0)) <= 0:
			return
		# Common review zoom: 10 screen px/m, with origin preserved.
		var factor := 10.0 / float(data["pixels_per_meter"])
		var p := Vector2(140 + i*290, 445)
		add_sprite(shadow,p,factor)
		add_sprite(tex,p,factor)
		caption(id,Vector2(p.x-105,555))
	car = VehicleScene.instantiate() as VehicleController2D
	car.external_input = true
	car.position = Vector2(950,175)
	add_child(car)
	car.set_physics_process(false)
	caption("Existing vehicle",Vector2(875,245))
	effects = Flipbook.new()
	add_child(effects)
	if not effects.load_bank(BASE.path_join("effects")):
		return
	effects.max_active = 8
	ready_for_review = true
	status.text = "Asset review only  |  Space: replay effects  |  C: calibration art / original  |  Esc: title"
	caption("Generated one-shot effects",Vector2(24,610))
	replay_effects()

func replay_effects() -> void:
	if not ready_for_review:
		return
	effects.clear_effects()
	for i in EFFECTS.size():
		effects.play_effect(EFFECTS[i],Vector2(125+i*280,735),0.0,1.2)
		if not has_node("EffectLabel"+str(i)):
			var label := Label.new()
			label.name = "EffectLabel"+str(i)
			label.text = EFFECTS[i]
			label.position = Vector2(65+i*280,810)
			add_child(label)

var original: VehicleAppearanceProfile

func toggle_calibration() -> bool:
	if not ready_for_review:
		return false
	var rig: Node2D = car.get_node("Art/Wheels")
	if candidate_applied:
		rig.apply_appearance(original)
		candidate_applied = false
		return true
	var tex := texture_at("calibration/body.png") if FileAccess.file_exists(BASE.path_join("calibration/body.png")) else null
	var patch := read_data("calibration/streetbound_patch.json")
	if tex == null or patch.is_empty():
		return false
	var bounds := Catalog.alpha_bounds(tex.get_image())
	if bounds.size.x < 4 or bounds.size.y < 4:
		return false
	var profile := VehicleAppearanceProfile.new()
	original = rig.appearance
	profile.body_texture = tex
	# Fit the calibration artwork to the current displayed footprint; no config
	# or collider is changed. This is NOT an authentic replacement car.
	var target: Vector2 = rig.visible_bounds.size
	profile.sprite_scale = target / Vector2(bounds.size)
	profile.sprite_rotation_degrees = 0
	profile.sprite_offset = -(Vector2(bounds.get_center())-Vector2(tex.get_size())*.5)*profile.sprite_scale
	profile.exact_wheel_anchors = true
	for key in ["front_left_uv","front_right_uv","rear_left_uv","rear_right_uv"]:
		var uv: Variant = patch.get(key)
		if not uv is Array or uv.size()!=2:
			return false
		profile.set(key,Vector2(float(uv[0]),float(uv[1])))
	rig.apply_appearance(profile)
	candidate_applied = true
	return true

func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_SPACE: replay_effects()
		KEY_C:
			if not toggle_calibration():
				status.text = "Optional Blender calibration not generated. Existing artwork unchanged."
		KEY_ESCAPE: get_tree().change_scene_to_file("res://scenes/title_menu.tscn")
