extends RefCounted
## Static, independent line segments rendered as one indexed triangle array.
## Keep a small alpha feather around each rectangle, including its end caps.
## Unlike thousands of individual AA primitives, this submits one canvas
## polygon command per material/width batch in the Compatibility renderer.
static func geometry(segments: PackedVector2Array, inks: PackedColorArray, width: float) -> Dictionary:
	var points := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	if width <= 0.0 or inks.is_empty():
		return {"points":points,"colors":colors,"indices":indices}
	var feather := minf(0.8,width*.35)
	var half_core := maxf(.15,width*.5-feather*.5)
	for i in range(0,segments.size()-1,2):
		var a := segments[i]
		var b := segments[i+1]
		var tangent := (b-a).normalized()
		if tangent == Vector2.ZERO:continue
		var normal := tangent.orthogonal()
		var offset := normal*half_core
		var outer := normal*(half_core+feather)
		var cap := tangent*feather
		var ink := inks[mini(i >> 1,inks.size()-1)]
		var clear := Color(ink,0.0)
		var base := points.size()
		points.append_array(PackedVector2Array([a+offset,b+offset,b-offset,a-offset,
			a-cap+outer,b+cap+outer,b+cap-outer,a-cap-outer]))
		for k in 4:colors.append(ink)
		for k in 4:colors.append(clear)
		indices.append_array(PackedInt32Array([base,base+1,base+2,base,base+2,base+3]))
		for k in 4:
			var next := (k+1)%4
			indices.append_array(PackedInt32Array([base+k,base+4+k,base+4+next,
				base+k,base+4+next,base+next]))
	return {"points":points,"colors":colors,"indices":indices}


static func draw(canvas: CanvasItem, segments: PackedVector2Array, inks: PackedColorArray, width: float) -> void:
	if segments.is_empty():return
	var batch := geometry(segments,inks,width)
	if batch.indices.is_empty():return
	RenderingServer.canvas_item_add_triangle_array(canvas.get_canvas_item(),batch.indices,batch.points,batch.colors)
