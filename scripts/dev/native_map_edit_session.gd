extends RefCounted
## Source-safe, undoable authoring draft. This never mutates a live streamed world
## Dictionary. Runtime streets, intersections and traffic remain authoritative
## until the checked-in production builder has completed an Apply operation.
const RoadJump=preload("res://scripts/world/road_jump.gd")
const HeightField=preload("res://scripts/world/authored_height_field.gd")
const Workspace=preload("res://scripts/dev/native_editor_workspace.gd")
const Elevation=preload("res://scripts/world/road_elevation.gd")
const GameplayControls=preload("res://scripts/world/authored_gameplay_controls.gd")
const Publication=preload("res://scripts/world/world_publication.gd")
const SOURCE := Publication.DEFAULT_SOURCE
const MAX_HISTORY := 100
const HISTORY_BUDGET_BYTES := 32*1024*1024
const RaceDefinition=preload("res://scripts/world/authored_race_definition.gd")
const EventRules=preload("res://scripts/world/authored_event_rules.gd")
const ObjectiveLayer=preload("res://scripts/world/objective_road_layer.gd")
const MarkerRules=preload("res://scripts/world/authored_marker_rules.gd")
const ContractRules=preload("res://scripts/world/driving_contract_rules.gd")
const RaceGrid=preload("res://scripts/world/race_start_grid.gd")
const RoadShapes=preload("res://scripts/dev/road_shape_geometry.gd")
const Sidewalks=preload("res://scripts/dev/sidewalk_topology.gd")
const AutoRails=preload("res://scripts/dev/road_auto_guardrails.gd")
const GradedRails=preload("res://scripts/world/guardrail_geometry.gd")
const DealershipConfig=preload("res://scripts/world/dealership_config.gd")
const MAX_ROADS := 180
const MAX_PROPS := 4000
# Default for newly placed library artwork, not existing or drawn geometry.
const DEFAULT_ASSET_SCALE := 2.0
const DEFAULT_VEHICLE_SCENERY_SCALE := 1.2
const DEFAULT_VEHICLE_SCENERY_WIDTH_SCALE := 1.2
const CUSTOM_MAX_ROADS := 360
const CUSTOM_MAX_PROPS := 8000
const ART: Dictionary = {
	"parking":{"type":"parking","assetId":"","size":Vector2(38,28)},
	"stunt_ramp":{"type":"stunt_ramp","assetId":"","size":Vector2(5,8)},
	"house":{"type":"house","assetId":"game-house","size":Vector2(12,17)},
	"coastal_house":{"type":"house","assetId":"game-coastal_house","size":Vector2(12,17)},
	"shop":{"type":"building","assetId":"game-shop","size":Vector2(22,29)},
	"garage":{"type":"garage","assetId":"game-garage","size":Vector2(20,21)},
	"tree":{"type":"oak","assetId":"game-tree","size":Vector2(7,7)},
	"pine":{"type":"pine","assetId":"game-pine","size":Vector2(7,7)},
	"palm":{"type":"palm","assetId":"game-palm","size":Vector2(6.5,6.5)},
	"rock":{"type":"rock","assetId":"game-rock","size":Vector2(3,2.5)}
}
var doc: Dictionary = {}
var initial: Dictionary = {}
var baseline_hash := ""
var draft_baseline_hash := ""
# The cache keys are hashes of the exact serialized bytes, not edit revisions
# or mutable dictionaries. Recovery, external doc changes and history still
# get the same normalized fingerprint; only redundant normalization is skipped.
const FINGERPRINT_CACHE_LIMIT:=16
var _fingerprint_cache:Dictionary={}
var history: Array[Dictionary] = []
var future: Array[Dictionary] = []
var last_error := ""
var dirty := false
## Monotonic editor revision: avoids rescanning 20k runtime props every frame.
var edit_revision := 0
var preview_only := false
# Editor-only guard; never persisted in map files.
var unlocked_road_layer:=99

func load_source(path: String = "") -> bool:
	if path.is_empty():path=str(Publication.current().source)
	var content := FileAccess.get_file_as_string(path)
	if content.is_empty():
		last_error = "No published authoring source found."
		return false
	var parsed: Variant = JSON.parse_string(content)
	if not parsed is Dictionary or not _valid_source(parsed):
		last_error = "Published map source format, IDs or coordinates are invalid."
		return false
	doc = parsed.duplicate(true)
	initial = doc.duplicate(true)
	baseline_hash = _fingerprint(doc)
	draft_baseline_hash=baseline_hash
	history.clear()
	future.clear()
	dirty = false
	last_error = ""
	edit_revision += 1
	return true

func _fingerprint(value: Dictionary) -> String:
	# A stable normalization of JSON within the same native serializer.
	# JSON.parse_string normalizes integer tokens to floats in Godot. Hash the
	# same normalized representation before/after recovery or HTTP round trips.
	return _fingerprint_json(JSON.stringify(value))

func _fingerprint_json(encoded:String)->String:
	var raw_key:=encoded.sha256_text()
	if _fingerprint_cache.has(raw_key):return str(_fingerprint_cache[raw_key])
	var normalized:=JSON.stringify(JSON.parse_string(encoded)).sha256_text()
	if _fingerprint_cache.size()>=FINGERPRINT_CACHE_LIMIT:
		_fingerprint_cache.erase(_fingerprint_cache.keys()[0])
	_fingerprint_cache[raw_key]=normalized
	return normalized

func matches_remote(remote: Dictionary) -> bool:
	return _valid_source(remote) and _fingerprint(remote) == baseline_hash

func _valid_source(value: Dictionary) -> bool:
	if value.get("format") != "gdt.racing-world" or int(value.get("version",-1)) != 2 or \
			not value.get("customMap",false):
		return false
	var world: Variant = value.get("world")
	if not world is Dictionary:
		return false
	if not GameplayControls.valid(value):return false
	if value.has("editorLayers") and (not value.get("customMap",false) or not Workspace.valid_layers(value.editorLayers)):return false
	if value.has("terrainHeight") and not HeightField.valid(value.terrainHeight):return false
	var rain: Variant = value.get("rain_intensity",0.0)
	if not (rain is int or rain is float) or not is_finite(float(rain)) or \
			float(rain)<0.0 or float(rain)>1.0:
		return false
	var width: float = float(world.get("width",0))
	var height: float = float(world.get("height",0))
	if value.get("customMap",false):
		if str(value.get("name","")).strip_edges().is_empty() or world.get("base","grass") not in ["grass","forest","beach","desert","ocean","city","rock","mountain","lake","farmland","dirt","gravel","asphalt"]:return false
		if not is_finite(width) or not is_finite(height) or width!=floorf(width) or height!=floorf(height):return false
	if (width < 600 or width > 24000 or height < 600 or height > 24000) if value.get("customMap",false) else (width < 6400 or width > 9600 or height < 4800 or height > 7200):
		return false
	for category in ["roads","regions","props","markers","assets"]:
		if not value.get(category) is Array:
			return false
	if value.roads.size() > road_limit(value) or value.props.size() > prop_limit(value) or value.regions.size()>220 or value.markers.size()>400:
		return false
	var used := {}
	if not value.get("races",[]) is Array or value.get("races",[]).size()>64 or not EventRules.valid_graph(value.get("races",[])):return false
	for race in value.get("races",[]):
		if not race is Dictionary or not RaceDefinition.valid(race,width,height) or used.has(str(race.id)):return false
		used[str(race.id)]=true
	for road in value.roads:
		if not road is Dictionary or not str(road.get("id","")).begins_with("road-") or \
				not road.get("points") is Array or road.points.size() < 2 or \
				road.points.size() > 100:
			return false
		if road.has("drawOrder") and not _valid_draw_order(road.drawOrder,"road"):return false
		if road.has("trafficEnabled") and not road.trafficEnabled is bool:return false
		if road.has("sidewalkWidth"):
			var walk: Variant=road.sidewalkWidth
			if typeof(walk) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(walk)) or float(walk)<0.0 or float(walk)>8.0:return false
		var identity := str(road.id)
		if used.has(identity):
			return false
		used[identity] = true
		for p in road.points:
			if not p is Dictionary or not _in_bounds(Vector2(
					float(p.get("x",-1)),float(p.get("y",-1))),value):
				return false
		for key in ["junctionStart","junctionEnd"]:
			if str(road.get(key,"auto")) not in ["auto","intersection","merge","square"]:return false
		if str(road.get("junctionStyle","rounded")) not in ["rounded","square"]:return false
		for i in range(1,road.points.size()):
			if Vector2(road.points[i].x,road.points[i].y).distance_to(Vector2(road.points[i-1].x,road.points[i-1].y))<1.0:return false
		if not Elevation.authoring_error(road).is_empty() or not AutoRails.valid(road):return false
		if str(road.get("roadClass",""))=="onramp" and (int(road.get("lanes",1)) not in [1,2] or str(road.get("surface","")) not in ["asphalt","concrete"]):return false
		if road.has("railTunnel") and not valid_rail_tunnel(road):return false
		if road.has("railTunnels") and not rail_sections_valid(road,Vector2(float(value.world.width),float(value.world.height))):return false
		if str(road.get("roadClass",""))=="railway":
			var profile: Dictionary=road.get("elevation",{})
			for layer in profile.get("point_layers",[profile.get("start_layer",0),profile.get("end_layer",0)]):
				if int(layer)!=0:return false
			if road.has("jump") or road.has("autoGuardrails") or "merge" in [road.get("junctionStart","auto"),road.get("junctionEnd","auto")]:return false
		if road.has("jump") and RoadJump.authoring_preview(road).is_empty():return false
		if float(road.get("width",10))<6 or float(road.get("width",10))>160:return false
	for category in ["regions","markers"]:
		for item in value[category]:
			if not item is Dictionary or not item.has("id") or used.has(str(item.id)):return false
			used[str(item.id)]=true
			if category=="regions":
				if item.has("drawOrder") and not _valid_draw_order(item.drawOrder,"terrain"):return false
				if not item.get("points") is Array or item.points.size()<3 or item.points.size()>180:return false
				for point in item.points:
					if not point is Dictionary or not point.has("x") or not point.has("y"):return false
					if not _terrain_point_allowed(Vector2(float(point.x),float(point.y)),value):return false
				if value.get("customMap",false):
					var polygon:=PackedVector2Array()
					for point in item.points:polygon.append(Vector2(point.x,point.y))
					if Geometry2D.triangulate_polygon(polygon).is_empty():return false
				if item.has("barrier") and not item.barrier is bool:return false
				if bool(item.get("barrier",false)) and (str(item.get("biome","")) not in ["mountain","rock"] or float(item.get("elevation",0))<5):return false
			elif not _in_bounds(Vector2(float(item.get("x",-1)),float(item.get("y",-1))),value):return false
	var dealers: Variant = value.get("dealerships", [])
	if not dealers is Array or dealers.size() > DealershipConfig.MAX_SHOPS:
		return false
	for dealer in dealers:
		if not dealer is Dictionary:
			return false
		var id := str(dealer.get("id", ""))
		if id.is_empty() or used.has("dealer:" + id) or id.length() > 80:
			return false
		used["dealer:" + id] = true
		if dealer.has("x") != dealer.has("y"):
			return false
		if dealer.has("x") and not _in_bounds(Vector2(float(dealer.x),float(dealer.y)),value):
			return false
		if dealer.has("lot_width_m") and (float(dealer.lot_width_m)<18.0 or float(dealer.lot_width_m)>70.0):
			return false
		if dealer.has("lot_depth_m") and (float(dealer.lot_depth_m)<14.0 or float(dealer.lot_depth_m)>60.0):
			return false
		if dealer.has("inventory_mode") and str(dealer.inventory_mode) not in ["automatic","manual"]:
			return false
		if dealer.has("inventory"):
			if not dealer.inventory is Array or dealer.inventory.size()>1000:
				return false
			var inventory_seen: Dictionary = {}
			for vehicle_id in dealer.inventory:
				if not vehicle_id is String or vehicle_id.is_empty() or vehicle_id.length()>100 or inventory_seen.has(vehicle_id):
					return false
				inventory_seen[vehicle_id]=true
		if id.begins_with("custom-dealer-"):
			if str(dealer.get("name","")).strip_edges().is_empty() or \
					str(dealer.get("texture","")).find("res://assets/Map Building Assets/Buildings/Dealerships/")!=0:
				return false
	if not MarkerRules.valid_links(value.markers,value.get("races",[]),value.get("dealerships",[])):return false
	for prop in value.props:
		if not prop is Dictionary or used.has(str(prop.get("id",""))):
			return false
		if prop.has("drawOrder") and not _valid_draw_order(prop.drawOrder,str(prop.get("type",""))):return false
		if prop.has("roadLayer") and (not ObjectiveLayer.valid_layer(prop.roadLayer) or str(prop.type) in ["guardrail","sidewalk","parking"]):return false
		if prop.has("roadFacing") and not prop.roadFacing is bool:return false
		if prop.has("buildingSnap") and not prop.buildingSnap is bool:return false
		if prop.has("collisionEnabled") and not prop.collisionEnabled is bool:return false
		if prop.has("guardrailLayers") and (str(prop.get("type",""))!="guardrail" or not GradedRails.valid_layers(prop.guardrailLayers)):return false
		if prop.has("guardrailArtLayer") and (str(prop.get("type",""))!="guardrail" or not GradedRails.valid_art_layer(prop.get("guardrailLayers"),prop.guardrailArtLayer)):return false
		if prop.has("stallDirection") and (str(prop.get("type",""))!="parking" or prop.stallDirection not in ["auto","horizontal","vertical"]):return false
		if prop.has("parkingOutline"):
			if str(prop.get("type",""))!="parking" or not prop.parkingOutline is Array or prop.parkingOutline.size()<3 or prop.parkingOutline.size()>180:return false
			var lot_polygon:=PackedVector2Array()
			for vertex in prop.parkingOutline:
				if not vertex is Array or vertex.size()!=2:return false
				var at:=Vector2(float(vertex[0]),float(vertex[1]))
				if not at.is_finite() or absf(at.x)>.501 or absf(at.y)>.501:return false
				lot_polygon.append(at)
			if Geometry2D.triangulate_polygon(lot_polygon).is_empty():return false
			var dimensions: Variant=prop.get("assetSize",[])
			if not dimensions is Array or dimensions.size()!=2:return false
			for axis in range(2):
				var extent:=float(dimensions[axis])*float(prop.get("scale",1))*float(prop.get("scaleX" if axis==0 else "scaleY",1))
				if not is_finite(extent) or extent<6.0 or extent>300.0:return false
		if prop.has("roadFront"):
			# JSON parses numeric fields as floats; accept only exact cardinal angles.
			var front: Variant=prop.roadFront
			if not (front is int or front is float) or not is_finite(float(front)) or float(front)!=floorf(float(front)) or int(front) not in [0,90,180,270]:return false
		used[str(prop.id)] = true
		if not prop.has("x") or not prop.has("y") or not _scenery_point_allowed(Vector2(float(prop.x),float(prop.y)),value):
			return false
		var path_kind:=str(prop.get("type",""))
		if path_kind in ["sidewalk","guardrail"]:
			var path: Array[Vector2]=Sidewalks.world_points(prop)
			var path_width:=float(prop.get("guardrailWidth",0)) if path_kind=="guardrail" else float(prop.get("sidewalkWidth",0))
			if path_kind=="sidewalk":
				if not Sidewalks.valid_points(path,path_width,
						Rect2(Vector2.ZERO,Vector2(width,height)).grow(SCENERY_OVERHANG_M)):return false
			else:
				if path.size()<2 or path.size()>100 or path_width<.35 or path_width>2.5:return false
				for i in path.size():
					if not _scenery_point_allowed(path[i],value) or (i>0 and path[i].distance_to(path[i-1])<.5):
						return false
	return true


## Curated shops are virtual until edited. Keeping default locations out of
## the source means a stock change cannot accidentally move a legacy shop.
func dealership_list() -> Array[Dictionary]:
	if doc.get("customMap",false):
		var shops: Array[Dictionary]=[]
		for dealer in doc.get("dealerships",[]):shops.append(dealer.duplicate(true))
		return shops
	return DealershipConfig.combined(doc)

func dealership_at_id(identity: String) -> Dictionary:
	for dealer in dealership_list():
		if str(dealer.get("id", "")) == identity:
			return dealer
	return {}

func update_dealership(identity: String, fields: Dictionary) -> bool:
	if dealership_at_id(identity).is_empty():
		last_error = "Unknown dealership."
		return false
	var next: Dictionary = doc.duplicate(true)
	if not next.has("dealerships"):
		next["dealerships"] = []
	var target: Dictionary = {}
	for dealer in next.dealerships:
		if str(dealer.id)==identity:
			target=dealer
			break
	if target.is_empty():
		target={"id":identity}
		next.dealerships.append(target)
	for field in fields:
		if field not in ["name","tier","region","texture","x","y","lot_width_m","lot_depth_m","inventory_mode","inventory"]:
			last_error = "Unsupported dealership property."
			return false
		target[field]=fields[field]
	return _commit(next)

func add_dealership(position_m: Vector2) -> String:
	if not _in_bounds(position_m):
		last_error = "Dealership placement is outside the map."
		return ""
	var next: Dictionary = doc.duplicate(true)
	if not next.has("dealerships"):
		next["dealerships"]=[]
	if dealership_list().size()>=DealershipConfig.MAX_SHOPS:
		last_error = "The map has reached its dealership limit."
		return ""
	var number:=1
	while not dealership_at_id("custom-dealer-%d"%number).is_empty():
		number+=1
	var id: String="custom-dealer-%d"%number
	var template: Dictionary=DealershipConfig.defaults()[3]
	next.dealerships.append({"id":id,"name":"New dealership %d"%number,
		"tier":"CUSTOM SHOWROOM","region":"Custom location",
		"texture":str(template.texture),"x":position_m.x,"y":position_m.y,
		"lot_width_m":32.0,"lot_depth_m":20.0,
		"inventory_mode":"manual","inventory":[]})
	return id if _commit(next) else ""

func delete_dealership(identity: String) -> bool:
	var next: Dictionary=doc.duplicate(true)
	for index in next.get("dealerships",[]).size():
		if str(next.dealerships[index].id)!=identity:
			continue
		next.dealerships.remove_at(index)
		return _commit(next)
	last_error="No saved overrides to remove."
	return false

func road_limit(source: Dictionary = {}) -> int:
	var target: Dictionary=doc if source.is_empty() else source
	return CUSTOM_MAX_ROADS if target.get("customMap",false) else MAX_ROADS

func prop_limit(source: Dictionary = {}) -> int:
	var target: Dictionary=doc if source.is_empty() else source
	return CUSTOM_MAX_PROPS if target.get("customMap",false) else MAX_PROPS

