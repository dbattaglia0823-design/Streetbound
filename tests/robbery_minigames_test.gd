extends SceneTree
const Session=preload("res://scripts/robbery/robbery_session.gd")
const RobberyPopup=preload("res://scripts/robbery/robbery_popup.gd")
const Coop=preload("res://scripts/network/online_friend_robbery.gd")
var failures:=0
func check(label: String,ok: bool) -> void:
	print("PASS " if ok else "FAIL ",label)
	if not ok:failures+=1
func _initialize() -> void:
	call_deferred("run")
func run() -> void:
	check("ordinary contracts do not use minigames",not Session.supports({"kind":"courier"}) and not Session.supports({"kind":"getaway"}))
	check("first guest can claim minigame",Coop.first_arrival({7:120.0})==7)
	check("first host can claim minigame",Coop.first_arrival({1:120.0})==1)
	check("same tick uses distance then peer id",Coop.first_arrival({1:120.0,7:20.0})==7 and Coop.first_arrival({7:20.0,1:20.0})==1)
	check("no stopped participant no claim",Coop.first_arrival({})==0)
	var authority=Session.new()
	var predicted=Session.new()
	authority.begin({"robbery_tier":"convenience"},2500,42)
	predicted.begin({"robbery_tier":"convenience"},2500,42)
	check("remote cannot collect closed display",not authority.apply_action("collect","0:0"))
	check("remote cannot jump stations or submit money",not authority.apply_action("navigate",9) and not authority.apply_action("cash",999999))
	for model in [authority,predicted]:
		model.apply_action("interact",null)
		model.apply_action("collect","0:0")
	check("host independently reproduces guest loot",authority.cash()==predicted.cash() and authority.cash()>0 and not authority.apply_action("collect","0:0"))
	authority.tick(100.0)
	check("host rejects late action",not authority.apply_action("collect","0:1"))
	check("unknown tier is rejected",not Session.supports({"kind":"robbery","robbery_tier":"invalid"}))
	for tier in ["jewelry","convenience","pawn","bank","warehouse","generic"]:
		var s=Session.new()
		check(tier+" begins",s.begin({"kind":"robbery"} if tier=="generic" else {"robbery_tier":tier},10000,42))
		check(tier+" starts empty",s.cash()==0 and s.used()==0 and s.max_points>0)
		if tier=="bank":
			check("bank locked before puzzle",not s.navigate(1) and not s.collect("0:0"))
			for i in s.circuit.size():
				for j in 4:
					if s.circuit[i]==s.targets[i]:break
					s.rotate_tile(i)
			check("bank puzzle unlocks",s.unlocked)
		var item: Dictionary=s.stations[0].items[0]
		if s.stations[0].hits>0:
			check(tier+" sealed items unavailable",not s.collect(str(item.id)))
			s.selected_tool="Wrong"
			check(tier+" wrong tool rejected",not s.interact())
			s.selected_tool=s.tool
			while s.stations[0].hits>0:s.interact()
		check(tier+" first item collected",s.collect(str(item.id)) and s.cash()>0)
		check(tier+" prevents double collection",not s.collect(str(item.id)))
		s.navigate(1);s.navigate(-1)
		check(tier+" retains opened state",s.stations[0].hits==0)
		check(tier+" discard returns item",s.discard(str(item.id)) and s.cash()==0 and s.collect(str(item.id)))
		for i in s.stations.size():
			while s.stations[s.index].hits>0:s.interact()
			for candidate in s.stations[s.index].items.duplicate():
				s.collect(str(candidate.id))
			s.navigate(1)
		check(tier+" capacity and payout bounded",s.used()<=s.capacity and s.cash()<=10000 and s.fraction()<=1.0)
		check(tier+" timeout",s.tick(s.seconds+1.0) and not s.collect("0:1"))
		check(tier+" finish single use",s.finish()>0.0 and s.finish()==0.0)
	var popup=RobberyPopup.new()
	root.add_child(popup)
	check("popup opens and pauses world",popup.start({"robbery_tier":"jewelry"},10000,42,1.0,"Test") and paused)
	for i in 4:await process_frame
	var score:Label=popup.score_label
	var header:HBoxContainer=score.get_parent()
	var score_width:=score.get_theme_font("font").get_string_size(score.text,HORIZONTAL_ALIGNMENT_LEFT,-1,score.get_theme_font_size("font_size")).x
	check("score and timer retain one-line readouts",score.autowrap_mode==TextServer.AUTOWRAP_OFF and popup.timer_label.autowrap_mode==TextServer.AUTOWRAP_OFF and score.get_line_count()==1)
	check("score has actual text width and compact header",score.size.x>=score_width-1.0 and header.size.y<45)
	popup.cancel()
	check("cancel restores pause state",not paused)
	await process_frame
	var shared_popup=RobberyPopup.new()
	root.add_child(shared_popup)
	check("online modal does not pause world",shared_popup.start({"robbery_tier":"warehouse"},10000,42,1.0,"Online",false) and not paused)
	var prior: float=shared_popup.session.remaining
	shared_popup._process(0.25)
	check("online modal timer runs",shared_popup.session.remaining<prior and not paused)
	shared_popup.cancel()
	check("online cancellation leaves world unpaused",not paused)
	await process_frame
	print("ROBBERY MINIGAMES: ", "PASS" if failures==0 else str(failures))
	quit(0 if failures==0 else 1)
