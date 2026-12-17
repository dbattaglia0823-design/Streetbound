extends VBoxContainer
const Loot=preload("res://scripts/vehicle/activity_loot.gd")
var focus_choice:=OptionButton.new()
const Competition=preload("res://scripts/world/competition.gd")
var competition:=OptionButton.new()
var fields:Dictionary={}
var chain:=LineEdit.new()
var step_row:=HBoxContainer.new()
var stage:=SpinBox.new()
var length_box:=SpinBox.new()
var rotation_toggle:=CheckBox.new()
var policy:=OptionButton.new()
var quality:=OptionButton.new()
var grade:=OptionButton.new()
var mode:=OptionButton.new()
var low:=SpinBox.new()
var high:=SpinBox.new()
var output:=Label.new()
var context:Callable
var race:=false

func setup(for_race:bool,read:Callable)->void:
	context=read
	race=for_race
	if race:
		for caption in ["Standard race","Drift · solo grid","Elimination · AI grid","Rally","Off-road"]:competition.add_item(caption)
		competition.item_selected.connect(refresh)
		add_child(competition)
		for key in Competition.FIELDS:
			var field:=SpinBox.new()
			field.prefix={"drift_from":"From %","drift_to":"To %","drift_goal":"Target","cut_seconds":"Cut every (s)"}[key]
			field.min_value=Competition.FIELDS[key][0]
			field.max_value=Competition.FIELDS[key][1]
			fields[key]=field
			add_child(field)
			field.value_changed.connect(refresh)
	else:competition.free()
	for pair in [[policy,["Automatic parts","Parts off","Set quantity"]],[quality,["Standard quality","Quality −1 tier","Quality +1 tier"]],[grade,["Any class","E","D","C","B","A","S"]],[mode,["Recommend only","Require stock class","Require tuned class"]]]:
		var option:OptionButton=pair[0]
		for caption in pair[1]:option.add_item(caption)
		option.item_selected.connect(refresh)
		add_child(option)
	for choice in Loot.FOCUS:focus_choice.add_item("Focus · "+str(choice).capitalize())
	focus_choice.item_selected.connect(refresh)
	add_child(focus_choice)
	rotation_toggle.text="Include in rotation"
	add_child(rotation_toggle)
	chain.placeholder_text="Series name (optional)"
	chain.max_length=28
	chain.tooltip_text="Same name and length across races and repeatable jobs. Use letters, digits, spaces, - or _."
	add_child(chain)
	chain.text_changed.connect(refresh)
	add_child(step_row)
	for box in [stage,length_box]:
		box.min_value=1 if box==stage else 2
		box.max_value=16
		box.prefix="Stage" if box==stage else "of"
		box.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		step_row.add_child(box)
		box.value_changed.connect(refresh)
	var row:=HBoxContainer.new()
	add_child(row)
	for box in [low,high]:
		box.prefix="Min" if box==low else "Max"
		box.max_value=4
		box.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		box.value_changed.connect(refresh)
		row.add_child(box)
	high.set_value_no_signal(1)
	output.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	output.custom_minimum_size.x=178
	add_child(output)

func restore(e:Dictionary)->void:
	if race:
		competition.select(maxi(0,Competition.TYPES.find(e.get("competition","standard"))))
		for key in fields:fields[key].set_value_no_signal(e.get(key,{"drift_from":0,"drift_to":100,"drift_goal":500,"cut_seconds":30}[key]))
	chain.text=e.get("series_name","")
	length_box.set_value_no_signal(e.get("series_length",2))
	stage.max_value=length_box.value
	stage.set_value_no_signal(e.get("series_step",1))
	rotation_toggle.button_pressed=e.get("rotation_enabled",true)
	focus_choice.select(maxi(0,Loot.FOCUS.find(e.get("loot_focus","auto"))))
	policy.select(0 if not e.has("loot_max") else 1 if int(e.loot_max)==0 else 2)
	low.max_value=4
	low.set_value_no_signal(int(e.get("loot_min",0)))
	high.set_value_no_signal(maxi(1,int(e.get("loot_max",1))))
	quality.select([0,-1,1].find(int(e.get("loot_quality",0))))
	grade.select(1+Loot.GRADES.find(e.get("recommended_grade","")))
	mode.select(maxi(0,Loot.MODES.find(e.get("class_rule","none"))))
	refresh()

func write(e:Dictionary)->void:
	for field in ["loot_min","loot_max","loot_quality","recommended_grade","class_rule"]:e.erase(field)
	if race:
		e.erase("competition")
		if competition.selected>0:e.competition=Competition.TYPES[competition.selected]
		for key in fields:
			e.erase(key)
			fields[key].visible=competition.selected==(2 if key=="cut_seconds" else 1)
			if fields[key].visible:e[key]=int(fields[key].value)
	for key in ["series_name","series_length","series_step"]:e.erase(key)
	if not chain.text.strip_edges().is_empty():
		e.series_name=chain.text.strip_edges()
		e.series_step=int(stage.value)
		e.series_length=int(length_box.value)
	e.erase("rotation_enabled")
	if not rotation_toggle.button_pressed:e.rotation_enabled=false
	e.erase("loot_focus")
	if focus_choice.selected>0:e.loot_focus=Loot.FOCUS[focus_choice.selected]
	if policy.selected!=0:
		e.loot_max=0 if policy.selected==1 else int(high.value)
		e.loot_min=mini(e.loot_max,int(low.value))
	if quality.selected>0:e.loot_quality=[0,-1,1][quality.selected]
	if grade.selected>0:
		e.recommended_grade=Loot.GRADES[grade.selected-1]
		if race and mode.selected>0:e.class_rule=Loot.MODES[mode.selected]

func refresh(_arg:Variant=null)->void:
	step_row.visible=not chain.text.strip_edges().is_empty()
	stage.max_value=length_box.value
	low.get_parent().visible=policy.selected==2
	low.max_value=high.value
	mode.visible=race and grade.selected>0
	if not context.is_valid():return
	var data:Dictionary=context.call()
	write(data)
	if not preload("res://scripts/vehicle/overdrive_series.gd").valid_stage(data):
		output.text="Use a valid series name and repeatable stages."
		return
	output.text=Loot.preview(data,str(data.get("kind","")),race)
