extends RefCounted
## Shared artwork footprint fitting for selection and static collisions.
## Bounds are normalized to the texture actually drawn, then scaled to the
## current instance dimensions; no authored size or sprite is modified.
const ALPHA_THRESHOLD := 0.18
const SAMPLE_GRID := 160
static var _bounds_by_texture: Dictionary = {}

static func is_building_kind(kind: String) -> bool:
	return kind in ["house","coastal_house","lodge","shop","building","office",
		"hotel","cafe","warehouse","garage","workshop","showroom","fuel",
		"gas_station"]

static func _opaque_bounds(texture: Texture2D) -> Rect2:
	if texture == null:
		return Rect2(0,0,1,1)
	var key: int = texture.get_instance_id()
	if _bounds_by_texture.has(key):
		return _bounds_by_texture[key]
	var whole:=Rect2(0,0,1,1)
	var image: Image=texture.get_image()
	if image==null or image.is_empty() or image.get_width()<1 or image.get_height()<1:
		_bounds_by_texture[key]=whole
		return whole
	if image.is_compressed() and image.decompress()!=OK:
		_bounds_by_texture[key]=whole
		return whole
	var w: int=image.get_width()
	var h: int=image.get_height()
	var step_x:=maxi(1,ceili(float(w)/float(SAMPLE_GRID)))
	var step_y:=maxi(1,ceili(float(h)/float(SAMPLE_GRID)))
	var left:=w
	var top:=h
	var right:=-1
	var bottom:=-1
	# Ignore faint drop shadows. Sample at bounded cost, then add one
	# sample of padding so thin opaque roof edges remain easy to click.
	for py in range(0,h,step_y):
		for px in range(0,w,step_x):
			if image.get_pixel(px,py).a<ALPHA_THRESHOLD:
				continue
			left=mini(left,px)
			top=mini(top,py)
			right=maxi(right,px)
			bottom=maxi(bottom,py)
	var bounds:=whole
	if right>=left and bottom>=top:
		var minimum:=Vector2(maxi(0,left-step_x),maxi(0,top-step_y))
		var maximum:=Vector2(mini(w,right+step_x+1),mini(h,bottom+step_y+1))
		bounds=Rect2(Vector2(minimum.x/float(w),minimum.y/float(h)),
			Vector2((maximum.x-minimum.x)/float(w),(maximum.y-minimum.y)/float(h)))
	_bounds_by_texture[key]=bounds
	return bounds

static func selection_rect(texture: Texture2D, full_size: Vector2) -> Rect2:
	var bounds:=_opaque_bounds(texture)
	# The full asset image is drawn centered at the source position.
	# Its visible sub-rectangle can be offset, not just narrower.
	return Rect2((bounds.position-Vector2(.5,.5))*full_size,
		bounds.size*full_size)

static func hit_gap(point: Vector2, center: Vector2, angle: float,
		full_size: Vector2, texture: Texture2D) -> float:
	if full_size.x<=0.0 or full_size.y<=0.0:
		return INF
	var bounds:=selection_rect(texture,full_size)
	var local: Vector2=(point-center).rotated(-angle)
	var closest: Vector2=local.clamp(bounds.position,bounds.end)
	return local.distance_to(closest)

## Project industrial assets include containers and trailers; vehicle artwork
## is already cropped and oriented by CoastArt, so fit that exact texture.
static func uses_collision_fit(kind: String, path: String="") -> bool:
	var lower:=path.to_lower()
	return is_building_kind(kind) or kind in ["decorative_vehicle","parked_car","industrial_prop","shipping_container","container","trailer"] or lower.begins_with("vehicles/") or "container" in lower.get_file() or "trailer" in lower.get_file()

static func collision_rect(texture: Texture2D, full_size: Vector2, kind: String, path: String="") -> Rect2:
	if not uses_collision_fit(kind,path):return Rect2(-full_size*.5,full_size)
	if is_building_kind(kind) and not ("container" in path.to_lower().get_file() or "trailer" in path.to_lower().get_file()):
		return selection_rect(texture,full_size)
	var bounds:=_solid_bounds(texture)
	return Rect2((bounds.position-Vector2(.5,.5))*full_size,bounds.size*full_size)

static var _solid_bounds_cache: Dictionary={}
static func _solid_bounds(texture: Texture2D) -> Rect2:
	var whole:=Rect2(0,0,1,1)
	if texture==null:return whole
	var key:=texture.get_instance_id()
	if _solid_bounds_cache.has(key):return _solid_bounds_cache[key]
	var image:=texture.get_image()
	if image==null or image.is_empty():return whole
	if image.is_compressed() and image.decompress()!=OK:return whole
	var w:=image.get_width()
	var h:=image.get_height()
	var left:=w;var right:=-1;var top:=h;var bottom:=-1
	# Ignore translucent shadows, and omit isolated pixels by requiring
	# at least one percent of the perpendicular dimension per scanline.
	# Search inward, stop after the first qualifying scanline on each side.
	# The cutoffs are identical to the full histogram, including sparse art.
	var alpha:=image.get_data() if image.get_format()==Image.FORMAT_RGBA8 else PackedByteArray()
	for axis in 2:
		var along:=w if axis==0 else h
		var across:=h if axis==0 else w
		var threshold:=maxi(1,ceili(along*.01))
		for direction in [1,-1]:
			var line:=0 if direction==1 else across-1
			while line>=0 and line<across:
				var hits:=0
				for sample_index in along:
					var x:=sample_index if axis==0 else line
					var y:=line if axis==0 else sample_index
					var opaque:bool=alpha[4*(y*w+x)+3]>=166 if not alpha.is_empty() else image.get_pixel(x,y).a>=.65
					if not opaque:continue
					hits+=1
					if hits>=threshold:break
				if hits>=threshold:
					if axis==0:
						if direction==1:top=line
						else:bottom=line
					elif direction==1:left=line
					else:right=line
					break
				line+=direction
			if top==h or (axis==1 and left==w):break
		if top==h:break
	var bounds:=whole
	if right>=left and bottom>=top:
		bounds=Rect2(Vector2(float(left)/w,float(top)/h),Vector2(float(right-left+1)/w,float(bottom-top+1)/h))
	if _solid_bounds_cache.size()>=1024:_solid_bounds_cache.clear()
	_solid_bounds_cache[key]=bounds
	return bounds
