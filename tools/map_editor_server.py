"""Local-only Streetbound Map Builder with transactional live world rebaking.

No third-party dependencies. Starts from map-editor/Start Map Editor.cmd.
The browser cannot write Godot project files on its own; this server exposes
only validated immutable publication transactions and read-only game art.
"""
from __future__ import annotations

import hashlib
import json
import mimetypes
import os
import re
from pathlib import Path
import secrets
import sys
import tempfile
import threading
import time
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import unquote, urlsplit
from project_asset_catalog import catalog, building_file
from publish_custom_world import active_manifest, prepare, publish_prepared

ROOT = Path(__file__).resolve().parents[1]
EDITOR = ROOT / "map-editor"
MANIFEST = ROOT / "worlds" / "active-world.json"
MAX_EDIT_SIZE = 8_000_000
# Leave margin before the native client's five-minute watchdog. A slow
# compilation may complete its scratch work, but must not change PLAY late.
MAX_REBUILD_SECONDS = 270
TOKEN = secrets.token_urlsafe(32)
REBUILD_LOCK = threading.Lock()


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest() if path.exists() else ""


def allowed_file(route: str) -> Path | None:
    """Expose no source scripts outside map-editor, no arbitrary project files."""
    path = unquote(urlsplit(route).path)
    if path in {"/", "/index.html"}:
        return EDITOR / "index.html"
    # Bundled maps are an explicit catalog, not a hard-coded two-map list.
    # A descriptor must be a simple filename under worlds/ AND be named by
    # the checked-in read-only catalog; never expose arbitrary project JSON.
    if path in {"/worlds/active-world.json","/worlds/map-catalog.json"}:
        target=(ROOT/path.lstrip("/")).resolve()
        return target if target.is_relative_to(ROOT/"worlds") and target.is_file() else None
    if re.fullmatch(r"/worlds/[A-Za-z0-9_-]+\.json",path):
        try:
            listing=json.loads((ROOT/"worlds/map-catalog.json").read_bytes())
            if (not isinstance(listing,dict) or listing.get("format")!="streetbound.map-catalog"
                or listing.get("version")!=1 or not isinstance(listing.get("maps"),list)
                or "res:/"+path not in listing["maps"]):
                return None
        except (OSError,ValueError):
            return None
        target=(ROOT/path.lstrip("/")).resolve()
        return target if target.is_relative_to(ROOT/"worlds") and target.is_file() else None
    if re.fullmatch(r"/worlds/published/(?:world|source)-[0-9a-f]{20}\.world\.json",path):
        target=(ROOT/path.lstrip("/")).resolve()
        return target if target.is_relative_to(ROOT/"worlds"/"published") and target.is_file() else None
    if path.startswith("/game-assets/"):
        relative = path[len("/game-assets/"):]
        target = (ROOT / "assets" / relative).resolve()
        parent = (ROOT / "assets").resolve()
        if target.is_relative_to(parent) and target.suffix.lower() in {".png", ".webp", ".svg"}:
            if target.is_file():
                return target
            if relative.startswith(("Buildings/", "Map Building Assets/", "Vehicles/")):
                try:
                    return building_file(relative, ROOT)
                except (ValueError, OSError):
                    return None
        return None
    target = (EDITOR / path.lstrip("/")).resolve()
    if target.is_relative_to(EDITOR.resolve()) and target.is_file():
        return target
    return None


def transactional_rebuild(doc: object, expected_sha: str) -> dict:
    """Compile an authored revision, preserve history, change pointer last."""
    deadline = time.monotonic() + MAX_REBUILD_SECONDS
    if not isinstance(doc,dict) or doc.get("format")!="gdt.racing-world" or doc.get("version")!=2 or doc.get("customMap") is not True:
        raise ValueError("Missing or unsupported authored map document.")
    manifest,archive_path,source_path=active_manifest(ROOT)
    if digest(archive_path)!=expected_sha:
        raise ValueError("The playable world changed since import. Reload it before applying.")
    original=json.loads(source_path.read_bytes())
    if original==doc:
        return {"ok":True,"unchanged":True,"worldSha":expected_sha,"stats":{},"message":"No map changes; playable world is already saved."}
    # Identity is the exact active source filename, not an editable display
    # name. Authoring can expand the map; shared compiler enforces bounds.
    encoded=(json.dumps(doc,ensure_ascii=False,indent=2,allow_nan=False)+"\n").encode("utf-8")
    if len(encoded)>MAX_EDIT_SIZE:raise ValueError("Authoring document exceeds 8 MB.")
    with tempfile.TemporaryDirectory(prefix="streetbound-live-map-") as scratch:
        source=Path(scratch)/manifest["id"]
        source.write_bytes(encoded)
        prepared=prepare(source,ROOT)
        result=publish_prepared(prepared,ROOT,ROOT/".runtime"/"map-publish-backups",expected_sha=expected_sha,deadline=deadline)
    baked=prepared["archive"]
    warnings=baked.get("editor_warnings",[])
    return {"ok":True,"worldSha":digest(ROOT/result["archive"].removeprefix("res://")),
            "stats":baked.get("stats",{}),"warnings":warnings,
            "message":"Playable map rebuilt. "+(f"{len(warnings)} placement/network warning(s): "+"; ".join(warnings[:3]) if warnings else "Reload the world to drive it.")}


