"""Publish a saved custom Streetbound map as a production game world.

The compiler is the same one used for full-game Test Drive. Output archives
are immutable/content-addressed; the active-world pointer is replaced LAST.
No operation modifies an existing immutable publication or the player's save. Old archives remain
available for rollback. All referenced project artwork must already exist
in the game repository so it can be included in the exported build.

Usage:
  python tools/publish_custom_world.py --project . --source /path/to/map.world.json --backup-dir /path/to/backups
  python tools/publish_custom_world.py --project . --restore --backup-dir /path/to/backups
"""
import argparse
from contextlib import contextmanager
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import sys
import tempfile
import time

from build_custom_test_world import make_archive
from world_release_audit import dependencies as dependency_manifest, structural_audit, MAX_ARCHIVE

MANIFEST = "worlds/active-world.json"
OUTPUT_DIR = "worlds/published"
DEFAULT = {'archive': 'res://worlds/published/world-8cc1cb9d88a1457b9b53.world.json', 'format': 'streetbound.active-world', 'id': 'map-1795996713-455-1496614044.world.json', 'mode': 'published', 'name': 'Testing Map', 'source': 'res://worlds/published/source-8cc1cb9d88a1457b9b53.world.json', 'source_sha256': '9b60e66041c3dc4f49258a564ae08a39ae66a89e89c2193b780060b5a01f98b8', 'version': 1}
CATALOG = "worlds/map-catalog.json"
MAX_SOURCE_BYTES = 8_000_000


def _json_bytes(data):
    return (json.dumps(data, ensure_ascii=False, allow_nan=False,
                       separators=(",", ":"), sort_keys=True) + "\n").encode("utf-8")


def _read_source(path):
    if not path.is_file() or path.stat().st_size > MAX_SOURCE_BYTES:
        raise ValueError("Saved custom map is missing or larger than 8 MB")
    raw = path.read_bytes()
    doc = json.loads(raw.decode("utf-8"))
    if not isinstance(doc, dict) or doc.get("customMap") is not True:
        raise ValueError("The selected map is not an authored custom map")
    if len(path.name)>100 or not re.fullmatch(r"[A-Za-z0-9_.-]{1,100}\.world\.json", path.name):
        raise ValueError("Custom map filename is not safe for publishing")
    return doc, raw


def _production_checks(doc, archive, root):
    """Validate required map structure and artwork, not spawn placement."""
    if not archive.get("roads") or not archive.get("segments"):
        raise ValueError("Add a drivable road before publishing a game world")
    spawn_markers = [m for m in doc.get("markers", []) if m.get("type") == "player_spawn"]
    if len(spawn_markers) != 1:
        raise ValueError("Place exactly one Player Spawn marker before publishing")
    # Spawn placement is author-controlled, including off-road and scenery.
    # Preserve exact coordinates; do not snap or reject based on clearance.
    # The production game does not import files from user:// at runtime.
    # The authoring converter validates asset categories/regions; verify the
    # resulting on-disk art dependencies, and preserve the source snapshot.
    dependencies = set()
    for prop in archive["props"]:
        for resource in (prop.get("asset_path"), prop.get("facade_path")):
            if not resource:
                continue
            if not isinstance(resource, str) or resource.startswith("/") or "\\" in resource:
                raise ValueError("Invalid project artwork resource")
            name = resource.removeprefix("res://assets/")
            candidate = (root/"assets"/name).resolve()
            if not candidate.is_relative_to((root/"assets").resolve()) or not candidate.is_file():
                raise ValueError("Missing map artwork in game assets: " + resource)
            dependencies.add("res://assets/"+name)
    validated_manifest(DEFAULT,root)
    return sorted(dependencies)


def _atomic_write(target, data):
    target.parent.mkdir(parents=True, exist_ok=True)
    handle, temporary = tempfile.mkstemp(prefix="."+target.name+".",suffix=".tmp",dir=target.parent)
    try:
        with os.fdopen(handle,"wb") as stream:
            stream.write(data)
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temporary,target)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


def validated_manifest(value, root):
    """Check immutable descriptor identity, contained paths and exact hashes."""
    root=Path(root).resolve()
    if not isinstance(value,dict) or value.get("format")!="streetbound.active-world" or value.get("version")!=1 or value.get("mode")!="published":
        raise ValueError("Invalid published map descriptor")
    identity=value.get("id")
    if not isinstance(identity,str) or len(identity)>100 or not re.fullmatch(r"[A-Za-z0-9_.-]+\.world\.json",identity):
        raise ValueError("Invalid published map identity")
    archive=value.get("archive","")
    match=re.fullmatch(r"res://worlds/published/world-([0-9a-f]{20})\.world\.json",archive) if isinstance(archive,str) else None
    if not match:raise ValueError("Unrecognized published archive")
    source="res://worlds/published/source-"+match.group(1)+".world.json"
    if value.get("source")!=source:raise ValueError("Published source path mismatch")
    paths=[]
    for resource,cap in ((archive,MAX_ARCHIVE),(source,MAX_SOURCE_BYTES)):
        target=(root/resource.removeprefix("res://")).resolve()
        if not target.is_relative_to(root/"worlds"/"published") or not target.is_file() or target.stat().st_size>cap:
            raise ValueError("Missing or invalid immutable publication")
        paths.append(target)
    archive_raw,source_raw=(path.read_bytes() for path in paths)
    if not hashlib.sha256(archive_raw).hexdigest().startswith(match.group(1)) or hashlib.sha256(source_raw).hexdigest()!=value.get("source_sha256"):
        raise ValueError("Published package checksum mismatch")
    return value,paths[0],paths[1]


