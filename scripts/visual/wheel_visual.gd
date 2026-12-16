extends Node2D
## Cached canvas drawing; only regenerated when size or compound changes.
@export var tire_size := Vector2(10.0,21.0)
@export_range(-1,1,2) var side := 1
var phase:=0
var tread_style := "street"

func _draw() -> void:
	var box := Rect2(-tire_size*.5,tire_size)
	var rubber := StyleBoxFlat.new()
	rubber.bg_color=Color("#222629")
	rubber.border_color=Color("#090b0d")
	rubber.set_border_width_all(1)
	rubber.set_corner_radius_all(3)
	rubber.anti_aliasing=true
	draw_style_box(rubber,box)
	var w := tire_size.x
	var h := tire_size.y
	var rotor:=Vector2(-float(side)*w*.43,0)
	draw_line(rotor-Vector2(0,h*.24),rotor+Vector2(0,h*.24),Color("#9a9fa3"),1.6,true)
	draw_line(rotor,rotor+Vector2(0,h*.14),Color("#ba4828"),1.9,true)
	var shoulder := float(side)*w*.38
	draw_line(Vector2(shoulder,-h*.34),Vector2(shoulder,h*.34),Color("#62696c"),.85,true)
	draw_rect(Rect2(Vector2(-w*.29,-h*.40),Vector2(w*.58,h*.80)),Color("#393e41"))
	if tread_style=="drag":
		# Continuous smooth rubber; no grooves or seams.
		draw_line(Vector2(-w*.12,-h*.35),Vector2(-w*.12,h*.35),Color("#4b5053"),.7,true)
		return
	var groove := Color("#101315") if phase<4 else Color("#303437")
	var edge := Color("#60676a")
	var count := 5 if tread_style in ["grip","dirt","sand"] else 6
	for i in count:
		var y := lerpf(-h*.32,h*.32,(float(i)+float(phase%4)*.25)/float(count))
		var bend := h*.045
		match tread_style:
			"grip":
				draw_polyline(PackedVector2Array([Vector2(-w*.32,y-bend),Vector2(0,y+bend),Vector2(w*.32,y-bend)]),groove,1.1,true)
			"drift":
				draw_line(Vector2(-w*.32,y+bend),Vector2(w*.32,y-bend),groove,1.15,true)
			"gravel":
				draw_line(Vector2(-w*.36,y-bend),Vector2(-w*.08,y+bend),groove,1.5,true)
				draw_line(Vector2(w*.08,y-bend),Vector2(w*.36,y+bend),groove,1.5,true)
				draw_line(Vector2(-w*.08,y+bend),Vector2(w*.08,y-bend),groove,1.1,true)
			"dirt":
				draw_polyline(PackedVector2Array([Vector2(-w*.38,y-bend),Vector2(0,y+bend*1.4),Vector2(w*.38,y-bend)]),groove,1.7,true)
			"sand":
				draw_line(Vector2(-w*.38,y-bend),Vector2(w*.38,y+bend),groove,1.8,true)
			"allround":
				draw_line(Vector2(-w*.32,y),Vector2(-w*.06,y+bend),groove,1.1,true)
				draw_line(Vector2(w*.06,y-bend),Vector2(w*.32,y),groove,1.1,true)
			_:
				draw_line(Vector2(-w*.32,y),Vector2(w*.32,y),groove,1.0,true)
		draw_line(Vector2(-w*.24,y-bend*.4-1),Vector2(-w*.08,y-bend*.4-1),edge,.55,true)
	if tread_style in ["street","allround"]:
		for x in [-w*.14,w*.14]:
			draw_line(Vector2(x,-h*.36),Vector2(x,h*.36),groove,.8,true)
