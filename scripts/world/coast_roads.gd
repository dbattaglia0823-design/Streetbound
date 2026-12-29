extends Node2D
const DetailBatch = preload("res://scripts/world/static_detail_batch.gd")
const PPM := 20.0
const RoadJump = preload("res://scripts/world/road_jump.gd")
const Elevation = preload("res://scripts/world/road_elevation.gd")
const TrackKerbs=preload("res://scripts/world/track_kerbs.gd")
const JunctionFurniture=preload("res://scripts/world/junction_furniture.gd")
const CornerGeometry=preload("res://scripts/world/junction_corner_geometry.gd")
## Editor-only draft masking. Cleared on editor close; game data stays intact.
static var editor_hidden: Dictionary={}
const Walkways = preload("res://scripts/world/urban_walkways.gd")
const PortalArt = preload("res://scripts/world/coast_tunnel_terrain.gd")
const Clip = preload("res://scripts/world/road_marking_clip.gd")
const Finish=preload("res://scripts/world/environment_finishing_rules.gd")
const Lanes=preload("res://scripts/world/traffic_lane_geometry.gd")
var render_stage := 0
var miniature_detail := false
var world: Node2D
var origin_m := Vector2.ZERO
var extent_px := Vector2.ZERO
var road_batches: Array[Dictionary] = []
var junction_list: Array[Dictionary] = []

# Split only static, unordered surface passes. Each CanvasItem then has
# bounds for just one continuous road or junction. Godot culls it in
# camera space without clipping the geometry, UVs or marking phases.
const MAX_SECTIONS_PER_PASS := 96
var partition_static := false
var _sections: Array[Node2D]=[]

func point(raw: Array) -> Vector2:
	return (Vector2(float(raw[0]),float(raw[1]))-origin_m)*PPM

func _section(batch:Dictionary,junction:Dictionary)->void:
	var section:Node2D=get_script().new()
	section.world=world
	section.origin_m=origin_m
	section.extent_px=extent_px
	section.render_stage=render_stage
	section.miniature_detail=miniature_detail
	if not batch.is_empty():section.road_batches.append(batch)
	if not junction.is_empty():section.junction_list.append(junction)
	_sections.append(section)
	add_child(section)

func _partition()->void:
	if not partition_static or has_meta("road_layer"):return
	# Stage 6 paints the whole junction in source order. Each section keeps
	# the original Z and order while allowing its draw commands to be warmed
	# separately; do not reorder the stage-4 road foundation/paint passes.
	if render_stage==6:
		if junction_list.size()>1 and junction_list.size()<=MAX_SECTIONS_PER_PASS:
			for junction in junction_list:_section({},junction)
		return
	if render_stage>3:return
	for batch in road_batches:
		if batch.road.kind=="railway" or int(batch.road.get("editor_draw_order",0))!=0:return
		if render_stage==3 and world.jumps_by_road.has(int(batch.road.id)):return
	var include_joins:=render_stage==0 or render_stage==3
	var count: int=(junction_list.size() if include_joins else 0)+(road_batches.size() if render_stage<3 else 0)
	if count<2 or count>MAX_SECTIONS_PER_PASS:return
	if include_joins:
		for junction in junction_list:_section({},junction)
	if render_stage<3:
		for batch in road_batches:_section(batch,{})

func _ready() -> void:
	_partition()
	if has_meta("road_layer") and int(get_meta("road_layer")) < 0:
		# The tunnel is lit by its own fixtures, independent of daylight.
		var interior_material := CanvasItemMaterial.new()
		interior_material.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
		material = interior_material
	else:
		material=preload("res://scripts/world/road_surface.tres")

func _offset(path: PackedVector2Array, amount: float) -> PackedVector2Array:
	return Lanes.offset_path(path,amount)

const PAINT_YELLOW := Color("#e5be65")
const PAINT_WHITE := Color("#eeeae0")
const PREVIEW_PAVEMENT := Color("#454e54")
const GRAVEL_PAVEMENT := Color("#929496")
const DIRT_PAVEMENT := Color("#8b6946")
const SAND_PAVEMENT := Color("#d1b77e")
const LOOSE_SHOULDER_PX := 30.0

static func pavement_color(surface: String, preview: bool=false) -> Color:
	match surface.to_upper():
		"GRAVEL":return GRAVEL_PAVEMENT
		"DIRT":return DIRT_PAVEMENT
		"SAND":return SAND_PAVEMENT
		"CONCRETE":return Color("#b9b8ae")
	return PREVIEW_PAVEMENT if preview else Color("#58656c")

## Dedicated palette markers let the same procedural grain shade both
## the compacted driving surface and its softer contrasting edge.
static func shoulder_color(surface: String) -> Color:
	match surface.to_upper():
		"GRAVEL":return Color("#707274")
		"DIRT":return Color("#705235")
		"SAND":return Color("#b59a65")
	return Color.TRANSPARENT

## Two indexed rails with shared vertices. Bounded miters keep adjacent faces
## welded around bends. All distances and alpha falloff use world pixels.
static func edge_band(canvas: CanvasItem,path: PackedVector2Array,inner: float,outer: float,ink: Color,only_side: float=0.0) -> void:
	if path.size()<2:return
	var vertices:=PackedVector2Array()
	var colors:=PackedColorArray()
	var indices:=PackedInt32Array()
	for side in [-1.0,1.0]:
		if only_side!=0.0 and only_side!=side:continue
		var a:=Walkways.offset(path,float(side)*inner)
		var b:=Walkways.offset(path,float(side)*outer)
		for i in path.size():
			var start:=vertices.size()
			vertices.append(a[i])
			vertices.append(b[i])
			colors.append(ink)
			colors.append(Color(ink,0.0))
			if i>0:
				indices.append_array(PackedInt32Array([start-2,start-1,start,start,start-1,start+1]))
	RenderingServer.canvas_item_add_triangle_array(canvas.get_canvas_item(),indices,vertices,colors)

static func draw_lane_shading(canvas: CanvasItem,path: PackedVector2Array,width: float,road: Dictionary) -> void:
	var kind:=str(road.get("kind",road.get("roadClass","")))
	var edge:=width*.5
	if Walkways.is_loose(road):
		edge_band(canvas,path,edge,edge-minf(20.0,width*.16),Color(.19,.13,.08,.09))
	elif kind=="alley":
		edge_band(canvas,path,edge,edge-12.0,Color(.10,.09,.08,.36))
	elif kind in ["local","arterial","city"] and Walkways.width_px(road)>0.0:
		edge_band(canvas,path,edge,edge-16.0,Color(.048,.058,.061,.48))
	elif TrackKerbs.is_track(road):
		edge_band(canvas,path,edge-TrackKerbs.KERB_WIDTH,edge-TrackKerbs.KERB_WIDTH-11.0,Color(.08,.09,.10,.31))

static func draw_loose_shoulder(canvas: CanvasItem,path: PackedVector2Array,width: float,surface: String) -> void:
	if path.size()<2:return
	var color:=shoulder_color(surface)
	if color.a>0.0:edge_band(canvas,path,width*.5-minf(10.0,width*.09),width*.5+LOOSE_SHOULDER_PX,color)

static func _junction_material(surface: String,shoulder: bool) -> Color:
	return shoulder_color(surface) if shoulder else pavement_color(surface)

static func seam_start(half:PackedVector2Array) -> PackedVector2Array:
	var span:=maxf(half[2].distance_to(half[1]),half[3].distance_to(half[0]))
	var ratio:=minf(.55,LOOSE_SHOULDER_PX/maxf(.01,span))
	return PackedVector2Array([half[3].lerp(half[0],ratio),half[2].lerp(half[1],ratio)])

## An angled two-road end join has two actual road extensions, not a
## separately surfaced intersection apron. Both halves share identical vertices.
static func draw_road_end_join(canvas: CanvasItem,junction: Dictionary,roads: Dictionary,origin: Vector2=Vector2.ZERO,shoulder: bool=false) -> void:
	var halves: Array=junction.get("road_end_halves",[])
	if halves.size()!=2:return
	for i in 2:
		var road: Dictionary=roads.get(int(junction.approaches[i].road),{})
		var surface:=str(road.get("surface","ASPHALT")).to_upper()
		var patch:=PackedVector2Array()
		for raw in halves[i]:patch.append((Vector2(raw[0],raw[1])-origin)*PPM)
		if not shoulder:
			var other:Dictionary=roads.get(int(junction.approaches[1-i].road),{})
			var opposite:=str(other.get("surface","ASPHALT")).to_upper()
			var crossfade:=Walkways.is_loose(road) and (not Walkways.is_loose(other) or surface<opposite)
			if crossfade and patch.size()==4:
				# The seam is edge 2–3. Grade only inside the loose half,
				# even for dissimilar widths and a join at an acute angle.
				canvas.draw_colored_polygon(patch,pavement_color(opposite))
				var ink:=pavement_color(surface)
				var start:=seam_start(patch)
				var end:=PackedVector2Array([start[0],start[1],patch[2],patch[3]])
				var clear:=Color(ink,0.0)
				canvas.draw_colored_polygon(PackedVector2Array([patch[0],patch[1],start[1],start[0]]),ink)
				canvas.draw_polygon(end,PackedColorArray([ink,ink,clear,clear]))
			else:
				canvas.draw_colored_polygon(patch,pavement_color(surface))
			continue
		# Only the two outer road edges receive a shoulder. Never draw
		# one across the material seam or across the road mouth.
		var kind:=str(road.get("kind",road.get("roadClass","")))
		var color:=shoulder_color(surface)
		var width: float=LOOSE_SHOULDER_PX*2.0
		if color.a<=0.0 and kind=="alley":color=Color("#77736b");width=10.0
		if color.a<=0.0 and kind in ["city","local","arterial"]:
			var walk: float=Walkways.width_px(road)
			if walk>0.0:color=Walkways.SIDEWALK_BASE;width=walk*2.0+2.0
		if color.a<=0.0:continue
		canvas.draw_line(patch[1],patch[2],color,width,true)
		canvas.draw_line(patch[3],patch[0],color,width,true)