def catalog(root):
    root=Path(root).resolve()
    data=json.loads((root/CATALOG).read_bytes())
    if data.get("format")!="streetbound.map-catalog" or data.get("version")!=1:
        raise ValueError("Invalid map catalog")
    result={}
    for entry in data.get("maps",[]):
        if not isinstance(entry,str) or not re.fullmatch(r"res://worlds/[A-Za-z0-9_-]+\.json",entry):raise ValueError("Invalid map catalog path")
        path=(root/entry.removeprefix("res://")).resolve()
        if not path.is_relative_to(root/"worlds"):raise ValueError("Invalid map catalog location")
        manifest,_,_=validated_manifest(json.loads(path.read_bytes()),root)
        if manifest["id"] in result:raise ValueError("Duplicate map identity")
        result[manifest["id"]]=manifest
    return result


def active_manifest(root):
    root=Path(root).resolve()
    file=root/MANIFEST
    if not file.is_file():raise ValueError("Active map pointer is missing")
    return validated_manifest(json.loads(file.read_bytes()),root)


def _backup_manifest(root, backup_dir):
    path = root/MANIFEST
    prior = path.read_bytes() if path.is_file() else _json_bytes(DEFAULT)
    if backup_dir is None:
        raise ValueError("Provide a backup directory before changing the game world")
    backup_dir = Path(backup_dir)
    backup_dir.mkdir(parents=True,exist_ok=True)
    nonce = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
    backup = backup_dir / ("active-world-"+nonce+".json")
    _atomic_write(backup,prior)
    return backup


@contextmanager
def _publication_lock(root):
    """OS-managed pointer lock shared by native CLI, browser and rollback."""
    directory=root/".runtime"
    directory.mkdir(parents=True,exist_ok=True)
    with (directory/"publication.lock").open("a+b") as lock:
        if lock.tell()==0:
            lock.write(b"\0");lock.flush()
        lock.seek(0)
        try:
            if os.name=="nt":
                import msvcrt
                msvcrt.locking(lock.fileno(),msvcrt.LK_NBLCK,1)
            else:
                import fcntl
                fcntl.flock(lock.fileno(),fcntl.LOCK_EX|fcntl.LOCK_NB)
        except OSError as error:
            raise ValueError("Another map publication is changing PLAY; retry after it finishes") from error
        try:yield
        finally:
            lock.seek(0)
            if os.name=="nt":msvcrt.locking(lock.fileno(),msvcrt.LK_UNLCK,1)
            else:fcntl.flock(lock.fileno(),fcntl.LOCK_UN)


def _check_expected(root, expected_sha):
    if expected_sha is not None:
        _,current,_=active_manifest(root)
        if hashlib.sha256(current.read_bytes()).hexdigest()!=expected_sha:
            raise ValueError("The active map changed during compilation; reload before saving")


def _require_publish_time(deadline):
    if deadline is not None and time.monotonic() >= deadline:
        raise ValueError("Map rebuild exceeded its publication deadline; PLAY selection was not changed")


def _activate(root, manifest, backup_dir, expected_sha=None, deadline=None):
    current=root/MANIFEST
    with _publication_lock(root):
        _check_expected(root,expected_sha)
        _require_publish_time(deadline)
        backup=_backup_manifest(root,backup_dir)
        _require_publish_time(deadline)
        try:
            _atomic_write(current,_json_bytes(manifest))
        except BaseException:
            _atomic_write(current,backup.read_bytes())
            raise
    return backup


