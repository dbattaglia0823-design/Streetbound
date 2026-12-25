"""Optional real dynamic race ENet loopback. Use ONLY an imported disposable
checkout explicitly selecting the immutable Haven Reach or Crown Harbor candidate. The isolated
host supplies checkpoint and clean escape test fixtures, not a full physical chase.
Usage: python tests/run_dynamic_online_smoke.py /absolute/path/to/Godot [race|robbery|race-late-receipt] [haven|crown]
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
    if len(sys.argv) not in (2,3,4) or (len(sys.argv)>=3 and sys.argv[2] not in ('race','robbery','race-late-receipt')) or (len(sys.argv)==4 and sys.argv[3] not in ('haven','crown')):
        raise SystemExit(__doc__)
    engine = str(Path(sys.argv[1]).resolve(strict=True))
    mode=sys.argv[2] if len(sys.argv)>=3 else "race"
    late_receipt = mode == "race-late-receipt"
    if late_receipt:
        mode = "race"
    map_tag=sys.argv[3] if len(sys.argv)==4 else "haven"
    map_name, race_id, contact_id, offer_id = (
        ("haven-reach", "race-hr-rookie", "marker-campaign-robbery-contact", "job_convenience")
        if map_tag == "haven" else
        ("crown-harbor", "race-ch-harbor-sprint", "marker-crown-market-contact", "crown_convenience")
    )
    world_id=map_name+".world.json"
    manifest = json.loads((ROOT / "worlds/active-world.json").read_text())
    if manifest != json.loads((ROOT / f"worlds/{map_name}.json").read_text()):
        raise SystemExit("Select the exact immutable configured map descriptor in a disposable checkout; no production pointer was changed.")
    if manifest.get("id") != world_id:
        raise SystemExit("Use an isolated checkout with the requested published map explicitly selected; active pointer was not changed.")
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
    folder = ROOT / ".runtime" / f"dynamic-online-{time.time_ns()}"
    folder.mkdir(parents=True)
    invitation = str(folder / "invite.txt")
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.bind(("127.0.0.1", 0))
        port = str(sock.getsockname()[1])
    failed = False
    processes = {}
    logs = {}
    try:
        for role in ("host", "guest", "spectator"):
            if role=="spectator":
                deadline=time.monotonic()+80
                while not Path(invitation+".late").exists() and time.monotonic()<deadline and processes["host"].poll() is None:time.sleep(.1)
                if not Path(invitation+".late").exists():raise RuntimeError("Host did not reach the frozen claimed activity.")
            profile = folder / f"{role}-home"
            profile.mkdir()
            env = profile_env(profile)
            env["STREETBOUND_HAVEN_ARCHIVE_SHA"] = archive_sha  # historic test env name
            env["STREETBOUND_DYNAMIC_WORLD_ID"] = world_id
            env["STREETBOUND_DYNAMIC_RACE_ID"] = race_id
            env["STREETBOUND_DYNAMIC_CONTACT_ID"] = contact_id
            env["STREETBOUND_DYNAMIC_OFFER_ID"] = offer_id
            env["STREETBOUND_QA_LATE_RACE_RECEIPT"] = "1" if late_receipt else "0"
            preflight = subprocess.run(isolation_command(engine, folder), cwd=ROOT, env=env, capture_output=True, text=True, timeout=30)
            if preflight.returncode or "QA PROFILE: PASS" not in preflight.stdout:
                raise RuntimeError(f"Profile isolation failed: {role}: {preflight.stdout} {preflight.stderr}")
            logs[role] = (folder / f"{role}.log").open("w")
            processes[role] = subprocess.Popen(
                [engine, "--headless", "--path", str(ROOT), "--script", f"res://tests/dynamic_online_{mode}_probe.gd", "--", role, invitation, port],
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
        for suffix in ("",".late",".replayed",".reconnected",".spoofed",".approved",".actions",".guest-settled",".spectator-pickup",".spectator-spoofed",".spectator-settled",".late-watchdog",".result-expired"):
            Path(invitation+suffix).unlink(missing_ok=True)
    passed = not failed
    for role, process in processes.items():
        output = (folder / f"{role}.log").read_text()
        success = process.returncode == 0 and f"DYNAMIC ONLINE {mode.upper()}: PASS" in output and "SCRIPT ERROR:" not in output
        print(f"{role}: {'PASS' if success else 'FAIL'}")
        if not success:
            print(f"--- {role} exit {process.returncode} (last 80 lines) ---")
            print("\n".join(output.splitlines()[-80:]))
        passed = passed and success
    print("Logs:", folder)
    return 0 if passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
