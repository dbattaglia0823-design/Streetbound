extends RefCounted
## Selection metadata only: deliberately separate from physics, vehicle class,
## economy and appearance identities. Unknown IDs fail to an empty tag set.
const PATH="res://data/vehicle_selection_tags.json"
static var _tags:Dictionary={}
static var _loaded:=false
static var _stock_class:Dictionary={}
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Parts=preload("res://scripts/vehicle/upgrade_parts.gd")

static func all_tags()->Dictionary:
	if not _loaded:
		_loaded=true
		var data:Variant=JSON.parse_string(FileAccess.get_file_as_string(PATH))
		if data is Dictionary and int(data.get("version",0))==1 and data.get("tags") is Dictionary:
			_tags=data.tags
	return _tags

static func tags(entry:Dictionary)->Array[String]:
	var result:Array[String]=[]
	for label in all_tags().get(str(entry.get("id","")),[]):
		if label is String and not str(label).is_empty() and label not in result:result.append(label)
	return result

static func stock_class(entry:Dictionary)->String:
	var id:=str(entry.get("id",""))
	if id.is_empty():return ""
	if not _stock_class.has(id):_stock_class[id]=str(Parts.rating(Catalog.make_configuration(entry))["class"])
	return str(_stock_class[id])

## Small body + segment pills, with the complete tag list searchable.
static func primary_tags(entry:Dictionary)->Array[String]:
	var values:=tags(entry)
	return values.slice(0,mini(values.size(),2))

static func normalized(value:String)->String:
	var result:=value.strip_edges().to_lower()
	for pair in [["é","e"],["è","e"],["á","a"],["à","a"],["ä","a"],["ö","o"],["ü","u"],["í","i"],["ó","o"],["ú","u"],["ñ","n"],["ß","ss"],["-"," "],["_"," "],["/"," "],["."," "]]:
		result=result.replace(pair[0],pair[1])
	return " ".join(result.split(" ",false))

static func matches(entry:Dictionary,shown_class:String,query:String,filters:Dictionary,owned:bool=false,can_buy:bool=false,extra:String="")->bool:
	if entry.is_empty():return false
	if not str(filters.get("brand","")).is_empty() and str(entry.get("brand",""))!=str(filters.brand):return false
	if not str(filters.get("class","")).is_empty() and shown_class!=str(filters["class"]):return false
	if not str(filters.get("tag","")).is_empty() and str(filters.tag) not in tags(entry):return false
	if not str(filters.get("drive","")).is_empty() and str(entry.get("drivetrain",""))!=str(filters.drive):return false
	match str(filters.get("availability","")):
		"Owned":if not owned:return false
		"Unowned":if owned:return false
		"Can buy","Eligible to buy":if owned or not can_buy:return false
	var haystack:=normalized("%s %s %s %s %s %s %s %s"%[
		entry.get("display_name",""),entry.get("brand",""),entry.get("model",""),
		entry.get("reference_year",""),entry.get("reference_trim",""),entry.get("drivetrain",""),
		" ".join(tags(entry)),extra])
	# Preserve existing dealership shortcuts while supporting the same normal
	# AND search everywhere. Use exact whole query tokens; punctuation folds.
	for raw in query.strip_edges().to_lower().split(" ",false):
		var token:=str(raw)
		if token=="owned" or token=="unowned":
			if owned!=(token=="owned"):return false
		elif token.begins_with("class:"):
			if token.substr(6)!=shown_class.to_lower():return false
		elif token.begins_with("<") and token.substr(1).replace(",","").is_valid_int():
			if int(entry.get("price_usd",0))>=token.substr(1).replace(",","").to_int():return false
		else:
			var part:=normalized(token)
			if not part.is_empty() and part not in haystack:return false
	return true
