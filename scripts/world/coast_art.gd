extends RefCounted
## Only individual map-art textures are loaded; no sheet dependency.
const BUILDING_ART := {
 "house": ["Map Building Assets/Buildings/Rural Building-Houses/House.png","Map Building Assets/Buildings/Rural Building-Houses/House2.png","Map Building Assets/Buildings/Rural Building-Houses/House3.png","Map Building Assets/Buildings/Farm/FarmHouse1.png","Map Building Assets/Buildings/Farm/FarmHouse2.png"],
 "coastal_house": ["Map Building Assets/Buildings/Rural Building-Houses/House.png","Map Building Assets/Buildings/Rural Building-Houses/House2.png","Map Building Assets/Buildings/Rural Building-Houses/House3.png"],
 "lodge": ["Map Building Assets/Buildings/Farm/FarmHouse1.png","Map Building Assets/Buildings/Farm/FarmHouse2.png"],
 "shop": ["Map Building Assets/Buildings/City Buildings/CornerShop.png","Map Building Assets/Buildings/City Buildings/ConnectedBuilding1.png","Map Building Assets/Buildings/City Buildings/ConnectedBuilding2.png","Map Building Assets/Buildings/City Buildings/ConnectedBuilding3.png","Map Building Assets/Buildings/City Buildings/ConnectedBuilding4.png","Map Building Assets/Buildings/City Buildings/ConnectedBuilding5.png"],
 "cafe": ["Map Building Assets/Buildings/City Buildings/CornerShop.png","Map Building Assets/Buildings/City Buildings/Diner.png"],
 "building": ["Map Building Assets/Buildings/City Buildings/Apartment.png","Map Building Assets/Buildings/City Buildings/Apartment2.png","Map Building Assets/Buildings/City Buildings/Office1.png","Map Building Assets/Buildings/City Buildings/Office2.png","Map Building Assets/Buildings/City Buildings/Office3.png","Map Building Assets/Buildings/City Buildings/Large Office.png","Map Building Assets/Buildings/Skyscraper/Skyscraper.png","Map Building Assets/Buildings/Skyscraper/Skyscraper2.png","Map Building Assets/Buildings/City Buildings/ConnectedBuilding1.png","Map Building Assets/Buildings/City Buildings/ConnectedBuilding2.png","Map Building Assets/Buildings/City Buildings/ConnectedBuilding3.png","Map Building Assets/Buildings/City Buildings/ConnectedBuilding4.png","Map Building Assets/Buildings/City Buildings/ConnectedBuilding5.png"],
 "office": ["Map Building Assets/Buildings/City Buildings/Office1.png","Map Building Assets/Buildings/City Buildings/Office2.png","Map Building Assets/Buildings/City Buildings/Office3.png","Map Building Assets/Buildings/City Buildings/Large Office.png"],
 "hotel": ["Map Building Assets/Buildings/City Buildings/Hotel.png","Map Building Assets/Buildings/City Buildings/Apartment.png"],
 "warehouse": ["Map Building Assets/Buildings/City Buildings/Warehouse.png","Map Building Assets/Buildings/Farm/Barn1.png","Map Building Assets/Buildings/Farm/Barn2.png"],
 "garage": ["Map Building Assets/Buildings/Garages/Service Garage.png","Map Building Assets/Buildings/City Buildings/Warehouse.png"],
 "workshop": ["Map Building Assets/Buildings/Garages/Service Garage.png","Map Building Assets/Buildings/City Buildings/Warehouse.png"],
 "showroom": ["Map Building Assets/Buildings/City Buildings/Office1.png","Map Building Assets/Buildings/City Buildings/Office2.png","Map Building Assets/Buildings/City Buildings/Large Office.png"],
 "fuel": ["Map Building Assets/Buildings/Garages/Service Garage.png","Map Building Assets/Buildings/City Buildings/CornerShop.png"]
}
const Locator=preload("res://scripts/world/asset_locator.gd")
# CPU wall times on the calling thread. Threaded get measures wait only.
static var measure:=false
static var stages:Dictionary={}
static func _sample(stage:String,start:int)->void:
 if not measure:return
 var elapsed:=Time.get_ticks_usec()-start
 var row:Dictionary=stages.get(stage,{"calls":0,"us":0,"peak_us":0})
 row.calls+=1
 row.us+=elapsed
 row.peak_us=maxi(row.peak_us,elapsed)
 stages[stage]=row

