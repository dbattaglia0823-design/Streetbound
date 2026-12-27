extends Node2D
## Static cartography cache. Moving the view translates this node; redraws occur
## only on zoom changes or when a detailed view leaves its padded cache area.
var model: RefCounted
var center := Vector2.ZERO
var viewport_size := Vector2(960,700)
var ppm := 0.15
var miniature := false
# Native-size map markers/labels for the existing HUD; the pause-only
# high-DPI map sets this to 2 so downsampling stays readable.
var label_scale := 1.0
var cache_area := Rect2()
var redraw_count := 0
var drawn_props := 0
var label_boxes: Array[Rect2] = []
var road_label_count := 0
var font: Font = ThemeDB.fallback_font
# Wide-area zoom preserves world palette and geometry. Detailed zoom
# switches to real CoastChunk nodes, not a separately styled road raster.
const ROAD_COLORS = {"highway":Color("58656c"),"arterial":Color("58656c"),"local":Color("58656c"),"rural":Color("58656c"),"mountain":Color("58656c"),"track":Color("58656c"),"gravel":Color("a1947d"),"driveway":Color("58656c")}
const ICON_COLORS = {"garage":Color("385b59"),"workshop":Color("647a69"),"dealer":Color("b88d58"),"fuel":Color("bd845f"),"race":Color("986e64"),"marina":Color("568b9c"),"view":Color("6e8e71")}
const Relief = preload("res://assets/scenery/mountain-relief-map.png")
const Mirror = preload("res://scripts/world/coast_map_world_mirror.gd")
const Art = preload("res://scripts/world/coast_art.gd")
const DowntownPilot = preload("res://scripts/world/downtown_block_pilot.gd")
const BridgeArt=preload("res://scripts/world/coast_bridges.gd")
const MountainGeometry=preload("res://scripts/world/mountain_barrier_geometry.gd")
var _mountain_cache: Dictionary={}
var world: MorrowCoast
var mirror: Node2D
var mirror_enabled := false
var lightweight:=false
var tiles:Node2D
var _last_gameplay_chunk_builds:=-1
const TileRenderer=preload("res://scripts/world/coast_minimap_tiles.gd")

# Keep the native world underlay separate from the live player, traffic,
# route and marker layers. The existing translation window is 70 pixels.
var _surface: SubViewport
var _sheet: Sprite2D
var _field: ColorRect
# A smaller same-world viewport repaints changing weather/water pixels in
# the active crop. It is not a flattened map or second geometry renderer.
# The base padded sheet remains exact and valid for static translation.
const PATCH_MARGIN_PX:=24
var _patch_surface:SubViewport
var _patch_sheet:Sprite2D
var _patch_rect:=Rect2()
# Automatic driving rebases paint only the exact native crop. The padded
# geometry cache still covers the full translation window, but the stale
# base raster from the previous projection is never shown.
var _motion_crop_only:=false
var patch_refreshes:=0
var full_refreshes:=0
var _painted_chunks := -1
# A raster is identified by its *projection*, not just its chunk contents.
# Two origins using the same resident cells produce different pixels.
var _painted_center := Vector2.INF
var _painted_ppm := -1.0
var _painted_dimensions := Vector2.ZERO
var _painted_surface_size := Vector2i.ZERO
var _painted_grade := -1
var _sample_time := 0.0
var _last_ground_sample:=PackedFloat32Array()
var _base_ground_sample:=PackedFloat32Array()
var surface_refreshes:=0
const GroundFinish=preload("res://scripts/visual/motor_finish.gd")
const GroundRoad=preload("res://scripts/world/road_surface.tres")
# Less than one normalized 8-bit color step. Compare to the last painted
# state (never the previous sample) so slow changes accumulate and repaint.
const GROUND_INPUT_EPSILON:=.0025

