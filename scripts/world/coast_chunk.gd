extends Node2D
## Cached static illustration and local collision for a 192m square.
const DetailBatch = preload("res://scripts/world/static_detail_batch.gd")
const PPM := 20.0
const Elevation = preload("res://scripts/world/road_elevation.gd")
## UV tags identify materials explicitly; authored colors never decide surface type.
const TERRAIN_TAGS := {"grass":2,"meadow":2,"town":2,"forest":3,
	"mountain":4,"rock":5,"beach":6,"sand":6,"ocean":7,"water":8,"lake":8,
	"foam":9,"riverbank":9,"farmland":10,"field":10,"city":11,
	"desert":12,"dirt":13,"gravel":14,"highland":15,"asphalt":16}
const PAVED_COLORS := {"asphalt":Color("#737776"),"city":Color("#a7ada8")}
static var _terrain_texture: Texture2D

static func is_paved_terrain(kind: String) -> bool:
	return PAVED_COLORS.has(kind)

static func terrain_texture() -> Texture2D:
	# Canvas polygons discard UVs without a texture. One shared white texel
	# preserves material tags without adding per-chunk texture allocations.
	if _terrain_texture==null:
		var image:=Image.create(1,1,false,Image.FORMAT_RGBA8)
		image.fill(Color.WHITE)
		_terrain_texture=ImageTexture.create_from_image(image)
	return _terrain_texture

static func terrain_uvs(count: int, kind: String) -> PackedVector2Array:
	var result := PackedVector2Array()
	result.resize(count)
	result.fill(Vector2(float(TERRAIN_TAGS.get(kind,2)),0.0))
	return result
# Shared world-space feather masks, generated once per source polygon rather
# than per clipped chunk. RGB remains white; red stores normalized distance.
static var _feather_cache: Dictionary={}
static func feather_field(points: PackedVector2Array,fade_m: float=6.0) -> Dictionary:
	if points.size()<3:return {}
	var key:=var_to_str([points,fade_m])
	if _feather_cache.has(key):return _feather_cache[key]
	var bounds:=Rect2(points[0],Vector2.ZERO)
	for p in points:bounds=bounds.expand(p)
	var cell:=maxf(.35,maxf(bounds.size.x,bounds.size.y)/256.0)
	bounds=bounds.grow(cell*2.0)
	var w:=maxi(4,ceili(bounds.size.x/cell))
	var h:=maxi(4,ceili(bounds.size.y/cell))
	bounds.size=Vector2(w,h)*cell
	# A full axis-aligned raster rectangle has integer distance to its
	# nearest outside edge. Diagonal steps cannot shorten that distance.
	# Keep the general chamfer transform for all other authored polygons.
	var rectangle_pixels:=_rectangle_feather_pixels(points,bounds,cell,w,h,fade_m)
	if not rectangle_pixels.is_empty():
		return _cache_feather_pixels(key,bounds,w,h,rectangle_pixels)
	var distances:=PackedFloat32Array()
	distances.resize(w*h)
	distances.fill(0.0)
	for y in h:
		var at:=bounds.position.y+(float(y)+.5)*cell
		var crossings: Array[float]=[]
		for i in points.size():
			var a:=points[i];var b:=points[(i+1)%points.size()]
			if (a.y>at)!=(b.y>at):crossings.append(a.x+(at-a.y)*(b.x-a.x)/(b.y-a.y))
		crossings.sort()
		for i in range(0,crossings.size()-1,2):
			for x in range(maxi(0,ceili((crossings[i]-bounds.position.x)/cell-.5)),mini(w,ceili((crossings[i+1]-bounds.position.x)/cell-.5))):
				distances[y*w+x]=100000.0
	for y in range(1,h-1):
		for x in range(1,w-1):
			var i:=y*w+x
			distances[i]=minf(distances[i],minf(minf(distances[i-1],distances[i-w])+1.0,minf(distances[i-w-1],distances[i-w+1])+1.4142))
	var inner_cells:=0.0
	for y in range(h-2,0,-1):
		for x in range(w-2,0,-1):
			var i:=y*w+x
			distances[i]=minf(distances[i],minf(minf(distances[i+1],distances[i+w])+1.0,minf(distances[i+w-1],distances[i+w+1])+1.4142))
			inner_cells=maxf(inner_cells,distances[i]-.5)
	# Cap the requested falloff by the actual inradius, and keep thin
	# slivers opaque if sub-texel. Legacy parity uses the default six metres.
	if inner_cells<=0.0:return {}
	var fade_cells:=minf(fade_m/cell,maxf(.5,inner_cells*.48))
	var pixels:=PackedByteArray()
	pixels.resize(w*h)
	for i in pixels.size():
		pixels[i]=roundi(clampf((distances[i]-.5)/fade_cells,0.0,1.0)*255.0)
	return _cache_feather_pixels(key,bounds,w,h,pixels)

## Exact specialization of the legacy scanline + chamfer field for a
## four-corner rectangle. Return empty on every ambiguous case so the
## original transform handles it without changing a single pixel.
static func _rectangle_feather_pixels(points: PackedVector2Array,bounds: Rect2,cell: float,w: int,h: int,fade_m: float=6.0) -> PackedByteArray:
	if points.size()!=4:return PackedByteArray()
	var xs: Array[float]=[]
	var ys: Array[float]=[]
	var corners: Dictionary={}
	for i in 4:
		var a:=points[i]
		var b:=points[(i+1)%4]
		# Exactly one coordinate must change on every edge.
		if (a.x==b.x)==(a.y==b.y) or corners.has(a):return PackedByteArray()
		corners[a]=true
		if not xs.has(a.x):xs.append(a.x)
		if not ys.has(a.y):ys.append(a.y)
	if xs.size()!=2 or ys.size()!=2:return PackedByteArray()
	var min_x:=minf(xs[0],xs[1])
	var max_x:=maxf(xs[0],xs[1])
	var min_y:=minf(ys[0],ys[1])
	var max_y:=maxf(ys[0],ys[1])
	# The same half-open x bounds and strict edge test as the scanline
	# rasterizer, including floating-point rounding at half-pixel edges.
	var x0:=maxi(0,ceili((min_x-bounds.position.x)/cell-.5))
	var x1:=mini(w,ceili((max_x-bounds.position.x)/cell-.5))
	var y0:=-1
	var y1:=-1
	for y in h:
		var at:=bounds.position.y+(float(y)+.5)*cell
		if min_y<=at and at<max_y:
			if y0<0:y0=y
			y1=y+1
	# Guard the empty and bordering cases before assuming a complete
	# outside pixel ring, exactly as required by the original sweeps.
	if x0<1 or y0<1 or x1>w-1 or y1>h-1 or x0>=x1 or y0>=y1:return PackedByteArray()
	var inner_cells:=ceilf(float(mini(x1-x0,y1-y0))*.5)-.5
	if inner_cells<=0.0:return PackedByteArray()
	var fade_cells:=minf(fade_m/cell,maxf(.5,inner_cells*.48))
	# Rows become identical once their vertical distance is beyond the
	# fade radius. Reuse those exact byte rows instead of recalculating
	# all interior samples individually for each of the ~260 rows.
	var cap:=ceili(fade_cells+.5)
	var rows: Dictionary={}
	var empty:=PackedByteArray()
	empty.resize(w)
	var pixels:=PackedByteArray()
	for y in h:
		if y<y0 or y>=y1:
			pixels.append_array(empty)
			continue
		var vertical:=mini(cap,mini(y-y0+1,y1-y))
		if not rows.has(vertical):
			var row:=PackedByteArray()
			row.resize(w)
			for x in range(x0,x1):
				var distance:=mini(vertical,mini(x-x0+1,x1-x))
				row[x]=roundi(clampf((float(distance)-.5)/fade_cells,0.0,1.0)*255.0)
			rows[vertical]=row
		pixels.append_array(rows[vertical])
	return pixels

static func _cache_feather_pixels(key: String,bounds: Rect2,w: int,h: int,pixels: PackedByteArray) -> Dictionary:
	var image:=Image.create_from_data(w,h,false,Image.FORMAT_R8,pixels)
	var result: Dictionary={"texture":ImageTexture.create_from_image(image),"bounds":bounds}
	if _feather_cache.size()>=128:_feather_cache.erase(_feather_cache.keys()[0])
	_feather_cache[key]=result
	return result

static func feathered_kind(kind: String) -> bool:
	return kind in ["grass","meadow","town","forest","mountain","rock","beach","sand","farmland","field","desert","dirt","gravel","highland"]

## Terrain strokes represent authored surfaces, not translucent paint. Urban
## grass blocks, compacted dirt, gravel and fields have physical boundaries.
## Blend only irregular natural biome outlines; never fade a geometric pad.
static func terrain_transition_width(kind: String,source: PackedVector2Array) -> float:
	if source.size()<3 or kind not in ["meadow","forest","mountain","rock","beach","sand","desert","highland"]:return 0.0
	if source.size()==4:
		var axis_aligned:=true
		for i in 4:
			var a:=source[i];var b:=source[(i+1)%4]
			axis_aligned=axis_aligned and ((a.x==b.x)!=(a.y==b.y))
		if axis_aligned:return 0.0
	var bounds:=Rect2(source[0],Vector2.ZERO)
	for point in source:bounds=bounds.expand(point)
	# Submetre/sliver regions should not become mostly transparent.
	if minf(bounds.size.x,bounds.size.y)<4.0:return 0.0
	return 2.0 if kind in ["forest","mountain","meadow","highland"] else 1.25

