extends Node2D
## World-aligned rain, localized lamp glints and a single soft mist sheet.
## Cosmetic only: surface/weather grip stays with VehicleController2D.
const Weather = preload("res://scripts/world/weather_conditions.gd")
const Lamps = preload("res://scripts/visual/vehicle_lights.gd")
const LightBatch = preload("res://scripts/world/environment_light_batch.gd")
const ROAD_MATERIAL = preload("res://scripts/world/road_surface.tres")
const MAX_DROPS := 180
const MAX_REFLECTION_CARS := 18
const RAIN_VIEW_RADIUS := 1450.0
const REFLECTION_RADIUS := 1500.0
var world: Node2D
var focus_vehicle: VehicleController2D
var drops: Array[Dictionary] = []
var reflection_cars: Array[Dictionary] = []
var _budget := 0.0
var _last_focus := Vector2.ZERO
var _rng := RandomNumberGenerator.new()
var effects_scale:=1.0
var _was_wet:=false
var _sample_clock:=0.0
var _reflection_clock:=0.0
var _atmosphere: Dictionary={}
var wetness:=0.0
var fog_amount:=0.0
var _rain:=0.0
var _light_strength:=0.0
var _fog: Polygon2D
var _fog_material: ShaderMaterial

func _ready() -> void:
	top_level = true
	global_transform = Transform2D.IDENTITY
	z_as_relative = false
	z_index = 5
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_rng.seed = 70391
	var unlit:=CanvasItemMaterial.new()
	unlit.light_mode=CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material=unlit
	_fog=Polygon2D.new()
	_fog.name="WeatherMist"
	_fog.polygon=PackedVector2Array([Vector2(-4200,-4200),Vector2(4200,-4200),Vector2(4200,4200),Vector2(-4200,4200)])
	_fog.z_as_relative=false
	_fog.z_index=17
	_fog_material=ShaderMaterial.new()
	_fog_material.shader=preload("res://scripts/visual/weather_mist.gdshader")
	_fog.material=_fog_material
	_fog.hide()
	add_child(_fog)
	if is_instance_valid(focus_vehicle):
		_last_focus = focus_vehicle.global_position
	_sample_clock=1.0
	_reflection_clock=1.0

static func reflection_opacity(wet: float, pavement: String) -> float:
	if pavement not in ["ASPHALT","CONCRETE"]:return 0.0
	return smoothstep(.06,.85,clampf(wet,0.0,1.0))*.42

func _clear_weather() -> void:
	if _was_wet or not drops.is_empty() or not reflection_cars.is_empty():queue_redraw()
	drops.clear()
	reflection_cars.clear()
	_budget=0.0
	_was_wet=false
	wetness=0.0
	fog_amount=0.0
	_rain=0.0
	_sample_clock=1.0
	_reflection_clock=1.0
	if is_instance_valid(_fog):_fog.hide()
	ROAD_MATERIAL.set_shader_parameter("surface_wetness",0.0)
	ROAD_MATERIAL.set_shader_parameter("rainfall",0.0)

func _exit_tree() -> void:
	ROAD_MATERIAL.set_shader_parameter("surface_wetness",0.0)
	ROAD_MATERIAL.set_shader_parameter("rainfall",0.0)

func _surface_at(p: Vector2) -> String:
	if not is_instance_valid(world) or not world.has_method("surface_at"):return ""
	var surface: Dictionary=world.call("surface_at",p)
	return str(surface.get("name",""))

func _refresh_reflections(focus: Vector2) -> void:
	reflection_cars.clear()
	if wetness<=.06:return
	var nearby: Array[Node2D]=[]
	var seen: Dictionary={}
	var candidates:=get_tree().get_nodes_in_group("drafting_vehicle")
	candidates.append_array(get_tree().get_nodes_in_group("traffic_vehicle"))
	candidates.push_front(focus_vehicle)
	for item in candidates:
		if not item is Node2D or not is_instance_valid(item) or seen.has(item.get_instance_id()):continue
		seen[item.get_instance_id()]=true
		if not item.is_visible_in_tree() or int(item.get("road_layer"))!=0 or item.global_position.distance_squared_to(focus)>REFLECTION_RADIUS*REFLECTION_RADIUS:continue
		nearby.append(item)
	nearby.sort_custom(func(a: Node2D,b: Node2D)->bool:return a.global_position.distance_squared_to(focus)<b.global_position.distance_squared_to(focus))
	for i in mini(MAX_REFLECTION_CARS,nearby.size()):
		var car:=nearby[i]
		var surface:=_surface_at(car.global_position)
		if reflection_opacity(wetness,surface)>0.0:
			reflection_cars.append({"car":car,"surface":surface})