static var project_textures: Dictionary = {}
static var _vehicle_metadata: Dictionary={}
static var _vehicle_metadata_loaded:=false
static var _vehicle_thumbnails: Dictionary={}

static func vehicle_metadata(relative: String) -> Dictionary:
 if not _vehicle_metadata_loaded:
  _vehicle_metadata_loaded=true
  for source in ["res://data/player_vehicle_catalog.json","res://data/player_vehicle_additions.json","res://data/police_vehicle_catalog.json"]:
   var parsed: Variant=JSON.parse_string(FileAccess.get_file_as_string(source))
   if parsed is Dictionary:
    for entry in parsed.get("vehicles",[]):
     if entry is Dictionary:_vehicle_metadata[str(entry.get("texture","")).trim_prefix("res://assets/")]=entry
 return _vehicle_metadata.get(relative,{})

static func _vehicle_image(relative: String, source: Texture2D, max_side: int, layout: Dictionary={}) -> Texture2D:
 var mark:=Time.get_ticks_usec() if measure else 0
 var pixels:=source.get_image()
 if pixels==null:return source
 if pixels.is_compressed() and pixels.decompress()!=OK:return source
 if measure:
  _sample("readback_decompress",mark)
  mark=Time.get_ticks_usec()
 var used:=pixels.get_used_rect()
 if used.size.x<2 or used.size.y<2:return source
 var image:=pixels.get_region(used)
 if measure:
  _sample("alpha_bounds_crop",mark)
  mark=Time.get_ticks_usec()
 var metadata:=vehicle_metadata(relative)
 var sideways:=bool(metadata.get("sprite_sideways",image.get_width()>image.get_height()*1.08))
 var default_rotation:=(-90 if sideways else 0) if relative.begins_with("Vehicles/Traffic Vehicles/") else (90 if sideways else 180)
 var turns:=posmod(roundi(float(metadata.get("sprite_rotation_degrees",default_rotation))/90.0),4)
 if not layout.is_empty():
  layout.crop=[used.position.x,used.position.y,used.size.x,used.size.y]
  layout.turns=turns
  layout.pivot=[.5,.5]
 # Preserve the exact crop and Lanczos input, even for sideways traffic.
 if turns==3:image.rotate_90(COUNTERCLOCKWISE)
 elif turns==2:
  image.flip_x()
  image.flip_y()
 elif turns==1:image.rotate_90(CLOCKWISE)
 var factor:=minf(1.0,float(max_side)/maxf(image.get_width(),image.get_height()))
 if factor<1.0:image.resize(maxi(1,roundi(image.get_width()*factor)),maxi(1,roundi(image.get_height()*factor)),Image.INTERPOLATE_LANCZOS)
 if measure:
  _sample("orient_resize",mark)
  mark=Time.get_ticks_usec()
 var result:=ImageTexture.create_from_image(image)
 if measure:_sample("texture_create",mark)
 return result

const PREPARED:="res://generated/scenery/"
const RECIPE:=2
# All generated files are derived, project-local and explicitly prepared
# outside the game loop. A missing or invalid artifact is just a cache miss.
const PREPARED_MAX_ENTRIES:=1024
const PREPARED_MAX_INDEX_BYTES:=2*1024*1024
const PREPARED_MAX_FILE_BYTES:=4*1024*1024
const PREPARED_MAX_TOTAL_BYTES:=512*1024*1024
static var _manifest:Dictionary={}
static var _checked:=false
static var _resolved:Dictionary={}
static var _verified_sources:Dictionary={}

