extends RefCounted
## Frozen pre-edge-fill layout used only as an exact previous-bay oracle.
const Access=preload("res://scripts/world/parking_access.gd")
static func stall_layout(prop: Dictionary) -> Array[Dictionary]:
	var outline:=Access.lot_outline(prop)
	var half:=Access.v(prop.size)*.5
	if outline.size()<3:outline=PackedVector2Array([-half,Vector2(half.x,-half.y),half,Vector2(-half.x,half.y)])
	var across:=Access.stall_axis(prop)
	var along:=Vector2(across.y,-across.x)
	var length:=absf(along.x)*half.x*2.0+absf(along.y)*half.y*2.0
	var breadth:=absf(across.x)*half.x*2.0+absf(across.y)*half.y*2.0
	var width:=clampf(float(prop.get("stall_width",3.0)),2.6,5.2)
	var result: Array[Dictionary]=[]
	var margin:=6.0 if length>=12.0+width*2.0 else 1.0
	var columns:=clampi(floori((length-2.0*margin)/width),0,120)
	var inset:=.5 if breadth<13.5 else 1.0
	var usable:=breadth-2.0*inset
	# A truck-length row is useful only if it doesn't consume an otherwise
	# viable compact row pair. Shorter parcels can retain their compact bays.
	var standard_pairs:=floori(usable/(2.0*Access.STALL_DEPTH_M+Access.AISLE_WIDTH_M))
	var large_pairs:=floori(usable/(2.0*Access.LARGE_STALL_DEPTH_M+Access.AISLE_WIDTH_M))
	var depth:=Access.LARGE_STALL_DEPTH_M if width>=3.2-.001 and usable>=Access.LARGE_STALL_DEPTH_M+Access.AISLE_WIDTH_M and large_pairs>=standard_pairs else Access.STALL_DEPTH_M
	var module:=2.0*depth+Access.AISLE_WIDTH_M
	var pairs:=clampi(floori(usable/module),0,30)
	var single:=pairs==0 and usable>=depth+Access.AISLE_WIDTH_M
	if columns==0 or (pairs==0 and not single):return result
	var access: Dictionary=prop.get("road_access",{})
	var reserve_cross:=false
	var entry_station:=0.0
	var entry_across:=0.0
	var entry_along:=0.0
	if not access.is_empty():
		var outward:=Access.v(access.outward)
		reserve_cross=absf(outward.dot(across))>=absf(outward.dot(along))
		entry_station=Access.v(access.entry).dot(along)
		entry_across=outward.dot(across)
		entry_along=outward.dot(along)
	var first:=-breadth*.5+inset
	var last:=breadth*.5-inset
	var gap:=maxf(0.0,usable-float(pairs)*module)/maxf(1.0,float(pairs-1))
	var blockers:Array=prop.get("stall_blockers",[])
	for row in (1 if single else pairs*2):
		var low_bank:=row%2==0
		if single:low_bank=entry_across>=0.0
		var bank:=floori(float(row)*.5)
		var head_y:=first+float(bank)*(module+gap) if low_bank else first+float(bank)*(module+gap)+module
		if single or pairs==1:head_y=first if low_bank else last
		var direction:=1.0 if low_bank else -1.0
		var open_y:=head_y+direction*depth
		var aisle_y:=open_y+direction*Access.AISLE_WIDTH_M
		for column in columns:
			var x: float=-float(columns)*width*.5+float(column)*width
			# Reserve the actual transverse ingress column across all banks.
			if reserve_cross and absf(x+width*.5-entry_station)<(Access.width_m(prop)+width)*.5:continue
			if pairs>1 and not reserve_cross and entry_along<-.5 and x< -length*.5+6.0:continue
			if pairs>1 and not reserve_cross and entry_along>.5 and x+width>length*.5-6.0:continue
			var a:=along*x+across*open_y
			var b:=along*x+across*head_y
			var c:=along*(x+width)+across*head_y
			var d:=along*(x+width)+across*open_y
			var corners:=PackedVector2Array([a,b,c,d])
			var aisle:=PackedVector2Array([a,d,along*(x+width)+across*aisle_y,along*x+across*aisle_y])
			if not Access._stall_inside(corners,outline) or not Access._stall_inside(aisle,outline):continue
			var blocked:=false
			for obstacle in blockers:
				if not Geometry2D.intersect_polygons(corners,obstacle).is_empty() or not Geometry2D.intersect_polygons(aisle,obstacle).is_empty():
					blocked=true;break
			if blocked:continue
			result.append({"corners":corners,"row":row,"column":column,"head":(b+c)*.5,"open":(a+d)*.5})
	return result
