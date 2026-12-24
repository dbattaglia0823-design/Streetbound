"""Unit tests for the local-only editor, path allowlist and safe rollback."""
import json
import sys
import tempfile
import threading
import unittest
from pathlib import Path
from unittest.mock import patch
from urllib.error import HTTPError
from urllib.parse import quote
from urllib.request import Request, urlopen

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"tools"))
import map_editor_server as server
from publication_fixture import seeded_project,selected,snapshot


class LocalMapEditorTests(unittest.TestCase):
    def test_only_named_project_assets_are_readable(self):
        manifest,archive,source,_=selected(server.ROOT)
        self.assertEqual(server.allowed_file("/worlds/active-world.json"),server.ROOT/"worlds/active-world.json")
        self.assertEqual(server.allowed_file("/"+manifest["archive"].removeprefix("res://")),archive)
        self.assertEqual(server.allowed_file("/"+manifest["source"].removeprefix("res://")),source)
        self.assertIsNone(server.allowed_file("/worlds/published/world-../secret.world.json"))
        self.assertIsNone(server.allowed_file("/../../.git/config"))
        self.assertIsNone(server.allowed_file("/game-assets/../../.git/config"))
        self.assertIsNone(server.allowed_file("/game-assets/Vehicles/../../.git/config"))
        self.assertIsNone(server.allowed_file("/game-assets/Vehicles/%2e%2e/%2e%2e/.git/config"))
        self.assertIsNone(server.allowed_file("/game-assets/Vehicles/car.png.import"))
        self.assertIsNone(server.allowed_file("/worlds/other-map.json"))
        self.assertIsNone(server.allowed_file("/tools/authored_map_import.py"))
        self.assertIsNotNone(server.allowed_file("/game-assets/scenery/morrow-atlas-v1.png"))

    def test_catalog_can_add_a_new_bundled_descriptor_without_exposing_other_files(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=seeded_project(Path(tmp).resolve())
            worlds=root/"worlds"
            listing=json.loads((worlds/"map-catalog.json").read_bytes())
            new=worlds/"future-map.json"
            new.write_bytes((worlds/"testing-map.json").read_bytes())
            hidden=worlds/"private-not-cataloged.json";hidden.write_text('{"private":true}')
            with patch.object(server,"ROOT",root):
                for route in listing["maps"]:
                    self.assertEqual(server.allowed_file("/"+route.removeprefix("res://")),root/route.removeprefix("res://"))
                self.assertIsNone(server.allowed_file("/worlds/future-map.json"))
                self.assertIsNone(server.allowed_file("/worlds/private-not-cataloged.json"))
                listing["maps"].append("res://worlds/future-map.json")
                (worlds/"map-catalog.json").write_text(json.dumps(listing))
                self.assertEqual(server.allowed_file("/worlds/future-map.json"),new)
                self.assertIsNone(server.allowed_file("/worlds/../private-not-cataloged.json"))
                self.assertIsNone(server.allowed_file("/worlds/private-not-cataloged.json"))
                listing["format"]="invalid"
                (worlds/"map-catalog.json").write_text(json.dumps(listing))
                self.assertIsNone(server.allowed_file("/worlds/future-map.json"))

    def test_post_requires_valid_same_origin_token(self):
        host=server.ThreadingHTTPServer(("127.0.0.1",0),server.make_handler("test-token"))
        thread=threading.Thread(target=host.serve_forever,daemon=True)
        thread.start()
        try:
            url=f"http://127.0.0.1:{host.server_port}"
            with urlopen(url+"/api/editor-status") as response:
                status=json.load(response);self.assertTrue(status["live"])
                manifest,archive,source,_=selected(server.ROOT)
                self.assertEqual(status["worldSha"],server.digest(archive))
                self.assertEqual(status["worldId"],manifest["id"])
                self.assertTrue(status["sourceExists"])
            with urlopen(url+"/api/active-source") as response:
                self.assertEqual(response.read(),source.read_bytes())
            with urlopen(url+"/api/project-assets") as response:
                assets=json.load(response)["assets"]
                self.assertTrue(assets)
                self.assertEqual(len({a['id'] for a in assets}),len(assets))
                self.assertTrue(all(a['path'].startswith(('Buildings/', 'Map Building Assets/', 'Vehicles/')) for a in assets))
                vehicles=[a for a in assets if a['path'].startswith('Vehicles/')]
                self.assertTrue(vehicles, 'Decorative vehicle catalog must not be empty')
                self.assertTrue(all(a['type']=='decorative_vehicle' and a['collision']=='solid' for a in vehicles))
                self.assertTrue({'Player vehicles','Police vehicles','Traffic vehicles'} <= {a['category'] for a in vehicles})
                for category in ('Player vehicles','Police vehicles','Traffic vehicles'):
                    sample=next(a for a in vehicles if a['category']==category)
                    with urlopen(url+'/game-assets/'+quote(sample['path'])) as art:
                        self.assertEqual(art.status,200)
                        self.assertTrue(art.read(16))
                self.assertFalse(any(a['path'].endswith('.import') for a in assets))
            # A page at another origin must not initiate a local file write,
            # even if it somehow supplies the private session token.
            bad=Request(url+"/api/apply-published",data=b'{}',method="POST",
                        headers={"Origin":"https://untrusted.example",
                                 "Host":f"127.0.0.1:{host.server_port}",
                                 "Content-Type":"application/json",
                                 "X-Streetbound-Editor-Token":"test-token"})
            with self.assertRaises(HTTPError) as observed:
                urlopen(bad)
            self.assertEqual(observed.exception.code,403)
        finally:
            host.shutdown()
            host.server_close()
            thread.join(timeout=3)

    def test_rebuild_failure_preserves_source_archive_and_pointer(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=seeded_project(Path(tmp),art=True)
            _,archive,_,doc=selected(root);original=snapshot(root)
            doc["roads"]=[]
            with patch.object(server,"ROOT",root):
                with self.assertRaisesRegex(ValueError,"drivable road"):
                    server.transactional_rebuild(doc,server.digest(archive))
            self.assertEqual(snapshot(root),original)

    def test_identical_explicit_save_skips_full_rebuild(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=seeded_project(Path(tmp))
            _,archive,source,doc=selected(root);original=snapshot(root)
            old_mtimes=[p.stat().st_mtime_ns for p in [archive,source,root/"worlds/active-world.json"]]
            with patch.object(server,"ROOT",root),patch.object(server,"prepare") as prepare:
                result=server.transactional_rebuild(doc,server.digest(archive))
            self.assertTrue(result["ok"]);self.assertTrue(result["unchanged"])
            self.assertEqual(snapshot(root),original)
            self.assertEqual([p.stat().st_mtime_ns for p in [archive,source,root/"worlds/active-world.json"]],old_mtimes)
            prepare.assert_not_called()

    def test_stale_revision_is_rejected_before_write(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=seeded_project(Path(tmp))
            _,_,_,doc=selected(root);original=snapshot(root)
            with patch.object(server,"ROOT",root),patch.object(server,"prepare") as prepare:
                with self.assertRaisesRegex(ValueError,"changed since import"):
                    server.transactional_rebuild(doc,"f"*64)
                prepare.assert_not_called()
            self.assertEqual(snapshot(root),original)


if __name__=="__main__":
    unittest.main()
