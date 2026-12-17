extends VBoxContainer
const Loot=preload("res://scripts/vehicle/activity_loot.gd")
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
	for pair in [[policy,["Automatic parts","Parts off","Set quantity"]],[quality,["Standard quality","Quality −1 tier","Quality +1 tier"]],[grade,["Any class","E","D","C","B","A","S"]],[mode,["Recommend only","Require stock class","Require tuned class"]]]:
		var option:OptionButton=pair[0]
		for caption in pair[1]:option.add_item(caption)
		option.item_selected.connect(refresh)
		add_child(option)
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
	if policy.selected!=0:
		e.loot_max=0 if policy.selected==1 else int(high.value)
		e.loot_min=mini(e.loot_max,int(low.value))
	if quality.selected>0:e.loot_quality=[0,-1,1][quality.selected]
	if grade.selected>0:
		e.recommended_grade=Loot.GRADES[grade.selected-1]
		if race and mode.selected>0:e.class_rule=Loot.MODES[mode.selected]

func refresh(_arg:Variant=null)->void:
	low.get_parent().visible=policy.selected==2
	low.max_value=high.value
	mode.visible=race and grade.selected>0
	if not context.is_valid():return
	var data:Dictionary=context.call()
	write(data)
	output.text=Loot.preview(data,str(data.get("kind","")),race)
