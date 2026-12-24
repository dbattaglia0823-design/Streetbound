extends RefCounted
## Presentation-only normalization of the authoritative director snapshot.
## Map and HUD never create/claim a rotation or derive settlement values.
const Layer=preload("res://scripts/world/objective_road_layer.gd")
const Bonus=preload("res://scripts/world/dynamic_event_bonus.gd")
const WORLD_ID:=Bonus.WORLD_ID
const BONUS_COLOR:=Color("#ffad54")
const BONUS_TEXT:="+50% cash / driver XP / car XP / rep • Better parts"

static func supports_world(world_id:String)->bool:
	return Bonus.valid_world(world_id)

static func normalized(value:Variant,world_id:String,extent:Vector2)->Dictionary:
	if not supports_world(world_id) or not value is Dictionary:return {}
	var row:Dictionary=value
	if not Bonus.matches_claim(str(row.get("id","")),world_id,str(row.get("kind","")),str(row.get("target_id",""))):return {}
	if str(row.get("state","")) not in ["available","claimed"]:return {}
	var remaining:Variant=row.get("remaining_ms",0)
	var point:Variant=row.get("position_m")
	var layer:Variant=row.get("layer",0)
	var heat:Variant=row.get("heat",0)
	if not remaining is int or remaining<=0 or not point is Vector2 or not point.is_finite() or not Rect2(Vector2.ZERO,extent).has_point(point):return {}
	if not layer is int or not Layer.valid_layer(layer) or not heat is int or heat<0 or heat>5:return {}
	var result:=row.duplicate(true)
	result.name=str(result.get("name","Live event")).substr(0,96)
	return result

static func timer_text(milliseconds:int)->String:
	var seconds:=ceili(float(maxi(0,milliseconds))/1000.0)
	return "%02d:%02d"%[seconds/60,seconds%60]

static func kind_text(row:Dictionary)->String:
	return "STREET RACE" if row.get("kind")=="race" else "ROBBERY"

static func title(row:Dictionary)->String:
	return "LIVE • "+str(row.get("name","Event"))

static func status(row:Dictionary)->String:
	return "IN PROGRESS" if row.get("state")=="claimed" else "ENDS "+timer_text(int(row.get("remaining_ms",0)))

static func detail(row:Dictionary)->String:
	return "%s • HEAT %d/5 • %s\n%s\n%s"%[kind_text(row),int(row.get("heat",0)),status(row),BONUS_TEXT,"Meet the contact to enter." if row.get("kind")=="robbery" else "Drive to the race start."]+"\nOnly the bonus event is timed."
