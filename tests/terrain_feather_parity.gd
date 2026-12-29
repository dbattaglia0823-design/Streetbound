extends RefCounted
## Pixel-level regression for the exact rectangle terrain mask specialization.
## The oracle is the pre-optimization scanline + chamfer transform, with
## image upload removed so CI compares raw R8 bytes, not GPU readback.
## Uses only the immutable bundled Crown Harbor archive (no active/user map).
const Ground=preload("res://scripts/world/coast_chunk.gd")
static func legacy_feather_pixels(points: PackedVector2Array) -> Dictionary:
	if points.size()<3:return {}
	var bounds:=Rect2(points[0],Vector2.ZERO)
	for p in points:bounds=bounds.expand(p)
	var cell:=maxf(.35,maxf(bounds.size.x,bounds.size.y)/256.0)
	bounds=bounds.grow(cell*2.0)
	var w:=maxi(4,ceili(bounds.size.x/cell))
	var h:=maxi(4,ceili(bounds.size.y/cell))
	bounds.size=Vector2(w,h)*cell
	var distances:=PackedFloat32Array()
	distances.resize(w*h)
	distances.fill(0.0)
	for y in h:
		var at:=bounds.position.y+(float(y)+.5)*cell
		var crossings: Array[float]=[]
		for i in points.size():
			var a:=points[i];var b:=points[(i+1)%points.size()]
			if (a.y>at)!=(b.y>at):crossings.append(a.x+(at-a.y)*(b.x-a.x)/(b.y-a.y))
		crossings.sort()
		for i in range(0,crossings.size()-1,2):
			for x in range(maxi(0,ceili((crossings[i]-bounds.position.x)/cell-.5)),mini(w,ceili((crossings[i+1]-bounds.position.x)/cell-.5))):
				distances[y*w+x]=100000.0
	for y in range(1,h-1):
		for x in range(1,w-1):
			var i:=y*w+x
			distances[i]=minf(distances[i],minf(minf(distances[i-1],distances[i-w])+1.0,minf(distances[i-w-1],distances[i-w+1])+1.4142))
	var inner_cells:=0.0
	for y in range(h-2,0,-1):
		for x in range(w-2,0,-1):
			var i:=y*w+x
			distances[i]=minf(distances[i],minf(minf(distances[i+1],distances[i+w])+1.0,minf(distances[i+w-1],distances[i+w+1])+1.4142))
			inner_cells=maxf(inner_cells,distances[i]-.5)
	# A fixed eighteen-metre falloff erased the centre of narrow dirt strips.
	# Cap by the actual inradius, and keep thin slivers opaque if sub-texel.
	if inner_cells<=0.0:return {}
	var fade_cells:=minf(6.0/cell,maxf(.5,inner_cells*.48))
	var pixels:=PackedByteArray()
	pixels.resize(w*h)
	for i in pixels.size():
		pixels[i]=roundi(clampf((distances[i]-.5)/fade_cells,0.0,1.0)*255.0)
	return {"pixels":pixels,"bounds":bounds,"w":w,"h":h,"cell":cell,"fade":fade_cells}


static func compare(points: PackedVector2Array,label: String,require_fast: bool=true)->Dictionary:
	var legacy:=legacy_feather_pixels(points)
	if points.size()<3:return {"ok":legacy.is_empty(),"fast":false}
	var bounds:=Rect2(points[0],Vector2.ZERO)
	for p in points:bounds=bounds.expand(p)
	var cell:=maxf(.35,maxf(bounds.size.x,bounds.size.y)/256.0)
	bounds=bounds.grow(cell*2.0)
	var w:=maxi(4,ceili(bounds.size.x/cell))
	var h:=maxi(4,ceili(bounds.size.y/cell))
	bounds.size=Vector2(w,h)*cell
	var candidate:=Ground._rectangle_feather_pixels(points,bounds,cell,w,h)
	if candidate.is_empty():
		if require_fast and not legacy.is_empty():printerr("UNEXPECTED FALLBACK ",label," ",points)
		return {"ok":not require_fast or legacy.is_empty(),"fast":false}
	var ok:bool=not legacy.is_empty() and legacy.bounds==bounds and int(legacy.w)==w and int(legacy.h)==h and legacy.pixels==candidate
	if not ok:
		var first:=-1
		if not legacy.is_empty() and legacy.pixels.size()==candidate.size():
			for i in candidate.size():
				if legacy.pixels[i]!=candidate[i]:first=i;break
		printerr("MISMATCH ",label," first=",first," points=",points," dims=",w,"x",h," actual=",candidate.size())
	return {"ok":ok,"fast":true}
