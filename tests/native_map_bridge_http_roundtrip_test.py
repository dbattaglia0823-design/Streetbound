"""Drive the real Godot native HTTPRequest client against the existing
localhost transactional backend, using only disposable map files.
This tests the complete Apply path while the Godot scene tree is PAUSED.
"""
from __future__ import annotations
import hashlib
import importlib.util
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
import threading
from http.server import ThreadingHTTPServer

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
spec = importlib.util.spec_from_file_location(
    "streetbound_map_backend_http_roundtrip",
    ROOT / "tools" / "map_editor_server.py",
)
backend = importlib.util.module_from_spec(spec)
spec.loader.exec_module(backend)


def sha(path: pathlib.Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def run(godot_binary: str) -> None:
    from publication_fixture import seeded_project,selected,snapshot
    from unittest.mock import patch
    original_manifest,original_baked,original_source,_=selected(ROOT)
    original_hashes={p:sha(p) for p in [ROOT/"worlds/active-world.json",original_baked,original_source]}
    with tempfile.TemporaryDirectory(prefix="streetbound-native-http-") as temp:
        tmp=seeded_project(pathlib.Path(temp),art=True,current=True)
        manifest,baked,source,authored=selected(tmp)
        initial=snapshot(tmp)
        initial_sha=sha(baked)
        original_rebuild=backend.transactional_rebuild
        def traced_rebuild(doc,expected_sha):
            try:return original_rebuild(doc,expected_sha)
            except Exception as exc:
                print("NATIVE HTTP SERVER REBUILD:",repr(exc),flush=True);raise
        with patch.object(backend,"ROOT",tmp),patch.object(backend,"transactional_rebuild",traced_rebuild):
            server=ThreadingHTTPServer(("127.0.0.1",8765),backend.make_handler("test-token-local-http"))
            thread=threading.Thread(target=server.serve_forever,daemon=True);thread.start()
            try:
                cmd=[godot_binary,"--headless","--path",str(ROOT),"--fixed-fps","60","--script","res://tests/native_map_bridge_client_test.gd"]
                result=subprocess.run(cmd,cwd=ROOT,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,timeout=110,check=False)
                print(result.stdout)
                if result.returncode!=0 or "NATIVE BRIDGE HTTP ROUNDTRIP: PASS" not in result.stdout:
                    raise AssertionError("Real Godot paused native-to-Python map apply failed")
                if any(item in result.stdout for item in ("SCRIPT ERROR:","Parse Error:","FAIL ")):
                    raise AssertionError("Godot logged a map bridge error")
                new_manifest,new_baked,new_source,new_doc=selected(tmp)
                if new_manifest["id"]!=manifest["id"] or sha(new_baked)==initial_sha or new_doc==authored:
                    raise AssertionError("Native edit did not publish a new isolated revision of the same map")
                if not all((tmp/path).read_bytes()==data for path,data in initial.items() if path!="worlds/active-world.json"):
                    raise AssertionError("Previous immutable archive/source bytes changed")
                if any(sha(p)!=old for p,old in original_hashes.items()):
                    raise AssertionError("HTTP test modified an actual repository map")
                print("NATIVE MAP GODOT-TO-PYTHON APPLY: PASS")
            finally:
                server.shutdown();server.server_close();thread.join(timeout=6)


if __name__ == "__main__":
    if len(sys.argv)!=2:
        raise SystemExit("Usage: python tests/native_map_bridge_http_roundtrip_test.py <godot-bin>")
    run(sys.argv[1])
