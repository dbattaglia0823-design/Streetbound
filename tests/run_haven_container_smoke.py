"""Optional real container collision, physical drift score, and online catalog smoke.
Run ONLY in an imported disposable checkout with Haven Reach selected.
Usage: python tests/run_haven_container_smoke.py /absolute/path/to/Godot
Neither check drives two laps, completes a scoring goal, or grants a payout.
"""
import json
from pathlib import Path
import socket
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
    manifest = json.loads((ROOT / "worlds/active-world.json").read_text())
    if manifest.get("id") != "haven-reach.world.json":
        raise SystemExit("Use an imported disposable checkout where Haven Reach is explicitly selected. Active pointer was not changed.")
    folder = ROOT / ".runtime" / f"haven-container-{time.time_ns()}"
    folder.mkdir(parents=True)
    for name, marker, online in (
        ("haven_container_drift_probe", "HAVEN CONTAINER DRIFT: PASS", False),
        ("haven_container_online_catalog_probe", "HAVEN CONTAINER ONLINE CATALOG: PASS", True),
    ):
        profile = folder / name
        profile.mkdir()
        env = profile_env(profile)
        check = subprocess.run(isolation_command(engine, folder), cwd=ROOT, env=env, text=True, capture_output=True, timeout=30)
        if check.returncode or "QA PROFILE: PASS" not in check.stdout:
            raise SystemExit(f"Profile isolation failed: {check.stdout} {check.stderr}")
        command = [engine, "--headless", "--path", str(ROOT), "--fixed-fps", "120", "--script", f"res://tests/{name}.gd"]
        if online:
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
                sock.bind(("127.0.0.1", 0))
                port = str(sock.getsockname()[1])
            command.extend(["--", port])
        log = folder / f"{name}.log"
        with log.open("w") as stream:
            process = subprocess.run(command, cwd=ROOT, env=env, stdout=stream, stderr=subprocess.STDOUT, timeout=160)
        output = log.read_text()
        print(output)
        print("Log:", log)
        if process.returncode or marker not in output or "SCRIPT ERROR:" in output:
            return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