## Terrain alone may overhang the playable map. A generous finite margin
## limits accidental extreme coordinates and keeps editor geometry stable.
const TERRAIN_OVERHANG_M:=24000.0
const SCENERY_OVERHANG_M:=350.0

func _scenery_point_allowed(p: Vector2,source: Dictionary={}) -> bool:
	var record: Dictionary=source if not source.is_empty() else doc
	return not record.is_empty() and p.is_finite() and p.x>=-SCENERY_OVERHANG_M and p.y>=-SCENERY_OVERHANG_M and p.x<=float(record.world.width)+SCENERY_OVERHANG_M and p.y<=float(record.world.height)+SCENERY_OVERHANG_M

func _terrain_point_allowed(p: Vector2, source: Dictionary = {}) -> bool:
	var record: Dictionary=source if not source.is_empty() else doc
	if record.is_empty() or not p.is_finite():return false
	return p.x>=-TERRAIN_OVERHANG_M and p.y>=-TERRAIN_OVERHANG_M and p.x<=float(record.world.width)+TERRAIN_OVERHANG_M and p.y<=float(record.world.height)+TERRAIN_OVERHANG_M

## Boundary tunnels have an entrance inside the map and end underground
## at its edge. The compiler still receives only in-bounds road points.
static func edge_tunnel_profile(road: Dictionary, extent: Vector2, repair: bool=false) -> Dictionary:
	var points: Array=road.get("points",[])
	if points.size()<2 or road.get("roadClass","") in ["railway","onramp"] or str(road.get("surface","")) not in ["asphalt","concrete"] or road.has("jump") or road.has("autoGuardrails"):return {}
	var first:=Vector2(float(points[0].x),float(points[0].y))
	var last:=Vector2(float(points[-1].x),float(points[-1].y))
	if not first.is_finite() or not last.is_finite():return {}
	var first_inside:=first==first.clamp(Vector2.ZERO,extent)
	var last_inside:=last==last.clamp(Vector2.ZERO,extent)
	var first_edge:=first_inside and (first.x<=.01 or first.y<=.01 or extent.x-first.x<=.01 or extent.y-first.y<=.01)
	var last_edge:=last_inside and (last.x<=.01 or last.y<=.01 or extent.x-last.x<=.01 or extent.y-last.y<=.01)
	var reverse:=((not first_inside and last_inside) if repair else (first_edge and last_inside and not last_edge))
	if repair:
		if first_inside==last_inside:return {}
	else:
		if not (first_inside and last_inside) or first_edge==last_edge:return {}
		# Ordinary curved roads should not silently lose their control points.
		if points.size()!=2:return {}
	var entrance:=last if reverse else first
	var exterior:=first if reverse else last
	var delta:=exterior-entrance
	if delta.length_squared()<1.0:return {}
	var t:=1.0
	for axis in 2:
		if delta[axis]>0.0:t=minf(t,(extent[axis]-entrance[axis])/delta[axis])
		elif delta[axis]<0.0:t=minf(t,-entrance[axis]/delta[axis])
	var edge: Vector2=(entrance+delta*clampf(t,0.0,1.0)).clamp(Vector2.ZERO,extent)
	# Reserve 0.1 m against float/JSON roundoff at the 50 m grade limit.
	# Recovery may move the entrance inward; ordinary authoring never does.
	if entrance.distance_to(edge)<50.1:
		if not repair:return {"error":"An edge tunnel needs at least 50.1 m of approach inside the map."}
		entrance=edge-delta.normalized()*50.1
		if entrance!=entrance.clamp(Vector2.ZERO,extent):return {}
	var result:=road.duplicate(true)
	var a:=edge if reverse else entrance
	var b:=entrance if reverse else edge
	result.points=[{"x":a.x,"y":a.y},{"x":b.x,"y":b.y}]
	result.elevation={"start_layer":-1 if reverse else 0,"end_layer":0 if reverse else -1}
	if not Elevation.authoring_error(result).is_empty():return {}
	return {"road":result}


func _in_bounds(p: Vector2, source: Dictionary = {}) -> bool:
	var record: Dictionary = source if not source.is_empty() else doc
	if record.is_empty():
		return false
	return is_finite(p.x) and is_finite(p.y) and \
		p.x >= 0 and p.y >= 0 and \
		p.x <= float(record.world.width) and p.y <= float(record.world.height)

static func road_touches_layer(road: Dictionary,layer: int) -> bool:
	if layer==99:return true
	if road.has("railTunnel") or road.has("railTunnels"):return layer in [0,-1]
	var profile: Dictionary=road.get("elevation",{})
	return layer in profile.get("point_layers",[int(profile.get("start_layer",0)),int(profile.get("end_layer",0))])

func _locked_roads_unchanged(next: Dictionary) -> bool:
	if not Workspace.locks_unchanged(doc,next):
		last_error="Edit would modify an object in a locked named layer.";return false
	if unlocked_road_layer==99:return true
	var after: Dictionary={}
	for road in next.get("roads",[]):after[str(road.id)]=road
	for road in doc.get("roads",[]):
		if not road_touches_layer(road,unlocked_road_layer) and after.get(str(road.id),{})!=road:
			last_error="Edit would change a locked road. Select all levels or unlock other roads first."
			return false
	return true

func _commit(next: Dictionary) -> bool:
	if not _locked_roads_unchanged(next):return false
	if not _valid_source(next):
		last_error = "Edit was rejected: invalid world bounds or source geometry."
		return false
	if next.has("editorLayers"):
		var live:=Workspace.records(next)
		for layer in next.editorLayers:
			layer.ids=layer.ids.filter(func(id: String)->bool:return live.has(id))
	# A temporary drag session still validates identical geometry but never
	# allocates undo snapshots or serializes the document for history hashes.
	if preview_only:
		doc=next;return true
	# Encode the two immutable snapshots once per real transaction. Reuse
	# identical normalized before/after checks and history budget bytes.
	var encoded_before:=JSON.stringify(doc)
	var encoded_after:=JSON.stringify(next)
	var next_fingerprint:=_fingerprint_json(encoded_after)
	if _fingerprint_json(encoded_before)==next_fingerprint:return true
	history.append(doc.duplicate(true))
	# Snapshots are deep copies. Estimate their cost from source size and
	# bound the retained history on dense maps rather than growing without limit.
	var estimated_bytes := maxi(1024,encoded_before.to_utf8_buffer().size()*4)
	var limit := clampi(HISTORY_BUDGET_BYTES/estimated_bytes,2,MAX_HISTORY)
	while history.size()>limit:history.pop_front()
	doc = next
	edit_revision += 1
	future.clear()
	dirty = next_fingerprint != draft_baseline_hash
	last_error = ""
	return true

func undo() -> bool:
	if history.is_empty() or not _locked_roads_unchanged(history[-1]):
		return false
	future.append(doc.duplicate(true))
	doc = history.pop_back()
	edit_revision += 1
	dirty = _fingerprint(doc) != draft_baseline_hash
	return true

func redo() -> bool:
	if future.is_empty() or not _locked_roads_unchanged(future[-1]):
		return false
	history.append(doc.duplicate(true))
	doc = future.pop_back()
	edit_revision += 1
	dirty = _fingerprint(doc) != draft_baseline_hash
	return true

func discard_changes() -> void:
	doc = initial.duplicate(true)
	edit_revision += 1
	history.clear()
	future.clear()
	dirty = false

func accepted_remote(remote: Dictionary) -> bool:
	if not _valid_source(remote):
		return false
	doc = remote.duplicate(true)
	edit_revision += 1
	initial = doc.duplicate(true)
	baseline_hash = _fingerprint(doc)
	draft_baseline_hash=baseline_hash
	dirty = false
	history.clear()
	future.clear()
	return true

func road_at_id(road_id: String) -> Dictionary:
	for item in doc.get("roads",[]):
		if str(item.get("id","")) == road_id:
			return item
	return {}

func reconcile_runtime(_data: Dictionary) -> bool:
	# Published source is the exact immutable authoring authority. Never
	# invent or re-number source entities from runtime indices.
	return bool(doc.get("customMap",false)) and _valid_source(doc)


func prop_at_id(prop_id: String) -> Dictionary:
	for item in doc.get("props",[]):
		if str(item.get("id","")) == prop_id:
			return item
	return {}

func race_at_id(identity: String) -> Dictionary:
	for race in doc.get("races",[]):
		if str(race.id)==identity:return race
	return {}

static func shift_race_grid(race: Dictionary,delta: Vector2) -> void:
	if race.has("player_start") and race.player_start is Dictionary:
		race.player_start.x=float(race.player_start.x)+delta.x
		race.player_start.y=float(race.player_start.y)+delta.y
	for slot in race.get("enemy_starts",[]):
		slot.x=float(slot.x)+delta.x
		slot.y=float(slot.y)+delta.y

# Gate markers are projections of the playable route, never a second
# independently editable marker list. Their owner and ordinal are automatic.
static func race_gate_marker(race: Dictionary,index: int) -> Dictionary:
	var points: Array=race.get("points",[])
	if index<0 or index>=points.size():return {}
	var point: Dictionary=points[index]
	var circuit: bool=str(race.get("mode",""))=="circuit"
	var kind: String="race_start" if index==0 else ("finish" if not circuit and index==points.size()-1 else "checkpoint")
	var caption: String=("START / FINISH" if circuit else "START") if index==0 else ("FINISH" if kind=="finish" else "CHECKPOINT %d"%index)
	return {"type":kind,"name":caption,"x":point.x,"y":point.y,
		"properties":{"race_id":str(race.id),"gate_index":index,"road_layer":int(point.get("road_layer",0))}}

func save_race(points_m: Array[Vector2],settings: Dictionary,identity: String="") -> String:
	# Preserve unrelated editor configuration (enemy pool and rewards) when
	# someone adjusts the route, name, laps or grid in the compact sidebar.
	var prior: Dictionary=race_at_id(identity) if not identity.is_empty() else {}
	var race: Dictionary=prior.duplicate(true)
	if settings.get("_update_loot",false):
		for key in ["series_name","series_step","series_length","rotation_enabled","competition","cut_seconds","drift_from","drift_to","drift_goal",
				"loot_focus","class_rule","recommended_grade","loot_quality","loot_min","loot_max"]:
			race.erase(key)
	race.merge(settings,true)
	race.erase("_update_loot")
	if settings.get("_shared_race_rewards",false):
		for key in ["multiplayer_reward_custom","multiplayer_reward_cash","multiplayer_reward_player_xp","multiplayer_reward_car_xp","multiplayer_reward_part_chance"]:
			race.erase(key)
	race.erase("_shared_race_rewards")
	var generated_layer: int=int(settings.get("objective_layer",0))
	race.erase("objective_layer")
	var generated_layers: Array=settings.get("objective_layers",[])
	race.erase("objective_layers")
	if not generated_layers.is_empty() and generated_layers.size()!=points_m.size():return ""
	race.id=next_id("races","race") if identity.is_empty() else identity
	race.points=[]
	for p in points_m:
		var point := {"x":p.x,"y":p.y}
		# Settings edits and unchanged gates preserve authored levels;
		# a fully redrawn route defaults newly placed gates to ground.
		var prior_points:Array=prior.get("points",[])
		var previous:Dictionary={}
		# Settings-only edits preserve each occurrence even if a crossover
		# uses coincident XY anchors on different road layers.
		if race.points.size()<prior_points.size():
			var indexed:Dictionary=prior_points[race.points.size()]
			if Vector2(indexed.x,indexed.y).distance_to(p)<.01:previous=indexed
		if previous.is_empty():
			for candidate:Dictionary in prior_points:
				if Vector2(candidate.x,candidate.y).distance_to(p)<.01:
					previous=candidate;break
		if not previous.is_empty():
			if int(previous.get("road_layer",0))!=0:point["road_layer"]=int(previous.road_layer)
			if previous.has("shape"):point["shape"]=previous.shape.duplicate(true)
		if settings.has("objective_layer"):
			if generated_layer==0:point.erase("road_layer")
			else:point["road_layer"]=generated_layer
		if not generated_layers.is_empty():
			var layer:=int(generated_layers[race.points.size()])
			if absi(layer)>2:return ""
			if layer==0:point.erase("road_layer")
			else:point["road_layer"]=layer
		race.points.append(point)
	var default_count: int=prior.get("enemy_starts",[]).size()
	var requested: Variant=race.get("opponent_count",default_count)
	if typeof(requested) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(requested)) or float(requested)!=floorf(float(requested)) or float(requested)<0 or float(requested)>RaceGrid.MAX_RIVALS:
		last_error="Choose 0–%d AI opponents."%RaceGrid.MAX_RIVALS;return ""
	var count:=int(requested)
	var formation: String=str(race.get("formation",prior.get("formation","single_file")))
	race.erase("opponent_count")
	if settings.has("opponent_count") or prior.has("player_start"):
		if race.points.size()<2 or formation not in RaceGrid.FORMATIONS:
			last_error="Select a valid race route and grid formation.";return ""
		race.merge(RaceGrid.layout(race.points,count,formation,prior),true)
		if not RaceGrid.valid_grid(race,float(doc.world.width),float(doc.world.height)):
			last_error="Grid for %d AI does not fit: choose another formation or move starting slots to leave room inside the map."%count;return ""
	if not RaceDefinition.valid(race,float(doc.world.width),float(doc.world.height)):
		last_error="Check race checkpoints, grid spacing and settings.";return ""
	var next:=doc.duplicate(true)
	if not next.has("races"):next["races"]=[]
	var replaced:=false
	for i in next.races.size():
		if str(next.races[i].id)==str(race.id):next.races[i]=race;replaced=true;break
	if not replaced:next.races.append(race)
	return str(race.id) if _commit(next) else ""

## Update the designated player's or rival's race-specific starting slot.
## Index -1 is the player; indices 0..9 are AI starting places.
func set_race_signup(identity:String,position_m:Vector2,layer:int,radius:float=8.0)->bool:
	var next:=doc.duplicate(true)
	for race in next.get("races",[]):
		if str(race.id)!=identity:continue
		var signup:Dictionary=race.get("signup",{}).duplicate(true)
		signup.merge({"x":position_m.x,"y":position_m.y,"radius":radius},true)
		if layer==0:signup.erase("road_layer")
		else:signup.road_layer=layer
		race.signup=signup
		if not RaceDefinition.valid_signup(race,float(doc.world.width),float(doc.world.height)):
			last_error="Signup area must fit inside the map and have a radius from 3 to 30 m.";return false
		return _commit(next)
	return false
func clear_race_signup(identity:String)->bool:
	var next:=doc.duplicate(true)
	for race in next.get("races",[]):
		if str(race.id)!=identity:continue
		race.erase("signup")
		return _commit(next)
	return false
func set_race_signup_shape(identity:String,vertices:Array)->bool:
	var next:=doc.duplicate(true)
	for race in next.get("races",[]):
		if str(race.id)!=identity or not race.has("signup"):continue
		if vertices.is_empty():race.signup.erase("shape")
		else:race.signup.shape=vertices.duplicate(true)
		if not RaceDefinition.valid_signup(race,float(doc.world.width),float(doc.world.height)):
			last_error="Draw a valid signup shape around its center.";return false
		return _commit(next)
	return false
func set_race_grid_slot(identity: String,index: int,position_m: Vector2,rotation_degrees: float=NAN) -> bool:
	var next: Dictionary=doc.duplicate(true)
	for race in next.get("races",[]):
		if str(race.id)!=identity:continue
		var previous: Dictionary=race.get("player_start",{})
		if previous.is_empty():
			previous=RaceGrid.default_player(race.points)
			race["player_start"]=previous
			if not race.has("enemy_starts"):race["enemy_starts"]=[]
		var target: Dictionary={}
		if index==-1:target=race.player_start
		elif index>=0 and index<race.get("enemy_starts",[]).size():target=race.enemy_starts[index]
		else:
			last_error="Choose a valid player or AI grid slot."
			return false
		target.x=position_m.x;target.y=position_m.y
		if is_finite(rotation_degrees):target.rotation=rotation_degrees
		if not RaceDefinition.valid(race,float(next.world.width),float(next.world.height)):
			last_error="Grid positions must fit the map and leave room between vehicles."
			return false
		return _commit(next)
	last_error="Race is no longer available."
	return false

func reset_race_grid(identity: String,formation: String) -> bool:
	var next: Dictionary=doc.duplicate(true)
	for race in next.get("races",[]):
		if str(race.id)!=identity:continue
		var count: int=race.get("enemy_starts",[]).size()
		var replacement: Dictionary=RaceGrid.layout(race.points,count,formation)
		race.merge(replacement,true)
		if not RaceDefinition.valid(race,float(next.world.width),float(next.world.height)):
			last_error="Grid would fall outside the map or overlap; choose another layout."
			return false
		return _commit(next)
	last_error="Select a race first."
	return false

func set_race_gate_shape(identity:String,index:int,vertices:Array)->bool:
	var next:=doc.duplicate(true)
	for race in next.get("races",[]):
		if str(race.id)!=identity:continue
		if index<0 or index>=race.points.size():return false
		if vertices.is_empty():race.points[index].erase("shape")
		else:race.points[index]["shape"]=vertices.duplicate(true)
		if not RaceDefinition.valid(race,float(next.world.width),float(next.world.height)):
			last_error="Shape must be a simple polygon, surround the gate center and fit within 60 m and the world."
			return false
		return _commit(next)
	return false

func set_race_objective_layer(identity: String,index: int,layer: int) -> bool:
	if absi(layer)>2:return false
	var next:=doc.duplicate(true)
	for race in next.get("races",[]):
		if str(race.id)!=identity:continue
		if index<0 or index>=race.points.size():return false
		if layer==0:race.points[index].erase("road_layer")
		else:race.points[index]["road_layer"]=layer
		return _commit(next)
	return false

func move_race_point(identity: String,index: int,destination: Vector2) -> bool:
	var next:=doc.duplicate(true)
	for race in next.get("races",[]):
		if str(race.id)!=identity:continue
		if index<0 or index>=race.points.size():return false
		if index==0:shift_race_grid(race,destination-Vector2(race.points[index].x,race.points[index].y))
		race.points[index].x=destination.x;race.points[index].y=destination.y;return _commit(next)
	return false

func change_race_points(identity: String,index: int,remove: bool) -> bool:
	var next:=doc.duplicate(true)
	for race in next.get("races",[]):
		if str(race.id)!=identity:continue
		index=clampi(index,0,race.points.size()-1)
		if remove:
			if index==0 or (race.mode=="sprint" and index==race.points.size()-1):
				last_error="Start and finish are fixed gates. Select an intermediate checkpoint to remove."
				return false
			if race.points.size()<=(3 if race.mode=="circuit" else 2):last_error="Keep the race's start, finish and required checkpoints.";return false
			race.points.remove_at(index)
		else:
			var a: Dictionary=race.points[mini(index,race.points.size()-2)];var b: Dictionary=race.points[mini(index+1,race.points.size()-1)]
			race.points.insert(mini(index+1,race.points.size()-1),{"x":(a.x+b.x)*.5,"y":(a.y+b.y)*.5})
		return _commit(next)
	return false