## Shared material fill for both gameplay and editor junctions. In a
## two-arm mixed-surface join, split the actual junction polygon between
## the mouths instead of laying asphalt across the loose road.
static func junction_pavement(canvas: CanvasItem,polygon: PackedVector2Array,junction: Dictionary,roads: Dictionary,origin: Vector2=Vector2.ZERO,shoulder: bool=false) -> void:
	if polygon.size()<3:return
	var arms: Array=junction.get("approaches",[])
	if arms.is_empty():
		if not shoulder:canvas.draw_colored_polygon(polygon,pavement_color("ASPHALT"))
		return
	var first: Dictionary=roads.get(int(arms[0].road),{})
	var surface:=str(first.get("surface","ASPHALT")).to_upper()
	if arms.size()!=2:
		for arm in arms:
			var road: Dictionary=roads.get(int(arm.road),{})
			if not Walkways.is_loose(road):
				surface=str(road.get("surface","ASPHALT")).to_upper()
				break
	var fill:=_junction_material(surface,shoulder)
	if arms.size()!=2:
		if fill.a>0.0:canvas.draw_colored_polygon(polygon,fill)
		if not shoulder:
			_blend_loose_mouths(canvas,polygon,arms,roads,surface,origin)
		return
	var second: Dictionary=roads.get(int(arms[1].road),{})
	var other:=str(second.get("surface","ASPHALT")).to_upper()
	var other_fill:=_junction_material(other,shoulder)
	if fill==other_fill:
		if fill.a>0.0:canvas.draw_colored_polygon(polygon,fill)
		return
	var a: Vector2=(Vector2(float(arms[0].p[0]),float(arms[0].p[1]))-origin)*PPM
	var b: Vector2=(Vector2(float(arms[1].p[0]),float(arms[1].p[1]))-origin)*PPM
	if a.distance_squared_to(b)<.01:
		if fill.a>0.0:canvas.draw_colored_polygon(polygon,fill)
		return
	var along: Vector2=(b-a).normalized()
	var across: Vector2=along.orthogonal()
	var middle: Vector2=(a+b)*.5
	var reach:=1.0
	for p in polygon:reach=maxf(reach,p.distance_to(middle)+2.0)
	var half:=PackedVector2Array([middle-across*reach,middle+across*reach,middle+across*reach+along*reach,middle-across*reach+along*reach])
	if not shoulder:
		canvas.draw_colored_polygon(polygon,fill)
	elif fill.a>0.0:
		var first_half:=PackedVector2Array([middle+across*reach,middle-across*reach,middle-across*reach-along*reach,middle+across*reach-along*reach])
		for patch in Geometry2D.intersect_polygons(polygon,first_half):
			if patch.size()>=3:canvas.draw_colored_polygon(patch,fill)
	if other_fill.a>0.0:
		for patch in Geometry2D.intersect_polygons(polygon,half):
			if patch.size()>=3:canvas.draw_colored_polygon(patch,other_fill)

## A short graded transition on the paved side of mixed-material T and X
## junctions. The centre of the crossing and all stop controls stay clear.
static func _blend_loose_mouths(canvas: CanvasItem,polygon:PackedVector2Array,arms: Array,roads: Dictionary,base_surface:String,origin: Vector2) -> void:
	for arm in arms:
		var road: Dictionary=roads.get(int(arm.road),{})
		if not Walkways.is_loose(road) or not arm.has("direction") or str(road.surface).to_upper()==base_surface:continue
		var axis:=Vector2(float(arm.direction[0]),float(arm.direction[1])).normalized()
		var mouth: Vector2=(Vector2(arm.p[0],arm.p[1])-origin)*PPM
		var depth:=minf(2.65,float(arm.get("setback",4.0))*.4)*PPM
		var half:=float(arm.width)*.5*PPM
		if axis==Vector2.ZERO or half<=0.0 or depth<1.0:continue
		var ink:=pavement_color(str(road.surface))
		# Geometry of the graded apron is restricted to the junction.
		# The old unbounded triangle strip could trespass onto adjacent
		# sidewalks and dirt approaches at inexact or acute mouths.
		for i in 12:
			var t0:=float(i)/12.0
			var t1:=float(i+1)/12.0
			var a:=mouth+axis.orthogonal()*lerpf(-half,half,t0)
			var b:=mouth+axis.orthogonal()*lerpf(-half,half,t1)
			var reach0:=depth*(.78+.20*sin(t0*19.0)+.09*cos(t0*33.0))
			var reach1:=depth*(.78+.20*sin(t1*19.0)+.09*cos(t1*33.0))
			var strip:=PackedVector2Array([a+axis*2.0,b+axis*2.0,b-axis*reach1,a-axis*reach0])
			for patch in Geometry2D.intersect_polygons(polygon,strip):
				if patch.size()<3 or Geometry2D.triangulate_polygon(patch).is_empty():continue
				var colors:=PackedColorArray()
				for p in patch:
					var cross_fraction:=clampf((p-a).dot(axis.orthogonal())/maxf(a.distance_to(b),.01),0.0,1.0)
					var reach:=lerpf(reach0,reach1,cross_fraction)
					colors.append(Color(ink,clampf(1.0+(p-mouth).dot(axis)/maxf(reach,1.0),0.0,1.0)))
				canvas.draw_polygon(patch,colors)

## Metric paint plan from the actual directional lane layout.
static func marking_plan(road: Dictionary, width_px: float, include_edges: bool = true) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var kind := str(road.get("kind",road.get("roadClass","local")))
	var surface := str(road.get("surface","ASPHALT")).to_upper()
	if TrackKerbs.is_track(road) or surface in ["GRAVEL","DIRT","SAND"] or kind in ["alley","driveway","street","service","track","railway"] or not bool(road.get("markings",true)):
		return result
	var data := {"kind":kind,"lanes":int(road.get("lanes",2)),"width":width_px/PPM}
	var layout := Lanes.layout(data)
	var divider := float(layout.divider)*PPM
	var fast := kind in ["highway","arterial","onramp"]
	var line_width := 3.0 if fast else 2.4
	var dash := 60.0
	var gap := 180.0 if fast else 120.0
	if int(layout.reverse)>0 and int(layout.forward)>0:
		if kind in ["highway","arterial","mountain"]:
			for side in [-1.0,1.0]:
				result.append({"offset":divider+float(side)*3.5,"width":line_width,"color":PAINT_YELLOW,"dash":0.0,"gap":0.0})
		else:
			result.append({"offset":divider,"width":line_width,"color":PAINT_YELLOW,"dash":dash,"gap":gap})
	for direction in [1,-1]:
		for lane in range(1,int(layout.forward if direction>0 else layout.reverse)):
			result.append({"offset":divider+direction*float(layout.width)*lane*PPM,"width":line_width,"color":PAINT_WHITE,"dash":dash,"gap":gap})
	if include_edges:
		for side in [-1.0,1.0]:
			result.append({"offset":float(side)*maxf(0.0,width_px*.5-7.0),"width":line_width,"color":PAINT_YELLOW if kind=="onramp" and int(road.get("lanes",1))==1 and side<0 else PAINT_WHITE,"dash":0.0,"gap":0.0})
	return result

## Use centerline station, not offset curve length, across clipped chunks.
static func dash_spans(station: float, length: float, dash: float, gap: float) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if length<=.001 or dash<=0.0 or gap<=0.0:return result
	var at := 0.0
	var cycle := dash+gap
	while at<length-.001:
		var phase := fposmod(station+at,cycle)
		var step := minf(length-at,dash-phase if phase<dash else cycle-phase)
		if step<.001:
			at+=.001
			continue
		if phase<dash:
			result.append({"from":at/length,"to":(at+step)/length,"index":floori((station+at)/cycle)})
		at+=step
	return result

static func paint_lane_lines(canvas: CanvasItem,path: PackedVector2Array,road: Dictionary,width_px: float,station: float=0.0,include_edges: bool=true) -> void:
	if path.size()<2:return
	for spec in marking_plan(road,width_px,include_edges):
		var stripe := Lanes.offset_path(path,float(spec.offset))
		var ink: Color=spec.color
		if float(spec.dash)<=0.0:
			canvas.draw_polyline(stripe,ink,float(spec.width),true)
			continue
		var cursor := station
		var dash_points := PackedVector2Array()
		var dash_colors := PackedColorArray()
		for i in range(1,path.size()):
			var length := path[i-1].distance_to(path[i])
			for span in dash_spans(cursor,length,float(spec.dash),float(spec.gap)):
				var dash_index := int(span.index)
				var weathered := ink
				weathered.a *= .80 if posmod(dash_index,13) in [2,9] else .97
				dash_points.append(stripe[i-1].lerp(stripe[i],float(span.from)))
				dash_points.append(stripe[i-1].lerp(stripe[i],float(span.to)))
				dash_colors.append(weathered)
			cursor+=length
		if not dash_points.is_empty():
			DetailBatch.draw(canvas,dash_points,dash_colors,float(spec.width))

## Compact world-stationed road wear. Every position is derived from the
## baked road phase, so neighboring streamed chunks produce the same rhythm.
## One cached drawing pass per road chunk; no decals, textures or physics nodes.
static func wear_stations(start: float, length: float, spacing: float = 480.0) -> PackedFloat32Array:
	var result := PackedFloat32Array()
	if length <= 0.0 or spacing <= 0.0:
		return result
	var at := ceilf((start - .01) / spacing) * spacing
	while at < start + length - .01:
		result.append(at)
		at += spacing
	return result

