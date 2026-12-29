extends Node
## Central input bindings for driving and world menus. Both keyboard/mouse and
## controller are independently remappable and persisted to controls.cfg.
## Old files saved by the original controls script remain compatible.
const SAVE_PATH := "user://controls.cfg"
const ACTIONS := [
	"throttle", "brake", "left", "right", "handbrake", "nitrous",
	"shift_up", "shift_down", "transmission", "reset", "camera",
	"map", "garage", "upgrades", "mute", "pause",
	"zoom_in", "zoom_out", "interact"
]
const LABELS := {
	"throttle":"Accelerate", "brake":"Brake / Reverse",
	"left":"Steer left", "right":"Steer right",
	"handbrake":"Handbrake", "nitrous":"Nitrous",
	"shift_up":"Shift up", "shift_down":"Shift down",
	"transmission":"Auto / Manual", "reset":"Owned garage travel",
	"camera":"Camera view", "map":"Open map",
	"garage":"Garage", "upgrades":"Upgrades",
	"mute":"Mute audio",
	"pause":"Pause / Menu", "zoom_in":"Zoom in",
	"zoom_out":"Zoom out", "interact":"Interact / Start event"
}
const KEYS := {
	"throttle":KEY_W, "brake":KEY_S, "left":KEY_A, "right":KEY_D,
	"handbrake":KEY_SPACE, "nitrous":KEY_N,
	"shift_up":KEY_E, "shift_down":KEY_Q,
	"transmission":KEY_M, "reset":KEY_R, "camera":KEY_C,
	"map":KEY_TAB, "garage":KEY_G, "upgrades":KEY_U,
	"mute":KEY_V, "pause":KEY_ESCAPE, "interact":KEY_F
}
const BUTTONS := {
	"handbrake":JOY_BUTTON_A, "nitrous":JOY_BUTTON_B,
	"transmission":JOY_BUTTON_X, "reset":JOY_BUTTON_Y,
	"camera":JOY_BUTTON_RIGHT_SHOULDER,
	"upgrades":JOY_BUTTON_LEFT_SHOULDER,
	"shift_up":JOY_BUTTON_DPAD_UP, "shift_down":JOY_BUTTON_DPAD_DOWN,
	"garage":JOY_BUTTON_DPAD_RIGHT, "mute":JOY_BUTTON_DPAD_LEFT,
	"map":JOY_BUTTON_BACK, "pause":JOY_BUTTON_START, "interact":JOY_BUTTON_RIGHT_STICK
}
const MOUSE := {
	"zoom_in":MOUSE_BUTTON_WHEEL_UP, "zoom_out":MOUSE_BUTTON_WHEEL_DOWN
}
const AXES := {
	"zoom_in":[JOY_AXIS_RIGHT_Y,-1.0],
	"zoom_out":[JOY_AXIS_RIGHT_Y,1.0],
	"throttle":[JOY_AXIS_TRIGGER_RIGHT,1.0],
	"brake":[JOY_AXIS_TRIGGER_LEFT,1.0],
	"left":[JOY_AXIS_LEFT_X,-1.0],
	"right":[JOY_AXIS_LEFT_X,1.0]
}

# Track the source of steering, not the last unrelated button press.
# Rebound keyboard, mouse, gamepad buttons and stick axes all work.
var steering_uses_analog := false
var _shortcut_cache:Dictionary={}

func _input(event: InputEvent) -> void:
	if not (event.is_action_pressed("left") or event.is_action_pressed("right")):return
	steering_uses_analog=event is InputEventJoypadMotion


func _ready() -> void:
	restore_defaults(false)
	var saved := ConfigFile.new()
	if saved.load(SAVE_PATH) != OK:
		return
	# Legacy files store full arrays for each known action. New actions keep
	# their defaults; saved bindings on existing actions remain unchanged.
	for action in ACTIONS:
		if not saved.has_section_key("bindings",action):
			continue
		var events: Variant = saved.get_value("bindings",action)
		if not events is Array:
			continue
		InputMap.action_erase_events(action)
		for item in events:
			if item is InputEvent and device_kind(item) != "":
				var event: InputEvent = item.duplicate()
				if device_kind(event) == "controller":
					event.device = -1
				InputMap.action_add_event(action,event)