## Return one shared decision per authored region for both editor and streamed
## game. A soft outline is only appropriate if its boundary meets another
## compatible natural ground material. Completely same-material outlines
## or outlines backed by paving, water or compacted surfaces stay solid.
## Mixed natural edges remain soft: identical material shares the very same
## world-space shader, while the actual boundary retains its short blend.
static func terrain_transition_widths(source: Array) -> Dictionary:
	var indices: Array=range(source.size())
	indices.sort_custom(func(a: int,b: int)->bool:
		var base_a:=a==0 or bool(source[a].get("editor_base_terrain",false))
		var base_b:=b==0 or bool(source[b].get("editor_base_terrain",false))
		if base_a!=base_b:return base_a
		var first:=int(source[a].get("editor_draw_order",-1))
		var second:=int(source[b].get("editor_draw_order",-1))
		return a<b if first==second else first<second)
	var lower: Array[Dictionary]=[]
	var widths: Dictionary={}
	for index in indices:
		var region: Dictionary=source[index]
		var kind:=str(region.get("kind","grass"))
		var shape:=PackedVector2Array()
		for point in region.get("points",[]):shape.append(Vector2(point[0],point[1]))
		if shape.size()<3:continue
		var bounds:=Rect2(shape[0],Vector2.ZERO)
		for point in shape:bounds=bounds.expand(point)
		var width:=terrain_transition_width(kind,shape) if index!=0 and not region.get("editor_base_terrain",false) else 0.0
		if width>0.0:
			var compatible:=true
			var distinct:=false
			for edge in shape.size():
				var a:=shape[edge];var b:=shape[(edge+1)%shape.size()]
				for fraction in [.0,.25,.5,.75]:
					var point:=a.lerp(b,fraction)
					var beneath:="grass"
					for j in range(lower.size()-1,-1,-1):
						# Bounds grown slightly to include shared polygon edges.
						if lower[j].bounds.has_point(point) and Geometry2D.is_point_in_polygon(point,lower[j].shape):
							beneath=str(lower[j].kind);break
					distinct=distinct or TERRAIN_TAGS.get(beneath,2)!=TERRAIN_TAGS.get(kind,2)
					if beneath not in ["grass","meadow","forest","mountain","rock","beach","sand","desert","highland"]:
						compatible=false
						break
				if not compatible:break
			if not compatible or not distinct:width=0.0
		widths[index]=width
		lower.append({"shape":shape,"kind":kind,"bounds":bounds.grow(.001)})
	return widths

static func draw_feathered_terrain(canvas: CanvasItem,polygon: PackedVector2Array,color: Color,kind: String,source: PackedVector2Array,_origin: Vector2,force_mesh: bool=false,width_override: float=-1.0,source_index: int=-1) -> bool:
	# Preserve the known-working one-texel material tag. The distance mask
	# lives in a separate sampler, never in the polygon's primary texture.
	var width:=terrain_transition_width(kind,source) if width_override<0.0 else width_override
	var field:=feather_field(source,width) if width>0.0 else {}
	if field.is_empty() and not force_mesh:
		canvas.draw_polygon(polygon,PackedColorArray([color]),terrain_uvs(polygon.size(),kind),terrain_texture())
		return false
	var parent_material: ShaderMaterial=canvas.material as ShaderMaterial
	if parent_material==null and canvas.use_parent_material:
		parent_material=canvas.get_parent().material as ShaderMaterial
	if parent_material==null:
		canvas.draw_polygon(polygon,PackedColorArray([color]),terrain_uvs(polygon.size(),kind),terrain_texture())
		return false
	# Once a band uses a child mesh, every following region must also be a
	# child; otherwise later opaque paint would be drawn beneath that mesh.
	var mesh_name: String="OrderedTerrain_%s"%str(hash([polygon,kind,color,source,source_index]))
	if canvas.has_node(NodePath(mesh_name)):return true
	var mesh:=Polygon2D.new()
	mesh.name=mesh_name
	mesh.polygon=polygon
	mesh.color=color
	mesh.texture=terrain_texture()
	mesh.uv=terrain_uvs(polygon.size(),kind)
	if field.is_empty():
		mesh.material=parent_material
	else:
		var shader:=parent_material.duplicate() as ShaderMaterial
		var bounds: Rect2=field.bounds
		shader.set_shader_parameter("terrain_feather_enabled",true)
		shader.set_shader_parameter("terrain_feather_mask",field.texture)
		shader.set_shader_parameter("terrain_feather_rect",Vector4(bounds.position.x,bounds.position.y,bounds.size.x,bounds.size.y))
		mesh.material=shader
	canvas.add_child.call_deferred(mesh)
	return true

const GarageGeometry = preload("res://scripts/world/garage_geometry.gd")
const Scenery = preload("res://scripts/world/coast_scenery.gd")
const Roads = preload("res://scripts/world/coast_roads.gd")
const Bridges=preload("res://scripts/world/coast_bridges.gd")
const MountainGeometry=preload("res://scripts/world/mountain_barrier_geometry.gd")
const MountainArt=preload("res://scripts/world/coast_mountain_barriers.gd")
const Guardrails=preload("res://scripts/world/guardrail_geometry.gd")
var world: Node2D
var cell := Vector2i.ZERO
var content: Dictionary
var origin_m := Vector2.ZERO
var road_batches: Array[Dictionary] = []
var tunnel_art: Array[Node2D] = []
var graded_scenery: Array[Node2D]=[]
var excavation_polygons: Array[PackedVector2Array] = []
var excavation_walls: Array[PackedVector2Array] = []
var excavation_body: StaticBody2D
var excavation_caps: Array[PackedVector2Array] = []
var excavation_cap_body: StaticBody2D
var rail_blocked_caps: Array[PackedVector2Array]=[]
var rail_portal_body: StaticBody2D
var rail_terminal_bodies: Array[StaticBody2D]=[]
var graded_guardrail_bodies: Dictionary={}
var excavation_mask: ImageTexture
var excavation_bounds: Rect2
var excavation_collision_bits := 0
var deck_art: Array[Node2D] = []
var prop_list: Array[Dictionary] = []
var ground_polys: Array[Dictionary] = []
var junction_list: Array[Dictionary] = []
var build_microseconds := 0
## Retained streaming cells keep prebuilt geometry but aren't submitted to
## the renderer or queried by physics until they enter the playable 3x3 ring.
var stream_active := true
# Gameplay-only dormant canvases remain in the tree at visibility layer 0:
# Godot prepares draw commands while the viewport submits no dormant art.
# Toggling Node2D.visible off/on instead invalidates every _draw at once.
var _visual_warm_pending: Array[CanvasItem]=[]
var visual_warm_steps:=0
var visual_urgent_steps:=0
var _offscreen_road_guard:=Rect2()
## True only for the read-only map's duplicate render chunks. Never allocate
## physics bodies in a map viewport: the real world already owns collisions.
var map_render_only := false
# The 244px minimap preserves road and prop geometry, but subpixel
# decoration is not worth re-rendering in a second viewport.
var miniature_detail := false
## A single collision-free editor overview reuses this drawing pipeline for
## the whole archive. Gameplay chunks keep their normal 192m extent.
var render_extent_m:=Vector2.ZERO
var terrain_canvas: Node2D
var terrain_bands: Dictionary={}
var show_terrain:=true:
	set(value):
		show_terrain=value
		if is_instance_valid(terrain_canvas):terrain_canvas.visible=value
		for canvas in terrain_bands.values():
			if is_instance_valid(canvas):canvas.visible=value
var collider_body: StaticBody2D
var collision_shape_count := 0
var setup_complete := false
var geometry_ready := false
var _art_warm_cursor:=0
var art_warm_complete:=false
var build_phases:Dictionary={}
var setup_error := ""
var environment_lights: Node2D
var graded_environment_lights:Dictionary={}
var _lamp_darkness:=0.0
var _lamp_wetness:=0.0
const EnvironmentBatch=preload("res://scripts/world/environment_light_batch.gd")
const WaterfallFlow=preload("res://scripts/world/waterfall_flow_batch.gd")
var waterfall_flows:Array[Node2D]=[]


func point(raw: Array) -> Vector2:
	return (Vector2(float(raw[0]), float(raw[1])) - origin_m) * PPM