def make_handler(token: str = TOKEN):
    class Handler(BaseHTTPRequestHandler):
        server_version = "StreetboundMapBuilder/1.0"

        def _send(self, code: int, payload: bytes, mime: str = "application/json; charset=utf-8"):
            self.send_response(code)
            self.send_header("Content-Type", mime)
            self.send_header("Content-Length", str(len(payload)))
            self.send_header("Cache-Control", "no-store")
            self.send_header("X-Content-Type-Options", "nosniff")
            self.send_header("X-Frame-Options", "DENY")
            self.end_headers()
            try:
                self.wfile.write(payload)
            except (ConnectionAbortedError, BrokenPipeError):
                pass

        def _json(self, code: int, body: dict):
            self._send(code, json.dumps(body).encode("utf-8"))

        def _origin_ok(self) -> bool:
            host = self.headers.get("Host", "")
            origin = self.headers.get("Origin", "")
            return (host in {f"127.0.0.1:{self.server.server_port}",
                             f"localhost:{self.server.server_port}"}
                    and origin in {f"http://127.0.0.1:{self.server.server_port}",
                                   f"http://localhost:{self.server.server_port}"})

        def do_GET(self):
            route = urlsplit(self.path).path
            if route == "/api/project-assets":
                return self._json(200, {"assets":catalog(ROOT)})
            if route in {"/api/editor-status","/api/active-source"}:
                try:
                    active,archive,source=active_manifest(ROOT)
                except (OSError,ValueError,TypeError) as exc:
                    return self._json(409,{"error":str(exc)})
                if route=="/api/active-source":return self._send(200,source.read_bytes())
                return self._json(200,{"live":True,"token":token,"worldSha":digest(archive),
                                       "sourceExists":True,"source":active["source"],"worldId":active["id"],
                                       "projectRoot":str(ROOT.resolve()),
                                       "projectLaunchRoot":str(Path(__file__).absolute().parents[1])})
            target = allowed_file(route)
            if target is None or not target.exists():
                return self._json(404, {"error": "Not found"})
            size = target.stat().st_size
            mime = mimetypes.guess_type(target.name)[0] or "application/octet-stream"
            self.send_response(200)
            self.send_header("Content-Type", mime)
            self.send_header("Content-Length", str(size))
            self.send_header("Cache-Control", "no-store")
            self.send_header("X-Content-Type-Options", "nosniff")
            self.end_headers()
            try:
                with target.open("rb") as stream:
                    while chunk := stream.read(256 * 1024):
                        self.wfile.write(chunk)
            except (BrokenPipeError, ConnectionResetError):
                pass

        def do_POST(self):
            if urlsplit(self.path).path != "/api/apply-published":
                return self._json(404, {"error": "Unknown operation"})
            if (not self._origin_ok() or self.headers.get("X-Streetbound-Editor-Token") != token
                    or self.headers.get("Content-Type", "").split(";")[0].strip() != "application/json"):
                return self._json(403, {"error": "This local project operation is not authorized."})
            try:
                size = int(self.headers.get("Content-Length", "0"))
                if not 0 < size <= MAX_EDIT_SIZE + 2048:
                    return self._json(413, {"error": "Invalid edit payload size."})
                payload = json.loads(self.rfile.read(size))
                if not isinstance(payload,dict):raise ValueError("Invalid edit payload.")
                expected = payload.get("worldSha")
                if not isinstance(expected, str) or len(expected) != 64:
                    raise ValueError("Missing loaded-map revision. Reload the active map.")
                if not REBUILD_LOCK.acquire(blocking=False):
                    return self._json(409, {"error": "A world rebuild is already running."})
                try:
                    result = transactional_rebuild(payload.get("world"), expected)
                finally:
                    REBUILD_LOCK.release()
                return self._json(200, result)
            except (ValueError, TypeError, json.JSONDecodeError) as exc:
                return self._json(409, {"error": str(exc)})
            except Exception as exc:
                self.log_error("Rebuild failed: %s", exc)
                return self._json(500, {"error": "Could not apply edits; existing game map restored."})

    return Handler


def main(argv=None):
    import argparse
    args = argparse.ArgumentParser(description="Streetbound local Map Builder")
    args.add_argument("--port", type=int, default=8765)
    args.add_argument("--no-browser", action="store_true")
    opts = args.parse_args(argv)
    server = ThreadingHTTPServer(("127.0.0.1", opts.port), make_handler())
    url = f"http://127.0.0.1:{opts.port}/"
    print(f"Streetbound Map Builder with direct game-map editing: {url}", flush=True)
    print("Only accessible on this computer. Press Ctrl+C to stop.", flush=True)
    if not opts.no_browser:
        threading.Timer(0.35, lambda: webbrowser.open(url)).start()
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
