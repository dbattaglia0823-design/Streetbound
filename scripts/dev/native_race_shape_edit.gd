extends RefCounted
## A local, transactional gate-shape draft. No source mutation until Apply.
const Shape=preload("res://scripts/world/race_gate_shape.gd")
const Overlay=preload("res://scripts/dev/native_race_shape_overlay.gd")
const PPM:=20.0
var active:=false
var identity:=""
var index:=-1
var session_id:=0
var revision:=-1
var center:=Vector2.ZERO
var direction:=Vector2.RIGHT
var radius:=8.0
var finish_radius:=0.0
var original:=PackedVector2Array()
var points:=PackedVector2Array()
var selected:=-1
var adding:=false
var dragging:=false
var drag_before:Dictionary={}
var fine_snap:=false
var undo_stack:Array[Dictionary]=[]
var redo_stack:Array[Dictionary]=[]
var overlay:Node2D
var panel:VBoxContainer
var title:Label
var status:Label
var apply_button:Button
var undo_button:Button
var redo_button:Button
var delete_button:Button
var valid:=true

func build(e,parent:Node)->void:
	panel=VBoxContainer.new();panel.name="MapGateShapeTools";parent.add_child(panel)
	title=Label.new();title.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;panel.add_child(title)
	var controls:=HBoxContainer.new();panel.add_child(controls)
	apply_button=e._btn("Apply shape",controls,func():apply(e));apply_button.name="GateShapeApply"
	e._btn("Cancel",controls,func():cancel(e)).name="GateShapeCancel"
	var hint:=Label.new()
	hint.text="Edit on the map. Drag corners; Shift+click an edge to insert; Alt+click or Delete removes a corner. Right/middle drag pans; wheel zooms."
	hint.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;hint.add_theme_font_size_override("font_size",12);panel.add_child(hint)
	var presets:=HFlowContainer.new();panel.add_child(presets)
	e._btn("Circle",presets,func():circle(e)).name="GateShapeCircle"
	e._btn("Rectangle",presets,func():rectangle(e)).name="GateShapeRectangle"
	e._btn("Draw polygon",panel,func():polygon(e)).name="GateShapePolygon"
	var transform:=HFlowContainer.new();panel.add_child(transform)
	e._btn("↶ 15°",transform,func():transform_shape(e,-PI/12,1.0)).name="GateShapeRotateLeft"
	e._btn("↷ 15°",transform,func():transform_shape(e,PI/12,1.0)).name="GateShapeRotateRight"
	e._btn("Smaller",transform,func():transform_shape(e,0,.8)).name="GateShapeSmaller"
	e._btn("Larger",transform,func():transform_shape(e,0,1.25)).name="GateShapeLarger"
	var fine:=CheckButton.new();fine.text="Fine snap (0.1 m)";panel.add_child(fine)
	fine.toggled.connect(func(value:bool):fine_snap=value)
	var row:=HBoxContainer.new();panel.add_child(row)
	undo_button=e._btn("Undo",row,func():undo(e));undo_button.name="GateShapeUndo"
	redo_button=e._btn("Redo",row,func():redo(e));redo_button.name="GateShapeRedo"
	delete_button=e._btn("Remove vertex",panel,func():remove(e,selected));delete_button.name="GateShapeDelete"
	status=Label.new();status.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;status.add_theme_font_size_override("font_size",12);panel.add_child(status)
	panel.hide()

