extends Node2D
## Sparse shared flow overlay: the original art stays in the static scenery
## canvas. TIME animates only the water, never the cliff; no per-frame CPU
## callbacks, particles, gameplay triggers or collision geometry.
const PATH:="Map Building Assets/Nature/Rock Waterfall.webp"
const Art=preload("res://scripts/world/coast_art.gd")
const Scenery=preload("res://scripts/world/coast_scenery.gd")
const PPM:=20.0
const Flow=preload("res://scripts/world/waterfall_flow.gdshader")
static var shared_material:ShaderMaterial
var prop_list:Array[Dictionary]=[]
var origin_m:=Vector2.ZERO
var road_layer:=0

static func matches(prop:Dictionary)->bool:
	return str(prop.get("asset_path",""))==PATH

func _ready()->void:
	if shared_material==null:
		shared_material=ShaderMaterial.new()
		shared_material.shader=Flow
	material=shared_material
	queue_redraw()

func _draw()->void:
	for prop in prop_list:
		if Scenery.editor_hidden.has(Scenery.editor_key(prop)):continue
		var tex:=Art.project_sprite(PATH)
		if tex==null:continue
		var pos:Vector2=(Vector2(float(prop.p[0]),float(prop.p[1]))-origin_m)*PPM
		var size:=Vector2(float(prop.size[0]),float(prop.size[1]))*PPM
		draw_set_transform(pos,float(prop.angle))
		draw_texture_rect(tex,Rect2(-size*.5,size),false)
	draw_set_transform(Vector2.ZERO)
