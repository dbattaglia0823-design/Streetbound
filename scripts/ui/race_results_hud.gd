extends CanvasLayer
## One scene-local, receipt-only race result. It neither grants rewards nor
## derives them from a race preview. Pending and final are distinct events.
const Parts=preload("res://scripts/vehicle/upgrade_parts.gd")
const Wallet=preload("res://scripts/vehicle/vehicle_ownership.gd")
const DISPLAY_MS:=5000
const MAX_SEEN:=256
signal card_shown
var panel:PanelContainer
var title:Label
var event_name:Label
var earnings:Label
var detail:Label
var loot:HBoxContainer
var artwork:TextureRect
var loot_name:Label
var loot_stat:Label
var art_provider:Node
var current:Dictionary={}
var _seen:Dictionary={}
var _deadline:=0
var _collection_depth:=0
var _captured_notice:=""
var _captured_excess:=0

static func find_for(node:Node)->Node:
	return node.get_tree().get_first_node_in_group("streetbound_race_results") if is_instance_valid(node) and node.is_inside_tree() else null

static func snapshot(wallet:VehicleOwnership,car_id:String)->Dictionary:
	if not is_instance_valid(wallet):return {}
	return {"cash":wallet.balance,"player_xp":wallet.player_xp,"car_xp":int(wallet.car_xp.get(car_id,0)),"underground_rep":wallet.underground_reputation}

static func actual_receipt(receipt:Dictionary,before:Dictionary,wallet:VehicleOwnership,car_id:String)->Dictionary:
	var result:=receipt.duplicate(true)
	if str(result.get("result",""))!="completed" or before.is_empty():return result
	var after:=snapshot(wallet,car_id)
	for field in ["cash","player_xp","car_xp","underground_rep"]:
		result[field]=maxi(0,int(after.get(field,0))-int(before.get(field,0)))
	return result

func begin_receipt()->void:
	if _collection_depth==0:
		_captured_notice="";_captured_excess=0
	_collection_depth+=1

func end_receipt()->Dictionary:
	_collection_depth=maxi(0,_collection_depth-1)
	return {"notice":_captured_notice,"inbox_count":_captured_excess}

func capture_notice(message:String)->bool:
	if _collection_depth<=0:return false
	_captured_notice=message.left(150)
	return true

func capture_loot(_items:Array,_held:int,excess:int)->bool:
	if _collection_depth<=0:return false
	_captured_excess=maxi(0,excess)
	return true

func _label(font_size:int,color:Color)->Label:
	var line:=Label.new();line.mouse_filter=Control.MOUSE_FILTER_IGNORE
	line.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	line.add_theme_font_size_override("font_size",font_size)
	line.add_theme_color_override("font_color",color)
	line.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	line.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	return line

func _ready()->void:
	name="RaceResultsHUD";layer=17;process_mode=Node.PROCESS_MODE_ALWAYS
	add_to_group("streetbound_race_results")
	panel=PanelContainer.new();panel.name="RaceResultCard";panel.mouse_filter=Control.MOUSE_FILTER_IGNORE
	var skin:=StyleBoxFlat.new();skin.bg_color=Color("#0c151ef5");skin.border_color=Color("#67ded7")
	skin.set_border_width_all(1);skin.border_width_top=3;skin.set_corner_radius_all(7);skin.set_content_margin_all(11.0)
	panel.add_theme_stylebox_override("panel",skin);add_child(panel)
	var box:=VBoxContainer.new();box.mouse_filter=Control.MOUSE_FILTER_IGNORE;box.add_theme_constant_override("separation",2);panel.add_child(box)
	title=_label(21,Color("#9df9d1"));title.name="RaceOutcome";box.add_child(title)
	event_name=_label(13,Color("#a9c1ce"));event_name.name="RaceName";box.add_child(event_name)
	earnings=_label(15,Color("#f2f7ff"));earnings.name="RaceEarnings";box.add_child(earnings)
	detail=_label(12,Color("#eac18a"));detail.name="RaceResultNote";box.add_child(detail)
	loot=HBoxContainer.new();loot.mouse_filter=Control.MOUSE_FILTER_IGNORE;loot.alignment=BoxContainer.ALIGNMENT_CENTER;loot.add_theme_constant_override("separation",8);box.add_child(loot)
	artwork=TextureRect.new();artwork.name="RacePartArt";artwork.mouse_filter=Control.MOUSE_FILTER_IGNORE;artwork.expand_mode=TextureRect.EXPAND_IGNORE_SIZE;artwork.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED;artwork.custom_minimum_size=Vector2(42,42);loot.add_child(artwork)
	var desc:=VBoxContainer.new();desc.mouse_filter=Control.MOUSE_FILTER_IGNORE;desc.size_flags_horizontal=Control.SIZE_EXPAND_FILL;desc.add_theme_constant_override("separation",1);loot.add_child(desc)
	loot_name=_label(14,Color.WHITE);loot_name.horizontal_alignment=HORIZONTAL_ALIGNMENT_LEFT;loot_name.name="RacePartName";desc.add_child(loot_name)
	loot_stat=_label(12,Color("#b7cad5"));loot_stat.horizontal_alignment=HORIZONTAL_ALIGNMENT_LEFT;loot_stat.name="RacePartStat";desc.add_child(loot_stat)
	get_viewport().size_changed.connect(_layout);_layout();panel.hide();set_process(false)