static func _file_stamp(path:String)->Array:
 var file:=FileAccess.open(path,FileAccess.READ)
 if file==null:return []
 var result:=[FileAccess.get_modified_time(path),file.get_length()]
 file.close()
 return result

static func _source_memo_current(memo:Dictionary)->bool:
 var stamps:Dictionary=memo.get("stamps",{})
 if stamps.is_empty():return false
 for path in stamps:
  if _file_stamp(path)!=stamps[path]:return false
 return true

static func _prepared_source_memo(source:String)->Dictionary:
 # Source content, import recipe, and the actual imported GPU source bytes
 # must all agree. No timestamp assumptions across launches.
 var config:=ConfigFile.new()
 if config.load(source+".import")!=OK:return {}
 var imported:Variant=config.get_value("deps","dest_files",[])
 if not imported is Array or imported.is_empty() or imported.size()>8:return {}
 var paths:Array=[source,source+".import"]
 for path in imported:
  if not path is String or not path.begins_with("res://.godot/imported/") or ".." in path:return {}
  paths.append(path)
 var stamps:Dictionary={}
 var digests:Array=[]
 for path in paths:
  var stamp:=_file_stamp(path)
  if stamp.is_empty():return {}
  var digest:=FileAccess.get_sha256(path)
  if digest.is_empty():return {}
  stamps[path]=stamp
  digests.append([path,digest])
 var memo:={"identity":JSON.stringify([digests[0][1],digests[1][1],digests.slice(2),Engine.get_version_info().get("hash","")]).sha256_text(),"stamps":stamps}
 return memo if _source_memo_current(memo) else {}

static func prepared_source_identity(source:String)->String:
 return str(_prepared_source_memo(source).get("identity",""))

# Called only by the existing detached title/archive worker. No shared
# mutable state, no ResourceLoader, texture, node or rendering API.
static func prepared_world_identities(data:Dictionary)->Dictionary:
 if not OS.has_feature("editor") or OS.get_environment("STREETBOUND_DISABLE_PREPARED")=="1":return {}
 var file:=FileAccess.open(PREPARED+"index.json",FileAccess.READ)
 if file==null:return {}
 if file.get_length()>PREPARED_MAX_INDEX_BYTES:return {}
 var index:Variant=JSON.parse_string(file.get_as_text())
 file.close()
 if not index is Dictionary or index.size()>PREPARED_MAX_ENTRIES:return {}
 var result:Dictionary={}
 var props:Variant=data.get("props",[])
 if not props is Array:return result
 for prop in props:
  if not prop is Dictionary:continue
  var relative:=str(prop.get("asset_path",""))
  if not relative.begins_with("Vehicles/") or ".." in relative or "\\" in relative or ":" in relative or not index.has(relative):continue
  var source:="res://assets/"+relative
  if not result.has(source):
   var memo:=_prepared_source_memo(source)
   # The title already hashes source/import bytes in its detached worker.
   # Validate the exact prepared gameplay derivative there too, so large
   # first-use batches do not run dozens of SHA reads in driving frames.
   var row:Variant=index.get(relative)
   if not memo.is_empty() and row is Dictionary and row.get("source_identity")==memo.identity:
    var artifact:=PREPARED+relative.sha256_text()+".res"
    var proof:=_prepared_blob_memo(artifact,row.get("sha256"))
    if not proof.is_empty():memo["gameplay_blob"]=proof
   result[source]=memo
   if result.size()>=PREPARED_MAX_ENTRIES:break
 return result

static func _valid_prepared_blob(path:String,expected:Variant)->bool:
 if not expected is String or expected.length()!=64 or not FileAccess.file_exists(path):return false
 var file:=FileAccess.open(path,FileAccess.READ)
 if file==null:return false
 var size:=file.get_length()
 file.close()
 return size>0 and size<=PREPARED_MAX_FILE_BYTES and FileAccess.get_sha256(path)==expected