func setup(owner_world: Node2D, index: Vector2i, data: Dictionary, geometry_only: bool=false) -> void:
	var started := Time.get_ticks_usec()
	world = owner_world
	cell = index
	content = data
	# Reject incomplete world initialization before constructing a terrain-only
	# cell that would otherwise be cached as a successful populated chunk.
	if world.segment_stations.size()!=world.data.get("segments",[]).size():
		setup_error="Road stations not initialized"
		return
	for field in ["segments","props","junctions","walls"]:
		for entry in content.get(field,[]):
			if int(entry)<0 or int(entry)>=world.data.get(field,[]).size():
				setup_error="Invalid %s assignment in %s"%[field,cell]
				return
	origin_m = Vector2(cell) * world.chunk_m
	position = origin_m * PPM
	_setup_excavation()
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	# Merge successive samples into polylines to avoid a draw call per segment.
	var batches: Dictionary = {}
	for segment_index in data.get("segments", []):
		var segment: Dictionary = world.data.segments[int(segment_index)]
		var road_id := int(segment.road)
		if not batches.has(road_id):
			batches[road_id] = []
		batches[road_id].append(int(segment_index))
	for road_id in batches:
		var indices: Array = batches[road_id]
		indices.sort()
		var path := PackedVector2Array()
		var previous := -2
		var phase := 0.0
		for segment_index in indices:
			var segment: Dictionary = world.data.segments[segment_index]
			if path.size()>1 and (segment_index != previous+1 or path[-1].distance_to(point(segment.a))>.02):
				road_batches.append({"path": path, "road": world.data.roads[road_id],"phase":phase})
				path = PackedVector2Array()
			if path.is_empty():
				phase=float(world.segment_stations[segment_index])*PPM
				path.append(point(segment.a))
			path.append(point(segment.b))
			previous = segment_index
		if path.size() > 1:
			road_batches.append({"path": path, "road": world.data.roads[road_id],"phase":phase})
	for batch in road_batches:
		batch["markings"]=preload("res://scripts/world/road_marking_clip.gd").parts(batch.path,float(batch.phase),batch.road.get("marking_gaps",[]))
	var terrain_records: Array=data.get("terrain",[])
	# The whole-map editor supplies the original terrain array directly,
	# whereas streamed chunks carry source_index on every clipped record.
	var full_terrain:=is_same(terrain_records,world.data.terrain)
	for record_index in terrain_records.size():
		var terrain: Dictionary=terrain_records[record_index]
		var polygon := PackedVector2Array()
		for p in terrain.points:
			polygon.append(point(p))
		ground_polys.append({"points": polygon, "color": Color(terrain.color),"kind":terrain.kind,
			"uvs":terrain_uvs(polygon.size(),str(terrain.kind)),
			"draw_order":int(terrain.get("editor_draw_order",-1)),
			"source_index":int(terrain.get("source_index",record_index if full_terrain else -1)),
			"base_layer":bool(terrain.get("editor_base_terrain",false)) or (ground_polys.is_empty() and bool(world.data.get("editor_custom_world",false)))})
	for prop_index in data.get("props", []):
		var prop: Dictionary=world.data.props[int(prop_index)]
		if prop.has("asset_path") and (not prop.get("asset_region",[]).is_empty() or preload("res://scripts/world/coast_art.gd").standalone_path(str(prop.asset_path)).is_empty()):continue
		prop_list.append(prop)
	prop_list.sort_custom(func(a: Dictionary,b: Dictionary): return _prop_order(a)<_prop_order(b))
	for junction_index in data.get("junctions", []):
		junction_list.append(world.data.junctions[int(junction_index)])
	# Draw the raised deck under the existing pavement, and rails above paint.
	# A real clip rect gives neighboring cells one seamless, non-overdrawn span.
	for stage in 2:
		if content.get("bridges",[]).is_empty():break
		var clip:=Control.new()
		clip.name="BridgeDeckClip" if stage==0 else "BridgeRailsClip"
		clip.mouse_filter=Control.MOUSE_FILTER_IGNORE;clip.clip_contents=true
		clip.size=(Vector2.ONE*world.chunk_m if render_extent_m==Vector2.ZERO else render_extent_m)*PPM
		clip.z_index=1 if stage==0 else 5
		add_child(clip)
		var bridges:=Node2D.new();bridges.set_script(Bridges)
		bridges.world=world;bridges.origin_m=origin_m;bridges.render_stage=stage
		bridges.extent_m=clip.size/PPM;bridges.bridge_indices=content.bridges
		clip.add_child(bridges)
	# Each deck still uses the normal pavement, paint and junction passes.
	var batches_by_layer := {}
	for batch in road_batches:
		var layer := Elevation.artwork_layer(batch.road)
		if Elevation.is_open_cut(batch.road):
			layer = 0 # The approach is an open cut, visible from the surface.
		if not batches_by_layer.has(layer):batches_by_layer[layer] = []
		batches_by_layer[layer].append(batch)
	var junctions_by_layer := {}
	for junction in junction_list:
		var layer := int(junction.get("road_layer",0))
		if not junctions_by_layer.has(layer):junctions_by_layer[layer] = []
		junctions_by_layer[layer].append(junction)
	# Resolve once per world in the detached preparation pass when possible.
	# Local fixture worlds can use the same deterministic helper.
	var visual_orders:Dictionary=world.data.get("visual_road_orders",{})
	if visual_orders.is_empty():
		var all_roads:Dictionary={}
		for road in world.data.roads:all_roads[int(road.id)]=road
		visual_orders=Roads.visual_road_orders(world.data.junctions,all_roads)
		world.data["visual_road_orders"]=visual_orders
	var layers := batches_by_layer.keys()
	for layer in junctions_by_layer:
		if not layers.has(layer):layers.append(layer)
	for layer in layers:
		var default_batches: Array[Dictionary]=[]
		var ordered_roads: Dictionary={}
		for batch in batches_by_layer.get(layer,[]):
			var order:=int(visual_orders.get(int(batch.road.id),Roads.road_order(batch.road)))
			if int(layer)==0 and order!=0:
				if not ordered_roads.has(order):ordered_roads[order]=[]
				ordered_roads[order].append(batch)
			else:default_batches.append(batch)
		# A junction must cover its highest ordered approach, otherwise the
		# approach's later pavement and sidewalk pass cuts through the join.
		var raised_junctions: Dictionary={}
		var default_junctions: Array[Dictionary]=[]
		for junction in junctions_by_layer.get(layer,[]):
			var junction_z:=4
			if int(layer)==0 and not bool(junction.get("alley_access",false)):
				var approach_roads:Dictionary={}
				for road_id in junction.get("roads",[]):
					approach_roads[int(road_id)]=world.data.roads[int(road_id)]
				junction_z=Roads.junction_draw_z(junction,approach_roads,visual_orders)
			if junction_z!=4:
				if not raised_junctions.has(junction_z):raised_junctions[junction_z]=[]
				raised_junctions[junction_z].append(junction)
			else:default_junctions.append(junction)
		for stage in 4:
			var roads := Node2D.new()
			roads.set_script(preload("res://scripts/world/coast_roads.gd"))
			roads.world=world
			roads.origin_m=origin_m
			roads.road_batches.assign(batches_by_layer.get(layer,[]) if stage==3 else default_batches)
			roads.junction_list.assign(default_junctions)
			roads.partition_static=not map_render_only or miniature_detail
			roads.render_stage=stage
			roads.miniature_detail=miniature_detail
			roads.extent_px = (Vector2.ONE*world.chunk_m if render_extent_m == Vector2.ZERO else render_extent_m)*PPM
			roads.z_index=stage+1+16*maxi(int(layer),0)
			if int(layer) != 0:
				roads.set_meta("road_layer",layer)
				if int(layer) < 0:
					tunnel_art.append(roads)
				else:
					deck_art.append(roads)
			add_child(roads)
		for junction_z in raised_junctions:
			var foundation:=Node2D.new()
			foundation.set_script(Roads)
			foundation.world=world
			foundation.origin_m=origin_m
			foundation.junction_list.assign(raised_junctions[junction_z])
			foundation.render_stage=7
			foundation.miniature_detail=miniature_detail
			foundation.z_index=int(junction_z)
			add_child(foundation)
		for order in ordered_roads:
			var ordered:=Node2D.new()
			ordered.name="RoadDrawOrder_%s"%str(order)
			ordered.set_script(Roads)
			ordered.world=world
			ordered.origin_m=origin_m
			var alley_batches:Array=ordered_roads[order].filter(func(batch):return str(batch.road.kind)=="alley")
			var other_batches:Array=ordered_roads[order].filter(func(batch):return str(batch.road.kind)!="alley")
			ordered.road_batches.assign(alley_batches+other_batches)
			ordered.render_stage=4
			ordered.miniature_detail=miniature_detail
			ordered.extent_px=(Vector2.ONE*world.chunk_m if render_extent_m==Vector2.ZERO else render_extent_m)*PPM
			ordered.z_index=Roads.surface_draw_z(int(order),3)
			add_child(ordered)
		for junction_z in raised_junctions:
			var join:=Node2D.new()
			join.name="OrderedJunction_%s"%str(junction_z)
			join.set_script(Roads)
			join.world=world;join.origin_m=origin_m
			join.junction_list.assign(raised_junctions[junction_z])
			join.render_stage=6
			join.partition_static=not map_render_only and not bool(world.editor_render_only) and render_extent_m==Vector2.ZERO
			join.miniature_detail=miniature_detail
			join.extent_px=(Vector2.ONE*world.chunk_m if render_extent_m==Vector2.ZERO else render_extent_m)*PPM
			join.z_index=int(junction_z)
			add_child(join)
	# Clear a connected alley only on the destination road's own draw
	# band. A single z=5 pass was buried beneath positive-order roads.
	if batches_by_layer.has(0) and batches_by_layer[0].any(func(b: Dictionary)->bool:return str(b.road.kind)=="alley"):
		var surface_batches: Array=batches_by_layer[0]
		var alleys: Array=surface_batches.filter(func(b: Dictionary)->bool:return str(b.road.kind)=="alley")
		var access_orders: Dictionary={}
		for batch in surface_batches:
			if str(batch.road.kind) not in ["local","arterial"]:continue
			var order:=int(batch.road.get("editor_draw_order",0))
			if not access_orders.has(order):access_orders[order]=[]
			access_orders[order].append(batch)
		for order in access_orders:
			var access:=Node2D.new()
			access.name="AlleySidewalkAccess_%s"%str(order)
			access.set_script(Roads)
			access.world=world;access.origin_m=origin_m;access.render_stage=5
			access.road_batches.assign(alleys+access_orders[order])
			for junction in junctions_by_layer.get(0,[]):
				if not bool(junction.get("continuous_bend",false)):continue
				var main: Dictionary=world.data.roads[int(junction.approaches[0].road)]
				if int(main.get("editor_draw_order",0))==order:access.junction_list.append(junction)
			access.z_index=Roads.surface_draw_z(int(order),5)
			add_child(access)
	# Reuse the surface approach geometry in the underground composite so the
	# route stays visible through the portal as the player's layer changes.
	var approaches: Array[Dictionary]=[]
	for batch in road_batches:
		if Elevation.is_open_cut(batch.road):approaches.append(batch)
	if not approaches.is_empty():
		for stage in 3:
			var interior:=Node2D.new()
			interior.set_script(preload("res://scripts/world/coast_roads.gd"))
			interior.world=world
			interior.origin_m=origin_m
			interior.road_batches.assign(approaches)
			interior.render_stage=stage
			interior.miniature_detail=miniature_detail
			interior.extent_px=(Vector2.ONE*world.chunk_m if render_extent_m==Vector2.ZERO else render_extent_m)*PPM
			interior.set_meta("road_layer",-1)
			tunnel_art.append(interior)
			add_child(interior)
	update_grade_visibility(int(world.viewed_road_layer),int(world.overhead_road_layer))
	# Wooden boardwalk is part of the static chunk artwork. Roads at higher
	# stages still render over it where a coastal street reaches the shore.
	if world.boardwalk_near_cell(cell) or render_extent_m!=Vector2.ZERO:
		var boardwalk := Node2D.new()
		boardwalk.name = "BeachBoardwalk"
		boardwalk.set_script(preload("res://scripts/world/coast_boardwalk.gd"))
		boardwalk.world = world
		boardwalk.origin_m = origin_m
		boardwalk.render_extent_m=render_extent_m
		boardwalk.z_index = 1
		add_child(boardwalk)
	for stage in 2:
		if content.get("relief", []).is_empty() and content.get("rails", []).is_empty():
			break
		var relief := Node2D.new()
		relief.set_script(preload("res://scripts/world/coast_relief.gd"))
		relief.world=world
		relief.origin_m=origin_m
		relief.content=content
		relief.render_stage=stage
		relief.excavation_mask=excavation_mask
		relief.excavation_bounds=excavation_bounds
		relief.z_index=5
		add_child(relief)
	if not prop_list.is_empty():
		# Pavement is terrain, not an above-road prop. Previously the scenery
		# batch at z=6 painted entire parking rectangles over roadbed, kerbs
		# and lane markings (z=2..4) near roadside lot entrances.
		var paved_props: Array[Dictionary] = []
		var above_road_props: Array[Dictionary] = []
		var canopy_props: Array[Dictionary] = []
		var rail_props: Dictionary = {}
		var ordered_props: Dictionary = {}
		var shadow_props: Array[Dictionary] = []
		var clipped_parking: Dictionary={}
		var grade_props:Dictionary={}
		for prop in prop_list:
			var level:=int(prop.get("road_layer",0))
			if level!=0:
				var key:=Vector2i(level,int(prop.get("editor_draw_order",0)))
				if not grade_props.has(key):grade_props[key]=[]
				grade_props[key].append(prop)
				continue
			if str(prop.kind)=="sidewalk":continue
			if str(prop.kind)=="guardrail":
				var layer:=Guardrails.artwork_layer(prop)
				if layer<0:continue
				if not rail_props.has(layer):rail_props[layer]=[]
				rail_props[layer].append(prop)
				continue
			var is_pavement: bool = str(prop.kind) in ["lot", "forecourt"]
			var order:=int(prop.get("editor_draw_order",0))
			if not is_pavement and order>=0:shadow_props.append(prop)
			# Keep authored negative surface layers explicit. Otherwise a tree
			# crown is one static overhead batch, while its existing shadow
			# and trunk collision stay on the ground in their usual passes.
			if order>=0 and Scenery.is_tree_canopy(prop):
				canopy_props.append(prop)
				continue
			if is_pavement and bool(prop.get("editor_clip_pavement",false)):
				var z:=Roads.surface_draw_z(order,1)
				if not clipped_parking.has(z):clipped_parking[z]=[]
				clipped_parking[z].append(prop)
				continue
			if order!=0:
				if not ordered_props.has(order):
					var batch: Array[Dictionary]=[]
					ordered_props[order]=batch
				ordered_props[order].append(prop)
			elif is_pavement:
				paved_props.append(prop)
			else:
				above_road_props.append(prop)
		for key in grade_props:
			var art:=Node2D.new()
			art.name="GradedScenery_%d_%d"%[key.x,key.y]
			art.set_script(Scenery)
			art.prop_list.assign(grade_props[key])
			art.origin_m=origin_m
			art.set_meta("road_layer",key.x)
			art.z_as_relative=false
			# Underground pavement occupies 42..46; vehicle starts at 48.
			# Keep all scenery on the deck, independent of surface draw Z.
			art.z_index=Elevation.UNDERGROUND_ROAD_Z+5 if key.x<0 else 6+key.x*16
			add_child(art)
			graded_scenery.append(art)
		update_grade_visibility(int(world.viewed_road_layer),int(world.overhead_road_layer))
		var sidewalks: Array[Dictionary]=[]
		for prop in prop_list:
			if str(prop.kind)=="sidewalk":sidewalks.append(prop)
		if not sidewalks.is_empty():
			var clip:=Control.new();clip.name="SidewalkClip";clip.clip_contents=true
			clip.mouse_filter=Control.MOUSE_FILTER_IGNORE;clip.z_index=1
			clip.size=(Vector2.ONE*world.chunk_m if render_extent_m==Vector2.ZERO else render_extent_m)*PPM;add_child(clip)
			var pavement:=Node2D.new();pavement.set_script(Scenery)
			pavement.prop_list=sidewalks;pavement.origin_m=origin_m;clip.add_child(pavement)
		if not paved_props.is_empty():
			var pavement := Node2D.new()
			pavement.name = "ParkingPavement"
			pavement.set_script(preload("res://scripts/world/coast_scenery.gd"))
			pavement.prop_list = paved_props
			pavement.origin_m = origin_m
			pavement.z_index = 1
			add_child(pavement)
		for z in clipped_parking:
			var clip:=Control.new()
			clip.name="AuthoredParkingClip_%s"%str(z)
			clip.clip_contents=true
			clip.mouse_filter=Control.MOUSE_FILTER_IGNORE
			clip.z_index=int(z)
			clip.size=(Vector2.ONE*world.chunk_m if render_extent_m==Vector2.ZERO else render_extent_m)*PPM
			add_child(clip)
			var pavement:=Node2D.new()
			pavement.set_script(Scenery)
			pavement.prop_list.assign(clipped_parking[z])
			pavement.origin_m=origin_m
			clip.add_child(pavement)
		for layer in rail_props:
			# Clip continuous authored paths to their tile. Neighboring chunks
			# share the same artwork without drawing the entire long path twice.
			var rail_clip:=Control.new()
			rail_clip.name="GuardrailClip" if int(layer)==0 else "GuardrailClipLayer_%d"%int(layer)
			rail_clip.clip_contents=true
			rail_clip.mouse_filter=Control.MOUSE_FILTER_IGNORE
			rail_clip.z_index=6+16*int(layer)
			rail_clip.size=(Vector2.ONE*world.chunk_m if render_extent_m==Vector2.ZERO else render_extent_m)*PPM
			add_child(rail_clip)
			var rail_art:=Node2D.new()
			rail_art.set_script(Scenery)
			rail_art.prop_list.assign(rail_props[layer])
			var post_phases:Variant=world.get("guardrail_art_post_phases")
			if post_phases is Dictionary:rail_art.guardrail_art_post_phases=post_phases
			var terminal_ends:Variant=world.get("guardrail_art_terminal_ends")
			if terminal_ends is Dictionary:rail_art.guardrail_art_terminal_ends=terminal_ends
			rail_art.origin_m=origin_m
			rail_clip.add_child(rail_art)
		if not shadow_props.is_empty():
			var shadows := Node2D.new()
			shadows.set_script(preload("res://scripts/world/coast_shadows.gd"))
			shadows.prop_list = shadow_props
			shadows.origin_m = origin_m
			shadows.z_index = 5
			sun_shadows=shadows
			add_child(shadows)
		if not above_road_props.is_empty():
			# Keep the exact contiguous source draw order at the same Z.
			# Smaller static canvas bounds let Godot skip offscreen clusters
			# in dense blocks without per-frame culling/redraw or missing art.
			var group_size:=8 if not map_render_only and not bool(world.editor_render_only) and render_extent_m==Vector2.ZERO and above_road_props.size()>=24 else above_road_props.size()
			for start in range(0,above_road_props.size(),group_size):
				var scenery:=Node2D.new()
				scenery.name="AboveRoadScenery_%d"%start
				scenery.set_script(Scenery)
				scenery.prop_list=above_road_props.slice(start,mini(start+group_size,above_road_props.size()))
				scenery.origin_m=origin_m
				scenery.z_index=6
				add_child(scenery)
		if not canopy_props.is_empty():
			var canopy:=Node2D.new()
			canopy.name="TreeCanopies"
			canopy.set_script(Scenery)
			canopy.prop_list=canopy_props
			canopy.origin_m=origin_m
			canopy.z_as_relative=false
			canopy.z_index=Elevation.SURFACE_CANOPY_Z
			add_child(canopy)
		# One batch per occupied signed layer per chunk. Canvas Z, rather
		# than only sorting draw calls, orders sprites across chunk boundaries.
		for order in ordered_props:
			var layer_art:=Node2D.new()
			layer_art.name="AssetDrawOrder_%s"%str(order)
			layer_art.set_script(Scenery)
			layer_art.prop_list=ordered_props[order]
			layer_art.origin_m=origin_m
			layer_art.z_index=Roads.surface_draw_z(int(order),6)
			add_child(layer_art)
	# Furnish curb edges in one static draw node per road-bearing chunk.
	# Lamps, benches and signs follow the real spline and avoid junctions;
	# no per-furnishing sprite or physics nodes are created.
	var details: Node2D=null
	if not road_batches.is_empty() and not miniature_detail:
		details = Node2D.new()
		details.name = "StreetDetails"
		details.set_script(preload("res://scripts/world/coast_roadside_details.gd"))
		details.world=world
		details.origin_m = origin_m
		details.chunk_size_px = world.chunk_m * PPM
		details.road_batches = road_batches
		details.junction_list = junction_list
		details.bridge_spans=[]
		for bridge_index in content.get("bridges",[]):details.bridge_spans.append(world.data.bridges[int(bridge_index)])
		details.z_index = 5
		add_child(details)
	# Night lights are cached per physical chunk, never in map mirrors or
	# editor overviews. They allocate no collision or per-lamp scene nodes.
	if not map_render_only and not bool(world.editor_render_only) and render_extent_m==Vector2.ZERO and (not road_batches.is_empty() or not prop_list.is_empty()):
		environment_lights=EnvironmentBatch.new()
		environment_lights.world=world;environment_lights.details=details
		environment_lights.origin_m=origin_m;environment_lights.extent_px=Vector2.ONE*world.chunk_m*PPM
		environment_lights.props.assign(prop_list.filter(func(prop:Dictionary)->bool:return int(prop.get("road_layer",0))==0))
		environment_lights.z_index=7
		add_child(environment_lights)
		# A single extra batch per occupied physical level, only where
		# authored light-emitting scenery exists. No new lamp nodes.
		var graded_props:Dictionary={}
		for prop in prop_list:
			var level:=int(prop.get("road_layer",0))
			if level==0 or not EnvironmentBatch.light_candidate(prop):continue
			if not graded_props.has(level):graded_props[level]=[]
			graded_props[level].append(prop)
		for level in graded_props:
			var lights:=EnvironmentBatch.new()
			lights.name="GradeLights_%d"%level
			lights.world=world
			lights.road_layer=int(level)
			lights.set_meta("road_layer",level)
			lights.origin_m=origin_m;lights.extent_px=Vector2.ONE*world.chunk_m*PPM
			lights.props.assign(graded_props[level])
			lights.z_as_relative=false
			lights.z_index=Elevation.UNDERGROUND_ROAD_Z+7 if int(level)<0 else 7+16*int(level)
			add_child(lights)
			graded_environment_lights[level]=lights
	# Animated water is a scoped draw-only overlay. Keep the still image
	# in ordinary scenery for the editor and atlas; no work in map mirrors.
	if not map_render_only and not bool(world.editor_render_only) and render_extent_m==Vector2.ZERO:
		var waterfall_groups:Dictionary={}
		for prop in prop_list:
			if not WaterfallFlow.matches(prop):continue
			var key:=Vector2i(int(prop.get("road_layer",0)),int(prop.get("editor_draw_order",0)))
			if not waterfall_groups.has(key):waterfall_groups[key]=[]
			waterfall_groups[key].append(prop)
		for key in waterfall_groups:
			var flow:=WaterfallFlow.new()
			flow.name="WaterfallFlow_%d_%d"%[key.x,key.y]
			flow.road_layer=key.x
			flow.origin_m=origin_m
			flow.prop_list.assign(waterfall_groups[key])
			flow.z_as_relative=key.x==0
			flow.z_index=Elevation.UNDERGROUND_ROAD_Z+6 if key.x<0 else (7+key.x*16 if key.x>0 else Roads.surface_draw_z(key.y,6)+1)
			add_child(flow)
			waterfall_flows.append(flow)
		_refresh_waterfall_visibility(int(world.viewed_road_layer),int(world.overhead_road_layer))
	# Non-gameplay boundary metadata. Lazy: no boundary outlines are generated
	# or submitted to the renderer unless F4 developer mode is explicitly on.
	if not content.get("mountains",[]).is_empty():
		var clip:=Control.new();clip.name="MountainArtworkClip"
		clip.mouse_filter=Control.MOUSE_FILTER_IGNORE;clip.clip_contents=true
		clip.size=(Vector2.ONE*world.chunk_m if render_extent_m==Vector2.ZERO else render_extent_m)*PPM
		clip.z_index=7;add_child(clip)
		var mountain:=Node2D.new();mountain.set_script(MountainArt)
		mountain.world=world;mountain.origin_m=origin_m;mountain.indices=content.mountains
		mountain.excavation_mask=excavation_mask;mountain.excavation_bounds=excavation_bounds
		clip.add_child(mountain)
	# Above mountain meshes, below vehicles; clip to the same cell as the
	# existing mountain art. The underground composite naturally hides it.
	var tunnel_ids: Array = content.get("tunnel_terrain",[])
	if render_extent_m!=Vector2.ZERO:tunnel_ids=world.tunnel_terrain_plans.keys()
	if not tunnel_ids.is_empty():
		var tunnel_clip:=Control.new()
		tunnel_clip.name="TunnelTerrainClip"
		tunnel_clip.mouse_filter=Control.MOUSE_FILTER_IGNORE
		tunnel_clip.clip_contents=true
		tunnel_clip.size=(Vector2.ONE*world.chunk_m if render_extent_m==Vector2.ZERO else render_extent_m)*PPM
		tunnel_clip.z_index=7
		add_child(tunnel_clip)
		var art:=preload("res://scripts/world/coast_tunnel_terrain.gd").new()
		art.world=world;art.origin_m=origin_m;art.extent_m=tunnel_clip.size/PPM
		for id in tunnel_ids:
			if world.tunnel_terrain_plans.has(int(id)):art.plans.append(world.tunnel_terrain_plans[int(id)])
		tunnel_clip.add_child(art)
	var geometry_overlay := Node2D.new()
	geometry_overlay.name = "GeometryOverlay"
	geometry_overlay.set_script(preload("res://scripts/world/map_geometry_overlay.gd"))
	geometry_overlay.world = world
	geometry_overlay.chunk = self
	geometry_overlay.z_index = 45
	geometry_overlay.visible = bool(world.debug_geometry_enabled)
	add_child(geometry_overlay)
	build_phases["geometry_us"]=Time.get_ticks_usec()-started
	geometry_ready=true
	if not geometry_only:finish_setup()

