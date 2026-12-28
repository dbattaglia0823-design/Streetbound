extends Node2D
## World-aligned rain, localized lamp glints and a single soft mist sheet.
## Cosmetic only: surface/weather grip stays with VehicleController2D.
const Finish=preload("res://scripts/visual/motor_finish.gd")
const Weather = preload("res://scripts/world/weather_conditions.gd")
const Lamps = preload("res://scripts/visual/vehicle_lights.gd")
const LightBatch = preload("res://scripts/world/environment_light_batch.gd")
const ROAD_MATERIAL = preload("res://scripts/world/road_surface.tres")
const RainArt = preload("res://scripts/visual/rain_particle_art.gd")
const MAX_DROPS := 360
const MAX_DETAILED_SPLASHES := 24
const MAX_REFLECTION_CARS := 18
const RAIN_VIEW_RADIUS := 1450.0 # Fallback/teleport guard, not the emission area.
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
var _rain_clock:=0.0
var _light_strength:=0.0
var _speed_glints:=0.0
var _fog: Polygon2D
var _fog_material: ShaderMaterial
var _last_fog_amount:=-1.0
var _last_fog_tint:=Color(0,0,0,0)

func _ready() -> void:
	top_level = true
	global_transform = Transform2D.IDENTITY
	z_as_relative = false
	z_index = 5
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_rng.seed = 70391
	RainArt.streak_texture()
	texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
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
	RenderingServer.global_shader_parameter_set("world_wetness",0.0)
	ROAD_MATERIAL.set_shader_parameter("surface_wetness",0.0)
	ROAD_MATERIAL.set_shader_parameter("rainfall",0.0)

func _exit_tree() -> void:
	Finish.sample_world(12.0,0.0,0.0)
	RenderingServer.global_shader_parameter_set("world_wetness",0.0)
	ROAD_MATERIAL.set_shader_parameter("surface_wetness",0.0)
	ROAD_MATERIAL.set_shader_parameter("rainfall",0.0)

func _surface_at(p: Vector2) -> String:
	if not is_instance_valid(world) or not world.has_method("surface_at"):return ""
	var surface: Dictionary=world.call("surface_at",p)
	return str(surface.get("name",""))

func _refresh_reflections(focus: Vector2) -> void:
	reflection_cars.clear()
	if wetness<=.06 or not Finish.reflections:return
	var nearby: Array[Node2D]=[]
	var seen: Dictionary={}
	var candidates:=get_tree().get_nodes_in_group("drafting_vehicle")
	candidates.append_array(get_tree().get_nodes_in_group("traffic_vehicle"))
	candidates.push_front(focus_vehicle)
	for item in candidates:
		if not is_instance_valid(item) or not item is Node2D or item.is_queued_for_deletion() or seen.has(item.get_instance_id()):continue
		seen[item.get_instance_id()]=true
		# Some group members are visual proxies without road-layer metadata.
		var road_layer: Variant=item.get("road_layer")
		if not item.is_visible_in_tree() or road_layer==null or int(road_layer)!=0 or item.global_position.distance_squared_to(focus)>REFLECTION_RADIUS*REFLECTION_RADIUS:continue
		nearby.append(item)
	nearby.sort_custom(func(a: Node2D,b: Node2D)->bool:return a.global_position.distance_squared_to(focus)<b.global_position.distance_squared_to(focus))
	for i in mini(MAX_REFLECTION_CARS,nearby.size()):
		var car:=nearby[i]
		var surface:=_surface_at(car.global_position)
		if reflection_opacity(wetness,surface)>0.0:
			reflection_cars.append({"car":car,"surface":surface})

## Screen-space sampling ensures rainfall fills the visible area at every
## camera zoom/heading. Once emitted, each particle remains in world space.
static func drop_limit(intensity: float,quality: float) -> int:
	return ceili(float(MAX_DROPS)*clampf(intensity,0.0,1.0)*clampf(quality,0.0,1.0))

func _spawn_drop(view: Rect2, inverse: Transform2D) -> void:
	var depth:=_rng.randf()
	var drift:=Vector2(92.0+sin(_rain_clock*.47)*42.0,360.0).normalized()
	var fall_speed:=lerpf(230.0,690.0,depth)
	var velocity:=inverse.basis_xform(drift*fall_speed)
	var pixel_scale:=clampf(inverse.x.length(),.25,4.0)
	var screen_point:=view.position+Vector2(_rng.randf_range(-36.0,view.size.x+36.0),_rng.randf_range(-36.0,view.size.y+36.0))
	var life:=_rng.randf_range(.32,.62)
	drops.append({"point":inverse*screen_point-velocity*.10,"velocity":velocity,
		"age":0.0,"life":life,"length":lerpf(13.0,46.0,depth)*pixel_scale,
		"width":lerpf(1.7,3.4,depth)*pixel_scale,"depth":depth,
		"impact":depth<.70 and _rng.randf()<.46,"radius":_rng.randf_range(3.0,7.0)*pixel_scale})

