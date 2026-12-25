extends SceneTree
## Offline visual metadata only. No source images or vehicle physics are
## modified. Run with isolated QA profile after importing all assets:
## Godot --headless --path . --script res://tools/calibrate_vehicle_lamps.gd
const Catalog=preload("res://scripts/vehicle/player_vehicle_catalog.gd")
const Traffic=preload("res://scripts/world/traffic_car.gd")
const W:=128
const H:=256

func _initialize()->void:call_deferred("run")

func canonical(image:Image,rect:Rect2i,angle:float)->Image:
	var thumb:=image.get_region(rect)
	var turns:=posmod(roundi(rad_to_deg(angle)/90.0),4)
	if turns==1:thumb.rotate_90(CLOCKWISE)
	elif turns==2:thumb.flip_x();thumb.flip_y()
	elif turns==3:thumb.rotate_90(COUNTERCLOCKWISE)
	# Analysis-only copy, never persisted as vehicle artwork.
	thumb.resize(W,H,Image.INTERPOLATE_BILINEAR)
	return thumb

func luminance(c:Color)->float:return c.get_luminance()
func red(c:Color)->float:return c.r-maxf(c.g,c.b)

func candidate_components(image:Image,front:bool,red_mode:bool)->Array[Dictionary]:
	var result:Array[Dictionary]=[]
	var score:=PackedFloat32Array();score.resize(W*H)
	var y0:=2 if front else roundi(H*.70)
	var y1:=roundi(H*.30) if front else H-2
	for y in range(y0,y1):
		for x in range(2,W-2):
			if x>=W*.48 and x<W*.52:continue
			var color:=image.get_pixel(x,y)
			if color.a<.66:continue
			var lum:=luminance(color)
			if red_mode:
				if color.r>.24 and red(color)>.12 and color.r>maxf(color.g,color.b)*1.38:
					score[y*W+x]=clampf(red(color)*2.8,0.25,1.0)
			elif lum>.48 and maxf(color.r,maxf(color.g,color.b))-minf(color.r,minf(color.g,color.b))<.28:
				var contrast:=0.0;var dark_count:=0
				for off in [Vector2i(-4,0),Vector2i(4,0),Vector2i(0,-5),Vector2i(0,5),Vector2i(-3,-3),Vector2i(3,3),Vector2i(3,-3),Vector2i(-3,3)]:
					var p:Vector2i=Vector2i(x,y)+off
					if p.x<0 or p.y<0 or p.x>=W or p.y>=H:continue
					var around:=image.get_pixelv(p)
					if around.a<.7:continue
					var diff:=lum-luminance(around)
					if diff>.18:dark_count+=1;contrast+=diff
				if dark_count>=2:
					score[y*W+x]=clampf(contrast*.22+lum*.28,.15,1.0)
	var seen:=PackedByteArray();seen.resize(W*H)
	for y in range(y0,y1):
		for x in range(2,W-2):
			var start:=y*W+x
			if seen[start]!=0 or score[start]<=0.0:continue
			var queue:=PackedInt32Array([start]);seen[start]=1
			var cursor:=0;var lo:=Vector2i(x,y);var hi:=lo;var weight:=0.0;var centroid:=Vector2.ZERO
			while cursor<queue.size():
				var at:=queue[cursor];cursor+=1
				var p:=Vector2i(at%W,at/W)
				lo=Vector2i(mini(lo.x,p.x),mini(lo.y,p.y));hi=Vector2i(maxi(hi.x,p.x),maxi(hi.y,p.y))
				var amt:=float(score[at]);weight+=amt;centroid+=Vector2(p)*amt
				for dy in [-1,0,1]:
					for dx in [-1,0,1]:
						var q:=p+Vector2i(dx,dy)
						if q.x<2 or q.x>=W-2 or q.y<y0 or q.y>=y1:continue
						var idx:=q.y*W+q.x
						if seen[idx]!=0 or score[idx]<=0.0:continue
						seen[idx]=1;queue.append(idx)
			var area:=queue.size()
			if area<3 or area>430 or weight<=0.0:continue
			var center:=(centroid/weight+Vector2(.5,.5))/Vector2(W,H)
			var span:=Vector2(hi-lo+Vector2i.ONE)/Vector2(W,H)
			if center.x<.015 or center.x>.985 or span.x>.45 or span.y>.19 or (front and center.y>.235) or (not front and center.y<.82):continue
			# Reject a component's centroid if it isn't on its actual painted
			# pixels (e.g. a hollow U-shaped lamp extending around a corner).
			var best:=queue[0];var best_distance:=INF
			for at in queue:
				var p:=(Vector2(at%W,at/W)+Vector2(.5,.5))/Vector2(W,H)
				var d:=p.distance_squared_to(center)
				if d<best_distance:best=at;best_distance=d
			var center_pixel:=(Vector2(best%W,best/W)+Vector2(.5,.5))/Vector2(W,H)
			# Favor substantial bilateral local lens regions over bright
			# isolated paint speckles or a giant body-colored panel.
			var target_y:=.125 if front else .91
			var quality:=clampf(weight/maxf(area,1),0.0,1.0)
			var merit:=sqrt(float(area))*quality/(1.0+absf(center.y-target_y)*10.0+absf(absf(center.x-.5)-.30)*9.0)
			result.append({"uv":center_pixel,"span":span,"area":area,"merit":merit})
	return result

