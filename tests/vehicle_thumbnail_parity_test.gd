extends SceneTree
## Exact legacy sample grid/crop equivalence; real imported art where the
## renderer supplies it, original decoded files for headless QA.
const Thumb=preload("res://scripts/ui/vehicle_thumbnail.gd")
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
func _initialize()->void:call_deferred("_run")
func resized(image:Image,b:Rect2i,limit:Vector2,min_size:int)->Image:
	if b.size.x<min_size or b.size.y<min_size:return null
	var result:=image.get_region(b)
	var scale:=minf(limit.x/float(result.get_width()),limit.y/float(result.get_height()))
	result.resize(maxi(1,roundi(result.get_width()*scale)),maxi(1,roundi(result.get_height()*scale)),Image.INTERPOLATE_LANCZOS)
	return result
func equal_preview(image:Image)->bool:
	var bounds:=Catalog.alpha_bounds(image)
	for target in [[Vector2(200,137),5],[Vector2(235,124),5],[Vector2(96,72),4]]:
		var a:=resized(image,bounds,target[0],target[1])
		var b:=Thumb.crop_thumbnail(image,bounds,target[0],target[1])
		if (a==null)!=(b==null):return false
		if a!=null and (a.get_size()!=b.get_size() or a.get_data()!=b.get_data()):return false
	return true

func _run()->void:
	var failed:=0
	var checked:=0
	var imported:=0
	var images:Array[Image]=[]
	for format in [Image.FORMAT_RGBA8,Image.FORMAT_RGB8,Image.FORMAT_LA8]:
		for stride_fixture in [Vector2i(31,17),Vector2i(953,823)]:
			var image:=Image.create_empty(stride_fixture.x,stride_fixture.y,false,format)
			image.fill(Color(0,0,0,0))
			images.append(image.duplicate())
			image.set_pixel(0,0,Color(1,0,0,.19))
			image.set_pixel(0,8,Color(1,0,0,.20))
			image.set_pixel(12,16,Color(0,1,0,1))
			image.set_pixel(stride_fixture.x-1,stride_fixture.y-1,Color(0,0,1,.95))
			images.append(image)
	for image in images:
		if not equal_preview(image):
			printerr("FAIL synthetic pixel parity ",image.get_format()," ",image.get_size())
			failed+=1
	for entry in Catalog.all():
		var path:=str(entry.texture)
		var texture:=load(path) as Texture2D
		var image:Image=texture.get_image() if texture!=null else null
		if image==null or image.is_empty():
			image=Image.load_from_file(path)
		else:imported+=1
		if image==null or image.is_empty():
			printerr("FAIL missing asset ",path);failed+=1;continue
		if not equal_preview(image):
			printerr("FAIL exact crop and Lanczos pixels ",entry.id)
			failed+=1
		checked+=1
	print("THUMBNAIL PARITY: ", "PASS" if failed==0 and checked==256 else "FAIL", "  assets=",checked," imported=",imported," synthetic=",images.size()," failures=",failed)
	quit(0 if failed==0 and checked==256 else 1)