static func rect(a: Vector2,b: Vector2,orientation:int)->PackedVector2Array:
	var corners:=PackedVector2Array([a,Vector2(b.x,a.y),b,Vector2(a.x,b.y)])
	var result:=PackedVector2Array()
	for i in 4:result.append(corners[posmod(orientation+i*(-1 if orientation>=4 else 1),4)])
	return result
static func run()->Dictionary:
	var world:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://worlds/published/world-27a2516999ca967e3cf0.world.json"))
	var cases:Array=[]
	var actual_count:=0
	for i in world.terrain.size():
		var t:Dictionary=world.terrain[i]
		if bool(t.get("editor_base_terrain",false)) or not Ground.feathered_kind(str(t.kind)):continue
		var points:=PackedVector2Array()
		for p in t.points:points.append(Vector2(p[0],p[1]))
		if points.size()!=4:continue
		var xs:Dictionary={};var ys:Dictionary={};var distinct:Dictionary={};var axis:=true
		for j in 4:
			var p:=points[j];var q:=points[(j+1)%4]
			xs[p.x]=true;ys[p.y]=true;distinct[p]=true
			axis=axis and ((p.x==q.x)!=(p.y==q.y))
		if not axis or xs.size()!=2 or ys.size()!=2 or distinct.size()!=4:continue
		cases.append({"label":"Crown source "+str(i),"points":points,"fast":true})
		actual_count+=1
	var rng:=RandomNumberGenerator.new();rng.seed=987634
	for i in 96:
		var a:=Vector2(rng.randf_range(-4000,4000),rng.randf_range(-4000,4000))
		var widths:=[.001,.1,.175,.349,.35,.351,.699,.7,.701,1.0,2.3,6.0,8.5,24.0,89.7,120.0,256.0,543.8,1700.0]
		var w:float=widths[i%widths.size()];var h:float=widths[(i*7+1)%widths.size()]
		if i%4==0:w=rng.randf_range(.001,780.0)
		if i%6==0:h=rng.randf_range(.001,780.0)
		var points:=rect(a,a+Vector2(w,h),i%8)
		cases.append({"label":"random "+str(i),"points":points,"fast":true})
	for i in 8:
		cases.append({"label":"reversed/rotated "+str(i),"points":rect(Vector2(-1.337,2.175),Vector2(50.015,77.125),i),"fast":true})
	for i in range(1,6):
		var a:=Vector2(-3.125,1.125);var b:=a+Vector2(.0001*i,.35*i)
		cases.append({"label":"subtexel "+str(i),"points":rect(a,b,i),"fast":true})
	var fallback_cases:Array=[PackedVector2Array([Vector2(0,0),Vector2(1,1),Vector2(2,0),Vector2(1,-1)]),PackedVector2Array([Vector2(0,0),Vector2(2,0),Vector2(2,0),Vector2(0,0)]),PackedVector2Array([Vector2(0,0),Vector2(2,0),Vector2(1,1)]),PackedVector2Array([Vector2(0,0),Vector2(3,0),Vector2(3,3),Vector2(1,1),Vector2(0,3)]),PackedVector2Array([Vector2(0,0),Vector2(3,3),Vector2(0,3),Vector2(3,0)])]
	for i in fallback_cases.size():cases.append({"label":"fallback "+str(i),"points":fallback_cases[i],"fast":false})
	var summary:Dictionary={"case_count":cases.size(),"Crown_rectangles":actual_count,"fast_paths":0,"fallbacks":0,"failures":0}
	for c in cases:
		var row:=compare(c.points,c.label,c.fast)
		summary.failures+=0 if row.ok and bool(c.fast or not row.fast) else 1
		summary.fast_paths+=1 if row.fast else 0
		summary.fallbacks+=0 if row.fast else 1
	return summary