func paired_candidates(image:Image,front:bool,red_mode:bool)->Array[Dictionary]:
	var components:=candidate_components(image,front,red_mode)
	var best:=0.0;var answer:Array[Dictionary]=[]
	for a in components:
		var left:Vector2=a.uv
		if left.x>=.38:continue
		for b in components:
			var right:Vector2=b.uv
			if right.x<=.62:continue
			var dx:=absf(left.x+right.x-1.0);var dy:=absf(left.y-right.y)
			var ratio:=minf(float(a.area),float(b.area))/maxf(float(a.area),float(b.area))
			if dx>.115 or dy>.065 or ratio<.18:continue
			var merit:=minf(float(a.merit),float(b.merit))*sqrt(ratio)/(1.0+dx*9.0+dy*17.0)
			if merit>best:
				best=merit;answer=[a,b]
	# Low confidence is explicitly marked and uses restrained spill only,
	# never a fabricated luminous strip painted across uncertain bodywork.
	if best<.72:return []
	return answer

func contour_point(image:Image,front:bool,left:bool)->Dictionary:
	var best:=INF;var chosen:=Vector2(.20 if left else .80,.11 if front else .925)
	var y0:=roundi(H*.032) if front else roundi(H*.86)
	var y1:=roundi(H*.21) if front else roundi(H*.98)
	for y in range(y0,y1):
		for x in range(5,W/2-3) if left else range(W/2+3,W-5):
			var uv:=(Vector2(x,y)+Vector2(.5,.5))/Vector2(W,H)
			var c:=image.get_pixel(x,y)
			if c.a<.92:continue
			if image.get_pixel(x-2,y).a<.55 or image.get_pixel(x+2,y).a<.55 or image.get_pixel(x,y-3).a<.55 or image.get_pixel(x,y+3).a<.55:continue
			var target:=Vector2(.19 if left else .81,.115 if front else .962)
			var value:=(uv-target).length_squared()
			if value<best:best=value;chosen=uv
	return {"uv":chosen,"span":Vector2(.065,.028),"area":0,"merit":0.0}

func pair(image:Image,front:bool,red_mode:bool)->Array[Dictionary]:
	var detected:=paired_candidates(image,front,red_mode)
	if detected.size()==2:return detected
	return [contour_point(image,front,true),contour_point(image,front,false)]

func source_point(uv:Vector2,rect:Rect2i,angle:float,image_size:Vector2i)->Vector2:
	var unrotated:=(uv-Vector2(.5,.5)).rotated(-angle)+Vector2(.5,.5)
	return (Vector2(rect.position)+unrotated*Vector2(rect.size))/Vector2(image_size)

func packed(lens:Dictionary,rect:Rect2i,angle:float,dim:Vector2i)->Array:
	var uv:=source_point(lens.uv,rect,angle,dim)
	var span:Vector2=lens.span
	return [snappedf(uv.x,.00001),snappedf(uv.y,.00001),snappedf(clampf(span.x,.025,.26),.0001),snappedf(clampf(span.y,.012,.13),.0001),int(lens.area)>0]