func _ready() -> void:
	physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF
	texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	if lightweight:
		tiles=TileRenderer.new()
		tiles.setup(model.data)
		add_child(tiles)
		set_process(false)
		return
	mirror=Node2D.new()
	mirror.set_script(Mirror)
	mirror.world=world
	mirror.miniature_detail=miniature
	mirror.physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF
	if not miniature or DisplayServer.get_name()=="headless":
		add_child(mirror)
		set_process(false)
		return
	# The native mirror builds pending chunks in its default-priority
	# process callback. Record the terrain paint after that callback so a
	# raster containing its new geometry is not redundantly requested on
	# the following frame. View projection and immediate resize/rebase
	# requests remain unchanged.
	process_priority=1
	_surface=SubViewport.new()
	_surface.name="MinimapTerrain"
	_surface.disable_3d=true
	_surface.gui_disable_input=true
	_surface.render_target_update_mode=SubViewport.UPDATE_DISABLED
	var padding:=Vector2.ONE*Mirror.CACHE_PADDING_PX
	add_child(_surface)
	_surface.canvas_transform=Transform2D(0.0,padding)
	# Match CoastMapView's z=0 field. Negative layers (including underground
	# passes) would otherwise appear above the background in the composite.
	_field=ColorRect.new()
	_field.position=-padding
	_field.color=Color("a3b789")
	_surface.add_child(_field)
	_surface.add_child(mirror)
	_sheet=Sprite2D.new()
	_sheet.centered=false
	_sheet.position=-padding
	_sheet.z_as_relative=false
	_sheet.z_index=mirror.z_index
	_sheet.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
	_sheet.texture=_surface.get_texture()
	add_child(_sheet)
	_patch_surface=SubViewport.new()
	_patch_surface.name="MinimapAnimatedCrop"
	_patch_surface.disable_3d=true
	_patch_surface.gui_disable_input=true
	_patch_surface.world_2d=_surface.find_world_2d()
	_patch_surface.render_target_update_mode=SubViewport.UPDATE_DISABLED
	add_child(_patch_surface)
	_patch_sheet=Sprite2D.new()
	_patch_sheet.centered=false
	_patch_sheet.z_as_relative=false
	_patch_sheet.z_index=_sheet.z_index
	_patch_sheet.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
	_patch_sheet.texture=_patch_surface.get_texture()
	_patch_sheet.hide()
	add_child(_patch_sheet)
	get_viewport().size_changed.connect(_resize_surface)

func _resize_surface() -> void:
	if not mirror_enabled: return
	# Match the HUD's 2x–4x resolution, including after a display resize.
	var parent_view := get_viewport() as SubViewport
	var density := 1
	if parent_view != null and parent_view.size_2d_override.x > 0:
		density = maxi(1, roundi(float(parent_view.size.x) / parent_view.size_2d_override.x))
	var padded := Vector2i(viewport_size.ceil()) + Vector2i.ONE * int(Mirror.CACHE_PADDING_PX * 2)
	if _surface.size_2d_override!=padded or _surface.size!=padded*density:
		_surface.size_2d_override = padded
		_surface.size_2d_override_stretch = true
		_surface.size = padded * density
		_sheet.scale = Vector2.ONE / density
		_field.size = Vector2(padded)
		_surface.render_target_update_mode = SubViewport.UPDATE_ONCE
		_painted_chunks = -1
		_patch_sheet.hide()
		_patch_rect=Rect2()
	var patch_size:=Vector2i(viewport_size.ceil())+Vector2i.ONE*PATCH_MARGIN_PX*2
	if _patch_surface.size_2d_override!=patch_size or _patch_surface.size!=patch_size*density:
		_patch_surface.size_2d_override=patch_size
		_patch_surface.size_2d_override_stretch=true
		_patch_surface.size=patch_size*density
		_patch_sheet.scale=Vector2.ONE/density
		_patch_sheet.hide()
		_patch_rect=Rect2()