func device_kind(event: InputEvent) -> String:
	if event is InputEventKey or event is InputEventMouseButton:
		return "keyboard"
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		return "controller"
	return ""


static func is_scroll_wheel_button(button: int) -> bool:
	# Side mouse buttons have indices above the wheel directions, but are
	# persistent held buttons just like left/right/middle.
	return button in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN,
		MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]


func _key_event(key: int) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = key
	return event


func _button_event(button: int) -> InputEventJoypadButton:
	var event := InputEventJoypadButton.new()
	event.device = -1
	event.button_index = button
	return event


func _axis_event(axis_id: int, direction: float) -> InputEventJoypadMotion:
	var event := InputEventJoypadMotion.new()
	event.device = -1
	event.axis = axis_id
	event.axis_value = signf(direction)
	return event


func restore_defaults(save: bool = true) -> bool:
	_shortcut_cache.clear()
	for action in ACTIONS:
		if not InputMap.has_action(action):
			InputMap.add_action(action,0.15)
		InputMap.action_erase_events(action)
		if KEYS.has(action):
			InputMap.action_add_event(action,_key_event(int(KEYS[action])))
		elif MOUSE.has(action):
			var mouse := InputEventMouseButton.new()
			mouse.button_index = int(MOUSE[action])
			InputMap.action_add_event(action,mouse)
		if BUTTONS.has(action):
			InputMap.action_add_event(action,_button_event(int(BUTTONS[action])))
		elif AXES.has(action):
			var axis_binding: Array = AXES[action]
			InputMap.action_add_event(action,
				_axis_event(int(axis_binding[0]),float(axis_binding[1])))
	return _save_bindings() if save else true


func binding(action: String, kind: String) -> InputEvent:
	if not ACTIONS.has(action):
		return null
	for event in InputMap.action_get_events(action):
		if device_kind(event) == kind:
			return event
	return null


func binding_text(action: String, kind: String) -> String:
	var event := binding(action,kind)
	if event == null:
		return "Unbound"
	if event is InputEventKey:
		var key: InputEventKey = event
		var key_string := OS.get_keycode_string(
			key.physical_keycode if key.physical_keycode != 0 else key.keycode)
		var modifiers := ""
		if key.ctrl_pressed: modifiers += "Ctrl+"
		if key.alt_pressed: modifiers += "Alt+"
		if key.shift_pressed: modifiers += "Shift+"
		if key.meta_pressed: modifiers += "Meta+"
		return modifiers+key_string
	if event is InputEventMouseButton:
		var mouse: InputEventMouseButton = event
		match mouse.button_index:
			MOUSE_BUTTON_LEFT: return "Mouse Left"
			MOUSE_BUTTON_RIGHT: return "Mouse Right"
			MOUSE_BUTTON_MIDDLE: return "Mouse Middle"
			MOUSE_BUTTON_XBUTTON1: return "Mouse Back"
			MOUSE_BUTTON_XBUTTON2: return "Mouse Forward"
			MOUSE_BUTTON_WHEEL_UP: return "Mouse Wheel Up"
			MOUSE_BUTTON_WHEEL_DOWN: return "Mouse Wheel Down"
			MOUSE_BUTTON_WHEEL_LEFT: return "Mouse Wheel Left"
			MOUSE_BUTTON_WHEEL_RIGHT: return "Mouse Wheel Right"
		return "Mouse %d" % mouse.button_index
	if event is InputEventJoypadButton:
		var pad: InputEventJoypadButton = event
		match pad.button_index:
			JOY_BUTTON_A: return "A / Cross"
			JOY_BUTTON_B: return "B / Circle"
			JOY_BUTTON_X: return "X / Square"
			JOY_BUTTON_Y: return "Y / Triangle"
			JOY_BUTTON_LEFT_SHOULDER: return "LB / L1"
			JOY_BUTTON_RIGHT_SHOULDER: return "RB / R1"
			JOY_BUTTON_LEFT_STICK: return "Left Stick Press"
			JOY_BUTTON_RIGHT_STICK: return "Right Stick Press"
			JOY_BUTTON_DPAD_UP: return "D-Pad Up"
			JOY_BUTTON_DPAD_DOWN: return "D-Pad Down"
			JOY_BUTTON_DPAD_LEFT: return "D-Pad Left"
			JOY_BUTTON_DPAD_RIGHT: return "D-Pad Right"
			JOY_BUTTON_BACK: return "View / Select"
			JOY_BUTTON_START: return "Menu / Start"
		return "Controller Button %d" % pad.button_index
	if event is InputEventJoypadMotion:
		var axis_event: InputEventJoypadMotion = event
		var suffix := "+" if axis_event.axis_value > 0 else "-"
		match axis_event.axis:
			JOY_AXIS_LEFT_X: return "Left Stick Right" if suffix=="+" else "Left Stick Left"
			JOY_AXIS_LEFT_Y: return "Left Stick Down" if suffix=="+" else "Left Stick Up"
			JOY_AXIS_RIGHT_X: return "Right Stick Right" if suffix=="+" else "Right Stick Left"
			JOY_AXIS_RIGHT_Y: return "Right Stick Down" if suffix=="+" else "Right Stick Up"
			JOY_AXIS_TRIGGER_LEFT: return "LT / L2" if suffix=="+" else "LT / L2 (-)"
			JOY_AXIS_TRIGGER_RIGHT: return "RT / R2" if suffix=="+" else "RT / R2 (-)"
		return "Controller Axis %d %s" % [axis_event.axis,suffix]
	return "Unbound"


