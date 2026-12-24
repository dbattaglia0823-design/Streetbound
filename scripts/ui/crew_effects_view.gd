extends RefCounted
## Presentation of the existing fictional crew quote, never a new bonus.
const Rules=preload("res://scripts/world/driving_contract_rules.gd")
const Mini=preload("res://scripts/robbery/robbery_session.gd")

static func _number(value:float)->String:
	var rounded:=roundf(value*10.0)/10.0
	return str(roundi(rounded)) if is_equal_approx(rounded,roundf(rounded)) else "%.1f"%rounded

static func effect_text(id:String,xp:int,offer:Dictionary={})->String:
	var effect:=Rules.crew_member_effects(id,xp)
	if effect.is_empty():return ""
	var pieces:PackedStringArray=[]
	if float(effect.speed)>0.0:
		var factor:=1.0-minf(float(effect.speed),0.35)
		# Current collection minigame divides its clock by hold_factor;
		# legacy hold jobs instead require less progress time.
		if offer.is_empty():
			pieces.append("Minigame +%s%% time"%_number((1.0/factor-1.0)*100.0))
		elif Mini.supports(offer):
			pieces.append("Mini +%ss"%_number(Mini.duration(offer,factor)-Mini.duration(offer)))
		else:
			pieces.append("Hold −%s%%"%_number((1.0-factor)*100.0))
	if float(effect.cash)>0.0:pieces.append(("%s +%s%%"%["Gross cash" if offer.is_empty() else "Gross",_number(float(effect.cash)*100.0)]))
	if int(effect.rep)>0:pieces.append("Rep +%d"%int(effect.rep))
	if float(effect.time)>0.0:pieces.append("%s +%s%%"%["Contract time" if offer.is_empty() else "Limit",_number(float(effect.time)*100.0)])
	return " · ".join(pieces)

static func cut_text(id:String,xp:int)->String:
	var effect:=Rules.crew_member_effects(id,xp)
	return "%s%% cut"%_number(float(effect.cut)*100.0) if not effect.is_empty() else ""

static func explanation(id:String,xp:int,offer:Dictionary={})->String:
	var effect:=Rules.crew_member_effects(id,xp)
	if effect.is_empty():return ""
	var text:=effect_text(id,xp,offer)+" · "+cut_text(id,xp)
	if float(effect.speed)>0.0 and offer.is_empty():
		text+=". Collection clock increases before job-specific caps; legacy hold tasks take less time"
	return text+". Applies only when assigned and crew is used on a robbery contract. The cut is taken from gross cash; individual bonuses combine subject to crew and mission caps."