# The proof is session-local and always includes a real SHA-256 read. A
# changed length, timestamp, expected digest or path uses ordinary validation.
# No persistent timestamp-only trust and no weakening of missing-cache fallback.
static func _prepared_blob_memo(path:String,expected:Variant)->Dictionary:
 var stamp:=_file_stamp(path)
 if stamp.is_empty() or not _valid_prepared_blob(path,expected) or _file_stamp(path)!=stamp:return {}
 return {"path":path,"sha256":expected,"stamp":stamp}

static func _prepared_blob_current(proof:Dictionary,path:String,expected:Variant)->bool:
 return not proof.is_empty() and proof.get("path")==path and proof.get("sha256")==expected and _file_stamp(path)==proof.get("stamp")

static func recipe_key(relative:String)->String:
 var meta:=vehicle_metadata(relative)
 return str([RECIPE,meta.get("sprite_sideways"),meta.get("sprite_rotation_degrees")])

static func prepared_path(relative:String,source:String,preview:=false)->String:
 if not relative.begins_with("Vehicles/") or source!="res://assets/"+relative:return ""
 if not _checked:
  _checked=true
  if OS.get_environment("STREETBOUND_DISABLE_PREPARED")!="1" and FileAccess.file_exists(PREPARED+"index.json"):
   var index_file:=FileAccess.open(PREPARED+"index.json",FileAccess.READ)
   if index_file!=null and index_file.get_length()<=PREPARED_MAX_INDEX_BYTES:
    var data:Variant=JSON.parse_string(index_file.get_as_text())
    if data is Dictionary and data.size()<=PREPARED_MAX_ENTRIES:_manifest=data
   if index_file!=null:index_file.close()
 var cache_key:=relative+"@128" if preview else relative
 if _resolved.has(cache_key):return _resolved[cache_key]
 _resolved[cache_key]=""
 var info:Variant=_manifest.get(relative)
 if not info is Dictionary or info.get("recipe")!=recipe_key(relative):return ""
 var size:Variant=info.get("preview_size" if preview else "size")
 if not size is Array or size.size()!=2:return ""
 for dimension in size:
  if typeof(dimension) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(dimension) or dimension<1 or dimension>(128 if preview else 512) or dimension!=floorf(dimension):return ""
 if OS.has_feature("editor"):
  var memo:Dictionary=_verified_sources.get(source,{})
  if memo.is_empty() or not _source_memo_current(memo):
   var stamp:=Time.get_ticks_usec() if measure else 0
   memo=_prepared_source_memo(source)
   _verified_sources[source]=memo
   if measure:_sample("prepared_source_identity",stamp)
  if str(memo.get("identity","")).is_empty() or info.get("source_identity")!=memo.identity:return ""
 var path:=PREPARED+cache_key.sha256_text()+".res"
 var stamp:=Time.get_ticks_usec() if measure else 0
 var expected:Variant=info.get("preview_sha256" if preview else "sha256")
 var proof:Dictionary=_verified_sources.get(source,{}).get("gameplay_blob",{}) if not preview and OS.has_feature("editor") else {}
 if (_prepared_blob_current(proof,path,expected) or _valid_prepared_blob(path,expected)) and ResourceLoader.exists(path,"Texture2D"):
  _resolved[cache_key]=path
 if measure:_sample("prepared_blob_check",stamp)
 return _resolved[cache_key]

static func cached_vehicle_thumbnail(relative: String) -> Texture2D:
 return _vehicle_thumbnails.get(relative) as Texture2D