## Warm actual artwork and exact collision footprint caches before attaching
## a speculative chunk. A single expensive cache miss cannot be preempted,
## but never batch multiple cold image transforms into one render frame.
func warm_art_slice(budget_usec: int=1200) -> void:
	if not geometry_ready or art_warm_complete:return
	var started:=Time.get_ticks_usec()
	while _art_warm_cursor<prop_list.size():
		var prop:=prop_list[_art_warm_cursor]
		var kind:=str(prop.get("kind",""))
		var path:=str(prop.get("asset_path",""))
		if CollisionArt.warm_sprite_pending(path):break
		_art_warm_cursor+=1
		var fit:=_prop_has_collision(prop) and CollisionFootprint.uses_collision_fit(kind,path) and not prop.has("downtown_pilot_style")
		if not path.is_empty() or fit:
			var texture:=CollisionArt.project_sprite(path,prop.get("asset_region",[])) if not path.is_empty() else CollisionArt.sprite_for_prop(prop)
			if fit and texture!=null:
				CollisionFootprint.collision_rect(texture,Vector2.ONE,kind,path)
		if Time.get_ticks_usec()-started>=budget_usec:break
	art_warm_complete=_art_warm_cursor>=prop_list.size()
	build_phases["warm_art_us"]=int(build_phases.get("warm_art_us",0))+Time.get_ticks_usec()-started

