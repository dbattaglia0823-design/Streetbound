"""Optional real player and ambient traffic neighborhood smoke.
Run from an imported disposable checkout with Haven Reach selected explicitly.
Usage: python tests/run_haven_residential_smoke.py /absolute/path/to/Godot
"""
import json
from pathlib import Path
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from gameplay_qa import profile_env, isolation_command  # noqa: E402


def main():
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    engine = str(Path(sys.argv[1]).resolve(strict=True))
    if json.loads((ROOT / "worlds/active-world.json").read_text()).get("id") != "haven-reach.world.json":
        raise SystemExit("Use an isolated checkout where Haven Reach is explicitly selected. Active pointer was not changed.")
    folder = ROOT / ".runtime" / f"haven-residential-{time.time_ns()}"
    folder.mkdir(parents=True)
    profile = folder / "profile"
    profile.mkdir()
    env = profile_env(profile)
    check = subprocess.run(isolation_command(engine, folder), cwd=ROOT, env=env, text=True, capture_output=True, timeout=30)
    if check.returncode or "QA PROFILE: PASS" not in check.stdout:
        raise SystemExit(f"Profile isolation failed: {check.stdout} {check.stderr}")
    log = folder / "probe.log"
    with log.open("w") as stream:
        process = subprocess.run([engine, "--headless", "--path", str(ROOT), "--fixed-fps", "120", "--script", "res://tests/haven_residential_lane_probe.gd"],
                                 cwd=ROOT, env=env, stdout=stream, stderr=subprocess.STDOUT, timeout=160)
    output = log.read_text()
    print(output)
    print("Log:", log)
    return 0 if process.returncode == 0 and "HAVEN RESIDENTIAL LANE: PASS" in output and "SCRIPT ERROR:" not in output else 1


if __name__ == "__main__":
    raise SystemExit(main())