static func vehicle_thumbnail(relative: String) -> Texture2D:
 if _vehicle_thumbnails.has(relative):return _vehicle_thumbnails[relative]
 var path:=standalone_path(relative)
 if path.is_empty():return null
 var mark:=Time.get_ticks_usec() if measure else 0
 var baked_path:=prepared_path(relative,path,true)
 if not baked_path.is_empty():
  var baked:=ResourceLoader.load(baked_path,"Texture2D") as Texture2D
  var dimensions:Array=_manifest[relative].preview_size
  if baked!=null and baked.get_width()==dimensions[0] and baked.get_height()==dimensions[1]:
   if measure:_sample("prepared_thumbnail",mark)
   _vehicle_thumbnails[relative]=baked
   return baked
 var original:=ResourceLoader.load(path,"Texture2D",ResourceLoader.CACHE_MODE_IGNORE) as Texture2D
 if measure:_sample("thumbnail_load",mark)
 if original==null:return null
 var thumbnail:=_vehicle_image(relative,original,128)
 _vehicle_thumbnails[relative]=thumbnail
 return thumbnail

# Exact historical assets retained for pre-raster map placements only.
# Their original metadata and image bytes preserve old authored colliders.
static func legacy_map_art_path(relative: String) -> bool:
 return relative in ["Map Building Assets/Nature/Oak.svg","Map Building Assets/Nature/Pine.svg","Map Building Assets/Nature/Palm.svg","Map Building Assets/Nature/Rock.svg"]

## Map artwork must be a complete, individual file. Never load sheet regions.
static func standalone_path(relative: String) -> String:
 if not (relative.begins_with("Buildings/") or relative.begins_with("Map Building Assets/") or relative.begins_with("Vehicles/")) or ".." in relative or "\\" in relative or ":" in relative:
  return ""
 if "sprite sheets" in relative.to_lower() or relative.get_extension().to_lower() not in ["png","webp","svg"]:
  return ""
 return Locator.resolve("res://assets/"+relative,"Texture2D",true)

# Start a bounded batch of imported texture decodes. Only the main thread
# reads or edits the cache and constructs the cropped vehicle ImageTexture.
static var loading: Dictionary={}
# Retain completed speculative resources without blocking the driving thread.
# Otherwise abandoned predictions fill all ten loader slots indefinitely.
static var prefetched: Dictionary={}
static func collect_prefetched() -> void:
 for path in loading.keys():
  var status:=ResourceLoader.load_threaded_get_status(path)
  if status==ResourceLoader.THREAD_LOAD_LOADED:
   var resource:=ResourceLoader.load_threaded_get(path) as Texture2D
   loading.erase(path)
   if resource!=null:
    if prefetched.size()>=48:prefetched.erase(prefetched.keys()[0])
    prefetched[path]=resource
  elif status==ResourceLoader.THREAD_LOAD_FAILED or status==ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
   loading.erase(path)

static func _take_import(path:String) -> Texture2D:
 if prefetched.has(path):
  var ready:Texture2D=prefetched[path]
  prefetched.erase(path)
  return ready
 if loading.erase(path):return ResourceLoader.load_threaded_get(path) as Texture2D
 return load(path) as Texture2D

static func prefetch(props:Array,indices:Array) -> void:
 if OS.has_feature("web") or DisplayServer.get_name()=="headless":return
 collect_prefetched()
 for index in indices:
  if loading.size()>=10:return
  var relative:=str(props[int(index)].get("asset_path",""))
  if relative.is_empty():continue
  var path:=standalone_path(relative)
  if path.is_empty() or project_textures.has(path):continue
  var variant:=prepared_path(relative,path)
  if not variant.is_empty():path=variant
  if loading.has(path) or prefetched.has(path) or ResourceLoader.has_cached(path):continue
  if ResourceLoader.exists(path,"Texture2D") and ResourceLoader.load_threaded_request(path,"Texture2D")==OK:
   loading[path]=true

