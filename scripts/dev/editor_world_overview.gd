extends Node2D
## Persistent full-world render, independent of the near-camera tile budget.
## Draw once with real CoastChunk artwork/shaders into a bounded texture;
## Keep the whole-world cache at fit zoom; render a camera-sized padded crop
## from the same geometry whenever magnification would expose raster pixels.
const Chunk=preload("res://scripts/world/coast_chunk.gd")
const Scenery=preload("res://scripts/world/coast_scenery.gd")
const Roads=preload("res://scripts/world/coast_roads.gd")
const PPM:=20.0
const MAX_TEXTURE_SIZE:=4096
const VIEW_PADDING_PX:=160.0
const TARGET_DENSITY:=1.5
var viewport: SubViewport
var sprite: Sprite2D
var full_world: Node2D
var extent_m:=Vector2.ZERO
var render_region_px:=Rect2()
var whole_region_px:=Rect2()
var render_density:=0.0
var view_render_count:=0
var road_count:=0
var prop_count:=0
var refresh_count:=0
var build_ms:=0.0
var cache_hit:=false
var _cache_key: String=""
static var _last_clean_key: String=""
static var _last_clean_texture: ImageTexture
var layer_flags: Dictionary={"terrain":true,"roads":true,"scenery":true}

func setup(world: Node2D, cache_key: String="") -> void:
	_cache_key=cache_key
	name="PersistentEditorOverview"
	extent_m=Vector2(world.data.size[0],world.data.size[1])
	whole_region_px=Rect2(Vector2.ZERO,extent_m*PPM)
	render_region_px=whole_region_px
	var ratio:=float(MAX_TEXTURE_SIZE)/maxf(extent_m.x,extent_m.y)
	viewport=SubViewport.new()
	viewport.name="WholeMapRender"
	viewport.size=Vector2i((extent_m*ratio).ceil())
	viewport.disable_3d=true;viewport.transparent_bg=true;viewport.gui_disable_input=true
	viewport.world_2d=World2D.new()
	viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
	add_child(viewport)
	viewport.canvas_transform=Transform2D.IDENTITY.scaled(Vector2(viewport.size)/(extent_m*PPM))
	render_density=minf(float(viewport.size.x)/whole_region_px.size.x,float(viewport.size.y)/whole_region_px.size.y)
	sprite=Sprite2D.new();sprite.name="WholeMapTexture"
	sprite.texture=viewport.get_texture();sprite.centered=false
	if not _cache_key.is_empty() and _cache_key==_last_clean_key and is_instance_valid(_last_clean_texture):
		sprite.texture=_last_clean_texture;cache_hit=true
	sprite.scale=extent_m*PPM/Vector2(viewport.size)
	sprite.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
	sprite.z_index=-7
	add_child(sprite)
	# Build after opening the UI instead of blocking the editor's open call.
	# The previous clean atlas is only a temporary visual, never collision data.
	if cache_hit and DisplayServer.get_name()!="headless":
		get_tree().process_frame.connect(_populate.bind(world),CONNECT_ONE_SHOT)
	else:_populate(world)

func _populate(world: Node2D) -> void:
	if not is_instance_valid(world) or not is_inside_tree():return
	var started:=Time.get_ticks_usec()
	var content: Dictionary={"segments":range(world.data.segments.size()),"props":range(world.data.props.size()),
		"terrain":world.data.terrain,"junctions":range(world.data.junctions.size()),"walls":[],
		"bridges":range(world.data.get("bridges",[]).size()),
		"mountains":range(world.data.terrain.size()).filter(func(i: int)->bool:return bool(world.data.terrain[i].get("barrier",false))),
		"relief":range(world.data.get("relief_faces",[]).size()),"rails":range(world.data.get("mountain_rails",[]).size())}
	full_world=Node2D.new();full_world.set_script(Chunk)
	full_world.name="WholeMapArtwork";full_world.map_render_only=true
	full_world.render_extent_m=extent_m
	full_world.setup(world,Vector2i.ZERO,content)
	viewport.add_child(full_world)
	road_count=full_world.road_batches.size();prop_count=full_world.prop_list.size()
	apply_layers(full_world,layer_flags)
	build_ms=(Time.get_ticks_usec()-started)/1000.0
	refresh()
	if DisplayServer.get_name()!="headless":_finish_atlas()
	else:sprite.texture=viewport.get_texture()

func _finish_atlas() -> void:
	await RenderingServer.frame_post_draw
	if not is_instance_valid(sprite) or not is_instance_valid(viewport):return
	sprite.texture=viewport.get_texture()
	# One bounded image survives scene transitions within the application.
	# Never persist draft-masked views or views with hidden layers.
	if render_region_px!=whole_region_px:return
	if _cache_key.is_empty() or not bool(layer_flags.get("terrain",true)) or not bool(layer_flags.get("roads",true)) or not bool(layer_flags.get("scenery",true)):return
	if not Roads.editor_hidden.is_empty() or not Scenery.editor_hidden.is_empty():return
	if not preload("res://scripts/world/coast_bridges.gd").editor_hidden.is_empty() or not preload("res://scripts/world/coast_mountain_barriers.gd").editor_hidden.is_empty():return
	var image:=viewport.get_texture().get_image()
	if image!=null and not image.is_empty():
		_last_clean_texture=ImageTexture.create_from_image(image);_last_clean_key=_cache_key