func _layout()->void:
	if not is_instance_valid(panel):return
	var viewport:=get_viewport().get_visible_rect().size
	var width:=clampf(viewport.x-2.0*minf(272.0,viewport.x*.285),280.0,470.0)
	panel.position=Vector2((viewport.x-width)*.5,70.0)
	panel.size=Vector2(width,0.0)
	if is_instance_valid(earnings):earnings.add_theme_font_size_override("font_size",14 if width<440 else 15)

func _show_part(part:Dictionary,count:int,inbox_count:int,final:bool)->void:
	loot.visible=true;artwork.texture=null
	if part.is_empty():
		artwork.hide();loot_stat.hide();loot_name.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
		loot_name.text="NO PART EARNED" if final else "PART: —"
		loot_name.add_theme_color_override("font_color",Color("#b7cad5"));return
	loot_name.horizontal_alignment=HORIZONTAL_ALIGNMENT_LEFT
	if is_instance_valid(art_provider):
		artwork.texture=art_provider._part_icon(art_provider._part_art_slot(part))
		artwork.modulate=art_provider._part_finish(part)
	artwork.visible=artwork.texture!=null
	var rarity:=str(part.get("rarity","Common"))
	loot_name.text="%s  •  %s%s"%[rarity.to_upper(),str(part.get("name","Upgrade")),"  +%d more"%(count-1) if count>1 else ""]
	loot_name.add_theme_color_override("font_color",Parts.rarity_color(rarity))
	var summary:=Parts.summary(part).split("   /   ",false)
	var stat:=""
	for item in summary:
		if "%" in item or "+" in item or "-" in item:stat=item;break
	if stat.is_empty() and not summary.is_empty():stat=summary[0]
	if inbox_count>0:stat+=(" · " if not stat.is_empty() else "")+"%d in Inbox"%inbox_count
	loot_stat.text=stat
	loot_stat.visible=not stat.is_empty()

func present(run_key:String,phase:String,race_title:String,outcome:String,place:int,receipt:Dictionary={},note:String="",metadata:Dictionary={})->bool:
	if run_key.is_empty() or phase not in ["awaiting","pending","saving","final"] or not is_instance_valid(panel):return false
	var dedupe:=run_key+"/"+phase
	if _seen.has(dedupe) or (phase!="final" and _seen.has(run_key+"/final")):return false
	_seen[dedupe]=true
	while _seen.size()>MAX_SEEN:_seen.erase(_seen.keys()[0])
	var settled:=phase=="final" and str(receipt.get("result",""))=="completed"
	current={"run":run_key,"phase":phase,"outcome":outcome,"place":place,"settled":settled,"cash":int(receipt.get("cash",0)) if settled else 0,"player_xp":int(receipt.get("player_xp",0)) if settled else 0,"car_xp":int(receipt.get("car_xp",0)) if settled else 0,"part":receipt.get("part",{}).duplicate(true) if settled else {},"note":note}
	var positive:=outcome in ["VICTORY","TIME TRIAL COMPLETE","DRIFT COMPLETE"] and settled
	var color:=Color("#90f0ba") if positive else Color("#ffad8a")
	if phase!="final":color=Color("#ffe088")
	title.text=("P%d  •  "%place if place>0 else "")+outcome.to_upper()
	title.add_theme_color_override("font_color",color)
	var skin:=panel.get_theme_stylebox("panel") as StyleBoxFlat;skin.border_color=color
	event_name.text=race_title
	earnings.text="%s   •   %d DRIVER XP   •   %d CAR XP"%[("+" if settled else "")+Wallet.dollars(current.cash),current.player_xp,current.car_xp]
	var info:=note
	if settled:
		if bool(receipt.get("first_win",false)):info=("FIRST WIN BONUS" if info.is_empty() else info+" · FIRST WIN BONUS")
		var rep:=int(receipt.get("underground_rep",0))
		if rep>0:info+=(" · " if not info.is_empty() else "")+"+%d REP"%rep
		if not str(metadata.get("notice","")).is_empty() and "PERSONAL BEST" in str(metadata.notice):info+=(" · " if not info.is_empty() else "")+"PERSONAL BEST"
	elif info.is_empty():info="NO REWARDS EARNED" if phase=="final" else "NO REWARDS YET"
	detail.text=info;detail.visible=not info.is_empty()
	var item_count:int=receipt.get("parts",[]).size() if settled and receipt.get("parts",[]) is Array else 0
	_show_part(current.part,item_count,int(metadata.get("inbox_count",0)),phase=="final")
	_layout();_deadline=Time.get_ticks_msec()+DISPLAY_MS;set_process(true);_update_visibility(Time.get_ticks_msec());card_shown.emit();return true

func _update_visibility(now_ms:int)->void:
	if now_ms>=_deadline:
		panel.hide();set_process(false);return
	var countdown:=get_tree().get_first_node_in_group("streetbound_race_countdown")
	var blocked:bool=get_tree().paused or (is_instance_valid(countdown) and bool(countdown.card_visible()))
	for map_hud in get_tree().get_nodes_in_group("streetbound_world_map_hud"):
		if bool(map_hud.get("large")):blocked=true;break
	panel.visible=not blocked

func _process(_dt:float)->void:_update_visibility(Time.get_ticks_msec())