## Keep detached visual geometry and collision creation in separate frame slices.
## Regular spawn, teleport and editor callers retain synchronous setup.
func finish_setup() -> void:
	if not geometry_ready or setup_complete:return
	var coll_start:=Time.get_ticks_usec()
	if not map_render_only:
		_build_collisions()
		_build_excavation_walls()
		_build_excavation_caps()
		_build_rail_portal_barriers()
		_build_rail_terminal_barriers()
	build_phases["collision_us"]=Time.get_ticks_usec()-coll_start
	build_microseconds=int(build_phases.geometry_us)+int(build_phases.collision_us)
	setup_complete=true

func scenery_layer_visible(level:int,layer:int)->bool:
	return bool(world.editor_render_only) or map_render_only or (level<0 and layer==level) or (level>0 and layer>=0)

func update_grade_visibility(layer: int, overhead: int) -> void:
	for node in graded_scenery:
		var level:=int(node.get_meta("road_layer"))
		node.visible=scenery_layer_visible(level,layer)
		node.modulate.a=.55 if level==overhead else 1.0
	for node in deck_art:
		node.modulate.a = .55 if int(node.get_meta("road_layer")) == overhead else 1.0
	for node in tunnel_art:
		node.visible = int(node.get_meta("road_layer")) == layer
		# Interior is composited above surface pavement but below the car.
		node.z_as_relative = false
		node.z_index = Elevation.UNDERGROUND_ROAD_Z + int(node.render_stage)
	_refresh_grade_lamps(layer)
	_refresh_waterfall_visibility(layer,overhead)


