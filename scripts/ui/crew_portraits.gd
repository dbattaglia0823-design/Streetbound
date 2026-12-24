extends RefCounted
## One authored six-character raster atlas. ID order is explicit and derives
## no meaning from filenames, player save data, or current roster sorting.
const SHEET_PATH:="res://assets/ui/crew/crew_portraits.png"
const CELLS:={"rookie":Vector2i(0,0),"technician":Vector2i(1,0),"veteran":Vector2i(2,0),
	"specialist":Vector2i(0,1),"coordinator":Vector2i(1,1),"elite":Vector2i(2,1)}
static var _sheet:Texture2D
static var _cache:Dictionary={}

static func portrait(id:String)->Texture2D:
	if not CELLS.has(id):return null
	if _cache.has(id):return _cache[id]
	if _sheet==null:
		_sheet=load(SHEET_PATH) as Texture2D
	if _sheet==null:return null
	var cell:Vector2=Vector2(_sheet.get_size())/Vector2(3,2)
	var item:=AtlasTexture.new()
	item.atlas=_sheet
	# Sample inside each portrait to avoid interpolation across cell edges.
	item.region=Rect2(Vector2(CELLS[id])*cell+Vector2.ONE*8,cell-Vector2.ONE*16)
	item.filter_clip=true
	_cache[id]=item
	return item

static func make_rect(control_name:String,rect:Rect2,id:String="")->TextureRect:
	var picture:=TextureRect.new()
	picture.name=control_name
	picture.position=rect.position
	picture.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_COVERED
	picture.size=rect.size
	picture.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	picture.mouse_filter=Control.MOUSE_FILTER_IGNORE
	picture.texture=portrait(id)
	return picture
