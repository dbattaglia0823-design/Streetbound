extends RefCounted
## Native crisp abstract arcade tokens and original illustrated loot. The UI
## draws symbols, not real-world locks, security equipment or procedures.
const SYMBOL_NAMES=["CIRCLE","TRIANGLE","SQUARE","DIAMOND","STAR","HEXAGON"]
const SYMBOL_COLORS=[Color("#70d2e8"),Color("#f3bf6e"),Color("#bda5fa"),Color("#9ae2ae"),Color("#ef9a90"),Color("#84a8f4")]
const LOOT_NAMES={"cash bundle":"cash_bundle","cash brick":"cash_bundle","cash roll":"cash_roll","gold bar":"gold_bar","gold chain":"gold_chain","gold necklace":"gold_chain","diamond ring":"diamond_ring","gemstone":"gemstone","luxury watch":"luxury_watch","vintage watch":"luxury_watch","camera":"camera","console":"console","collectible":"collectible","small package":"small_package","valuable bundle":"small_package","valuable envelope":"small_package","collectible pack":"small_package","cargo crate":"cargo_crate"}
const LOOT_FALLBACK={"cash":"cash_bundle","gold":"gold_bar","necklace":"gold_chain","diamond":"gemstone","watch":"luxury_watch","box":"small_package"}
static var _textures:Dictionary={}

static func loot_texture(item:Dictionary)->Texture2D:
	var id:=str(LOOT_NAMES.get(str(item.get("name","")).to_lower(),LOOT_FALLBACK.get(str(item.get("art","")),"small_package")))
	if not _textures.has(id):
		var path:="res://assets/ui/robbery/"+id+".png"
		if ResourceLoader.exists(path,"Texture2D"):_textures[id]=load(path) as Texture2D
	return _textures.get(id) as Texture2D

class Token extends Control:
	var symbol:=-1
	var accent:=Color("#70d2e8")
	var dial:=false
	var muted:=false
	var hidden_card:=false
	const COLORS=[Color("#70d2e8"),Color("#f3bf6e"),Color("#bda5fa"),Color("#9ae2ae"),Color("#ef9a90"),Color("#84a8f4")]
	func _ready()->void:
		mouse_filter=Control.MOUSE_FILTER_IGNORE
		resized.connect(queue_redraw)
	func poly(center:Vector2,r:float,n:int,rotation:float=-PI*.5)->PackedVector2Array:
		var vertices:=PackedVector2Array()
		for i in n:vertices.append(center+Vector2.from_angle(rotation+TAU*float(i)/float(n))*r)
		return vertices
	func outline(points:PackedVector2Array,tint:Color,width:float)->void:
		var line:=points.duplicate()
		if not line.is_empty():line.append(line[0]);draw_polyline(line,tint,width,true)
	func _draw()->void:
		var c:=size*.5
		var r:=minf(size.x,size.y)*.36
		if r<3:return
		if symbol<0:
			if not hidden_card:return
			var back:=poly(c,r*.87,4)
			draw_colored_polygon(back,accent.darkened(.72))
			outline(back,accent.darkened(.25),2)
			outline(poly(c,r*.53,4),accent.darkened(.1),1.5)
			draw_circle(c,r*.10,accent,true,-1,true)
			return
		var tint:Color=accent if dial else COLORS[posmod(symbol,6)]
		if muted:tint=tint.darkened(.48)
		draw_circle(c,r*1.20,Color(tint.r,tint.g,tint.b,.08),true,-1,true)
		if dial:
			# A quarter-turn abstract arrow; orientation and target remain
			# distinguishable by geometry rather than color alone.
			draw_arc(c,r*1.05,0,TAU,40,tint.darkened(.4),2,true)
			for i in 4:
				var a:=Vector2.from_angle(-PI*.5+float(i)*PI*.5)
				draw_line(c+a*r*.83,c+a*r*1.08,tint.darkened(.12),2,true)
			var direction:=Vector2.UP.rotated(float(posmod(symbol,4))*PI*.5)
			var side:=direction.orthogonal()
			var arrow:=PackedVector2Array([c+direction*r*.88,c-direction*r*.12+side*r*.48,c-direction*r*.06+side*r*.18,c-direction*r*.62+side*r*.18,c-direction*r*.62-side*r*.18,c-direction*r*.06-side*r*.18,c-direction*r*.12-side*r*.48])
			draw_colored_polygon(arrow,tint)
			outline(arrow,tint.lightened(.25),1.6)
			return
		var points:=PackedVector2Array()
		match posmod(symbol,6):
			0:
				draw_circle(c,r,tint,true,-1,true)
				draw_arc(c,r*.62,-PI*.95,-PI*.15,18,tint.lightened(.42),2,true)
				draw_arc(c,r,0,TAU,48,tint.lightened(.3),1.5,true)
				return
			1:points=poly(c,r*1.12,3)
			2:points=poly(c,r*1.08,4,-PI*.25)
			3:points=poly(c,r,4)
			5:points=poly(c,r,6)
			4:
				for i in 10:points.append(c+Vector2.from_angle(-PI*.5+TAU*float(i)/10.0)*r*(1.0 if i%2==0 else .47))
		draw_colored_polygon(points,tint)
		outline(points,tint.lightened(.32),1.6)
		var inner:=PackedVector2Array()
		for p in points:inner.append(c+(p-c)*.56)
		outline(inner,Color(1,1,1,.25),1)