## Insert a gate at the exact map location. Preserve sprint finish as the last
## point; circuits can insert after the last checkpoint before looping home.
## Returns the new point index, or -1 on validation failure.
func insert_race_checkpoint(identity: String,point_m: Vector2,after_index: int=-1) -> int:
	if not point_m.is_finite():
		last_error="Choose a finite checkpoint location on the road."
		return -1
	var next: Dictionary=doc.duplicate(true)
	for race in next.get("races",[]):
		if str(race.id)!=identity:continue
		if race.points.size()>=100:
			last_error="A race can have at most 100 route points."
			return -1
		var last_slot: int=race.points.size()-1 if race.mode=="sprint" else race.points.size()
		var insert_at: int=clampi(after_index+1,1,last_slot) if after_index>=0 else last_slot
		race.points.insert(insert_at,{"x":point_m.x,"y":point_m.y})
		if not _commit(next):
			last_error="Checkpoint must be on the map and at least 5 m from adjacent gates."
			return -1
		return insert_at
	last_error="Select a saved race first."
	return -1

## Reorder gates without changing a sprint's start or finish. Circuits keep
## index zero as their start/finish line.
func reorder_race_checkpoint(identity: String,index: int,direction: int) -> bool:
	var next: Dictionary=doc.duplicate(true)
	for race in next.get("races",[]):
		if str(race.id)!=identity:continue
		var last_movable: int=race.points.size()-2 if race.mode=="sprint" else race.points.size()-1
		var target: int=index+direction
		if index<1 or index>last_movable or target<1 or target>last_movable or absi(direction)!=1:
			last_error="Only intermediate checkpoints can change order."
			return false
		var point: Dictionary=race.points[index]
		race.points[index]=race.points[target]
		race.points[target]=point
		return _commit(next)
	last_error="Select a saved race first."
	return false

func _same_network(first: Dictionary, second: Dictionary) -> bool:
	# Asphalt, track, gravel and dirt can meet at an explicitly authored
	# road connection; rail tracks remain a separate transport network.
	return (first.get("roadClass","")=="railway")== (second.get("roadClass","")=="railway")

## Track gates are authored in world metres, but road edits carry them using
## the old road station and signed lateral offset. Resolve ownership against
## all old roads, not only the moved ones, so a nearby untouched road wins.
static func _gate_road_path(road: Dictionary) -> Dictionary:
	var path:=road_path(road)
	var stations:=PackedFloat64Array([0.0])
	if path.size()<2:return {}
	var bounds:=Rect2(path[0],Vector2.ZERO)
	for i in range(1,path.size()):
		stations.append(stations[-1]+path[i-1].distance_to(path[i]))
		bounds=bounds.expand(path[i])
	if stations[-1]<.001:return {}
	return {"path":path,"stations":stations,"length":stations[-1],"bounds":bounds.grow(float(road.get("width",10))*.5+.75),"road":road}

static func _gate_attachment(at: Vector2,layer: int,paths: Array[Dictionary]) -> Dictionary:
	var best:=INF
	var result: Dictionary={}
	for entry in paths:
		var bounds: Rect2=entry.bounds
		if not bounds.has_point(at):continue
		var path: PackedVector2Array=entry.path
		var stations: PackedFloat64Array=entry.stations
		var road: Dictionary=entry.road
		var half:=float(road.get("width",10))*.5+.75
		for i in range(1,path.size()):
			var length:=stations[i]-stations[i-1]
			if length<.0001:continue
			var tangent: Vector2=(path[i]-path[i-1])/length
			var along:=clampf((at-path[i-1]).dot(tangent),0.0,length)
			var nearest:=path[i-1]+tangent*along
			var distance:=at.distance_to(nearest)
			if distance>half or distance>=best:continue
			var fraction: float=(stations[i-1]+along)/float(entry.length)
			if Elevation.layer_for_height(Elevation.height_at(road,fraction))!=layer:continue
			best=distance
			result={"id":str(road.id),"fraction":fraction,"point":nearest,"tangent":tangent,"offset":at-nearest}
	return result

static func _gate_sample(entry: Dictionary,fraction: float) -> Dictionary:
	var path: PackedVector2Array=entry.path
	var stations: PackedFloat64Array=entry.stations
	var target:=clampf(fraction,0.0,1.0)*float(entry.length)
	var i:=1
	while i<stations.size()-1 and stations[i]<target:i+=1
	var length: float=stations[i]-stations[i-1]
	var tangent: Vector2=(path[i]-path[i-1]).normalized()
	return {"point":path[i-1].lerp(path[i],clampf((target-stations[i-1])/maxf(length,.0001),0.0,1.0)),"tangent":tangent}

## Detect a whole-road similarity transform from matching control points.
## This gives exact translation/rotation even at junctions and circle seams.
static func _gate_rigid_transform(old: Dictionary,new: Dictionary) -> Dictionary:
	var a: Array=old.points
	var b: Array=new.points
	if a.size()!=b.size() or a.size()<2:return {}
	var origin:=RoadShapes.point(a[0])
	var destination:=RoadShapes.point(b[0])
	var far:=1
	for i in range(2,a.size()):
		if origin.distance_squared_to(RoadShapes.point(a[i]))>origin.distance_squared_to(RoadShapes.point(a[far])):far=i
	var from:=RoadShapes.point(a[far])-origin
	var to:=RoadShapes.point(b[far])-destination
	if from.length()<.001 or to.length()<.001:return {}
	var angle:=from.angle_to(to)
	var factor:=to.length()/from.length()
	for i in a.size():
		if (destination+(RoadShapes.point(a[i])-origin).rotated(angle)*factor).distance_to(RoadShapes.point(b[i]))>.005:return {}
	return {"origin":origin,"destination":destination,"angle":angle,"factor":factor}

static func _gate_remap(at: Vector2,layer: int,paths: Array[Dictionary],changed: Dictionary) -> Dictionary:
	var attachment:=_gate_attachment(at,layer,paths)
	if attachment.is_empty() or not changed.has(attachment.id):return {}
	var entry: Dictionary=changed[attachment.id]
	var rigid: Dictionary=entry.rigid
	if not rigid.is_empty():
		var angle:=float(rigid.angle)
		var mapped: Vector2=Vector2(rigid.destination)+(at-Vector2(rigid.origin)).rotated(angle)*float(rigid.factor)
		return {"point":mapped,"angle":angle,"factor":float(rigid.factor)}
	var sample:=_gate_sample(entry,attachment.fraction)
	var turn:=Vector2(attachment.tangent).angle_to(Vector2(sample.tangent))
	return {"point":Vector2(sample.point)+Vector2(attachment.offset).rotated(turn),"angle":turn}

static func _relocate_gate_record(record: Dictionary,at: Vector2) -> void:
	record.x=at.x
	record.y=at.y

func _follow_road_geometry(next: Dictionary) -> void:
	if doc.get("races",[]).is_empty() and doc.get("markers",[]).is_empty():return
	var new_roads: Dictionary={}
	for road in next.get("roads",[]):new_roads[str(road.id)]=road
	var changed: Dictionary={}
	for old in doc.get("roads",[]):
		var new: Dictionary=new_roads.get(str(old.id),{})
		if new.is_empty() or old.get("points",[])==new.get("points",[]) or str(old.get("roadClass",""))=="railway":continue
		var entry:=_gate_road_path(new)
		if entry.is_empty():continue
		entry["rigid"]=_gate_rigid_transform(old,new)
		changed[str(old.id)]=entry
	if changed.is_empty():return
	var paths: Array[Dictionary]=[]
	for road in doc.get("roads",[]):
		if str(road.get("roadClass",""))=="railway":continue
		var entry:=_gate_road_path(road)
		if not entry.is_empty():paths.append(entry)
	for race in next.get("races",[]):
		var previous:=race_at_id(str(race.id))
		if previous.is_empty() or previous.points.size()!=race.points.size():continue
		for i in race.points.size():
			var point: Dictionary=race.points[i]
			var old: Dictionary=previous.points[i]
			if point!=old:continue
			var at:=Vector2(old.x,old.y)
			var mapped:=_gate_remap(at,int(old.get("road_layer",0)),paths,changed)
			if mapped.is_empty():continue
			_relocate_gate_record(point,mapped.point)
			if point.has("shape"):
				for j in point.shape.size():
					var v:Vector2=Vector2(point.shape[j][0],point.shape[j][1]).rotated(float(mapped.angle))*float(mapped.get("factor",1.0))
					point.shape[j]=[v.x,v.y]
			if i!=0:continue
			# Starting slots follow the start as a formation, preserving car
			# spacing even when the track is scaled or a curve is reshaped.
			var slots: Array=race.get("enemy_starts",[]).duplicate()
			if race.get("player_start",{}) is Dictionary and not race.get("player_start",{}).is_empty():slots.append(race.player_start)
			for slot in slots:
				var position:=Vector2(float(slot.x),float(slot.y))
				_relocate_gate_record(slot,Vector2(mapped.point)+(position-at).rotated(float(mapped.angle)))
				slot.rotation=wrapf(float(slot.get("rotation",0.0))+rad_to_deg(float(mapped.angle)),-180.0,180.0)
	# Legacy race-gate markers and road-based spawn markers follow too.
	# Leave business/contract destinations alone; they are scenery-linked.
	for marker in next.get("markers",[]):
		if str(marker.get("type","")) not in ["race_start","checkpoint","finish","traffic_spawn","player_spawn"]:continue
		var old:=marker_at_id(str(marker.id))
		if old.is_empty() or marker!=old:continue
		var mapped:=_gate_remap(Vector2(old.x,old.y),int(old.get("properties",{}).get("road_layer",0)),paths,changed)
		if mapped.is_empty():continue
		_relocate_gate_record(marker,mapped.point)
		if marker.has("rotation"):marker.rotation=wrapf(float(marker.rotation)+rad_to_deg(float(mapped.angle)),-180.0,180.0)

func move_road_point(road_id: String, point_index: int, destination_m: Vector2,
		grid_m: float = 1.0) -> bool:
	var target: Dictionary = road_at_id(road_id)
	if target.is_empty() or point_index < 0 or point_index >= target.points.size():
		last_error = "Select an editable source road control point."
		return false
	if grid_m > 0:
		destination_m = destination_m.snapped(Vector2(grid_m,grid_m))
	if not _in_bounds(destination_m):
		last_error = "Road anchors must remain inside the world."
		return false
	var from := Vector2(float(target.points[point_index].x),
		float(target.points[point_index].y))
	var draft: Dictionary = doc.duplicate(true)
	var touching_endpoint: bool = (point_index == 0 or point_index == target.points.size()-1) and not bool(target.get("independentEnds",false))
	for road in draft.roads:
		var is_target: bool = str(road.id) == road_id
		if not is_target and (not touching_endpoint or bool(road.get("independentEnds",false))):
			continue
		for i in road.points.size():
			if not is_target and i != 0 and i != road.points.size()-1:
				continue
			if not is_target and (not _same_network(target,road) or
					Elevation.endpoint_layer(target,point_index==0)!=Elevation.endpoint_layer(road,i==0)):
				continue
			var location := Vector2(float(road.points[i].x),float(road.points[i].y))
			if (is_target and i==point_index) or \
					(touching_endpoint and location.distance_to(from)<0.05 and
					(i==0 or i==road.points.size()-1)):
				road.points[i] = {"x":destination_m.x,"y":destination_m.y}
	for road in draft.roads:
		for i in range(1,road.points.size()):
			var a := Vector2(float(road.points[i-1].x),float(road.points[i-1].y))
			var b := Vector2(float(road.points[i].x),float(road.points[i].y))
			if a.distance_to(b)<1.0:
				last_error = "Road point would create a zero-length segment."
				return false
	_follow_road_geometry(draft)
	return _commit(draft)

func _new_prop_id() -> String:
	var used := {}
	for p in doc.props:
		used[str(p.id)] = true
	for i in range(1,prop_limit()+1):
		var key := "prop-native-%d" % i
		if not used.has(key):
			return key
	return ""

# Editor-local preferences survive switching maps and restarting the game.
const ASSET_SIZE_DEFAULTS_PATH := "user://streetbound-asset-size-defaults.cfg"

static func asset_size_key(prop: Dictionary) -> String:
	var path:=str(prop.get("assetPath",""))
	if not path.is_empty():
		return "project:"+path
	var asset:=str(prop.get("assetId",""))
	if not asset.is_empty():return "asset:"+asset
	return ""

static func save_asset_size_default(prop: Dictionary, config_path: String=ASSET_SIZE_DEFAULTS_PATH) -> bool:
	var key:=asset_size_key(prop)
	if key.is_empty():return false
	var values: Dictionary={}
	for field in ["scale","scaleX","scaleY"]:
		var value:=float(prop.get(field,1.0))
		if not is_finite(value) or value<.2 or value>5.0:return false
		values[field]=value
	var size: Array=prop.get("assetSize",[])
	if size.size()==2 and not str(prop.get("assetPath","")).is_empty():
		values["assetSize"]=size.duplicate()
	var config:=ConfigFile.new()
	var err:=config.load(config_path)
	if err!=OK and err!=ERR_FILE_NOT_FOUND:return false
	config.set_value("sizes",key.sha256_text(),values)
	return config.save(config_path)==OK

static func apply_asset_size_default(prop: Dictionary, config_path: String=ASSET_SIZE_DEFAULTS_PATH) -> void:
	var key:=asset_size_key(prop)
	if key.is_empty():return
	var config:=ConfigFile.new()
	if config.load(config_path)!=OK:return
	var stored: Variant=config.get_value("sizes",key.sha256_text(),{})
	if not stored is Dictionary or stored.is_empty():return
	var candidate:=prop.duplicate(true)
	for field in ["scale","scaleX","scaleY"]:
		var value: Variant=stored.get(field,prop.get(field,1.0))
		if not (value is float or value is int) or not is_finite(float(value)) or float(value)<.2 or float(value)>5.0:return
		candidate[field]=float(value)
	var size: Variant=stored.get("assetSize",[])
	if size is Array and size.size()==2 and candidate.has("assetPath"):
		for axis in 2:
			if not (size[axis] is float or size[axis] is int) or not is_finite(float(size[axis])) or float(size[axis])<=0.0 or float(size[axis])>100.0:return
		candidate["assetSize"]=size.duplicate()
	prop.merge(candidate,true)

func add_prop(art_kind: String, position_m: Vector2, road_layer: int=0) -> String:
	if not ART.has(art_kind) or not _scenery_point_allowed(position_m) or doc.props.size() >= prop_limit():
		last_error = "Choose a supported game asset inside the map."
		return ""
	var entry: Dictionary = ART[art_kind]
	var identity := _new_prop_id()
	if identity.is_empty():
		return ""
	var draft: Dictionary = doc.duplicate(true)
	draft.props.append({
		"id":identity,"name":art_kind.capitalize(),
		"type":str(entry.type),
		"x":position_m.x,"y":position_m.y,"rotation":0.0,
		"scale":DEFAULT_ASSET_SCALE,"assetId":str(entry.assetId)
	})
	if road_layer!=0 and str(entry.type) not in ["guardrail","sidewalk","parking"]:draft.props[-1]["roadLayer"]=road_layer
	apply_asset_size_default(draft.props[-1])
	return identity if _commit(draft) else ""


## Match the browser editor's validated project asset contract exactly.
## These paths are relative to res://assets, never arbitrary external files.
func add_project_prop(relative_path: String, art_type: String, position_m: Vector2,
		footprint: Vector2, sprite_id: String = "", sprite_region: Array = [],
		collision_mode: String = "solid", asset_name: String = "", size_defaults_path: String=ASSET_SIZE_DEFAULTS_PATH, road_layer: int=0) -> String:
	if not (relative_path.begins_with("Buildings/") or relative_path.begins_with("Map Building Assets/") or relative_path.begins_with("Vehicles/")) or \
			"\\" in relative_path or ":" in relative_path or ".." in relative_path or \
			art_type not in ["house","building","warehouse","garage","gas_station",
				"industrial_prop","road_prop","ground_decal","oak","pine","palm","bush","rock","boulder","decorative_vehicle"] or \
			collision_mode not in ["solid","none"] or \
			not _scenery_point_allowed(position_m) or doc.props.size() >= prop_limit() or \
			footprint.x <= 0.0 or footprint.y <= 0.0 or \
			footprint.x > 100.0 or footprint.y > 100.0:
		last_error = "Invalid project asset or placement."
		return ""
	if relative_path.begins_with("Vehicles/") != (art_type=="decorative_vehicle"):
		last_error="Vehicle artwork must use the decorative vehicle category.";return ""
	var resolved:=preload("res://scripts/world/coast_art.gd").standalone_path(relative_path)
	if resolved.is_empty() or not sprite_region.is_empty():
		last_error = "Project artwork missing, ambiguous or retired: "+relative_path
		return ""
	relative_path=resolved.trim_prefix("res://assets/")
	var identity := _new_prop_id()
	if identity.is_empty():
		last_error = "No source prop IDs remain."
		return ""
	var final_id := "project-"+relative_path.sha256_text().substr(0,24)
	var draft: Dictionary = doc.duplicate(true)
	var prop := {
		"id":identity,"name":asset_name if not asset_name.is_empty() else relative_path.get_file().get_basename().replace("_"," "),
		"type":art_type,"x":position_m.x,"y":position_m.y,
		"rotation":0.0,"scale":DEFAULT_VEHICLE_SCENERY_SCALE if art_type=="decorative_vehicle" else DEFAULT_ASSET_SCALE,"assetId":final_id,
		"assetPath":relative_path,"assetSize":[footprint.x,footprint.y],
		"assetCollision":"solid" if art_type=="decorative_vehicle" else collision_mode
	}
	if art_type=="decorative_vehicle":prop["scaleX"]=DEFAULT_VEHICLE_SCENERY_WIDTH_SCALE
	if road_layer!=0:prop["roadLayer"]=road_layer
	apply_asset_size_default(prop,size_defaults_path)
	draft.props.append(prop)
	return identity if _commit(draft) else ""


