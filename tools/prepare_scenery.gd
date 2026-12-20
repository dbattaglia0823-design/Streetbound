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
	var file:=FileAccess.open(Art.PREPARED+"index.json.tmp",FileAccess.WRITE)
	if not file:
		quit(1)
		return
	file.store_string(JSON.stringify(index))
	file.close()
	if DirAccess.rename_absolute(folder+"index.json.tmp",folder+"index.json")!=OK:
		quit(1)
		return
	for key in index:
		if Art.prepared_path(key,"res://assets/"+key).is_empty() or Art.prepared_path(key,"res://assets/"+key,true).is_empty():
			printerr("Unusable variant ",key)
			quit(1)
			return
	print("SCENERY PASS ",index.size()," vehicles at 512 and 128, ",bytes," bytes")
	quit()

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
		var layout:={"recipe":Art.recipe_key(key),"mtime":FileAccess.get_modified_time(source),"imported":FileAccess.get_modified_time(source+".import")}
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
			bytes+=FileAccess.open(target,FileAccess.READ).get_length()
		index[key]=layout
		if index.size()%25==0:print("Verified ",index.size()," scenery vehicles")
	return true
