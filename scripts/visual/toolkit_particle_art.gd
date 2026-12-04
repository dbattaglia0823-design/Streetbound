extends RefCounted
## Draw original toolkit flipbooks inside the existing bounded particle passes.
## Shared imported textures; no per-particle resources, nodes, or timers.
const SMOKE: Texture2D = preload("res://assets/ToolkitArt/tire_smoke.png")
const SPRAY: Texture2D = preload("res://assets/ToolkitArt/rain_spray.png")
const FLAME: Texture2D = preload("res://assets/ToolkitArt/exhaust_flame.png")
const NITROUS: Texture2D = preload("res://assets/ToolkitArt/nitrous.png")
const FRAME_PX := 64
const COLUMNS := 4
static var enabled := true

static func frame_region(progress: float) -> Rect2:
	# Exclude the fully transparent first and last atlas frames.
	var frame := clampi(2 + floori(clampf(progress,0.0,1.0)*12.0),2,14)
	return Rect2(Vector2(posmod(frame,COLUMNS),floori(float(frame)/COLUMNS))*FRAME_PX,Vector2.ONE*FRAME_PX)

static func paint(canvas: CanvasItem, atlas: Texture2D, point: Vector2,
		radius: float, progress: float, angle: float, tint: Color) -> void:
	var extent := Vector2.ONE*maxf(1.0,radius*4.5)
	canvas.draw_set_transform(point,angle)
	canvas.draw_texture_rect_region(atlas,Rect2(-extent*.5,extent),frame_region(progress),tint,false,true)
	canvas.draw_set_transform(Vector2.ZERO)
