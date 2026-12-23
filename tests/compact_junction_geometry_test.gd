extends SceneTree
const Widths=preload("res://scripts/world/road_width_adaptation.gd")
const Corners=preload("res://scripts/world/junction_corner_geometry.gd")
const Preview=preload("res://scripts/dev/native_traffic_preview.gd")
const Network=preload("res://scripts/world/traffic_network.gd")
var failures: Array[String]=[]

func _initialize() -> void:call_deferred("run")

func check(label: String,valid: bool,detail: Variant="") -> void:
	print("%s %s %s"%["PASS" if valid else "FAIL",label,detail])
	if not valid:failures.append(label)

func points(raw: Array) -> PackedVector2Array:
	var output:=PackedVector2Array()
	for p in raw:output.append(Vector2(p[0],p[1]))
	return output

func run() -> void:
	# This immutable publication is a real authored network, not a renamed
	# synthetic sample. Exercise exactly the same migration as the game.
	var data: Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://worlds/published/world-8cc1cb9d88a1457b9b53.world.json"))
	Widths.adapt(data)
	var before:=data.duplicate(true)
	var stats:=Corners.repair_world(data)
	check("real authored junctions compact and exact acute ribbons",stats.repaired==29 and stats.retained==0 and stats.track_unions==2 and stats.alley_unions==4,stats)
	check("road alignments, widths, lane gaps and IDs unchanged",before.roads==data.roads and before.segments==data.segments)
	var preserved:=true
	var triangulated:=true
	for i in data.junctions.size():
		var old: Dictionary=before.junctions[i]
		var j: Dictionary=data.junctions[i]
		for key in ["p","radius","roads","approaches","kind"]:
			preserved=preserved and old.get(key)==j.get(key)
		if j.get("corner_geometry_version",0)==1:
			triangulated=triangulated and not Geometry2D.triangulate_polygon(points(j.polygon)).is_empty()
	check("no control mouth or topology mutation",preserved)
	check("all new outlines valid for real surface triangulation",triangulated)
	var first:=Network.new()
	first.build(before)
	var next:=Network.new()
	next.build(data)
	check("legal traffic connectors not reduced",next.rejected_connector_count<=first.rejected_connector_count and next.edges.size()>=first.edges.size(),[first.edges.size(),next.edges.size(),first.rejected_connector_count,next.rejected_connector_count])
	var snapshot:=data.duplicate(true)
	var again:=Corners.repair_world(data)
	check("repeat repair is idempotent",again.repaired==0 and data==snapshot,again)
	var doc: Array=[]
	doc.append({"id":"main","name":"Main","roadClass":"city","surface":"asphalt","width":14,"lanes":2,"smooth":false,"points":[{"x":100,"y":300},{"x":500,"y":300}]})
	doc.append({"id":"branch","name":"Branch","roadClass":"city","surface":"asphalt","width":8,"lanes":2,"smooth":false,"points":[{"x":300,"y":300},{"x":300,"y":500}]})
	var draft:=Preview.build_data({"roads":[]},doc,[])
	var compact: Dictionary=draft.junctions[0] if draft.junctions.size()==1 else {}
	check("native editor uses same compact shape",compact.get("corner_geometry_version",0)==1 and compact.approaches.size()==3)
	print("COMPACT JUNCTION GEOMETRY: %s"%["PASS" if failures.is_empty() else "FAIL"])
	quit(0 if failures.is_empty() else 1)
