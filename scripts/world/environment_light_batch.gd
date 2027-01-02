extends Node2D
## One lazily populated additive batch per live chunk. No Light2D nodes,
## shadows, collision bodies or per-frame redraws for individual lamps.
const Rules=preload("res://scripts/world/environment_finishing_rules.gd")
const Scenery=preload("res://scripts/world/coast_scenery.gd")
const Objective=preload("res://scripts/world/objective_road_layer.gd")
const PPM:=20.0
const MEET_NEON_SUFFIX:="/Underground Meetup/Slim Practical Neon Light.webp"
const MAX_SOURCES:=72
static var glow_material: CanvasItemMaterial
var world: Node2D
var road_layer:=0
var details: Node2D
var origin_m:=Vector2.ZERO
var extent_px:=Vector2.ZERO
var props: Array[Dictionary]=[]
var sources: Array[Dictionary]=[]
var prepared:=false
var reflection_canvas: Node2D
var reflection_sources: Array[Dictionary]=[]
var reflection_prepared:=false

static func texture() -> GradientTexture2D:
	return preload("res://scripts/visual/motor_finish.gd").texture()

func _ready() -> void:
	visible=false
	if glow_material==null:
		glow_material=CanvasItemMaterial.new()
		glow_material.blend_mode=CanvasItemMaterial.BLEND_MODE_ADD
		glow_material.light_mode=CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material=glow_material
	reflection_canvas=Node2D.new()
	reflection_canvas.name="WetLampReflections"
	reflection_canvas.z_index=-2
	reflection_canvas.use_parent_material=true
	reflection_canvas.draw.connect(_draw_reflections)
	reflection_canvas.hide()
	add_child(reflection_canvas)

func set_night(amount: float, wetness: float=0.0) -> void:
	# Chunk geometry may be configured and grade-tested before entering
	# the scene tree. Runtime streaming applies lighting after _ready.
	if not is_instance_valid(reflection_canvas):return
	amount*=preload("res://scripts/visual/motor_finish.gd").lamp_power
	if not preload("res://scripts/visual/motor_finish.gd").reflections:wetness=0.0
	visible=amount>.015
	if not visible:return
	if not prepared:
		_prepare()
		queue_redraw()
	self_modulate.a=clampf(amount,0.0,1.0)
	reflection_canvas.visible=wetness>.08 and amount>.015
	if reflection_canvas.visible:
		if not reflection_prepared:_prepare_reflections()
		reflection_canvas.self_modulate.a=clampf(wetness*amount,0.0,1.0)

func _add(p: Vector2,style: String,building: bool=false) -> void:
	if sources.size()>=MAX_SOURCES or not Rules.owns(p,extent_px):return
	for entry in sources:
		if p.distance_squared_to(entry.p)<pow(PPM*2.5,2):return
	var palette:=Rules.palette(style)
	sources.append({"p":p,"color":palette.building if building else palette.lamp,
		"radius":float(palette.radius)*PPM*(.36 if building else 1.0),
		"strength":float(palette.strength)*(.65 if building else 1.0),"building":building})

static func light_candidate(prop:Dictionary)->bool:
	return str(prop.kind) in ["lamp","lot","forecourt"] or str(prop.get("asset_path","")).ends_with("/Breakwater/Quay Lamp.webp") or str(prop.get("asset_path","")).ends_with(MEET_NEON_SUFFIX) or Rules.building_kind(str(prop.kind))