func _refresh_waterfall_visibility(layer:int,overhead:int)->void:
	for flow in waterfall_flows:
		var level:int=int(flow.road_layer)
		flow.visible=stream_active and (layer==level if level<0 else layer>=0)
		flow.modulate.a=.55 if level!=0 and level==overhead else 1.0

func redraw_bridges() -> void:
	for name in ["BridgeDeckClip","BridgeRailsClip"]:
		var clip:=get_node_or_null(name)
		if clip!=null:
			for child in clip.get_children():child.queue_redraw()

func redraw_mountains() -> void:
	var clip:=get_node_or_null("MountainArtworkClip")
	if clip!=null:
		for child in clip.get_children():child.queue_redraw()

## Called once when a cached chunk enters/exits the active play ring,
## never per render frame. Dormant collisions keep their shapes for reuse.
var sun_shadows:Node2D
func set_environment_night(amount: float, wetness: float=0.0) -> void:
	if stream_active and is_instance_valid(sun_shadows) and sun_shadows.visible:sun_shadows.call("refresh_sun")
	_lamp_darkness=amount
	_lamp_wetness=wetness
	_refresh_grade_lamps(int(world.viewed_road_layer))

func _refresh_grade_lamps(view_layer:int)->void:
	# Underground is enclosed and artificially lit regardless of the
	# outdoor clock. Keep wet road reflections absent unless explicitly
	# present on an outside deck; rainfall itself never enters a tunnel.
	if is_instance_valid(environment_lights):
		environment_lights.call("set_night",_lamp_darkness if stream_active and view_layer>=0 else 0.0,_lamp_wetness if stream_active and view_layer>=0 else 0.0)
	for level in graded_environment_lights:
		var enabled:bool=stream_active and int(level)==view_layer
		var amount:=1.0 if int(level)<0 else _lamp_darkness
		graded_environment_lights[level].call("set_night",amount if enabled else 0.0,_lamp_wetness if enabled and int(level)>=0 else 0.0)

func set_scenery_shadows(enabled: bool) -> void:
	for child in get_children():
		if child.get_script()==preload("res://scripts/world/coast_shadows.gd"):child.visible=enabled

func _uses_stream_canvas_mask()->bool:
	return is_instance_valid(world) and not map_render_only and not bool(world.editor_render_only) and render_extent_m==Vector2.ZERO

func prepare_dormant_visuals()->void:
	if stream_active or not _uses_stream_canvas_mask() or not _visual_warm_pending.is_empty():return
	_queue_static_visuals(false)

func prepare_active_offscreen_visuals()->void:
	if not stream_active or not _uses_stream_canvas_mask() or not _visual_warm_pending.is_empty():return
	if not is_instance_valid(world) or world.secondary_current_cell.x!=-999 or is_instance_valid(world.secondary_stream_vehicle):return
	# For an unexpectedly required outer cell, defer only static roads and
	# clipped artwork known to be well outside the current camera. Include
	# the actual extended segment and intersection vertices, not just the
	# nominal 192m cell. Forty metres of margin covers shoulders/furniture.
	var bounds:=Rect2(origin_m*PPM,Vector2.ONE*world.chunk_m*PPM)
	var margin:=PPM*40.0
	for batch in road_batches:
		margin=maxf(margin,PPM*(float(batch.road.width)+40.0))
		for p in batch.path:bounds=bounds.expand(origin_m*PPM+Vector2(p))
	for junction in junction_list:
		for p in junction.get("polygon",[]):bounds=bounds.expand(Vector2(float(p[0]),float(p[1]))*PPM)
		for arm in junction.get("approaches",[]):
			var p: Array=arm.get("p",[])
			if p.size()>=2:bounds=bounds.expand(Vector2(float(p[0]),float(p[1]))*PPM)
	_offscreen_road_guard=bounds.grow(margin)
	if not offscreen_visual_safe():return
	_queue_static_visuals(true)

func offscreen_visual_safe()->bool:
	if not _offscreen_road_guard.has_area() or not is_inside_tree():return false
	if world.secondary_current_cell.x!=-999 or is_instance_valid(world.secondary_stream_vehicle):return false
	var camera:Camera2D=get_viewport().get_camera_2d()
	if not is_instance_valid(camera) or not camera.is_current():return false
	var viewport:=camera.get_viewport()
	var zoom_min:=minf(absf(camera.zoom.x),absf(camera.zoom.y))
	if zoom_min<.001:return false
	# Conservative circle includes all four rotated screen corners, actual
	# screen center, camera transform, offset, interpolation and travel lead.
	var radius:=viewport.get_visible_rect().size.length()*.5/zoom_min+camera.offset.length()+PPM*20.0
	var safety:=_offscreen_road_guard.grow(radius)
	return not safety.has_point(camera.global_position) and not safety.has_point(camera.get_screen_center_position())

func _queue_static_visuals(roads_only:bool)->void:
	# Called once, before the new detached chunk's first render. Dynamic
	# grade, terrain, lighting and shadow visibility remain owned by their
	# existing systems. Warm independent static road and scenery canvases.
	for node in get_children():
		if not node is CanvasItem or not node.visible or node is CollisionObject2D:continue
		if node==terrain_canvas or node in terrain_bands.values() or node==sun_shadows or node==environment_lights or node in graded_environment_lights.values() or node in waterfall_flows:continue
		if node is Node2D and (node in tunnel_art or node in deck_art or node in graded_scenery):continue
		if roads_only and node.get_script()!=Roads and not (node is Control and node.clip_contents and node.name!=&"SidewalkClip"):continue
		if node.get_script()==Roads and not node._sections.is_empty():
			for section in node._sections:
				if section.visible:
					section.hide();_visual_warm_pending.append(section)
		elif node.get_script()!=null or node is Control:
			node.hide();_visual_warm_pending.append(node)

func has_pending_visual_warmup()->bool:
	return not _visual_warm_pending.is_empty()

func warm_visual_slice()->void:
	if _visual_warm_pending.is_empty():return
	# One canvas per frame. Render commands are generated at frame end,
	# even at visibility layer zero, but the viewport cannot submit them.
	var node:CanvasItem=_visual_warm_pending.pop_front()
	if is_instance_valid(node):node.show();visual_warm_steps+=1

func _finish_visual_warmup()->void:
	# A sudden turn, teleport or high-speed entry may outrun speculation.
	# Never delay the required visible art or activate incomplete collision.
	for node in _visual_warm_pending:
		if is_instance_valid(node):node.show();visual_urgent_steps+=1
	_visual_warm_pending.clear()

func set_stream_active(active: bool) -> void:
	var use_mask:=_uses_stream_canvas_mask()
	var target_mask:=1 if active else 0
	if stream_active==active and (visible and visibility_layer==target_mask if use_mask else visible==active):return
	stream_active = active
	_refresh_waterfall_visibility(int(world.viewed_road_layer),int(world.overhead_road_layer))
	if use_mask:
		if active:_finish_visual_warmup()
		visibility_layer=target_mask
		visible=true
	else:visible=active
	if not active:set_environment_night(0.0)
	if is_instance_valid(collider_body):
		collider_body.collision_layer = 1 if active else 0
	if is_instance_valid(excavation_body):
		excavation_body.collision_layer = excavation_collision_bits if active else 0
	if is_instance_valid(excavation_cap_body):
		excavation_cap_body.collision_layer = 1 if active else 0
	if is_instance_valid(rail_portal_body):
		rail_portal_body.collision_layer=(1|Elevation.collision_bits(1,-6.0)) if active else 0
	for body in rail_terminal_bodies:body.collision_layer=int(body.get_meta("active_bits")) if active else 0
	for body in graded_guardrail_bodies.values():body.collision_layer=int(body.get_meta("active_bits")) if active else 0


func _setup_excavation() -> void:
	var all_cuts: Array = world.data.get("terrain_cuts",[])
	if all_cuts.is_empty():
		return
	var indices: Array = content.get("terrain_cuts",[])
	if render_extent_m != Vector2.ZERO:
		indices = range(all_cuts.size())
	excavation_bounds = Rect2(origin_m,Vector2.ONE*world.chunk_m if render_extent_m==Vector2.ZERO else render_extent_m)
	for index in indices:
		var cut: Dictionary = all_cuts[int(index)]
		var polygon: PackedVector2Array = cut.polygon
		if Elevation.polygon_bounds(polygon).intersects(excavation_bounds.grow(5.0)):
			excavation_polygons.append(polygon)
			excavation_walls.append_array(cut.walls)
			excavation_caps.append(cut.cap)
			if bool(cut.get("blocked",false)):rail_blocked_caps.append(cut.cap)
	if not excavation_polygons.is_empty():
		excavation_mask = Elevation.cutout_mask(excavation_polygons,excavation_bounds)


