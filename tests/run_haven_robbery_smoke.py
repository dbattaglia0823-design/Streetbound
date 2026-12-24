"""Optional real ENet loopback. Run ONLY on an imported disposable checkout
whose active-world.json explicitly selects the immutable Haven Reach candidate.
No production pointer changes, user saves, or full-chase success are implied.
Usage: python tests/run_haven_robbery_smoke.py /absolute/path/to/Godot [host-pawn|host-timeout|guest-desync]
"""
import hashlib
import json
import socket
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from gameplay_qa import profile_env, isolation_command  # noqa: E402


def main():
    if len(sys.argv) not in (2,3) or (len(sys.argv)==3 and sys.argv[2] not in ("host-pawn","host-timeout","guest-desync")):
        raise SystemExit(__doc__)
    engine = str(Path(sys.argv[1]).resolve(strict=True))
    scenario = sys.argv[2] if len(sys.argv)==3 else "guest-cancel"
    manifest = json.loads((ROOT / "worlds/active-world.json").read_text())
    if manifest.get("id") != "haven-reach.world.json":
        raise SystemExit("Use an isolated checkout with Haven Reach explicitly selected; active pointer was not changed.")
    archive_name = Path(manifest.get("archive", "")).name
    archive_prefix = archive_name.removeprefix("world-").removesuffix(".world.json")
    source_sha = manifest.get("source_sha256", "")
    if len(archive_prefix) != 20 or any(c not in "0123456789abcdef" for c in archive_prefix):
        raise SystemExit("Invalid immutable archive name.")
    if len(source_sha) != 64 or any(c not in "0123456789abcdef" for c in source_sha):
        raise SystemExit("Invalid immutable source checksum.")
    if manifest.get("archive") != f"res://worlds/published/world-{archive_prefix}.world.json" or manifest.get("source") != f"res://worlds/published/source-{archive_prefix}.world.json":
        raise SystemExit("Manifest paths do not match the immutable candidate convention.")
    archive_sha = ""
    for key, expected in (("archive", archive_prefix), ("source", source_sha)):
        path = (ROOT / manifest[key].removeprefix("res://")).resolve(strict=True)
        if not path.is_relative_to(ROOT / "worlds/published"):
            raise SystemExit("Candidate path escaped the checkout.")
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        if key == "archive":
            if not digest.startswith(expected):
                raise SystemExit("Candidate archive integrity mismatch.")
            archive_sha = digest
        elif digest != expected:
            raise SystemExit("Candidate source integrity mismatch.")
    folder = ROOT / ".runtime" / f"haven-robbery-{time.time_ns()}"
    folder.mkdir(parents=True)
    invitation = str(folder / "invite.txt")
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.bind(("127.0.0.1", 0))
        port = str(sock.getsockname()[1])
    failed = False
    processes = {}
    logs = {}
    try:
        for role in ("host", "guest"):
            profile = folder / f"{role}-home"
            profile.mkdir()
            env = profile_env(profile)
            env["STREETBOUND_HAVEN_ARCHIVE_SHA"] = archive_sha
            env["STREETBOUND_ROBBERY_SCENARIO"] = scenario
            preflight = subprocess.run(isolation_command(engine, folder), cwd=ROOT, env=env, capture_output=True, text=True, timeout=30)
            if preflight.returncode or "QA PROFILE: PASS" not in preflight.stdout:
                raise RuntimeError(f"Profile isolation failed: {role}: {preflight.stdout} {preflight.stderr}")
            logs[role] = (folder / f"{role}.log").open("w")
            processes[role] = subprocess.Popen(
                [engine, "--headless", "--path", str(ROOT), "--script", "res://tests/haven_robbery_world_probe.gd", "--", role, invitation, port],
                cwd=ROOT, env=env, stdout=logs[role], stderr=subprocess.STDOUT,
            )
            if role == "host":
                deadline = time.monotonic() + 30
                while not Path(invitation).exists() and time.monotonic() < deadline and processes[role].poll() is None:
                    time.sleep(.1)
                if not Path(invitation).exists():
                    raise RuntimeError("Host did not produce invitation.")
        deadline = time.monotonic() + 160
        for process in processes.values():
            process.wait(timeout=max(1, deadline - time.monotonic()))
    except (RuntimeError, subprocess.TimeoutExpired) as error:
        print(f"Probe setup/wait failed: {error}")
        failed = True
    finally:
        for process in processes.values():
            if process.poll() is None:
                process.kill()
                process.wait()
        for log in logs.values():
            log.close()
    passed = not failed
    for role, process in processes.items():
        output = (folder / f"{role}.log").read_text()
        success = process.returncode == 0 and "HAVEN ROBBERY: PASS" in output and "SCRIPT ERROR:" not in output
        print(f"{role}: {'PASS' if success else 'FAIL'}")
        if not success:
            print(f"--- {role} exit {process.returncode} (last 80 lines) ---")
            print("\n".join(output.splitlines()[-80:]))
        passed = passed and success
    print("Logs:", folder)
    return 0 if passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