func _road_wear(path: PackedVector2Array, road: Dictionary, width: float, station: float) -> void:
	# Race circuits stay pristine; gravel is already given its own aggregate.
	if str(road.surface) in ["GRAVEL","DIRT","SAND"] or str(road.kind) == "track" or width < 140.0:
		return
	var passed := station
	for i in range(1, path.size()):
		var start := path[i - 1]
		var span := path[i] - start
		var length := span.length()
		if length <= .01:
			continue
		var tangent := span / length
		var normal := tangent.orthogonal()
		for sample in wear_stations(passed, length):
			var center := start + tangent * (sample - passed)
			# Assign the mark to one chunk even if its strokes cross that
			# chunk's edge; the neighboring chunk must not draw it twice.
			var edge: float = float(world.chunk_m) * PPM
			if center.x < 0.0 or center.y < 0.0 or center.x >= edge or center.y >= edge:
				continue
			var index := int(round(sample / 480.0))
			var side := -1.0 if index % 2 == 0 else 1.0
			var lane_center := center + normal * side * width * .22
			if index % 4 == 0:
				# Slightly irregular resurfaced rectangle, kept in a travel lane.
				var half_long := 30.0 + float(posmod(floori(float(index)/4.0), 5)) * 9.0
				var half_wide := minf(34.0, width * .12)
				var corners := PackedVector2Array([
					lane_center - tangent * half_long - normal * half_wide,
					lane_center + tangent * half_long - normal * (half_wide - 4.0),
					lane_center + tangent * (half_long - 5.0) + normal * half_wide,
					lane_center - tangent * (half_long + 3.0) + normal * half_wide
				])
				draw_colored_polygon(corners, Color(.12, .15, .17, .20))
				draw_line(corners[0], corners[1], Color(.60, .61, .56, .18), 1.7, true)
			elif index % 3 == 0:
				# Short sealed cracks follow the wheel-worn portion of the lane.
				var p := lane_center - tangent * 27.0
				var q := lane_center + tangent * 9.0 + normal * 6.0
				var finish := lane_center + tangent * 33.0 - normal * 4.0
				draw_line(p, q, Color(.13, .18, .21, .32), 1.9, true)
				draw_line(q, finish, Color(.13, .18, .21, .25), 1.4, true)
			if index % 5 == 0 and str(road.kind) not in ["local", "arterial"]:
				# Faint edge unraveling on rural/highland roads, inside the
				# actual pavement so the shoulder collision remains untouched.
				var shoulder := center + normal * side * (width * .5 - 10.0)
				draw_line(shoulder - tangent * 28.0, shoulder + tangent * 23.0,
					Color(.30, .28, .24, .24), 6.0, true)
		passed += length

func _paver_joints(path: PackedVector2Array, width: float, station: float) -> void:
	var lines := PackedVector2Array()
	var cursor := station
	for i in range(1,path.size()):
		var a := path[i-1]
		var b := path[i]
		var length := a.distance_to(b)
		if length<.001: continue
		var direction := (b-a)/length
		var normal := Vector2(-direction.y,direction.x)
		var at := 100.0-fposmod(cursor,100.0)
		while at<length:
			var p := a+direction*at
			for side in [-1.0,1.0]:
				lines.append(p+normal*side*(width*.5+9))
				lines.append(p+normal*side*(width*.5+35))
			at+=100
		cursor+=length
	if not lines.is_empty():DetailBatch.draw(self,lines,PackedColorArray([Color(.48,.49,.44,.24)]),1.3)

## Common road-relative paint geometry. The paved approach width is supplied
## by the junction baker; no assumptions about connecting road classes.
static func approach_stop_line(center: Vector2, direction: Vector2,
		width_px: float, inset_px: float = 10.0) -> PackedVector2Array:
	var along := direction.normalized()
	if along.length_squared() < 0.5 or width_px <= inset_px * 2.0:
		return PackedVector2Array()
	var across := along.orthogonal()
	var half: float = width_px * 0.5 - inset_px
	return PackedVector2Array([center - across * half, center + across * half])


static func approach_crosswalk(center: Vector2, direction: Vector2,
		width_px: float) -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array] = []
	var along := direction.normalized()
	if along.length_squared() < 0.5 or width_px < 84.0:
		return result
	var across := along.orthogonal()
	# Keep stripes inset from kerbs. Compute spacing from the actual approach
	# width so arterials and narrow streets have equal, centered margins.
	var half: float = width_px * 0.5 - 18.0
	var spacing: float = 23.0
	var count: int = maxi(3, floori(2.0 * half / spacing))
	for i in count:
		var offset: float = (float(i) - float(count - 1) * 0.5) * spacing
		var p := center + across * offset
		result.append(PackedVector2Array([
			p - along * 11.0, p + along * 11.0
		]))
	return result


## Return the road-station intervals occupied by driveways on ONE side
## of this road. Only those curb/sidewalk segments are omitted: the asphalt,
## centerline, and opposite sidewalk are unaffected.
func _dealer_curb_gaps(road: Dictionary, side: float) -> Array:
	var gaps: Array = []
	var road_id: int = int(road.get("id", -1))
	if road_id < 0:
		return gaps
	for site in world.dealerships.sites if is_instance_valid(world.dealerships) else []:
		if int(site.get("road_id", -1)) != road_id or \
				float(site.get("road_side", 0.0)) != side:
			continue
		var station: float = float(site.road_station_m)
		# 12m wide driveway plus a modest curb return on either side.
		gaps.append([station - 7.0, station + 7.0])
	# Procedural parking entrances share the same road-relative openings
	# and are cut only on the near side of the matching baked road.
	for access in world.parking_road_openings.get(road_id, []):
		if float(access.get("road_side", 0.0)) != side:
			continue
		var station: float = float(access.station_m)
		var half: float = float(access.get("half_width_m", 6.0))
		gaps.append([station - half, station + half])
	gaps.sort_custom(func(a: Array, b: Array) -> bool:
		return float(a[0]) < float(b[0]))
	return gaps


func _deck_supports(path: PackedVector2Array, width: float, phase: float, layer: int) -> void:
	var station := phase
	for i in range(1,path.size()):
		var a := path[i-1]
		var b := path[i]
		var length := a.distance_to(b)
		if length < .01:continue
		var tangent := (b-a)/length
		for mark in wear_stations(station,length,PPM*31.0):
			var center := a+tangent*(mark-station)
			if not Rect2(Vector2.ZERO,extent_px).has_point(center):continue
			for side in [-1.0,1.0]:
				var foot: Vector2 = center+tangent.orthogonal()*width*.47*side+Vector2(12,25)*layer
				if str(world.surface_at(foot+origin_m*PPM).name) != "GRASS":continue
				draw_circle(foot+Vector2(12,9),21,Color(.08,.09,.08,.28))
				draw_circle(foot,14,Color("626b64"))
				draw_line(foot,foot-Vector2(12,25)*layer,Color("929a93"),20,true)
		station += length


## Slab joints and fine edge highlights are stationed along the road.
func _sidewalk_details(path: PackedVector2Array, phase: float, width: float) -> void:
	var seams := PackedVector2Array()
	var highlights := PackedVector2Array()
	var cracks := PackedVector2Array()
	var passed:=phase
	for i in range(1,path.size()):
		var a:=path[i-1]
		var span:=path[i]-a
		var length:=span.length()
		if length<.01:continue
		var tangent:=span/length
		var normal:=tangent.orthogonal()
		for station in wear_stations(passed,length,clampf(width,PPM*1.2,PPM*2.4)):
			var p:=a+tangent*(station-passed)
			if not Rect2(Vector2.ZERO,extent_px).has_point(p):continue
			var half := maxf(0.0,width*.5-3.0)
			if half<1.0:continue
			seams.append(p-normal*half)
			seams.append(p+normal*half)
			# Occasional fine weathering from the expansion joint, bounded to the slab.
			if int(station/ maxf(1.0,clampf(width,PPM*1.2,PPM*2.4)))%7==0 and width>=24.0:
				var crack := PackedVector2Array([p-normal*half*.35,p+tangent*5.0-normal*half*.22,p+tangent*9.0+normal*half*.08,p+tangent*14.0+normal*half*.2])
				for k in range(1,crack.size()):
					cracks.append(crack[k-1])
					cracks.append(crack[k])
			var highlight:=p+tangent*2
			highlights.append(highlight-normal*(width*.5-3))
			highlights.append(highlight+normal*(width*.5-3))
		passed+=length
	# Submit each material/width as one independent-segment batch.
	if not seams.is_empty():DetailBatch.draw(self,seams,PackedColorArray([Walkways.SIDEWALK_SEAM]),2.4)
	if not cracks.is_empty():DetailBatch.draw(self,cracks,PackedColorArray([Color(.40,.39,.35,.50)]),1.2)
	if not highlights.is_empty():DetailBatch.draw(self,highlights,PackedColorArray([Color(.92,.91,.85,.23)]),1.0)


# Railway ballast and timber sleepers are foundations; steel rails are
# painted after road junctions. Asphalt covers sleepers at level crossings.
# Standard gauge is fixed; authored width controls the ballast corridor.
static func paint_railway(canvas: CanvasItem,path: PackedVector2Array,width: float,phase: float,foundation: bool,miniature: bool=false) -> void:
	if path.size()<2:return
	if foundation:
		canvas.draw_polyline(path,Color("625b50"),width,true)
		canvas.draw_polyline(path,Color("888176"),minf(width,84.0),true)
		if miniature:return
		var ties := PackedVector2Array()
		var cursor := phase
		for i in range(1,path.size()):
			var length := path[i-1].distance_to(path[i])
			if length<.001:continue
			var direction := (path[i]-path[i-1])/length
			var normal := direction.orthogonal()
			for station in wear_stations(cursor,length,12.0):
				var p := path[i-1]+direction*(station-cursor)
				ties.append(p-normal*26.0)
				ties.append(p+normal*26.0)
			cursor+=length
		if not ties.is_empty():DetailBatch.draw(canvas,ties,PackedColorArray([Color("51433a")]),5.0)
		return
	for side in [-1.0,1.0]:
		var rail := Walkways.offset(path,float(side)*14.35)
		canvas.draw_polyline(rail,Color("353b3d"),5.5,true)
		canvas.draw_polyline(rail,Color("c0c5c4"),2.4,true)


