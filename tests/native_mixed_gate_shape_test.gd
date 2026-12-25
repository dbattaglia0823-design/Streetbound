extends SceneTree
## Verify exact same-XY custom gates on two real, separately verified levels.
const Mixed=preload("res://scripts/world/mixed_grade_race.gd")
const Shape=preload("res://scripts/world/race_gate_shape.gd")
class FixtureWorld extends MorrowCoast:
	var fixture:Dictionary
	func _ready()->void:_initialize_archive(fixture,true,false)
var failures:=0
func _initialize()->void:call_deferred("run")
func check(label:String,valid:bool)->bool:
	print("PASS " if valid else "FAIL ",label)
	if not valid:failures+=1
	return valid
func run()->void:
	var args:=OS.get_cmdline_user_args()
	if args.size()!=1:quit(1);return
	var data:Variant=JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	if not data is Dictionary:quit(1);return
	var world:=FixtureWorld.new();world.fixture=data;world.editor_render_only=true;root.add_child(world)
	var definition:Dictionary=data.editor_races[0].duplicate(true)
	var legacy:=Mixed.build(definition,world)
	if not check("legacy_mixed_track_valid",not legacy.is_empty()):quit(1);return
	# Explicit same coordinates at ground and bridge, but orthogonal narrow
	# gates. Each actual legal path must intersect its own ordered polygon.
	for i in [2,18]:
		var point:Dictionary=definition.points[i]
		var direction:=Shape.forward_for(definition.points,i,true)
		var axis:=direction.orthogonal()
		var offsets:Array=[]
		for v in [-direction*.5-axis*.8,direction*.5-axis*.8,direction*.5+axis*.8,-direction*.5+axis*.8]:offsets.append([v.x,v.y])
		point.shape=offsets
	var custom:=Mixed.build(definition,world)
	if not check("narrow_custom_mixed_track_valid",not custom.is_empty()):quit(1);return
	var path:PackedVector2Array=custom.navigation.points_m
	for index in [2,18]:
		var gate:Dictionary=custom.gates[index-1]
		var point:Dictionary=definition.points[index]
		var hit:=false
		for j in range(1,path.size()):
			if absf(float(custom.navigation.stations_m[j])-float(gate.station))>18:continue
			if Shape.crosses(point,path[j-1],path[j],gate.forward):hit=true;break
		check("ordered_actual_polygon_contact_layer_%d"%int(gate.road_layer),hit and int(gate.road_layer)==int(point.get("road_layer",0)) and gate.road_id>=0)
	check("unchanged_gate_count_and_grade_order",custom.gates.size()==legacy.gates.size() and custom.gates.map(func(g):return g.road_layer)==legacy.gates.map(func(g):return g.road_layer))
	world.queue_free();await process_frame
	print("MIXED CUSTOM GATE SHAPES: ","PASS" if failures==0 else "FAIL")
	quit(0 if failures==0 else 1)