## Adopt a specifically selected, replaceable original scene prop using the same
## (kind, seed, original-position) identity expected by the Python importer.
## Never edit an anonymous procedural instance in-place or change landmarks.
func adopt_runtime_prop(runtime: Dictionary) -> String:
	var mapping := {
		"tree":["oak","game-tree"],"pine":["pine","game-pine"],
		"palm":["palm","game-palm"],"rock":["rock","game-rock"],
		"house":["house","game-house"],"lodge":["house",""],
		"coastal_house":["house","game-coastal_house"],
		"shop":["building","game-shop"],"building":["building","game-shop"],
		"warehouse":["warehouse","game-shop"],"showroom":["building","game-garage"],
		"garage":["garage","game-garage"],"workshop":["garage","game-garage"],
		"fuel":["gas_station","game-shop"],
		"cafe":["building",""],"office":["building",""],
		"hotel":["building",""],"island":["island",""],
		"bush":["bush",""],"lamp":["streetlight",""],
		"sign":["sign",""],"barrier":["barrier",""],
		"dock":["dock",""],"lot":["parking",""],
		"forecourt":["forecourt",""],
		"parked_car":["parked_car",""],"planter":["planter",""],
		"garden":["garden",""],"field":["field",""],
		"drag_prep":["drag_prep",""],"drag_tree":["drag_tree",""],
		"drag_lane_mark":["drag_lane_mark",""],
		"drag_scoreboard":["drag_scoreboard",""],
		"grandstand":["grandstand",""],
		"start_line":["start_line",""],"finish_line":["finish_line",""]
	}
	var original_kind := str(runtime.get("kind",""))
	var identity_seed: Variant = runtime.get("seed")
	var place: Variant = runtime.get("p")
	# Godot JSON.parse_string can materialize an integer-valued JSON seed
	# as TYPE_FLOAT. Accept it only when finite and mathematically integral,
	# then write a real JSON integer back for Python's identity validator.
	var numeric_seed: bool = typeof(identity_seed) in [TYPE_INT,TYPE_FLOAT]
	var integral_seed: bool = numeric_seed and is_finite(float(identity_seed)) and \
		absf(float(identity_seed)-roundf(float(identity_seed)))<0.0001
	if not mapping.has(original_kind) or not integral_seed or \
			int(identity_seed)<0 or int(identity_seed)>2147483647 or \
			not place is Array or place.size()!=2 or \
			runtime.has("authoring_id") or \
			bool(runtime.get("protected",false)) or doc.props.size()>=prop_limit():
		last_error = "This generated item has no safe replaceable source identity."
		return ""
	var origin := Vector2(float(place[0]),float(place[1]))
	if not _in_bounds(origin):
		last_error = "Original scenery is outside the editable world."
		return ""
	for item in doc.props:
		if not item.has("replaces"):
			continue
		var replacement: Dictionary = item.replaces
		if str(replacement.get("kind",""))==original_kind and \
				int(replacement.get("seed",-1))==int(identity_seed) and \
				Vector2(float(replacement.p[0]),float(replacement.p[1])).distance_to(origin)<0.05:
			last_error = "This original game item has already been adopted."
			return ""
	var id := _new_prop_id()
	if id.is_empty():
		return ""
	var style: Array = mapping[original_kind]
	var native_size: Variant = runtime.get("size",[12.0,17.0])
	var base_size := Vector2(12,17)
	match str(style[0]):
		"building":base_size=Vector2(22,29)
		"warehouse":base_size=Vector2(28,37)
		"garage":base_size=Vector2(20,21)
		"gas_station":base_size=Vector2(18,17)
		"oak","pine":base_size=Vector2(7,7)
		"palm":base_size=Vector2(6.5,6.5)
		"rock":base_size=Vector2(3,2.5)
		"bush":base_size=Vector2(2.5,2.5)
		"streetlight":base_size=Vector2(1.3,1.3)
		"sign":base_size=Vector2(1.6,1.4)
		"barrier":base_size=Vector2(3,1)
		"parking":base_size=Vector2(38,28)
		"dock":base_size=Vector2(3,11)
		"parked_car":base_size=Vector2(1.9,4.6)
		"planter":base_size=Vector2(2.8,2.8)
		"garden":base_size=Vector2(8,2.4)
		"field":base_size=Vector2(90,70)
		"island":base_size=Vector2(23,23)
		"forecourt":base_size=Vector2(23,16)
		"drag_prep":base_size=Vector2(8.5,22)
		"drag_tree":base_size=Vector2(3,10)
		"drag_lane_mark":base_size=Vector2(.35,12)
		"drag_scoreboard":base_size=Vector2(4,10)
		"grandstand":base_size=Vector2(36,17)
		"start_line","finish_line":base_size=Vector2(14,1.2)
	var size_ratio := 1.0
	if native_size is Array and native_size.size()==2:
		size_ratio = clampf((float(native_size[0])/base_size.x+
			float(native_size[1])/base_size.y)*0.5,0.25,5.0)
	var draft: Dictionary = doc.duplicate(true)
	var appearance:=runtime.duplicate(true)
	# Runtime parking clearance is derived from current neighboring geometry.
	appearance.erase("stall_blockers")
	draft.props.append({
		"id":id,"name":original_kind.capitalize(),
		"type":str(style[0]),"assetId":"",
		"x":origin.x,"y":origin.y,
		"rotation":clampf(rad_to_deg(float(runtime.get("angle",0.0))),-360.0,360.0),
		"scale":1.0,"scaleX":1.0,"scaleY":1.0,
		"assetSize":native_size.duplicate(),"sourceAppearance":appearance,
		"replaces":{"kind":original_kind,"seed":int(identity_seed),
			"p":[origin.x,origin.y]},"hidden":false
	})
	if not _commit(draft):
		return ""
	return id

## Guardrails are independent, solid road-style polylines. They have no
## traffic network connection, junction merging or sidewalk auto-snap.
func add_guardrail(points_m: Array[Vector2],width_m: float=.65,layers:Variant=null,art_layer:Variant=null) -> String:
	if art_layer!=null and not GradedRails.valid_art_layer(layers,art_layer):
		last_error="Invalid guardrail artwork layer.";return ""
	if layers!=null and not GradedRails.valid_layers(layers):
		last_error="Guardrail layers need one or two adjacent ground/raised levels (0–2).";return ""
	if points_m.size()<2 or points_m.size()>100 or width_m<.35 or width_m>2.5:
		last_error="Guardrails need 2–100 points and width 0.35–2.5 m.";return ""
	var bounds:=Rect2(points_m[0],Vector2.ZERO)
	for i in points_m.size():
		if not _scenery_point_allowed(points_m[i]) or not points_m[i].is_finite() or \
				(i>0 and points_m[i].distance_to(points_m[i-1])<.5):
			last_error="Keep guardrail points within the scenery overhang, at least 0.5 m apart.";return ""
		bounds=bounds.expand(points_m[i])
	var center:=bounds.get_center()
	var points: Array=[]
	for p in points_m:points.append([p.x-center.x,p.y-center.y])
	var id:=_new_prop_id()
	var next:=doc.duplicate(true)
	next.props.append({"id":id,"name":"Guardrail","type":"guardrail","assetId":"",
		"x":center.x,"y":center.y,"rotation":0,"scale":1,
		"assetSize":[bounds.size.x+width_m,bounds.size.y+width_m],
		"guardrailWidth":width_m,"guardrailPoints":points})
	if layers!=null:next.props[-1]["guardrailLayers"]=layers.duplicate()
	if art_layer!=null:next.props[-1]["guardrailArtLayer"]=int(art_layer)
	return id if _commit(next) else ""


func add_sidewalk(points_m: Array[Vector2],width_m: float=3.0) -> String:
	if points_m.size()<2 or points_m.size()>100 or width_m<.8 or width_m>12:
		last_error="Sidewalks need 2–100 points and width 0.8–12 m.";return ""
	var bounds:=Rect2(points_m[0],Vector2.ZERO)
	for i in points_m.size():
		if not _scenery_point_allowed(points_m[i]) or (i>0 and points_m[i].distance_to(points_m[i-1])<.5):
			last_error="Keep sidewalk points within the scenery overhang and at least half a metre apart.";return ""
		bounds=bounds.expand(points_m[i])
	var center:=bounds.get_center();var points: Array=[]
	for p in points_m:points.append([p.x-center.x,p.y-center.y])
	var id:=_new_prop_id();var next:=doc.duplicate(true)
	next.props.append({"id":id,"name":"Sidewalk","type":"sidewalk","assetId":"",
		"x":center.x,"y":center.y,"rotation":0,"scale":1,
		"assetSize":[bounds.size.x+width_m,bounds.size.y+width_m],
		"sidewalkWidth":width_m,"sidewalkPoints":points})
	# One atomic edit: both path ends join existing trunks, and genuine
	# crossings receive shared anchors without deleting any branches.
	Sidewalks.connect_tips(next.props,id)
	Sidewalks.connect_crossings(next.props,id)
	return id if _commit(next) else ""


func move_sidewalk_point(identity: String, index: int, target_m: Vector2,
		snap_radius_m: float = Sidewalks.SNAP_RADIUS_M,
		preserve_joint: bool = true) -> bool:
	var current: Dictionary=prop_at_id(identity)
	var path_kind:=str(current.get("type",""))
	if path_kind not in ["sidewalk","guardrail"]:
		last_error="Select a path control point.";return false
	if path_kind=="guardrail":
		preserve_joint=false
	var before: Array[Vector2]=Sidewalks.world_points(current)
	if index<0 or index>=before.size() or not _scenery_point_allowed(target_m):
		last_error="Sidewalk points must remain within the scenery overhang.";return false
	var next:=doc.duplicate(true)
	var proposed:=target_m
	if preserve_joint and path_kind=="sidewalk" and index in [0,before.size()-1]:
		var snap_to: Dictionary=Sidewalks.snap(next.props,target_m,snap_radius_m,identity)
		if not snap_to.is_empty():
			proposed=snap_to.point
			# Create an explicit vertex on the receiving trunk, like road
			# T junctions; do not merge away either independently editable path.
			if int(snap_to.vertex)<0:
				for other in next.props:
					if str(other.get("id",""))==str(snap_to.id):
						if not Sidewalks._insert_on_segment(other,proposed,int(snap_to.segment)):
							last_error="Sidewalk has reached its 100-point limit.";return false
						break
	if not Sidewalks.move_anchor(next.props,identity,index,proposed,preserve_joint):
		last_error="Sidewalk junction would become too short or invalid.";return false
	if not _commit(next):
		last_error="Unable to move sidewalk anchor within the scenery overhang.";return false
	return true


static func _valid_draw_order(value: Variant, kind: String) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value)==floorf(float(value)) and float(value)>=-5 and float(value)<=10 and (int(value)==0 or kind not in ["sidewalk","guardrail"])


func set_prop_draw_order(identity: String, order: int) -> bool:
	var next:=doc.duplicate(true)
	for prop in next.props:
		if str(prop.id)!=identity:continue
		if not _valid_draw_order(order,str(prop.get("type",""))):
			last_error="Draw order must be -5 to +10 for an ordinary scenery asset."
			return false
		if order==0:prop.erase("drawOrder")
		else:prop["drawOrder"]=order
		return _commit(next)
	for region in next.regions:
		if str(region.id)!=identity:continue
		if not _valid_draw_order(order,"terrain"):
			last_error="Terrain draw order must be -5 to +10.";return false
		if order==-1:region.erase("drawOrder")
		else:region["drawOrder"]=order
		return _commit(next)
	for road in next.roads:
		if str(road.id)!=identity:continue
		if not _valid_draw_order(order,"road"):
			last_error="Road draw order must be -5 to +10.";return false
		if order==0:road.erase("drawOrder")
		else:road["drawOrder"]=order
		return _commit(next)
	last_error="Select a road, scenery asset or terrain region first."
	return false


func move_prop(prop_id: String, destination_m: Vector2, grid_m: float = 1.0,
		preserve_joint: bool = true) -> bool:
	var item := prop_at_id(prop_id)
	if item.is_empty() or not _scenery_point_allowed(destination_m):
		last_error = "Only source-authored assets may be moved within the scenery overhang."
		return false
	if grid_m > 0:
		destination_m = destination_m.snapped(Vector2(grid_m,grid_m))
	if not _scenery_point_allowed(destination_m):
		return false
	var original := Vector2(float(item.x),float(item.y))
	var draft: Dictionary = doc.duplicate(true)
	for prop in draft.props:
		if str(prop.id)==prop_id:
			if str(prop.get("type","")) in ["sidewalk","guardrail"]:
				var previous: Array[Vector2]=Sidewalks.world_points(prop)
				var shift:=destination_m-original
				var moved: Array[Vector2]=[]
				for p in previous:moved.append(p+shift)
				Sidewalks.write_world_points(prop,moved)
				if preserve_joint and str(prop.get("type",""))=="sidewalk":
					for other in draft.props:
						if str(other.id)==prop_id or str(other.get("type",""))!="sidewalk" or bool(other.get("hidden",false)):
							continue
						var neighbor: Array[Vector2]=Sidewalks.world_points(other)
						var attached:=false
						for i in neighbor.size():
							for old_point in previous:
								if neighbor[i].distance_to(old_point)<.05:
									neighbor[i]+=shift
									attached=true
									break
						if attached:Sidewalks.write_world_points(other,neighbor)
			else:
				prop.x = destination_m.x
				prop.y = destination_m.y
			return _commit(draft)
	return false

func rotate_prop(prop_id: String, step_degrees: float) -> bool:
	if not is_finite(step_degrees) or absf(step_degrees)>180.0:
		return false
	var draft: Dictionary = doc.duplicate(true)
	for prop in draft.props:
		if str(prop.id)==prop_id:
			prop.rotation = wrapf(float(prop.rotation)+step_degrees,-180.0,180.0)
			return _commit(draft)
	return false

func resize_prop(prop_id: String, factor: float) -> bool:
	if not is_finite(factor) or factor<0.75 or factor>1.25:
		return false
	var draft: Dictionary = doc.duplicate(true)
	for prop in draft.props:
		if str(prop.id)==prop_id:
			prop.scale = clampf(float(prop.scale)*factor,0.25,5.0)
			return _commit(draft)
	return false

func delete_prop(prop_id: String) -> bool:
	var item := prop_at_id(prop_id)
	if item.is_empty():
		last_error = "No editable asset selected."
		return false
	if item.has("replaces"):
		var hidden_draft: Dictionary = doc.duplicate(true)
		for prop in hidden_draft.props:
			if str(prop.id)==prop_id:
				prop.hidden = true
				return _commit(hidden_draft)
		return false
	var draft: Dictionary = doc.duplicate(true)
	var props: Array = []
	for prop in draft.props:
		if str(prop.id)!=prop_id:
			props.append(prop)
	draft.props = props
	return _commit(draft)

## Direct tools share the browser editor's source schema and undo log.
func add_road(first: Vector2, last: Vector2) -> String:
	return add_road_path([first,last])

func next_id(category: String, prefix: String) -> String:
	var number := 0
	for item in doc.get(category,[]):
		var text:=str(item.get("id",""))
		if text.begins_with(prefix+"-") and text.trim_prefix(prefix+"-").is_valid_int():
			number=maxi(number,int(text.trim_prefix(prefix+"-"))+1)
	return prefix+"-"+str(number)

func add_road_path(points_m: Array[Vector2], settings: Dictionary={}) -> String:
	if points_m.size()<2 or points_m.size()>100 or doc.roads.size()>=road_limit():
		last_error="Roads need 2–100 control points; this map supports %d roads."%road_limit()
		return ""
	var vertices: Array[Dictionary]=[]
	for point in points_m:
		if not _in_bounds(point):
			last_error="Road points must be inside the map."
			return ""
		if not vertices.is_empty() and point.distance_to(Vector2(vertices[-1].x,vertices[-1].y))<1.0:
			last_error="Road points must be at least one metre apart."
			return ""
		vertices.append({"x":point.x,"y":point.y})
	var id:=next_id("roads","road")
	var road: Dictionary={"id":id,"name":"Editor road","roadClass":"city",
		"surface":"asphalt","width":10.0,"lanes":2,"shoulder":2.0,"smooth":true,"markings":true,"points":vertices}
	for key in ["roadClass","surface","width","lanes","sidewalkWidth"]:
		if settings.has(key):road[key]=settings[key]
	if road.roadClass=="onramp":
		road.name="On-ramp / off-ramp"
		road.lanes=clampi(int(settings.get("lanes",1)),1,2)
		road.surface="asphalt"
		road.markings=true
	if road.roadClass=="railway":
		road.name="Railway"
		road.surface="gravel";road.lanes=1;road.shoulder=0.0;road.markings=false;road.sidewalkWidth=0.0
		if not settings.has("width"):road.width=6.0
	if road.roadClass=="alley":
		road.name="Alleyway"
		road.shoulder=0.0
		road.markings=false
		if not settings.has("width"):road.width=6.0
		if not settings.has("lanes"):road.lanes=1
	var next:=doc.duplicate(true)
	next.roads.append(road)
	var temporary=get_script().new();temporary.doc=next
	for endpoint in [0,vertices.size()-1]:temporary.reconnect_endpoint(id,endpoint,.05)
	return id if _commit(temporary.doc) else ""

func move_shape(category: String, identity: String, delta: Vector2, grid_m: float=0.0) -> bool:
	if grid_m>0:delta=delta.snapped(Vector2.ONE*grid_m)
	var next:=doc.duplicate(true)
	var target: Dictionary={}
	for item in next.get(category,[]):
		if str(item.id)==identity:target=item;break
	if target.is_empty():
		last_error="Select a road, region or marker first."
		return false
	if category=="markers":
		target.x=float(target.x)+delta.x;target.y=float(target.y)+delta.y
	else:
		var ends: Array[Vector2]=[]
		var end_layers: Array[int]=[]
		if category=="roads" and not bool(target.get("independentEnds",false)):
			ends=[Vector2(target.points[0].x,target.points[0].y),Vector2(target.points[-1].x,target.points[-1].y)]
			end_layers=[Elevation.endpoint_layer(target,true),Elevation.endpoint_layer(target,false)]
			if not RoadShapes.circle(target.points).is_empty():
				ends.clear()
				end_layers.clear()
				for p in target.points:
					ends.append(RoadShapes.point(p))
					end_layers.append(Elevation.endpoint_layer(target,true))
		for point in target.points:
			point.x=float(point.x)+delta.x;point.y=float(point.y)+delta.y
		if category=="races":
			shift_race_grid(target,delta)
			if target.has("signup"):
				target.signup.x=float(target.signup.x)+delta.x;target.signup.y=float(target.signup.y)+delta.y
		if category=="roads":
			for road in next.roads:
				if str(road.id)==identity or not _same_network(target,road) or bool(road.get("independentEnds",false)):continue
				for index in [0,road.points.size()-1]:
					var point: Dictionary=road.points[index]
					for i in ends.size():
						var layer := Elevation.endpoint_layer(road,index==0)
						if layer==end_layers[i] and Vector2(point.x,point.y).distance_to(ends[i])<.05:
							point.x=float(point.x)+delta.x;point.y=float(point.y)+delta.y;break
	if category=="roads":_follow_road_geometry(next)
	return _commit(next)