func _process(delta: float) -> void:
	if not is_instance_valid(focus_vehicle):return
	var focus: Vector2=focus_vehicle.global_position
	var editor: Node=world.get_parent().get_node_or_null("NativeWorldEditor") if is_instance_valid(world) and world.get_parent()!=null else null
	if focus_vehicle.road_layer<0:
		if _speed_glints>0.0:queue_redraw()
		_speed_glints=0.0
		Finish.sample_world(12.0,1.0,0.0)
	if (is_instance_valid(editor) and bool(editor.get("active"))) or focus_vehicle.road_layer<0:
		_clear_weather()
		return
	var dt:=clampf(delta,0.0,.05)
	if dt<=0.0:return
	_rain_clock+=dt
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
		var hour:=fposmod(float(world.get_meta("sky_seconds",43200.0)),86400.0)/3600.0
		Finish.sample_world(hour,darkness,wetness)
		_light_strength=clampf(.24+darkness*1.5,.24,1.0)
		RenderingServer.global_shader_parameter_set("world_wetness",wetness if Finish.reflections else 0.0)
		ROAD_MATERIAL.set_shader_parameter("surface_wetness",wetness if Finish.reflections else 0.0)
		ROAD_MATERIAL.set_shader_parameter("rainfall",_rain)
	var last_glints:=_speed_glints
	_speed_glints=smoothstep(42.0,76.0,focus_vehicle.linear_velocity.length()) if Finish.grading else 0.0
	if _speed_glints>0.0 or last_glints>0.0:queue_redraw()
	var dry:=focus_vehicle.surface in ["DIRT","SAND","GRAVEL"] and wetness<.04
	var storm:=smoothstep(.78,.98,_rain)
	var pulse:=storm*pow(maxf(0.0,cos(_rain_clock*.57+sin(_rain_clock*.31))),180.0) if Finish.grading else 0.0
	if wetness<=.01 and _rain<=.01 and fog_amount<=.01 and not dry:
		if _was_wet:_clear_weather()
		return
	_was_wet=true
	_fog.position=focus
	_fog.visible=(fog_amount>.015 or dry or storm>.01) and effects_scale>0.0
	if _fog.visible:
		# A restrained neutral haze preserves the authored roof and street
		# detail. Keep the same world-aligned shader and particle budget.
		var amount:=minf(.32,fog_amount*.80+.065*storm+.16*pulse+(.062 if dry else 0.0))*effects_scale
		var tint:=Color(.74,.64,.47) if dry else Color(.70,.75,.79).lerp(Color(.40,.47,.56),_light_strength*.56).lerp(Color(.88,.93,.98),pulse)
		if absf(amount-_last_fog_amount)>.001:
			_last_fog_amount=amount
			_fog_material.set_shader_parameter("fog_amount",amount)
		if tint!=_last_fog_tint:
			_last_fog_tint=tint
			_fog_material.set_shader_parameter("fog_tint",tint)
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
		var keep:=0
		for i in drops.size():
			var drop: Dictionary=drops[i]
			drop.age=float(drop.age)+dt
			if float(drop.age)>=float(drop.life):continue
			var flight:=float(drop.life)*.76 if bool(drop.impact) else float(drop.life)
			var flight_dt:=clampf(flight-(float(drop.age)-dt),0.0,dt)
			drop.point=Vector2(drop.point)+Vector2(drop.velocity)*flight_dt
			drops[keep]=drop
			keep+=1
		if keep<drops.size():drops.resize(keep)
		var limit:=drop_limit(_rain,effects_scale)
		var view:=get_viewport().get_visible_rect()
		var inverse:=get_viewport().get_canvas_transform().affine_inverse()
		_budget=minf(_budget+dt*_rain*720.0*effects_scale,24.0)
		while _budget>=1.0 and drops.size()<limit:
			_budget-=1.0
			_spawn_drop(view,inverse)
		if drops.size()>=limit:_budget=0.0
	queue_redraw()

func _glint(p: Vector2,angle: float,width: float,length: float,tint: Color) -> void:
	draw_set_transform(p,angle)
	draw_texture_rect(LightBatch.texture(),Rect2(-width*.5,-length*.5,width,length),false,tint)
	draw_set_transform(Vector2.ZERO)

