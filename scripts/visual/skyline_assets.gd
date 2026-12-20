extends RefCounted
## Only reviewed art may use the default route. Restart with -- --skyline-original to compare.
const APPROVED := ["bumpers","bush2","bush4","cargo","chassis","engine","garden","iso-blue","iso-green","iso-grey","iso-orange","iso-purple","iso-red","iso-white","iso-yellow","lamp","laurel","nitrous","oak","pallets","planter","protection","rock","semitrailer","suspension","tires","traffic-06","traffic-07","traffic-08","traffic-09","transmission","tree_01","tree_02","turbo"]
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

const OAK := "Map Building Assets/Nature/OakTree.png"
const BOX_DIR := "Map Building Assets/Shipping Containers/"
const FINISHES := ["Blue","Green","Orange","Grey","White","Red","Yellow","Purple"]

static func yard_key(relative: String) -> String:
	if relative==OAK:return "oak"
	match relative:
		"Map Building Assets/Industrial Cargo/Semi-Truck Trailer.png":return "semitrailer"
		"Map Building Assets/Industrial Cargo/Pallets.png":return "pallets"
		"Map Building Assets/Nature/Bush2.png":return "bush2"
		"Map Building Assets/Nature/Bush4.png":return "bush4"
	if relative.begins_with(BOX_DIR):
		var paint:=relative.get_file().trim_suffix(" Shipping Container.png")
		if paint in FINISHES:return "iso-"+paint.to_lower()
	return ""

# Fleet source paths stay stable in maps, ownership, saved data and the catalog.
const FLEET := {
    "Vehicles/Traffic Vehicles/Box Truck.png": "traffic-09",
    "Vehicles/Traffic Vehicles/Pickup Truck.png": "traffic-08",
    "Vehicles/Traffic Vehicles/Taxi.png": "traffic-07",
    "Vehicles/Traffic Vehicles/Van.png": "traffic-06"
}
static func vehicle(relative: String) -> Texture2D:
	var key:=str(FLEET.get(relative,""))
	return null if key.is_empty() else drawable(key)