func _prepare() -> void:
	prepared=true
	# Prioritize actual streetlights and then representative facade lights.
	for prop in props:
		var neon:=str(prop.get("asset_path","")).ends_with(MEET_NEON_SUFFIX)
		var lamp_asset:=str(prop.get("asset_path","")).ends_with("/Breakwater/Quay Lamp.webp") or neon
		if (str(prop.kind)!="lamp" and not lamp_asset) or Scenery.editor_hidden.has(Scenery.editor_key(prop)):continue
		var p: Vector2=Vector2(float(prop.p[0]),float(prop.p[1]))
		var count:=sources.size()
		_add((p-origin_m)*PPM,world.environment_style_at(p,Rules.classify(str(prop.get("editor_name","")),"residential")))
		if neon and sources.size()>count:
			sources[-1].color=Color("#65dcff")
			sources[-1].radius=5.0*PPM
			sources[-1].strength=.34
	for prop in props:
		if str(prop.kind) not in ["lot","forecourt"] or Scenery.editor_hidden.has(Scenery.editor_key(prop)) or prop.has("parking_outline"):continue
		var center:=Vector2(float(prop.p[0]),float(prop.p[1]))
		var size:=Vector2(float(prop.size[0]),float(prop.size[1]))
		if minf(size.x,size.y)<10.0:continue
		for sign_value in [-1,1]:
			var at:=center+Vector2(sign_value*size.x*.41,-size.y*.44).rotated(float(prop.angle))
			_add((at-origin_m)*PPM,"downtown")
	if is_instance_valid(details):
		for lamp in details.lamp_positions():
			var p: Vector2=lamp.p
			_add(p,world.environment_style_at(origin_m+p/PPM,Rules.road_fallback(str(lamp.kind))))
	for prop in props:
		if not Rules.building_kind(str(prop.kind)) or Scenery.editor_hidden.has(Scenery.editor_key(prop)):continue
		var center:=Vector2(float(prop.p[0]),float(prop.p[1]))
		var size:=Vector2(float(prop.size[0]),float(prop.size[1]))*PPM
		var style: String=world.environment_style_at(center)
		var artwork:=str(prop.get("asset_path",""))
		var skyline=preload("res://scripts/visual/skyline_assets.gd")
		if prop.has("facade_path") and skyline.displays_facade(str(prop.facade_path)):
			artwork=str(prop.facade_path)
		var modular:=skyline.preview_enabled() and (artwork.contains("/Buildings/Breakwater/") or artwork.contains("/Buildings/Skyline/"))
		var frontage:=1.0 if modular else -1.0
		var angle:=float(prop.get("angle",0.0))
		# Stable seed leaves some homes dark at night.
		if style=="residential" and posmod(int(prop.get("seed",0)),4)==0:continue
		for side in [-1.0,1.0]:
			var offset:=Vector2(side*size.x*.25,frontage*size.y*(.48 if modular else .40)).rotated(angle)
			var count:=sources.size()
			_add((center-origin_m)*PPM+offset,style,true)
			if modular and sources.size()>count:
				sources[-1]["fascia_angle"]=angle
				sources[-1]["fascia_width"]=minf(size.x*.20,85.0)

## Cache one nearby pavement sample per lamp, not per frame or pixel.
func _prepare_reflections() -> void:
	reflection_prepared=true
	if not world.has_method("surface_at"):return
	for source in sources:
		if bool(source.get("building",false)):continue
		var p: Vector2=source.p
		for direction in [Vector2.ZERO,Vector2.UP,Vector2.DOWN,Vector2.LEFT,Vector2.RIGHT]:
			var at: Vector2=p+direction*PPM*2.6
			if not Rules.owns(at,extent_px):continue
			var surface: Dictionary=world.call("surface_at",origin_m*PPM+at) if road_layer==0 else Objective.contact(world,origin_m+at/PPM,road_layer)
			if str(surface.get("name",""))!="ASPHALT":continue
			reflection_sources.append({"p":at,"color":source.color,"radius":source.radius,"strength":source.strength,"angle":direction.angle()+PI*.5})
			break
	reflection_canvas.queue_redraw()

func _draw_reflections() -> void:
	for source in reflection_sources:
		var p: Vector2=source.p
		var tint: Color=source.color
		var size:=Vector2(42.0,105.0)*clampf(float(source.radius)/180.0,.75,1.4)
		reflection_canvas.draw_set_transform(p,float(source.angle))
		tint.a=float(source.strength)*.75
		reflection_canvas.draw_texture_rect(texture(),Rect2(-size*.5,size),false,tint)
		tint.a*=.8
		reflection_canvas.draw_texture_rect(texture(),Rect2(-size*Vector2(.13,.36),size*Vector2(.26,.72)),false,tint)
	reflection_canvas.draw_set_transform(Vector2.ZERO)

func _draw() -> void:
	if not prepared:return
	for source in sources:
		var radius:=float(source.radius)
		var p: Vector2=source.p
		var tint: Color=source.color
		tint.a=float(source.strength)
		draw_texture_rect(texture(),Rect2(p-Vector2.ONE*radius,Vector2.ONE*radius*2),false,tint)
		tint.a=.72
		if source.has("fascia_angle"):
			# Local frontage strips rotate and scale with their catalog object.
			var axis:=Vector2.from_angle(float(source.fascia_angle))*float(source.fascia_width)
			for panel in 3:
				var start:=p+axis*(float(panel)/3.0-.5)
				draw_line(start,start+axis*.27,tint,3.6,true)
		elif bool(source.get("building",false)):
			# Generic authored art often contains transparent roof trim.
			# Retain a small feathered warm source, not invented bars.
			tint.a=.62
			draw_texture_rect(texture(),Rect2(p-Vector2.ONE*4,Vector2.ONE*8),false,tint)
		else:
			draw_circle(p,2.9,tint)