func _visible_padded_crop()->Rect2:
	return Rect2(Vector2.ONE*Mirror.CACHE_PADDING_PX-position,viewport_size)

func _request_patch_repaint(count:=true)->void:
	# Snap the new viewport origin to the exact same logical pixel grid as
	# the full padded texture. Same CanvasItems + world_2d + density;
	# only the canvas crop differs, including native signed grade/z layers.
	var patch_size:=Vector2(_patch_surface.size_2d_override)
	var padded_size:=Vector2(_surface.size_2d_override)
	var top:=(_visible_padded_crop().position-Vector2.ONE*PATCH_MARGIN_PX).floor().clamp(Vector2.ZERO,padded_size-patch_size)
	_patch_rect=Rect2(top,patch_size)
	_patch_surface.canvas_transform=Transform2D(0.0,Vector2.ONE*Mirror.CACHE_PADDING_PX-top)
	_patch_sheet.position=top-Vector2.ONE*Mirror.CACHE_PADDING_PX
	_patch_sheet.show()
	_patch_surface.render_target_update_mode=SubViewport.UPDATE_ONCE
	if count:patch_refreshes+=1

static func ground_requires_repaint(previous:PackedFloat32Array,current:PackedFloat32Array,animated:bool)->bool:
	if animated or previous.size()!=current.size():return true
	for i in current.size():
		if absf(current[i]-previous[i])>GROUND_INPUT_EPSILON:return true
	return false

func _ground_sample()->PackedFloat32Array:
	# Do not synchronously query global GPU shader state; the shared finish
	# controller already holds the source values. These are the real shader
	# inputs (sky, reflections, quality and wet road material).
	return PackedFloat32Array([GroundFinish.sun.x,GroundFinish.sun.y,
		GroundFinish.night,GroundFinish.moisture if GroundFinish.reflections else 0.0,
		float(GroundRoad.get_shader_parameter("surface_wetness")),
		float(GroundRoad.get_shader_parameter("rainfall")),
		1.0 if GroundFinish.grading else 0.0,GroundFinish.world_detail])

## Convert the live translated crop back to its exact map-metre footprint.
## A one-pixel conservative border covers antialiased water at the edge.
func visible_terrain_area()->Rect2:
	return Rect2(center-position/ppm-viewport_size*.5/ppm,viewport_size/ppm).grow(1.0/ppm)

