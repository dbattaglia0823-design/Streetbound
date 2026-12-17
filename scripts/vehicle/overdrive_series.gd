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
	state.titles+=1
	state.wins[title]=int(state.wins.get(title,0))+1
	if rule.hi>0:
		rule.lo=rule.hi
		rule.chance=100
	return title+"   CHAMPION"+("   /   Maximum part quantity" if rule.hi>0 else "")