## Pure resolution planner: maintain at least display-pixel density whenever
## the bounded target permits it. No allocation grows with world dimensions.
static func plan_region(world_rect: Rect2,center_px: Vector2,screen_px: Vector2,zoom: float,display_scale: float=1.0) -> Dictionary:
	var safe_zoom:=maxf(zoom,.000001)
	var visible_rect:=Rect2(center_px-screen_px*.5/safe_zoom,screen_px/safe_zoom)
	var padded:=visible_rect.grow(VIEW_PADDING_PX/safe_zoom)
	var region:=padded.intersection(world_rect)
	if region.size.x<=0.0 or region.size.y<=0.0:
		return {}
	var target:=safe_zoom*maxf(1.0,display_scale)*TARGET_DENSITY
	var density:=minf(target,float(MAX_TEXTURE_SIZE)/maxf(region.size.x,region.size.y))
	var raster:=Vector2i((region.size*density).ceil()).clamp(Vector2i(2,2),Vector2i(MAX_TEXTURE_SIZE,MAX_TEXTURE_SIZE))
	return {"region":region,"visible":visible_rect.intersection(world_rect),"size":raster,"density":minf(float(raster.x)/region.size.x,float(raster.y)/region.size.y)}


func configure_view(center_px: Vector2,screen_px: Vector2,zoom: float,display_scale: float=1.0) -> void:
	if not is_instance_valid(full_world) or not is_instance_valid(viewport):
		return
	var plan:=plan_region(whole_region_px,center_px,screen_px,zoom,display_scale)
	if plan.is_empty():return
	var required:=zoom*maxf(1.0,display_scale)
	var whole_density:=float(MAX_TEXTURE_SIZE)/maxf(whole_region_px.size.x,whole_region_px.size.y)
	if required<=whole_density:
		if render_region_px!=whole_region_px:
			var full_size:=Vector2i((whole_region_px.size*whole_density).ceil())
			_set_render_region(whole_region_px,full_size)
		return
	# Reuse a padded render across small pans and minor zoom changes. Only
	# render again when pixels would be enlarged or the camera leaves it.
	if render_region_px!=whole_region_px and render_region_px.grow(.05).encloses(plan.visible) and render_density>=minf(required,float(plan.density)) and render_density<=float(plan.density)*1.8:
		return
	_set_render_region(plan.region,plan.size)


# While a zoomed detail tile is arriving, keep the whole-world texture.
# A camera-sized high-density atlas is expensive and would be thrown away
# by the very next completed native tile. If the previous view was itself
# an overview crop, restore the complete fallback once, not on each pan.
func ensure_whole_fallback()->void:
	if not is_instance_valid(full_world) or not is_instance_valid(viewport) or render_region_px==whole_region_px:return
	var full_density:=float(MAX_TEXTURE_SIZE)/maxf(whole_region_px.size.x,whole_region_px.size.y)
	_set_render_region(whole_region_px,Vector2i((whole_region_px.size*full_density).ceil()))

func _set_render_region(region: Rect2,raster: Vector2i) -> void:
	if region==render_region_px and viewport.size==raster:return
	render_region_px=region
	viewport.size=raster
	var ratio:=Vector2(raster)/region.size
	var canvas:=Transform2D.IDENTITY.scaled(ratio)
	canvas.origin=-region.position*ratio
	viewport.canvas_transform=canvas
	render_density=minf(ratio.x,ratio.y)
	sprite.texture=viewport.get_texture()
	sprite.position=region.position
	sprite.scale=region.size/Vector2(raster)
	cache_hit=false
	view_render_count+=1
	viewport.render_target_update_mode=SubViewport.UPDATE_ONCE


## Baked parking and guardrail artwork lives inside explicit clip Controls.
## Queue their actual drawing canvases, not only the non-drawing holders.
static func is_scenery_clip(node:Node)->bool:
	var label:=str(node.name)
	return label.begins_with("AuthoredParkingClip_") or label=="GuardrailClip" or label.begins_with("GuardrailClipLayer_")

static func redraw_scenery(chunk:Node)->void:
	if not is_instance_valid(chunk):return
	for child in chunk.get_children():
		if child.get_script()==Scenery or child.get_script()==preload("res://scripts/world/coast_shadows.gd") or child.get_script()==preload("res://scripts/world/waterfall_flow_batch.gd"):
			child.queue_redraw()
		elif is_scenery_clip(child):
			for art in child.get_children():
				if art.get_script()==Scenery:art.queue_redraw()

static func apply_layers(chunk: Node2D, flags: Dictionary) -> void:
	chunk.show_terrain=bool(flags.get("terrain",true))
	chunk.queue_redraw()
	for child in chunk.get_children():
		var script: Script=child.get_script()
		if script==Roads or child.name in ["StreetDetails","BeachBoardwalk","BridgeDeckClip","BridgeRailsClip"]:child.visible=bool(flags.get("roads",true))
		elif script==Scenery or script==preload("res://scripts/world/coast_shadows.gd") or is_scenery_clip(child):child.visible=bool(flags.get("scenery",true))
		elif child.name=="MountainArtworkClip":child.visible=bool(flags.get("terrain",true))
		elif script==preload("res://scripts/world/coast_relief.gd"):
			child.visible=bool(flags.get("terrain",true)) if child.render_stage==0 else bool(flags.get("roads",true))

func set_layers(flags: Dictionary) -> void:
	if layer_flags==flags:return
	layer_flags=flags.duplicate()
	if cache_hit and not is_instance_valid(full_world) and (not bool(flags.get("terrain",true)) or not bool(flags.get("roads",true)) or not bool(flags.get("scenery",true))):sprite.texture=viewport.get_texture()
	if is_instance_valid(full_world):apply_layers(full_world,flags)
	refresh()

func refresh() -> void:
	if not is_instance_valid(viewport) or not is_instance_valid(full_world):return
	refresh_count+=1
	if is_instance_valid(full_world):
		full_world.queue_redraw()
		full_world.redraw_bridges()
		full_world.redraw_mountains()
		for child in full_world.get_children():
			if child is CanvasItem:child.queue_redraw()
		redraw_scenery(full_world)
	viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
