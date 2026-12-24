extends SceneTree
## Production routes do not rewrite authored paths or footprint metadata.
const Art=preload("res://scripts/world/coast_art.gd")
const Skyline=preload("res://scripts/visual/skyline_assets.gd")
const Traffic=preload("res://scripts/world/traffic_car.gd")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Fit=preload("res://scripts/dev/building_selection_footprint.gd")
const Publication=preload("res://scripts/world/world_publication.gd")
var failures: Array[String]=[]

func _initialize() -> void:call_deferred("run")

func check(label: String,okay: bool) -> void:
	if not okay:
		failures.append(label)
		printerr("FAIL ",label)
	else:print("PASS ",label)

func run() -> void:
	var preview:=Skyline.preview_enabled()
	var identity:=Publication.network_identity()
	var manifest_sha:=FileAccess.get_sha256("res://worlds/active-world.json")
	var art_valid:=true
	for name in Skyline.APPROVED:
		art_valid=art_valid and Skyline.active(name)==preview and (Skyline.drawable(name)!=null)==preview
	check("all reviewed replacements explicit opt-in",art_valid)
	var traffic_valid:=true
	var traffic_shapes: Array=[]
	var commercial:= {6:"res://assets/traffic-original/van.svg",8:"res://assets/traffic-original/pickup.svg",9:"res://assets/traffic-original/box_truck.svg"}
	var transparent:=true
	var original_commercial_aspects:={6:Vector2(256,512),8:Vector2(240,508),9:Vector2(228,504)}
	for index in Traffic.model_count():
		var original: String=Traffic.MODEL_PATHS[index]
		var expected:=original
		var key: String=Skyline.FLEET.get(original.trim_prefix("res://assets/"),"")
		if preview and not key.is_empty():expected="res://assets/Skyline/"+key+".webp"
		elif commercial.has(index):expected=commercial[index]
		var art:=Traffic.appearance_for(index)
		traffic_valid=traffic_valid and not art.is_empty() and art.texture.resource_path==expected
		traffic_shapes.append([index,Traffic.civilian_display_size_px(index),art.source_aspect])
		if commercial.has(index) and not preview:
			var pixels:Image=art.texture.get_image()
			var source_texture:=load(original) as Texture2D
			var source_crop:=Traffic._visible_alpha_bounds(source_texture.get_image())
			# The replacement canvas is authored at fixed dimensions, but
			# physics uses the original crop as imported by this engine.
			transparent=transparent and pixels.get_pixel(0,0).a==0.0 and pixels.get_pixel(pixels.get_width()-1,pixels.get_height()-1).a==0.0 and art.source_aspect==Vector2(source_crop.size) and art.aspect==Vector2(source_crop.size) and art.region.size==Vector2i(original_commercial_aspects[index])
			var box:=pixels.get_used_rect()
			transparent=transparent and box.size.x>=pixels.get_width()-5 and box.size.y>=pixels.get_height()-5
			transparent=transparent and preload("res://scripts/world/coast_scenery.gd").parked_art_for(index).texture==art.texture
	check("all ten real traffic models have their intended art",traffic_valid)
	check("transparent commercial art shares original moving and parked footprint",transparent)
	print("TRAFFIC FOOTPRINTS ",JSON.stringify(traffic_shapes))
	var roster_valid:=true
	for model in Catalog.all():
		roster_valid=roster_valid and str(model.texture).begins_with("res://assets/Vehicles/") and ResourceLoader.exists(str(model.texture),"Texture2D")
	check("all playable vehicle catalog textures stay original",roster_valid and Catalog.all().size()>=74)
	var police_valid:=true
	for model in Traffic.patrol_models():
		var art:=Traffic.patrol_appearance(model)
		police_valid=police_valid and not art.is_empty() and art.texture.resource_path==model.texture
	check("patrol vehicle art stays original",police_valid and not Traffic.patrol_models().is_empty())
	var mapped:=Skyline.original_routes()
	var map_valid:=true
	var fitting_valid:=true
	for relative in mapped:
		var raw:=Art.project_sprite(relative)
		var displayed:=Art.display_sprite(relative,raw)
		map_valid=map_valid and raw!=null and displayed!=null and (raw==displayed)==preview and Art.project_sprite(relative)==raw
		if raw==null or displayed==null:continue
		var kind:="building" if relative.contains("/Buildings/") else "industrial_prop" if relative.contains("/Industrial") else "tree"
		var size:=Vector2(150,230)
		if raw!=displayed:
			var target:=Fit.collision_rect(raw,size,kind,relative)
			var box:=Art.display_rect(relative,raw,displayed,size,kind)
			var normal:=Fit.collision_rect(displayed,Vector2.ONE,kind,relative)
			var fitted:=Rect2(box.position+(normal.position+Vector2(.5,.5))*box.size,normal.size*box.size)
			fitting_valid=fitting_valid and fitted.position.distance_to(target.position)<.01 and fitted.size.distance_to(target.size)<.01
		else:
			fitting_valid=fitting_valid and Art.display_rect(relative,raw,displayed,size,kind)==Rect2(-size*.5,size)
	check("all explicitly authored Blender objects remain resolvable and use correct visual route",map_valid and mapped.size()>=39)
	check("substitute opaque bounds align to unchanged original collision rectangle",fitting_valid)
	var sample:={"kind":"tree","seed":1,"size":[7,7],"p":[0,0]}
	var tree:=Art.generated_canopy(sample)
	check("generated trees use earlier art by default",tree!=null and (tree.resource_path.begins_with("res://assets/Skyline/"))==preview)
	var facade:="Map Building Assets/Buildings/Skyline/Harbor Flats.webp"
	check("explicit facade skin route also opt-in",Skyline.displays_facade(facade)==preview)
	check("world manifest and multiplayer identity unchanged",manifest_sha==FileAccess.get_sha256("res://worlds/active-world.json") and Publication.same_network_identity(identity,Publication.network_identity()))
	print("ORIGINAL ART ROUTING: %s (%s; %d direct mappings, %d playable models, %d patrol models)"%["PASS" if failures.is_empty() else "FAIL","preview" if preview else "production",mapped.size(),Catalog.all().size(),Traffic.patrol_models().size()])
	quit(0 if failures.is_empty() else 1)