func _process(dt:float)->void:
	if not mirror_enabled or not is_visible_in_tree():return
	_sample_time+=dt
	mirror.sync_grade_visibility()
	# Repaint immediately on real geometry changes, and still sample changing
	# weather every half second. An inland dry static map needs no redundant
	# full-resolution nested viewport render when the shader inputs didn't
	# change perceptibly. Water and wet rain keep their original animation
	# sampling, and the cursor/traffic/routes remain on the live parent map.
	var projection_changed:bool=_painted_center!=center or _painted_ppm!=ppm or _painted_dimensions!=viewport_size or _painted_surface_size!=_surface.size
	var geometry_changed:bool=_painted_chunks!=mirror.built_count or projection_changed or _painted_grade!=mirror.grade_revision
	# Offscreen padded water has no effect on the current displayed pixels.
	# Detect its first entry immediately, including translated cached views.
	var water_now:bool=mirror.animated_water_visible(visible_terrain_area())
	var water_entered:bool=water_now and not mirror.contains_animated_water
	mirror.contains_animated_water=water_now
	# A previously painted dynamic crop must continue covering every
	# displayed pixel. Fast movement can consume its margin before the
	# ordinary .5s weather sample; request a new exact crop immediately.
	var crop_escape:bool=(_patch_sheet.visible or _motion_crop_only) and not _patch_rect.encloses(_visible_padded_crop().grow(1.0))
	if not geometry_changed and not water_entered and not crop_escape and _sample_time<.5:return
	if get_viewport() is SubViewport and get_viewport().render_target_update_mode==SubViewport.UPDATE_DISABLED:return
	var current:=_ground_sample()
	var animated:bool=mirror.contains_animated_water or (current[4]>.005 and current[5]>0.0)
	_sample_time=0.0
	# If animation has left the visible view and the padded base still
	# matches the material inputs, it already contains every dry pixel.
	if not _motion_crop_only and not geometry_changed and not animated and _patch_sheet.visible and not ground_requires_repaint(_base_ground_sample,current,false):
		_patch_sheet.hide()
		_patch_rect=Rect2()
		_last_ground_sample=current
		return
	if not geometry_changed and not crop_escape and not ground_requires_repaint(_last_ground_sample,current,animated):return
	if _motion_crop_only:
		# Never draw a 414px padded sheet at a moving rebase. All map
		# layers, shaders, density and grade are unchanged; only the
		# framebuffer crop is smaller. Keep it covering live translation.
		_sheet.hide()
		_surface.render_target_update_mode=SubViewport.UPDATE_DISABLED
		_request_patch_repaint()
	elif geometry_changed:
		# New geometry/projection/grade has to repaint the whole padded base.
		_patch_sheet.hide()
		_patch_rect=Rect2()
		_surface.render_target_update_mode=SubViewport.UPDATE_ONCE
		full_refreshes+=1
		_base_ground_sample=current
	else:
		_request_patch_repaint()
	_painted_chunks=mirror.built_count
	_painted_center=center
	_painted_ppm=ppm
	_painted_dimensions=viewport_size
	_painted_surface_size=_surface.size
	_painted_grade=mirror.grade_revision
	_last_ground_sample=current
	surface_refreshes+=1

func point(p: Vector2) -> Vector2:
	return (p-center)*ppm+viewport_size*.5

func mapped(path: PackedVector2Array) -> PackedVector2Array:
	var result := PackedVector2Array()
	for p in path: result.append(point(p))
	return result

func configure(next_center: Vector2, scale_value: float, dimensions: Vector2, motion_rebase:=false) -> void:
	center=next_center
	ppm=scale_value
	viewport_size=dimensions
	var overview := not miniature and ppm<.35
	cache_area=Rect2(-Vector2.ONE*100,model.extent+Vector2.ONE*200) if overview else Rect2(center-viewport_size*.5/ppm,viewport_size/ppm).grow(120/ppm)
	position=Vector2.ZERO
	if lightweight:
		# Only labels rebase. Tiles use stable world coordinates and never
		# recreate a terrain viewport or synchronously build road chunks.
		project_tiles(center)
		queue_redraw()
		return
	# No saved image: regenerate visible cells from current startup world
	# data. Both views use this identical mirror and therefore agree.
	mirror_enabled=mirror.configure(center,ppm,viewport_size,model.extent)
	if _surface!=null:
		_motion_crop_only=motion_rebase and mirror_enabled
		_sheet.visible=mirror_enabled and not _motion_crop_only
		_patch_sheet.hide()
		_patch_rect=Rect2()
		_resize_surface()
		# The nested viewport texture is a render dependency of the parent
		# map texture. Explicitly request its repaint when the new origin is
		# adopted, even if there are no new chunks or weather changes. Never
		# display the previous terrain raster under a newly centered cursor.
		if mirror_enabled and get_viewport().render_target_update_mode != SubViewport.UPDATE_DISABLED:
			if _motion_crop_only:
				_surface.render_target_update_mode=SubViewport.UPDATE_DISABLED
				_request_patch_repaint(false)
			else:_surface.render_target_update_mode=SubViewport.UPDATE_ONCE
	queue_redraw()

func project_tiles(view_center:Vector2)->void:
	if is_instance_valid(tiles):
		var grade:int=world.viewed_road_layer if is_instance_valid(world) else 0
		if is_instance_valid(world):
			tiles.gameplay_busy=not world.pending.is_empty() or (_last_gameplay_chunk_builds>=0 and world.chunk_build_count!=_last_gameplay_chunk_builds)
			_last_gameplay_chunk_builds=world.chunk_build_count
		tiles.project(center,view_center,ppm,viewport_size,grade)

