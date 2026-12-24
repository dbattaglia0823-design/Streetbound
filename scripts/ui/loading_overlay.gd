extends CanvasLayer
## Transient presentation only. The actual scene, compiler, transport and
## transactional publisher own readiness. No simulated percentage or sleep.
const Style=preload("res://scripts/ui/racing_menu_style.gd")
var shield:ColorRect
var panel:PanelContainer
var heading:Label
var stage_label:Label
var elapsed_label:Label
var track:Control
var stripe:ColorRect
var cancel_button:Button
var operation:=""
var expected_scene:=""
var generation:=0
var started_ms:=0
var stage_text:=""
var cancel_action:Callable
var deadline_ms:=0
var _prior_focus:WeakRef
var _finishing:=false
func _ready()->void:
	layer=100
	process_mode=Node.PROCESS_MODE_ALWAYS
	shield=ColorRect.new();shield.name="LoadingShield";shield.color=Color(.021,.027,.038,.96)
	shield.mouse_filter=Control.MOUSE_FILTER_STOP;add_child(shield);shield.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center:=CenterContainer.new();shield.add_child(center);center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel=PanelContainer.new();panel.name="LoadingCard";center.add_child(panel)
	var skin:=Style.surface(Style.INK,Style.EDGE,10);skin.content_margin_left=30;skin.content_margin_right=30;skin.content_margin_top=28;skin.content_margin_bottom=24;panel.add_theme_stylebox_override("panel",skin)
	var body:=VBoxContainer.new();body.add_theme_constant_override("separation",14);panel.add_child(body)
	var logo:=HBoxContainer.new();logo.add_theme_constant_override("separation",0);body.add_child(logo)
	logo.add_child(_label("STREET",32,Style.TEXT));logo.add_child(_label("BOUND",32,Style.ACCENT))
	var divider:=ColorRect.new();divider.color=Style.ACCENT;divider.custom_minimum_size.y=3;body.add_child(divider)
	heading=_label("LOADING",25,Style.TEXT);heading.name="LoadingOperation";body.add_child(heading)
	stage_label=_label("Preparing…",18,Style.MUTED);stage_label.name="LoadingStage";stage_label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;body.add_child(stage_label)
	track=Control.new();track.name="IndeterminateActivity";track.custom_minimum_size.y=6;track.clip_contents=true;body.add_child(track)
	var rail:=ColorRect.new();rail.color=Style.TRACK;track.add_child(rail);rail.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stripe=ColorRect.new();stripe.color=Style.ACCENT;stripe.mouse_filter=Control.MOUSE_FILTER_IGNORE;track.add_child(stripe)
	elapsed_label=_label("",14,Style.MUTED);body.add_child(elapsed_label)
	cancel_button=Button.new();cancel_button.name="CancelLoading";cancel_button.text="Cancel connection";cancel_button.custom_minimum_size.y=40;Style.button(cancel_button,false,16);cancel_button.pressed.connect(cancel);body.add_child(cancel_button)
	get_viewport().size_changed.connect(_resize);_resize();shield.hide();set_process(false)
	get_node("/root/MenuNavigation").register_scope(shield,10000,cancel)
func _label(value:String,font_px:int,tint:Color)->Label:
	var result:=Label.new();result.text=value;result.add_theme_font_size_override("font_size",font_px);result.add_theme_color_override("font_color",tint);result.mouse_filter=Control.MOUSE_FILTER_IGNORE;return result
func _resize()->void:
	panel.custom_minimum_size.x=minf(480,maxf(250,get_viewport().get_visible_rect().size.x-40))
func busy()->bool:return not operation.is_empty()
func begin(kind:String,stage:String,allow_cancel:Callable=Callable(),timeout_ms:int=0)->int:
	if not busy():
		var current:=get_viewport().gui_get_focus_owner()
		_prior_focus=weakref(current) if is_instance_valid(current) else null
		if is_instance_valid(current):current.release_focus()
	generation+=1;_finishing=false;operation=kind;expected_scene="";started_ms=Time.get_ticks_msec()
	cancel_action=allow_cancel;deadline_ms=started_ms+timeout_ms if timeout_ms>0 else 0
	heading.text=kind.to_upper();set_stage(stage);cancel_button.visible=allow_cancel.is_valid()
	shield.show();set_process(true);_process(0.0)
	if cancel_button.visible:cancel_button.grab_focus()
	return generation
func set_stage(stage:String,token:int=0)->void:
	if not busy() or (token!=0 and token!=generation):return
	if stage_text!=stage:stage_text=stage;stage_label.text=stage
func _process(_dt:float)->void:
	if not busy():return
	var elapsed:=Time.get_ticks_msec()-started_ms
	var width:=track.size.x
	stripe.size=Vector2(maxf(32,width*.25),6);stripe.position.x=maxf(0.0,width-stripe.size.x)*(.5-.5*cos(float(elapsed)/235.0))
	var text:="WORKING  •  %d s"%floori(elapsed/1000.0)
	if elapsed_label.text!=text:elapsed_label.text=text
	if deadline_ms>0 and Time.get_ticks_msec()>=deadline_ms:
		cancel()
