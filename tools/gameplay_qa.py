"""Run existing gameplay gates in isolated profiles; export auditable JSON/HTML.

The full regression workflow remains authoritative for editor, platform, network
and bake coverage. This runner never rebakes the author's production world.
"""
import argparse
import datetime as dt
import html
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[1]
ERRORS = re.compile(r"SCRIPT ERROR:|Parse Error:|ERROR: Failed to load script|^FAIL(?:\s|$)", re.M)
CASES = [
    ("qa_report_test", "QA report test passed"),
    ("qa_dashboard_test", "QA DASHBOARD: PASS"),
    ("world_validation_test", "WORLD VALIDATION: PASS"),
    ("race_progression_test", "RACING / DRIVER / CAR LEVELS: PASS"),
    ("driving_contracts_test", "DRIVING CONTRACTS: 0 failures"),
    ("race_ai_test", "AUTHORED HEAD TO HEAD AI: PASS"),
    ("race_results_hud_test", "RACE RESULTS HUD: PASS"),
    ("material_handling_matrix_test", "MATERIAL HANDLING MATRIX: PASS"),
    ("full_input_grip_test", "FULL INPUT GRIP: PASS"),
    ("universal_service_brake_test", "UNIVERSAL SERVICE BRAKE: PASS"),
    ("mixed_surface_ai_navigation_test", "MIXED SURFACE AI: PASS"),
    ("forced_induction_comparison_test", "FORCED INDUCTION COMPARISON: PASS"),
    ("racing_traffic_overtaking_test", "RACING TRAFFIC OVERTAKING: PASS"),
    ("race_afk_overtake_test", "RACE AFK OVERTAKE: PASS"),
    ("ai_benchmark_metrics_test", "AI BENCHMARK METRICS: PASS"),
    ("ai_command_safety_test", "AI COMMAND SAFETY: PASS"),
    ("gameplay_economy_test", "GAMEPLAY ECONOMY: PASS"),
]


def classify(code, output, marker, timed_out=False):
    if timed_out:
        return "timeout"
    if code != 0 or ERRORS.search(output) or (marker and marker not in output):
        return "failed"
    return "passed"


def profile_env(path):
    env = os.environ.copy()
    if sys.platform == "win32":
        env["APPDATA"] = str(path)
    elif sys.platform.startswith("linux"):
        env["XDG_DATA_HOME"] = str(path)
    elif sys.platform == "darwin":
        # POSIX and Core Foundation resolve home separately. Let Godot's
        # existing preflight verify the exact user:// root before every check.
        path = path.resolve()
        for folder in ("Application Support", "Caches"):
            (path / "Library" / folder / "Godot").mkdir(parents=True, exist_ok=True)
        env["HOME"] = env["CFFIXED_USER_HOME"] = str(path)
    else:
        raise RuntimeError("Profile isolation is verified only on Windows, Linux and macOS")
    env["STREETBOUND_QA_PROFILE"] = str(path)
    return env


def isolation_command(engine, folder):
    # Verify OS user-data resolution without loading target autoloads before
    # their first import. Keep the actual application's user-directory settings.
    project = (ROOT / "project.godot").read_text(encoding="utf-8")
    application = re.search(r"(?ms)^\[application\]\s*\n(.*?)(?=^\[|\Z)", project).group(1)
    probe = folder / "profile-probe"
    probe.mkdir(exist_ok=True)
    (probe / "project.godot").write_text('config_version=5\n[application]\n'+application+'\n[physics]\ncommon/physics_ticks_per_second=120\n', encoding="utf-8")
    (probe / "probe.gd").write_text((ROOT / "tests/qa_profile_probe.gd").read_text(encoding="utf-8"), encoding="utf-8")
    return [engine, "--headless", "--path", str(probe), "--script", "res://probe.gd"]


def run_case(name, command, marker, timeout, folder, env):
    started = time.monotonic()
    log = folder / (name + ".log")
    code, timed_out, error = None, False, ""
    with log.open("w", encoding="utf-8") as stream:
        try:
            process = subprocess.Popen(command, cwd=ROOT, env=env, stdout=stream, stderr=subprocess.STDOUT)
            try:
                code = process.wait(timeout=timeout)
            except subprocess.TimeoutExpired:
                timed_out = True
                process.kill()
                process.wait()
        except OSError as exc:
            error = str(exc)
            stream.write(error)
    output = log.read_text(encoding="utf-8", errors="replace")
    return {"name": name, "command": command, "status": classify(code, output, marker, timed_out),
            "exit_code": code, "seconds": round(time.monotonic()-started, 3),
            "required_marker": marker, "log": log.name, "tail": output[-4000:], "error": error}