func label(value: String, at: Vector2, size: int, color: Color, angle := 0.0) -> bool:
	size = maxi(1, roundi(size * label_scale))
	var dimensions := font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,size)
	var rect := Rect2(at-Vector2(dimensions.x*.5,dimensions.y*.7),dimensions).grow(4)
	if absf(angle)>.05:
		rect=Rect2(at-Vector2(dimensions.x*.5,dimensions.x*.17+size*.5),Vector2(dimensions.x,dimensions.x*.34+size))
	for existing in label_boxes:
		if rect.intersects(existing): return false
	label_boxes.append(rect)
	draw_set_transform(at,angle)
	var start := Vector2(-dimensions.x*.5,size*.33)
	draw_string_outline(font,start,value,HORIZONTAL_ALIGNMENT_LEFT,-1,size,3,Color("eeeada"))
	draw_string(font,start,value,HORIZONTAL_ALIGNMENT_LEFT,-1,size,color)
	draw_set_transform(Vector2.ZERO)
	return true

func road_width(road: Dictionary) -> float:
	var minimum := 3.7 if road.kind=="highway" else (2.6 if road.kind=="arterial" else 1.25)
	return maxf(float(road.width)*ppm,minimum)

func _draw() -> void:
	if model==null: return
	redraw_count+=1
	drawn_props=0
	road_label_count=0
	label_boxes.clear()
	if lightweight or mirror_enabled:
		_draw_map_labels()
		return
	var overview := not miniature and ppm<.35
	var bounds := Rect2(point(cache_area.position),cache_area.size*ppm)
	draw_rect(bounds,Color("a3b789"))
	var terrain_entries: Array[Dictionary] = model.terrain_in(cache_area,overview)
	for terrain in terrain_entries:
		# Same source terrain colors and order as CoastChunk._draw().
		var color: Color = terrain.color
		var polygon := mapped(terrain.path)
		if polygon.size()>2: draw_colored_polygon(polygon,color)
		if terrain.kind=="contour" and overview:
			polygon.append(polygon[0])
			draw_polyline(polygon,Color("a7b49e"),.65,true)
	# Shared hillshade makes the atlas describe the same massif as the drive.
	draw_texture_rect(Relief,Rect2(point(Vector2.ZERO),Vector2(2800,2400)*ppm),false,Color(1,1,1,.75))
	# Water stays level and readable beneath bridges and shoreline routes.
	for terrain in terrain_entries:
		if terrain.kind in ["ocean","water"]:
			draw_colored_polygon(mapped(terrain.path),Color("8fb9bc"))
	# Parcels, footprints, gardens and optional individual tree crowns.
	for index in model.props_in(cache_area):
		var prop: Dictionary = model.data.props[index]
		var p: Vector2 = model.v(prop.p)
		if not cache_area.grow(50).has_point(p): continue
		var kind := str(prop.kind)
		var pos := point(p)
		var dimensions: Vector2 = model.v(prop.size)*ppm
		if kind in ["tree","pine","palm"]:
			if overview and index%11!=0: continue
			# Forest density reads at this scale without drawing every canopy.
			if miniature and index%4!=0: continue
			draw_circle(pos,maxf(0.65,dimensions.x*.43),Color("7f9c7e") if kind!="pine" else Color("789581"))
			drawn_props+=1
			continue
		if kind in ["lamp","start_line","finish_line"]: continue
		draw_set_transform(pos,float(prop.angle))
		var rect := Rect2(-dimensions*.5,dimensions)
		if kind=="field":
			draw_rect(rect,Color(prop.color).lightened(.07))
			draw_rect(rect,Color("a4ae87"),false,.6)
			if ppm>.4:
				for row in range(int(dimensions.y/5)):
					var y := -dimensions.y*.5+row*5
					draw_line(Vector2(-dimensions.x*.47,y),Vector2(dimensions.x*.47,y),Color("b3b88d"),.6)
		elif kind in ["garden","planter","island"]:
			draw_rect(rect,Color("9bb18b"))
		elif kind in ["lot","forecourt"]:
			draw_rect(rect,Color("464f52"))
			if ppm>.4 and kind=="lot":
				for i in 8:
					var x := -dimensions.x*.4+i*dimensions.x*.105
					for side in [-1.0,1.0]: draw_line(Vector2(x,side*dimensions.y*.4),Vector2(x,side*dimensions.y*.23),Color("e7e6d5"),.8)
		elif kind=="rock":
			if not overview: draw_circle(Vector2.ZERO,maxf(1,dimensions.x*.4),Color("a2ab9b"))
		elif kind=="dock": draw_rect(rect,Color("b59e7d"))
		elif kind=="parked_car":
			if ppm>.55: draw_rect(rect,Color("829c9c"))
		else:
			# At whole-region zoom these roofs are just a few pixels.
			# Reuse the real asset instead of drawing a fictional tan box
			# wherever sufficient screen resolution is available.
			var texture: Texture2D = DowntownPilot.sprite(
				int(prop.downtown_pilot_style)) if prop.has("downtown_pilot_style") else \
				Art.sprite(str(prop.get("asset_kind", kind)), int(prop.seed))
			if texture != null and minf(dimensions.x, dimensions.y) >= 2.5:
				draw_texture_rect(texture, rect, false)
			else:
				draw_rect(rect,Color(prop.color))
		draw_set_transform(Vector2.ZERO)
		drawn_props+=1
	_draw_bridges(0)
	# Roads draw over parcels. True widths emerge naturally as you zoom in.
	for stage in 2:
		for entry in model.roads:
			if not cache_area.intersects(entry.bounds): continue
			var road: Dictionary = entry.source
			var path := mapped(entry.path)
			var width := road_width(road)
			draw_polyline(path,Color("c0bea5") if stage==0 else ROAD_COLORS.get(road.kind,Color("58656c")),width+2.0 if stage==0 else width,true)
	for junction in model.data.junctions:
		var p: Vector2 = model.v(junction.p)
		if cache_area.has_point(p): draw_colored_polygon(mapped(model.path_of(junction.polygon)),Color("58656c"))
	_draw_bridges(1)
	var mountain_cache: Dictionary=world.mountain_art_cache if is_instance_valid(world) else _mountain_cache
	for region in model.data.terrain:
		if MountainGeometry.solid(region) and MountainGeometry.bounds(MountainGeometry.polygon(region)).grow(40).intersects(cache_area,true):
			MountainGeometry.draw_art(self,region,mountain_cache,center,ppm,viewport_size*.5)
	_draw_map_labels()