func begin(e,race_id:String,gate_index:int)->bool:
	if active or not e.source_ready or e._editing_locked() or not e.layer_flags.get("markers",true) or not e._workspace_selectable(race_id):return false
	var race:Dictionary=e.authoring.race_at_id(race_id)
	if race.is_empty() or gate_index<0 or gate_index>=race.points.size():return false
	e._choose_tool("race_shape")
	identity=race_id;index=gate_index;session_id=e.authoring.get_instance_id();revision=e.authoring.edit_revision
	var point:Dictionary=race.points[index]
	center=Vector2(point.x,point.y)
	direction=Shape.forward_for(race.points,index,race.mode=="circuit")
	radius=float(race.get("start_radius",8) if index==0 else race.get("checkpoint_radius",16))
	finish_radius=float(race.get("checkpoint_radius",16)) if index==0 and race.mode=="circuit" else 0.0
	original=Shape.vertices(point);points=original.duplicate();selected=-1;adding=false;dragging=false
	undo_stack.clear();redo_stack.clear();active=true
	e.source_id=identity;e.source_anchor=index
	e.race_editor.objective_index.max_value=race.points.size()
	e.race_editor.objective_index.set_value_no_signal(index+1)
	title.text=("START / FINISH" if race.mode=="circuit" else "START") if index==0 else ("FINISH" if race.mode=="sprint" and index==race.points.size()-1 else "CHECKPOINT %d"%index)
	title.text+=" SHAPE"
	if not is_instance_valid(overlay):
		overlay=Overlay.new();overlay.name="MapGateShapeOverlay";overlay.z_as_relative=false;overlay.z_index=42
		e.gizmos.add_child(overlay)
	e.gizmos.gate_shape_edit_id=identity;e.gizmos.gate_shape_edit_index=index
	overlay.hover=Vector2.INF;overlay.show();panel.show()
	# Frame the selected gate in the real scene, leaving nearby roads visible.
	var extent:=maxf(maxf(radius,finish_radius),10.0)
	for p in points:extent=maxf(extent,p.length())
	var fit:=maxf(.035,(minf(e.canvas_rect.size.x,e.canvas_rect.size.y)-90)/(2.0*(extent+4)*PPM))
	e.editor_camera.zoom=Vector2.ONE*clampf(minf(maxf(e.editor_camera.zoom.x,.34),fit),e.MIN_EDITOR_ZOOM,e.MAX_EDITOR_ZOOM)
	e.editor_camera.global_position=center*PPM
	e._position_camera_canvas()
	_sync(e)
	e._refresh_authoring();e._update_view(true)
	e._notice("Edit this gate directly on the road. Apply commits one shape edit; Escape cancels.")
	return true

func reset(e)->void:
	active=false;dragging=false;adding=false;selected=-1;drag_before.clear()
	undo_stack.clear();redo_stack.clear()
	if is_instance_valid(panel):panel.hide()
	if is_instance_valid(overlay):overlay.hover=Vector2.INF;overlay.hide()
	if is_instance_valid(e.gizmos):
		e.gizmos.gate_shape_edit_id="";e.gizmos.gate_shape_edit_index=-1;e.gizmos.queue_redraw()

func _leave(e,message:String)->void:
	var old_id:=identity;var old_index:=index
	reset(e)
	e.tool_name="move_prop";e.mode_label.text="SELECT / EDIT";e._update_active_tool_style()
	e.source_id=old_id;e.source_anchor=old_index
	e._refresh_authoring();e._notice(message)

func cancel(e)->void:
	if active:_leave(e,"Shape edit canceled; committed map is unchanged.")

func _session_current(e)->bool:
	return active and e.source_ready and e.authoring.get_instance_id()==session_id and e.authoring.edit_revision==revision and not e.authoring.race_at_id(identity).is_empty()

func encoded()->Array:
	var result:Array=[]
	for p in points:result.append([float(p.x),float(p.y)])
	return result

func _valid(e)->bool:
	if not _session_current(e) or (adding and points.is_empty()):return false
	var point:Dictionary={"x":center.x,"y":center.y}
	if not points.is_empty():point.shape=encoded()
	return Shape.valid(point,float(e.authoring.doc.world.width),float(e.authoring.doc.world.height))

func apply(e)->bool:
	if not _session_current(e):
		if active:cancel(e)
		return false
	if not _valid(e) or dragging:
		e._notice("Complete a valid polygon around the center before applying.");return false
	if points==original:
		_leave(e,"Gate shape unchanged.");return true
	if not e.authoring.set_race_gate_shape(identity,index,encoded()):
		e._notice(e.authoring.last_error);return false
	_leave(e,"Gate shape applied. Ctrl+Z undoes it.");return true

