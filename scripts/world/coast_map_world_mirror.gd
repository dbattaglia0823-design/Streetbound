extends Node2D
## The mini-map/zoomed atlas reuses the EXACT playable CoastChunk draw code.
## Each chunk is rebuilt from world.data on game launch; no PNG snapshot,
## persistent baked atlas or approximate second building/road renderer.
const Scenery=preload("res://scripts/world/coast_scenery.gd")
const Chunk = preload("res://scripts/world/coast_chunk.gd")
const DealerPavement = preload("res://scripts/world/dealership_pavement.gd")
const DealerBuilding = preload("res://scripts/world/dealership_building.gd")
const WORLD_PPM := 20.0
const CACHE_PADDING_PX := 85.0
const MAX_CACHED_CELLS := 64
const BUILD_PER_FRAME := 3

var world: MorrowCoast
var chunks: Dictionary = {}
var dealers: Dictionary = {}
var requested: Dictionary = {}
var pending: Array[Vector2i] = []
var available := false
var built_count := 0
var miniature_detail := false
var contains_animated_water:=false
var animated_water_bounds:Array[Rect2]=[]
var scenery_cull_rebuilds:=0
var scenery_cull_reuses:=0
var _padded_render_area:=Rect2()
var grade_revision:=0
var _viewed_grade:=Vector2i(999,999)

func sync_grade_visibility()->void:
	if not is_instance_valid(world):return
	var grade:=Vector2i(world.viewed_road_layer,world.overhead_road_layer)
	if grade==_viewed_grade:return
	_viewed_grade=grade
	for chunk in chunks.values():
		if is_instance_valid(chunk):chunk.update_grade_visibility(grade.x,grade.y)
	grade_revision+=1


func _ready() -> void:
	# Negative z hid ALL world tiles behind the enclosing Control/panel
	# background. Use an absolute layer ABOVE its background (z=0), but
	# BELOW the atlas ink labels (z=15), markers and navigation.
	# Child road/scenery layers occupy z=1..8 and keep world ordering.
	z_as_relative = false
	z_index = 1
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


static func region_cells(center_m: Vector2, ppm: float, size_px: Vector2,
		chunk_m: float, extent_m: Vector2) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if ppm <= 0.0 or chunk_m <= 0.0:
		return result
	var half_m := (size_px * .5 + Vector2.ONE * CACHE_PADDING_PX) / ppm
	var first := Vector2i(((center_m - half_m) / chunk_m).floor())
	var last := Vector2i(((center_m + half_m) / chunk_m).floor())
	var maximum := Vector2i((extent_m / chunk_m).ceil())
	for y in range(maxi(0, first.y), mini(maximum.y, last.y + 1)):
		for x in range(maxi(0, first.x), mini(maximum.x, last.x + 1)):
			result.append(Vector2i(x, y))
	result.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var c := center_m / chunk_m
		return Vector2(a).distance_squared_to(c) < Vector2(b).distance_squared_to(c))
	return result


## Source terrain bounds stay in metres. Only *visible* water can require
## animated rendering -- the padded raster exists to permit translation.
static func animated_terrain_bounds(terrain:Dictionary)->Rect2:
	if not str(terrain.get("kind","")) in ["ocean","water","lake","foam","riverbank"]:return Rect2()
	var points:Array=terrain.get("points",[])
	if points.is_empty():return Rect2()
	var bounds:=Rect2(Vector2(float(points[0][0]),float(points[0][1])),Vector2.ZERO)
	for point in points:bounds=bounds.expand(Vector2(float(point[0]),float(point[1])))
	return bounds

static func animated_terrain_in_area(terrain:Dictionary,area:Rect2)->bool:
	var bounds:=animated_terrain_bounds(terrain)
	return bounds.has_area() and area.intersects(bounds,true)

func animated_water_visible(area:Rect2)->bool:
	for bounds in animated_water_bounds:
		if area.intersects(bounds,true):return true
	return false