func _draw_bridges(stage: int) -> void:
	draw_set_transform(viewport_size*.5-center*ppm,0,Vector2.ONE*ppm/20.0)
	for bridge in model.data.bridges:
		var path: PackedVector2Array=model.path_of(bridge.points)
		if not model.bounds_of(path).grow(float(bridge.width)+8).intersects(cache_area,true):continue
		BridgeArt.draw_span(self,bridge,Vector2.ZERO,stage,model.data.junctions)
	draw_set_transform(Vector2.ZERO)

func _draw_map_labels() -> void:
	var overview := not miniature and ppm < .35
	# Region names reserve space before street/landmark labels.
	if not miniature:
		for district in model.data.districts:
			var p: Vector2 = model.v(district.p)
			if cache_area.has_point(p): label(str(district.name),point(p)+Vector2(0,-52)*label_scale,19,Color("3f5f51"))
	# Landmarks get distinct pictograms; names use collision-aware callouts.
	for poi in model.data.pois:
		var p: Vector2 = model.poi_marker_position(poi)
		if not cache_area.has_point(p): continue
		var pos := point(p)
		var category: String = model.poi_type(poi)
		icon(pos,category,7.0 if miniature else 8.0)
		if miniature:
			continue
		var name := str(poi.name)
		for offset in [Vector2(0,-19),Vector2(0,24),Vector2(0,-35),Vector2(0,39)]:
			if label(name,pos+offset*label_scale,11 if miniature else 12,Color("314e49")): break
	if miniature:
		return
	# One label per named street, selecting the longest visible piece.
	var chosen: Dictionary = {}
	for entry in model.roads:
		var road: Dictionary = entry.source
		if not cache_area.intersects(entry.bounds) or road.kind=="driveway": continue
		if overview and not road.kind in ["highway","arterial","mountain"]: continue
		if not chosen.has(road.name) or float(chosen[road.name].length)<float(entry.length): chosen[road.name]=entry
	for name in chosen:
		var entry: Dictionary = chosen[name]
		var path: PackedVector2Array = entry.path
		for fraction in [.5,.28,.72]:
			var index := mini(path.size()-2,maxi(1,int(path.size()*fraction)))
			if not cache_area.has_point(path[index]): continue
			var angle := (path[index+1]-path[index-1]).angle()
			if angle>PI/2: angle-=PI
			if angle<-PI/2: angle+=PI
			if miniature and road_label_count>=3: break
			if label(name,point(path[index])+Vector2(0,-8)*label_scale,10 if miniature else 12,Color("5a6b60"),angle):
				road_label_count+=1
				break
	draw_set_transform(Vector2.ZERO)

