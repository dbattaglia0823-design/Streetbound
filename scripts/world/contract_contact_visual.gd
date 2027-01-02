extends Node2D
## Small photo-real top-down contact NPC. A roadside interaction point, not
## an on-foot controller or collidable prop. Each contact still belongs to
## its authored road grade.
const PERSON_TEXTURE := preload("res://assets/environment/characters/Contract Contact.webp")
const PERSON_SIZE := Vector2(13.0, 11.53) # 0.65m wide at 20 px/m, native aspect
const PALETTE := {
	"racing":Color("#ae5938"),
	"street":Color("#526e9e"),
	"business":Color("#3c4e57"),
	"mechanic":Color("#bb7a35"),
	"casual":Color("#778957")
}
var contact_name := "Contact"
var contact_style := "street"
var road_layer:=0
var world:Node2D

func _ready() -> void:
	name="ContractContact"
	z_as_relative=false
	z_index=51 if road_layer<0 else 11+road_layer*16
	_process(0.0)
	queue_redraw()

func _process(_dt:float)->void:
	if not is_instance_valid(world):return
	var viewed:=int(world.get("viewed_road_layer"))
	visible=viewed==road_layer

## Shared by the runtime and editor. Use the same footprint as scenery
## pedestrians; texture has a tight transparent silhouette and no scenery.
static func draw_person(canvas: CanvasItem, at: Vector2) -> void:
	canvas.draw_texture_rect(PERSON_TEXTURE,Rect2(at-PERSON_SIZE*0.5,PERSON_SIZE),false)

func _draw() -> void:
	var accent: Color = PALETTE.get(contact_style,PALETTE.street)
	# Subtle grounded ring and contact shadow keep the person's original art
	# recognizable. The previous full-size colored cartoon pad is gone.
	draw_circle(Vector2(0,1),8.8,Color(0.03,0.05,0.07,0.34))
	draw_arc(Vector2(0,1),8.5,0.0,TAU,28,Color(accent.r,accent.g,accent.b,0.85),1.3,true)
	draw_person(self,Vector2.ZERO)
	# Preserve the distinct interaction beacon without covering the person.
	draw_circle(Vector2(10,-11),4.8,Color("#e5b45b"))
	draw_line(Vector2(10,-13.5),Vector2(10,-10),Color("#242f32"),1.3,true)
	draw_circle(Vector2(10,-8.4),0.7,Color("#242f32"))
