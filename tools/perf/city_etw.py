"""Capture a local CityFrameTiming drive with Windows ETW. Requires x64 Python and psutil.

ETL contains system-wide graphics activity. Keep output local, outside the project.
The process counters use the Windows x64 SYSTEM_PROCESS_INFORMATION layout.
"""
import argparse
import csv
import ctypes
import os
from pathlib import Path
import struct
import subprocess
import time
import uuid

import psutil


def main_thread_sample(buffer, pid):
    """Sample the oldest thread. State/reason are snapshots, not a CSwitch trace."""
    status = ctypes.windll.ntdll.NtQuerySystemInformation(5, buffer, len(buffer), None)
    if status:
        raise OSError(f"SystemProcessInformation returned {status:#x}")
    offset = 0
    while True:
        step, count = struct.unpack_from("<II", buffer, offset)
        if struct.unpack_from("<Q", buffer, offset + 80)[0] == pid:
            break
        if not step:
            return None
        offset += step
    if not count:
        return None
    hard = struct.unpack_from("<I", buffer, offset + 16)[0]
    start = offset + 256
    # KernelTime, UserTime, CreateTime, ID, ContextSwitches, ThreadState, WaitReason.
    threads = (struct.unpack_from("<qqq24xQ8xIII", buffer, start + 80 * i) for i in range(count))
    kernel, user, _, tid, switches, state, reason = min(threads, key=lambda row: row[2])
    return hard, tid, kernel + user, switches, state, reason


def drive(godot, project, out, position):
    profile = out / "profile"
    profile.mkdir()
    env = os.environ.copy()
    for key in ("APPDATA", "HOME", "XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME"):
        env[key] = str(profile)
    env["CITY_TIMINGS"] = str(out / "drive.frames")
    args = [godot, "--path", project, "--windowed", "--disable-vsync",
            "--rendering-method", "forward_plus", "--audio-driver", "Dummy",
            "--log-file", out / "drive.log", "--quit-after", "60000",
            "--script", "res://tests/performance/CityFrameTiming.gd"]
    if position:
        args.extend(["--position", position])
    buffer = ctypes.create_string_buffer(16 << 20)
    with (out / "samples.csv").open("w", newline="") as stream:
        writer = csv.writer(stream)
        writer.writerow(("pid epoch_us rss private available faults read_bytes hard tid cpu_100ns "
                         "switches state reason write_bytes writes").split())
        child = subprocess.Popen(args, env=env)
        try:
            proc = psutil.Process(child.pid)
            while child.poll() is None:
                try:
                    memory = proc.memory_info()
                    io = proc.io_counters()
                    thread = main_thread_sample(buffer, child.pid)
                    if thread:
                        writer.writerow([child.pid, time.time_ns() // 1000, memory.rss, memory.private,
                                         psutil.virtual_memory().available, memory.num_page_faults,
                                         io.read_bytes, *thread, io.write_bytes, io.write_count])
                except psutil.NoSuchProcess:
                    break
                time.sleep(.012)
            code = child.wait()
            log = (out / "drive.log").read_text(encoding="utf-8", errors="replace")
            if (code or "ERROR:" in log or log.count("CITY_STAGE ") != 3
                    or not (out / "drive.frames").is_file()):
                raise RuntimeError("Drive failed, see drive.log")
        finally:
            if child.poll() is None:
                child.terminate()
                child.wait()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("godot", type=Path)
    parser.add_argument("project", type=Path, help="Imported project directory")
    parser.add_argument("output", type=Path, help="New directory for this run")
    parser.add_argument("--position", help="Window position in X,Y format")
    args = parser.parse_args()
    if os.name != "nt" or ctypes.sizeof(ctypes.c_void_p) != 8:
        parser.error("Requires Windows x64")
    out = args.output.resolve()
    out.mkdir(parents=True, exist_ok=False)
    providers = out / "providers.txt"
    providers.write_text("Microsoft-Windows-DxgKrnl 0x8008001 5\nMicrosoft-Windows-Kernel-Memory 0x80 4\n",
                         encoding="ascii")
    session = "UNBOUND-" + uuid.uuid4().hex
    subprocess.run(["logman", "start", session, "-pf", providers, "-bs", "256", "-nb", "32", "128",
                    "-o", out / "drive.etl", "-ets"], check=True)
    try:
        drive(args.godot.resolve(), args.project.resolve(), out, args.position)
    finally:
        subprocess.run(["logman", "stop", session, "-ets"], check=True)


if __name__ == "__main__":
    main()
