"""Failure-path checks for the QA orchestrator, independent of Godot."""
import importlib.util
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("qa", Path(__file__).resolve().parents[1]/"tools/gameplay_qa.py")
qa = importlib.util.module_from_spec(spec)
spec.loader.exec_module(qa)


class RunnerTests(unittest.TestCase):
    def test_false_success_rejected(self):
        for text in ["", "PASS\nSCRIPT ERROR: broken", "PASS\nFAIL bad", "Parse Error: PASS"]:
            self.assertEqual(qa.classify(0, text, "PASS"), "failed")
        self.assertEqual(qa.classify(1, "PASS", "PASS"), "failed")
        self.assertEqual(qa.classify(0, "PASS", "PASS", True), "timeout")
        self.assertEqual(qa.classify(0, "AI DRIVING BENCHMARK: PASS | completed=0/10", "AI DRIVING BENCHMARK: PASS"), "passed")

    def test_macos_home_is_local_to_child(self):
        with tempfile.TemporaryDirectory() as directory, patch.object(sys, "platform", "darwin"):
            folder = Path(directory).resolve()
            original = dict(qa.os.environ)
            env = qa.profile_env(folder)
            for key in ("HOME", "CFFIXED_USER_HOME", "STREETBOUND_QA_PROFILE"):
                self.assertEqual(env[key], str(folder))
            self.assertTrue((folder / "Library/Application Support/Godot").is_dir())
            self.assertEqual(dict(qa.os.environ), original)

    def test_process_failure_and_timeout(self):
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory)
            result = qa.run_case("failure", [sys.executable, "-c", "print('PASS'); raise SystemExit(2)"], "PASS", 5, folder, qa.profile_env(folder))
            self.assertEqual(result["status"], "failed")
            result = qa.run_case("timeout", [sys.executable, "-c", "import time; time.sleep(10)"], "", .05, folder, qa.profile_env(folder))
            self.assertEqual(result["status"], "timeout")

    def test_dashboard_escapes_and_bounds_evidence(self):
        with tempfile.TemporaryDirectory() as directory:
            report = {"created_utc":"test", "engine":"test", "commit":"test", "checks":[
                {"name":"<script>bad</script>", "status":"failed", "seconds":1, "log":"test.log", "tail":"<img onerror=bad>"}]}
            qa.write_report(report, Path(directory))
            rendered = (Path(directory)/"dashboard.html").read_text(encoding="utf-8")
            self.assertNotIn("<script>", rendered)
            self.assertIn("&lt;img", rendered)
            self.assertEqual(json.loads((Path(directory)/"report.json").read_text())["status"], "failed")

    def test_incomplete_run_is_never_green(self):
        with tempfile.TemporaryDirectory() as directory:
            report = {"created_utc":"test", "engine":"test", "commit":"test", "checks":[], "complete":False}
            qa.write_report(report, Path(directory))
            self.assertEqual(report["status"], "running")

    def test_isolation_probe_does_not_load_game_autoloads(self):
        with tempfile.TemporaryDirectory() as directory:
            command = qa.isolation_command("godot", Path(directory))
            project = (Path(directory)/"profile-probe/project.godot").read_text()
            self.assertNotIn("[autoload]", project)
            self.assertIn('config/name="Streetbound | Driving Lab"', project)
            self.assertIn("common/physics_ticks_per_second=120", project)
            self.assertEqual(command[-1], "res://probe.gd")


if __name__ == "__main__":
    unittest.main()
