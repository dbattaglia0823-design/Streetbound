extends SceneTree
## Run after import, before export. Only write a complete, verified index.
const Art=preload("res://scripts/world/coast_art.gd")
var index:Dictionary={}
var bytes:=0

func _initialize()->void:
	var folder:=ProjectSettings.globalize_path(Art.PREPARED)
	if DirAccess.make_dir_recursive_absolute(folder)!=OK or not visit("Vehicles") or index.is_empty():
		printerr("Scenery generation failed")
		quit(1)
		return
	var payload:=JSON.stringify(index)
	if payload.to_utf8_buffer().size()>Art.PREPARED_MAX_INDEX_BYTES:
		printerr("Scenery index exceeds bounded size")
		quit(1)
		return
	var file:=FileAccess.open(Art.PREPARED+"index.json.tmp",FileAccess.WRITE)
	if not file:
		quit(1)
		return
	file.store_string(payload)
	file.close()
	if DirAccess.rename_absolute(folder+"index.json.tmp",folder+"index.json")!=OK:
		quit(1)
		return
	# Retire only derived hash-named resources from this dedicated directory.
	# Never touch source art, project data or user files.
	var active:Dictionary={}
	for key in index:
		for variant in [key,key+"@128"]:active[variant.sha256_text()+".res"]=true
	var derived:=DirAccess.open(Art.PREPARED)
	for name in derived.get_files():
		if name.ends_with(".res") and name.length()==68 and not active.has(name) and not derived.is_link(name):
			var stem:=name.trim_suffix(".res")
			if _hex_hash(stem):
				derived.remove(name)
	for key in index:
		if Art.prepared_path(key,"res://assets/"+key).is_empty() or Art.prepared_path(key,"res://assets/"+key,true).is_empty():
			printerr("Unusable variant ",key)
			quit(1)
			return
	print("SCENERY PASS ",index.size()," vehicles at 512 and 128, ",bytes," bytes")
	quit()

func _hex_hash(value:String)->bool:
	if value.length()!=64:return false
	for i in value.length():
		if not value[i] in "0123456789abcdef":return false
	return true

func visit(folder:String)->bool:
	var dir:=DirAccess.open("res://assets/"+folder)
	if not dir:return false
	for child in dir.get_directories():
		if child.begins_with(".") or child.to_lower()=="sprite sheets" or dir.is_link(child):continue
		if not visit(folder.path_join(child)):return false
	for name in dir.get_files():
		if name.get_extension().to_lower() not in ["png","webp","svg"]:continue
		var key:=folder.path_join(name)
		var source:=Art.standalone_path(key)
		if source.is_empty():continue
		var original:=ResourceLoader.load(source,"Texture2D",ResourceLoader.CACHE_MODE_IGNORE) as Texture2D
		if not original:return false
		if index.size()>=Art.PREPARED_MAX_ENTRIES:return false
		var identity:=Art.prepared_source_identity(source)
		if identity.is_empty():return false
		var layout:={"recipe":Art.recipe_key(key),"source_identity":identity}
		# Both transforms start from the original to avoid double resampling.
		for side in [512,128]:
			var output:=Art._vehicle_image(key,original,side,layout)
			if output==original:return false
			layout["preview_size" if side==128 else "size"]=[output.get_width(),output.get_height()]
			var target:=Art.PREPARED+(key+"@128" if side==128 else key).sha256_text()+".res"
			if ResourceSaver.save(output,target,ResourceSaver.FLAG_COMPRESS)!=OK:return false
			var loaded:=ResourceLoader.load(target,"Texture2D",ResourceLoader.CACHE_MODE_IGNORE) as Texture2D
			if not loaded or loaded.get_size()!=output.get_size() or loaded.get_image().get_data()!=output.get_image().get_data():
				printerr("Scenery pixel mismatch ",key)
				return false
			var digest:=FileAccess.get_sha256(target)
			if not Art._valid_prepared_blob(target,digest):return false
			layout["preview_sha256" if side==128 else "sha256"]=digest
			var file:=FileAccess.open(target,FileAccess.READ)
			if file==null:return false
			bytes+=file.get_length()
			file.close()
			if bytes>Art.PREPARED_MAX_TOTAL_BYTES:return false
		index[key]=layout
		if index.size()%25==0:print("Verified ",index.size()," scenery vehicles")
	return true
