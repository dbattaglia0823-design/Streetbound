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
