extends Control
## Menu-only rain, headlamps and spray. Coordinates follow the 1600x900 shell.
var featured: TextureRect
var elapsed:=0.0
var launch_progress:=0.0
var glow: GradientTexture2D
const MAX_RAIN:=150

func _ready() -> void:
	mouse_filter=Control.MOUSE_FILTER_IGNORE
	var gradient:=Gradient.new()
	gradient.offsets=PackedFloat32Array([0.0,.32,1.0])
	gradient.colors=PackedColorArray([Color(1,1,1,.85),Color(1,1,1,.32),Color(1,1,1,0)])
	glow=GradientTexture2D.new()
	glow.width=128;glow.height=128
	glow.gradient=gradient;glow.fill=GradientTexture2D.FILL_RADIAL
	glow.fill_from=Vector2(.5,.5);glow.fill_to=Vector2(1,.5)

func _process(delta: float) -> void:
	elapsed+=minf(delta,.05)
	queue_redraw()

func _draw() -> void:
	if is_instance_valid(featured):
		var center:=featured.position+featured.pivot_offset
		var heading:=Vector2.DOWN.rotated(featured.rotation)
		var across:=heading.orthogonal()
		draw_set_transform(center+Vector2(10,15),heading.angle())
		draw_texture_rect(glow,Rect2(-235,-118,470,236),false,Color(0,0,0,.75))
		draw_set_transform(Vector2.ZERO)
		for side in [-1.0,1.0]:
			var at: Vector2=center+heading*155.0+across*float(side)*58.0
			draw_set_transform(at+heading*88.0,heading.angle())
			draw_texture_rect(glow,Rect2(-165,-44,330,88),false,Color(.68,.84,1.0,.36))
			var rear: Vector2=center-heading*150.0+across*float(side)*60.0
			draw_set_transform(rear-heading*30.0,heading.angle())
			draw_texture_rect(glow,Rect2(-80,-28,160,56),false,Color(1,.06,.10,.42))
		draw_set_transform(Vector2.ZERO)
		if launch_progress>0.0:
			for i in 18:
				var u:=fposmod(elapsed*1.6+float(i)*.061,1.0)
				var p:=center-heading*(160.0+u*290.0)+across*sin(float(i)*2.7)*(52.0+u*45.0)
				draw_texture_rect(glow,Rect2(p-Vector2.ONE*(12.0+u*30.0),Vector2.ONE*(24.0+u*60.0)),false,Color(.6,.75,.83,(1-u)*.16))
	for i in MAX_RAIN:
		var x:=fposmod(float(i)*73.618+elapsed*96.0,1600.0)
		var y:=fposmod(float(i)*151.79+elapsed*375.0,900.0)
		var length:=12.0+float(i%7)*4.0
		draw_line(Vector2(x,y),Vector2(x+length*.26,y+length),Color(.65,.78,.9,.09+float(i%4)*.026),1.0,true)
