extends SceneTree
const Snap=preload("res://scripts/dev/building_snap.gd")
const Fit=preload("res://scripts/dev/building_selection_footprint.gd")
const Folder="Map Building Assets/Buildings/City Buildings/"
var failures:=0
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,str(detail)])
	if not ok:failures+=1
func center(p:Dictionary)->Vector2:return Vector2(p.x,p.y)
func bounds(e,p:Dictionary)->Rect2:
	return Fit.collision_rect(e.gizmos._prop_texture(p),e.gizmos._prop_size(p)/20.0,str(p.type),str(p.assetPath))
func run()->void:
	OS.set_environment("STREETBOUND_MAP_LIBRARY","user://attached-fixture-%d"%Time.get_ticks_usec())
	OS.set_environment("STREETBOUND_EDITOR_RECOVERY_PATH","user://attached-recovery-%d.json"%Time.get_ticks_usec())
	var active:=FileAccess.get_sha256("res://worlds/active-world.json")
	var scene:Node=load("res://scenes/world_editor.tscn").instantiate()
	root.add_child(scene)
	for i in 8:await process_frame
	var e=scene.native_world_editor
	e.map_switcher.map_name.text="Attached building fixture"
	e.map_switcher.width.value=1200;e.map_switcher.height.value=1000
	e.map_switcher.create_map(e)
	check("native_editor_blank_map",e.map_switcher.custom)
	var first:String=e.authoring.add_project_prop(Folder+"ConnectedBuilding1.png","building",Vector2(300.3,400.6),Vector2(22,22))
	var next:String=e.authoring.add_project_prop(Folder+"ConnectedBuilding4.png","building",Vector2(500,400),Vector2(25,22))
	e.authoring.edit_entity(first,{"rotation":33.0},Vector2(300.3,400.6))
	e.authoring.edit_entity(next,{"rotation":33.0},Vector2(500,400))
	e._choose_tool("move_prop");e.source_id=next;e._refresh_authoring()
	var a:Dictionary=e.authoring.prop_at_id(first)
	var b:Dictionary=e.authoring.prop_at_id(next)
	var ar:=bounds(e,a);var br:=bounds(e,b);var turn:=deg_to_rad(33)
	check("fitted_width_is_less_than_half_canvas",ar.size.x<Vector2(e.gizmos._prop_size(a)/20.0).x*.5)
	var expected:=center(a)+Vector2(ar.end.x-br.position.x,ar.end.y-br.end.y).rotated(turn)
	var origin:=center(b)*20
	var pointer:Vector2=(expected+Vector2(.6,.4))*20
	e.pending_drag={"kind":"prop","id":next,"from":origin,"to":origin,"grab":origin}
	e._refresh_authoring()
	e._update_drag_preview(pointer)
	check("actual_native_drag_joins_rotated_asymmetric_wall",Vector2(e.pending_drag.to).distance_to(expected*20)<.03,e.pending_drag)
	e._finish_source_drag(pointer)
	check("commit_exact_contact",center(e.authoring.prop_at_id(next)).distance_to(expected)<.004)
	e._undo()
	check("undo_reverts_single_drag",center(e.authoring.prop_at_id(next)).distance_to(center(b))<.004)
	e._redo()
	check("redo_reinstates_exact_contact",center(e.authoring.prop_at_id(next)).distance_to(expected)<.004)
	var row:Dictionary={"p":center(a),"size":ar.size,"angle":turn,"attached_rect":ar}
	var blocker:Dictionary={"p":expected,"size":Vector2(20,20),"angle":turn}
	check("third_freestanding_blocker_prevents_row_snap",Snap.attached_match(expected,br,turn,[row,blocker]).is_empty())
	check("opposite_facing_asset_does_not_snap",Snap.attached_match(expected,br,turn+PI,[row]).is_empty())
	check("ordinary_asset_not_row_semantic",not Snap.attached_asset(Folder+"CornerShop.png"))
	var file:String=e.map_switcher.current_file
	check("editor_save_reload",e.map_switcher.save_current(e,false) and e.map_switcher.open_saved(e,file))
	check("exact_fractional_contact_survives_save",center(e.authoring.prop_at_id(next)).distance_to(expected)<.004)
	check("active_world_unchanged",FileAccess.get_sha256("res://worlds/active-world.json")==active)
	e.close_editor()
	print("ATTACHED BUILDING SNAP: %s"%["PASS" if failures==0 else "FAIL"])
	quit(0 if failures==0 else 1)
