extends SceneTree
## Run only with generated project-local cache prepared by tools/prepare_scenery.
const Art=preload("res://scripts/world/coast_art.gd")
var failures:=0
func check(label:String,result:bool)->void:
	print("PASS " if result else "FAIL ",label)
	if not result:failures+=1
func _initialize()->void:
	Art.vehicle_metadata("")
	var keys:Array=Art._vehicle_metadata.keys()
	keys.sort()
	var key:String=""
	for candidate:String in keys:
		if candidate.begins_with("Vehicles/") and not Art.prepared_path(candidate,"res://assets/"+candidate).is_empty():
			key=candidate
			break
	check("verified prepared source available",not key.is_empty())
	if key.is_empty():quit(1);return
	var source:="res://assets/"+key
	var artifact:=Art.prepared_path(key,source)
	var preview:=Art.prepared_path(key,source,true)
	var row:Dictionary=Art._manifest[key]
	var saved:Dictionary=row.duplicate(true)
	check("both exact derivatives verified",not artifact.is_empty() and not preview.is_empty())
	check("source identity stored as content hash",Art.prepared_source_identity(source)==row.source_identity and str(row.source_identity).length()==64)
	var detached:=Art.prepared_world_identities({"props":[{"asset_path":key},{"asset_path":key},{"asset_path":"Vehicles/../outside.png"}]})
	check("data-only title worker deduplicates and validates selected map assets",detached.size()==1 and detached.get(source,{}).get("identity")==row.source_identity)
	var mock_memo:Dictionary=detached[source].duplicate(true)
	mock_memo.stamps[source]=[0,0]
	check("changed file metadata invalidates detached worker result",not Art._source_memo_current(mock_memo))
	var orig:=ResourceLoader.load(source,"Texture2D",ResourceLoader.CACHE_MODE_IGNORE) as Texture2D
	var expected:=Art._vehicle_image(key,orig,512)
	var expected_preview:=Art._vehicle_image(key,orig,128)
	var warm:=Art.project_sprite(key)
	var warm_preview:=Art.vehicle_thumbnail(key)
	check("exact gameplay pixels",warm.get_image().get_data()==expected.get_image().get_data())
	check("exact thumbnail pixels",warm_preview.get_image().get_data()==expected_preview.get_image().get_data())
	check("memory cache reuses exact textures",Art.project_sprite(key)==warm and Art.vehicle_thumbnail(key)==warm_preview)
	Art._resolved.clear()
	row.recipe="stale-recipe"
	check("recipe invalidation",Art.prepared_path(key,source).is_empty())
	row.clear();row.merge(saved,true)
	Art._resolved.clear()
	row.source_identity="changed"
	check("content identity invalidation",Art.prepared_path(key,source).is_empty())
	row.clear();row.merge(saved,true)
	Art._resolved.clear()
	row.sha256="0".repeat(64)
	check("bad artifact checksum rejects cache before resource load",Art.prepared_path(key,source).is_empty())
	Art.project_textures.clear()
	var fallback:=Art.project_sprite(key)
	check("invalid artifact falls back to original pixels",fallback.get_image().get_data()==expected.get_image().get_data())
	row.clear();row.merge(saved,true)
	Art._resolved.clear()
	row.preview_size=[129,1]
	check("oversized derivative metadata rejected",Art.prepared_path(key,source,true).is_empty())
	row.clear();row.merge(saved,true)
	Art._resolved.clear()
	check("valid cache restored",not Art.prepared_path(key,source).is_empty())
	check("bounded all generated assets",Art._manifest.size()<=Art.PREPARED_MAX_ENTRIES and FileAccess.get_sha256(artifact)==row.sha256)
	print("PREPARED SCENERY INTEGRITY: ","PASS" if failures==0 else "FAIL")
	quit(0 if failures==0 else 1)
