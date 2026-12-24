extends RefCounted
## Native integration tests only. Uses the pure solver's *visible* challenge
## view, then clicks actual rendered control nodes; never modifies progress,
## item contents, scores, timers or cargo. The popup's real action signal
## remains the only multiplayer command path.
const Solver=preload("res://tests/robbery_challenge_solver.gd")

static func first_collectible(game:RefCounted)->String:
	if game==null or not game.live():return ""
	for item in game.stations[game.index].items:
		if game.item_available(str(item.id)) and game.used()+int(item.weight_kg)<=game.capacity:return str(item.id)
	return ""

static func solve_popup(popup:CanvasLayer,tree:SceneTree)->bool:
	var memory:Dictionary={}
	for i in 512:
		if not is_instance_valid(popup) or popup.session==null or not popup.session.live():return false
		var tile:int=Solver.next_action(popup.session,memory)
		if tile<0:return not first_collectible(popup.session).is_empty()
		var button:=popup.root_panel.find_child("Challenge%d"%tile,true,false) as Button
		if not is_instance_valid(button) or button.disabled or not button.visible:return false
		button.pressed.emit()
		await tree.process_frame
		await tree.process_frame
	return false

static func collect_popup(popup:CanvasLayer,tree:SceneTree)->bool:
	if not is_instance_valid(popup):return false
	var id:=first_collectible(popup.session)
	if id.is_empty():return false
	var loot:=popup.root_panel.find_child("Loot"+id.replace(":","_"),true,false) as Button
	if not is_instance_valid(loot) or loot.disabled or not loot.visible:return false
	var before:int=popup.session.used()
	loot.pressed.emit();await tree.process_frame;await tree.process_frame
	return is_instance_valid(popup) and popup.session.used()>before
