extends Control
## Menu-only rain, headlamps and spray. Coordinates follow the 1600x900 shell.
var featured: TextureRect
var elapsed:=0.0
var launch_progress:=0.0
var glow: GradientTexture2D
const RainArt=preload("res://scripts/visual/rain_particle_art.gd")
const MAX_RAIN:=320
var rain_seeds: Array[Vector3]=[]

func _ready() -> void:
	mouse_filter=Control.MOUSE_FILTER_IGNORE
	texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
	RainArt.streak_texture()
	var rng:=RandomNumberGenerator.new()
	rng.seed=92713
	for i in MAX_RAIN:rain_seeds.append(Vector3(rng.randf(),rng.randf(),rng.randf()))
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
		var scale_factor:=featured.size.y/480.0
		draw_set_transform(center+Vector2(10,15),heading.angle())
		draw_texture_rect(glow,Rect2(Vector2(-235,-118)*scale_factor,Vector2(470,236)*scale_factor),false,Color(0,0,0,.75))
		draw_set_transform(Vector2.ZERO)
		for side in [-1.0,1.0]:
			var at: Vector2=center+(heading*155.0+across*float(side)*58.0)*scale_factor
			draw_set_transform(at+heading*88.0*scale_factor,heading.angle())
			draw_texture_rect(glow,Rect2(Vector2(-165,-44)*scale_factor,Vector2(330,88)*scale_factor),false,Color(.68,.84,1.0,.36))
			var rear: Vector2=center+(-heading*150.0+across*float(side)*60.0)*scale_factor
			draw_set_transform(rear-heading*30.0*scale_factor,heading.angle())
			draw_texture_rect(glow,Rect2(Vector2(-80,-28)*scale_factor,Vector2(160,56)*scale_factor),false,Color(1,.06,.10,.42))
		draw_set_transform(Vector2.ZERO)
		if launch_progress>0.0:
			var thrust:=smoothstep(0.0,.3,launch_progress)
			for i in 24:
				var u:=fposmod(elapsed*2.4+float(i)*.071,1.0)
				var p:=center-heading*(150.0*scale_factor+u*240.0*thrust)+across*sin(float(i)*2.7)*(28.0+u*48.0)
				var radius:=Vector2.ONE*(10.0+u*24.0)
				draw_texture_rect(glow,Rect2(p-radius,radius*2.0),false,Color(.6,.75,.83,(1-u)*.23*thrust))
				if i%2==0:
					draw_line(p,p-heading*(12.0+u*30.0)*thrust,Color(.70,.83,.91,(1-u)*.30*thrust),1.2,true)
	var wind:=Vector2(95.0+sin(elapsed*.47)*36.0,390.0)
	for i in rain_seeds.size():
		var seed:=rain_seeds[i]
		var depth:=seed.z
		var motion:=wind*lerpf(.52,1.55,depth)
		var x:=fposmod(seed.x*1700.0+elapsed*motion.x,1700.0)-50.0
		var y:=fposmod(seed.y*1000.0+elapsed*motion.y,1000.0)-50.0
		var p:=Vector2(x,y)
		var tint:=Color(.65,.79,.92).lerp(Color(.91,.96,1.0),depth)
		tint.a=lerpf(.09,.34,depth)
		RainArt.streak(self,p,motion,lerpf(12.0,44.0,depth),lerpf(1.7,3.5,depth),tint)
	# Sparse transient rings on the visible intersection, not on buildings.
	for i in 44:
		var seed:=rain_seeds[i]
		var p:=Vector2(700.0+seed.x*900.0,seed.y*900.0)
		var local: Vector2=(p-Vector2(1120,455)).rotated(deg_to_rad(32.0))
		if not ((local.y>=-310.0 and local.y<=140.0) or (local.x>=60.0 and local.x<=420.0)):continue
		var t:=fposmod(elapsed*1.1+seed.z,1.0)
		if t<.48:
			RainArt.splash(self,p,t/.48,lerpf(3.0,9.0,seed.z),Color(.76,.88,.98,.20),i%5==0)
