extends Node2D
## Driving-only cartographic tiles. The worker reads immutable baked world
## data and writes a private Image; the scene/render thread never builds
## CoastChunks or waits for tile generation while driving.
const CELL_PIXELS:=192
const CACHE_LIMIT:=48
const COLORS:={"ASPHALT":Color("58656c"),"CONCRETE":Color("90999a"),"TRACK":Color("4d565b"),"GRAVEL":Color("a1947d"),"DIRT":Color("946941"),"SAND":Color("cab991")}
var data:Dictionary
var cell_m:=192.0
var extent:=Vector2.ZERO
var view_center:=Vector2.ZERO
var dimensions:=Vector2(244,244)
var ppm:=.53
var grade:=0
var enabled:=true
var tiles:Dictionary={}
var wanted:Array[Vector3i]=[]
var lru:Dictionary={}
var serial:=0
var task_id:=-1
var pending_key:=Vector3i.ZERO
var completed_tile:Image
var upload_count:=0
var _wanted_bounds:=Rect2i()
var _wanted_grade:=999
var gameplay_busy:=false
var _last_tick_usec:=0
var _deferred:=0

func setup(source:Dictionary)->void:
	data=source
	cell_m=float(source.chunk_size)
	extent=vec(source.size)
	physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF
	z_as_relative=false
	z_index=1
	texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR

func project(anchor:Vector2,center:Vector2,scale_value:float,viewport_size:Vector2,road_layer:int)->void:
	position=viewport_size*.5-anchor*scale_value
	scale=Vector2.ONE*scale_value
	view_center=center
	dimensions=viewport_size
	ppm=scale_value
	grade=clampi(road_layer,-2,2)

func set_active(value:bool)->void:
	enabled=value
	if not value:set_process(false)
	else:set_process(true)

func _exit_tree()->void:
	# Scene transitions may drain one bounded tile; never wait during driving.
	if task_id>=0:
		WorkerThreadPool.wait_for_task_completion(task_id)
		task_id=-1

func _process(_dt:float)->void:
	if not enabled:return
	var now:=Time.get_ticks_usec()
	var recent_ms:=float(now-_last_tick_usec)*.001 if _last_tick_usec>0 else 0.0
	_last_tick_usec=now
	# Minimap is expendable: do not start CPU work or upload a texture on
	# a frame already occupied by world streaming. A small render delay
	# never changes the driving physics or the actual player cursor.
	var threshold:=maxf(25.0,1500.0/float(Engine.max_fps)) if Engine.max_fps>0 else 25.0
	if gameplay_busy or (recent_ms>threshold and _deferred<8):
		_deferred+=1
		return
	_deferred=0
	var half:=dimensions*.5/maxf(.01,ppm)+Vector2.ONE*cell_m*.25
	var lo:=Vector2i(((view_center-half)/cell_m).floor()).max(Vector2i.ZERO)
	var hi:=Vector2i(((view_center+half)/cell_m).floor()).min(Vector2i((extent/cell_m).ceil())-Vector2i.ONE)
	var bounds:=Rect2i(lo,hi-lo+Vector2i.ONE)
	if bounds!=_wanted_bounds or grade!=_wanted_grade:
		_wanted_bounds=bounds
		_wanted_grade=grade
		wanted.clear()
		for x in range(lo.x,hi.x+1):
			for y in range(lo.y,hi.y+1):
				wanted.append(Vector3i(x,y,grade))
		wanted.sort_custom(func(a:Vector3i,b:Vector3i)->bool:return _distance(a)<_distance(b))
		serial+=1
		for key in tiles:
			var sprite:Sprite2D=tiles[key]
			sprite.visible=key in wanted
			# On a grade change, keep cached surface artwork until the new
			# tile is ready; avoid flashing an empty minimap at a tunnel portal.
			var next_key:=Vector3i(key.x,key.y,grade)
			if key.z==0 and grade!=0 and next_key in wanted and not tiles.has(next_key):sprite.visible=true
			if sprite.visible:lru[key]=serial
	if task_id>=0:
		if not WorkerThreadPool.is_task_completed(task_id):return
		WorkerThreadPool.wait_for_task_completion(task_id)
		task_id=-1
		if completed_tile!=null and pending_key in wanted:
			# At most one modest (192x192 RGBA) texture upload per frame.
			var sprite:=Sprite2D.new()
			sprite.centered=false
			sprite.texture=ImageTexture.create_from_image(completed_tile)
			sprite.position=Vector2(pending_key.x,pending_key.y)*cell_m
			sprite.scale=Vector2.ONE*cell_m/float(CELL_PIXELS)
			add_child(sprite)
			tiles[pending_key]=sprite
			var prior_key:=Vector3i(pending_key.x,pending_key.y,0)
			if pending_key.z!=0 and tiles.has(prior_key):tiles[prior_key].hide()
			lru[pending_key]=serial
			upload_count+=1
		completed_tile=null
		# Never submit another tile on the same frame as its upload.
		return
	# Keep offscreen tiles to eliminate repeated drive-through rebuilds.
	if tiles.size()>CACHE_LIMIT:
		var oldest:Variant=null
		for key in lru:
			if key in wanted:continue
			if oldest==null or int(lru[key])<int(lru[oldest]):oldest=key
		if oldest!=null:
			tiles[oldest].queue_free()
			tiles.erase(oldest)
			lru.erase(oldest)
	for key in wanted:
		if tiles.has(key):continue
		pending_key=key
		var section:Dictionary=data.chunks.get("%d,%d"%[key.x,key.y],{})
		# Capture the selected immutable source records by reference. World
		# geometry has no driving-time mutation; only live markers are separate.
		task_id=WorkerThreadPool.add_task(_make_tile.bind(key,cell_m,section,data),false,"minimap tile")
		break

