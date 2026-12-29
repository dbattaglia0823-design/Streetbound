extends VBoxContainer
## One reusable six-stat comparison component, used consistently on cars
## throughout the dealership, garage, catalogue and active upgrade pages.
const Stats=preload("res://scripts/vehicle/vehicle_performance_stats.gd")
const INK=Color("#eaf0f0")
const MUTED=Color("#b1bec3")
const ACCENT=Color("#ff9a49")
const TRACK=Color("#344147")
var _mode:Label
var _physical:Label
var _caption_labels:Dictionary={}
var _value_labels:Dictionary={}
var _bars:Dictionary={}
var _cells:Dictionary={}
var _compact:=true
var _show_numbers:=true
var _horizontal_strip:=false

func configure(compact:bool=true,show_numbers:bool=true,horizontal_strip:bool=false)->void:
	_compact=compact
	_show_numbers=show_numbers
	_horizontal_strip=horizontal_strip
	name="VehiclePerformanceStats"
	mouse_filter=Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal=Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation",3 if compact else 5)
	_mode=Label.new()
	_mode.name="RatingBasis"
	_mode.add_theme_font_size_override("font_size",10 if compact else 12)
	_mode.add_theme_color_override("font_color",MUTED)
	_mode.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(_mode)
	var grid:=GridContainer.new()
	grid.name="Ratings"
	grid.columns=6 if horizontal_strip else 2 if compact else 1
	grid.add_theme_constant_override("h_separation",9)
	grid.add_theme_constant_override("v_separation",3 if compact else 5)
	grid.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	grid.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(grid)
	for key in Stats.KEYS:
		var cell:=VBoxContainer.new()
		cell.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		cell.add_theme_constant_override("separation",1)
		cell.mouse_filter=Control.MOUSE_FILTER_PASS
		cell.tooltip_text=Stats.HELP[key]
		_cells[key]=cell
		grid.add_child(cell)
		var line:=HBoxContainer.new()
		line.add_theme_constant_override("separation",2)
		line.mouse_filter=Control.MOUSE_FILTER_IGNORE
		cell.add_child(line)
		var caption:=Label.new()
		caption.text=Stats.SHORT[key] if compact else Stats.LABELS[key]
		caption.add_theme_color_override("font_color",MUTED)
		caption.add_theme_font_size_override("font_size",10 if compact else 12)
		caption.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		caption.mouse_filter=Control.MOUSE_FILTER_IGNORE
		line.add_child(caption)
		_caption_labels[key]=caption
		var value:=Label.new()
		value.name="Rating_"+str(key)
		value.text="—"
		value.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
		value.add_theme_font_size_override("font_size",11 if compact else 13)
		value.add_theme_color_override("font_color",INK)
		value.mouse_filter=Control.MOUSE_FILTER_IGNORE
		line.add_child(value)
		_value_labels[key]=value
		var bar:=ProgressBar.new()
		bar.name="Bar_"+str(key)
		bar.max_value=10.0
		bar.step=.1
		bar.show_percentage=false
		bar.custom_minimum_size.y=3 if compact else 6
		bar.mouse_filter=Control.MOUSE_FILTER_IGNORE
		var back:=StyleBoxFlat.new()
		back.bg_color=TRACK
		back.set_corner_radius_all(1)
		var fill:=StyleBoxFlat.new()
		fill.bg_color=ACCENT
		fill.set_corner_radius_all(1)
		bar.add_theme_stylebox_override("background",back)
		bar.add_theme_stylebox_override("fill",fill)
		cell.add_child(bar)
		_bars[key]=bar
	_physical=Label.new()
	_physical.name="PhysicalNumbers"
	_physical.add_theme_font_size_override("font_size",11 if compact else 14)
	_physical.add_theme_color_override("font_color",INK)
	_physical.mouse_filter=Control.MOUSE_FILTER_IGNORE
	_physical.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	_physical.visible=show_numbers
	add_child(_physical)
	set_readable_scale(1.0)

func set_readable_scale(scale_factor:float)->void:
	if _mode==null:return
	# Dense fixed-height status panels keep the original compact sizing.
	# Cards have more room, and compensate modestly for canvas-items window scaling.
	var dense:=_compact and not _show_numbers
	var factor:=clampf(scale_factor,1.0,1.30) if _compact and _show_numbers else 1.0
	_mode.add_theme_font_size_override("font_size",roundi((10.0 if dense else 11.0 if _compact else 12.0)*factor))
	for key in Stats.KEYS:
		(_caption_labels[key] as Label).add_theme_font_size_override("font_size",roundi((10.0 if dense else 12.0)*factor))
		(_value_labels[key] as Label).add_theme_font_size_override("font_size",roundi((11.0 if dense else 14.0)*factor))
		(_bars[key] as ProgressBar).custom_minimum_size.y=roundi((3.0 if dense else 5.0 if _compact else 6.0)*factor)
	_physical.add_theme_font_size_override("font_size",roundi((13.0 if _compact else 14.0)*factor))

func show_stats(data:Dictionary,basis:String="STOCK",imperial:bool=false)->void:
	if _mode==null:configure()
	_mode.text=basis+"  /  1–10  ·  WT↑ LIGHTER" if _compact else basis+"  /  PERFORMANCE  1–10"
	tooltip_text=Stats.EXPLAIN
	for key in Stats.KEYS:
		var score:=float(data.ratings[key])
		(_value_labels[key] as Label).text="%.1f"%score
		(_bars[key] as ProgressBar).value=score
	_physical.text=Stats.numbers(data,imperial).replace("\n","    •    ") if _horizontal_strip else Stats.numbers(data,imperial)
	_cells.speed.tooltip_text=Stats.HELP.speed+"\nModeled top speed: %.0f mph / %.0f km/h."%[float(data.get("modeled_speed_mps",0.0))*2.236936,float(data.get("modeled_speed_mps",0.0))*3.6]
	_cells.acceleration.tooltip_text=Stats.HELP.acceleration+"\n%.2f m/s² modeled wheel acceleration."%float(data.get("mean_accel_mps2",0.0))
	_cells.grip.tooltip_text=Stats.HELP.grip+"\nRaw tire compound: %.2f μ; dry paved contact: %.2f μ."%[float(data.get("tire_grip",0.0)),float(data.get("dry_grip",0.0))]
	_cells.offroad.tooltip_text=Stats.HELP.offroad+"\nGravel %.2f μ | Dirt %.2f μ | Sand %.2f μ"%[float(data.get("gravel_grip",0.0)),float(data.get("dirt_grip",0.0)),float(data.get("sand_grip",0.0))]
	show()

func clear_stats()->void:
	hide()
