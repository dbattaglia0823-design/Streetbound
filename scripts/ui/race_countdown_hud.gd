extends CanvasLayer
## Presentation only: the real race director owns the countdown and green.
## Guests may estimate the remaining seconds, never release a car or show
## GO until the authoritative race state itself changes to running.
const GO_MS:=700
const DISCOVERY_INTERVAL:=.05
const INK:=Color("#faf8f2")
const AMBER:=Color("#ffb65d")
const GREEN:=Color("#8df5b8")
signal layout_changed

var game:Node
var player:VehicleController2D
var panel:Panel
var number:Label
var _skin:StyleBoxFlat
var _race:Node
var _online:=false
var _online_run:=-1
var _solo_run:=""
var _waiting_for_green:=false
var _last_number:=4
var _go_until:=0
var _scan_clock:=0.0

func _ready()->void:
	name="RaceCountdownHUD"
	layer=17
	process_mode=Node.PROCESS_MODE_ALWAYS
	add_to_group("streetbound_race_countdown")
	panel=Panel.new();panel.name="RaceCountdownCard";panel.mouse_filter=Control.MOUSE_FILTER_IGNORE
	_skin=StyleBoxFlat.new();_skin.bg_color=Color(.035,.049,.063,.84);_skin.border_color=AMBER
	_skin.set_border_width_all(1);_skin.border_width_top=3;_skin.set_corner_radius_all(5)
	panel.add_theme_stylebox_override("panel",_skin);add_child(panel)
	number=Label.new();number.name="RaceCountdownNumber";number.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	number.vertical_alignment=VERTICAL_ALIGNMENT_CENTER;number.mouse_filter=Control.MOUSE_FILTER_IGNORE;number.clip_text=true
	number.add_theme_color_override("font_color",INK)
	number.add_theme_color_override("font_outline_color",Color("#0b1016"));number.add_theme_constant_override("outline_size",4)
	panel.add_child(number)
	get_viewport().size_changed.connect(_layout)
	_layout();panel.hide()

func _layout()->void:
	if not is_instance_valid(panel):return
	var view:=get_viewport().get_visible_rect().size
	var width:=clampf(view.x*.15,116.0,172.0)
	var height:=clampf(view.y*.145,83.0,112.0)
	# The normal top-right minimap occupies its fixed 268px margin.
	# Keep the centered card clear at compact desktop widths; below the
	# supported compact layout, move just below the minimap if necessary.
	var safe_width:=view.x-2.0*276.0
	var top:=40.0
	if safe_width>=84.0:width=minf(width,safe_width)
	elif view.x<720.0:top=minf(276.0,maxf(40.0,view.y-height-24.0))
	panel.position=Vector2((view.x-width)*.5,top)
	panel.size=Vector2(width,height)
	var font:=number.get_theme_font("font")
	var nominal:=roundi(height*(.8 if number.text.length()<=2 else .40))
	var measured:=font.get_string_size(number.text,HORIZONTAL_ALIGNMENT_LEFT,-1,nominal)
	var factor:=minf(1.0,minf((width-14.0)/maxf(1.0,measured.x),(height-8.0)/maxf(1.0,font.get_height(nominal))))
	number.add_theme_font_size_override("font_size",maxi(12,floori(nominal*factor)))
	number.position=Vector2(3,0);number.size=Vector2(width-6,height)
	layout_changed.emit()

func card_visible()->bool:
	return visible and is_instance_valid(panel) and panel.visible

func _display(value:String,allowed:bool)->void:
	var shown:=not value.is_empty() and allowed
	if number.text!=value:
		number.text=value
		var green:=value=="GO"
		number.add_theme_color_override("font_color",GREEN if green else INK)
		_skin.border_color=GREEN if green else AMBER
		_layout()
	if panel.visible!=shown:
		panel.visible=shown
		layout_changed.emit()

func _forget()->void:
	_race=null;_online=false;_online_run=-1;_solo_run="";_waiting_for_green=false;_last_number=4;_go_until=0;_scan_clock=0.0

func _session()->Node:
	return game.get("online_session") as Node if is_instance_valid(game) else null

func _local_online_participant(session:Node,phase:String)->bool:
	if not is_instance_valid(session) or not bool(session.active) or bool(session.reconnecting) or not is_instance_valid(_race):return false
	if int(_race.race_id)!=_online_run:return false
	var mine:Dictionary=_race.entries.get(int(session.own_id()),{})
	return str(mine.get("status",""))==phase

func _discover(session:Node)->void:
	if is_instance_valid(session) and bool(session.active):
		var network:Node=game.get("online_world")
		var friend:Node=network.get("friend_race") if is_instance_valid(network) else null
		if is_instance_valid(friend) and str(friend.state)=="countdown" and not bool(session.reconnecting) and bool(friend.input_locked(int(session.own_id()))):
			_race=friend;_online=true;_online_run=int(friend.race_id)
		return
	# Several authored events may exist, but only the local driver's
	# current staged event can own the countdown.
	for race in get_tree().get_nodes_in_group("streetbound_race"):
		if is_instance_valid(race) and race.get("player")==player and str(race.get("state"))=="countdown":
			_race=race;_online=false;_solo_run=str(race.get("_run_id"));return

func _allowed()->bool:
	var navigation:=get_node_or_null("/root/MenuNavigation")
	return not get_tree().paused and (not is_instance_valid(navigation) or not navigation.blocks_driving())

func _process(dt:float)->void:
	if not is_instance_valid(game) or not is_instance_valid(player):
		_forget();_display("",false);return
	var split:Node=game.get("local_split_screen")
	# Current local split-screen explicitly disables solo race directors.
	# Do not show the other driver's timer or fabricate an inactive event.
	if is_instance_valid(split) and bool(split.active):
		_forget();_display("",false);return
	var session:=_session()
	if _online and (not is_instance_valid(session) or not bool(session.active) or bool(session.reconnecting) or not is_instance_valid(_race) or int(_race.race_id)!=_online_run):
		_forget()
	if is_instance_valid(_race) and not _online and (str(_race.get("_run_id"))!=_solo_run or (is_instance_valid(session) and bool(session.active))):_forget()
	if not is_instance_valid(_race):
		_scan_clock-=dt
		if _scan_clock<=0.0:
			_scan_clock=DISCOVERY_INTERVAL;_discover(session)
		if not is_instance_valid(_race):
			_display("",false);return
	var state:=str(_race.state)
	var now:=Time.get_ticks_msec()
	if state=="countdown":
		if _online and not _local_online_participant(session,"staged"):
			_forget();_display("",false);return
		if _go_until>0:_go_until=0;_last_number=4;_waiting_for_green=false
		var remaining:=float(_race.countdown) if not _online else float(int(_race.countdown_deadline if session.hosting else _race._client_countdown_end_ms)-now)*.001
		# The online 4.5s staging interval is READY, then 3/2/1.
		# A corrected/slewed client estimate can never count backward.
		var digit:=clampi(ceili(remaining),1,4)
		_last_number=mini(_last_number,digit)
		if remaining<=0.0:_waiting_for_green=true
		var value:="WAIT" if _waiting_for_green else ("READY" if _last_number>3 else str(_last_number))
		_display(value,_allowed())
		return
	if state=="running" and (not _online or _local_online_participant(session,"racing")):
		if _go_until==0:_go_until=now+GO_MS
		if now<_go_until:
			_display("GO",_allowed());return
	# Cancelled/aborted/completed/disconnected or GO expired: no stale text.
	_forget();_display("",false)