## Return false for wide overviews, which use the inexpensive cartographic
## layer from the same data. Detailed views use native game artwork/shaders.
func configure(center_m: Vector2, ppm: float, dimensions: Vector2,
		extent_m: Vector2) -> bool:
	if not is_instance_valid(world):
		_clear()
		available = false
		visible = false
		return false
	var needed := region_cells(center_m, ppm, dimensions,
		world.chunk_m, extent_m)
	available = needed.size() > 0 and needed.size() <= MAX_CACHED_CELLS
	contains_animated_water=false
	animated_water_bounds.clear()
	visible = available
	if not available:
		_clear()
		return false
	position = dimensions * .5 - center_m * ppm
	scale = Vector2.ONE * (ppm / WORLD_PPM)
	var desired: Dictionary = {}
	var half_m:=(dimensions*.5+Vector2.ONE*CACHE_PADDING_PX)/ppm
	var padded_area:=Rect2(center_m-half_m,half_m*2.0)
	_padded_render_area=padded_area
	for index in needed:
		desired[index] = true
		var cell:Dictionary=world.data.chunks.get("%d,%d"%[index.x,index.y],{})
		for terrain in cell.get("terrain",[]):
			var bounds:=animated_terrain_bounds(terrain)
			if bounds.has_area() and padded_area.intersects(bounds,true):animated_water_bounds.append(bounds)
	contains_animated_water=animated_water_visible(Rect2(center_m-dimensions*.5/ppm,dimensions/ppm))
	requested = desired
	for index in chunks.keys():
		if not requested.has(index):
			chunks[index].queue_free()
			chunks.erase(index)
	for chunk in chunks.values():_apply_scenery_cull(chunk)
	pending.clear()
	for index in needed:
		if not chunks.has(index):
			pending.append(index)
	_sync_dealerships(center_m, ppm, dimensions)
	return true


func _apply_scenery_cull(node:Node)->void:
	if not miniature_detail or not _padded_render_area.has_area():return
	if node.has_method("set_map_render_cull"):
		var origin:Vector2=node.get("origin_m")
		var local:=Rect2((_padded_render_area.position-origin)*WORLD_PPM,_padded_render_area.size*WORLD_PPM)
		if bool(node.get("map_render_cull_enabled")) and node.get("map_render_cull_region")==local:return
		# Recentring changes the rect, not necessarily the actual draw list.
		# Preserve the exact native predicate and source order, and avoid
		# clearing/rebuilding CanvasItem commands when membership is identical.
		var props:Array=node.get("prop_list")
		var members:=PackedByteArray()
		members.resize(props.size())
		for i in props.size():members[i]=1 if Scenery.editor_prop_may_render_in(props[i],local,origin) else 0
		if bool(node.get("map_render_cull_enabled")) and node.get_meta("map_cull_membership",null)==members:
			node.set("map_render_cull_region",local)
			scenery_cull_reuses+=1
		else:
			node.set_meta("map_cull_membership",members)
			node.call("set_map_render_cull",local,true)
			scenery_cull_rebuilds+=1
	for child in node.get_children():_apply_scenery_cull(child)

func _clear() -> void:
	pending.clear()
	requested.clear()
	for chunk in chunks.values():
		chunk.queue_free()
	chunks.clear()
	for pair in dealers.values():
		for piece in pair:
			piece.queue_free()
	dealers.clear()


func _sync_dealerships(center_m: Vector2, ppm: float,
		dimensions: Vector2) -> void:
	# Dealerships are independent of world chunks: reuse their real
	# above-road storefront and below-road paved entrance layers, too.
	if not is_instance_valid(world.dealerships):
		return
	var half := (dimensions * .5 + Vector2.ONE * CACHE_PADDING_PX) / ppm
	var area := Rect2(center_m - half, half * 2.0).grow(75.0)
	var wanted: Dictionary = {}
	for site in world.dealerships.sites:
		var p := Vector2(float(site.center_m[0]), float(site.center_m[1]))
		if not area.has_point(p):
			continue
		var id: String = str(site.id)
		wanted[id] = true
		if dealers.has(id):
			continue
		var pavement := Node2D.new()
		pavement.set_script(DealerPavement)
		pavement.site = site
		add_child(pavement)
		var building := Node2D.new()
		building.set_script(DealerBuilding)
		building.site = site
		building.map_render_only = true
		add_child(building)
		dealers[id] = [pavement, building]
	for id in dealers.keys():
		if wanted.has(id):
			continue
		for node in dealers[id]:
			node.queue_free()
		dealers.erase(id)


func _process(_delta: float) -> void:
	if not available or not is_instance_valid(world):
		return
	sync_grade_visibility()
	# Amortize initial image build over frames; a large region must never
	# synchronously allocate hundreds of copies of the physical world.
	for iteration in mini(BUILD_PER_FRAME, pending.size()):
		var index: Vector2i = pending.pop_front()
		if not requested.has(index) or chunks.has(index):
			continue
		var key := "%d,%d" % [index.x, index.y]
		var section: Dictionary = world.data.chunks.get(key, {
			"segments":[], "terrain":[], "props":[], "junctions":[],
			"walls":[], "relief":[], "rails":[]
		})
		var chunk := Node2D.new()
		chunk.set_script(Chunk)
		chunk.map_render_only = true
		chunk.miniature_detail = miniature_detail
		chunk.setup(world, index, section)
		if not chunk.setup_complete:
			push_error("Map mirror chunk %s failed: %s"%[key,chunk.setup_error])
			chunk.free()
			continue
		chunks[index] = chunk
		_apply_scenery_cull(chunk)
		add_child(chunk)
		built_count += 1
