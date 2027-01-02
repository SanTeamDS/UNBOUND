"""Run UNBOUND smoke or Tomsk checks in isolated Godot profiles (Python 3.10+)."""
import argparse
import os
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
FIXTURE = ROOT / "docs/tomsk-t22-world-framework/query-fixtures.json"
CORE = (
    "migration/character_smoke",
    "migration/WorldIntegrationTest",
    "integration/DrivingLabTest",
    "integration/ComponentContracts",
    "integration/DriveGesturesTest",
    "integration/SettingsAssistProfileTest",
    "physics/profile_shift",
    "integration/RootRealSeatAudit",
    "integration/NativeCabinR4WorldAudit",
)
TOMSK = (
    "integration/TomskT22ZonesTest",
    "integration/TomskT23WalkTest",
    "integration/TomskT22T23JoinTest",
)
SUITES = {"core": CORE, "tomsk": TOMSK, "both": CORE + TOMSK}


def run(engine: str, scenario: str, profile: Path) -> bool:
    env = os.environ.copy()
    profile.mkdir()
    for key in ("HOME", "USERPROFILE", "APPDATA", "LOCALAPPDATA",
                "XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME"):
        env[key] = str(profile)
    cmd = [engine, "--headless", "--path", str(ROOT / "godot")]
    if scenario == "import":
        cmd += ["--import"]
    else:
        cmd += ["--fixed-fps", "60", "--script", f"res://tests/{scenario}.gd"]
        if scenario == TOMSK[0]:
            cmd += ["--", "--tomsk-t22-zones", f"--fixture={FIXTURE.as_posix()}"]
    print(f"Running {scenario}", flush=True)
    result = subprocess.run(cmd, env=env, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, timeout=600)
    log = result.stdout.decode("utf-8", "replace")
    failed = result.returncode or any(
        line.lstrip().startswith(("ERROR:", "SCRIPT ERROR:")) for line in log.splitlines()
    )
    if failed:
        print(log)
    print(f"{'FAIL' if failed else 'PASS'} {scenario} (exit {result.returncode})")
    return not failed


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot", help="Godot 4.8 console executable")
    parser.add_argument("--suite", choices=SUITES, default="core")
    parser.add_argument("--import-project", action="store_true", help="Import assets first")
    args = parser.parse_args()
    tests = SUITES[args.suite]
    with tempfile.TemporaryDirectory(prefix="unbound-qa-") as directory:
        base = Path(directory)
        if args.import_project and not run(args.godot, "import", base / "import"):
            return 1
        failures = [test for test in tests
                    if not run(args.godot, test, base / Path(test).name)]
    print(f"Passed {len(tests) - len(failures)}/{len(tests)}", *failures)
    return int(bool(failures))


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, subprocess.TimeoutExpired) as error:
        sys.exit(str(error))