def write_report(report, folder):
    report["status"] = ("passed" if report.get("complete", False) else "running") if all(r["status"] == "passed" for r in report["checks"]) else "failed"
    (folder / "report.json").write_text(json.dumps(report, indent=2, allow_nan=False), encoding="utf-8")
    esc = lambda value: html.escape(str(value))
    rows = "".join(f'<tr><td>{esc(r["name"])}</td><td>{esc(r["status"])}</td><td>{r["seconds"]}</td>'
                   f'<td><a href="{esc(r["log"])}">Log</a><details><summary>Evidence</summary><pre>{esc(r["tail"])}</pre></details></td></tr>'
                   for r in report["checks"][:200])
    observations = esc(json.dumps(report.get("observations", {}), indent=2)[:30000])
    (folder / "dashboard.html").write_text(f'''<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width">
<title>Streetbound gameplay QA</title><style>body{{background:#101820;color:#e4edf0;font:16px system-ui;margin:3vw;max-width:1200px}}a{{color:#71d9ea}}td,th{{padding:12px;text-align:left;border-bottom:1px solid #41515b}}table{{width:100%}}pre{{white-space:pre-wrap;overflow-wrap:anywhere;max-height:400px;overflow:auto}}details{{max-width:750px}}</style>
<h1>Streetbound gameplay QA · {esc(report['status'])}</h1>
<p>{esc(report['created_utc'])} · Commit {esc(report['commit'])} · {esc(report['engine'])} · 120 Hz</p>
<p>Headless gameplay subset. Full regression CI, visual driving, audio, mobile and multiplayer remain separate checks. AI DNFs are observations, not infrastructure passes.</p>
<p><a href="report.json">Download complete JSON</a></p><table><thead><tr><th>Check</th><th>Result</th><th>Seconds</th><th>Evidence</th></tr></thead><tbody>{rows}</tbody></table>
<h2>Measured outcomes</h2><pre>{observations}</pre>''', encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--ai", choices=["off", "smoke", "full"], default="smoke")
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    folder = (args.output or ROOT / ".runtime/qa" / dt.datetime.now(dt.timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")).resolve()
    # Fresh folders prevent stale reports from masquerading as new results.
    folder.mkdir(parents=True, exist_ok=False)
    engine = args.godot
    if Path(engine).is_file():
        engine = str(Path(engine).resolve())
    version = subprocess.run([engine, "--headless", "--version"], capture_output=True, text=True, timeout=20)
    report = {"schema_version": 1, "created_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
              "commit": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip(),
              "dirty": bool(subprocess.check_output(["git", "status", "--porcelain"], cwd=ROOT, text=True).strip()),
              "engine": version.stdout.strip(), "physics_hz": 120, "ai_mode": args.ai,
              "coverage": "focused gameplay integration; existing regression workflow retained", "checks": [], "observations": {}, "complete": False,
              "inventory": {"gdscript_test_files": sorted(str(p.relative_to(ROOT)).replace("\\", "/") for p in (ROOT/"tests").glob("*_test.gd")),
                            "regression_workflow": ".github/workflows/streetbound-validation.yml"}}
    report["source_sha256"] = {name: hashlib.sha256((ROOT/name).read_bytes()).hexdigest() for name in
        ["project.godot", "scripts/vehicle/vehicle_controller.gd", "scripts/vehicle/vehicle_ownership.gd",
         "scripts/world/race_ai_driver.gd", "tests/ai_driving_benchmark.gd", "tests/gameplay_economy_test.gd", "tools/gameplay_qa.py"]}
    if version.returncode or not version.stdout.startswith("4.6.3."):
        raise RuntimeError("Godot 4.6.3 required: " + version.stdout + version.stderr)
    base = [engine, "--headless", "--path", str(ROOT), "--fixed-fps", "120"]

    def check(name, command, marker="", timeout=180):
        profile = folder / "profiles" / name
        profile.mkdir(parents=True)
        env = profile_env(profile)
        env["STREETBOUND_QA_OUTPUT"] = str(folder)
        # Confirm actual user:// location before any test can load/write saves.
        isolation = run_case(name+"_isolation", isolation_command(engine, folder),
                             "QA PROFILE: PASS", 30, folder, env)
        result = isolation if isolation["status"] != "passed" else run_case(name, command, marker, timeout, folder, env)
        report["checks"].append(result)
        write_report(report, folder)
        print(name, result["status"], flush=True)
        return result["status"] == "passed"

    if check("import", base+["--editor", "--import", "--quit"], timeout=600):
        for name, marker in CASES:
            check(name, base+["--script", f"res://tests/{name}.gd"], marker)
        # Same actual Crown track with the remaining lanes occupied, and
        # the unmodified packed start grid. These must queue safely, not
        # force a passing claim.
        for scenario in ("blocked", "crowded"):
            check("race_afk_" + scenario, base + ["--script", "res://tests/race_afk_overtake_test.gd", "--", "--" + scenario], "RACE AFK OVERTAKE: PASS")
        economy = folder / "economy.json"
        if economy.exists():
            report["observations"]["economy"] = json.loads(economy.read_text(encoding="utf-8"))
        if args.ai != "off":
            if check("ai_driving", base+["--script", "res://tests/ai_driving_benchmark.gd", "--", "--"+args.ai], "AI DRIVING BENCHMARK: PASS", 900):
                if check("ai_report", [sys.executable, "tests/validate_ai_benchmark_report.py", "--mode", args.ai, "--folder", str(folder / "ai")]):
                    report["observations"]["ai"] = json.loads((folder / "ai/ai_driving_benchmark.json").read_text(encoding="utf-8"))
    report["complete"] = True
    write_report(report, folder)
    print(folder / "dashboard.html")
    return 0 if report["status"] == "passed" else 1


if __name__ == "__main__":
    sys.exit(main())
