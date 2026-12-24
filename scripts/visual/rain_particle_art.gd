extends RefCounted
## Shared, soft-edged rain artwork. Generated once, reused by every drop.
## No individual particle nodes, timers, or per-frame texture allocations.
static var _streak: ImageTexture

static func streak_texture() -> ImageTexture:
	if _streak!=null:return _streak
	var image:=Image.create(16,64,false,Image.FORMAT_RGBA8)
	for y in 64:
		var t:=float(y)/63.0
		var taper:=lerpf(.13,.40,pow(t,.65))
		var along:=smoothstep(0.0,.38,t)*(1.0-smoothstep(.86,1.0,t))
		for x in 16:
			var side:=absf((float(x)+.5)/16.0-.5)
			var cross:=1.0-smoothstep(taper*.2,taper,side)
			image.set_pixel(x,y,Color(1,1,1,along*cross))
	_streak=ImageTexture.create_from_image(image)
	return _streak

static func streak(canvas: CanvasItem,tip: Vector2,velocity: Vector2,length_px: float,width_px: float,tint: Color) -> void:
	if tint.a<=.005 or velocity.length_squared()<.001:return
	canvas.draw_set_transform(tip,velocity.angle()-PI*.5)
	canvas.draw_texture_rect(streak_texture(),Rect2(-width_px*.5,-length_px,width_px,length_px),false,tint)
	canvas.draw_set_transform(Vector2.ZERO)

## Submit contiguous streaks as one textured triangle array. The exact same
## four transformed corners, white alpha texture and tint as streak() are
## retained. Flush before splash/vector commands so their original blending
## order stays intact. No particle density, lifetime or art changes.
class StreakBatch:
	var points:=PackedVector2Array()
	var colors:=PackedColorArray()
	var uvs:=PackedVector2Array()
	var indices:=PackedInt32Array()

	func append(tip: Vector2,velocity: Vector2,length_px: float,width_px: float,tint: Color) -> void:
		if tint.a<=.005 or velocity.length_squared()<.001:return
		var transform:=Transform2D(velocity.angle()-PI*.5,tip)
		var left:=-width_px*.5
		var right:=width_px*.5
		var start:=points.size()
		points.append(transform*Vector2(left,-length_px))
		points.append(transform*Vector2(right,-length_px))
		points.append(transform*Vector2(right,0.0))
		points.append(transform*Vector2(left,0.0))
		for i in 4:colors.append(tint)
		uvs.append(Vector2(0,0));uvs.append(Vector2(1,0))
		uvs.append(Vector2(1,1));uvs.append(Vector2(0,1))
		indices.append(start);indices.append(start+1);indices.append(start+2)
		indices.append(start);indices.append(start+2);indices.append(start+3)

	func flush(canvas: CanvasItem,texture: Texture2D) -> void:
		if indices.is_empty():return
		RenderingServer.canvas_item_add_triangle_array(canvas.get_canvas_item(),
			indices,points,colors,uvs,PackedInt32Array(),PackedFloat32Array(),texture.get_rid())
		points.clear();colors.clear();uvs.clear();indices.clear()

static func splash(canvas: CanvasItem,point: Vector2,progress: float,radius: float,tint: Color,detail: bool) -> void:
	var t:=clampf(progress,0.0,1.0)
	var alpha:=tint.a*(1.0-t)*(1.0-t)
	var r:=radius*lerpf(.35,1.0,t)
	var color:=Color(tint.r,tint.g,tint.b,alpha)
	canvas.draw_arc(point,r,0.0,TAU,12,color,1.0,true)
	if detail and t<.45:
		var flare:=Color(tint.r,tint.g,tint.b,alpha*.70)
		for i in 3:
			var direction:=Vector2.RIGHT.rotated(float(i)*TAU/3.0+.7)
			var tip:=point+direction*r*(.7+t*.75)
			canvas.draw_line(tip-direction*2.0,tip,flare,1.0,true)