func _railway_crossing_signs(road: Dictionary) -> void:
	if miniature_detail:return
	for crossing in road.get("rail_crossings",[]):
		var center := point(crossing.p)
		# Exactly one streamed tile owns a crossing's static signs.
		if not Rect2(Vector2.ZERO,extent_px).has_point(center):continue
		var direction := Vector2(float(crossing.direction[0]),float(crossing.direction[1])).normalized()
		var side := direction.orthogonal()
		for sign in [-1.0,1.0]:
			var at := center+direction*float(sign)*(float(road.width)*PPM*.5+65.0)+side*float(sign)*(float(crossing.width)*PPM*.5+float(crossing.walk)*PPM+15.0)
			draw_circle(at,6.5,Color("5e625e"))
			draw_line(at+Vector2(-8,-8),at+Vector2(8,8),Color("f2eee3"),4.0,true)
			draw_line(at+Vector2(-8,8),at+Vector2(8,-8),Color("f2eee3"),4.0,true)


## A single indexed strip for each cross-section. Reuse the same miter
## at every rail so the shoulders, wheel paths and crown meet on bends.
static func _profile(canvas:CanvasItem, path:PackedVector2Array, offsets:PackedFloat32Array, inks:PackedColorArray) -> void:
	if path.size()<2:return
	var stride:=offsets.size()
	var vertices:=PackedVector2Array()
	var colors:=PackedColorArray()
	var indices:=PackedInt32Array()
	vertices.resize(path.size()*stride)
	colors.resize(vertices.size())
	indices.resize((path.size()-1)*(stride-1)*6)
	# Use a metre-long basis to retain precision on large editor coordinates.
	var basis:=Walkways.offset(path,PPM)
	var n:=0
	for i in path.size():
		var outward:=(basis[i]-path[i])/PPM
		for j in stride:
			var k:=i*stride+j
			vertices[k]=path[i]+outward*offsets[j]
			colors[k]=inks[j]
			if i==0 or j==0:continue
			indices[n]=k-stride-1
			indices[n+1]=k-stride
			indices[n+2]=k-1
			indices[n+3]=k-1
			indices[n+4]=k-stride
			indices[n+5]=k
			n+=6
	RenderingServer.canvas_item_add_triangle_array(canvas.get_canvas_item(),indices,vertices,colors)

## Keep the entire authored lane opaque up to the edge transition.
## The previously drawn shoulder supplies aggregate under this fade.
static func draw_loose_top(canvas:CanvasItem,path:PackedVector2Array,width:float,surface:String) -> void:
	var edge:=width*.5
	var core:=edge-minf(9.0,width*.08)
	var ink:=pavement_color(surface)
	var clear:=Color(ink,0.0)
	_profile(canvas,path,PackedFloat32Array([-edge,-core,core,edge]),PackedColorArray([clear,ink,ink,clear]))

## Continuous shadow, gutter, raised face and cap in one mesh. Positive
## distances run from the carriageway into the walk, including corner arcs.
static func curb_section(canvas:CanvasItem,path:PackedVector2Array,edge:float,side:float,walk:float) -> void:
	var cap:=minf(5.5,walk)
	var offsets:=PackedFloat32Array([-16.0,-4.0,-1.2,0.0,cap*.30,cap*.78,cap])
	for i in offsets.size():offsets[i]=(offsets[i]+edge)*side
	_profile(canvas,path,offsets,PackedColorArray([
		Color(.09,.08,.07,0),Color(.11,.095,.08,.29),Color(.055,.06,.066,.68),
		Color("655f55"),Color("f0ecdc"),Color("ccc7b9"),Color("9d9a91")]))

## Two soft, pressure-darkened troughs per lane in one batch. Zero alpha between
## wheel paths prevents a solid stripe down the middle of a road.
static func loose_tracks(width:float,lanes:int) -> PackedFloat32Array:
	var offsets:=PackedFloat32Array()
	var count:=clampi(lanes,1,6)
	var lane_width:=width/count
	var track:=minf(14.0,lane_width*.22)
	var radius:=minf(10.0,lane_width*.16)
	for i in count:
		var center:=(i+.5)*lane_width-width*.5
		for wheel in [-1.0,1.0]:
			var at:=center+track*float(wheel)
			offsets.append(at-radius)
			offsets.append(at)
			offsets.append(at+radius)
	return offsets

static func draw_loose_wear(canvas:CanvasItem,path:PackedVector2Array,width:float,road:Dictionary) -> void:
	var offsets:=loose_tracks(width,int(road.get("lanes",2)))
	var ink:=Color(.185,.125,.075,.25)
	match str(road.surface).to_upper():
		"GRAVEL":ink=Color(.13,.14,.13,.19)
		"SAND":ink=Color(.42,.31,.17,.23)
	var colors:=PackedColorArray()
	for i in offsets.size():colors.append(ink if i%3==1 else Color(ink,0.0))
	_profile(canvas,path,offsets,colors)