func _build_excavation_walls() -> void:
	if excavation_walls.is_empty():
		return
	var body := StaticBody2D.new()
	body.name = "ExcavationRetainingWalls"
	# The open cut spans the surface and the first underground layer.
	# Deeper tunnels and elevated decks must not collide with its walls.
	excavation_collision_bits = 1 | Elevation.collision_bits(1,-6.0)
	body.collision_layer = excavation_collision_bits
	body.collision_mask = 0
	add_child(body)
	var made := 0
	for wall in excavation_walls:
		made += Guardrails.collision_shapes(body,wall,.5,origin_m,excavation_bounds)
	if made == 0:
		body.queue_free()
		return
	excavation_body = body
	collision_shape_count += made


func _build_rail_terminal_barriers() -> void:
	var seen: Dictionary={}
	var extent: Vector2=Vector2.ONE*world.chunk_m if render_extent_m==Vector2.ZERO else render_extent_m
	var bounds:=Rect2(origin_m,extent)
	for batch in road_batches:
		var road: Dictionary=batch.road
		if not road.has("rail_terminal") or seen.has(int(road.id)):continue
		seen[int(road.id)]=true
		var terminal: Dictionary=road.rail_terminal
		var at:=Vector2(float(terminal.p[0]),float(terminal.p[1]))
		var direction:=Vector2(float(terminal.toward[0]),float(terminal.toward[1])).normalized()
		var normal:=direction.orthogonal()*(float(road.width)*.5+1.2)
		var cap:=PackedVector2Array([at-normal,at+normal])
		if not bounds.grow(float(road.width)+3.0).has_point(at):continue
		var body:=StaticBody2D.new()
		body.name="RailTunnelTerminal_%d"%int(road.id)
		var bits:=1 if int(terminal.layer)==0 else Elevation.collision_bits(1,-6.0)
		body.set_meta("active_bits",bits);body.collision_layer=bits;body.collision_mask=0
		add_child(body)
		var made:=Guardrails.collision_shapes(body,cap,.55,origin_m,bounds)
		if made==0:body.queue_free();continue
		rail_terminal_bodies.append(body);collision_shape_count+=made


func _build_rail_portal_barriers() -> void:
	if rail_blocked_caps.is_empty():return
	var body:=StaticBody2D.new()
	body.name="BlockedRailTunnelEntrances"
	body.collision_layer=1|Elevation.collision_bits(1,-6.0)
	body.collision_mask=0
	add_child(body)
	var made:=0
	for cap in rail_blocked_caps:made+=Guardrails.collision_shapes(body,cap,.55,origin_m,excavation_bounds)
	if made==0:
		body.queue_free()
		return
	rail_portal_body=body
	collision_shape_count+=made


func _build_excavation_caps() -> void:
	if excavation_caps.is_empty():
		return
	var body := StaticBody2D.new()
	body.name = "SurfacePortalEdge"
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	var made := 0
	for cap in excavation_caps:
		made += Guardrails.collision_shapes(body,cap,.35,origin_m,excavation_bounds)
	if made == 0:
		body.queue_free()
		return
	excavation_cap_body = body
	collision_shape_count += made


func _ready() -> void:
	var base: ShaderMaterial = preload("res://scripts/world/mountain_ground.tres")
	var height_tex: Texture2D=world.get("authored_height_texture")
	if height_tex!=null:
		base=base.duplicate() as ShaderMaterial
		preload("res://scripts/world/authored_height_field.gd").bind_material(base,height_tex,Vector2(world.data.size[0],world.data.size[1]))
	material = Elevation.masked_material(base,excavation_mask,excavation_bounds) if excavation_mask != null else base
	# Separate terrain draw list so signed surface layers never disappear behind ground.
	terrain_canvas=Node2D.new()
	terrain_canvas.name="TerrainArtwork"
	terrain_canvas.z_index=-12
	terrain_canvas.use_parent_material=true
	terrain_canvas.visible=show_terrain
	terrain_canvas.draw.connect(_draw_terrain)
	add_child(terrain_canvas)
	var orders: Dictionary={}
	for terrain in ground_polys:
		if bool(terrain.base_layer):continue
		var order:=int(terrain.draw_order)
		if not orders.has(order):orders[order]=[]
		orders[order].append(terrain)
	for order in orders:
		var canvas:=Node2D.new()
		canvas.name="TerrainDrawOrder_%s"%str(order)
		canvas.z_index=Roads.surface_draw_z(int(order),0)
		canvas.use_parent_material=true
		canvas.visible=show_terrain
		canvas.draw.connect(_draw_terrain_band.bind(canvas,orders[order]))
		add_child(canvas)
		move_child(canvas,0)
		terrain_bands[order]=canvas
	move_child(terrain_canvas,0)

func _prop_order(prop: Dictionary) -> int:
	if prop.kind in ["field","garden","lot","forecourt","start_line","finish_line"]:
		return 0
	if prop.kind in ["tree","pine","palm","lamp","planter"]:
		return 2
	return 1

const CollisionFootprint = preload("res://scripts/dev/building_selection_footprint.gd")
const CollisionArt = preload("res://scripts/world/coast_art.gd")

func _prop_has_collision(prop: Dictionary) -> bool:
	if prop.has("editor_collision_enabled"):return bool(prop.editor_collision_enabled)
	if str(prop.get("asset_path","")).get_file().to_lower()=="gridlines.png":return false
	return bool(prop.solid) or str(prop.kind)=="guardrail"

func _build_collisions() -> void:
	# Empty ocean/terrain cells should not allocate an invisible physics body.
	var solids := 0
	for prop in prop_list:
		if _prop_has_collision(prop):
			solids += 1
	if solids == 0 and content.get("walls", []).is_empty() and content.get("mountains",[]).is_empty():
		return
	var body := StaticBody2D.new()
	collider_body = body
	collision_shape_count = solids + content.get("walls", []).size()
	body.collision_layer = 1
	body.collision_mask = 2
	add_child(body)
	for prop in prop_list:
		if not _prop_has_collision(prop):continue
		if str(prop.kind)=="guardrail":
			var path_m: PackedVector2Array=Guardrails.runtime_path_m(prop)
			var bounds:=Rect2(origin_m,Vector2.ONE*world.chunk_m)
			var rail_scale: Array=prop.get("guardrail_scale",[1.0,1.0])
			var rail_width: float=float(prop.get("guardrail_width",.65))*maxf(
				float(rail_scale[0]),float(rail_scale[1]))
			var bits:=Guardrails.collision_mask_for(prop)
			if bits==0:
				collision_shape_count-=1
				continue
			var rail_body:=body
			if bits!=1:
				if not graded_guardrail_bodies.has(bits):
					var graded:=StaticBody2D.new()
					graded.name="GuardrailLayers_%d"%bits
					graded.collision_layer=bits
					graded.collision_mask=Guardrails.collision_mask_for(prop,2)
					graded.set_meta("active_bits",bits)
					add_child(graded)
					graded_guardrail_bodies[bits]=graded
				rail_body=graded_guardrail_bodies[bits]
			var made: int=Guardrails.collision_shapes(rail_body,path_m,
				rail_width,origin_m,bounds,
				str(prop.get("authoring_id","")))
			collision_shape_count+=made-1
			continue
		var obstacle_body:=body
		var level:=int(prop.get("road_layer",0))
		if level!=0:
			var bits:=Elevation.collision_bits(1,level*Elevation.HEIGHT_M)
			if not graded_guardrail_bodies.has(bits):
				var graded:=StaticBody2D.new()
				graded.name="SceneryLayer_%d"%level
				graded.collision_layer=bits
				graded.collision_mask=Elevation.collision_bits(2,level*Elevation.HEIGHT_M)
				graded.set_meta("active_bits",bits)
				add_child(graded)
				graded_guardrail_bodies[bits]=graded
			obstacle_body=graded_guardrail_bodies[bits]
		var collider := CollisionShape2D.new()
		var offset := Vector2.ZERO
		if prop.kind in ["tree", "pine", "palm", "island"]:
			var circle := CircleShape2D.new()
			circle.radius = float(prop.radius) * PPM
			collider.shape = circle
		elif GarageGeometry.is_player_garage(prop):
			# The starter garage has three solid walls but a physically open
			# front bay. The car must actually drive through the entrance.
			collider.queue_free()
			for wall: Rect2 in GarageGeometry.wall_rects(
				GarageGeometry.size_of(prop)):
				var wall_collider := CollisionShape2D.new()
				var wall_shape := RectangleShape2D.new()
				wall_shape.size = wall.size * PPM
				wall_collider.shape = wall_shape
				wall_collider.position = point(prop.p) + \
					wall.get_center().rotated(float(prop.angle)) * PPM
				wall_collider.rotation = float(prop.angle)
				obstacle_body.add_child(wall_collider)
			collision_shape_count += 2
			continue
		else:
			var box := RectangleShape2D.new()
			box.size = Vector2(float(prop.size[0]), float(prop.size[1])) * PPM
			if CollisionFootprint.uses_collision_fit(str(prop.kind),str(prop.get("asset_path",""))) and not prop.has("downtown_pilot_style"):
				var art_start:=Time.get_ticks_usec()
				var texture := CollisionArt.project_sprite(str(prop.asset_path),prop.get("asset_region",[])) if prop.has("asset_path") else CollisionArt.sprite_for_prop(prop)
				var fit_start:=Time.get_ticks_usec()
				build_phases["textures_us"]=int(build_phases.get("textures_us",0))+fit_start-art_start
				var footprint := CollisionFootprint.collision_rect(texture,box.size,str(prop.kind),str(prop.get("asset_path","")))
				build_phases["fit_us"]=int(build_phases.get("fit_us",0))+Time.get_ticks_usec()-fit_start
				box.size=footprint.size
				offset=footprint.get_center()
			collider.shape = box
		collider.position = point(prop.p)+offset.rotated(float(prop.angle))
		collider.rotation = float(prop.angle)
		collider.set_meta("editor_prop_key",Scenery.editor_key(prop))
		obstacle_body.add_child(collider)
	for wall_index in content.get("walls", []):
		var wall: Array = world.data.walls[int(wall_index)]
		var a := point(wall[0])
		var b := point(wall[1])
		var collider := CollisionShape2D.new()
		var shape := SegmentShape2D.new()
		shape.a = a
		shape.b = b
		collider.shape = shape
		body.add_child(collider)
	var rect:=PackedVector2Array([origin_m,origin_m+Vector2(world.chunk_m,0),origin_m+Vector2.ONE*world.chunk_m,origin_m+Vector2(0,world.chunk_m)])
	for terrain_index in content.get("mountains",[]):
		var region: Dictionary=world.data.terrain[int(terrain_index)]
		for piece in Geometry2D.intersect_polygons(MountainGeometry.polygon(region),rect):
			if piece.size()<3:continue
			for fragment in Elevation.subtract_cutouts(piece,excavation_polygons):
				var collider:=CollisionPolygon2D.new()
				var local:=PackedVector2Array()
				for p in fragment:local.append((p-origin_m)*PPM)
				if Geometry2D.triangulate_polygon(local).is_empty():continue
				collider.polygon=local;collider.set_meta("editor_terrain_key",MountainGeometry.identity(region,int(terrain_index)))
				body.add_child(collider);collision_shape_count+=1