func _draw() -> void:
	if not is_instance_valid(focus_vehicle):return
	if _speed_glints>0.0:
		var view:=get_viewport_rect()
		var screen:=get_viewport().get_canvas_transform()
		var to_ground:=screen.affine_inverse()
		var travel:=screen.basis_xform(focus_vehicle.linear_velocity).normalized()
		for i in 16:
			var t:=fposmod(_rain_clock*1.45+i*.394,1.0)
			var edge:=(.025+.093*fposmod(i*.347,1.0))*(1 if i%2==0 else -1)
			var uv:=Vector2(t,edge if edge>0.0 else 1.0+edge)
			if i%4<2:uv=Vector2(uv.y,uv.x)
			var start:=uv*view.size
			draw_line(to_ground*start,to_ground*(start-travel*(45+85*_speed_glints)),Color(.77,.89,1,.14*sin(t*PI)*_speed_glints),1.3,true)
	# Race/traffic teardown may free a cached rival between the 160ms
	# reflection snapshots. Check the raw Variant before a typed Node2D
	# assignment; a freed Object cannot be converted to a native node.
	var reflection_index:=0
	while reflection_index<reflection_cars.size():
		var item: Dictionary=reflection_cars[reflection_index]
		var cached: Variant=item.get("car")
		if not is_instance_valid(cached) or not cached is Node2D or cached.is_queued_for_deletion():
			reflection_cars.remove_at(reflection_index)
			continue
		reflection_index+=1
		var car: Node2D=cached
		if not car.is_visible_in_tree():continue
		var opacity:=reflection_opacity(wetness,str(item.surface))*_light_strength
		var art:=car.get_node_or_null("Art") as Node2D
		var anchor:=art if is_instance_valid(art) else car
		var angle:=anchor.global_rotation
		var forward:=Vector2.UP.rotated(angle)
		var brake_on:=false
		var reversing:=false
		if car is VehicleController2D:
			brake_on=Lamps.brake_lights_active(car.brake,car.handbrake,car.reversing)
			reversing=car.reversing
		else:
			brake_on=bool(car.get("brake_lights_on"))
			reversing=bool(car.get("reverse_lights_on"))
		for local in Lamps.points_for(car,true):
			var p:=anchor.to_global(local)+forward*29.0
			_glint(p,angle,23.0,87.0,Color(.88,.94,1.0,opacity*.8))
			_glint(p+forward*8.0,angle,8.0,49.0,Color(.95,.97,1.0,opacity*.65))
		var rear:=Lamps.reverse_points_for(car) if reversing else Lamps.points_for(car)
		for local in rear:
			var p:=anchor.to_global(local)-forward*16.0
			var tint:=Color(.90,.94,1.0,opacity) if reversing else Color(1.0,.12,.18,opacity*(1.0 if brake_on else .48))
			_glint(p,angle,15.0,44.0,tint)
	# Streaks share one texture, material and canvas layer. Submit their
	# exact previous transformed quads as one indexed draw, not hundreds of
	# transform/draw/reset commands. Splash arcs retain their full detail.
	var vertices:=PackedVector2Array()
	var colors:=PackedColorArray()
	var uvs:=PackedVector2Array()
	var indices:=PackedInt32Array()
	var splashes:Array[Dictionary]=[]
	for drop in drops:
		var life:=float(drop.age)/float(drop.life)
		var p: Vector2=drop.point
		var depth:=float(drop.depth)
		var tint:=Color(.65,.79,.92).lerp(Color(.87,.94,1.0),depth)
		var flight:=.76 if bool(drop.impact) else 1.0
		if life<flight:
			var at:=life/flight
			tint.a=sin(at*PI)*lerpf(.14,.52,depth)*lerpf(.55,1.0,_rain)
			var velocity:Vector2=drop.velocity
			if tint.a<=.005 or velocity.length_squared()<.001:continue
			var angle:=velocity.angle()-PI*.5
			var across:=Vector2.RIGHT.rotated(angle)*float(drop.width)*.5
			var along:=Vector2.DOWN.rotated(angle)*float(drop.length)
			var base:=vertices.size()
			vertices.append(p-across-along);vertices.append(p+across-along)
			vertices.append(p+across);vertices.append(p-across)
			uvs.append(Vector2.ZERO);uvs.append(Vector2.RIGHT);uvs.append(Vector2.ONE);uvs.append(Vector2.DOWN)
			for corner in 4:colors.append(tint)
			indices.append(base);indices.append(base+1);indices.append(base+2)
			indices.append(base);indices.append(base+2);indices.append(base+3)
		else:
			tint.a=.32*_rain
			splashes.append({"point":p,"progress":(life-flight)/(1.0-flight),"radius":float(drop.radius),"tint":tint})
	if not indices.is_empty():
		RenderingServer.canvas_item_add_triangle_array(get_canvas_item(),indices,vertices,colors,uvs,PackedInt32Array(),PackedFloat32Array(),RainArt.streak_texture().get_rid())
	for i in splashes.size():
		var splash:Dictionary=splashes[i]
		RainArt.splash(self,splash.point,float(splash.progress),float(splash.radius),splash.tint,i<MAX_DETAILED_SPLASHES and effects_scale>=.75)