## Resize a terrain region's stored vertices around its current footprint center.
## Width and height can be changed independently; source geometry stays editable.
func resize_region(identity: String, scale_x: float, scale_y: float) -> bool:
	if not is_finite(scale_x) or not is_finite(scale_y) or scale_x<=0.0 or scale_y<=0.0:
		last_error="Terrain resize factors must be positive, finite numbers."
		return false
	var next: Dictionary=doc.duplicate(true)
	for region in next.get("regions",[]):
		if str(region.get("id",""))!=identity:continue
		var points: Array=region.get("points",[])
		if points.size()<3:
			last_error="Terrain needs at least three vertices."
			return false
		var low:=Vector2(INF,INF)
		var high:=Vector2(-INF,-INF)
		for point in points:
			var position:=Vector2(float(point.x),float(point.y))
			low=low.min(position);high=high.max(position)
		var size: Vector2=(high-low)*Vector2(scale_x,scale_y)
		if size.x<2.0 or size.y<2.0:
			last_error="Terrain must remain at least 2 metres wide and tall."
			return false
		var center: Vector2=(low+high)*0.5
		var outline:=PackedVector2Array()
		for point in points:
			var before:=Vector2(float(point.x),float(point.y))
			var resized: Vector2=center+(before-center)*Vector2(scale_x,scale_y)
			if not _terrain_point_allowed(resized):
				last_error="Terrain exceeds the supported 24 km overhang beyond the map."
				return false
			point.x=resized.x;point.y=resized.y
			outline.append(resized)
		var twice_area:=0.0
		for i in outline.size():
			twice_area+=outline[i].cross(outline[(i+1)%outline.size()])
		if absf(twice_area)<50.0 or Geometry2D.triangulate_polygon(outline).is_empty():
			last_error="Terrain must retain a non-crossing area of at least 25 square metres."
			return false
		return _commit(next)
	last_error="Select an editable terrain region first."
	return false

static func road_path(road: Dictionary) -> PackedVector2Array:
	var anchors: Array=road.get("points",[])
	var circle:=RoadShapes.circle(anchors)
	if not circle.is_empty():return RoadShapes.circle_path(anchors,circle)
	var result:=PackedVector2Array()
	for i in range(anchors.size()-1):
		var a:=Vector2(anchors[i].x,anchors[i].y)
		var b:=Vector2(anchors[i+1].x,anchors[i+1].y)
		var prior: Dictionary=anchors[maxi(0,i-1)]
		var following: Dictionary=anchors[mini(anchors.size()-1,i+2)]
		var ta: Vector2=((b-Vector2(prior.x,prior.y))*.33).limit_length(a.distance_to(b)*.7)
		var tb: Vector2=((Vector2(following.x,following.y)-a)*.33).limit_length(a.distance_to(b)*.7)
		var steps:=clampi(ceili(a.distance_to(b)/6.0),2,160)
		for j in steps:
			var t:=float(j)/steps
			result.append(a.lerp(b,t) if not bool(road.get("smooth",true)) else
				a*(2*t*t*t-3*t*t+1)+b*(-2*t*t*t+3*t*t)+ta*(t*t*t-2*t*t+t)+tb*(t*t*t-t*t))
	if not anchors.is_empty():result.append(Vector2(anchors[-1].x,anchors[-1].y))
	return result

func add_circle_road(center: Vector2,radius: float,settings: Dictionary={}) -> String:
	if not is_finite(radius) or radius<8:
		last_error="Circular roads need a radius of at least 8 metres.";return ""
	if radius<=float(settings.get("width",10))*.5+2:
		last_error="Increase the radius so the roundabout has an open center.";return ""
	return add_road_path(RoadShapes.circle_points(center,radius),settings)

func _replace_road_points(identity: String,vertices: Array,old_points: Array,moved_points: Array) -> bool:
	var target:=road_at_id(identity)
	var next:=doc.duplicate(true)
	for road in next.roads:
		if str(road.id)==identity:road.points=vertices
		elif not target.get("independentEnds",false) and not road.get("independentEnds",false) and _same_network(target,road):
			# Keep attached branch endpoints on their authored junction anchors.
			for index in [0,road.points.size()-1]:
				for i in old_points.size():
					var layer := Elevation.endpoint_layer(target,i==0)
					var ramp := Elevation.endpoint_layer(target,true)!=Elevation.endpoint_layer(target,false)
					if (ramp and i not in [0,old_points.size()-1]) or layer!=Elevation.endpoint_layer(road,index==0):
						continue
					if RoadShapes.point(road.points[index]).distance_to(RoadShapes.point(old_points[i]))<.05:
						road.points[index]=moved_points[i].duplicate();break
	_follow_road_geometry(next)
	if not _valid_source(next):
		last_error="The shape would leave the map or put road points less than 1 metre apart. Use a smaller change.";return false
	return _commit(next)

## Rotate every control point around the path bounds center. Attached endpoints
## follow the existing connection policy, and the entire edit is undoable.
func rotate_road(identity: String,degrees: float) -> bool:
	var road:=road_at_id(identity)
	if road.is_empty() or not is_finite(degrees):return false
	var old: Array=road.points
	var bounds:=Rect2(Vector2(old[0].x,old[0].y),Vector2.ZERO)
	for p in old:bounds=bounds.expand(Vector2(p.x,p.y))
	var center:=bounds.get_center()
	var vertices: Array=[]
	for p in old:
		var at:=center+(Vector2(p.x,p.y)-center).rotated(deg_to_rad(degrees))
		vertices.append({"x":at.x,"y":at.y})
	return _replace_road_points(identity,vertices,old,vertices)


static func prop_base_size_m(prop: Dictionary) -> Vector2:
	var base := Vector2(8,8)
	match str(prop.get("type","")):
		"house":base=Vector2(12,17)
		"building":base=Vector2(22,29)
		"warehouse":base=Vector2(28,37)
		"garage":base=Vector2(20,21)
		"gas_station":base=Vector2(18,17)
		"oak","pine":base=Vector2(7,7)
		"palm":base=Vector2(6.5,6.5)
		"rock":base=Vector2(3,2.5)
		"boulder":base=Vector2(4.5,3.4)
		"bush":base=Vector2(2.5,2.5)
		"streetlight":base=Vector2(1.3,1.3)
		"sign":base=Vector2(1.6,1.4)
		"barrier":base=Vector2(3,1)
		"stunt_ramp":base=Vector2(5,8)
		"parking":base=Vector2(38,28)
		"dock":base=Vector2(3,11)
		"parked_car":base=Vector2(1.9,4.6)
		"planter":base=Vector2(2.8,2.8)
		"garden":base=Vector2(8,2.4)
		"field":base=Vector2(90,70)
		"island":base=Vector2(23,23)
		"forecourt":base=Vector2(23,16)
		"drag_prep":base=Vector2(8.5,22)
		"drag_tree":base=Vector2(3,10)
		"drag_lane_mark":base=Vector2(.35,12)
		"drag_scoreboard":base=Vector2(4,10)
		"grandstand":base=Vector2(36,17)
		"start_line","finish_line":base=Vector2(14,1.2)
	if prop.has("assetSize") and prop.assetSize is Array and prop.assetSize.size()==2:
		base=Vector2(float(prop.assetSize[0]),float(prop.assetSize[1]))
	return base

static func supports_absolute_transform(prop: Dictionary) -> bool:
	return not prop.is_empty() and not bool(prop.get("hidden",false)) and str(prop.get("type","")) not in ["sidewalk","guardrail"]

## Assign actual values to individual assets, not to the group pivot.
## Physical dimensions refer to the unrotated footprint, just like the inspector.
## Resolve per-asset multipliers before committing the entire group once.
func absolute_group_transform(ids: Array[String],patch: Dictionary) -> bool:
	if ids.is_empty() or patch.is_empty():
		last_error="Enable at least one absolute field.";return false
	for key in patch:
		if key not in ["rotation","scale","scaleX","scaleY","width_m","depth_m"] or not (patch[key] is float or patch[key] is int) or not is_finite(float(patch[key])):
			last_error="Invalid absolute transform value.";return false
	if (patch.has("width_m") and patch.has("scaleX")) or (patch.has("depth_m") and patch.has("scaleY")):
		last_error="Choose either physical dimensions or axis multipliers.";return false
	var next:=doc.duplicate(true)
	var count:=0
	for prop in next.get("props",[]):
		if str(prop.id) not in ids or not supports_absolute_transform(prop):continue
		count+=1
		for key in ["rotation","scale","scaleX","scaleY"]:
			if patch.has(key):prop[key]=float(patch[key])
		var base:=prop_base_size_m(prop)
		var uniform:=float(prop.get("scale",1.0))
		for axis in range(2):
			var dimension: String="width_m" if axis==0 else "depth_m"
			var multiplier: String="scaleX" if axis==0 else "scaleY"
			if not patch.has(dimension):continue
			if base[axis]<=0.0 or uniform<=0.0 or float(patch[dimension])<=0.0:
				last_error="Invalid footprint for "+str(prop.get("name",prop.id));return false
			prop[multiplier]=float(patch[dimension])/(base[axis]*uniform)
		for key in ["scale","scaleX","scaleY"]:
			var value:=float(prop.get(key,1.0))
			if not is_finite(value) or value<.2 or value>5.0:
				last_error="Requested size exceeds the 0.2–5 scale limits for "+str(prop.get("name",prop.id))+".";return false
	if count==0:
		last_error="Select scalable scenery assets.";return false
	return _commit(next)

## Transform the selection around its shared center; preserve relative spacing.
func transform_group(ids: Array[String],degrees: float,factor: float,delta: Vector2=Vector2.ZERO) -> bool:
	if ids.is_empty() or not is_finite(degrees) or not is_finite(factor) or factor<=0.0 or not delta.is_finite():
		last_error="Choose a valid group and finite transform values.";return false
	var next:=doc.duplicate(true)
	var entries: Array[Dictionary]=[]
	var center:=Vector2.ZERO
	for category in ["props","roads","regions","markers"]:
		for item in next.get(category,[]):
			if str(item.id) not in ids or bool(item.get("hidden",false)):continue
			var at:=Vector2.ZERO
			if item.has("points"):
				for p in item.points:at+=Vector2(p.x,p.y)
				at/=item.points.size()
			else:at=Vector2(item.x,item.y)
			center+=at
			entries.append({"category":category,"item":item})
	if entries.size()!=ids.size():
		last_error="Selection includes an unavailable or unsupported object.";return false
	center/=entries.size()
	var angle:=deg_to_rad(degrees)
	for record in entries:
		var item: Dictionary=record.item
		var category: String=record.category
		if category=="props" and str(item.type) in ["sidewalk","guardrail"]:
			var path: Array[Vector2]=[]
			for p in Sidewalks.world_points(item):path.append(center+(p-center).rotated(angle)*factor+delta)
			Sidewalks.write_world_points(item,path)
		elif item.has("points"):
			for p in item.points:
				var at:=Vector2(p.x,p.y)+delta if is_zero_approx(angle) and is_equal_approx(factor,1.0) else center+(Vector2(p.x,p.y)-center).rotated(angle)*factor+delta
				p.x=at.x;p.y=at.y
		else:
			var at:=Vector2(item.x,item.y)+delta if is_zero_approx(angle) and is_equal_approx(factor,1.0) else center+(Vector2(item.x,item.y)-center).rotated(angle)*factor+delta
			item.x=at.x;item.y=at.y
			item.rotation=wrapf(float(item.get("rotation",0))+degrees,-180.0,180.0)
			if category=="props":
				var scale:=float(item.get("scale",1))*factor
				if scale<.2 or scale>5.0:
					last_error="Group scale would exceed an asset's limits.";return false
				item.scale=scale
	_follow_road_geometry(next)
	# Keep playable objectives inside the world, but identify exactly which
	# object prevents a move rather than returning a generic validation error.
	for race in next.get("races",[]):
		if not RaceDefinition.valid(race,float(next.world.width),float(next.world.height)):
			last_error="Race '%s' would have an invalid gate or starting grid. Keep playable race gates and grid slots inside the map and separated."%str(race.name);return false
	for road in next.roads:
		for point in road.points:
			if not _in_bounds(Vector2(point.x,point.y)):
				last_error="Road '%s' would extend outside the playable map."%str(road.name);return false
	for marker in next.markers:
		if not _in_bounds(Vector2(marker.x,marker.y)):
			last_error="Gameplay marker '%s' must remain inside the playable map."%str(marker.get("name",marker.id));return false
	return _commit(next)


## A drawn lot is procedural pavement, not a stretched texture. Normalized
## vertices keep its outline editable using the standard size/rotation controls.
## Fit horizontal/vertical edges as a closed loop. Coordinates on each
## connected run share their mean, avoiding drift at the closing edge.
## Deliberately diagonal boundaries can opt out at creation.
static func squared_parking_points(points_m: Array[Vector2]) -> Array[Vector2]:
	var result: Array[Vector2]=points_m.duplicate()
	var count:=result.size()
	if count<3:return result
	var horizontal: Array[bool]=[]
	for i in count:
		var delta:=points_m[(i+1)%count]-points_m[i]
		horizontal.append(absf(delta.x)>=absf(delta.y))
	for axis in 2:
		var seen: Dictionary={}
		for start in count:
			if seen.has(start):continue
			var group: Array[int]=[start]
			seen[start]=true
			var cursor:=0
			while cursor<group.size():
				var current:=group[cursor]
				cursor+=1
				var previous:=posmod(current-1,count)
				var following:=(current+1)%count
				for edge in [previous,current]:
					if horizontal[edge]!=(axis==1):continue
					var neighbor: int=previous if edge==previous else following
					if not seen.has(neighbor):
						seen[neighbor]=true
						group.append(neighbor)
			var average:=0.0
			for index in group:average+=points_m[index][axis]
			average/=float(group.size())
			for index in group:
				var point:=result[index]
				point[axis]=average
				result[index]=point
	return result

func set_parking_direction(identity: String,direction: String) -> bool:
	if direction not in ["auto","horizontal","vertical"]:
		last_error="Invalid parking stall direction.";return false
	var next:=doc.duplicate(true)
	for prop in next.get("props",[]):
		if str(prop.id)!=identity or str(prop.get("type",""))!="parking":continue
		prop["stallDirection"]=direction
		return _commit(next)
	last_error="Select a parking lot first."
	return false

func add_parking_lot(points_m: Array[Vector2],square_edges: bool=true) -> String:
	if square_edges and points_m.size()>=3:points_m=squared_parking_points(points_m)
	if points_m.size()==2:
		var rect:=Rect2(points_m[0],points_m[1]-points_m[0]).abs()
		var corners: Array[Vector2]=[rect.position,Vector2(rect.end.x,rect.position.y),rect.end,Vector2(rect.position.x,rect.end.y)]
		points_m=corners
	if points_m.size()<3 or points_m.size()>180:return ""
	var polygon:=PackedVector2Array(points_m)
	if Geometry2D.triangulate_polygon(polygon).is_empty():
		last_error="Parking lot needs a simple polygon.";return ""
	var bounds:=Rect2(points_m[0],Vector2.ZERO)
	for p in points_m:
		if not _scenery_point_allowed(p):return ""
		bounds=bounds.expand(p)
	if minf(bounds.size.x,bounds.size.y)<6.0 or maxf(bounds.size.x,bounds.size.y)>300.0:
		last_error="Parking lot dimensions must be 6–300 metres.";return ""
	var center:=bounds.get_center()
	var outline: Array=[]
	for p in points_m:
		var at: Vector2=(p-center)/bounds.size
		outline.append([at.x,at.y])
	var id:=next_id("props","prop")
	var next:=doc.duplicate(true)
	next.props.append({"id":id,"name":"Drawn parking lot","type":"parking","assetId":"","x":center.x,"y":center.y,"rotation":0.0,"scale":1.0,"scaleX":1.0,"scaleY":1.0,"assetSize":[bounds.size.x,bounds.size.y],"parkingOutline":outline,"stallDirection":"auto","stallWidth":3.0,"entranceWidth":8.0,"occupancy":0.0})
	return id if _commit(next) else ""


func resize_circle_road(identity: String,radius: float) -> bool:
	var road:=road_at_id(identity)
	var shape:=RoadShapes.circle(road.get("points",[]))
	if shape.is_empty():last_error="Select a circular road to change its radius.";return false
	if not is_finite(radius) or radius<8 or radius<=float(road.width)*.5+2:
		last_error="Increase the radius so the roundabout has an open center.";return false
	var vertices: Array=[]
	for raw in road.points:
		var p: Vector2=Vector2(shape.center)+(RoadShapes.point(raw)-Vector2(shape.center)).normalized()*radius
		vertices.append({"x":p.x,"y":p.y})
	return _replace_road_points(identity,vertices,road.points,vertices)

func bend_road(identity: String,bend_m: float) -> bool:
	var road:=road_at_id(identity)
	if road.is_empty():last_error="Select a road to curve.";return false
	var anchors: Array=road.points
	var a:=RoadShapes.point(anchors[0]);var b:=RoadShapes.point(anchors[-1])
	var chord:=a.distance_to(b)
	if chord<2 or not is_finite(bend_m):last_error="Closed roads use the radius tool. Select an open road to curve.";return false
	var left:=Vector2((b-a).y,-(b-a).x).normalized()
	var stations: Array[float]=[0.0]
	for i in range(1,anchors.size()):stations.append(stations[-1]+RoadShapes.point(anchors[i-1]).distance_to(RoadShapes.point(anchors[i])))
	var knots: Array[float]=[]
	for station in stations:knots.append(station/stations[-1])
	if anchors.size()<17:
		for i in range(1,16):
			var t:=i/16.0;var too_close:=false
			for old in knots:
				if absf(t-old)*chord<1.1:too_close=true;break
			if not too_close:knots.append(t)
	knots.sort()
	var vertices: Array=[];var moved: Array=[]
	for t in knots:
		var p:=a.lerp(b,t)+left*(4*bend_m*t*(1-t))
		vertices.append({"x":p.x,"y":p.y})
	for t in stations:
		var fraction:=t/stations[-1]
		var p:=a.lerp(b,fraction)+left*(4*bend_m*fraction*(1-fraction))
		moved.append({"x":p.x,"y":p.y})
	return _replace_road_points(identity,vertices,anchors,moved)

func road_preview_source(drag: Dictionary) -> Dictionary:
	if drag.get("kind","") not in ["road","road_move","region","region_point","race_point"]:return doc
	# Use the same endpoint propagation as the committed edit, without adding
	# history or changing the real source while the mouse is held down.
	var temporary=get_script().new()
	temporary.preview_only=true
	temporary.unlocked_road_layer=unlocked_road_layer
	temporary.doc=doc
	if drag.kind=="road":temporary.move_road_point(str(drag.id),int(drag.index),Vector2(drag.to)/20.0,0.0)
	elif drag.kind=="region":temporary.move_shape("regions",str(drag.id),(Vector2(drag.to)-Vector2(drag.from))/20.0)
	elif drag.kind=="region_point":temporary.move_region_point(str(drag.id),int(drag.index),Vector2(drag.to)/20.0)
	elif drag.kind=="race_point":temporary.move_race_point(str(drag.id),int(drag.index),Vector2(drag.to)/20.0)
	else:temporary.move_shape("roads",str(drag.id),(Vector2(drag.to)-Vector2(drag.from))/20.0)
	return temporary.doc