func _state()->Dictionary:
	return {"points":points.duplicate(),"adding":adding,"selected":selected}

func _remember(before:Dictionary)->void:
	if before.points==points and bool(before.adding)==adding:return
	undo_stack.append(before.duplicate(true))
	if undo_stack.size()>64:undo_stack.pop_front()
	redo_stack.clear()

func _restore(e,state:Dictionary)->void:
	points=state.points.duplicate();adding=bool(state.adding);selected=int(state.selected);dragging=false
	_sync(e)

func undo(e)->void:
	if dragging:cancel_drag(e);return
	if undo_stack.is_empty():return
	redo_stack.append(_state());_restore(e,undo_stack.pop_back())

func redo(e)->void:
	if dragging or redo_stack.is_empty():return
	undo_stack.append(_state());_restore(e,redo_stack.pop_back())

func circle(e)->void:
	if not active:return
	var before:=_state();points.clear();adding=false;selected=-1;dragging=false
	_remember(before);_sync(e)

func rectangle(e)->void:
	if not active:return
	var before:=_state();var f:=direction.normalized();var s:=f.orthogonal()
	points=PackedVector2Array([-f*3-s*8,f*3-s*8,f*3+s*8,-f*3+s*8])
	adding=false;selected=-1;dragging=false;_remember(before);_sync(e)

func polygon(e)->void:
	if not active:return
	var before:=_state();points.clear();adding=true;selected=-1;dragging=false
	overlay.hover=Vector2.INF
	_remember(before);_sync(e)

func transform_shape(e,angle:float,factor:float)->void:
	if not active or points.is_empty():return
	cancel_drag(e)
	var before:=_state();var result:=points.duplicate()
	for i in result.size():
		result[i]=result[i].rotated(angle)*factor
		if result[i].length()>Shape.MAX_RADIUS:return
	points=result;_remember(before);_sync(e)

func remove(e,vertex:int)->void:
	if not active or vertex<0 or vertex>=points.size():return
	cancel_drag(e)
	var before:=_state();points.remove_at(vertex);selected=-1
	if points.size()<3:adding=true
	_remember(before);_sync(e)

func _sync(e)->void:
	if not active:return
	valid=_valid(e)
	overlay.center=center;overlay.forward=direction;overlay.vertices=points.duplicate()
	overlay.circle_radius=radius;overlay.finish_radius=finish_radius;overlay.selected_vertex=selected;overlay.valid=valid;overlay.adding=adding
	overlay.zoom=e.editor_camera.zoom.x;overlay.queue_redraw()
	if is_instance_valid(panel):panel.show()
	apply_button.disabled=not valid or dragging
	undo_button.disabled=undo_stack.is_empty();redo_button.disabled=redo_stack.is_empty()
	delete_button.disabled=selected<0
	status.text=("%d vertices • valid. Apply or Enter."%points.size() if not points.is_empty() else "Legacy circle • %.1f m radius."%radius) if valid else "Draw at least 3 corners around the white center; avoid crossed edges and stay within 60 m and the map."
	if adding and valid:status.text+=" Click first corner to close."
	if points.is_empty() and not adding and finish_radius>0.0 and not is_equal_approx(radius,finish_radius):status.text+=" Finish radius %.1f m."%finish_radius

func update_view(e)->void:
	if active and is_instance_valid(overlay):overlay.update_view(e.editor_camera.zoom.x)

func _local(e,screen:Vector2)->Vector2:
	var local:Vector2=e._event_world_position(screen)/PPM-center
	var step:float=.1 if fine_snap else e.snap_m
	return local.snapped(Vector2.ONE*step) if step>0 else local

func _vertex_at(e,screen:Vector2)->int:
	var nearest:=-1;var best:=11.0
	var transform:Transform2D=e.get_viewport().get_canvas_transform()
	for i in points.size():
		var d:=screen.distance_to(transform*((center+points[i])*PPM))
		if d<best:best=d;nearest=i
	return nearest

