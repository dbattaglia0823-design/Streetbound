extends SceneTree
const Wallet=preload("res://scripts/vehicle/vehicle_ownership.gd")
const Loot=preload("res://scripts/vehicle/activity_loot.gd")
const Parts=preload("res://scripts/vehicle/upgrade_parts.gd")
var failed:=false
class TestSession extends Node:
	var hosting:=false

func check(ok:bool,label:String)->void:
	print("PASS " if ok else "FAIL ",label)
	failed=failed or not ok

func _initialize()->void:
	if OS.get_environment("STREETBOUND_WORKSHOP_TEST")!="isolated" or FileAccess.file_exists(Wallet.SAVE_PATH):
		quit(1)
		return
	var meter:=preload("res://scripts/world/competition.gd").new()
	for i in 120:meter.sample(i*.15,20,30,true,false,1.0/120)
	var first:=meter.total
	for i in 120:meter.sample(18+i*.15,20,-30,true,false,1.0/120)
	print("DRIFT ",first," ",meter.hud())
	check(first>0 and meter.total>2*first and meter.transitions==1,"controlled transition")
	var score:=meter.total
	for i in 120:meter.sample(36.0,0,50,true,false,1.0/120)
	for i in 120:meter.sample(36+i*.15,20,45,false,false,1.0/120)
	for i in 120:meter.sample(54+i*.15,20,30,true,i==0,1.0/120)
	check(meter.total==score and meter.chain==0,"stationary, off-route and collision suppression")
	check(meter.order({1:2.0,2:3.0,3:1.0})==[2,1,3],"cut by progress")
	var seam:=preload("res://scripts/world/competition.gd").new()
	check(seam.course_station(995,1000,1,true)==0,"grid behind circuit seam cannot consume lap")
	seam.previous_station=990
	check(seam.course_station(991,1000,2,true)==991 and seam.course_station(2,1000,2,true)==1002,"lap gate before seam keeps forward scoring continuous")
	check(seam.course_station(2,1000,1,true)==2,"no bonus lap without gate")
	var grid:={1:{"status":"finished","score":800,"ms":12000,"car_id":"audi-rs3"},2:{"status":"finished","score":920,"ms":14000,"car_id":"audi-rs3"}}
	var results:=preload("res://scripts/network/online_friend_race.gd").sorted_finishers(grid,true)
	var rewards=preload("res://scripts/network/online_race_rewards.gd")
	check(results[0].id==2 and rewards.confirmed_finisher(grid,results,2,true).get("place")==1 and rewards.confirmed_finisher(grid,results,2).is_empty(),"score order differs from time order")
	var race_node:=preload("res://scripts/network/online_friend_race.gd").new()
	var host:=VehicleController2D.new()
	var guest:=VehicleController2D.new()
	var session_probe:=TestSession.new()
	race_node.session=session_probe
	race_node.online_world={"local_vehicle":host,"peer_cars":{2:guest}}
	race_node.event_kind="street"
	race_node.active_reward_settings={"competition":"elimination","cut_seconds":20}
	race_node.state="running"
	race_node.street_gates.append({"position":Vector2(100,0)})
	race_node.entries={1:{"status":"racing"},2:{"status":"racing"}}
	host.position=Vector2(200,0)
	race_node._host_contest(.01)
	check(race_node.entries[2].status=="dnf" and race_node.entries[1].status=="racing","host cuts trailing driver at deadline")
	var podium:={1:{"status":"finished","ms":42000,"car_id":"audi-rs3"},2:{"status":"dnf","cut_place":2,"gate_cleared":true,"car_id":"audi-rs3","cut_ms":20000}}
	var final_times:=[{"id":1,"ms":42000}]
	check(rewards.confirmed_cut(podium,final_times,2,20).get("place")==2,"gated cut ranks after winner")
	check(rewards.confirmed_cut(podium,[],2,20).is_empty() and rewards.confirmed_cut(podium,final_times,2,21).is_empty(),"no prize on abort or premature cut")
	podium[2].gate_cleared=false
	check(rewards.confirmed_cut(podium,final_times,2,20).is_empty(),"no idle payout")
	podium[2].gate_cleared=true
	podium[3]=podium[2].duplicate()
	check(rewards.confirmed_cut(podium,final_times,2,20).is_empty(),"reject duplicate cut placements")
	podium[3]={"status":"dnf","reason":"Connection lost"}
	check(rewards.confirmed_cut(podium,final_times,3,20).is_empty(),"disconnect never pays")
	var places:=Wallet.new(false)
	var before:=places.balance
	var heat:={"competition":"elimination","cut_seconds":20,"reward_cash":1800,"first_win_reward_cash":700,"reward_player_xp":780,"enemy_starts":[{}],"id":"race-knockout"}
	places.select_series("Street Cup")
	var silver:=places.record_authored_race("solo-cut-11",20,heat,"map::race-knockout",false,0,2)
	check(silver.get("cash")==1100 and places.balance==before+1100 and places.player_xp==490 and places.tour.victories==0 and places.completed_events.is_empty() and places.tour.times.is_empty() and places.workshop.races==0,"solo placement without completion, first win, record or title")
	check(places.record_authored_race("solo-cut-11",20,heat,"map::race-knockout",false,0,2).result=="invalid_or_duplicate","duplicate solo placement blocked")
	var ticket:="d".repeat(48)
	var placed:=places.record_multiplayer_race(ticket,1,2,20000,"street",places.active_id,heat,0,"map",true)
	# Shared authored race rewards use 65% of the repeatable winner amount for second
	# place. The 700 first-win bonus and the old standalone street multiplier
	# are deliberately excluded. A cut earns placement cash/XP but no finish,
	# first-win progression, record, or part.
	check(placed.get("result")=="completed" and placed.get("cash")==1170 and placed.get("player_xp")==507 and placed.get("car_xp")==0 and placed.get("parts",[]).is_empty() and places.balance==before+1100+1170 and places.player_xp==490+507 and places.tour.victories==0 and places.workshop.races==0 and places.completed_events.is_empty() and places.tour.times.is_empty(),"online cut uses shared 65% second-place curve, no false completion/PB/part")
	check(places.record_multiplayer_race(ticket,1,2,20000,"street",places.active_id,heat,0,"map",true).result=="already_claimed","repeated placement packet cannot pay twice")
	check(places.record_authored_race("solo-win-12",40,heat,"map::race-knockout").get("cash")==2500,"first-win bonus remains available")
	var nav:=preload("res://scripts/world/race_navigation.gd").new()
	nav.setup(PackedVector2Array([Vector2.ZERO,Vector2(100,0)]))
	race_node.street_navigation=nav
	race_node.active_reward_settings={"competition":"drift","drift_from":10,"drift_to":80}
	race_node.entries[1].meter=preload("res://scripts/world/competition.gd").new()
	host.rotation=deg_to_rad(60)
	host.linear_velocity=Vector2(20,0)
	for frame in 12:
		host.position.x+=3
		race_node._host_contest(1.0/120)
	check(race_node.entries[1].score>0 and race_node._public_entries()[1].score==race_node.entries[1].score,"host projects vehicle slip onto scoring zone and replicates score")
	var held:int=race_node.entries[1].score
	host.last_contact_frame=Engine.get_physics_frames()
	host.position.x+=3
	race_node._host_contest(1.0/120)
	check(race_node.entries[1].score==held,"body contact interrupts the host combo")
	race_node.free()
	host.free()
	guest.free()
	session_probe.free()
	var w:=Wallet.new()
	check(w.select_series("Street Cup"),"begin series")
	w.car_xp[w.active_id]=90000
	for i in 2756:
		var item:=Parts.make_item("engine-street-legendary","up-%d"%(i+1),"overdrive")
		if i<2500:w.upgrade_inventory.append(item)
		else:w.reserve.append(item)
	w.next_part_uid=2757
	var race:={"loot_min":4,"loot_max":4,"loot_focus":"drift"}
	var session:="c".repeat(48)
	for i in 36:
		var receipt:=w.record_multiplayer_race(session,i+1,1,35000,"circuit",w.active_id,race)
		check(receipt.get("parts",[]).size()==1,"full inventory finish %d"%(i+1))
	w=Wallet.new()
	check(w.tour.titles==12 and w.tour.victories==36 and w.tour.parts==36,"twelve titles from 36 single rewards across reload")
	check(w.inbox.count==36 and w.inbox.pages.size()==2,"bounded pages across reload")
	if w.inbox.pages.size()!=2:
		quit(1)
		return
	var key:String=w.inbox.pages.find_key(32)
	var rows:=w.inbox.read_page(key)
	if rows.size()!=32:
		printerr("Page decode failed")
		quit(1)
		return
	var ids:=[rows[0].uid,rows[1].uid]
	check(w.claim_pending(key,ids)=="make_space","no silent overflow")
	check(w.sell_spares(["up-3","up-4","up-5"])=="sold","sell only selected spares")
	var stale:=Wallet.new()
	check(w.claim_pending(key,ids)=="claimed" and w.claim_pending(key,ids)=="stale","claim exact batch once")
	check(not stale.save(),"stale writer cannot restore claimed copies")
	w=Wallet.new()
	check(w.inbox.count==34 and w.reserve[-1]==rows[1] and w.reserve[-2]==rows[0],"exact rolls and serials in reserve")
	check(w.record_multiplayer_race(session,36,1,35000,"circuit",w.active_id,race).result=="already_claimed","reconnect rejects replay")
	check(w.install_part(w.active_id,"up-1")=="installed" and w.save_build("Street")=="saved","save owned preset")
	check(w.unequip_part(w.active_id,"engine")=="removed","return to stock")
	w=Wallet.new()
	check(w.apply_build("Street")=="installed" and w.equipped_uid(w.active_id,"engine")=="up-1" and w.sale_quote(["up-1"])==0,"reapply and protect equipped")
	w.unequip_part(w.active_id,"engine")
	w.sell_spares(["up-1"])
	check(w.apply_build("Street")=="unknown_part","no recreation of sold item")
	check(w.select_series(""),"pause personal series")
	var stage:={"series_name":"Night Shift","series_step":1,"series_length":2}
	var final:=stage.merged({"series_step":2,"loot_min":0,"loot_max":3},true)
	check(not Loot.valid({"series_name":"broken"}) and not Loot.valid(stage.merged({"series_step":3},true)),"reject malformed series")
	check(w.record_multiplayer_race(session,37,1,35000,"circuit",w.active_id,final,0,"qa").result=="completed" and w.tour.titles==12,"no out-of-order final")
	check(w.record_driving_contract("dispatch-00012","qa::contact_one","courier",stage).result=="completed","first stage through paid job")
	w=Wallet.new()
	check(w.record_multiplayer_race(session,38,1,35000,"circuit",w.active_id,final,0,"other").result=="completed" and w.tour.titles==12,"separate series by world")
	var win:=w.record_multiplayer_race(session,39,1,35000,"circuit",w.active_id,final,0,"qa")
	check(win.result=="completed" and win.parts.size()==1 and w.tour.titles==13,"online final resumes local job and awards exactly one")
	w=Wallet.new()
	check(w.record_multiplayer_race(session,39,1,35000,"circuit",w.active_id,final,0,"qa").result=="already_claimed" and w.tour.titles==13,"no duplicate title after reload")
	check(not Loot.valid({"loot_focus":"free"}) and Loot.valid(race),"validate focus")
	for focus in ["balanced","drag","drift","rally","escape"]:
		var hits:=0
		var counts:Dictionary={}
		for i in 2000:
			var raw:=Loot.item(i%5,0,"focus-%d"%i,"up-1","",focus)
			var part:=Parts.get_part(raw.template)
			counts[part.slot]=int(counts.get(part.slot,0))+1
			if part.slot in Loot.favored(focus):hits+=1
		print("FOCUS ",focus," ",JSON.stringify(counts))
		check(counts.size()==6 and (focus=="balanced" or hits>1000),"weighted, non-exclusive "+focus)
	print("OVERDRIVE: ","FAIL" if failed else "PASS")
	quit(1 if failed else 0)