func _rounded(rect: Rect2, color: Color, radius := 12.0) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(int(radius))
	draw_style_box(style, rect)

## The last streamed chunk may only partly belong to the map. Never paint
## its default grass rectangle across the exterior ocean/background.
static func playable_ground_rect(origin: Vector2, extent: Vector2, map_size: Vector2) -> Rect2:
	var clipped := Rect2(origin,extent).intersection(Rect2(Vector2.ZERO,map_size))
	return Rect2((clipped.position-origin)*PPM,clipped.size*PPM)


func _draw_terrain() -> void:
	if not show_terrain:return
	var extent: Vector2=Vector2.ONE*world.chunk_m if render_extent_m==Vector2.ZERO else render_extent_m
	var bounds:=playable_ground_rect(origin_m,extent,Vector2(world.data.size[0],world.data.size[1]))
	if not bounds.has_area():return
	var base := PackedVector2Array([bounds.position,Vector2(bounds.end.x,bounds.position.y),bounds.end,Vector2(bounds.position.x,bounds.end.y)])
	# Custom archives supply a clipped full-cell base. Skip the redundant
	# grass shader pass only when all four corners are accounted for.
	var covered:=false
	for terrain in ground_polys:
		if not bool(terrain.base_layer) or terrain.points.size()!=4:continue
		covered=true
		for corner in base:
			if not terrain.points.has(corner):
				covered=false
				break
		if covered:break
	if not covered:
		terrain_canvas.draw_polygon(base,PackedColorArray([Color("a3b789")]),terrain_uvs(4,"grass"),terrain_texture())
	for terrain in ground_polys:
		if bool(terrain.base_layer) and terrain.points.size()>=3:
			terrain_canvas.draw_polygon(terrain.points,PackedColorArray([terrain.color]),terrain.uvs,terrain_texture())
	# Decorative strokes are cached with the chunk draw list, never spawned as
	# nodes or moved each frame. Roads are painted in the later stages.
	if render_extent_m==Vector2.ZERO and not miniature_detail and preload("res://scripts/visual/motor_finish.gd").vegetation:_draw_ground_foliage()


func _draw_terrain_band(canvas: Node2D,records: Array) -> void:
	var child_meshes:=false
	if not world.has_meta("terrain_transition_widths"):
		world.set_meta("terrain_transition_widths",terrain_transition_widths(world.data.terrain))
	var widths: Dictionary=world.get_meta("terrain_transition_widths")
	for terrain in records:
		if terrain.points.size()>=3:
			var source:=PackedVector2Array()
			var index:=int(terrain.get("source_index",-1))
			if index>=0 and index<world.data.terrain.size():
				for p in world.data.terrain[index].points:source.append(Vector2(p[0],p[1]))
			child_meshes=draw_feathered_terrain(canvas,terrain.points,terrain.color,str(terrain.kind),source,origin_m,child_meshes,float(widths.get(index,0.0)),index)


func ground_kind_at(local_point: Vector2) -> String:
	var kind := "grass"
	# Last clipped polygon wins, matching the order in _draw().
	for terrain in ground_polys:
		if Geometry2D.is_point_in_polygon(local_point, terrain.points):
			kind = str(terrain.kind)
	return kind


func _draw_ground_foliage() -> void:
	var shade_points := PackedVector2Array()
	var shade_colors := PackedColorArray()
	var light_points := PackedVector2Array()
	var light_colors := PackedColorArray()
	var spots:=PackedVector2Array()
	var spot_colors:=PackedColorArray()
	var spot_indices:=PackedInt32Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = cell.x * 9387 + cell.y * 14731 + 41
	# 192m chunks are divisible by 12m, keeping the distribution world-aligned.
	var rows := int(world.chunk_m / 12.0)
	for y in rows:
		for x in rows:
			if rng.randf() > 0.66:
				continue
			var p := Vector2(float(x) * 12.0 + rng.randf_range(1.0, 11.0),
				float(y) * 12.0 + rng.randf_range(1.0, 11.0)) * PPM
			# Keep the largest foliage stroke inside the playable border too.
			var map_size:=Vector2(world.data.size[0],world.data.size[1])*PPM
			if not Rect2(Vector2.ZERO,map_size).grow(-35.0).has_point(origin_m*PPM+p):continue
			var kind := ground_kind_at(p)
			if kind not in ["grass","meadow","forest","farmland","field","highland"]:
				continue
			var extent := rng.randf_range(6.0, 13.0)
			var shade := Color(.18,.33,.24,.27) if kind == "forest" else 				Color(.44,.42,.30,.24) if kind in ["farmland","field"] else 				Color(.36,.46,.28,.21)
			var highlight := Color(.54,.66,.43,.27) if kind == "forest" else 				Color(.69,.67,.43,.23)
			shade_points.append(p + Vector2(-extent * 0.55, extent * 0.12))
			shade_points.append(p + Vector2(-extent * 0.15, -extent * 0.75))
			shade_colors.append(shade)
			light_points.append(p + Vector2(extent * 0.50, extent * 0.16))
			light_points.append(p + Vector2(extent * 0.05, -extent))
			light_colors.append(highlight)
			shade_points.append(p + Vector2(-extent * 0.10, extent * 0.32))
			shade_points.append(p + Vector2(extent * 0.06, -extent * 0.63))
			shade_colors.append(shade)
			if rng.randf() < 0.08 and kind not in ["mountain", "highland"]:
				_ground_spot(spots,spot_colors,spot_indices,p + Vector2(3.0, -extent), 2.4,Color(.91,.83,.58,.45))
			# Small warm soil breaks and wildflowers make open spaces
			# legible without additional foliage nodes or collisions.
			if rng.randf() < (0.23 if kind in ["farmland","field"] else 0.12):
				_ground_spot(spots,spot_colors,spot_indices,p+Vector2(13,14),rng.randf_range(3.0,12.0),
					Color(.43,.34,.23,.10 if kind=="forest" else .19))
			elif rng.randf() < .045 and kind in ["grass","forest","meadow","city"]:
				for f in 3:
					var offset := Vector2.from_angle(float(f)*TAU/3.0)*5.0
					_ground_spot(spots,spot_colors,spot_indices,p+offset,2.2,Color(.79,.78,.63,.58))
	if not spot_indices.is_empty():
		RenderingServer.canvas_item_add_triangle_array(terrain_canvas.get_canvas_item(),spot_indices,spots,spot_colors)
	# Two additional submissions for the stalks in each tile.
	if not shade_points.is_empty():DetailBatch.draw(terrain_canvas,shade_points,shade_colors,2.0)
	if not light_points.is_empty():DetailBatch.draw(terrain_canvas,light_points,light_colors,2.3)


## One mesh for all the small soil breaks, flowers and seed heads in a cell.
static func _ground_spot(vertices: PackedVector2Array,colors: PackedColorArray,indices: PackedInt32Array,center: Vector2,radius: float,ink: Color) -> void:
	var first:=vertices.size()
	vertices.append(center)
	colors.append(ink)
	for i in 8:
		vertices.append(center+Vector2.from_angle(i*TAU/8.0)*radius)
		colors.append(Color(ink,ink.a*.36))
		indices.append(first)
		indices.append(first+1+i)
		indices.append(first+1+(i+1)%8)