## A speculative stream slice must never synchronously wait for an import
## that is already being decoded. Required active-cell builds still call
## project_sprite directly and can finish immediately for collision safety.
static func warm_sprite_pending(relative:String)->bool:
 if OS.has_feature("web") or DisplayServer.get_name()=="headless" or relative.is_empty():return false
 var source:=standalone_path(relative)
 if source.is_empty() or project_textures.has(source):return false
 var variant:=prepared_path(relative,source)
 var path:=source if variant.is_empty() else variant
 if prefetched.has(path):return false
 if loading.has(path):
  var status:=ResourceLoader.load_threaded_get_status(path)
  if status==ResourceLoader.THREAD_LOAD_IN_PROGRESS:return true
  if status==ResourceLoader.THREAD_LOAD_LOADED:return false
  loading.erase(path)
  return false
 if ResourceLoader.has_cached(path):return false
 if not ResourceLoader.exists(path,"Texture2D"):return false
 if loading.size()>=10:return true
 if ResourceLoader.load_threaded_request(path,"Texture2D")==OK:
  loading[path]=true
  return true
 return false

static func finish_prefetch() -> void:
 for path in loading.keys():
  ResourceLoader.load_threaded_get(path)
  loading.erase(path)
 prefetched.clear()

## Draw-only previews. Selection, transforms and collision always use project_sprite.
const Skyline=preload("res://scripts/visual/skyline_assets.gd")
const Fit=preload("res://scripts/dev/building_selection_footprint.gd")
static var _display_rotated: Dictionary={}

## Drawing only. The original authored asset is still used by collision,
## selection, source serialization, dependency verification and dimensions.
static func display_sprite(relative: String, authored: Texture2D) -> Texture2D:
 var route:=Skyline.display_route(relative)
 if route.is_empty():return authored
 var substitute:=project_sprite(str(route.get("path","")))
 if substitute==null:return authored
 var turns:=posmod(int(route.get("quarter_turns",0)),4)
 if turns==0:return substitute
 if not _display_rotated.has(relative):
  var image:=substitute.get_image()
  if image==null or image.is_empty():return authored
  if image.is_compressed() and image.decompress()!=OK:return authored
  for i in turns:image.rotate_90(CLOCKWISE)
  _display_rotated[relative]=ImageTexture.create_from_image(image)
 return _display_rotated[relative] as Texture2D

static func display_rect(relative:String,authored: Texture2D,displayed: Texture2D,size: Vector2,kind:String) -> Rect2:
 if displayed==authored:return Rect2(-size*.5,size)
 var target:=Fit.collision_rect(authored,size,kind,relative)
 # Fit the opaque replacement pixels inside the unchanged authored collider.
 # This also handles original art with substantial transparent padding.
 var bounds:=Fit.collision_rect(displayed,Vector2.ONE,kind,relative)
 if not target.has_area() or not bounds.has_area():return Rect2(-size*.5,size)
 var extent:=target.size/bounds.size
 return Rect2(target.position-(bounds.position+Vector2(.5,.5))*extent,extent)

static func editor_preview(relative:String, fallback:Texture2D, region:Array=[]) -> Texture2D:
 if not region.is_empty():return fallback
 var displayed:=display_sprite(relative,fallback)
 if displayed!=fallback:return displayed
 var yard:=Skyline.yard_key(relative)
 var replacement:Texture2D=Skyline.vehicle(relative) if yard.is_empty() else Skyline.drawable(yard)
 if replacement==null:return fallback
 if relative.begins_with("Vehicles/") and not relative.begins_with("Vehicles/Traffic Vehicles/"):
  # Playable renders, like their originals, face down. Display them nose up.
  var cache_key:="preview/"+relative
  if not _vehicle_thumbnails.has(cache_key):
   _vehicle_thumbnails[cache_key]=_vehicle_image(relative,replacement,128)
  return _vehicle_thumbnails[cache_key]
 return replacement