## Compact, current control hints for the HUD. Keep the Settings page's
## descriptive binding_text() unchanged; unbound actions never claim a key.
func shortcut_hint(action: String, both_devices:=false) -> String:
	if not _shortcut_cache.has(action):
		var keyboard:=binding_text(action,"keyboard")
		if keyboard=="Unbound":keyboard=""
		if keyboard=="Escape":keyboard="Esc"
		keyboard={"Mouse Left":"LMB","Mouse Right":"RMB","Mouse Middle":"MMB","Mouse Back":"M4","Mouse Forward":"M5","Mouse Wheel Up":"Wheel Up","Mouse Wheel Down":"Wheel Down","Mouse Wheel Left":"Wheel Left","Mouse Wheel Right":"Wheel Right"}.get(keyboard,keyboard)
		var pad:=binding_text(action,"controller")
		if pad=="Unbound":pad=""
		pad={"A / Cross":"A / ✕","B / Circle":"B / ○","X / Square":"X / □","Y / Triangle":"Y / △","LB / L1":"LB / L1","RB / R1":"RB / R1","Left Stick Press":"L3","Right Stick Press":"R3","View / Select":"View","Menu / Start":"Menu"}.get(pad,pad)
		_shortcut_cache[action]=[keyboard,pad]
	var hints:Array=_shortcut_cache[action]
	var keyboard:String=hints[0]
	var pad:String=hints[1]
	if both_devices and not keyboard.is_empty() and not pad.is_empty():return keyboard+" / "+pad
	var navigation:=get_node_or_null("/root/MenuNavigation")
	if is_instance_valid(navigation) and bool(navigation.get("using_gamepad")) and not pad.is_empty():return pad
	return keyboard if not keyboard.is_empty() else pad


func shortcut_suffix(action: String, both_devices:=false) -> String:
	var hint:=shortcut_hint(action,both_devices)
	return "" if hint.is_empty() else " ["+hint+"]"


func _signature(event: InputEvent) -> String:
	if event is InputEventKey:
		var key: InputEventKey = event
		var code := key.physical_keycode if key.physical_keycode != 0 else key.keycode
		return "key:%d:%d:%d:%d:%d" % [
			code,int(key.ctrl_pressed),int(key.shift_pressed),
			int(key.alt_pressed),int(key.meta_pressed)]
	if event is InputEventMouseButton:
		return "mouse:%d" % (event as InputEventMouseButton).button_index
	if event is InputEventJoypadButton:
		return "pad:%d" % (event as InputEventJoypadButton).button_index
	if event is InputEventJoypadMotion:
		var motion: InputEventJoypadMotion = event
		return "axis:%d:%d" % [motion.axis,1 if motion.axis_value > 0 else -1]
	return ""