class LootFallback extends Control:
	var art:="box"
	func _ready()->void:
		mouse_filter=Control.MOUSE_FILTER_IGNORE
		resized.connect(queue_redraw)
	func _draw()->void:
		var c:=size*.5
		var r:=minf(size.x,size.y)*.37
		if r<3:return
		var metal:=Color("#f3c978")
		var mint:=Color("#8adeb3")
		draw_circle(c,r*1.04,Color("#24343e"),true,-1,true)
		match art:
			"diamond":
				var p:=PackedVector2Array([c+Vector2(-r*.8,-r*.22),c+Vector2(-r*.44,-r*.64),c+Vector2(r*.44,-r*.64),c+Vector2(r*.8,-r*.22),c+Vector2(0,r*.77)])
				draw_colored_polygon(p,Color("#80d8ee"))
				draw_polyline(PackedVector2Array([p[0],c,p[2],p[3],c,p[4],p[0]]),Color("#d2f5ff"),1.5,true)
			"watch":
				draw_rect(Rect2(c-Vector2(r*.28,r),Vector2(r*.56,r*2.0)),Color("#7e9aa8"))
				draw_circle(c,r*.65,metal,true,-1,true)
				draw_circle(c,r*.49,Color("#18232c"),true,-1,true)
				draw_line(c,c+Vector2(-r*.2,-r*.2),metal,2,true)
				draw_line(c,c+Vector2(r*.25,0),metal,2,true)
			"necklace":draw_arc(c,r*.68,.15,PI-.15,30,metal,4,true);draw_circle(c+Vector2(0,r*.68),r*.16,metal,true,-1,true)
			"cash":
				for i in 3:draw_rect(Rect2(c-Vector2(r*.8,r*.48)+Vector2(0,float(i)*r*.2),Vector2(r*1.6,r*.63)),mint.darkened(float(2-i)*.17))
				draw_rect(Rect2(c-Vector2(r*.19,r*.51),Vector2(r*.38,r*1.0)),Color("#d2d8b5"))
			"gold":
				draw_colored_polygon(PackedVector2Array([c+Vector2(-r*.8,r*.4),c+Vector2(-r*.5,-r*.45),c+Vector2(r*.5,-r*.45),c+Vector2(r*.8,r*.4)]),metal)
				draw_line(c+Vector2(-r*.48,-r*.42),c+Vector2(r*.48,-r*.42),Color("#fff0c0"),2,true)
			_:
				draw_rect(Rect2(c-Vector2(r*.68,r*.56),Vector2(r*1.36,r*1.12)),Color("#ae8254"))
				draw_rect(Rect2(c-Vector2(r*.68,r*.56),Vector2(r*1.36,r*1.12)),metal,false,2)
				draw_line(c+Vector2(-r*.65,-r*.52),c+Vector2(r*.65,r*.52),metal,2,true)
				draw_line(c+Vector2(r*.65,-r*.52),c+Vector2(-r*.65,r*.52),metal,2,true)

class StageField extends Control:
	## Low-overdraw vector field; retained draw commands only change on
	## layout resize or a new board. No particle loop or idle shader.
	var accent:=Color("#80c5e8")
	var kind:="generic"
	func _ready()->void:
		mouse_filter=Control.MOUSE_FILTER_IGNORE
		resized.connect(queue_redraw)
	func _draw()->void:
		var faint:=Color(accent.r,accent.g,accent.b,.046)
		var line:=Color(accent.r,accent.g,accent.b,.14)
		var center:=size*.5
		for x in range(24,int(size.x),36):
			draw_line(Vector2(x,8),Vector2(x,size.y-8),faint,1)
		for y in range(24,int(size.y),36):
			draw_line(Vector2(8,y),Vector2(size.x-8,y),faint,1)
		var radius:=minf(size.x,size.y)*.41
		if kind in ["bank","jewelry"]:
			draw_arc(center,radius,0,TAU,60,line,1.5,true)
			draw_arc(center,radius*.76,0,TAU,48,faint,2,true)
		elif kind=="warehouse":
			for i in 5:
				var x:=12.0+float(i)*9.0
				draw_line(Vector2(x,12),Vector2(x+28,40),line,2,true)
		else:
			var diamond:=PackedVector2Array([center+Vector2(0,-radius),center+Vector2(radius,0),center+Vector2(0,radius),center+Vector2(-radius,0),center+Vector2(0,-radius)])
			draw_polyline(diamond,line,1.5,true)
		for corner in [Vector2(10,10),Vector2(size.x-10,10),Vector2(10,size.y-10),size-Vector2(10,10)]:
			var dx:=1.0 if corner.x<size.x*.5 else -1.0
			var dy:=1.0 if corner.y<size.y*.5 else -1.0
			draw_line(corner,corner+Vector2(14*dx,0),line,2,true)
			draw_line(corner,corner+Vector2(0,14*dy),line,2,true)
