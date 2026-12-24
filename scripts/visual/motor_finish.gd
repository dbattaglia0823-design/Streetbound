extends RefCounted
## A single world sample, shared by every active traffic, pursuit and player rig.
static var lamp_power:=1.0
static var particles:=1.0
static var reflections:=true
static var vegetation:=true
static var grading:=true
static var world_detail:=1.0
static var camera_fx:=true
static var night:=0.0
static var moisture:=0.0
static var sun:=Vector2(.65,.76)
static var paint:ShaderMaterial
static var studio:ShaderMaterial
static var additive:CanvasItemMaterial

static func enamel(showroom:bool=false) -> ShaderMaterial:
	if paint==null:
		paint=ShaderMaterial.new()
		paint.shader=preload("res://scripts/visual/enamel.gdshader")
		studio=paint.duplicate() as ShaderMaterial
		studio.set_shader_parameter("studio",true)
	return studio if showroom else paint

const SWATCHES:=["","8ccef9","e13432","17ad89","fcbb32","9c77e8","c87249","273857"]
static var painted:Dictionary={}

static func finish(index:int,showroom:bool=false) -> ShaderMaterial:
	if index<=0 or index>=SWATCHES.size():return enamel(showroom)
	var key:=index+100 if showroom else index
	if not painted.has(key):
		var variant_material:=enamel(showroom).duplicate() as ShaderMaterial
		var shade:=Color.from_string(SWATCHES[index],Color.WHITE)
		shade.a=.84
		variant_material.set_shader_parameter("respray",shade)
		painted[key]=variant_material
	return painted[key]

static func coat(car:Node,index:int) -> void:
	var sprite:=car.get_node_or_null("Art/Sprite") as Sprite2D
	if sprite!=null:sprite.material=finish(index)

static func emission() -> CanvasItemMaterial:
	if additive==null:
		additive=CanvasItemMaterial.new()
		additive.blend_mode=CanvasItemMaterial.BLEND_MODE_ADD
		additive.light_mode=CanvasItemMaterial.LIGHT_MODE_UNSHADED
	return additive

static func sample_world(hour:float,darkness:float,wet:float) -> void:
	night=smoothstep(.08,.54,darkness)
	moisture=wet
	var azimuth:=clampf((hour-6.0)/14.0,0,1)
	sun=Vector2(lerpf(1.0,-1.0,azimuth),.72).normalized()*(1.42-.65*sin(PI*azimuth))*(1.0-night*.78)
	RenderingServer.global_shader_parameter_set("motor_sky",Vector4(sun.x,sun.y,night,wet if reflections else 0.0))
	RenderingServer.global_shader_parameter_set("motor_finish",1.0 if grading else 0.0)

static var glow_texture:GradientTexture2D
static func texture() -> GradientTexture2D:
	if glow_texture==null:
		var gradient:=Gradient.new()
		gradient.offsets=PackedFloat32Array([0.0,.18,.50,1.0])
		gradient.colors=PackedColorArray([Color(1,1,1,.95),Color(1,1,1,.72),Color(1,1,1,.22),Color(1,1,1,0)])
		glow_texture=GradientTexture2D.new();glow_texture.width=64;glow_texture.height=64
		glow_texture.gradient=gradient;glow_texture.fill=GradientTexture2D.FILL_RADIAL
		glow_texture.fill_from=Vector2(.5,.5);glow_texture.fill_to=Vector2(1,.5)
	return glow_texture
