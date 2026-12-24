"""The local HTTP watchdog must never permit an already-expired build to activate PLAY."""
import hashlib
import json
import pathlib
import sys
import tempfile
from unittest.mock import patch

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
import map_editor_server as server
from publication_fixture import seeded_project, selected, snapshot


def test_expired_rebuild():
    with tempfile.TemporaryDirectory(prefix="streetbound-publish-deadline-") as directory:
        root=seeded_project(pathlib.Path(directory),art=True,current=True)
        manifest,archive,source,doc=selected(root)
        before=snapshot(root)
        doc["name"]="Expired QA edit"
        expected=hashlib.sha256(archive.read_bytes()).hexdigest()
        with patch.object(server,"ROOT",root), patch.object(server,"MAX_REBUILD_SECONDS",0):
            try:
                server.transactional_rebuild(doc,expected)
            except ValueError as exc:
                assert "deadline" in str(exc), str(exc)
            else:
                raise AssertionError("Expired HTTP rebuild activated PLAY")
        assert snapshot(root)==before, "Expired build changed published state"


if __name__=="__main__":
    test_expired_rebuild()
    print("MAP SAVE DEADLINE: PASS")
