extends Node2D
## A visual-only ring around the real map. Extend the topmost terrain at
## each boundary interval, including ocean, beaches and land. Never change
## the world archive, surface lookup, collisions, traffic or minimap.
const Ground=preload("res://scripts/world/coast_chunk.gd")
const HeightField=preload("res://scripts/world/authored_height_field.gd")
const PPM:=20.0
# More than the view radius at the widest supported driving-camera zoom,
# even on ultrawide displays. A fixed ring costs no streamed chunks.
const EXTENSION_M:=2048.0
const INSET_M:=0.001
var patches: Array[Dictionary]=[]


func configure(data: Dictionary,height_tex: Texture2D=null) -> void:
	var size_m:=Vector2(float(data.size[0]),float(data.size[1]))
	patches=build_patches(size_m,data.get("terrain",[]),bool(data.get("editor_custom_test_drive",false)) or bool(data.get("editor_published_world",false)))
	z_index=-19 # Below all streamed terrain (-6 chunk + -12 ground).
	var base: ShaderMaterial=preload("res://scripts/world/mountain_ground.tres")
	if height_tex!=null:
		base=base.duplicate() as ShaderMaterial
		HeightField.bind_material(base,height_tex,size_m)
	material=base
	queue_redraw()


## Match the terrain order used by both Python bakers. In custom maps the
## base is always below authored regions, including negative draw orders.
static func _ordered_regions(source: Array,custom_base: bool) -> Array[Dictionary]:
	# Keep the custom base out of the sort entirely, so negative authored
	# layers remain on top of the base regardless of comparison order.
	var order: Array=range(1 if custom_base else 0,source.size())
	order.sort_custom(func(a: int,b: int)->bool:
		var first:=int(source[a].get("editor_draw_order",-1))
		var second:=int(source[b].get("editor_draw_order",-1))
		return a<b if first==second else first<second)
	if custom_base and not source.is_empty():order.push_front(0)
	var regions: Array[Dictionary]=[]
	for index in order:
		var raw: Dictionary=source[index]
		var polygon:=PackedVector2Array()
		for point in raw.get("points",[]):polygon.append(Vector2(float(point[0]),float(point[1])))
		if polygon.size()<3:continue
		regions.append({"shape":polygon,"kind":str(raw.get("kind","grass")),"color":Color(str(raw.get("color","a3b789")))})
	return regions


## Half-open ray crossing uses the same axis-intersection rule as the
## boundary scan. Avoid approximate edge intersections for tiny insets.
static func _inside(at: Vector2,polygon: PackedVector2Array) -> bool:
	var inside:=false
	for i in polygon.size():
		var a:=polygon[i]
		var b:=polygon[(i+1)%polygon.size()]
		if (a.y>at.y)==(b.y>at.y):continue
		var x: float=a.x+(float(at.y)-a.y)*(float(b.x)-a.x)/(float(b.y)-a.y)
		if at.x<x:inside=not inside
	return inside


static func _material_at(at: Vector2,regions: Array[Dictionary]) -> Dictionary:
	for i in range(regions.size()-1,-1,-1):
		if _inside(at,regions[i].shape):return regions[i]
	return {"kind":"grass","color":Color("a3b789")}


static func _append_patch(output: Array[Dictionary],rect: Rect2,style: Dictionary) -> void:
	if rect.has_area():output.append({"rect":rect,"kind":style.kind,"color":style.color})


## Intersect an inward-offset scanline with all authored region edges.
## Between successive intersections, the visible material cannot change.
## Adjacent equal-material intervals collapse to one rectangle.
static func _edge_patches(output: Array[Dictionary],regions: Array[Dictionary],size_m: Vector2,horizontal: bool,far_edge: bool,depth: float) -> void:
	var length:=size_m.x if horizontal else size_m.y
	var cross_extent:=size_m.y if horizontal else size_m.x
	var fixed:=cross_extent-INSET_M if far_edge else INSET_M
	var cuts: Array[float]=[0.0,length]
	for region in regions:
		var polygon: PackedVector2Array=region.shape
		for i in polygon.size():
			var a:=polygon[i]
			var b:=polygon[(i+1)%polygon.size()]
			var ac:=a.y if horizontal else a.x
			var bc:=b.y if horizontal else b.x
			if (ac>fixed)==(bc>fixed):continue
			var t: float=(fixed-ac)/(bc-ac)
			var along:=lerpf(a.x if horizontal else a.y,b.x if horizontal else b.y,t)
			if along>0.0 and along<length:cuts.append(along)
	cuts.sort()
	var start:=0.0
	var previous: Dictionary={}
	for i in range(1,cuts.size()):
		var left:=cuts[i-1]
		var right:=cuts[i]
		if right-left<0.000001:continue
		var midpoint: float=(left+right)*.5
		var style:=_material_at(Vector2(midpoint,fixed) if horizontal else Vector2(fixed,midpoint),regions)
		if previous.is_empty():
			previous=style;start=left
		elif style.kind!=previous.kind or style.color!=previous.color:
			_add_strip(output,horizontal,far_edge,cross_extent,start,left,depth,previous)
			previous=style;start=left
	if not previous.is_empty():_add_strip(output,horizontal,far_edge,cross_extent,start,length,depth,previous)


static func _add_strip(output: Array[Dictionary],horizontal: bool,far_edge: bool,cross_extent: float,start: float,finish: float,depth: float,style: Dictionary) -> void:
	var across:=cross_extent if far_edge else -depth
	var rect:=Rect2(Vector2(start,across),Vector2(finish-start,depth)) if horizontal else Rect2(Vector2(across,start),Vector2(depth,finish-start))
	_append_patch(output,rect,style)


static func build_patches(size_m: Vector2,source: Array,custom_base: bool=false,depth: float=EXTENSION_M) -> Array[Dictionary]:
	var output: Array[Dictionary]=[]
	if size_m.x<=INSET_M*2.0 or size_m.y<=INSET_M*2.0 or depth<=0.0:return output
	var regions:=_ordered_regions(source,custom_base)
	for horizontal in [true,false]:
		for far_edge in [false,true]:
			_edge_patches(output,regions,size_m,horizontal,far_edge,depth)
	# Each corner belongs to the same material that touches the inside
	# corner; strips and corners meet without overlapping or leaving gaps.
	for right in [false,true]:
		for bottom in [false,true]:
			var at:=Vector2(size_m.x-INSET_M if right else INSET_M,size_m.y-INSET_M if bottom else INSET_M)
			var origin:=Vector2(size_m.x if right else -depth,size_m.y if bottom else -depth)
			_append_patch(output,Rect2(origin,Vector2.ONE*depth),_material_at(at,regions))
	return output


func _draw() -> void:
	for patch in patches:
		var rect: Rect2=patch.rect
		var a:=rect.position*PPM
		var b:=rect.end*PPM
		var polygon:=PackedVector2Array([a,Vector2(b.x,a.y),b,Vector2(a.x,b.y)])
		draw_polygon(polygon,PackedColorArray([patch.color]),Ground.terrain_uvs(4,str(patch.kind)),Ground.terrain_texture())