func _replace_kind(action: String, kind: String, event: InputEvent) -> void:
	_shortcut_cache.erase(action)
	for prior in InputMap.action_get_events(action):
		if device_kind(prior) == kind:
			InputMap.action_erase_event(action,prior)
	if event != null:
		var fresh: InputEvent = event.duplicate()
		if kind == "controller":
			fresh.device = -1
		InputMap.action_add_event(action,fresh)


func rebind(action: String, kind: String, event: InputEvent) -> Dictionary:
	if not ACTIONS.has(action) or kind not in ["keyboard","controller"] or \
			event == null or device_kind(event) != kind:
		return {"status":"invalid"}
	if event is InputEventKey:
		var key: InputEventKey = event
		if key.physical_keycode == KEY_ESCAPE or key.keycode == KEY_ESCAPE or \
				(key.keycode == 0 and key.physical_keycode == 0):
			return {"status":"reserved"}
	if event is InputEventMouseButton and \
			is_scroll_wheel_button((event as InputEventMouseButton).button_index) and \
			action not in ["zoom_in","zoom_out"]:
		return {"status":"reserved"}
	if event is InputEventJoypadMotion and \
			absf((event as InputEventJoypadMotion).axis_value) < 0.5:
		return {"status":"invalid"}
	var prior: InputEvent = binding(action,kind)
	var conflicting := ""
	for other in ACTIONS:
		if other == action:
			continue
		var bound: InputEvent = binding(other,kind)
		if bound != null and _signature(bound) == _signature(event):
			conflicting = other
			break
	# A swap must obey restrictions on the receiving action, too. Moving
	# the old Zoom wheel or protected Pause/Escape into a driving action
	# would otherwise create an unusable or conflicting binding.
	if conflicting != "":
		if prior is InputEventKey and (
			prior.keycode == KEY_ESCAPE or prior.physical_keycode == KEY_ESCAPE):
			return {"status":"reserved"}
		if prior is InputEventMouseButton and is_scroll_wheel_button(prior.button_index) and \
				conflicting not in ["zoom_in","zoom_out"]:
			return {"status":"reserved"}
		_replace_kind(conflicting,kind,prior)
	_replace_kind(action,kind,event)
	var saved := _save_bindings()
	if not saved:
		_replace_kind(action,kind,prior)
		if conflicting != "":
			_replace_kind(conflicting,kind,event)
		return {"status":"save_failed"}
	return {"status":"bound","swapped_action":conflicting}


func clear_binding(action: String, kind: String) -> bool:
	if not ACTIONS.has(action) or kind not in ["keyboard","controller"]:
		return false
	if action == "pause" and binding("pause","controller" if kind=="keyboard" else "keyboard") == null:
		return false
	var old: InputEvent = binding(action,kind)
	_replace_kind(action,kind,null)
	if _save_bindings():
		return true
	_replace_kind(action,kind,old)
	return false


func _save_bindings() -> bool:
	var file := ConfigFile.new()
	for action in ACTIONS:
		file.set_value("bindings",action,InputMap.action_get_events(action))
	return file.save(SAVE_PATH) == OK


# Compatibility with original Controls public helpers.
func axis(action: String, index: int, direction: float) -> void:
	if ACTIONS.has(action):
		rebind(action,"controller",_axis_event(index,direction))


func bind_key(action: String, key: int, save: bool = true) -> void:
	if not ACTIONS.has(action):
		return
	if save:
		rebind(action,"keyboard",_key_event(key))
	else:
		_replace_kind(action,"keyboard",_key_event(key))


func bind_event(action: String, event: InputEvent, save: bool = true) -> void:
	if not ACTIONS.has(action):
		return
	var kind := device_kind(event)
	if kind == "":
		return
	if save:
		rebind(action,kind,event)
	else:
		_replace_kind(action,kind,event)