func set_cancel(callback:Callable,timeout_ms:int=0)->void:
	if not busy():return
	cancel_action=callback;deadline_ms=Time.get_ticks_msec()+timeout_ms if timeout_ms>0 else 0
	cancel_button.visible=callback.is_valid()
	if cancel_button.visible:cancel_button.grab_focus()
func cancel()->void:
	if not busy() or not cancel_action.is_valid():return
	var callback:=cancel_action;cancel_action=Callable();deadline_ms=0
	callback.call()
func finish(token:int=0)->void:
	if not busy() or (token!=0 and token!=generation):return
	operation="";expected_scene="";cancel_action=Callable();deadline_ms=0;_finishing=false;shield.hide();set_process(false)
	if _prior_focus!=null:
		var prior:Variant=_prior_focus.get_ref()
		if is_instance_valid(prior) and prior.is_inside_tree() and prior.is_visible_in_tree():prior.grab_focus()
	_prior_focus=null
## The wait decision is pure so the minimize edge and stale-token races
## can be verified on a headless runner without inventing a rendered frame.
enum FrameWait { WAIT, PROCEED, CANCEL }
const PRESENT_FRAME_TIMEOUT_MS:=2000
static func frame_wait_status(current:bool,drawn:bool,available:bool,now:int,deadline:int)->int:
	if not current:return FrameWait.CANCEL
	if drawn or not available:return FrameWait.PROCEED
	if now>=deadline:return FrameWait.CANCEL
	return FrameWait.WAIT
func _display_available()->bool:
	return DisplayServer.get_name()!="headless" and DisplayServer.window_get_mode()!=DisplayServer.WINDOW_MODE_MINIMIZED
func present(token:int)->bool:
	# Observe an actual frame_post_draw, but don't await that signal forever:
	# a visible window can minimize between the initial check and rendering.
	if token!=generation or not busy():return false
	if not _display_available():return true
	var latch:Array[bool]=[false]
	var mark_drawn:=func()->void:latch[0]=true
	RenderingServer.frame_post_draw.connect(mark_drawn,CONNECT_ONE_SHOT)
	var deadline:=Time.get_ticks_msec()+PRESENT_FRAME_TIMEOUT_MS
	var state:=FrameWait.WAIT
	while state==FrameWait.WAIT:
		await get_tree().process_frame
		state=frame_wait_status(token==generation and busy(),latch[0],_display_available(),Time.get_ticks_msec(),deadline)
	if RenderingServer.frame_post_draw.is_connected(mark_drawn):RenderingServer.frame_post_draw.disconnect(mark_drawn)
	if state==FrameWait.CANCEL:
		# A cancelled/expired operation cannot hide a replacement overlay. If
		# rendering stalled in a visible window, restore the original controls
		# rather than execute the requested blocking action without a frame.
		finish(token);return false
	return token==generation and busy()
func change_scene(path:String,kind:String,stage:String,packed:PackedScene=null,token:int=0,guard:Callable=Callable())->Error:
	if token==0:token=begin(kind,stage)
	else:
		if token!=generation or not busy():return ERR_BUSY
		set_stage(stage,token)
		cancel_action=Callable();deadline_ms=0;cancel_button.hide()
	expected_scene=path
	if not await present(token):return ERR_BUSY
	if guard.is_valid() and not bool(guard.call()):finish(token);return ERR_CONNECTION_ERROR
	var result:=get_tree().change_scene_to_packed(packed) if packed!=null else get_tree().change_scene_to_file(path)
	if result!=OK:finish(token)
	return result
func reload_scene(kind:String,stage:String,token:int=0)->Error:
	if token==0:token=begin(kind,stage)
	else:set_stage(stage,token)
	var scene:=get_tree().current_scene
	if not is_instance_valid(scene):finish(token);return ERR_UNAVAILABLE
	expected_scene=scene.scene_file_path
	if not await present(token):return ERR_BUSY
	var result:=get_tree().reload_current_scene()
	if result!=OK:finish(token)
	return result
func scene_ready(path:String)->void:
	if not busy() or expected_scene!=path or _finishing:return
	_finishing=true
	var token:=generation
	# Godot _ready completes before the first drawable frame. Keep the
	# shield until the scene's actual ready callback and a real frame.
	await present(token)
	finish(token)
func _input(event:InputEvent)->void:
	if not busy():return
	if event.is_action_pressed("ui_cancel"):
		cancel();get_viewport().set_input_as_handled()
	elif event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion:
		# Keep keyboard/gamepad actions below the modal from changing state.
		# Enter still performs the explicit cancel button when focused.
		if event.is_action_pressed("ui_accept") and cancel_button.visible:cancel()
		get_viewport().set_input_as_handled()
