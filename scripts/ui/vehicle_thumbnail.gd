extends RefCounted
## UI-only, exact original sprite sampling/crop and Lanczos resize. Cache
## small sampled bounds across the three galleries instead of rescanning
## hundreds of transparent pixels repeatedly; no changes to world sprites.
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const MAX_BOUNDS:=256
static var _bounds:Dictionary={}

static func texture(path:String,limit:Vector2,min_size:int=5)->Texture2D:
	var source:=load(path) as Texture2D if ResourceLoader.exists(path,"Texture2D") else null
	if source==null:return null
	var image:=source.get_image()
	if image==null or image.is_empty():return null
	# Bundled asset paths are immutable while playing; include resource
	# identity so an actual hot-swapped image never receives stale bounds.
	var key:=path+"|"+str(source.get_instance_id())+"|"+str(image.get_size())
	if not _bounds.has(key):
		if _bounds.size()>=MAX_BOUNDS:_bounds.erase(_bounds.keys()[0])
		_bounds[key]=Catalog.alpha_bounds(image)
	var cropped:=crop_thumbnail(image,_bounds[key],limit,min_size)
	return ImageTexture.create_from_image(cropped) if cropped!=null else null

static func crop_thumbnail(image:Image,bounds:Rect2i,limit:Vector2,min_size:int=5)->Image:
	if bounds.size.x<min_size or bounds.size.y<min_size:return null
	var cropped:=image.get_region(bounds)
	var factor:=minf(limit.x/float(cropped.get_width()),limit.y/float(cropped.get_height()))
	cropped.resize(maxi(1,roundi(cropped.get_width()*factor)),maxi(1,roundi(cropped.get_height()*factor)),Image.INTERPOLATE_LANCZOS)
	return cropped