static func project_sprite(relative: String, region: Array = []) -> Texture2D:
 if not region.is_empty():return null
 var path:=standalone_path(relative)
 if path.is_empty():return null
 if project_textures.has(path):return project_textures[path]
 var variant:=prepared_path(relative,path)
 if not variant.is_empty():
  var start:=Time.get_ticks_usec() if measure else 0
  var baked:Texture2D=_take_import(variant)
  if measure:_sample("prepared_vehicle",start)
  var size:Variant=_manifest[relative].get("size")
  if baked!=null and size is Array and size.size()==2 and baked.get_width()==int(size[0]) and baked.get_height()==int(size[1]):
   project_textures[path]=baked
   return baked
 if ResourceLoader.exists(path,"Texture2D"):
  var imported:Texture2D
  var mark:=Time.get_ticks_usec() if measure else 0
  var was_loading:=loading.has(path) or prefetched.has(path)
  imported=_take_import(path)
  if measure:_sample("threaded_get" if was_loading else "load_sprite",mark)
  if imported!=null:
   var texture:=_vehicle_image(relative,imported,512) if relative.begins_with("Vehicles/") else imported
   project_textures[path]=texture
   return texture
 if not FileAccess.file_exists(path):return null
 var image := Image.new()
 var result: Error = ERR_FILE_UNRECOGNIZED
 match path.get_extension().to_lower():
  "png":result=image.load_png_from_buffer(FileAccess.get_file_as_bytes(path))
  "webp":result=image.load_webp_from_buffer(FileAccess.get_file_as_bytes(path))
  "svg":result=image.load_svg_from_string(FileAccess.get_file_as_string(path))
 if result!=OK:return null
 var texture := ImageTexture.create_from_image(image)
 project_textures[path]=texture
 return texture

static func sprite(kind: String, seed_value: int) -> Texture2D:
 if BUILDING_ART.has(kind):
  var available: Array = BUILDING_ART[kind]
  if available.is_empty():return null
  var index: int = posmod(seed_value,available.size())
  return project_sprite(str(available[index]))
 # Generated props already used these fallbacks. Avoid walking the entire
 # asset tree for four legacy SVG names. Authored asset paths resolve above.
 if kind in ["tree","pine","palm"]:return canopy_at(posmod(seed_value,TOOLKIT_TREES.size()))
 return null

## Limited generated-art production trial. The same resolver is used by the
## scenery and shadow passes. Never alter authored art, landmarks or footprints.
const TOOLKIT_WAREHOUSE = preload("res://assets/ToolkitArt/warehouse_01.png")
const TOOLKIT_TREES = [preload("res://assets/ToolkitArt/tree_01.png"),preload("res://assets/ToolkitArt/tree_02.png")]
## Production-only draw textures for implicit oak, pine and palm props.
## The original two Toolkit textures remain authoritative for editor selection,
## project asset resolution, collision, legacy/preview paths and all other art.
const FOLIAGE_DETAIL := [
 preload("res://assets/environment/foliage/oak.png"),
 preload("res://assets/environment/foliage/broadleaf.png"),
 preload("res://assets/environment/foliage/pine.png"),
 preload("res://assets/environment/foliage/palm.png")]
# Alpha extents at the existing scenery shader's .12 cutout edge, measured
# from imported PNGs. Fitting is O(1) on each static draw; no image readback.
const TOOLKIT_FOLIAGE_BOUNDS := [
 Rect2(4.0/104.0,5.0/98.0,95.0/104.0,89.0/98.0),
 Rect2(5.0/100.0,9.0/94.0,85.0/100.0,80.0/94.0)]
const DETAIL_FOLIAGE_BOUNDS := [
 Rect2(17.0/384.0,16.0/384.0,349.0/384.0,351.0/384.0),
 Rect2(18.0/384.0,17.0/384.0,347.0/384.0,350.0/384.0),
 Rect2(17.0/384.0,18.0/384.0,349.0/384.0,347.0/384.0),
 Rect2(17.0/384.0,27.0/384.0,349.0/384.0,328.0/384.0)]


