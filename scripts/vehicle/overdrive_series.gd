extends RefCounted
## Advance only inside a paid finish transaction. No second reward endpoint.
const TEMPLATES:={
	"Street Cup":{"level":1,"steps":["race","race","race"]},
	"Dispatch":{"level":1,"steps":["job","job","job"]},
	"Cross Town":{"level":6,"steps":["job","race","job","race"]},
	"Slide School":{"level":6,"steps":["drift","drift","drift"]},
	"After Hours":{"level":18,"steps":["smuggling","getaway","robbery"]},
	"Last Car":{"level":35,"steps":["elimination","elimination","elimination"]},
	"Elite Tour":{"level":60,"steps":["race","job","race","job","race"],"rank":3},
	"Elite Grid":{"level":60,"steps":["race","race","race","race"],"rank":4},
	"Elite Crew":{"level":60,"steps":["job","job","job","job"],"rank":4}
}
# A published stage can be a race or a paid job. Multiple events with
# the same index are alternatives. Progress is independent per map.
static func valid_stage(e:Dictionary)->bool:
	if not (e.has("series_name") or e.has("series_step") or e.has("series_length")):return true
	var title:Variant=e.get("series_name")
	if not title is String or title.length()<1 or title.length()>28 or title.strip_edges()!=title:return false
	for c in title:
		if not "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 -_".contains(c):return false
	for k in ["series_step","series_length"]:
		var n:Variant=e.get(k)
		if typeof(n) not in [TYPE_FLOAT,TYPE_INT] or not is_finite(n) or n!=floorf(n) or n<1 or n>16:return false
	return e.series_length>=2 and e.series_step<=e.series_length and e.get("repeatable",true)==true

static func stage_key(world:String,e:Dictionary)->String:
	return "map/"+world.sha256_text()+"/%d/"%int(e.series_length)+e.series_name

static func authored(state:Dictionary,world:String,e:Dictionary,rule:Dictionary,paid:bool)->String:
	if not e.has("series_name") or not paid or rule.place!=1 or not valid_stage(e):return ""
	var key:=stage_key(world,e)
	if not state.progress.has(key) and state.progress.size()>=4000:return "Map series limit reached"
	var step:int=int(state.progress.get(key,0))+1
	if step!=int(e.series_step):return ""
	state.progress[key]=step%int(e.series_length)
	if step<e.series_length:return "%s   %d/%d   Find stage %d in Championships"%[e.series_name,step,e.series_length,step+1]
	return champion(state,key,e.series_name,rule)

static func champion(state:Dictionary,key:String,title:String,rule:Dictionary)->String:
	state.titles+=1
	state.wins[key]=int(state.wins.get(key,0))+1
	if rule.hi>0:
		rule.lo=rule.hi
		rule.chance=100
	return title+"   CHAMPION"+("   /   Maximum part quantity" if rule.hi>0 else "")

static func next_step(state:Dictionary,title:String)->String:
	var steps:Array=TEMPLATES[title].steps
	return steps[clampi(int(state.progress.get(title,0)),0,steps.size()-1)]

static func advance(state:Dictionary,level:int,rule:Dictionary,activity:String,kind:String,paid:bool)->String:
	var title:=str(state.active)
	if not paid or not TEMPLATES.has(title):return ""
	var spec:Dictionary=TEMPLATES[title]
	if level<spec.level or rule.rank<spec.get("rank",0) or rule.place!=1:return ""
	if next_step(state,title) not in [activity,kind]:return ""
	var step:=int(state.progress.get(title,0))+1
	state.progress[title]=step%spec.steps.size()
	if step<spec.steps.size():return "%s   %d/%d   Next: %s"%[title,step,spec.steps.size(),next_step(state,title)]
	return champion(state,title,title,rule)
