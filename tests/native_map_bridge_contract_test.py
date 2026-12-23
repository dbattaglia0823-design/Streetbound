"""Exercise the EXACT localhost authorization, revision and rollback path used
by the native Godot editor, without touching the repository's actual world.
"""
from __future__ import annotations
import hashlib
import http.client
import importlib.util
import json
import pathlib
import sys
import tempfile
import threading
from http.server import ThreadingHTTPServer

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
spec = importlib.util.spec_from_file_location(
    "streetbound_local_map_backend", ROOT / "tools" / "map_editor_server.py"
)
server_module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(server_module)


def sha(path: pathlib.Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def assert_check(label: str, condition: bool) -> None:
    if not condition:
        raise AssertionError(label)
    print("PASS", label)


def send(port: int, method: str, path: str, body=None, token="test-token-local",
         origin=True, secret=True):
    conn = http.client.HTTPConnection("127.0.0.1", port, timeout=15)
    encoded = json.dumps(body).encode("utf-8") if body is not None else None
    headers = {"Content-Type": "application/json"}
    if origin:
        headers["Origin"] = f"http://127.0.0.1:{port}"
    if secret:
        headers["X-Streetbound-Editor-Token"] = token
    conn.request(method, path, body=encoded, headers=headers)
    response = conn.getresponse()
    result = (response.status, json.loads(response.read().decode()))
    conn.close()
    return result


def main():
    from publication_fixture import seeded_project,selected,snapshot
    from unittest.mock import patch
    with tempfile.TemporaryDirectory() as tmp:
        directory=seeded_project(pathlib.Path(tmp),art=True)
        manifest,game,source,authored=selected(directory)
        initial=snapshot(directory)
        with patch.object(server_module,"ROOT",directory):
            host=ThreadingHTTPServer(("127.0.0.1",0),server_module.make_handler("test-token-local"))
            thread=threading.Thread(target=host.serve_forever,daemon=True);thread.start();port=host.server_port
            try:
                code,status=send(port,"GET","/api/editor-status")
                assert_check("local_backend_exposes_loaded_map_sha",code==200 and status["live"] and status["worldSha"]==sha(game) and status["sourceExists"] and status["worldId"]==manifest["id"])
                code,value=send(port,"GET","/api/active-source")
                assert_check("native_source_reads_exact_published_source",code==200 and value==authored)
                payload={"worldSha":sha(game),"world":authored}
                code,_=send(port,"POST","/api/apply-published",{},origin=False)
                assert_check("reject_post_without_same_origin",code==403)
                code,_=send(port,"POST","/api/apply-published",{},secret=False)
                assert_check("reject_post_without_private_session_token",code==403)
                code,_=send(port,"POST","/api/apply-morrow",{})
                assert_check("retired_mutation_route_removed",code==404)
                code,response=send(port,"POST","/api/apply-published",{"worldSha":"a"*64,"world":authored})
                assert_check("reject_stale_baked_revision",code==409 and "changed" in response["error"])
                assert_check("unauthorized_and_stale_requests_modify_nothing",snapshot(directory)==initial)
                code,response=send(port,"POST","/api/apply-published",payload)
                assert_check("identical_explicit_save_no_op",code==200 and response["unchanged"] and snapshot(directory)==initial)
                changed=json.loads(json.dumps(authored));changed["roads"]=[]
                code,response=send(port,"POST","/api/apply-published",{"worldSha":sha(game),"world":changed})
                assert_check("invalid_compiler_input_returns_conflict",code==409)
                assert_check("failed_rebuild_preserves_exact_source_archive_and_pointer",snapshot(directory)==initial)
                changed=json.loads(json.dumps(authored));changed["roads"][0]["width"]+=.25
                old_sha=sha(game)
                code,response=send(port,"POST","/api/apply-published",{"worldSha":old_sha,"world":changed})
                selected_manifest,new_game,new_source,new_doc=selected(directory)
                assert_check("authenticated_native_apply_rebuilds_playable_world",code==200 and response["ok"] and response["worldSha"]==sha(new_game) and response["worldSha"]!=old_sha)
                assert_check("successful_apply_persists_new_source_and_same_identity",new_doc==changed and selected_manifest["id"]==manifest["id"] and new_source!=source and new_game!=game)
                assert_check("previous_immutable_package_bytes_preserved",all((directory/path).read_bytes()==data for path,data in initial.items() if path!="worlds/active-world.json"))
                code,response=send(port,"POST","/api/apply-published",{"worldSha":old_sha,"world":changed})
                assert_check("second_apply_with_old_revision_is_blocked",code==409 and "changed" in response["error"])
                code,response=send(port,"POST","/api/apply-published",{"worldSha":sha(new_game),"world":changed})
                assert_check("second_apply_with_current_revision_noop",code==200 and response["unchanged"])
            finally:
                host.shutdown();host.server_close();thread.join(timeout=4)
    print("NATIVE MAP BACKEND CONTRACT: PASS")
if __name__=="__main__":main()
