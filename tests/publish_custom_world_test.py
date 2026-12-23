"""Production map promotion: real archive, manifest switch, assets and rollback."""
import json
from pathlib import Path
import sys
import tempfile
import unittest

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from publish_custom_world import publish, restore, DEFAULT, activate_catalog, validated_manifest
from publication_fixture import seeded_project,snapshot
from custom_test_world_bake_test import source


class ProductionWorldPublisher(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root=Path(self.temp.name)/"game"
        seeded_project(self.root,active=False)
        self.baseline=snapshot(self.root)
        self.source=Path(self.temp.name)/"user"/"my-city.world.json"
        self.source.parent.mkdir(parents=True)
        self.backups=Path(self.temp.name)/"saved-backups"
        self.doc=source()
        self.doc["name"]="My City"
        self._write()

    def _write(self):
        self.source.write_text(json.dumps(self.doc,indent=2),encoding="utf-8")

    def active(self):
        return json.loads((self.root/"worlds"/"active-world.json").read_text(encoding="utf-8"))

    def test_publish_complete_world_and_source_for_normal_gameplay(self):
        result=publish(self.source,self.root,self.backups)
        self.assertEqual(result["result"],"published")
        self.assertEqual(result["roads"],3)
        self.assertGreaterEqual(result["junctions"],2)
        self.assertEqual(result["races"],1)
        self.assertEqual(result["markers"],1)
        self.assertEqual(result["world_id"],"my-city.world.json")
        manifest=self.active()
        self.assertEqual(manifest["mode"],"published")
        self.assertEqual(manifest["id"],"my-city.world.json")
        self.assertEqual(manifest["name"],"My City")
        archive=self.root/manifest["archive"].removeprefix("res://")
        data=json.loads(archive.read_text(encoding="utf-8"))
        self.assertTrue(data["editor_published_world"])
        self.assertTrue(data["editor_custom_world"])
        self.assertFalse(data["editor_custom_test_drive"])
        self.assertEqual(data["editor_world_id"],"my-city.world.json")
        self.assertGreaterEqual(len(data["road_connections"]),1)
        self.assertGreaterEqual(len(data["junctions"]),2)
        self.assertEqual(data["editor_races"][0]["id"],"race-0")
        self.assertEqual(data["editor_game_markers"][0]["type"],"player_spawn")
        source_copy=self.root/manifest["source"].removeprefix("res://")
        self.assertEqual(source_copy.read_bytes(),self.source.read_bytes())
        for path,data in self.baseline.items():self.assertEqual((self.root/path).read_bytes(),data)
        self.assertEqual(len(list(self.backups.glob("active-world-*.json"))),1)

    def test_publish_immutable_versions_backup_restore_and_republish(self):
        first=publish(self.source,self.root,self.backups)
        first_manifest=self.active()
        old_archive=self.root/first_manifest["archive"].removeprefix("res://")
        old_bytes=old_archive.read_bytes()
        second=publish(self.source,self.root,self.backups)
        self.assertEqual(second["archive"],first["archive"])
        self.doc["name"]="My City Updated"
        self.doc["races"][0]["reward_cash"]=5000
        self._write()
        third=publish(self.source,self.root,self.backups)
        self.assertNotEqual(first["archive"],third["archive"])
        self.assertTrue(old_archive.exists())
        self.assertEqual(old_archive.read_bytes(),old_bytes)
        self.assertEqual(self.active()["name"],"My City Updated")
        seeded_project(self.root,active=False,art=True)
        self.assertEqual(restore(self.root,self.backups)["result"],"restored")
        self.assertEqual(self.active(),DEFAULT)
        self.assertTrue(old_archive.exists())
        self.assertTrue((self.root/third["archive"].removeprefix("res://")).exists())
        self.assertEqual(len(list(self.backups.glob("active-world-*.json"))),4)

    def test_offroad_spawn_publishes_at_authored_coordinates(self):
        self.doc["markers"][0]["x"]=350
        self.doc["markers"][0]["y"]=360
        self._write()
        result=publish(self.source,self.root,self.backups)
        self.assertEqual(result["result"],"published")
        data=json.loads((self.root/result["archive"].removeprefix("res://")).read_text())
        self.assertEqual(data["spawn"]["position"],[350,360])
        self.assertEqual(self.active()["mode"],"published")

    def test_spawn_overlapping_building_is_author_controlled(self):
        self.doc["props"][0]["x"]=160
        self.doc["props"][0]["y"]=500
        self._write()
        result=publish(self.source,self.root,self.backups)
        self.assertEqual(result["result"],"published")
        data=json.loads((self.root/result["archive"].removeprefix("res://")).read_text())
        self.assertEqual(data["spawn"]["position"],[160,500])

    def test_missing_spawn_or_road_rejected_without_writing_manifest(self):
        self.doc["markers"]=[]
        self._write()
        with self.assertRaisesRegex(ValueError,"Player Spawn"):
            publish(self.source,self.root,self.backups)
        self.assertFalse((self.root/"worlds"/"active-world.json").exists())
        self.doc["markers"]=source()["markers"]
        self.doc["roads"]=[]
        self._write()
        with self.assertRaisesRegex(ValueError,"drivable road"):
            publish(self.source,self.root,self.backups)
        self.assertEqual(snapshot(self.root),self.baseline)

    def test_invalid_event_dependency_and_artwork_rejected_before_activation(self):
        self.doc["races"][0]["prerequisite_races"]=["race-does-not-exist"]
        self._write()
        with self.assertRaises(ValueError):
            publish(self.source,self.root,self.backups)
        self.assertFalse((self.root/"worlds"/"active-world.json").exists())

    def test_backup_failure_never_changes_active_world(self):
        publish(self.source,self.root,self.backups)
        previous=self.active()
        invalid_backup=Path(self.temp.name)/"not-a-directory"
        invalid_backup.write_text("not a folder",encoding="utf-8")
        self.doc["name"]="Failed update"
        self._write()
        with self.assertRaises(OSError):
            publish(self.source,self.root,invalid_backup)
        self.assertEqual(self.active(),previous)

    def test_publish_does_not_rewrite_exiting_package_with_same_identity(self):
        result=publish(self.source,self.root,self.backups)
        archive=self.root/result["archive"].removeprefix("res://")
        archive.write_text('{"tampered":true}',encoding="utf-8")
        with self.assertRaisesRegex(ValueError,"conflicting bytes"):
            publish(self.source,self.root,self.backups)

    def test_catalog_unknown_identity_and_tampered_fallback_rejected(self):
        with self.assertRaisesRegex(ValueError,"Unknown catalog map"):
            activate_catalog(self.root,self.backups,"not-registered.world.json")
        source=self.root/DEFAULT["source"].removeprefix("res://")
        source.write_bytes(source.read_bytes()+b" ")
        with self.assertRaisesRegex(ValueError,"checksum"):
            publish(self.source,self.root,self.backups)
        self.assertFalse((self.root/"worlds/active-world.json").exists())


    def test_stale_publication_refused_before_new_immutable_files_are_written(self):
        from publish_custom_world import prepare,publish_prepared,active_manifest
        import hashlib
        publish(self.source,self.root,self.backups)
        active,archive,_=active_manifest(self.root)
        expected=hashlib.sha256(archive.read_bytes()).hexdigest()
        self.doc["name"]="Revision from browser";self._write()
        staged=prepare(self.source,self.root)
        self.doc["name"]="Independent newer revision";self._write()
        publish(self.source,self.root,self.backups)
        files={p.name:p.read_bytes() for p in (self.root/"worlds"/"published").iterdir()}
        with self.assertRaisesRegex(ValueError,"changed during compilation"):
            publish_prepared(staged,self.root,self.backups,expected_sha=expected)
        self.assertEqual(files,{p.name:p.read_bytes() for p in (self.root/"worlds"/"published").iterdir()})
        self.assertEqual(self.active()["name"],"Independent newer revision")

    def test_concurrent_pointer_writer_fails_closed(self):
        from publish_custom_world import _publication_lock,restore
        publish(self.source,self.root,self.backups)
        original=self.active()
        seeded_project(self.root,active=False,art=True)
        with _publication_lock(self.root):
            with self.assertRaisesRegex(ValueError,"Another map publication"):
                restore(self.root,self.backups)
        self.assertEqual(self.active(),original)
        self.assertEqual(restore(self.root,self.backups)["result"],"restored")


if __name__=="__main__":
    unittest.main()
