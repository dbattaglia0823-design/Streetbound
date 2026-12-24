"""Actual isolated title admission, host snapshot and reconnect loading smoke."""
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
        raise SystemExit("Usage: python tests/run_loading_overlay_online.py /path/to/Godot")
    engine = str(Path(sys.argv[1]).resolve(strict=True))
    out = ROOT / ".runtime" / f"loading-online-{time.time_ns()}"
    out.mkdir(parents=True)
    invite = out / "invite.txt"
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.bind(("127.0.0.1", 0))
        port = str(sock.getsockname()[1])
    processes, logs = {}, {}
    try:
        for role in ("host", "guest"):
            folder = out / role
            folder.mkdir()
            env = profile_env(folder / "profile")
            verify = subprocess.run(isolation_command(engine, folder), cwd=ROOT, env=env,
                                    capture_output=True, text=True, timeout=30)
            if verify.returncode or "QA PROFILE: PASS" not in verify.stdout:
                raise RuntimeError(f"Profile isolation failed: {role}")
            logs[role] = (folder / "run.log").open("w")
            processes[role] = subprocess.Popen(
                [engine, "--headless", "--audio-driver", "Dummy", "--path", str(ROOT),
                 "--script", "res://tests/loading_overlay_online_probe.gd", "--",
                 role, str(invite), port], cwd=ROOT, env=env, stdout=logs[role], stderr=subprocess.STDOUT)
            if role == "host":
                deadline = time.monotonic() + 30
                while not invite.exists() and time.monotonic() < deadline and processes[role].poll() is None:
                    time.sleep(.05)
                if not invite.exists():
                    raise RuntimeError("Host did not produce invitation")
        deadline = time.monotonic() + 115
        for process in processes.values():
            process.wait(timeout=max(1, deadline-time.monotonic()))
    finally:
        for process in processes.values():
            if process.poll() is None:
                process.kill()
                process.wait()
        for log in logs.values():
            log.close()
    passed = True
    for role, process in processes.items():
        text = (out / role / "run.log").read_text()
        ok = process.returncode == 0 and f"LOADING ONLINE {role.upper()}: PASS" in text and not any(
            error in text for error in ("SCRIPT ERROR:", "Parse Error:", "\nFAIL "))
        print(f"{role}: {'PASS' if ok else 'FAIL'}")
        passed &= ok
    print("Logs:", out)
    return 0 if passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
