#!/usr/bin/env python3
"""Exercise real grade-aware friend-race rules and ENet on a local QA profile.
Never activate a publication: both processes load the same explicit baked test
fixture into the production World, Vehicle, AuthoredRace and OnlineWorld
components. The active manifest is read only, and checked before and after.
"""
import argparse
import hashlib
import json
from pathlib import Path
import re
import socket
import subprocess
import sys
import tempfile
import time


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def has_script_error(output):
    return re.search(r"SCRIPT ERROR:|ERROR: Failed to load script|Parse Error:|^FAIL ", output, re.M)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True)
    parser.add_argument("--project", default=str(Path(__file__).resolve().parents[1]))
    parser.add_argument("--rules-only", action="store_true")
    parser.add_argument("--custom-shapes", action="store_true", help="Exercise actual authored start and polygon checkpoint in the same native ENet test.")
    args = parser.parse_args()
    root = Path(args.project).resolve()
    godot = str(Path(args.godot).expanduser().resolve())
    profile = root / "override.cfg"
    if not profile.is_file() or not re.search(
        r'config/custom_user_dir_name\s*=\s*"Streetbound_Elevated[^"]*"', profile.read_text()
    ) or not re.search(r"config/use_custom_user_dir\s*=\s*true", profile.read_text()):
        parser.error("Use a disposable checkout with a Streetbound_Elevated QA override.cfg profile.")
    active = root / "worlds/active-world.json"
    before = sha(active)
    runtime = root / ".runtime"
    runtime.mkdir(exist_ok=True)
    folder = Path(tempfile.mkdtemp(prefix="elevated-mp-", dir=runtime))
    fixture = folder / "fixture.stream.json"
    print("Evidence:", folder, flush=True)
    source = root / "tests/fixtures/elevated-online-race.world.json"
    if args.custom_shapes:
        authored = json.loads(source.read_text())
        sprint = next(r for r in authored["races"] if r["id"]=="race-grade-sprint")
        sprint["points"][0]["shape"] = [[-48,-9],[35,-9],[35,9],[-48,9]]
        sprint["points"].insert(1,{"x":490,"y":680,"road_layer":-1,"shape":[[-2,-8],[2,-8],[2,8],[-2,8],[-1,0]]})
        sprint["points"][-1]["shape"] = [[-2,-10],[2,-10],[2,10],[-2,10]]
        source = folder / "custom-gates.world.json"
        source.write_text(json.dumps(authored))
    subprocess.run([
        sys.executable, "-B", str(root / "tools/build_custom_test_world.py"),
        "--source", str(source),
        "--output", str(fixture)
    ], cwd=root, check=True, timeout=60)
    base = [godot, "--headless", "--path", str(root), "--audio-driver", "Dummy", "--script"]
    with (folder / "rules.log").open("w") as log:
        rules = subprocess.run(base + ["res://tests/elevated_online_race_rules_test.gd", "--", str(fixture)],
                               cwd=root, stdout=log, stderr=subprocess.STDOUT, timeout=60)
    output = (folder / "rules.log").read_text()
    print(output)
    if rules.returncode != 0 or "ELEVATED FRIEND RACE RULES: PASS" not in output or has_script_error(output):
        raise RuntimeError("Elevated grade rule test failed")
    def run_pair(script, label, log_prefix, extra_args, timeout):
        processes = []
        local_invite = folder / (log_prefix + "-invite.txt")
        try:
            # Reserve and release a private random port immediately before startup.
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
                sock.bind(("127.0.0.1", 0))
                port = sock.getsockname()[1]
            for role in ("host", "guest"):
                log = (folder / (log_prefix + "-" + role + ".log")).open("w")
                process = subprocess.Popen(
                    base + [script, "--", role, str(port), str(local_invite)] + extra_args,
                    cwd=root, stdout=log, stderr=subprocess.STDOUT
                )
                processes.append((role, process, log))
                time.sleep(.4)
            deadline = time.monotonic() + timeout
            while any(p.poll() is None for _, p, _ in processes) and time.monotonic() < deadline:
                time.sleep(.5)
            for role, process, log in processes:
                if process.poll() is None:
                    process.terminate()
                status = process.wait(timeout=10)
                log.close()
                output = (folder / (log_prefix + "-" + role + ".log")).read_text()
                print(output)
                if status != 0 or f"{label} {role.upper()}: PASS" not in output or has_script_error(output):
                    raise RuntimeError(f"Real ENet {log_prefix} {role} probe failed")
        finally:
            for _, process, log in processes:
                if process.poll() is None:
                    process.kill()
                    process.wait()
                log.close()
            local_invite.unlink(missing_ok=True)
            Path(str(local_invite) + ".finished").unlink(missing_ok=True)

    try:
        if not args.rules_only:
            run_pair("res://tests/elevated_online_race_world_probe.gd",
                     "ELEVATED FRIEND RACE WORLD", "race", [str(fixture)], 165)
            if not args.custom_shapes:run_pair("res://tests/online_host_disconnect_probe.gd",
                     "ONLINE HOST DISCONNECT", "disconnect", [], 40)
    finally:
        if sha(active) != before:
            raise RuntimeError("Active manifest changed during a read-only QA run")
    print("ELEVATED FRIEND RACE PROBE: PASS; active manifest unchanged")


if __name__ == "__main__":
    main()