func _edge_at(e,screen:Vector2)->int:
	if points.size()<2:return -1
	var nearest:=-1;var best:=14.0
	var transform:Transform2D=e.get_viewport().get_canvas_transform()
	for i in points.size():
		var a:=transform*((center+points[i])*PPM)
		var b:=transform*((center+points[(i+1)%points.size()])*PPM)
		var d:=screen.distance_to(Geometry2D.get_closest_point_to_segment(screen,a,b))
		if d<best:best=d;nearest=i
	return nearest

func cancel_drag(e)->void:
	if dragging:_restore(e,drag_before);drag_before.clear()

## Invoked from native editor's pre-GUI input routing; only canvas presses are
## consumed, and a captured release is consumed even over an inspector.
func handle(e,event:InputEvent)->bool:
	if not active:return false
	if not _session_current(e):cancel(e);return true
	if event is InputEventKey and event.pressed and not event.echo:
		var key:Key=event.keycode
		if key==KEY_ESCAPE:cancel(e);return true
		if key in [KEY_ENTER,KEY_KP_ENTER]:apply(e);return true
		if event.ctrl_pressed and key in [KEY_Z,KEY_Y]:
			if key==KEY_Y or event.shift_pressed:redo(e)
			else:undo(e)
			return true
		if key in [KEY_DELETE,KEY_BACKSPACE]:remove(e,selected);return true
		if key in [KEY_LEFT,KEY_RIGHT,KEY_UP,KEY_DOWN]:
			if selected>=0 and selected<points.size():
				var before:=_state();var step:float=1.0 if event.shift_pressed else .1 if fine_snap else maxf(.1,e.snap_m)
				var next:Vector2=points[selected]+{KEY_LEFT:Vector2.LEFT,KEY_RIGHT:Vector2.RIGHT,KEY_UP:Vector2.UP,KEY_DOWN:Vector2.DOWN}[key]*step
				if next.length()<=Shape.MAX_RADIUS:points[selected]=next;_remember(before);_sync(e)
			return true
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		if not event.pressed:
			if dragging:
				if e._canvas_pointer_available(event.position):
					var local:=_local(e,event.position)
					if local.length()<=Shape.MAX_RADIUS:points[selected]=local
				dragging=false;_remember(drag_before);drag_before.clear();_sync(e)
				return true
			return false
		if e._right_drag or Input.is_key_pressed(KEY_SPACE) or Input.is_physical_key_pressed(KEY_SPACE) or not e._canvas_pointer_available(event.position):return false
		var vertex:=_vertex_at(e,event.position)
		if event.alt_pressed:
			if vertex>=0:remove(e,vertex)
			return true
		var local:=_local(e,event.position)
		if local.length()>Shape.MAX_RADIUS:return true
		if adding and vertex==0 and points.size()>=3:
			var before:=_state();adding=false;_remember(before);_sync(e);return true
		if event.shift_pressed and points.size()>=3 and not adding and points.size()<Shape.MAX_VERTICES:
			var edge:=_edge_at(e,event.position)
			if edge>=0:
				var before:=_state();points.insert(edge+1,local);selected=edge+1;_remember(before);_sync(e)
			return true
		if vertex>=0:
			selected=vertex;drag_before=_state();dragging=true;_sync(e);return true
		if adding and points.size()<Shape.MAX_VERTICES:
			var before:=_state();points.append(local);selected=points.size()-1;_remember(before);_sync(e)
		else:selected=-1;_sync(e)
		return true
	if event is InputEventMouseMotion:
		if dragging:
			if e._canvas_pointer_available(event.position):
				var local:=_local(e,event.position)
				if local.length()<=Shape.MAX_RADIUS:points[selected]=local;_sync(e)
			return true
		if adding and e._canvas_pointer_available(event.position) and not e._right_drag:
			overlay.hover=_local(e,event.position);overlay.queue_redraw()
	return false