# Source contact-sheet review. These obvious visual misdetections and
# closed/unpainted lights were checked against the actual painted artwork.
# Values are chassis-facing UV, with matched opposite-side geometry.
const FRONT_REVIEW={
	"bac-mono":[.16,.16,false],"bugatti-centodieci":[.13,.13,true],
	"chevrolet-corvette-c5":[.16,.065,false],"ford-taurus":[.16,.135,true],
	"lamborghini-countach":[.18,.075,false],"mazda-rx-7":[.16,.09,false],
	"lotus-europa":[.16,.13,true],"mclaren-f1-gt":[.21,.17,true],
	"pontiac-firebird-trans-am":[.16,.07,false],"porsche-944":[.18,.07,false],
	"acura-integra-type-r":[.175,.095,true],"ariel-atom-500":[.17,.18,false],
	"aston-martin-one-77":[.13,.15,true],"audi-r8":[.17,.14,true],
	"audi-r8-lms":[.16,.13,true],"audi-rs5":[.17,.14,true],
	"hennessey-venom-gt":[.16,.16,true],"honda-civic-type-r":[.18,.137,true],
	"hyundai-veloster-n":[.16,.14,true],"koenigsegg-jesko":[.19,.16,true],
	"lamborghini-veneno":[.16,.13,true],"legacy-default":[.16,.17,true],
	"maserati-mc20":[.13,.13,true],"mitsubishi-3000gt":[.15,.13,true],
	"porsche-911":[.16,.19,true],"porsche-911-gt3":[.16,.21,true],
	"porsche-911-gt3-rs":[.15,.18,true],"porsche-935-motorsport":[.16,.21,true],
	"porsche-928":[.17,.09,false],"porsche-cayenne":[.16,.15,true],
	"porsche-taycan":[.15,.14,true],"tesla-cybertruck":[.20,.075,true],
	"tesla-model-3":[.16,.13,true],"toyota-gr-supra":[.16,.13,true],
	"toyota-tundra":[.15,.13,true],"toyota-land-cruiser":[.16,.14,true],
	"traffic-9":[.18,.055,true],"volkswagen-touareg":[.16,.135,true],
	"zenvo-tsr-s":[.16,.12,true]
}
const REAR_REVIEW={
	"subaru-baja":[.17,.92,true],"lexus-lc":[.16,.94,true],
	"chevrolet-corvette-zr1":[.17,.93,true],"hennessey-venom-f5":[.17,.94,true],
	"honda-nsx":[.17,.93,true],"koenigsegg-jesko":[.17,.94,true],
	"lamborghini-murcielago":[.17,.94,true],"mitsubishi-galant":[.16,.94,true]
}

func reviewed_pair(image:Image,spec:Array,front:bool)->Array[Dictionary]:
	var result:Array[Dictionary]=[]
	for side in 2:
		var target:=Vector2(float(spec[0]) if side==0 else 1.0-float(spec[0]),float(spec[1]))
		var best:=INF;var chosen:=target;var opaque_best:=INF;var opaque_point:=target
		var at:=Vector2i(target*Vector2(W,H))
		for y in range(maxi(1,at.y-9),mini(H-1,at.y+10)):
			for x in range(maxi(1,at.x-6),mini(W-1,at.x+7)):
				var c:=image.get_pixel(x,y)
				if c.a<.68:continue
				var uv:=(Vector2(x,y)+Vector2(.5,.5))/Vector2(W,H)
				var distance:=uv.distance_squared_to(target)
				if distance<opaque_best:opaque_best=distance;opaque_point=uv
				var evidence:=luminance(c)>.46 and maxf(c.r,maxf(c.g,c.b))-minf(c.r,minf(c.g,c.b))<.34 if front else c.r>.22 and red(c)>.10
				if bool(spec[2]) and evidence and distance<best:best=distance;chosen=uv
		var matched:=best<INF
		result.append({"uv":chosen if matched else opaque_point,"span":Vector2(.11,.040) if front else Vector2(.09,.032),"area":4 if matched else 0,"merit":1.0 if matched else 0.0})
	return result


func calibrate(texture:Texture2D,rect:Rect2i,angle:float,id:String,results:Dictionary)->void:
	if texture==null or rect.size.x<4 or rect.size.y<4:return
	var source:=texture.get_image()
	if source==null:return
	var path:=texture.resource_path
	var dim:=source.get_size()
	var image:=canonical(source,rect,angle)
	var front:=reviewed_pair(image,FRONT_REVIEW[id],true) if FRONT_REVIEW.has(id) else pair(image,true,false)
	var rear:=reviewed_pair(image,REAR_REVIEW[id],false) if REAR_REVIEW.has(id) else pair(image,false,true)
	var reverse_lenses:=paired_candidates(image,false,false)
	# White rear paint or chrome is not proof of an actual reverse bulb.
	# Require proximity to the detected rear red lenses and inside them;
	# otherwise leave reverse as a soft ground spill only.
	var reverse:Array=[]
	if reverse_lenses.size()==2 and int(rear[0].area)>0 and not REAR_REVIEW.has(id):
		for side in 2:
			var a:Vector2=reverse_lenses[side].uv;var b:Vector2=rear[side].uv
			if absf(a.y-b.y)<.045 and absf(a.x-.5)<absf(b.x-.5) and a.distance_to(b)<.16:
				reverse.append(packed(reverse_lenses[side],rect,angle,dim))
	if reverse.size()!=2:reverse=[]
	results[path]={"id":id,"sha256":FileAccess.get_sha256(path),"size":[dim.x,dim.y],"front":[packed(front[0],rect,angle,dim),packed(front[1],rect,angle,dim)],"rear":[packed(rear[0],rect,angle,dim),packed(rear[1],rect,angle,dim)],"reverse":reverse}
	# Machine-readable actual source evidence; no raster is written.

