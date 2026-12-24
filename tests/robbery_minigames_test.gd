extends SceneTree
const Session=preload("res://scripts/robbery/robbery_session.gd")
const Solver=preload("res://tests/robbery_challenge_solver.gd")
const RobberyPopup=preload("res://scripts/robbery/robbery_popup.gd")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Coop=preload("res://scripts/network/online_friend_robbery.gd")
var failures:=0
func check(label: String,ok: bool) -> bool:
	print("PASS " if ok else "FAIL ",label)
	if not ok:failures+=1
	return ok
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
	authority.begin({"robbery_tier":"convenience"},2500,42,1.0,100)
	predicted.begin({"robbery_tier":"convenience"},2500,42,1.0,100)
	check("remote cannot collect closed display",not authority.apply_action("collect","0:0"))
	check("remote cannot jump stations or submit money",not authority.apply_action("navigate",9) and not authority.apply_action("cash",999999))
	for model in [authority,predicted]:
		check("public deterministic challenge solves",Solver.solve(model))
		model.apply_action("collect","0:0")
	check("host independently reproduces guest loot",authority.cash()==predicted.cash() and authority.cash()>0 and not authority.apply_action("collect","0:0"))
	authority.tick(100.0)
	check("host rejects late action",not authority.apply_action("collect","0:1"))
	check("unknown tier is rejected",not Session.supports({"kind":"robbery","robbery_tier":"invalid"}))
	for tier in ["jewelry","convenience","pawn","bank","warehouse","generic"]:
		var s=Session.new()
		check(tier+" begins",s.begin({"kind":"robbery"} if tier=="generic" else {"robbery_tier":tier},10000,42,1.0,180))
		check(tier+" starts empty",s.cash()==0 and s.used()==0 and s.max_points>0)
		if tier=="bank":check("bank locked before puzzle",not s.navigate(1) and not s.collect("0:0"))
		var item: Dictionary=s.stations[0].items[0]
		check(tier+" sealed items unavailable",not s.collect(str(item.id)))
		check(tier+" legacy interaction rejected",not s.interact() and not s.rotate_tile(0) and not s.apply_action("rotate",0))
		check(tier+" puzzle completes via public actions",Solver.solve(s) and s.unlocked and s.stations[0].hits==0)
		check(tier+" completed tile replay denied",not s.apply_action("challenge",0))
		check(tier+" first item collected",s.collect(str(item.id)) and s.cash()>0)
		check(tier+" prevents double collection",not s.collect(str(item.id)))
		s.navigate(1);s.navigate(-1)
		check(tier+" retains opened state",s.stations[0].hits==0)
		check(tier+" discard returns item",s.discard(str(item.id)) and s.cash()==0 and s.collect(str(item.id)))
		for i in s.stations.size():
			check(tier+" station puzzle complete",Solver.solve(s))
			for candidate in s.stations[s.index].items.duplicate():
				s.collect(str(candidate.id))
			s.navigate(1)
		check(tier+" capacity and payout bounded",s.used()<=s.capacity and s.cash()<=10000 and s.fraction()<=1.0)
		check(tier+" timeout",s.tick(s.seconds+1.0) and not s.collect("0:1"))
		check(tier+" finish single use",s.finish()>0.0 and s.finish()==0.0)
	# Real catalog fitted capacity: sports car vs truck; no volume conversion.
	var sport:=Catalog.make_configuration(Catalog.find_by_id("mazda-mx-5-miata"))
	var truck:=Catalog.make_configuration(Catalog.find_by_id("ford-f150"))
	check("actual_catalog_cargo",sport.cargo_capacity_kg==80 and truck.cargo_capacity_kg>sport.cargo_capacity_kg)
	check("occupied_cargo_floor_and_invalid_values",Session.free_capacity_kg(80,20.2)==59 and Session.free_capacity_kg(80,90.0)==0 and Session.free_capacity_kg(80,NAN)==0 and Session.free_capacity_kg(80,-1.0)==0)
	for tier in ["generic","warehouse","convenience","jewelry","pawn","bank"]:
		var offer:Dictionary={"kind":"robbery"} if tier=="generic" else {"robbery_tier":tier}
		var small=Session.new()
		var large=Session.new()
		var full=Session.new()
		var cap:int=Session.free_capacity_kg(sport.cargo_capacity_kg,20.0)
		check(tier+"_same_site_with_different_cars",small.begin(offer,10000,71,1.0,cap) and large.begin(offer,10000,71,1.0,truck.cargo_capacity_kg) and small.stations==large.stations and small.max_points==large.max_points)
		check(tier+"_zero_and_forged_capacity_rejected",not Session.new().begin(offer,10000,71,1.0,0) and not Session.new().begin(offer,10000,71,1.0,2001))
		check(tier+"_capacity_not_replaceable_by_action",not small.apply_action("capacity",2000) and small.capacity==cap)
		check(tier+"_maximum_real_capacity_session",full.begin(offer,10000,71,1.0,2000))
		var total_weight:=0
		var total_items:=0
		for station in full.stations:
			for item in station.items:
				total_weight+=int(item.weight_kg);total_items+=1
		for game in [small,large,full]:
			for i in game.stations.size():
				check(tier+"_public_cargo_station_solved",Solver.solve(game))
				for item in game.stations[game.index].items.duplicate():
					var old_weight:int=game.used()
					var fits:bool=old_weight+int(item.weight_kg)<=game.capacity
					check(tier+"_each_weight_bounded",game.collect(str(item.id))==fits and game.used()<=game.capacity)
				game.navigate(1)
		check(tier+"_larger_cargo_never_reduces_site_value",large.used()>=small.used() and large.cash()>=small.cash() and large.cash()<=10000)
		check(tier+"_no_hidden_bag_count_limit",full.bag.size()>12 and (total_weight>2000 or (full.bag.size()==total_items and full.cash()==10000)))
		if not small.bag.is_empty():
			var returned:Dictionary=small.bag[0]
			var old_weight:int=small.used()
			check(tier+"_return_frees_exact_kg",small.discard(str(returned.id)) and small.used()==old_weight-int(returned.weight_kg))
	# Compare exact legacy item roll oracle for every tier, risk and seed.
	# Simulate a deliberate .35s per action plus one second to memorize each
	# pawn sequence and loading/navigation time, without changing durations.
	var timing:Dictionary={}
	for tier_name in Session.PROFILES:
		var total_actions:=0;var total_solved:=0;var min_remaining:=INF;var maximum_actions:=0
		for risk in ["quick","standard","maximum"]:
			for seed_value in [0,42,71,918]:
				var offer:Dictionary={"kind":"robbery","robbery_risk":risk} if tier_name=="generic" else {"robbery_tier":tier_name,"robbery_risk":risk}
				var session=Session.new()
				if not check(tier_name+" "+risk+" seeded site begins",session.begin(offer,16667,seed_value,1.0,2000)):continue
				var initial_items:Array=[]
				for station in session.stations:initial_items.append(station.items.duplicate(true))
				check(tier_name+" exact independent legacy item rolls",initial_items==legacy_items(tier_name,risk,seed_value))
				for i in session.stations.size():
					if tier_name=="pawn":session.tick(1.0)
					var okay:=Solver.solve(session,{},.35)
					check(tier_name+" cadence solvable station",okay)
					if not okay:break
					for item in session.stations[i].items.duplicate():
						if session.used()+int(item.weight_kg)>session.capacity:continue
						session.tick(.35)
						check(tier_name+" cadence legal item loading",session.collect(str(item.id)))
					if i<session.stations.size()-1:session.tick(.35);session.navigate(1)
				check(tier_name+" meaningful time left after real cadence",session.remaining>1.0 and session.points()>0 and session.used()<=2000 and session.cash()<=16667)
				total_actions+=session.challenge_actions;maximum_actions=maxi(maximum_actions,session.challenge_actions);total_solved+=1;min_remaining=minf(min_remaining,session.remaining)
		timing[tier_name]={"mean_puzzle_actions":float(total_actions)/maxi(total_solved,1),"max_puzzle_actions":maximum_actions,"min_remaining_after_loading_s":min_remaining}
	print("PUZZLE CADENCE ",JSON.stringify(timing))
	# Wrong input consumes a bounded deterministic penalty; invalid input
	# must not mutate any board state or count toward an accepted action.
	var wrong=Session.new();wrong.begin({"robbery_tier":"convenience","robbery_risk":"quick"},2500,17,1.0,100)
	var before:Dictionary=wrong.challenge_view();var clock:float=wrong.remaining
	for forged in [-1,999999,"0",0.0,{},null]:
		check("forged tile rejected without mutation",not wrong.apply_action("challenge",forged) and wrong.challenge_view()==before and wrong.remaining==clock and wrong.challenge_actions==0)
	var invalid_symbol_id:=-1
	for tile in before.tiles:
		if int(tile.symbol)!=int(before.sequence[0]):invalid_symbol_id=int(tile.id);break
	for i in 20:check("wrong valid tile accepted with feedback",wrong.apply_action("challenge",invalid_symbol_id) and not wrong.challenge_view().hint.is_empty())
	check("wrong penalty capped and progress unchanged",is_equal_approx(clock-wrong.remaining,Session.MAX_CHALLENGE_PENALTY_SECONDS) and wrong.challenge_view().progress==0)
	wrong.tick(100.0);check("late puzzle action rejected",not wrong.apply_action("challenge",invalid_symbol_id))
	var budget=Session.new();budget.begin({"robbery_tier":"warehouse"},2500,23,1.0,200)
	var low_tile:=-1
	for tile in budget.challenge_view().tiles:
		if int(tile.label)<int(budget.challenge_view().goal):low_tile=int(tile.id);break
	var budget_ok:=low_tile>=0
	for i in Session.MAX_CHALLENGE_ACTIONS:budget_ok=budget.apply_action("challenge",low_tile) and budget_ok
	check("challenge action budget fails closed",budget_ok and not budget.apply_action("challenge",low_tile) and not budget.collect("0:0"))
	# Hidden answer surfaces: the pawn sequence really disappears and the
	# bank exposes only flipped/matched shapes, even to a native client.
	var memory_game=Session.new();memory_game.begin({"robbery_tier":"pawn"},2500,11,1.0,100)
	check("pawn reveal board inaccessible before Ready",memory_game.challenge_view().phase=="reveal" and not memory_game.apply_action("challenge",0))
	check("pawn explicit Ready hides sequence",memory_game.apply_action("challenge",6) and memory_game.challenge_view().phase=="input" and memory_game.challenge_view().sequence.is_empty() and not memory_game.apply_action("challenge",6))
	var bank_game=Session.new();bank_game.begin({"robbery_tier":"bank"},2500,11,1.0,200)
	check("bank hidden board before action",bank_game.challenge_view().tiles.all(func(t:Dictionary):return int(t.symbol)==-1) and bank_game.challenge_view().sequence.is_empty())
	check("bank first flip exposes just one and denies replay",bank_game.apply_action("challenge",0) and bank_game.challenge_view().tiles.filter(func(t:Dictionary):return int(t.symbol)>=0).size()==1 and not bank_game.apply_action("challenge",0))
	# Mirror the exact public action stream at two independent authorities
	# for every puzzle, including replay, timing, collection and expiry.
	for kind in Session.PROFILES:
		var offer:Dictionary={"kind":"robbery"} if kind=="generic" else {"robbery_tier":kind}
		var host=Session.new();var guest=Session.new()
		host.begin(offer,9999,821,1.0,300);guest.begin(offer,9999,821,1.0,300)
		var memory:Dictionary={}
		var mirrored:=true
		for i in host.stations.size():
			var copy_view:Dictionary=host.challenge_view()
			var unchanged:Dictionary=guest.challenge_view()
			copy_view.tiles.clear();copy_view.sequence.clear();copy_view.hint="forged"
			mirrored=mirrored and host.challenge_view()==unchanged
			for forged in [-1,999,"0",0.5,{},null]:
				mirrored=mirrored and not host.apply_action("challenge",forged) and host.challenge_view()==guest.challenge_view()
			for step in 64:
				if host.challenge_view().phase=="complete":break
				var tile:=Solver.next_action(host,memory)
				if tile<0:mirrored=false;break
				host.tick(.28);guest.tick(.28)
				mirrored=host.apply_action("challenge",tile) and guest.apply_action("challenge",tile) and mirrored and host.challenge_view()==guest.challenge_view() and is_equal_approx(host.remaining,guest.remaining)
			mirrored=mirrored and host.challenge_view().phase=="complete" and not host.apply_action("challenge",0)
			for item in host.stations[i].items.duplicate():
				if host.used()+int(item.weight_kg)>host.capacity:continue
				var id:String=item.id
				mirrored=host.collect(id) and guest.collect(id) and not host.collect(id) and mirrored
			if i<host.stations.size()-1:mirrored=host.navigate(1) and guest.navigate(1) and mirrored
		host.tick(100.0);guest.tick(100.0)
		check(kind+" exact public host replay, timeout and view immutability",mirrored and host.bag==guest.bag and host.cash()==guest.cash() and host.challenge_actions==guest.challenge_actions and not host.apply_action("challenge",0) and not host.collect("0:0"))
	# Wrong input of distinct challenge kinds: generic target mismatch,
	# warehouse arithmetic overshoot, memory retry, and bank pair mismatch.
	var pattern=Session.new();pattern.begin({"kind":"robbery"},3000,33,1.0,200)
	var view:Dictionary=pattern.challenge_view();var bad_id:=-1
	for tile in view.tiles:
		if int(tile.symbol)!=int(view.sequence[0]):bad_id=int(tile.id);break
	check("generic wrong shape feedback without unlock",pattern.apply_action("challenge",bad_id) and pattern.challenge_view().progress==0 and pattern.challenge_penalty>0 and not pattern.collect("0:0"))
	var sum_game=Session.new();var overshoot:Array=[]
	for seed_value in 16:
		sum_game.begin({"robbery_tier":"warehouse"},3000,seed_value,1.0,200)
		var sum_view:Dictionary=sum_game.challenge_view()
		overshoot=overshoot_path(sum_view.tiles,int(sum_view.goal),0,[])
		if not overshoot.is_empty():break
	var over_ok:=not overshoot.is_empty()
	for id in overshoot:over_ok=sum_game.apply_action("challenge",id) and over_ok
	check("warehouse overshoot clears choice and penalizes",over_ok and sum_game.challenge_view().value==0 and sum_game.challenge_penalty>0 and not sum_game.collect("0:0"))
	var pawn=Session.new();pawn.begin({"robbery_tier":"pawn"},3000,33,1.0,200)
	var memorized:Array=pawn.challenge_view().sequence
	pawn.apply_action("challenge",6)
	var wrong_memory_id:=-1
	for tile in pawn.challenge_view().tiles:
		if int(tile.symbol)!=int(memorized[0]):wrong_memory_id=int(tile.id);break
	check("pawn wrong memory restarts reveal with penalty",pawn.apply_action("challenge",wrong_memory_id) and pawn.challenge_view().phase=="reveal" and pawn.challenge_view().progress==0 and pawn.challenge_penalty>0)
	var pair=Session.new();var pair_mismatch:=false
	for seed_value in 16:
		pair.begin({"robbery_tier":"bank"},3000,seed_value,1.0,200)
		pair.apply_action("challenge",0);pair.apply_action("challenge",1)
		if pair.challenge_penalty>0:pair_mismatch=true;break
	check("bank mismatch discloses only attempted pair and penalizes",pair_mismatch and pair.challenge_view().tiles.filter(func(t:Dictionary):return int(t.symbol)>=0).size()==2 and pair.challenge_view().progress==0 and not pair.unlocked)
	var turn=Session.new();turn.begin({"robbery_tier":"jewelry"},3000,33,1.0,200)
	for step in 3:
		if turn.challenge_view().tiles[0].disabled:break
		turn.apply_action("challenge",0)
	check("aligned geometric tile rejects surplus rotation",turn.challenge_view().tiles[0].disabled and not turn.apply_action("challenge",0) and turn.challenge_view().progress==1)
	var popup=RobberyPopup.new()
	root.add_child(popup)
	check("popup opens and pauses world",popup.start({"robbery_tier":"jewelry"},10000,42,1.0,"Test",true,100) and paused)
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
	check("online modal does not pause world",shared_popup.start({"robbery_tier":"warehouse"},10000,42,1.0,"Online",false,300) and not paused)
	var prior: float=shared_popup.session.remaining
	shared_popup._process(0.25)
	check("online modal timer runs",shared_popup.session.remaining<prior and not paused)
	shared_popup.cancel()
	check("online cancellation leaves world unpaused",not paused)
	await process_frame
	print("ROBBERY MINIGAMES: ", "PASS" if failures==0 else str(failures))
	quit(0 if failures==0 else 1)

func legacy_items(tier:String,risk:String,seed_value:int)->Array:
	var r:=RandomNumberGenerator.new();r.seed=seed_value
	var profile:Dictionary=Session.PROFILES[tier]
	var factor:float=float({"quick":.65,"standard":1.0,"maximum":1.35}[risk])
	var site:Array=[]
	for i in profile.stations.size():
		var items:Array[Dictionary]=[]
		for j in range(5 if tier=="convenience" else 6):
			var item:Array=profile.items[r.randi_range(0,profile.items.size()-1)]
			items.append({"id":"%d:%d"%[i,j],"name":item[0],"points":int(item[1])+r.randi_range(0,3),"weight_kg":ceili(float(item[2])*float(profile.kg_per_unit)*factor),"art":item[3]})
		site.append(items)
	return site

func overshoot_path(tiles:Array,goal:int,total:int,used:Array)->Array:
	for tile in tiles:
		if int(tile.id) in used:continue
		var next:=total+int(tile.label)
		if next>goal:return used+[int(tile.id)]
		if next<goal:
			var result:=overshoot_path(tiles,goal,next,used+[int(tile.id)])
			if not result.is_empty():return result
	return []