func insert_road_point(identity: String, position_m: Vector2) -> bool:
	var next:=doc.duplicate(true)
	for road in next.roads:
		if str(road.id)!=identity:continue
		if road.points.size()>=100:return false
		var nearest:=INF
		var at:=1
		for i in range(1,road.points.size()):
			var a:=Vector2(road.points[i-1].x,road.points[i-1].y)
			var b:=Vector2(road.points[i].x,road.points[i].y)
			var distance:=Geometry2D.get_closest_point_to_segment(position_m,a,b).distance_to(position_m)
			if distance<nearest:nearest=distance;at=i
		road.points.insert(at,{"x":position_m.x,"y":position_m.y})
		if road.get("elevation",{}).get("auto_ramps",false):
			road.elevation=Elevation.auto_grade_profile(road.points,int(road.elevation.point_layers[1]))
			return _commit(next)
		if road.get("elevation",{}).has("point_layers"):
			var values: Array=road.elevation.point_layers
			for layer in [values[at-1],values[at]]:
				var trial:=values.duplicate()
				trial.insert(at,layer)
				road.elevation={"start_layer":trial[0],"end_layer":trial[-1],"point_layers":trial}
				if Elevation.authoring_error(road).is_empty():return _commit(next)
			last_error="Inserted point would create a steep grade."
			return false
		return _commit(next)
	return false

## Keep the entire authored road in one undo transaction.
func apply_point_elevations(identity: String, layers: Array) -> bool:
	var next:=doc.duplicate(true)
	for road in next.roads:
		if str(road.id)!=identity:continue
		if layers.size()!=road.points.size() or layers.size()<2:return false
		if road.has("jump"):
			last_error="Remove the stunt jump before setting point heights."
			return false
		road.elevation={"start_layer":layers[0],"end_layer":layers[-1],"point_layers":layers.duplicate()}
		last_error=Elevation.authoring_error(road)
		if not last_error.is_empty():return false
		if layers.all(func(v: Variant)->bool:return int(v)==0):road.erase("elevation")
		return _commit(next)
	return false


# Each enabled end reserves 12 m of covered track and a 60 m approach.
# The source path never changes, so toggling tunnels is fully reversible.
const RAIL_COVER_M:=12.0
const RAIL_RAMP_M:=60.0
# Compact railway edge tunnels fit the approach and cover in one interval.
const RAIL_EDGE_MIN_M:=10.0
const RAIL_EDGE_RAMP_M:=5.0

static func valid_rail_tunnel(road: Dictionary) -> bool:
	if not road.has("railTunnel"):return true
	if str(road.get("roadClass",""))!="railway" or road.has("elevation"):return false
	var config: Variant=road.railTunnel
	if not config is Dictionary or config.size()!=3:return false
	for key in ["start","end","blocked"]:
		if not config.get(key) is bool:return false
	var count:=int(config.start)+int(config.end)
	if count==0:return false
	var points: Array=road.points
	if points.size()<2 or Vector2(points[0].x,points[0].y).distance_to(Vector2(points[-1].x,points[-1].y))<1.0:return false
	var path:=road_path(road)
	var length:=0.0
	for i in range(1,path.size()):length+=path[i-1].distance_to(path[i])
	return length>=float(count)*(RAIL_COVER_M+RAIL_RAMP_M)+5.0


## Station fractions survive control-point insertion and track reshaping.
static func rail_path_length(path: PackedVector2Array) -> float:
	var total:=0.0
	for i in range(1,path.size()):total+=path[i-1].distance_to(path[i])
	return total


static func rail_point_fraction(road: Dictionary,index: int) -> float:
	var path:=road_path(road)
	var raw: Dictionary=road.points[clampi(index,0,road.points.size()-1)]
	var target:=Vector2(float(raw.x),float(raw.y))
	var nearest:=INF
	var station:=0.0
	var chosen:=0.0
	for i in range(1,path.size()):
		var at:=Geometry2D.get_closest_point_to_segment(target,path[i-1],path[i])
		if at.distance_squared_to(target)<nearest:
			nearest=at.distance_squared_to(target)
			chosen=station+path[i-1].distance_to(at)
		station+=path[i-1].distance_to(path[i])
	return chosen/maxf(station,.001)


static func rail_edge_endpoint(road: Dictionary,extent: Vector2,entrance: float) -> int:
	var eligible: Array[int]=[]
	for side in [0,1]:
		var raw: Dictionary=road.points[0 if side==0 else -1]
		var at:=Vector2(float(raw.x),float(raw.y))
		if minf(minf(at.x,at.y),minf(extent.x-at.x,extent.y-at.y))<=1.0:eligible.append(side)
	if eligible.is_empty():return -1
	if eligible.size()==1:return eligible[0]
	return 0 if entrance<=.5 else 1


## Records are selected portal stations, not full-railway properties.
## Through: two portals; edge/decorative: one portal and a terminal end.
static func rail_sections_valid(road: Dictionary,extent: Vector2) -> bool:
	if not road.has("railTunnels"):return true
	if str(road.get("roadClass",""))!="railway" or road.has("elevation") or road.has("railTunnel"):return false
	var records: Variant=road.railTunnels
	if not records is Array or records.is_empty() or records.size()>16:return false
	var length:=rail_path_length(road_path(road))
	if length<1.0:return false
	var spans: Array=[]
	for record in records:
		if not record is Dictionary or record.size()!=4 or str(record.get("mode","")) not in ["through","edge","decorative"] or not record.get("access") is bool:return false
		for key in ["a","b"]:
			if typeof(record.get(key)) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(record[key])) or float(record[key])<0.0 or float(record[key])>1.0:return false
		var a:=float(record.a)*length
		var b:=float(record.b)*length
		var low:=minf(a,b)
		var high:=maxf(a,b)
		if record.mode=="through":
			if not record.access or b-a<12.0 or a<60.0 or length-b<60.0:return false
			low-=60.0;high+=60.0
		else:
			if float(record.b) not in [0.0,1.0]:return false
			if record.mode=="edge":
				if rail_edge_endpoint(road,extent,float(record.a))!=int(record.b) or high-low<RAIL_EDGE_MIN_M-.0001:return false
			else:
				if record.access or high-low<5.0:return false
		if low<-.001 or high>length+.001:return false
		for span in spans:
			if low<float(span[1])+1.0 and high>float(span[0])-1.0:return false
		spans.append([low,high])
	return true


func add_rail_tunnel(identity: String,mode: String,a: float,b: float,access: bool) -> bool:
	# Older authored sections remain readable/removable, but new portals are edge-only.
	if mode!="edge":
		last_error="Only map-edge railway tunnels can be added.";return false
	var next:=doc.duplicate(true)
	var extent:=Vector2(float(next.world.width),float(next.world.height))
	for road in next.roads:
		if str(road.id)!=identity or str(road.roadClass)!="railway":continue
		if mode=="edge":
			var edge:=rail_edge_endpoint(road,extent,a)
			if edge<0:
				last_error="Extend or snap a railway endpoint to the map boundary first.";return false
			b=float(edge)
		if road.has("railTunnel"):
			last_error="Remove the legacy end tunnels before creating selected tunnel sections.";return false
		var records: Array=road.get("railTunnels",[])
		records.append({"mode":mode,"a":a,"b":b,"access":access})
		road.railTunnels=records
		if not rail_sections_valid(road,extent):
			last_error="Edge tunnel needs 10 m total to the map boundary, with no overlap.";return false
		return _commit(next)
	last_error="Select a railway first.";return false


func toggle_rail_tunnel_entry(identity: String,index: int) -> bool:
	var next:=doc.duplicate(true)
	for road in next.roads:
		if str(road.id)!=identity:continue
		var records: Array=road.get("railTunnels",[])
		if index<0 or index>=records.size() or records[index].mode!="edge":
			last_error="Select a map-edge tunnel to change access.";return false
		records[index].access=not bool(records[index].access)
		return _commit(next)
	return false


func remove_rail_tunnel(identity: String,index: int) -> bool:
	var next:=doc.duplicate(true)
	for road in next.roads:
		if str(road.id)!=identity:continue
		var records: Array=road.get("railTunnels",[])
		if index<0 or index>=records.size():return false
		records.remove_at(index)
		if records.is_empty():road.erase("railTunnels")
		else:road.railTunnels=records
		return _commit(next)
	return false


func set_rail_tunnels(identity: String, first: bool,last: bool,blocked: bool) -> bool:
	var next:=doc.duplicate(true)
	for road in next.roads:
		if str(road.id)!=identity or str(road.roadClass)!="railway":continue
		road.erase("railTunnel")
		if first or last:road.railTunnel={"start":first,"end":last,"blocked":blocked}
		if not valid_rail_tunnel(road):
			last_error="Railway tunnels need 72 m per enabled end, plus 5 m of open track. Use an open, longer railway."
			return false
		return _commit(next)
	last_error="Select a railway first."
	return false


func set_road_structure(identity: String, kind: String) -> bool:
	var next:=doc.duplicate(true)
	for i in next.roads.size():
		var road: Dictionary=next.roads[i]
		if str(road.id)!=identity:continue
		var result: Dictionary={}
		# A road ending at an already-authored underground area or deck is
		# an automatic approach rather than a second isolated full tunnel.
		var target_layer:= -1 if kind=="tunnel" else 1
		var endpoints: Array[int]=[0,0]
		if kind in ["tunnel","overpass"]:
			for other in next.roads:
				if other.id==road.id:continue
				for end in 2:
					var p: Dictionary=road.points[0 if end==0 else -1]
					for neighbor_end in 2:
						if Elevation.endpoint_layer(other,neighbor_end==0)!=target_layer:continue
						var q: Dictionary=other.points[0 if neighbor_end==0 else -1]
						if Vector2(p.x,p.y).distance_to(Vector2(q.x,q.y))<=.12:endpoints[end]=target_layer
		if endpoints[0]!=0 or endpoints[1]!=0:
			result=Elevation.connected_structure_profile(road,endpoints[0],endpoints[1])
		else:
			if kind=="tunnel" and not road.has("elevation") and doc.get("customMap",false):
				result=edge_tunnel_profile(road,Vector2(float(doc.world.width),float(doc.world.height)))
			if result.is_empty():result=Elevation.structure_profile(road,kind)
		if result.has("error"):
			last_error=str(result.error)
			return false
		next.roads[i]=result.road
		return _commit(next)
	last_error="Select a road first."
	return false


func convert_road_to_tunnel(identity: String) -> bool:
	var next:=doc.duplicate(true)
	for road in next.roads:
		if str(road.id)!=identity:continue
		var profile:=Elevation.whole_tunnel_profile(road)
		if profile.has("error"):
			last_error=str(profile.error)
			return false
		road.points=profile.points
		road.elevation=profile.elevation
		return _commit(next)
	last_error="Select a road first."
	return false


func set_auto_guardrails(identity: String, settings: Dictionary) -> bool:
	var next:=doc.duplicate(true)
	for road in next.roads:
		if str(road.id)!=identity:continue
		if settings.is_empty():road.erase("autoGuardrails")
		else:road["autoGuardrails"]=settings.duplicate(true)
		if not AutoRails.valid(road):
			last_error="Choose a ground-level road, start before end, and a gap from 0 to 100 m.";return false
		return _commit(next)
	return false

func set_road_settings(identity: String, settings: Dictionary) -> bool:
	var next:=doc.duplicate(true)
	for road in next.roads:
		if str(road.id)!=identity:continue
		for key in ["roadClass","surface","width","lanes","sidewalkWidth","junctionStart","junctionEnd","junctionStyle","trafficEnabled"]:
			if settings.has(key):
				if (key in ["junctionStart","junctionEnd"] and settings[key]=="auto") or (key=="junctionStyle" and settings[key]=="rounded"):road.erase(key)
				else:road[key]=settings[key]
		if road.roadClass=="onramp":
			road.lanes=clampi(int(road.get("lanes",1)),1,2)
			road.surface="asphalt"
			road.markings=true
		if settings.has("elevation"):
			road.elevation=settings.elevation
			last_error=Elevation.authoring_error(road)
			if not last_error.is_empty():return false
			if Elevation.endpoint_layer(road,true)==0 and Elevation.endpoint_layer(road,false)==0:
				road.erase("elevation")
		if settings.has("jump"):
			if settings.jump == null:
				road.erase("jump")
			else:
				road.jump = settings.jump
		if road.has("jump") and RoadJump.authoring_preview(road).is_empty():
			last_error="Jump needs a straight ground road with room for the approach and landing at all allowed speeds."
			return false
		if road.roadClass=="railway":
			road.surface="gravel";road.lanes=1;road.shoulder=0.0;road.markings=false;road.sidewalkWidth=0.0
		else:
			road.erase("railTunnel")
			road.erase("railTunnels")
		if road.roadClass=="alley":
			road.shoulder=0.0
			road.markings=false
		return _commit(next)
	return false

func delete_entity(identity: String) -> bool:
	if not prop_at_id(identity).is_empty():return delete_prop(identity)
	for category in ["roads","regions","markers","races"]:
		for item in ([] if doc.get("customMap",false) or category=="races" else initial.get(category,[])):
			if str(item.id)==identity:
				last_error="Original roads, terrain and gameplay markers are protected. Move or reshape them instead."
				return false
		for index in doc.get(category,[]).size():
			if str(doc[category][index].id)!=identity:continue
			var next:=doc.duplicate(true)
			next[category].remove_at(index)
			# Roads are numbered consecutively for the production importer.
			if category=="roads":
				for i in next.roads.size():next.roads[i].id="road-%d"%i
			return _commit(next)
	return false

func region_at_id(identity: String) -> Dictionary:
	for region in doc.get("regions",[]):
		if str(region.id)==identity:return region
	return {}

func _valid_region_vertices(vertices: Array) -> bool:
	if vertices.size()<3 or vertices.size()>180:return false
	var polygon:=PackedVector2Array()
	for p in vertices:
		var at:=Vector2(float(p.x),float(p.y))
		if not _terrain_point_allowed(at):return false
		polygon.append(at)
	for i in polygon.size():
		if polygon[i].distance_to(polygon[(i+1)%polygon.size()])<.05:return false
	return not Geometry2D.triangulate_polygon(polygon).is_empty()

# Insert on the closed boundary, including its last-to-first edge.
func insert_region_point(identity: String, edge: int, position_m: Vector2) -> int:
	var next:=doc.duplicate(true)
	for region in next.regions:
		if str(region.id)!=identity:continue
		var count: int=region.points.size()
		if edge<0 or edge>=count or count>=180:
			last_error="Terrain supports 3 to 180 points.";return -1
		var a:=Vector2(region.points[edge].x,region.points[edge].y)
		var b:=Vector2(region.points[(edge+1)%count].x,region.points[(edge+1)%count].y)
		var at:=Geometry2D.get_closest_point_to_segment(position_m,a,b)
		region.points.insert(edge+1,{"x":at.x,"y":at.y})
		if not _valid_region_vertices(region.points):
			last_error="Choose an edge away from existing vertices.";return -1
		return edge+1 if _commit(next) else -1
	return -1

func move_region_point(identity: String,index: int,position_m: Vector2) -> bool:
	var next:=doc.duplicate(true)
	for region in next.regions:
		if str(region.id)!=identity:continue
		if index<0 or index>=region.points.size():return false
		region.points[index]={"x":position_m.x,"y":position_m.y}
		if not _valid_region_vertices(region.points):
			last_error="Terrain must remain a valid polygon within map limits.";return false
		return _commit(next)
	return false

func remove_region_point(identity: String,index: int) -> bool:
	var next:=doc.duplicate(true)
	for region in next.regions:
		if str(region.id)!=identity:continue
		if index<0 or index>=region.points.size() or region.points.size()<=3:
			last_error="Select a vertex; terrain must retain at least three points.";return false
		region.points.remove_at(index)
		if not _valid_region_vertices(region.points):
			last_error="Removing this vertex would invalidate the terrain.";return false
		return _commit(next)
	return false


func add_region(points_m: Array[Vector2], biome: String = "grass",barrier: bool=false,elevation_m: float=0) -> String:
	var clean: Array[Vector2]=[]
	for p in points_m:
		if clean.is_empty() or clean[-1].distance_to(p)>.05:clean.append(p)
	if clean.size()>2 and clean[0].distance_to(clean[-1])<.05:clean.pop_back()
	points_m=clean
	if points_m.size()<3 or biome not in ["grass","forest","city","beach",
			"rock","mountain","lake","desert","farmland","ocean","dirt","gravel","asphalt"]:
		last_error = "Terrain needs three points and a supported biome."
		return ""
	for p in points_m:
		if not _terrain_point_allowed(p):
			last_error = "Terrain point exceeds the supported 24 km overhang beyond the map."
			return ""
	if points_m.size()>180:
		last_error="Terrain supports at most 180 vertices."
		return ""
	var packed:=PackedVector2Array(points_m)
	if Geometry2D.triangulate_polygon(packed).is_empty():
		last_error="Terrain needs a simple, non-crossing polygon with real area."
		return ""
	var id := next_id("regions","region")
	var vertices: Array[Dictionary] = []
	for p in points_m:
		vertices.append({"x":p.x,"y":p.y})
	var draft: Dictionary = doc.duplicate(true)
	draft.regions.append({"id":id,"name":"Editor terrain",
		"biome":biome,"points":vertices,"elevation":elevation_m})
	if barrier:
		draft.regions[-1]["barrier"]=true;draft.regions[-1].name="Mountain barrier"
	return id if _commit(draft) else ""


## Create the complete linked contract in one undo transaction. No orphan
## markers are written while the user is still placing the objectives.
func _append_event_marker(draft: Dictionary,kind: String,point: Vector2,label: String,road_layer: int=0) -> String:
	var number:=0
	for marker in draft.markers:
		var suffix:=str(marker.id).trim_prefix("marker-")
		if str(marker.id).begins_with("marker-") and suffix.is_valid_int():number=maxi(number,int(suffix)+1)
	var id: String="marker-%d"%number
	draft.markers.append({"id":id,"name":label,"type":kind,"x":point.x,"y":point.y,"rotation":0.0,"properties":{"road_layer":road_layer} if road_layer!=0 else {}})
	return id