func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):quit(2);return
	var results:Dictionary={}
	for car in Catalog.all():
		var texture:=load(str(car.texture)) as Texture2D
		if texture==null:continue
		var rect:=Catalog.alpha_bounds(texture.get_image())
		var sideways:=bool(car.get("sprite_sideways",rect.size.x>rect.size.y*1.08))
		var angle:=deg_to_rad(float(car.get("sprite_rotation_degrees",90.0 if sideways else 180.0)))
		calibrate(texture,rect,angle,str(car.id),results)
	for index in Traffic.model_count():
		var art:=Traffic.appearance_for(index)
		if art.is_empty():continue
		calibrate(art.texture,art.region,art.rotation,"traffic-%d"%index,results)
	var police:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://data/police_vehicle_catalog.json"))
	for model in police.vehicles:
		var art:=Traffic.patrol_appearance(model)
		if art.is_empty():continue
		calibrate(art.texture,art.region,art.rotation,str(model.id),results)
	var default_texture:=load("res://assets/player_car.png") as Texture2D
	calibrate(default_texture,Catalog.alpha_bounds(default_texture.get_image()),PI,"legacy-default",results)
	# These actual source PNGs were individually inspected at full resolution.
	# Coordinates are raw source UV (chassis-left/right order), not model names
	# inferred from real-world reference photography.
	var reviews:Dictionary={
		"acura-integra":{"front":[[.82,.852,.19,.065,true],[.18,.852,.19,.065,true]],"rear":[[.84,.090,.09,.08,true],[.16,.090,.09,.08,true]],"reverse":[]},
		"bugatti-chiron":{"front":[[.735,.837,.17,.046,true],[.265,.837,.17,.046,true]],"rear":[[.790,.117,.055,.032,true],[.210,.117,.055,.032,true]],"reverse":[]},
		"dodge-charger":{"front":[[.819,.859,.13,.050,true],[.176,.859,.13,.050,true]],"rear":[[.716,.051,.25,.026,true],[.287,.051,.25,.026,true]],"reverse":[]},
		"ford-f150":{"front":[[.81,.826,.12,.064,true],[.19,.826,.12,.064,true]],"rear":[[.77,.091,.055,.027,false],[.23,.091,.055,.027,false]],"reverse":[]},
		"lamborghini-urus":{"front":[[.80,.839,.16,.074,true],[.20,.839,.16,.074,true]],"rear":[[.81,.075,.085,.060,true],[.19,.075,.085,.060,true]],"reverse":[]},
		"tesla-model-s":{"front":[[.803,.850,.17,.080,true],[.198,.850,.17,.080,true]],"rear":[[.818,.072,.14,.098,true],[.185,.071,.14,.098,true]],"reverse":[]}
	}
	for row in results.values():
		if reviews.has(row.id):
			row.merge(reviews[row.id],true);row.method="visually_reviewed_raw_source"
		else:
			row.method="visually_reviewed_canonical" if FRONT_REVIEW.has(row.id) or REAR_REVIEW.has(row.id) else "bilateral_source_pixel_analysis"
	var output:=FileAccess.open("res://data/vehicle_lamp_layouts.json",FileAccess.WRITE)
	output.store_string(JSON.stringify({"version":1,"sources":results},"  ",true)+"\n")
	var front_matches:=0;var rear_matches:=0;var reverse_matches:=0
	for row in results.values():
		if bool(row.front[0][4]) and bool(row.front[1][4]):front_matches+=1
		if bool(row.rear[0][4]) and bool(row.rear[1][4]):rear_matches+=1
		if row.reverse.size()==2:reverse_matches+=1
	print("LAMP CALIBRATION ",results.size()," front bilateral evidence ",front_matches," rear red bilateral evidence ",rear_matches," reverse adjacent evidence ",reverse_matches)
	quit()
