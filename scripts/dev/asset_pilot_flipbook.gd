extends Node2D
## Toolkit snapshot for isolated asset pilot; no gameplay mutations.
## Copy the generated folder under res:// and import it before calling load_bank.
@export_range(1, 128) var max_active: int = 32
@export var max_distance: float = 1600.0
var _bank: Dictionary = {}
var _active: Array[AnimatedSprite2D] = []

func load_bank(folder: String) -> bool:
	if not folder.begins_with("res://") or folder.contains(".."):
		return false
	var path := folder.path_join("manifest.json")
	if not FileAccess.file_exists(path):
		return false
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary or data.get("version") != 1 or not data.get("effects") is Dictionary:
		return false
	var next_bank: Dictionary = {}
	for key in data["effects"]:
		var e: Variant = data["effects"][key]
		if not e is Dictionary:
			return false
		var file := str(e.get("file", ""))
		if file != file.get_file() or not file.ends_with(".png"):
			return false
		var size := int(e.get("frame_px", 0))
		var count := int(e.get("frames", 0))
		var cols := int(e.get("columns", 0))
		var rows := int(e.get("rows", 0))
		var fps := float(e.get("fps", 0))
		if size not in [64, 128, 256] or count < 4 or count > 32 or cols != 4 or rows != ceili(float(count)/4.0) or not is_finite(fps) or fps <= 0.0 or fps > 240.0:
			return false
		var image_path := folder.path_join(file)
		# Local review package is intentionally ignored by editor import.
		var image := Image.new()
		if image.load(image_path) != OK or image.is_empty():
			return false
		var texture := ImageTexture.create_from_image(image)
		if texture == null or texture.get_size() != Vector2(cols*size, rows*size):
			return false
		var frames := SpriteFrames.new()
		frames.set_animation_loop("default", false)
		frames.set_animation_speed("default", fps)
		for i in count:
			var atlas := AtlasTexture.new()
			atlas.atlas = texture
			atlas.region = Rect2((i % cols)*size, floori(float(i)/cols)*size, size, size)
			atlas.filter_clip = true
			frames.add_frame("default", atlas)
		next_bank[str(key)] = frames
	_bank = next_bank
	return true

func play_effect(effect_id: String, world_position: Vector2, angle: float = 0.0, effect_scale: float = 1.0, viewer: Variant = null) -> bool:
	if not _bank.has(effect_id) or not world_position.is_finite() or not is_finite(angle) or not is_finite(effect_scale) or effect_scale <= 0.0 or effect_scale > 8.0:
		return false
	if viewer is Vector2 and viewer.distance_to(world_position) > max_distance:
		return false
	for i in range(_active.size()-1, -1, -1):
		if not is_instance_valid(_active[i]):
			_active.remove_at(i)
	if _active.size() >= max_active:
		return false
	var sprite := AnimatedSprite2D.new()
	sprite.sprite_frames = _bank[effect_id]
	add_child(sprite)
	sprite.global_position = world_position
	sprite.global_rotation = angle
	sprite.scale = Vector2.ONE * effect_scale
	_active.append(sprite)
	sprite.animation_finished.connect(func():
		_active.erase(sprite)
		sprite.queue_free()
	)
	sprite.play("default")
	return true

func clear_effects() -> void:
	for sprite in _active:
		if is_instance_valid(sprite):
			sprite.queue_free()
	_active.clear()