func _roads(stage: int, batches: Array[Dictionary]) -> void:
	for batch in batches:
		if editor_hidden.has(int(batch.road.get("id",-1))):continue
		var path: PackedVector2Array = batch.path
		var r: Dictionary = batch.road
		var width := float(r.width) * PPM
		if str(r.kind)=="railway":
			if stage==2 and r.has("rail_terminal"):
				var terminal: Dictionary=r.rail_terminal
				var mouth:=point(terminal.p)
				var direction:=Vector2(float(terminal.toward[0]),float(terminal.toward[1])).normalized()
				if Rect2(Vector2.ZERO,extent_px).has_point(mouth):
					if bool(terminal.get("decorative",false)):PortalArt.draw_rail_preview_portal(self,mouth,direction,width*.5,true)
					else:PortalArt.draw_rail_barrier(self,mouth,direction.orthogonal(),width*.5+24.0)
			if bool(r.get("rail_hidden",false)):continue
			if stage==0:paint_railway(self,path,width,float(batch.phase),true,miniature_detail)
			# Underground approach composite uses stages 0–2, not the final junction pass.
			if stage==2 and has_meta("road_layer") and Elevation.is_open_cut(r):
				paint_railway(self,path,width,float(batch.phase),false,miniature_detail)
				if bool(r.get("rail_portal_blocked",false)):
					var first:=Elevation.endpoint_layer(r,true)<0
					var mouth:=point(r.points[0 if first else -1])
					var inside:=point(r.points[1 if first else -2])
					if Rect2(Vector2.ZERO,extent_px).has_point(mouth):
						PortalArt.draw_rail_barrier(self,mouth,(inside-mouth).normalized().orthogonal(),width*.5)
			continue
		var walk_width := Walkways.width_px(r)
		var open_cut := Elevation.is_open_cut(r)
		# Surface approaches use ordinary textured asphalt, not interior material.
		var layer := 0 if open_cut and not has_meta("road_layer") else Elevation.artwork_layer(r)
		var urban: bool = layer == 0 and not open_cut and r.kind in ["local", "arterial"] and not TrackKerbs.is_track(r) and not Walkways.is_loose(r)
		var gravel: bool = Walkways.is_loose(r)
		if stage == 0:
			if gravel and layer==0 and not open_cut:
				for section in Clip.parts(path,float(batch.phase),r.get("bend_gaps",[])):
					draw_loose_shoulder(self,section.path,width,str(r.surface))
				continue
			if Elevation.is_open_cut(r):
				# Excavated ground is absent; the wider foundation is the
				# exposed trench floor, not a painted-over terrain region.
				draw_polyline(path,Color("625b50"),width+48.0,true)
			if open_cut and layer==0:
				draw_polyline(path,Color("777a70"),width+35,true)
				draw_polyline(path,Color("96958a"),width+23,true)
			elif layer != 0:
				if layer > 0:
					_deck_supports(path,width,float(batch.phase),layer)
					var shadow := PackedVector2Array()
					for point_px in path:
						shadow.append(point_px+Vector2(19,30)*layer)
					draw_polyline(shadow,Color(.09,.12,.14,.38),width+16.0,true)
					draw_polyline(shadow,Color("69746d"),width-7.0,true)
				draw_polyline(path,Color("2d3740") if layer > 0 else Color("30343a"),width+(24.0 if layer>0 else 58.0),true)
			elif urban and walk_width > 0.0:
				# Both sides are real road-relative paths, not disconnected
				# rectangles. Their mitered offsets follow every road bend.
				for side in [-1.0, 1.0]:
					var gaps: Array = r.get("marking_gaps",[]).duplicate()
					gaps.append_array(_dealer_curb_gaps(r,float(side)))
					gaps.sort_custom(func(a: Array,b: Array)->bool:return float(a[0])<float(b[0]))
					for section in Clip.parts(path, float(batch.phase),gaps):
						var walkway := Walkways.urban_sidewalk_center(
							section.path, width, float(side),walk_width)
						draw_polyline(walkway, Walkways.SIDEWALK_EDGE,
							walk_width + 8.0, true)
						draw_polyline(walkway, Walkways.SIDEWALK_BASE,
							walk_width + 2.0, true)
						var outside := Walkways.urban_sidewalk_outer(
							section.path, width, float(side),walk_width)
						if not miniature_detail:
							edge_band(self,outside,1.0,17.0,Color(.08,.10,.07,.33),float(side))
						draw_polyline(outside, Color("aaa99e"), 3.0, true)
						if not miniature_detail:_sidewalk_details(walkway,float(section.phase),walk_width)
			elif urban:
				pass # Width zero: no automatic sidewalk or substitute shoulder.
			elif r.kind=="alley":
				for section in Clip.parts(path,float(batch.phase),r.get("bend_gaps",[])):
					draw_polyline(section.path,Color("77736b"),width+10.0,true)
			else:
				for section in Clip.parts(path,float(batch.phase),r.get("bend_gaps",[])):
					draw_polyline(section.path,Color("777a70"),width+35,true)
					draw_polyline(section.path,Color("96958a"),width+23,true)
		elif stage == 1:
			var connected_cuts:Array=r.get("bend_gaps",[]).duplicate()
			for entry in world.data.get("connected_surface_cuts",{}).get(int(r.id),[]):
				if entry.roads.any(func(id:Variant)->bool:return editor_hidden.has(int(id))):continue
				connected_cuts.append(entry.gap)
			if not connected_cuts.is_empty():
				connected_cuts.sort_custom(func(a:Array,b:Array)->bool:return float(a[0])<float(b[0]))
				for section in Clip.parts(path,float(batch.phase),connected_cuts):
					if gravel and not miniature_detail and layer==0 and not open_cut:
						draw_loose_top(self,section.path,width,str(r.surface))
					else:
						draw_polyline(section.path,pavement_color(str(r.surface)),width,true)
					if not miniature_detail and not gravel:_road_wear(section.path,r,width,float(section.phase))
				continue
			if layer < 0:
				draw_polyline(path,Color("505960"),width,true)
				continue
			if gravel and not miniature_detail and layer==0 and not open_cut:
				draw_loose_top(self,path,width,str(r.surface))
			else:
				draw_polyline(path,pavement_color(str(r.surface)),width,true)
			if not gravel and not miniature_detail:
				_road_wear(path, r, width, float(batch.phase))
				# Dark lane wear tracks look like painted stripes on narrow alleys.
				if r.kind=="alley" or TrackKerbs.is_track(r):continue
				var lanes: Array=[]
				var layout:=Lanes.layout(r)
				for direction in [1,-1]:
					for lane in int(layout.forward if direction>0 else layout.reverse):
						lanes.append(Lanes.lane_offset(r,direction,lane)*PPM)
				for lane in lanes:
					for wheel in [-13.0,13.0]:
						draw_polyline(_offset(path,float(lane)+wheel),Color(.10,.13,.15,.105),14,true)
		elif stage == 2:
			# Road junctions and side entrances use the same station-clipped
			# spans as lane markings. Kerbs must never cross an open junction
			# mouth even when the main road path itself remains continuous.
			for piece in batch.markings:
				var visible_path: PackedVector2Array = piece.path
				if not miniature_detail and layer==0 and not open_cut and not urban:
					draw_lane_shading(self,visible_path,width,r)
					if gravel:draw_loose_wear(self,visible_path,width,r)
				if urban and walk_width > 0.0 and visible_path.size() >= 2:
					for side in [-1.0, 1.0]:
						# Junctions are already removed from visible_path.
						# Dealer openings cut only the roadside kerb and
						# painted edge line nearest their driveway.
						for section in Clip.parts(visible_path,
								float(piece.phase), _dealer_curb_gaps(r, float(side))):
							if not miniature_detail:
								curb_section(self,section.path,width*.5,float(side),walk_width)
							else:
								draw_polyline(Walkways.offset(section.path,float(side)*(width*.5+1.5)),Color("c8c5b9"),4.0,true)
							if not bool(r.get("markings",true)):continue
							draw_polyline(_offset(section.path,
								float(side) * (width * .5 - 7.0)),
								PAINT_WHITE, 3.0 if r.kind=="arterial" else 2.4, true)
				if open_cut and layer<0:
					for side in [-1.0,1.0]:
						var rim := _offset(visible_path,side*(width*.5+24.0))
						draw_polyline(rim,Color("3d3933"),11.0,true)
						draw_polyline(rim,Color("b0a38d"),4.0,true)
				if layer != 0:
					for side in [-1.0,1.0]:
						var wall := _offset(visible_path,side*width*.5)
						if layer<0:
							# Concrete wall section outside the usable pavement, with a dark
							# outer coping, lit inner face and continuous safety stripe.
							var outer:=_offset(visible_path,side*(width*.5+17.0))
							draw_polyline(outer,Color("202329"),25.0,true)
							draw_polyline(outer,Color("8b8e8f"),17.0,true)
							draw_polyline(wall,Color("d1c8b5"),7.0,true)
						else:
							draw_polyline(wall,Color("9aa8a8"),7.0,true)
						if layer < 0 and r.kind!="alley":
							var cursor := float(piece.phase)
							for i in range(1,wall.size()):
								var length := wall[i-1].distance_to(wall[i])
								for span in dash_spans(cursor,length,16.0,174.0):
									var lamp_a:=wall[i-1].lerp(wall[i],float(span.from))
									var lamp_b:=wall[i-1].lerp(wall[i],float(span.to))
									draw_line(lamp_a,lamp_b,Color(.92,.71,.39,.22),23.0,true)
									draw_line(lamp_a,lamp_b,Color("e7ba70"),9.0,true)
									draw_line(lamp_a,lamp_b,Color("fff0c8"),3.0,true)
								cursor += length
				_paint(visible_path,r,width,float(piece.phase))

## Manhole covers, faded utility repairs and compact rain drains. Derived
## from the global road station so marks continue across streamed chunk seams.
## Excludes junction mouths because _paint receives clipped marking spans.
func _street_surface_details(path: PackedVector2Array, road: Dictionary, width: float, station: float) -> void:
	if Walkways.is_loose(road) or road.kind not in ["local", "arterial"] or path.size() < 2:
		return
	var spacing := 1260.0
	var passed := station
	for i in range(1, path.size()):
		var a := path[i - 1]
		var b := path[i]
		var segment := b - a
		var length := segment.length()
		if length <= .01:
			continue
		var tangent := segment / length
		var normal := tangent.orthogonal()
		var sample := ceilf((passed + .05) / spacing) * spacing
		while sample < passed + length - .05:
			var center := a + tangent * (sample - passed)
			# Side gutters and utility fittings must stay within this chunk.
			if center.x >= 12.0 and center.y >= 12.0 and \
				center.x < world.chunk_m * PPM - 12.0 and \
				center.y < world.chunk_m * PPM - 12.0:
				var n := int(sample / spacing)
				var cover := center + normal * (width * (.26 if n % 2 == 0 else -.26))
				draw_circle(cover, 15.0, Color(.15,.21,.23,.30))
				draw_arc(cover, 11.0, 0.0, TAU, 12, Color(.53,.56,.53,.34), 2.1, true)
				for side in [-1.0, 1.0]:
					var drain: Vector2 = center + normal * float(side) * (width * .5 - 18.0)
					draw_line(drain - tangent * 13.0, drain + tangent * 13.0,
						Color(.13,.18,.20,.44), 7.0, true)
			sample += spacing
		passed += length


## Extra road-relative storytelling, drawn under final paint and only in
## marking-clipped spans. Small, low-contrast, visual-only surface details.
func _finish_decals(path: PackedVector2Array,road: Dictionary,width: float,station: float) -> void:
	if path.size()<2 or width<120.0 or str(road.surface) in ["GRAVEL","DIRT","SAND"] or str(road.kind) in ["track","onramp"] or road.has("elevation"):return
	var passed:=station
	for i in range(1,path.size()):
		var a:=path[i-1];var b:=path[i]
		var length:=a.distance_to(b)
		if length<.001:continue
		var tangent: Vector2=(b-a)/length
		var normal:=tangent.orthogonal()
		for at in Finish.stations(passed,length,940.0):
			var p:=a+tangent*(at-passed)
			if not Finish.owns(p,extent_px):continue
			var n:=roundi(at/940.0)
			var style: String=world.environment_style_at(origin_m+p/PPM,Finish.road_fallback(str(road.kind))) if world.has_method("environment_style_at") else Finish.style_at(world.data,origin_m+p/PPM,Finish.road_fallback(str(road.kind)))
			var weight:=float(Finish.palette(style).wear)
			var side: float=-1.0 if n%2==0 else 1.0
			var shoulder:=p+normal*side*(width*.5-13.0)
			if style=="industrial":
				# Dark loading-yard stains and tar repairs; no artificial obstacles.
				for k in 3:
					var stain:=p+normal*side*width*.26+tangent*float(k-1)*11.0
					draw_circle(stain,7.0+float(k%2)*3.0,Color(.12,.13,.14,.12*weight))
			elif style=="coastal":
				draw_line(shoulder-tangent*21.0,shoulder+tangent*22.0,Color(.72,.66,.48,.16),5.0,true)
			elif style=="rural":
				draw_line(shoulder-tangent*18.0,shoulder+tangent*16.0,Color(.32,.29,.24,.20),7.0,true)
			else:
				var joint:=p+normal*side*width*.22
				draw_line(joint-tangent*17.0,joint+tangent*17.0+normal*5.0,Color(.17,.21,.23,.20*weight),2.0,true)
				if style=="downtown" and n%3==0:
					draw_line(shoulder-tangent*10.0,shoulder+tangent*10.0,Color(.59,.60,.54,.3),2.0,true)
		passed+=length