func _distance(key:Vector3i)->float:
	return (Vector2(key.x+.5,key.y+.5)*cell_m).distance_squared_to(view_center)

func _make_tile(key:Vector3i,span:float,section:Dictionary,source:Dictionary)->void:
	completed_tile=raster(key,span,section,source)

static func vec(p:Array)->Vector2:return Vector2(float(p[0]),float(p[1]))

static func points(raw:Array,origin:Vector2,density:float)->PackedVector2Array:
	var out:=PackedVector2Array()
	for p in raw:out.append((vec(p)-origin)*density)
	return out

static func polygon(image:Image,path:PackedVector2Array,ink:Color)->void:
	if path.size()<3:return
	var lo:=path[0].y
	var hi:=lo
	for p in path:
		lo=minf(lo,p.y);hi=maxf(hi,p.y)
	for y in range(maxi(0,ceili(lo-.5)),mini(image.get_height(),ceili(hi-.5))):
		var row:=float(y)+.5
		var xs:=PackedFloat32Array()
		for i in path.size():
			var a:=path[i]
			var b:=path[(i+1)%path.size()]
			if (a.y<=row and b.y>row) or (b.y<=row and a.y>row):
				xs.append(a.x+(row-a.y)*(b.x-a.x)/(b.y-a.y))
		xs.sort()
		for i in range(0,xs.size()-1,2):
			var left:=clampi(ceili(xs[i]-.5),0,image.get_width())
			var right:=clampi(ceili(xs[i+1]-.5),0,image.get_width())
			if right>left:image.fill_rect(Rect2i(left,y,right-left,1),ink)

static func disk(image:Image,p:Vector2,radius:float,ink:Color)->void:
	var r:=maxf(.7,radius)
	for y in range(maxi(0,ceili(p.y-r-.5)),mini(image.get_height(),ceili(p.y+r-.5))):
		var dy:=float(y)+.5-p.y
		var half:=sqrt(maxf(0.0,r*r-dy*dy))
		var a:=clampi(ceili(p.x-half-.5),0,image.get_width())
		var b:=clampi(ceili(p.x+half-.5),0,image.get_width())
		if b>a:image.fill_rect(Rect2i(a,y,b-a,1),ink)

static func line(image:Image,a:Vector2,b:Vector2,width:float,ink:Color)->void:
	var axis:Vector2=(b-a).normalized()
	if axis==Vector2.ZERO:return
	var side:=axis.orthogonal()*width*.5
	polygon(image,PackedVector2Array([a+side,b+side,b-side,a-side]),ink)
	disk(image,b,width*.5,ink)

static func road_grade(road:Dictionary)->int:
	var e:Dictionary=road.get("elevation",{})
	return maxi(int(e.get("start_layer",0)),int(e.get("end_layer",0)))

static func raster(key:Vector3i,span:float,section:Dictionary,source:Dictionary)->Image:
	var image:=Image.create_empty(CELL_PIXELS,CELL_PIXELS,false,Image.FORMAT_RGBA8)
	image.fill(Color("a3b789"))
	var origin:=Vector2(key.x,key.y)*span
	var density:=float(CELL_PIXELS)/span
	for terrain in section.get("terrain",[]):
		polygon(image,points(terrain.points,origin,density),Color(terrain.get("color","a3b789")))
	# Footprints are intentionally schematic; the full atlas retains native art.
	for raw_index in section.get("props",[]):
		var prop:Dictionary=source.props[int(raw_index)]
		var kind:String=str(prop.get("kind",""))
		if kind in ["lamp","start_line","finish_line","parked_car"]:continue
		var p:Vector2=(vec(prop.p)-origin)*density
		var size:Vector2=vec(prop.size)*density
		if kind in ["tree","pine","palm"]:
			disk(image,p,maxf(.8,minf(size.x,size.y)*.42),Color("7f9c7e"))
		else:
			var ink:=Color(prop.get("color","a39f91"))
			if kind in ["lot","forecourt"]:ink=Color("777f81")
			var shape:=PackedVector2Array()
			for local in [Vector2(-.5,-.5),Vector2(.5,-.5),Vector2(.5,.5),Vector2(-.5,.5)]:
				shape.append(p+(local*size).rotated(float(prop.get("angle",0))))
			polygon(image,shape,ink)
	# Draw road segments in level order, without tunneling a visible surface
	# route into an unrelated lower deck. Current underground deck gets detail.
	var layers:Array=[0,1,2]
	if key.z<0:layers.append(key.z)
	for layer in layers:
		for raw_index in section.get("segments",[]):
			var seg:Dictionary=source.segments[int(raw_index)]
			var road:Dictionary=source.roads[int(seg.road)]
			if road_grade(road)!=layer:continue
			var color:Color=COLORS.get(str(road.get("surface","ASPHALT")).to_upper(),Color("58656c"))
			if key.z<0 and layer>=0:color=color.lerp(Color("a3b789"),.45)
			var a:Vector2=(vec(seg.a)-origin)*density
			var b:Vector2=(vec(seg.b)-origin)*density
			line(image,a,b,maxf(1.4,float(road.width)*density),color)
		for raw_index in section.get("junctions",[]):
			var joint:Dictionary=source.junctions[int(raw_index)]
			if int(joint.get("road_layer",0))!=layer:continue
			if not joint.has("polygon"):continue
			var color:=Color("58656c")
			if not joint.get("approaches",[]).is_empty():
				var r:Dictionary=source.roads[int(joint.approaches[0].road)]
				color=COLORS.get(str(r.get("surface","ASPHALT")).to_upper(),color)
			polygon(image,points(joint.polygon,origin,density),color)
	return image
