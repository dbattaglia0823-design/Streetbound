extends RefCounted
## Pages are immutable. The career rename commits their IDs, item serials
## and the payment receipt together. An orphan is never a claim ticket.
const Parts=preload("res://scripts/vehicle/upgrade_parts.gd")
const PAGE:=32
const DIR:="user://overdrive/"
var pages:Dictionary={}
var count:=0
var temporary:Dictionary={}
var persistent:=true

func restore(index:Variant)->bool:
	if not index is Dictionary:return false
	for key in index:
		if not key is String or key.length()!=64 or not key.is_valid_hex_number(false):return false
		if not index[key] is int or index[key]<1 or index[key]>PAGE:return false
		count+=index[key]
	pages=index.duplicate()
	return true

func read_page(key:String)->Array:
	if not pages.has(key):return []
	if not persistent:return temporary.get(key,[]).duplicate(true)
	var file:=FileAccess.open(DIR+key+".bin",FileAccess.READ)
	if not file or file.get_length()>65536:return []
	var data:=file.get_buffer(file.get_length())
	if digest(data)!=key:return []
	var rows:Variant=bytes_to_var(data)
	if not rows is Array or rows.size()!=pages[key]:return []
	for row in rows:
		if not row is Dictionary or row!=Parts.normalize_item(row) or not Parts.all().has(row.template):return []
	return rows

func digest(data:PackedByteArray)->String:
	var hash:=HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(data)
	return hash.finish().hex_encode()

func replace_page(key:String,items:Array)->bool:
	if items.size()>PAGE:return false
	var next:=""
	if not items.is_empty():
		var data:=var_to_bytes(items)
		next=digest(data)
		if persistent:
			if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))!=OK:return false
			var path:=DIR+next+".bin"
			if not FileAccess.file_exists(path) or FileAccess.get_sha256(path)!=next:
				var file:=FileAccess.open(path+".tmp",FileAccess.WRITE)
				if not file:return false
				file.store_buffer(data)
				file.close()
				if FileAccess.get_sha256(path+".tmp")!=next:return false
				if DirAccess.rename_absolute(ProjectSettings.globalize_path(path+".tmp"),ProjectSettings.globalize_path(path))!=OK:return false
		else:temporary[next]=items.duplicate(true)
	count+=items.size()-int(pages.get(key,0))
	pages.erase(key)
	if not next.is_empty():pages[next]=items.size()
	return true

func enqueue(items:Array)->bool:
	if items.is_empty():return true
	var key:=""
	for candidate in pages:
		if pages[candidate]+items.size()<=PAGE:
			key=candidate
			break
	var rows:=read_page(key)
	if key!="" and rows.is_empty():return false
	rows.append_array(items)
	return replace_page(key,rows)

func retire(previous:Dictionary)->void:
	for key in previous:
		if pages.has(key):continue
		if persistent:DirAccess.remove_absolute(ProjectSettings.globalize_path(DIR+key+".bin"))
		else:temporary.erase(key)
