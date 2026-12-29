"""Run Godot 4.8 Windows memory gate. Requires psutil and an imported project."""
import argparse
import csv
import os
from pathlib import Path
import re
import subprocess
import time

import psutil


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("console", type=Path, help="Godot *_console.exe")
    parser.add_argument("project", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--gpu", action="store_true")
    parser.add_argument("--short", action="store_true")
    args = parser.parse_args()
    out = args.output.resolve()
    home = out / "home"
    home.mkdir(parents=True, exist_ok=True)
    env = os.environ.copy()
    for key in ("APPDATA", "HOME", "XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME"):
        env[key] = str(home)
    display = ["--windowed", "--disable-vsync", "--rendering-method", "forward_plus",
               "--audio-driver", "Dummy"] if args.gpu else ["--headless"]
    cmd = [args.console.resolve(), *display, "--verbose", "--path", args.project.resolve(),
           "--fixed-fps", "30", "--script", "res://tests/integration/MemoryCycleTest.gd",
           "--", "--drive-memory"]
    if not args.short:
        cmd.append("--long-memory")
    log = out / "godot.log"
    with log.open("wb") as stream, (out / "memory.csv").open("w", newline="") as file:
        writer = csv.writer(file)
        writer.writerow(["pid", "seconds", "rss", "private"])
        with subprocess.Popen(cmd, env=env, stdout=stream, stderr=subprocess.STDOUT) as wrapper:
            parent = psutil.Process(wrapper.pid)
            engine = None
            while wrapper.poll() is None:
                try:
                    if engine is None:
                        engine = next(iter(parent.children()), None)
                    if engine is not None:
                        elapsed = time.time() - engine.create_time()
                        mem = engine.memory_info()
                        writer.writerow([engine.pid, round(elapsed, 3), mem.rss, mem.private])
                        file.flush()
                        if elapsed > 1200:
                            engine.kill()
                            raise TimeoutError("Memory test exceeded 20 minutes")
                except psutil.NoSuchProcess:
                    break
                time.sleep(0.5)
    text = log.read_text(encoding="utf-8", errors="replace")
    pids = set(re.findall(r"^MEM .*?pid=(\d+)", text, re.M))
    if not engine or pids != {str(engine.pid)}:
        raise SystemExit("Engine PID mismatch, discard RSS")
    errors = re.findall(r"^.*(?:ERROR:|ObjectDB instances|Leaked instance:|RID allocations|Resource still in use).*$", text, re.M)
    if wrapper.returncode or "MEMORY_END failures=0" not in text or errors:
        raise SystemExit(f"Memory test failed, see {log}\n" + "\n".join(errors[:8]))
    print(f"PASS PID {engine.pid}, see {out}")


if __name__ == "__main__":
    main()
