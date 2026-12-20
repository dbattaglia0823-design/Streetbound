extends SceneTree
## Compare cold-catalog work in separate processes before and after preparation.
const Art=preload("res://scripts/world/coast_art.gd")

func _initialize()->void:
	var keys:Array=[]
	Art.vehicle_metadata("")
	for relative:String in Art._vehicle_metadata:
		if relative.begins_with("Vehicles/") and not Art.standalone_path(relative).is_empty():
			keys.append(relative)
	keys.sort()
	var digest:=HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	var peak:=0
	var elapsed:=0
	Art.measure=true
	for key in keys:
		var start:=Time.get_ticks_usec()
		var thumbnail:=Art.vehicle_thumbnail(key)
		var us:=Time.get_ticks_usec()-start
		elapsed+=us
		peak=maxi(peak,us)
		if thumbnail==null or thumbnail!=Art.vehicle_thumbnail(key) or maxf(thumbnail.get_width(),thumbnail.get_height())>128:
			printerr("Bad preview ",key)
			quit(1)
			return
		digest.update(key.to_utf8_buffer())
		digest.update(thumbnail.get_image().get_data())
	var prepared:bool="--prepared" in OS.get_cmdline_user_args()
	var hits:=int(Art.stages.get("prepared_thumbnail",{}).get("calls",0))
	print("PREVIEW REPORT ",JSON.stringify({"vehicles":keys.size(),"us":elapsed,"peak_us":peak,"sha256":digest.finish().hex_encode(),"prepared":hits,"work":Art.stages}))
	var ok:=not keys.is_empty() and (not prepared or (hits==keys.size() and not Art.stages.has("orient_resize")))
	quit(0 if ok else 1)