func icon(at: Vector2, category: String, radius: float) -> void:
	# Scale icon and its glyph together in high-resolution pause previews.
	draw_set_transform(at, 0.0, Vector2.ONE * label_scale)
	var local_at := Vector2.ZERO
	draw_circle(local_at,radius+1.7,Color("f5edd9"))
	draw_circle(local_at,radius,ICON_COLORS.get(category,Color("54776a")))
	var ink := Color("faf2df")
	match category:
		"garage":
			draw_polyline(PackedVector2Array([local_at+Vector2(-4,0),local_at+Vector2(0,-4),local_at+Vector2(4,0)]),ink,1.4,true)
			draw_rect(Rect2(local_at+Vector2(-3,-.5),Vector2(6,5)),ink,false,1.2)
		"fuel":
			draw_rect(Rect2(local_at+Vector2(-3,-4),Vector2(4.5,8)),ink,false,1.3)
			draw_line(local_at+Vector2(2,-2),local_at+Vector2(4,2),ink,1.2,true)
		"race":
			draw_line(local_at+Vector2(-3,5),local_at+Vector2(-3,-4),ink,1.2,true)
			for x in 3:
				for y in 2:
					if (x+y)%2==0: draw_rect(Rect2(local_at+Vector2(-2+x*2,-4+y*2),Vector2(2,2)),ink)
		"marina":
			draw_line(local_at+Vector2(0,-4),local_at+Vector2(0,3),ink,1.2,true)
			draw_arc(local_at,4,.1,PI-.1,12,ink,1.2,true)
		"view":
			draw_polyline(PackedVector2Array([local_at+Vector2(-5,3),local_at+Vector2(-1,-3),local_at+Vector2(1,0),local_at+Vector2(3,-2),local_at+Vector2(5,3)]),ink,1.3,true)
		"dealer": draw_colored_polygon(PackedVector2Array([local_at+Vector2(0,-4),local_at+Vector2(4,0),local_at+Vector2(0,4),local_at+Vector2(-4,0)]),ink)
		_: draw_line(local_at+Vector2(-3,3),local_at+Vector2(3,-3),ink,2,true)
	draw_set_transform(Vector2.ZERO)
