extends RefCounted
## Only reviewed art may use the default route. Restart with -- --skyline-original to compare.
const APPROVED := ["chassis","bumpers","protection","cargo","engine","nitrous","suspension","tires","transmission","turbo"]
static var trees: Dictionary = {}

static func active(key: String) -> bool:
	return key in APPROVED and "--skyline-original" not in OS.get_cmdline_user_args()

static func path(key: String) -> String:
	var candidate := "res://assets/Skyline/"+key+".webp"
	if active(key) and ResourceLoader.exists(candidate,"Texture2D"):
		return candidate
	return "res://assets/ui/inventory/"+key+".webp"

static func canopy(index: int, legacy: Texture2D) -> Texture2D:
	if not trees.has(index):
		var key := "tree_0"+str(index+1)
		var texture: Texture2D
		if active(key) and ResourceLoader.exists(path(key),"Texture2D"):
			texture = load(path(key)) as Texture2D
		trees[index] = texture if texture != null else legacy
	return trees[index] as Texture2D

static var props: Dictionary = {}

static func drawable(key: String) -> Texture2D:
	if not props.has(key):
		var texture: Texture2D
		if active(key) and ResourceLoader.exists(path(key),"Texture2D"):
			texture=load(path(key)) as Texture2D
		props[key]=texture
	return props[key] as Texture2D