func _process(delta: float) -> void:
	if not is_instance_valid(focus_vehicle):return
	var focus: Vector2=focus_vehicle.global_position
	var editor: Node=world.get_parent().get_node_or_null("NativeWorldEditor") if is_instance_valid(world) and world.get_parent()!=null else null
	if (is_instance_valid(editor) and bool(editor.get("active"))) or focus_vehicle.road_layer<0:
		_clear_weather()
		return
	var dt:=clampf(delta,0.0,.05)
	if dt<=0.0:return
	# Small provider cache; legacy/static test providers keep immediate rain.
	_sample_clock+=dt
	if _sample_clock>=.18 or not world.has_method("atmosphere_at"):
		_sample_clock=0.0
		_rain=Weather.rain_at(world,focus)
		_atmosphere=world.call("atmosphere_at",focus) if world.has_method("atmosphere_at") else {"wetness":_rain,"fog":0.0,"cloud":_rain}
		wetness=clampf(float(_atmosphere.get("wetness",_rain)),0.0,1.0)
		fog_amount=clampf(float(_atmosphere.get("fog",0.0)),0.0,.34)
		var daylight:=world.get_parent().get_node_or_null("WorldDaylight") as CanvasModulate if world.get_parent()!=null else null
		var darkness:=1.0-daylight.color.get_luminance() if is_instance_valid(daylight) else float(_atmosphere.get("cloud",0.0))*.28
		_light_strength=clampf(.22+darkness*1.4,.22,1.0)
		ROAD_MATERIAL.set_shader_parameter("surface_wetness",wetness)
		ROAD_MATERIAL.set_shader_parameter("rainfall",_rain)
	if wetness<=.01 and _rain<=.01 and fog_amount<=.01:
		_clear_weather()
		return
	_was_wet=true
	_fog.position=focus
	_fog.visible=fog_amount>.015
	if _fog.visible:
		_fog_material.set_shader_parameter("fog_amount",fog_amount)
		_fog_material.set_shader_parameter("fog_tint",Color(.66,.74,.82).lerp(Color(.30,.40,.53),_light_strength*.7))
	if focus.distance_to(_last_focus)>1800.0:
		drops.clear()
		_budget=0.0
		_reflection_clock=1.0
	_last_focus=focus
	_reflection_clock+=dt
	if _reflection_clock>=.16:
		_reflection_clock=0.0
		_refresh_reflections(focus)
	if _rain<=.01:
		drops.clear()
		_budget=0.0
	else:
		for i in range(drops.size()-1,-1,-1):
			var drop: Dictionary=drops[i]
			drop.age=float(drop.age)+dt
			if float(drop.age)>=float(drop.life):
				drops.remove_at(i)
				continue
			drop.point=Vector2(drop.point)+Vector2(80.0,260.0)*dt
			drops[i]=drop
		_budget=minf(_budget+dt*_rain*300.0*effects_scale,12.0)
		while _budget>=1.0 and drops.size()<MAX_DROPS:
			_budget-=1.0
			drops.append({"point":focus+Vector2(_rng.randf_range(-RAIN_VIEW_RADIUS,RAIN_VIEW_RADIUS),_rng.randf_range(-RAIN_VIEW_RADIUS,RAIN_VIEW_RADIUS)),
				"age":0.0,"life":_rng.randf_range(.24,.52),"length":_rng.randf_range(15.0,38.0)})
		if drops.size()>=MAX_DROPS:_budget=0.0
	queue_redraw()

func _glint(p: Vector2,angle: float,width: float,length: float,tint: Color) -> void:
	draw_set_transform(p,angle)
	draw_texture_rect(LightBatch.texture(),Rect2(-width*.5,-length*.5,width,length),false,tint)
	draw_set_transform(Vector2.ZERO)

func _draw() -> void:
	if not is_instance_valid(focus_vehicle):return
	for item in reflection_cars:
		var car: Node2D=item.car
		if not is_instance_valid(car) or not car.is_visible_in_tree():continue
		var opacity:=reflection_opacity(wetness,str(item.surface))*_light_strength
		var art:=car.get_node_or_null("Art") as Node2D
		var anchor:=art if is_instance_valid(art) else car
		var angle:=anchor.global_rotation
		var forward:=Vector2.UP.rotated(angle)
		var brake_on:=false
		if car is VehicleController2D:
			brake_on=Lamps.brake_lights_active(car.brake,car.handbrake,car.reversing)
		else:brake_on=bool(car.get("brake_lights_on"))
		for local in Lamps.points_for(car,true):
			var p:=anchor.to_global(local)+forward*29.0
			_glint(p,angle,22.0,83.0,Color(.77,.88,1.0,opacity*.8))
			_glint(p+forward*8.0,angle,8.0,49.0,Color(.92,.96,1.0,opacity*.65))
		for local in Lamps.points_for(car):
			var p:=anchor.to_global(local)-forward*16.0
			_glint(p,angle,15.0,44.0,Color(1.0,.12,.18,opacity*(1.0 if brake_on else .48)))
	for drop in drops:
		var life:=float(drop.age)/float(drop.life)
		var fade:=sin(life*PI)
		var p: Vector2=drop.point
		var length:=float(drop.length)
		draw_line(p,p+Vector2(length*.25,length),Color(.69,.82,.94,fade*_rain*.34),1.2,true)
		if life>.82:
			var splash:=(life-.82)/.18
			draw_arc(p,2.0+splash*6.0,0.0,TAU,10,Color(.69,.82,.94,(1.0-splash)*_rain*.18),1.0,true)
