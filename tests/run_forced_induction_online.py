"""Optional two-process real reliable ENet induction build admission test.
Run on an imported disposable checkout: python tests/run_forced_induction_online.py /path/to/Godot
No active-map pointer changes or user profile writes."""
import socket
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from gameplay_qa import isolation_command, profile_env  # noqa: E402

def main():
    engine = str(Path(sys.argv[1]).resolve(strict=True))
    runtime = ROOT / ".runtime"
    runtime.mkdir(exist_ok=True)
    folder = Path(tempfile.mkdtemp(prefix="induction-online-", dir=runtime))
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.bind(("127.0.0.1", 0))
        port = str(sock.getsockname()[1])
    launched = []
    try:
        for role in ("host", "guest"):
            profile = folder / role
            profile.mkdir()
            env = profile_env(profile)
            subprocess.run(isolation_command(engine, profile), env=env, check=True, timeout=30)
            with (folder / (role + ".log")).open("w") as log:
                p = subprocess.Popen([engine, "--headless", "--path", str(ROOT), "--script", "res://tests/forced_induction_online_probe.gd", "--", role, str(folder / "invite"), port], env=env, stdout=log, stderr=subprocess.STDOUT)
            launched.append(p)
        ok = all(p.wait(timeout=35) == 0 for p in launched)
        for role in ("host", "guest"):
            report = (folder / (role + ".log")).read_text()
            print(role, report)
            ok = ok and "INDUCTION ENET: PASS" in report and "SCRIPT ERROR" not in report
        return 0 if ok else 1
    finally:
        for p in launched:
            if p.poll() is None:
                p.terminate()
                p.wait(timeout=5)

if __name__ == "__main__":
    raise SystemExit(main())