func _paint(path: PackedVector2Array,r: Dictionary,width: float,station: float) -> void:
	if Walkways.is_loose(r) or r.kind=="alley":return
	if not miniature_detail:_finish_decals(path,r,width,station)
	var urban: bool = r.kind in ["local","arterial"]
	var gravel: bool = r.surface in ["GRAVEL","DIRT","SAND"]
	if urban and not miniature_detail:
		_paver_joints(path,width,station)
		_street_surface_details(path,r,width,station)
	if gravel or r.kind in ["driveway","alley"]:
		return
	if TrackKerbs.is_track(r):
		TrackKerbs.paint(self,path,width,station)
		return
	paint_lane_lines(self,path,r,width,station,not urban)
## Radial concrete divisions across the outside of a rounded corner.
## Derive the outward normal from the junction centre for either winding.
func _corner_joints(curve: PackedVector2Array,center: Vector2,width: float) -> void:
	if width<13.0 or curve.size()<2:return
	var length:=0.0
	for i in range(1,curve.size()):length+=curve[i-1].distance_to(curve[i])
	var count:=clampi(roundi(length/48.0),1,48)
	var lines:=PackedVector2Array()
	var station:=0.0
	var next:=1
	for i in range(1,curve.size()):
		var span:=curve[i]-curve[i-1]
		var dist:=span.length()
		if dist<.01:continue
		var tangent:=span/dist
		while next<count and length*float(next)/count<=station+dist:
			var at:=curve[i-1]+tangent*(length*float(next)/count-station)
			var outward:=tangent.orthogonal()
			if outward.dot(at-center)<0.0:outward=-outward
			lines.append(at+outward*5.0)
			lines.append(at+outward*(width-3.0))
			next+=1
		station+=dist
	DetailBatch.draw(self,lines,PackedColorArray([Color(.31,.32,.28,.49)]),1.65)

static func urban_sidewalk(road:Dictionary)->bool:
	return str(road.get("kind",road.get("roadClass",""))) in ["arterial","local","city"] and Walkways.width_px(road)>0.0


static func painted_urban_edge(road:Dictionary)->bool:
	return urban_sidewalk(road) and bool(road.get("markings",true))

## Interpolate authored widths by distance along the outside of the fillet.
## Mixed corners fade to zero before the start of a loose shoulder.
static func taper_geometry(curve:PackedVector2Array,a:float,b:float)->Dictionary:
	var path:=PackedVector2Array()
	for v in curve:
		if path.is_empty() or path[-1].distance_squared_to(v)>.01:path.append(v)
	if path.size()<2 or maxf(a,b)<=0:return {}
	var distance:=PackedFloat32Array([0.0])
	for i in range(1,path.size()):
		distance.append(distance[-1]+path[i].distance_to(path[i-1]))
	var outer:=Walkways.offset(path,1.0)
	var pts:=PackedVector2Array()
	var inks:=PackedColorArray()
	var indices:=PackedInt32Array()
	var joints:=PackedVector2Array()
	var next_joint:=36.0
	# One continuous ribbon. Keep the transparent tip in the mesh so the
	# final segment fades to soil even when a fillet has very few samples.
	for i in path.size():
		var n:=outer[i]-path[i]
		var width:=lerpf(a,b,smoothstep(.10,.90,distance[i]/distance[-1]))
		var alpha:=smoothstep(0.0,13.0,width)
		var outside:=path[i]+n*width
		var base:=pts.size()
		var lip:=minf(4.0,width*.22)
		pts.append_array(PackedVector2Array([path[i],path[i]+n*lip,path[i]+n*(lip+minf(1.0,width*.1)),
			outside-n*lip,outside,outside+n*minf(14.0,width*.6)]))
		var stone:=Color(Walkways.SIDEWALK_BASE,alpha)
		var kerb:=Color(Color("c8c5b9"),alpha)
		inks.append_array(PackedColorArray([kerb,kerb,stone,stone,Color(Walkways.SIDEWALK_EDGE,alpha),Color(.08,.10,.07,0)]))
		if i==0:continue
		for k in 5:
			var idx:=base+k
			indices.append_array(PackedInt32Array([idx-6,idx,idx+1,idx-6,idx+1,idx-5]))
		while next_joint<distance[i]:
			var t:=(next_joint-distance[i-1])/(distance[i]-distance[i-1])
			var inside:=path[i-1].lerp(path[i],t)
			var edge:=pts[base-2].lerp(outside,t)
			if inside.distance_to(edge)>18.0:
				var axis:=inside.direction_to(edge)
				joints.append(inside+axis*5.0)
				joints.append(edge-axis*4.0)
			next_joint+=48.0
	return {"points":pts,"colors":inks,"indices":indices,"joints":joints}

static func draw_junction_sidewalk(canvas:CanvasItem,curve:PackedVector2Array,a:float,b:float,detail:bool=true) -> void:
	# Explicit one-sided ribbon, not a centered stroke that protrudes into
	# a lower draw-order approach when foundations span mixed draw bands.
	var mesh:=taper_geometry(curve,a,b)
	if mesh.is_empty():return
	RenderingServer.canvas_item_add_triangle_array(canvas.get_canvas_item(),mesh.indices,mesh.points,mesh.colors)
	if detail:
		DetailBatch.draw(canvas,mesh.joints,PackedColorArray([Color(.31,.32,.28,.49)]),1.65)

## The exact connected alley elbow derives its thin shoulder from the same
## mitered outline instead of ending the two approach shoulders separately.
static func connected_alley_shoulder(canvas:CanvasItem,polygon:PackedVector2Array,junction:Dictionary,roads:Dictionary,origin:Vector2=Vector2.ZERO)->bool:
	if not bool(junction.get("connected_miter",false)) or polygon.size()<3:return false
	for id in junction.get("roads",[]):
		var road:Dictionary=roads.get(int(id),{})
		if str(road.get("kind",road.get("roadClass","")))!="alley":return false
	# Only exterior perimeter edges receive a shoulder. Expanding the whole
	# polygon would also stroke each open approach cap across the driving lane.
	var caps:Dictionary={}
	for i in polygon.size():
		var a:=polygon[i]
		var b:=polygon[(i+1)%polygon.size()]
		for arm in junction.get("approaches",[]):
			var mouth:Vector2=(Vector2(arm.p[0],arm.p[1])-origin)*PPM
			var axis:=Vector2(arm.direction[0],arm.direction[1]).normalized()
			if absf((a-mouth).dot(axis))<1.0 and absf((b-mouth).dot(axis))<1.0:
				caps[i]=true;break
	if caps.is_empty():return false
	var first:=int(caps.keys()[0])
	var path:=PackedVector2Array()
	for n in range(1,polygon.size()+1):
		var i:=(first+n)%polygon.size()
		if caps.has(i):
			if path.size()>=2:canvas.draw_polyline(path,Color("77736b"),10.0,true)
			path=PackedVector2Array()
		else:
			if path.is_empty():path.append(polygon[i])
			path.append(polygon[(i+1)%polygon.size()])
	return true


func _junction_sidewalk_foundations() -> void:
	for j in junction_list:
		if bool(j.get("alley_access",false)) or bool(j.get("track_access",false)):continue
		if int(j.get("road_layer",0))!=0:continue
		var hidden := false
		for road_id in j.get("roads",[]):
			if editor_hidden.has(int(road_id)):
				hidden=true
				break
		if hidden:continue
		if bool(j.get("connected_miter",false)):
			var alley_polygon:=PackedVector2Array()
			for p in j.polygon:alley_polygon.append(point(p))
			var alley_roads:Dictionary={}
			for id in j.roads:alley_roads[int(id)]=world.data.roads[int(id)]
			if connected_alley_shoulder(self,alley_polygon,j,alley_roads,origin_m):continue
		# Loose arms never inherit urban sidewalk aprons from the junction.
		var has_loose:=false
		for road_id in j.get("roads",[]):
			if Walkways.is_loose(world.data.roads[int(road_id)]):has_loose=true;break
		if bool(j.get("road_end_join",false)):
			var seam_roads: Dictionary={}
			for id in j.roads:seam_roads[int(id)]=world.data.roads[int(id)]
			draw_road_end_join(self,j,seam_roads,origin_m,true)
			continue
		if has_loose:
			var approach_roads: Dictionary={}
			for id in j.roads:approach_roads[int(id)]=world.data.roads[int(id)]
			var polygon:=PackedVector2Array()
			for p in j.polygon:polygon.append(point(p))
			for outline in Geometry2D.offset_polygon(polygon,LOOSE_SHOULDER_PX,Geometry2D.JOIN_ROUND):
				junction_pavement(self,outline,j,approach_roads,origin_m,true)
		if bool(j.get("continuous_bend",false)) and j.approaches.size()==2:
			var main: Dictionary=world.data.roads[int(j.approaches[0].road)]
			var other: Dictionary=world.data.roads[int(j.approaches[1].road)]
			if main.kind not in ["local","arterial"] and other.kind not in ["local","arterial"]:
				var bend:=PackedVector2Array()
				for p in j.bend_path:bend.append(point(p))
				if bend.size()>=2:
					var width:=float(j.approaches[0].width)*PPM
					if main.kind=="alley" and other.kind=="alley":draw_polyline(bend,Color("77736b"),width+10,true)
					else:
						draw_polyline(bend,Color("777a70"),width+35,true)
						draw_polyline(bend,Color("96958a"),width+23,true)
				continue
		# Foundation-only sidewalk aprons: every pavement pass covers them.
		for run in CornerGeometry.curb_runs(j):
			if j.approaches.is_empty():
				continue
			var first: Dictionary = j.approaches[int(run.first)]
			var second: Dictionary = j.approaches[int(run.second)]
			var a_urban: bool = world.data.roads[int(first.road)].kind in ["local", "arterial"]
			var b_urban: bool = world.data.roads[int(second.road)].kind in ["local", "arterial"]
			var start_width:=Walkways.width_px(world.data.roads[int(first.road)]) if a_urban and bool(run.start) else 0.0
			var end_width:=Walkways.width_px(world.data.roads[int(second.road)]) if b_urban and bool(run.end) else 0.0
			var corner_width:=maxf(start_width,end_width)
			if corner_width <= 0.0:continue
			var corner := PackedVector2Array()
			for p in run.points: corner.append(point(p))
			if corner.size() < 2:
				continue
			# Road marking gaps end half a metre beyond the mouth. Join
			# that exact end instead of overshooting it with a thick cap.
			var lead:=Vector2(first.direction[0],first.direction[1]).normalized()
			var trail:=Vector2(second.direction[0],second.direction[1]).normalized()
			if bool(run.start) and start_width>0.0:corner.insert(0,corner[0]+lead*10.0)
			if bool(run.end) and end_width>0.0:corner.append(corner[-1]+trail*10.0)
			draw_junction_sidewalk(self,corner,start_width,end_width,not miniature_detail)