static func foliage_display_sprite(prop:Dictionary,authored:Texture2D)->Texture2D:
 # Explicit artwork, landmarks, opting into alternative Skyline art, and
 # unknown source texture identities are untouched. This resolver is called
 # only by the scenery and matching shadow draw passes.
 if authored==null or not TOOLKIT_TREES.has(authored):return authored
 if prop.has("asset_path") or prop.has("poi") or prop.has("downtown_pilot_style") or Skyline.preview_enabled():return authored
 var kind:=str(prop.get("kind",""))
 match kind:
  "tree":return FOLIAGE_DETAIL[posmod(int(prop.get("seed",0)),2)]
  "pine":return FOLIAGE_DETAIL[2]
  "palm":return FOLIAGE_DETAIL[3]
 return authored


static func foliage_display_rect(authored:Texture2D,displayed:Texture2D,size:Vector2)->Rect2:
 if displayed==authored:return Rect2(-size*.5,size)
 var original:=TOOLKIT_TREES.find(authored)
 var replacement:=FOLIAGE_DETAIL.find(displayed)
 if original<0 or replacement<0:return Rect2(-size*.5,size)
 var target:Rect2=TOOLKIT_FOLIAGE_BOUNDS[original]
 var source:Rect2=DETAIL_FOLIAGE_BOUNDS[replacement]
 var extent:=target.size*size/source.size
 # Exact old visible alpha bounds in the original prop's local axes and
 # center; only leaf detail/silhouette changes, not world-space footprint.
 return Rect2(-size*.5+target.position*size-source.position*extent,extent)


static var toolkit_art_enabled := true

static func toolkit_sprite(prop: Dictionary) -> Texture2D:
 if not toolkit_art_enabled or prop.has("asset_path") or prop.has("authoring_id") or prop.has("editor_source_id") or prop.has("poi") or prop.has("downtown_pilot_style"):return null
 var kind:=str(prop.get("kind",""))
 if str(prop.get("asset_kind",kind))!=kind:return null
 var size: Array=prop.get("size",[])
 if size.size()!=2 or float(size[0])<=0.0 or float(size[1])<=0.0:return null
 var ratio:=float(size[0])/float(size[1])
 var seed_value:=int(prop.get("seed",0))
 if posmod(seed_value,4)!=0:return null
 if kind=="warehouse" and ratio>=1.1 and ratio<=1.65:return TOOLKIT_WAREHOUSE
 if kind=="tree" and ratio>=.8 and ratio<=1.3:return canopy_at(posmod(floori(float(seed_value)/4.0),TOOLKIT_TREES.size()))
 return null

## Existing trunks use a circular collider independent of canopy pixels.
## Leave assigned artwork, landmarks, shrubs and fitted solids untouched.
static func generated_canopy(prop: Dictionary) -> Texture2D:
 if prop.get("kind","")!="tree" or prop.get("asset_kind","tree")!="tree":return null
 if prop.has("asset_path") or prop.has("authoring_id") or prop.has("editor_source_id") or prop.has("poi") or prop.has("downtown_pilot_style"):return null
 if posmod(int(prop.get("seed",0)),4)!=1:return null
 if not Skyline.preview_enabled():return canopy_at(posmod(int(prop.get("seed",0)),TOOLKIT_TREES.size()))
 var replacement:=Skyline.drawable("laurel")
 if replacement!=null:return replacement
 return project_sprite("Map Building Assets/Nature/Breakwater/Bay Laurel.webp")

static func sprite_for_prop(prop: Dictionary) -> Texture2D:
 if prop.get("kind","")=="tree":
  var canopy:=generated_canopy(prop)
  if canopy!=null:return canopy
 var candidate:=toolkit_sprite(prop)
 if candidate!=null:return candidate
 return sprite(str(prop.get("asset_kind",prop.get("kind",""))),int(prop.get("seed",0)))

static func canopy_at(index: int) -> Texture2D:
 return preload("res://scripts/visual/skyline_assets.gd").canopy(index,TOOLKIT_TREES[index])