def prepare(source, root):
    """Compile the exact saved source without activating or writing any files."""
    source = Path(source).resolve()
    root = Path(root).resolve()
    doc, raw = _read_source(source)
    # Stable event progress IDs depend on the original source filename.
    doc["_source_filename"] = source.name
    compiled = make_archive(doc)
    _production_checks(doc,compiled,root)
    dependencies = dependency_manifest(compiled,root)
    audit = structural_audit(compiled)
    if audit["error_count"]:
        raise ValueError("Release structural audit failed: "+"; ".join(audit["errors"][:5]))
    compiled["editor_custom_world"] = True
    compiled["editor_custom_test_drive"] = False
    compiled["editor_published_world"] = True
    compiled["editor_source_sha256"] = hashlib.sha256(raw).hexdigest()
    compiled["editor_required_assets"] = ["res://"+row["path"] for row in dependencies]
    compiled["editor_asset_manifest"] = dependencies
    binary = _json_bytes(compiled)
    if len(binary)>MAX_ARCHIVE:
        raise ValueError("Compiled world exceeds 128 MB release budget")
    # The package ID includes compiler output, not only source text: an
    # upgraded baker may produce different junctions from the same map.
    digest = hashlib.sha256(binary).hexdigest()[:20]
    filename = "world-"+digest+".world.json"
    source_name = "source-"+digest+".world.json"
    archive_rel = OUTPUT_DIR+"/"+filename
    source_rel = OUTPUT_DIR+"/"+source_name
    # Check the exact bytes being packaged, not just the Python object.
    if json.loads(binary.decode("utf-8"))["editor_races"] != compiled["editor_races"]:
        raise ValueError("Packaged event list did not survive JSON serialization")
    active = dict(DEFAULT,mode="published",id=source.name,
                  name=str(doc.get("name",source.stem))[:60],
                  archive="res://"+archive_rel,
                  source="res://"+source_rel,
                  source_sha256=compiled["editor_source_sha256"])
    return {"doc":doc,"raw":raw,"archive":compiled,"binary":binary,"manifest":active,
            "dependencies":dependencies,"audit":audit,"archive_rel":archive_rel,"source_rel":source_rel}


def publish(source, root, backup_dir):
    root=Path(root).resolve()
    return publish_prepared(prepare(source,root),root,backup_dir)


def publish_prepared(prepared, root, backup_dir, expected_sha=None, deadline=None):
    root=Path(root).resolve()
    raw=prepared["raw"]
    binary=prepared["binary"]
    compiled=prepared["archive"]
    active=prepared["manifest"]
    dependencies=prepared["dependencies"]
    archive_rel=prepared["archive_rel"]
    source_rel=prepared["source_rel"]
    archive_path = root/archive_rel
    source_path = root/source_rel
    _check_expected(root,expected_sha)
    _require_publish_time(deadline)
    # Historical packages are immutable. Never overwrite a different map's
    # world data, and never change the active pointer before both are safe.
    for path, payload in ((archive_path,binary),(source_path,raw)):
        if path.exists() and path.read_bytes()!=payload:
            raise ValueError("Existing immutable world package has conflicting bytes: "+path.name)
        if not path.exists():
            _atomic_write(path,payload)
    previous = _activate(root,active,backup_dir,expected_sha=expected_sha,deadline=deadline)
    return {
        "result":"published","name":active["name"],"world_id":active["id"],
        "archive":active["archive"],"source":active["source"],
        "roads":len(compiled["roads"]),"junctions":len(compiled["junctions"]),
        "races":len(compiled["editor_races"]),"markers":len(compiled["editor_game_markers"]),
        "dealerships":len(compiled["editor_dealerships"]),
        "assets":len(dependencies),"backup":str(previous),
    }


def activate_catalog(root, backup_dir, identity):
    root=Path(root).resolve()
    manifest=catalog(root).get(identity)
    if manifest is None:raise ValueError("Unknown catalog map")
    _,archive,_=validated_manifest(manifest,root)
    data=json.loads(archive.read_bytes())
    if (data.get("format")!="streetbound.streamed-world" or data.get("version")!=1 or
            not data.get("editor_published_world") or data.get("editor_world_id")!=manifest["id"] or
            data.get("editor_source_sha256")!=manifest["source_sha256"]):
        raise ValueError("Catalog archive identity or production marker is invalid")
    audit=structural_audit(data)
    if audit["error_count"]:raise ValueError("Catalog archive failed structural validation")
    dependencies=dependency_manifest(data,root)
    if "editor_asset_manifest" in data and dependencies!=data["editor_asset_manifest"]:
        raise ValueError("Catalog map artwork has changed")
    previous=_activate(root,manifest,backup_dir)
    return {"result":"activated","name":manifest["name"],"world_id":identity,"backup":str(previous)}


def restore(root, backup_dir):
    # Exact bundled Testing Map, not a rebake. Preserve all edited packages.
    return dict(activate_catalog(root,backup_dir,DEFAULT["id"]),result="restored")


def main():
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--project",required=True)
    cli.add_argument("--source")
    cli.add_argument("--backup-dir",required=True)
    cli.add_argument("--restore",action="store_true")
    cli.add_argument("--select",help="Activate an immutable catalog map by source identity")
    args=cli.parse_args()
    try:
        if sum(bool(value) for value in (args.restore,args.select,args.source))!=1:
            raise ValueError("Choose exactly one saved source, catalog map or restore")
        if args.restore:
            result=restore(args.project,args.backup_dir)
        elif args.select:
            result=activate_catalog(args.project,args.backup_dir,args.select)
        else:
            if not args.source:raise ValueError("Select a saved custom map to publish")
            result=publish(args.source,args.project,args.backup_dir)
        print(json.dumps(result,sort_keys=True))
    except (OSError,ValueError,KeyError,TypeError,IndexError,UnicodeError) as error:
        print("WORLD PUBLISH FAILED: "+str(error),file=sys.stderr)
        sys.exit(1)


if __name__=="__main__":
    main()