## Shared signed visual bands for roads and scenery on the surface.
## Zero retains the legacy defaults (parking below road, roofs above it).
static func surface_draw_z(order: int, default_z: int) -> int:
	return order if order < 0 else (6 + order if order > 0 else default_z)


# Connected surface junctions inherit the highest approach's visual band.
# Physical elevation is deliberately independent of authored draw order.
static func road_order(road:Dictionary) -> int:
	var order:=int(road.get("editor_draw_order",road.get("drawOrder",0)))
	if str(road.get("kind",road.get("roadClass","")))=="alley" and order==0:return -1
	return order


## Draw order is still authored; only connected alleys are lowered as needed
## to avoid stamping the middle of an at-grade through street, including
## across streamed chunk boundaries where sibling draw order can differ.
static func visual_road_orders(junctions:Array,roads:Dictionary) -> Dictionary:
	var orders:Dictionary={}
	for id in roads:orders[id]=road_order(roads[id])
	for junction in junctions:
		if int(junction.get("road_layer",0))!=0 or not bool(junction.get("alley_access",false)):continue
		var main_order:=4096
		for id in junction.get("roads",[]):
			var row:Dictionary=roads.get(int(id),{})
			if not row.is_empty() and str(row.get("kind",row.get("roadClass","")))!="alley":
				main_order=mini(main_order,road_order(row))
		if main_order==4096:continue
		for id in junction.get("roads",[]):
			var row:Dictionary=roads.get(int(id),{})
			if str(row.get("kind",row.get("roadClass","")))=="alley":
				orders[int(id)]=mini(int(orders.get(int(id),road_order(row))),maxi(-5,main_order-1))
	return orders


static func junction_draw_z(junction: Dictionary,roads: Dictionary,orders:Dictionary={}) -> int:
	var z:=-4096
	for id in junction.get("roads",[]):
		var road: Dictionary=roads.get(int(id),{})
		var order:=int(orders.get(int(id),road_order(road)))
		z=maxi(z,surface_draw_z(order,4))
	return 4 if z==-4096 else z

func _draw() -> void:
	if not _sections.is_empty():
		for section in _sections:section.queue_redraw()
		return
	# Raised foundations belong under their approach surfaces. Their final
	# junction pass must never stamp a sidewalk over the finished lane.
	if render_stage==7:
		_junction_sidewalk_foundations()
		return
	if render_stage==5:
		_draw_alley_access()
		return
	if render_stage == 4:
		for stage in 3:
			_roads(stage,road_batches)
		return
	if render_stage < 3:
		if render_stage==0:_junction_sidewalk_foundations()
		# Keep the original staged draw for zero-order roads. Explicit layers
		# are painted as whole roads (foundation, pavement and paint) before
		# or after that default pass, within the same physical elevation.
		var groups: Dictionary={}
		var normal: Array[Dictionary]=[]
		for batch in road_batches:
			var order:=int(batch.road.get("editor_draw_order",0))
			if order==0:normal.append(batch)
			else:
				if not groups.has(order):groups[order]=[]
				groups[order].append(batch)
		var orders: Array=groups.keys()
		orders.sort()
		if render_stage==0:
			for order in orders:
				if int(order)>=0:continue
				var lower: Array[Dictionary]=[]
				lower.assign(groups[order])
				for stage in 3:_roads(stage,lower)
		_roads(render_stage,normal)
		if render_stage==2:
			for order in orders:
				if int(order)<=0:continue
				var upper: Array[Dictionary]=[]
				upper.assign(groups[order])
				for stage in 3:_roads(stage,upper)
		return
	for batch in road_batches:
		var road_id := int(batch.road.id)
		if editor_hidden.has(road_id):continue
		var jump: Dictionary = world.jumps_by_road.get(road_id,{})
		if not jump.is_empty():
			var lip := point(jump.p)
			if Rect2(Vector2.ZERO,extent_px).has_point(lip):
				RoadJump.draw_footprint(self,jump,lip,Vector2(jump.direction[0],jump.direction[1]),false)
	for j in junction_list:
		if bool(j.get("alley_access",false)):continue
		var hidden:=false
		for road_id in j.get("roads",[]):
			if editor_hidden.has(int(road_id)):hidden=true;break
		if hidden:continue
		var polygon := PackedVector2Array()
		for p in j.polygon: polygon.append(point(p))
		if int(j.get("road_layer",0))<0:
			# Only the outside corners are walled: junction approaches stay open.
			draw_colored_polygon(polygon,Color("505960"))
			if str(j.get("control",""))=="lane_transition":
				_paint_lane_transition(j)
			for run in CornerGeometry.curb_runs(j):
				var wall_path:=PackedVector2Array()
				for p in run.points:wall_path.append(point(p))
				if wall_path.size()<2:continue
				draw_polyline(wall_path,Color("30343a"),26.0,true)
				draw_polyline(wall_path,Color("8b8e8f"),16.0,true)
				draw_polyline(wall_path,Color("d1c8b5"),5.0,true)
			continue
		var approach_roads: Dictionary={}
		var has_loose:=false
		for road_id in j.get("roads",[]):
			var road: Dictionary=world.data.roads[int(road_id)]
			approach_roads[int(road_id)]=road
			if Walkways.is_loose(road):has_loose=true
		if bool(j.get("road_end_join",false)):
			draw_road_end_join(self,j,approach_roads,origin_m)
			continue
		junction_pavement(self,polygon,j,approach_roads,origin_m)
		if bool(j.get("track_access",false)):continue
		if bool(j.get("continuous_bend",false)):
			var bend := PackedVector2Array()
			for p in j.get("bend_path",[]):bend.append(point(p))
			var main: Dictionary=world.data.roads[int(j.approaches[0].road)]
			paint_lane_lines(self,bend,main,float(main.width)*PPM,0.0,true)
		if str(j.get("control",""))=="lane_transition":
			_paint_lane_transition(j)
		if str(j.get("control",""))=="merge" or bool(j.get("street_access",false)):
			var through := PackedVector2Array()
			for arm in j.approaches:
				if bool(j.get("street_access",false)):
					if str(arm.get("control","none"))=="none":through.append(point(arm.p))
				elif int(arm.road)!=int(j.get("ramp_road",-1)):through.append(point(arm.p))
			if through.size()==2:
				through.insert(1,point(j.p))
				var main_id := int(j.get("main_road",0))
				if bool(j.get("street_access",false)):
					for arm in j.approaches:
						if str(arm.get("control","none"))=="none":main_id=int(arm.road);break
				var main: Dictionary = world.data.roads[main_id]
				paint_lane_lines(self,through,main,float(main.width)*PPM,0.0,false)
		# Compact external curbs leave vehicle mouths, crosswalks and
		# any tiny stub buried in another roadway free of stray kerbs.
		for run in CornerGeometry.curb_runs(j):
			var curve:Array=run.points
			var path := PackedVector2Array()
			for p in curve: path.append(point(p))
			if path.size()<2:continue
			# Match the tangent at the approach itself. Extending a short
			# interior chord can put the curb across an acute approach.
			if bool(run.aligned):
				var first:Array=j.approaches[int(run.first)].direction
				var second:Array=j.approaches[int(run.second)].direction
				if bool(run.start):path.insert(0,path[0]+Vector2(first[0],first[1]).normalized()*10.0)
				if bool(run.end):path.append(path[-1]+Vector2(second[0],second[1]).normalized()*10.0)
			var incoming:Dictionary=approach_roads.get(int(j.approaches[int(run.first)].road),{})
			var outgoing:Dictionary=approach_roads.get(int(j.approaches[int(run.second)].road),{})
			# A shoulder is not a kerb. This prevents thin white/concrete
			# slivers on rural, dirt or unmarked access intersections.
			if not urban_sidewalk(incoming) or not urban_sidewalk(outgoing) or not bool(run.start) or not bool(run.end):continue
			if miniature_detail:
				draw_polyline(Walkways.offset(path,1.5),Color("c8c5b9"),4.0,true)
			else:
				curb_section(self,path,0.0,1.0,5.5)
			# A clipped city road has its white edge 7 px inside the lip.
			# Continue it around the solid corner only, never across a mouth.
			if not bool(run.aligned) or bool(j.get("continuous_bend",false)):continue
			if not painted_urban_edge(incoming) or not painted_urban_edge(outgoing):continue
			var stripe_width:=3.0 if incoming.kind=="arterial" and outgoing.kind=="arterial" else 2.4
			draw_polyline(Walkways.offset(path,-7.0),PAINT_WHITE,stripe_width,true)
		if not has_loose:
			JunctionFurniture.draw_junction(self,j,origin_m,PPM,world.data.roads)
			for index in j.approaches.size():
				if j.get("corner_hidden_arms",[]).has(index):continue
				var arm:Dictionary=j.approaches[index]
				if str(arm.get("control","")) not in ["stop","yield"]:continue
				var direction:=Vector2(arm.direction[0],arm.direction[1])
				var anchor:=JunctionFurniture.pole_anchor(j,arm,world.data.roads)
				if anchor.is_finite():_sign((anchor-origin_m)*PPM,direction,str(arm.control)=="yield")
	draw_set_transform(Vector2.ZERO)
	# Rails cross even the final junction asphalt, never receive road paint.
	var drawn_signs: Dictionary={}
	for batch in road_batches:
		var rail: Dictionary=batch.road
		if str(rail.kind)!="railway" or editor_hidden.has(int(rail.id)):continue
		paint_railway(self,batch.path,float(rail.width)*PPM,float(batch.phase),false,miniature_detail)
		if not drawn_signs.has(int(rail.id)):
			drawn_signs[int(rail.id)]=true
			_railway_crossing_signs(rail)
	if int(get_meta("road_layer",0))==-1:
		var bounds := Rect2(origin_m,extent_px/PPM)
		for plan in world.tunnel_terrain_plans.values():
			if bool(plan.connected) and bounds.intersects(plan.bounds):
				PortalArt.draw_portal_pavement(self,plan,origin_m,true)