func create_event_contract(kind: String,contact_pos: Vector2,dropoff_pos: Vector2,robbery_pos: Vector2=Vector2.INF,contact_id: String="",extra_targets:Array[Vector2]=[], road_layers:Array=[]) -> Dictionary:
	if not ContractRules.valid_kind(kind) or not _in_bounds(contact_pos) or not _in_bounds(dropoff_pos) or (kind=="robbery" and not _in_bounds(robbery_pos)):
		last_error="Place each contract objective inside the map.";return {}
	if (kind!="robbery" and not extra_targets.is_empty()) or extra_targets.size()>=ContractRules.MAX_ROBBERY_TARGETS or extra_targets.any(func(point:Vector2)->bool:return not _in_bounds(point)):
		last_error="Invalid additional robbery locations.";return {}
	var draft:=doc.duplicate(true)
	if contact_id.is_empty():contact_id=_append_event_marker(draft,"contract_contact",contact_pos,"Contract Contact",int(road_layers[0]) if not road_layers.is_empty() else 0)
	var contact: Dictionary={}
	for marker in draft.markers:
		if str(marker.id)==contact_id:contact=marker;break
	if str(contact.get("type",""))!="contract_contact":
		last_error="Select a valid contract contact.";return {}
	var info: Dictionary=contact.get("properties",{})
	var offers: Array=info.get("offers",[])
	if offers.size()>=ContractRules.MAX_OFFERS:
		last_error="This contact already has eight contracts.";return {}
	var used: Dictionary={}
	for offer in offers:used[str(offer.id)]=true
	var number:=1
	while used.has("job_%d"%number):number+=1
	var offer:=ContractRules.configured_reward(kind,{})
	offer.merge({"id":"job_%d"%number,"title":kind.capitalize()+" Contract","kind":kind,"difficulty":"rookie","repeatable":true,"time_limit_seconds":int(ContractRules.TIME_LIMIT_SECONDS[kind]),"wanted_level":int(ContractRules.WANTED[kind]),"arrival_radius_m":12},true)
	offer.destination_marker_id=_append_event_marker(draft,"contract_dropoff",dropoff_pos,"Contract Drop-off",int(road_layers[-1]) if not road_layers.is_empty() else 0)
	if kind=="robbery":
		offer.robbery_marker_id=_append_event_marker(draft,"robbery_target",robbery_pos,"Robbery Location",int(road_layers[1]) if road_layers.size()>2 else 0)
		if not extra_targets.is_empty():
			var ids:Array[String]=[str(offer.robbery_marker_id)]
			for i in extra_targets.size():ids.append(_append_event_marker(draft,"robbery_target",extra_targets[i],"Robbery Location",int(road_layers[i+2]) if road_layers.size()>i+3 else 0))
			offer.robbery_marker_ids=ids
	offers.append(offer)
	info.offers=offers
	contact.properties=info
	var markers: Dictionary={}
	for marker in draft.markers:markers[str(marker.id)]=marker
	if not ContractRules.valid_contact(contact,markers):
		last_error="Contract objectives must have valid links within the map.";return {}
	if not _commit(draft):return {}
	return {"id":contact_id,"offer_id":str(offer.id),"title":str(offer.title),"detail":str(contact.name)+" / "+kind}

func place_contract_objective(contact_id: String,offer_id: String,kind: String,point: Vector2,road_layer: int=0) -> String:
	if not _in_bounds(point) or kind not in ["contract_dropoff","robbery_target"]:
		last_error="Place a valid objective inside the map.";return ""
	var draft:=doc.duplicate(true)
	var contact: Dictionary={}
	for marker in draft.markers:
		if str(marker.id)==contact_id:contact=marker;break
	var offer: Dictionary={}
	for job in contact.get("properties",{}).get("offers",[]):
		if str(job.id)==offer_id:offer=job;break
	if offer.is_empty() or (kind=="robbery_target" and str(offer.kind)!="robbery"):
		last_error="Select an appropriate contract first.";return ""
	var id:=_append_event_marker(draft,kind,point,"Robbery Location" if kind=="robbery_target" else "Contract Drop-off",road_layer)
	if kind=="contract_dropoff":offer.destination_marker_id=id
	else:
		var ids:=ContractRules.robbery_target_ids(offer)
		if ids.size()>=ContractRules.MAX_ROBBERY_TARGETS:
			last_error="Maximum 16 robbery locations.";return ""
		ids.append(id)
		offer.robbery_marker_id=ids[0]
		offer.robbery_marker_ids=ids
	var markers: Dictionary={}
	for marker in draft.markers:markers[str(marker.id)]=marker
	if not ContractRules.valid_contact(contact,markers):
		last_error="Invalid contract objective link. No marker was created.";return ""
	return id if _commit(draft) else ""

func add_marker(position_m: Vector2, marker_kind: String = "checkpoint", road_layer: int=0) -> String:
	if not _in_bounds(position_m) or marker_kind not in MarkerRules.TYPES:
		last_error = "Unsupported game marker or position."
		return ""
	var id := next_id("markers","marker")
	var draft: Dictionary = doc.duplicate(true)
	var info: Dictionary={}
	if marker_kind=="garage":
		var first: bool=not draft.markers.any(func(marker: Dictionary)->bool:return str(marker.get("type",""))=="garage")
		info={"garage_default":first,"garage_requires_purchase":not first,"garage_required_level":1,"garage_tier":"starter" if first else "street"}
		if not first:info.garage_price=25000
	if road_layer!=0 and marker_kind in ObjectiveLayer.MARKER_TYPES:info["road_layer"]=road_layer
	draft.markers.append({"id":id,"name":marker_kind.capitalize(),
		"type":marker_kind,"x":position_m.x,"y":position_m.y,
		"rotation":0.0,"properties":info})
	return id if _commit(draft) else ""


func marker_at_id(identity: String) -> Dictionary:
	for marker in doc.get("markers",[]):
		if str(marker.get("id",""))==identity:return marker
	return {}

## A linked marker edits the physical shop's stock. An unlinked marker can
## run its own storefront, using the same catalog and purchase rules.
func set_marker_dealer_stock(identity: String,ids: Array) -> bool:
	var point:=marker_at_id(identity)
	if point.is_empty() or str(point.get("type",""))!="dealership" or not MarkerRules.valid_inventory(ids):
		last_error="Select a dealership point and valid vehicle IDs.";return false
	for id in ids:
		if DealershipConfig.CATALOG.find_by_id(str(id)).is_empty():
			last_error="Unknown playable vehicle: "+str(id);return false
	var properties: Dictionary=point.get("properties",{}).duplicate(true)
	var dealer_id:=str(properties.get("dealer_id",""))
	if not dealer_id.is_empty():
		return update_dealership(dealer_id,{"inventory_mode":"manual","inventory":ids.duplicate()})
	properties["dealer_inventory"]=ids.duplicate()
	return update_marker(identity,{"properties":properties})

## Custom shape points are local metre offsets; edits must not move the
## marker itself or accept a self-intersecting activation boundary.
func move_marker_area_point(identity: String,index: int,world_m: Vector2) -> bool:
	var marker:=marker_at_id(identity)
	var info: Dictionary=marker.get("properties",{}).duplicate(true)
	if str(info.get("interaction_shape",""))!="custom" or not MarkerRules.valid_interaction_area(info):
		last_error="Select a valid custom marker area.";return false
	var points: Array=info.interaction_points
	if index<0 or index>=points.size():
		last_error="Select a marker boundary point.";return false
	var offset:=world_m-Vector2(float(marker.x),float(marker.y))
	points[index]=[offset.x,offset.y]
	if not MarkerRules.valid_interaction_area(info):
		last_error="Custom boundary must be a simple polygon with distinct points.";return false
	return update_marker(identity,{"properties":info})

func update_marker(identity: String,details: Dictionary) -> bool:
	var draft: Dictionary=doc.duplicate(true)
	for marker in draft.get("markers",[]):
		if str(marker.id)!=identity:continue
		for field in ["name","type","rotation","properties"]:
			if details.has(field):marker[field]=details[field]
		if _commit(draft):return true
		last_error="Invalid marker type, linked race/dealer, or duplicate player spawn."
		return false
	last_error="Select a placed game marker."
	return false

func source_road_id_for_runtime(index: int) -> String:
	# The importer shifts only legacy IDs at the source_count boundary;
	# IDs before the recorded basis are identical to runtime road indices.
	if index < 0 or index >= doc.roads.size():
		return ""
	var id := "road-%d" % index
	return id if not road_at_id(id).is_empty() else ""

func index_of_runtime_prop(runtime: Dictionary) -> String:
	# A generated item has NO stable editable identity. Refuse to move it,
	# even when its appearance resembles a sourced object.
	var authoring_id := str(runtime.get("authoring_id",""))
	return authoring_id if not prop_at_id(authoring_id).is_empty() else ""

func edit_entity(identity: String, values: Dictionary, destination: Vector2, point_index: int=-1) -> bool:
	# Compose the inspector's fields and connected-end movement into one undo step.
	var temporary=get_script().new();temporary.preview_only=true;temporary.doc=doc
	var category: String=""
	var item: Dictionary={}
	for collection in ["roads","regions","props","markers","races"]:
		for candidate in doc.get(collection,[]):
			if str(candidate.id)==identity:category=collection;item=candidate;break
		if not item.is_empty():break
	if item.is_empty():return false
	var center:=Vector2.ZERO
	if item.has("points"):
		for p in item.points:center+=Vector2(p.x,p.y)
		center/=item.points.size()
		if category=="roads":
			var circle:=RoadShapes.circle(item.points)
			if not circle.is_empty():center=circle.center
	else:center=Vector2(item.x,item.y)
	var ok:=false
	if category=="props":ok=temporary.move_prop(identity,destination,0)
	elif category=="roads" and point_index>=0:ok=temporary.move_road_point(identity,point_index,destination,0)
	elif category=="races" and point_index>=0:ok=temporary.move_race_point(identity,point_index,destination)
	else:ok=temporary.move_shape(category,identity,destination-center,0)
	if not ok:last_error=temporary.last_error;return false
	# Every move above creates a detached deep-copy draft and validates
	# it before assigning temporary.doc. Add inspector values to that
	# independent snapshot; the final authoritative _commit validates again.
	var next: Dictionary=temporary.doc
	for target in next[category]:
		if str(target.id)!=identity:continue
		if values.has("name"):target.name=str(values.name).strip_edges().left(120)
		if category=="props":
			if values.has("rotation"):target.rotation=float(values.rotation)
			if values.has("roadFacing"):target["roadFacing"]=bool(values.roadFacing)
			if values.has("buildingSnap"):target["buildingSnap"]=bool(values.buildingSnap)
			if values.has("collisionEnabled"):target["collisionEnabled"]=bool(values.collisionEnabled)
			if values.has("roadLayer"):
				if int(values.roadLayer)==0:target.erase("roadLayer")
				else:target["roadLayer"]=int(values.roadLayer)
			if values.has("roadFront"):target["roadFront"]=int(values.roadFront)
			if values.has("scale"):target.scale=clampf(float(values.scale),.2,5.0)
			for axis in ["scaleX","scaleY"]:
				if values.has(axis):target[axis]=clampf(float(values[axis]),.2,5.0)
		if category=="regions" and values.has("biome"):target.biome=str(values.biome)
		if category=="regions":
			if values.has("elevation"):target.elevation=clampf(float(values.elevation),0,2000)
			if values.has("barrier"):
				if bool(values.barrier) and str(target.biome) in ["mountain","rock"]:target["barrier"]=true
				else:target.erase("barrier")
		break
	return _commit(next)

## Bulk edits are atomic and restricted to explicit fields. Mixed selections
## edit only the chosen category; incompatible values reject the whole edit.
func bulk_properties(ids: Array[String],category: String,patch: Dictionary) -> bool:
	if ids.is_empty() or patch.is_empty() or category not in ["roads","props","regions"]:return false
	var allowed: Array={"roads":["roadClass","surface","width","lanes","elevation","markings"],"props":["rotation","scale","scaleX","scaleY","roadFacing","buildingSnap"],"regions":["biome","elevation","barrier"]}[category]
	for key in patch:
		if key not in allowed:
			last_error="Unsupported bulk property."
			return false
	var next:=doc.duplicate(true)
	var count:=0
	for entry in next[category]:
		if str(entry.id) not in ids or bool(entry.get("hidden",false)):continue
		count+=1
		for key in patch:entry[key]=patch[key]
		if category=="roads":
			if str(entry.roadClass) not in ["city","highway","country","mountain","service","street","track","alley","onramp","railway"] or str(entry.surface) not in ["asphalt","concrete","gravel","dirt","track","sand"] or float(entry.width)<6 or float(entry.width)>160 or int(entry.lanes)<1 or int(entry.lanes)>6:
				last_error="Invalid road type, surface, width or lanes."
				return false
			if entry.roadClass=="onramp":
				entry.lanes=clampi(int(entry.get("lanes",1)),1,2);entry.surface="asphalt";entry.markings=true
			if entry.roadClass=="alley":
				entry.shoulder=0.0;entry.markings=false
			if patch.has("elevation"):
				last_error=Elevation.authoring_error(entry)
				if not last_error.is_empty():return false
				if int(entry.elevation.start_layer)==0 and int(entry.elevation.end_layer)==0 and not entry.elevation.has("point_layers"):entry.erase("elevation")
		elif category=="props":
			if str(entry.get("type","")) in ["sidewalk","guardrail"] and (patch.has("scale") or patch.has("scaleX") or patch.has("scaleY") or patch.has("rotation")):
				last_error="Path scenery requires its dedicated geometry tools."
				return false
			for key in ["scale","scaleX","scaleY"]:
				if patch.has(key) and (not is_finite(float(patch[key])) or float(patch[key])<.2 or float(patch[key])>5.0):
					last_error="Asset scale must be between 0.2 and 5."
					return false
		elif category=="regions" and str(entry.get("biome","")) not in ["mountain","rock"]:
			entry.erase("barrier")
	if count==0:
		last_error="No selected objects match this category."
		return false
	return _commit(next)


func set_named_layers(layers: Array) -> bool:
	if not doc.get("customMap",false) or not Workspace.valid_layers(layers):return false
	var next:=doc.duplicate(true)
	next.editorLayers=layers.duplicate(true)
	return _commit(next)

func resize_custom_world(width: int,height: int) -> bool:
	var next:=Workspace.resize(doc,width,height)
	if next.is_empty():last_error="Invalid custom map size.";return false
	# Do not silently delete or clip roads, races, or linked gameplay entities.
	if not _valid_source(next):
		last_error="Resize would exclude existing geometry or gameplay markers. Move or delete them first.";return false
	return _commit(next)

func restore_snapshot(snapshot: Dictionary) -> bool:
	if not bool(snapshot.get("customMap",false)) or not bool(doc.get("customMap",false)):return false
	return _commit(snapshot.duplicate(true))

## Keep the original project asset as the authoritative size and collider.
func replace_facade(ids:Array[String],entry:Dictionary) -> bool:
	if ids.is_empty():return false
	var next:=doc.duplicate(true)
	var count:=0
	var path:=str(entry.get("path",""))
	var kind:=str(entry.get("kind",""))
	if not entry.is_empty():
		var building:=kind in ["house","building","warehouse","garage","gas_station"] and (path.begins_with("Map Building Assets/Buildings/Breakwater/") or path.begins_with("Map Building Assets/Buildings/Skyline/"))
		var cargo:=kind=="industrial_prop" and path.begins_with("Map Building Assets/Industrial Cargo/Skyline/")
		if not (building or cargo) or preload("res://scripts/world/coast_art.gd").standalone_path(path).is_empty():
			last_error="Choose matching Breakwater or Skyline artwork."
			return false
	for prop in next.props:
		if str(prop.id) not in ids:continue
		if prop.has("replaces") or not prop.has("assetPath") or (not entry.is_empty() and str(prop.type)!=kind):
			last_error="Select ordinary project assets of the same type."
			return false
		count+=1
		if entry.is_empty():prop.erase("facadePath")
		else:prop.facadePath=path
	if count!=ids.size():last_error="Select the buildings again.";return false
	return _commit(next)

func replace_assets(ids: Array[String],entry: Dictionary) -> bool:
	if ids.is_empty():return false
	var next:=doc.duplicate(true)
	var count:=0
	var kind:=str(entry.get("kind",""))
	for prop in next.props:
		if str(prop.id) not in ids:continue
		if prop.has("replaces") or str(prop.get("type","")) in ["sidewalk","guardrail"]:
			last_error="Select ordinary authored scenery, not adopted or path assets.";return false
		count+=1
		for key in ["facadePath","assetPath","assetSize","assetRegion","assetCollision","roadFront","roadFacing"]:prop.erase(key)
		if bool(entry.get("project",false)):
			var path:=str(entry.get("path",""))
			var resolved:=preload("res://scripts/world/coast_art.gd").standalone_path(path)
			if resolved.is_empty():
				last_error="Project asset missing or ambiguous: "+path;return false
			path=resolved.trim_prefix("res://assets/")
			var size: Array=entry.get("world_size",[])
			if size.size()!=2:size=[22.0,29.0] if kind in ["building","warehouse"] else [12.0,17.0]
			prop.type=kind;prop.assetId="project-"+path.sha256_text().substr(0,24)
			prop.assetPath=path;prop.assetSize=size.duplicate();prop.assetCollision="solid" if str(entry.get("kind",""))=="decorative_vehicle" else str(entry.get("collision","solid"))
		else:
			if not ART.has(kind):last_error="Select a supported asset.";return false
			prop.type=ART[kind].type;prop.assetId=ART[kind].assetId
		prop.name=str(entry.get("name",kind))
	if count!=ids.size():last_error="Select only scenery objects for asset replacement.";return false
	return _commit(next)

## Height-field edits remain a single normal undo step.
func set_terrain_height(field: Dictionary) -> bool:
	if not HeightField.valid(field):
		last_error="Invalid custom terrain height field.";return false
	var next:=doc.duplicate(true)
	next.terrainHeight=field.duplicate(true)
	return _commit(next)

## Commit an externally generated, validated source plan in one history step.
func apply_construction(plan: Dictionary) -> Array[String]:
	var ids: Array[String]=[]
	if plan.has("error"):last_error=str(plan.error);return ids
	var roads: Array=plan.get("roads",[])
	var props: Array=plan.get("props",[])
	var regions: Array=plan.get("regions",[])
	var markers: Array=plan.get("markers",[])
	var dealers: Array=plan.get("dealerships",[])
	var field: Dictionary=plan.get("terrainHeight",{})
	if roads.is_empty() and props.is_empty() and regions.is_empty() and markers.is_empty() and field.is_empty():last_error="Nothing fits in the selected area.";return ids
	if doc.roads.size()+roads.size()>road_limit() or doc.props.size()+props.size()>prop_limit() or doc.regions.size()+regions.size()>220 or doc.markers.size()+markers.size()>400:
		last_error="Construction exceeds map capacity.";return ids
	if not roads.is_empty() and unlocked_road_layer not in [0,99]:
		last_error="Unlock ground roads before generating streets.";return ids
	var next:=doc.duplicate(true)
	for road in roads:
		next.roads.append(road.duplicate(true));ids.append(str(road.id))
	var number:=int(next_id("props","prop").trim_prefix("prop-"))
	for prop in props:
		var item: Dictionary=prop.duplicate(true)
		item.id="prop-%d"%number;number+=1
		next.props.append(item);ids.append(str(item.id))
	var region_number:=int(next_id("regions","region").trim_prefix("region-"))
	for region in regions:
		var item: Dictionary=region.duplicate(true)
		item.id="region-%d"%region_number;region_number+=1
		next.regions.append(item);ids.append(str(item.id))
	for marker in markers:
		next.markers.append(marker.duplicate(true));ids.append(str(marker.id))
	if not field.is_empty():next.terrainHeight=field.duplicate(true)
	if not dealers.is_empty():
		if not next.has("dealerships"):next.dealerships=[]
		for dealer in dealers:next.dealerships.append(dealer.duplicate(true))
	if not _commit(next):return []
	return ids

