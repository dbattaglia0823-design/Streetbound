extends RefCounted
## Production world selection is a checked-in, exportable manifest. User map
## drafts and temporary Test Drive archives never affect normal gameplay.
const MANIFEST="res://worlds/active-world.json"
const DEFAULT_ARCHIVE="res://worlds/published/world-8cc1cb9d88a1457b9b53.world.json"
const DEFAULT_SOURCE="res://worlds/published/source-8cc1cb9d88a1457b9b53.world.json"
const DEFAULT_DESCRIPTOR="res://worlds/testing-map.json"
const CATALOG="res://worlds/map-catalog.json"
const PUBLISHED_PREFIX="res://worlds/published/"

static func default_world() -> Dictionary:
	return {"format":"streetbound.active-world","version":1,"mode":"published",
		"id":"map-1795996713-455-1496614044.world.json","name":"Testing Map",
		"archive":DEFAULT_ARCHIVE,"source":DEFAULT_SOURCE,
		"source_sha256":"9b60e66041c3dc4f49258a564ae08a39ae66a89e89c2193b780060b5a01f98b8","published":true}

static func is_published_archive_path(path: String) -> bool:
	if not path.begins_with(PUBLISHED_PREFIX):return false
	var name: String=path.trim_prefix(PUBLISHED_PREFIX)
	if name.contains("/") or name.contains("\\") or not name.begins_with("world-") or \
			not name.ends_with(".world.json"):return false
	var digest: String=name.trim_prefix("world-").trim_suffix(".world.json")
	if digest.length()!=20:return false
	for digit in digest:
		if not "0123456789abcdef".contains(digit):return false
	return true

static func valid_manifest(value: Variant) -> Dictionary:
	if not value is Dictionary:return {}
	if value.get("format","")!="streetbound.active-world" or int(value.get("version",0))!=1:
		return {}
	if value.get("mode","")!="published":return {}
	var archive: String=str(value.get("archive",""))
	var source: String=str(value.get("source",""))
	if not is_published_archive_path(archive):return {}
	var digest: String=archive.get_file().trim_prefix("world-")
	var expected: String=PUBLISHED_PREFIX+"source-"+digest
	if source!=expected:return {}
	var identity: String=str(value.get("id",""))
	if not identity.ends_with(".world.json") or identity.get_file()!=identity or \
			identity.length()>100 or identity.is_empty():return {}
	if not FileAccess.file_exists(archive) or not FileAccess.file_exists(source):return {}
	# Immutable archive names bind the exact bytes. Reject altered packages
	# instead of letting a corrupted active pointer enter gameplay.
	if not FileAccess.get_sha256(archive).begins_with(digest.trim_suffix(".world.json")):return {}
	var expected_sha: String=str(value.get("source_sha256",""))
	if expected_sha.length()!=64 or FileAccess.get_sha256(source)!=expected_sha:return {}
	return {"format":"streetbound.active-world","version":1,"mode":"published",
		"id":identity,"name":str(value.get("name","Published Map")).left(60),
		"archive":archive,"source":source,"source_sha256":expected_sha,"published":true}

static func resolve_manifest(value: Variant) -> Dictionary:
	var valid:=valid_manifest(value)
	return default_world() if valid.is_empty() else valid

## The catalog is read-only. Selection is explicit in the editor; normal
## Play and multiplayer continue to read the active pointer.
static func catalog() -> Array[Dictionary]:
	var output: Array[Dictionary]=[]
	var parsed: Variant=JSON.parse_string(FileAccess.get_file_as_string(CATALOG))
	if not parsed is Dictionary or parsed.get("format")!="streetbound.map-catalog" or int(parsed.get("version",0))!=1:return output
	for path in parsed.get("maps",[]):
		if not path is String or not path.begins_with("res://worlds/") or path.trim_prefix("res://worlds/").contains("/") or not path.ends_with(".json"):continue
		var entry:=valid_manifest(JSON.parse_string(FileAccess.get_file_as_string(path)))
		if not entry.is_empty() and output.all(func(row: Dictionary)->bool:return row.id!=entry.id):
			output.append(entry)
	return output

static func current() -> Dictionary:
	if not FileAccess.file_exists(MANIFEST):return default_world()
	var parsed: Variant=JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
	return resolve_manifest(parsed)

## The complete compiled world archive, not its display name, is the lobby
## compatibility key. This works with both the bundled world and published
## Map Builder archives without requiring an always-on service.
static func network_identity() -> Dictionary:
	# Identity is a fail-closed lobby compatibility check. Even the default
	# fallback must still match the immutable archive and source checksums.
	var selected: Dictionary=valid_manifest(current())
	if selected.is_empty():return {}
	var archive: String = str(selected.get("archive", ""))
	if not FileAccess.file_exists(archive):
		return {}
	var digest: String = FileAccess.get_sha256(archive)
	if digest.length() != 64:
		return {}
	return {"id": str(selected.get("id", "")), "sha256": digest}

static func same_network_identity(a: Dictionary, b: Dictionary) -> bool:
	var id: String = str(a.get("id", ""))
	var sha: String = str(a.get("sha256", ""))
	return not id.is_empty() and sha.length() == 64 and id == str(b.get("id", "")) and sha == str(b.get("sha256", ""))