## Match the median and each lane boundary at the two opposing mouths.
## Excess lane lines taper into the outer edge instead of entering oncoming
## pavement. The road paint pass already leaves this entire area unmarked.
func _paint_lane_transition(j: Dictionary) -> void:
	if j.approaches.size()!=2:return
	var a: Dictionary=j.approaches[0];var b: Dictionary=j.approaches[1]
	var ra: Dictionary=world.data.roads[int(a.road)];var rb: Dictionary=world.data.roads[int(b.road)]
	if not bool(ra.get("markings",true)) or not bool(rb.get("markings",true)):return
	var da:=Vector2(a.direction[0],a.direction[1]);var db:=Vector2(b.direction[0],b.direction[1])
	var na:=Vector2(-da.y,da.x);var nb:=Vector2(-db.y,db.x)
	var la:=Lanes.layout(ra);var lb:=Lanes.layout(rb)
	var pa:=point(a.p);var pb:=point(b.p)
	if bool(j.get("tunnel_continuation",false)):
		pa+=da*PPM*.5
		pb+=db*PPM*.5
	var divider_a:=float(la.divider)*float(a.side)
	var divider_b:=float(lb.divider)*float(b.side)
	var center_a:=pa+na*divider_a*PPM
	var center_b:=pb+nb*divider_b*PPM
	if bool(j.get("tunnel_continuation",false)) and ra.kind in ["highway","arterial","mountain"] and rb.kind in ["highway","arterial","mountain"] and int(la.reverse)>0 and int(lb.reverse)>0:
		for stripe_side in [-1.0,1.0]:
			draw_line(center_a+na*3.5*stripe_side,center_b-nb*3.5*stripe_side,PAINT_YELLOW,3.0,true)
	else:
		draw_line(center_a,center_b,PAINT_YELLOW,3.0,true)
	for side in [-1,1]:
		var count_a:=int(la.forward if side*int(a.side)>0 else la.reverse)
		var count_b:=int(lb.forward if -side*int(b.side)>0 else lb.reverse)
		# The edge stripe itself joins the two shoulders and makes the
		# narrowing/widening visually legible even on equal-width pavement.
		var edge_a:=center_a+na*float(side)*maxf(0.0,float(count_a)*float(la.width)*PPM-7.0)
		var edge_b:=center_b-nb*float(side)*maxf(0.0,float(count_b)*float(lb.width)*PPM-7.0)
		draw_line(edge_a,edge_b,PAINT_WHITE,3.0,true)
		for lane in range(1,maxi(count_a,count_b)):
			var offset_a:=minf(float(lane),float(count_a))*float(la.width)
			var offset_b:=minf(float(lane),float(count_b))*float(lb.width)
			var start:=center_a+na*float(side)*offset_a*PPM
			var finish:=center_b-nb*float(side)*offset_b*PPM
			var length:=start.distance_to(finish)
			for dash in dash_spans(0.0,length,60.0,100.0):
				draw_line(start.lerp(finish,float(dash.from)),start.lerp(finish,float(dash.to)),PAINT_WHITE,3.0,true)

func _sign(p: Vector2,outward: Vector2,yield_sign: bool) -> void:
	draw_line(p+Vector2(5,7),p+Vector2(16,21),Color(.08,.14,.15,.3),8,true)
	draw_circle(p+Vector2(0,5),3,Color("b3bbb1"))
	draw_set_transform(p,outward.angle()+PI/2)
	var shape := PackedVector2Array()
	if yield_sign:
		shape=PackedVector2Array([Vector2(-14,-10),Vector2(14,-10),Vector2(0,14)])
	else:
		for i in 8: shape.append(Vector2.from_angle(PI/8+i*TAU/8)*14)
	draw_colored_polygon(shape,Color("f2e8d4"))
	var inset := PackedVector2Array()
	for v in shape: inset.append(v*.86)
	draw_colored_polygon(inset,Color("ae493c"))
	if yield_sign:
		var middle := PackedVector2Array()
		for v in shape: middle.append(v*.56)
		draw_colored_polygon(middle,Color("eee5cf"))
	else:
		draw_string(ThemeDB.fallback_font,Vector2(-11,3),"STOP",HORIZONTAL_ALIGNMENT_LEFT,-1,8,Color("fff4dd"))
	draw_set_transform(Vector2.ZERO)

## Shared preview/runtime driveway mouth geometry. Clip to sidewalk strips
## rather than drawing a new junction polygon over the main road. Road lane
## paint is never part of the clipped area. A small overlap replaces the kerb.
static func path_bounds(path: PackedVector2Array) -> Rect2:
	var bounds:=Rect2()
	if path.is_empty():return bounds
	bounds=Rect2(path[0],Vector2.ZERO)
	for point_px in path:bounds=bounds.expand(point_px)
	return bounds


static func alley_access_polygons(line: PackedVector2Array, road_width: float, sidewalk_width: float, alleys: Array) -> Array[PackedVector2Array]:
	var output: Array[PackedVector2Array]=[]
	if line.size()<2 or sidewalk_width<=0.0 or alleys.is_empty():return output
	var bounds:=path_bounds(line).grow(road_width*.5+sidewalk_width+4.0)
	var candidates: Array=[]
	for alley in alleys:
		var path: PackedVector2Array=alley.line
		var half: float=float(alley.width)*.5
		if path.size()<2 or not bounds.intersects(path_bounds(path).grow(half)):continue
		# Parallel decorative alleys must not erase the entire sidewalk.
		# Require an angled approach whose actual strip reaches the road edge.
		var connects:=false
		for i in range(1,path.size()):
			var direction: Vector2=(path[i]-path[i-1]).normalized()
			for j in range(1,line.size()):
				var tangent: Vector2=(line[j]-line[j-1]).normalized()
				if absf(direction.cross(tangent))<.25:continue
				var pair:=Geometry2D.get_closest_points_between_segments(path[i-1],path[i],line[j-1],line[j])
				if pair.size()==2 and pair[0].distance_to(pair[1])<=road_width*.5+half:
					connects=true;break
			if connects:break
		if not connects:continue
		for strip in Geometry2D.offset_polyline(path,half,Geometry2D.JOIN_ROUND,Geometry2D.END_BUTT):
			candidates.append(strip)
	if candidates.is_empty():return output
	for side in [-1.0,1.0]:
		var walk:=Walkways.urban_sidewalk_center(line,road_width,float(side),sidewalk_width)
		# Include the curb shadow and painted edge (7 px inside the
		# carriageway), but never paint across its centre line.
		var inset:=minf(17.0,road_width*.25)
		for band in Geometry2D.offset_polyline(walk,sidewalk_width*.5+inset,Geometry2D.JOIN_ROUND,Geometry2D.END_BUTT):
			for strip in candidates:
				for patch in Geometry2D.intersect_polygons(band,strip):
					if patch.size()>=3 and not Geometry2D.triangulate_polygon(patch).is_empty():output.append(patch)
	return output


static func paint_alley_access(canvas: CanvasItem, line: PackedVector2Array, road_width: float, sidewalk_width: float, alleys: Array, color: Color=Color("58656c")) -> void:
	for patch in alley_access_polygons(line,road_width,sidewalk_width,alleys):
		canvas.draw_colored_polygon(patch,color)


func _draw_alley_access() -> void:
	var alleys: Array=[]
	for batch in road_batches:
		if str(batch.road.kind)=="alley" and not editor_hidden.has(int(batch.road.id)):
			alleys.append({"line":batch.path,"width":float(batch.road.width)*PPM})
	if alleys.is_empty():return
	for batch in road_batches:
		var road: Dictionary=batch.road
		if str(road.kind) not in ["local","arterial"] or editor_hidden.has(int(road.id)):continue
		if Elevation.artwork_layer(road)!=0 or Elevation.is_open_cut(road):continue
		# A marking gap is not an asphalt gap. Alley strips must also clear
		# sidewalks at the very junction that requested the marking gap.
		paint_alley_access(self,batch.path,float(road.width)*PPM,Walkways.width_px(road),alleys)
	for junction in junction_list:
		if not bool(junction.get("continuous_bend",false)):continue
		var hidden:=false
		for id in junction.roads:
			if editor_hidden.has(int(id)):hidden=true;break
		if hidden:continue
		var main: Dictionary=world.data.roads[int(junction.approaches[0].road)]
		if str(main.kind) not in ["local","arterial"]:continue
		var bend:=PackedVector2Array()
		for raw in junction.bend_path:bend.append(point(raw))
		paint_alley_access(self,bend,float(main.width)*PPM,Walkways.width_px(main),alleys)