## Align or distribute ordinary scenery centres. Road and path geometry is
## not moved implicitly, protecting shared junctions and continuous rails.
func arrange_props(ids: Array[String],mode: String,axis: int) -> bool:
	if axis not in [0,1] or mode not in ["align","distribute"]:return false
	var next:=doc.duplicate(true)
	var selected: Array[Dictionary]=[]
	var key: String="x" if axis==0 else "y"
	for prop in next.props:
		if str(prop.id) not in ids or bool(prop.get("hidden",false)):continue
		if str(prop.get("type","")) in ["sidewalk","guardrail"]:
			last_error="Select ordinary scenery rather than path objects."
			return false
		selected.append(prop)
	if selected.size()!=ids.size() or selected.size()<(3 if mode=="distribute" else 2):
		last_error="Select at least %d ordinary scenery objects."%(3 if mode=="distribute" else 2)
		return false
	selected.sort_custom(func(a: Dictionary,b: Dictionary)->bool:return float(a[key])<float(b[key]))
	var first:=float(selected[0][key])
	var last:=float(selected[-1][key])
	var mean:=0.0
	for item in selected:mean+=float(item[key])
	mean/=selected.size()
	for i in selected.size():
		selected[i][key]=mean if mode=="align" else lerpf(first,last,float(i)/float(selected.size()-1))
	return _commit(next)

## Internal reusable clipboard, independent of the source map. Do not copy
## gameplay IDs or adopted-world replacement links across maps.
func copy_group(ids: Array[String]) -> Dictionary:
	var entries: Array[Dictionary]=[]
	var assets: Array=[]
	var total:=Vector2.ZERO
	var n:=0
	for category in ["roads","regions","props"]:
		for item in doc[category]:
			if str(item.id) not in ids or bool(item.get("hidden",false)):continue
			var copy: Dictionary=item.duplicate(true)
			copy.erase("replaces");copy.erase("hidden")
			entries.append({"category":category,"item":copy})
			if copy.has("points"):
				for p in copy.points:total+=Vector2(p.x,p.y);n+=1
			else:
				total+=Vector2(copy.x,copy.y);n+=1
			var asset_id:=str(copy.get("assetId",""))
			for asset in doc.get("assets",[]):
				if str(asset.get("id",""))==asset_id and not assets.has(asset):assets.append(asset.duplicate(true))
	if entries.is_empty() or entries.size()!=ids.size():
		last_error="Copy only editable roads, terrain regions and scenery; gameplay IDs must be authored separately."
		return {}
	return {"entries":entries,"assets":assets,"origin":total/maxi(1,n)}

func paste_group(group: Dictionary,at: Vector2) -> Array[String]:
	var ids: Array[String]=[]
	if group.is_empty() or not at.is_finite():return ids
	var next:=doc.duplicate(true)
	var delta: Vector2=at-Vector2(group.origin)
	for asset in group.get("assets",[]):
		var found:=false
		for existing in next.assets:
			if str(existing.id)!=str(asset.id):continue
			if existing!=asset:
				last_error="Clipboard asset ID conflicts with this map."
				return []
			found=true
		if not found:next.assets.append(asset.duplicate(true))
	var counters: Dictionary={}
	for category in ["roads","regions","props"]:
		var prefix: String={"roads":"road","regions":"region","props":"prop"}[category]
		counters[category]=int(next_id(category,prefix).trim_prefix(prefix+"-"))
	for record in group.entries:
		var category: String=record.category
		var target: Dictionary=record.item.duplicate(true)
		var prefix: String={"roads":"road","regions":"region","props":"prop"}[category]
		target.id=prefix+"-"+str(counters[category])
		counters[category]+=1
		target.name=(str(target.get("name",prefix))+" copy").left(120)
		if category=="props" and str(target.get("type","")) in ["sidewalk","guardrail"]:
			var moved: Array[Vector2]=[]
			for point in Sidewalks.world_points(target):moved.append(point+delta)
			Sidewalks.write_world_points(target,moved)
		elif target.has("points"):
			for p in target.points:p.x=float(p.x)+delta.x;p.y=float(p.y)+delta.y
		else:
			target.x=float(target.x)+delta.x;target.y=float(target.y)+delta.y
		next[category].append(target);ids.append(str(target.id))
	if not _commit(next):return []
	return ids


## Apply group edits as one validated source mutation and one undo step.
func batch_entities(ids: Array[String], delta: Vector2, operation: String) -> Array[String]:
	var result: Array[String]=[]
	if ids.is_empty() or not delta.is_finite() or operation not in ["move","duplicate","delete"]:
		last_error="Invalid group selection or operation."
		return result
	var chosen: Dictionary={}
	for id in ids:chosen[id]=true
	var next: Dictionary=doc.duplicate(true)
	var found: Dictionary={}
	for category in ["props","markers","regions","roads"]:
		for entity in next.get(category,[]):
			var id:=str(entity.get("id",""))
			if not chosen.has(id):continue
			if bool(entity.get("hidden",false)):
				last_error="Hidden objects cannot be edited."
				return []
			if operation=="duplicate" and category=="markers" and str(entity.get("type","")) not in ["checkpoint","race_start","finish","traffic_spawn"]:
				last_error="This gameplay marker cannot be duplicated."
				return []
			found[id]=true
	if found.size()!=chosen.size():
		last_error="Some selected objects no longer exist."
		return []
	for category in ["props","markers","regions","roads"]:
		var entries: Array=next[category]
		var additions: Array=[]
		var prefix: String={"props":"prop","markers":"marker","regions":"region","roads":"road"}[category]
		var counter:=0
		for entry in entries:
			var name:=str(entry.get("id",""))
			if name.begins_with(prefix+"-") and name.trim_prefix(prefix+"-").is_valid_int():
				counter=maxi(counter,int(name.trim_prefix(prefix+"-"))+1)
		for entry in entries:
			var id:=str(entry.get("id",""))
			if not chosen.has(id):continue
			if operation=="delete":
				if entry.has("replaces"):entry.hidden=true
				continue
			var target: Dictionary=entry
			if operation=="duplicate":
				target=entry.duplicate(true)
				target.id=prefix+"-"+str(counter)
				counter+=1
				target.name=str(entry.get("name",prefix))+" copy"
				target.erase("replaces")
				target.erase("hidden")
				additions.append(target)
				result.append(str(target.id))
			else:
				result.append(id)
			if category=="props" and str(target.get("type","")) in ["sidewalk","guardrail"]:
				var points: Array[Vector2]=Sidewalks.world_points(target)
				var translated: Array[Vector2]=[]
				for point in points:translated.append(point+delta)
				Sidewalks.write_world_points(target,translated)
			elif target.has("points"):
				for point in target.points:
					point.x=float(point.x)+delta.x
					point.y=float(point.y)+delta.y
			else:
				target.x=float(target.x)+delta.x
				target.y=float(target.y)+delta.y
		if operation=="delete":
			var kept: Array=[]
			for entry in entries:
				if chosen.has(str(entry.get("id",""))) and not entry.has("replaces"):continue
				kept.append(entry)
			next[category]=kept
		elif operation=="duplicate":
			for item in additions:next[category].append(item)
	if operation=="move":_follow_road_geometry(next)
	if not _commit(next):
		return []
	return result


## Copy a race on its original road alignment or a contact offer with
## independently editable objective markers. One undo removes the whole copy.
func duplicate_event(identity: String,offer_id: String="") -> Dictionary:
	var draft: Dictionary=doc.duplicate(true)
	var race: Dictionary=race_at_id(identity)
	if not race.is_empty():
		var copy: Dictionary=race.duplicate(true)
		copy.id=next_id("races","race")
		copy.name=(str(race.name)+" copy").left(120)
		draft.races.append(copy)
		if not _commit(draft):return {}
		return {"id":str(copy.id),"offer_id":"","title":str(copy.name),"detail":str(copy.mode)}
	var contact: Dictionary={}
	for marker in draft.markers:
		if str(marker.id)==identity:contact=marker;break
	if str(contact.get("type",""))!="contract_contact":
		last_error="Select an individual contract from a contact.";return {}
	var offers: Array=contact.get("properties",{}).get("offers",[])
	if offers.size()>=ContractRules.MAX_OFFERS:
		last_error="Contact has reached its contract limit.";return {}
	var original: Dictionary={}
	var used: Dictionary={}
	for offer in offers:
		used[str(offer.id)]=true
		if str(offer.id)==offer_id:original=offer
	if original.is_empty():return {}
	var copy: Dictionary=original.duplicate(true)
	var number:=1
	while used.has("job_%d"%number):number+=1
	copy.id="job_%d"%number
	copy.title=(str(original.title)+" copy").left(80)
	var destination: Dictionary=marker_at_id(str(original.get("destination_marker_id","")))
	if destination.is_empty():return {}
	copy.destination_marker_id=_copy_event_objective(draft,destination)
	if str(copy.kind)=="robbery":
		var ids: Array[String]=[]
		for id in ContractRules.robbery_target_ids(original):
			var target: Dictionary=marker_at_id(id)
			if target.is_empty():return {}
			ids.append(_copy_event_objective(draft,target))
		if ids.is_empty():return {}
		copy.robbery_marker_id=ids[0]
		if ids.size()>1 or original.has("robbery_marker_ids"):copy.robbery_marker_ids=ids
	offers.append(copy)
	contact.properties.offers=offers
	if not _commit(draft):return {}
	return {"id":identity,"offer_id":str(copy.id),"title":str(copy.title),"detail":str(contact.name)+" / "+str(copy.kind)}

func _copy_event_objective(draft: Dictionary,marker: Dictionary) -> String:
	var id:=_append_event_marker(draft,str(marker.type),Vector2(float(marker.x),float(marker.y)),(str(marker.name)+" copy").left(120))
	var clone: Dictionary=marker.duplicate(true)
	clone.id=id;clone.name=(str(marker.name)+" copy").left(120)
	clone.erase("hidden");clone.erase("replaces")
	draft.markers[-1]=clone
	return id

func duplicate_entity(identity: String) -> String:
	for category in ["roads","regions","props","markers","races"]:
		for item in doc.get(category,[]):
			if str(item.id)!=identity or bool(item.get("hidden",false)):continue
			if category=="markers" and str(item.get("type","")) not in ["checkpoint","race_start","finish","traffic_spawn"]:
				last_error="This gameplay marker cannot be duplicated.";return ""
			var copy: Dictionary=item.duplicate(true)
			var prefix: String={"roads":"road","regions":"region","props":"prop","markers":"marker","races":"race"}[category]
			var id:=next_id(category,prefix)
			copy.id=id;copy.name=str(item.get("name",prefix))+" copy"
			copy.erase("replaces");copy.erase("hidden")
			if copy.has("points"):
				for p in copy.points:p.x=float(p.x)+12;p.y=float(p.y)+12
				if category=="races":
					shift_race_grid(copy,Vector2(12,12))
					if copy.has("signup"):copy.signup.x=float(copy.signup.x)+12;copy.signup.y=float(copy.signup.y)+12
			else:copy.x=float(copy.x)+12;copy.y=float(copy.y)+12
			var next:=doc.duplicate(true);next[category].append(copy)
			return id if _commit(next) else ""
	return ""

func remove_road_point(identity: String,index: int) -> bool:
	var next:=doc.duplicate(true)
	for road in next.roads:
		if str(road.id)!=identity:continue
		if index<0 or index>=road.points.size() or road.points.size()<=2:
			last_error="A road needs two points. Add a point before removing one.";return false
		road.points.remove_at(index)
		if road.get("elevation",{}).get("auto_ramps",false):
			if road.points.size()<3:
				last_error="Reset the road structure before removing its last interior point."
				return false
			road.elevation=Elevation.auto_grade_profile(road.points,int(road.elevation.point_layers[1]))
			return _commit(next)
		if road.get("elevation",{}).has("point_layers"):
			var values: Array=road.elevation.point_layers
			values.remove_at(index)
			road.elevation.start_layer=values[0];road.elevation.end_layer=values[-1]
		return _commit(next)
	return false

func split_road(identity: String,index: int) -> String:
	var next:=doc.duplicate(true)
	for road in next.roads:
		if str(road.id)!=identity:continue
		if road.has("autoGuardrails") and index!=0 and index!=road.points.size()-1:
			last_error="Remove road-linked guardrails before splitting, then set ranges on the new roads.";return ""
		if road.has("jump") and index!=0 and index!=road.points.size()-1:
			last_error="Remove the jump before splitting its road."
			return ""
		if index==0 or index==road.points.size()-1:
			road["independentEnds"]=true
			return identity if _commit(next) else ""
		if road.has("junctionStart") or road.has("junctionEnd") or str(road.get("roadClass",""))=="onramp":
			last_error="Reset connection modes to Automatic and use a regular road type before splitting."
			return ""
		if road.get("elevation",{}).has("point_layers") or Elevation.endpoint_layer(road,true)!=Elevation.endpoint_layer(road,false):
			last_error="Clear individual point elevations or set a flat layer before splitting it."
			return ""
		if road.points.size()==2:
			var a: Dictionary=road.points[0];var b: Dictionary=road.points[1]
			road.points.insert(1,{"x":(float(a.x)+float(b.x))*.5,"y":(float(a.y)+float(b.y))*.5});index=1
		if index<=0 or index>=road.points.size()-1:index=road.points.size()/2
		var second: Dictionary=road.duplicate(true)
		var id:=next_id("roads","road")
		second.id=id;second.name=str(road.name)+" (2)"
		second["independentEnds"]=true;road["independentEnds"]=true
		second.points=road.points.slice(index)
		road.points=road.points.slice(0,index+1)
		next.roads.append(second)
		return id if _commit(next) else ""
	return ""

func reconnect_endpoint(identity: String,index: int,radius: float=12.0) -> bool:
	var target:=road_at_id(identity)
	if target.is_empty() or index not in [0,target.points.size()-1]:
		last_error="Select the first or last road point to reconnect.";return false
	var at:=Vector2(target.points[index].x,target.points[index].y)
	var best:=radius+.001
	var candidates: Array[Dictionary]=[]
	var layer := Elevation.endpoint_layer(target,index==0)
	for road in doc.roads:
		if str(road.id)==identity or not _same_network(target,road):continue
		for end in [0,road.points.size()-1]:
			if Elevation.endpoint_layer(road,end==0)!=layer:continue
			var p:=Vector2(road.points[end].x,road.points[end].y)
			var distance:=at.distance_to(p)
			if distance>radius:continue
			if distance<best-.05:best=distance;candidates.clear()
			if absf(distance-best)<=.05:candidates.append({"id":str(road.id),"p":p})
	if candidates.is_empty():
		return connect_road_interior(identity,index,at,radius)
	var destination: Vector2=candidates[0].p
	for candidate in candidates:
		if destination.distance_to(candidate.p)>.05:
			last_error="Two different endpoints are equally close. Move nearer the intended one.";return false
	var next:=doc.duplicate(true)
	for road in next.roads:
		if str(road.id)==identity:
			road.points[index]={"x":destination.x,"y":destination.y};road.erase("independentEnds")
		for candidate in candidates:
			if str(road.id)==candidate.id:road.erase("independentEnds")
	return _commit(next)

func connect_road_interior(identity: String,index: int,at: Vector2,radius: float=12.0) -> bool:
	var target:=road_at_id(identity)
	var best:=radius;var hit: Dictionary={}
	for road in doc.roads:
		if str(road.id)==identity or not _same_network(target,road):continue
		var layer := Elevation.endpoint_layer(target,index==0)
		if Elevation.endpoint_layer(road,true)!=layer or Elevation.endpoint_layer(road,false)!=layer:continue
		var path:=road_path(road)
		var circle:=RoadShapes.circle(road.points)
		if not circle.is_empty():
			var p:=RoadShapes.closest_on_circle(circle,at)
			if at.distance_to(p)<best:
				var angle: float=(p-Vector2(circle.center)).angle()
				var phase: float=(RoadShapes.point(road.points[0])-Vector2(circle.center)).angle()
				var station:=fposmod(float(circle.direction)*(angle-phase),TAU)
				var insert_at: int=road.points.size()-1
				for i in range(1,road.points.size()-1):
					var next_angle: float=(RoadShapes.point(road.points[i])-Vector2(circle.center)).angle()
					if fposmod(float(circle.direction)*(next_angle-phase),TAU)>station:insert_at=i;break
				best=at.distance_to(p);hit={"id":str(road.id),"p":p,"span":insert_at}
			continue
		var span:=1
		var boundary:=clampi(ceili(Vector2(road.points[0].x,road.points[0].y).distance_to(Vector2(road.points[1].x,road.points[1].y))/6.0),2,160)
		for i in range(1,path.size()):
			while i>boundary and span<road.points.size()-1:
				span+=1
				boundary+=clampi(ceili(Vector2(road.points[span-1].x,road.points[span-1].y).distance_to(Vector2(road.points[span].x,road.points[span].y))/6.0),2,160)
			var p:=Geometry2D.get_closest_point_to_segment(at,path[i-1],path[i])
			var distance:=at.distance_to(p)
			if distance<best:best=distance;hit={"id":str(road.id),"p":p,"span":span}
	if hit.is_empty():last_error="No compatible road within reach. Move the endpoint closer to a road.";return false
	var destination: Vector2=hit.p
	var next:=doc.duplicate(true)
	for road in next.roads:
		if str(road.id)==str(hit.id):
			var anchor:=-1
			for i in road.points.size():
				var p:=Vector2(road.points[i].x,road.points[i].y)
				if p.distance_to(destination)<.5:anchor=i;destination=p;break
			if anchor<0:
				if road.points.size()>=100:last_error="Target road has reached its control-point limit.";return false
				road.points.insert(int(hit.span),{"x":destination.x,"y":destination.y})
			road.erase("independentEnds")
	for road in next.roads:
		if str(road.id)==identity:road.points[index]={"x":destination.x,"y":destination.y};road.erase("independentEnds")
	return _commit(next)

func set_gameplay_controls(category: String,records: Array) -> bool:
	if category not in ["gameplayZones","junctionControls"]:return false
	var next: Dictionary=doc.duplicate(true)
	next[category]=records.duplicate(true)
	return _commit(next)
