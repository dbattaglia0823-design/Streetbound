"""Optional native two-process ENet HUD isolation smoke test."""
import socket
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from gameplay_qa import profile_env, isolation_command


def main():
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python tests/run_compact_career_hud_online.py /path/to/Godot")
    engine = str(Path(sys.argv[1]).resolve(strict=True))
    out = ROOT / ".runtime" / f"career-hud-online-{time.time_ns()}"
    out.mkdir(parents=True)
    invite = out / "invite.txt"
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.bind(("127.0.0.1", 0))
        port = str(sock.getsockname()[1])
    processes, logs = {}, {}
    try:
        for role in ("host", "guest"):
            profile = out / f"{role}-home"
            profile.mkdir()
            env = profile_env(profile)
            verify = subprocess.run(isolation_command(engine, out), cwd=ROOT, env=env,
                                    capture_output=True, text=True, timeout=30)
            if verify.returncode or "QA PROFILE: PASS" not in verify.stdout:
                raise RuntimeError(f"Profile isolation failed: {role}: {verify.stdout} {verify.stderr}")
            logs[role] = (out / f"{role}.log").open("w")
            processes[role] = subprocess.Popen(
                [engine, "--headless", "--audio-driver", "Dummy", "--path", str(ROOT),
                 "--script", "res://tests/compact_career_hud_online_probe.gd", "--",
                 role, str(invite), port], cwd=ROOT, env=env, stdout=logs[role], stderr=subprocess.STDOUT)
            if role == "host":
                deadline = time.monotonic() + 30
                while not invite.exists() and time.monotonic() < deadline and processes[role].poll() is None:
                    time.sleep(.1)
                if not invite.exists():
                    raise RuntimeError("Host did not produce invitation")
        deadline = time.monotonic() + 90
        for process in processes.values():
            process.wait(timeout=max(1, deadline-time.monotonic()))
    finally:
        for process in processes.values():
            if process.poll() is None:
                process.kill()
                process.wait()
        for log in logs.values():
            log.close()
    ok = True
    for role, process in processes.items():
        text = (out / f"{role}.log").read_text()
        passed = process.returncode == 0 and "CAREER HUD ONLINE: PASS" in text and "SCRIPT ERROR:" not in text
        print(f"{role}: {'PASS' if passed else 'FAIL'}")
        ok &= passed
    print("Logs:", out)
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
