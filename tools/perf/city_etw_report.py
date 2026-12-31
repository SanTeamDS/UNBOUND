"""Report ETW queue gaps, process faults and thread samples for slow CityFrameTiming frames.

Run on the directory produced by city_etw.py. Needs Windows Performance Toolkit
(xperf) and NumPy. QueuePacket lifetimes include queued time, not just GPU work.
"""
import argparse
from datetime import datetime, timezone
from pathlib import Path
import re
import subprocess

import numpy as np


def packets(trace, pid):
    stats = subprocess.check_output(["xperf", "-i", trace, "-a", "tracestats"]).decode(errors="replace")
    if not re.search(r"Total # Lost Events\s*:\s*0\b", stats) or re.search(r"Lost (Events|Buffers)\s*:\s*[1-9]", stats):
        raise ValueError("Missing or incomplete ETW statistics")
    start = re.search(r"Start time \(UTC\)\s*:\s*(\S+)", stats)[1]
    utc = datetime.strptime(start[:26], "%Y/%m/%d:%H:%M:%S.%f").replace(tzinfo=timezone.utc)
    epoch = round(utc.timestamp() * 1e6)
    pending = {}
    intervals = []
    presents = []
    with subprocess.Popen(["xperf", "-i", trace, "-a", "dumper"], stdout=subprocess.PIPE) as dump:
        for line in dump.stdout:
            if b"/QueuePacket/win:" not in line and b"/Present/win:Info" not in line:
                continue
            fields = line.split(b",")
            if len(fields) < 10 or not fields[1].strip().isdigit():
                continue
            t = epoch + int(fields[1])
            context = fields[9].strip()
            # Completions can be reported by the kernel on a different PID.
            if fields[0].endswith(b":Stop"):
                key = context, fields[14].strip()
                if key in pending:
                    intervals.append((pending.pop(key), t))
                continue
            if int(fields[2].split(b"(")[-1].strip(b" )")) != pid:
                continue
            if b"/Present/" in fields[0]:
                presents.append(t)
            elif fields[0].endswith(b":Start"):
                # Standard and synchronization packets have different payloads.
                pointer = fields[17 if len(fields) > 17 else 15].strip()
                pending[context, pointer] = t
        if dump.wait():
            raise RuntimeError("xperf dump failed")
    if not intervals or not presents:
        raise ValueError("Missing DxgKrnl QueuePacket or Present data")
    return np.array(sorted(intervals)), np.array(sorted(presents)), len(pending)


def report(folder, frames, samples, anchors, intervals, presents):
    ticks = anchors[:, [0, 2]].mean(axis=1)
    delta = anchors[:, 1] - ticks
    if abs(delta[1] - delta[0]) > 2000 or np.max(anchors[:, 2] - anchors[:, 0]) > 1000:
        raise ValueError("Clock mismatch, repeat trace")
    times = frames[:, 0] + np.interp(frames[:, 0], ticks, delta)
    elapsed = np.diff(frames[:, 0]) / 1000
    valid = np.flatnonzero((frames[1:, 4] > 90) & (frames[1:, 1] < 3))
    if not len(valid) or frames[-1, 1] != 3:
        raise ValueError("Incomplete route")
    print(folder, "frames", len(valid), "FPS", round(1000 / elapsed[valid].mean(), 2),
          "p95/p99/max ms", np.percentile(elapsed[valid], [95, 99, 100]))
    # Older captures have only read counters. I/O includes cached file access.
    has_writes = samples.shape[1] >= 15
    drive = samples[(samples[:, 1] > times[valid[0] + 1]) & (samples[:, 1] < times[valid[-1] + 1])]
    if len(drive) < 2:
        raise ValueError("Insufficient process samples")
    print("hard faults", np.ptp(drive[:, 7]), "read bytes", np.ptp(drive[:, 6]),
          "write bytes", np.ptp(drive[:, 13]) if has_writes else "-")
    print("frame tick stage ms max_gap_ms presents hard_fault_delta read_bytes write_bytes main_state/reason")
    # Use the running maximum so packets submitted before this frame count too.
    ends = np.maximum.accumulate(intervals[:, 1])
    for i in valid[np.argsort(elapsed[valid])[::-1][:10]]:
        start, stop = times[i:i + 2]
        lo, hi = np.searchsorted(intervals[:, 0], [start, stop])
        before = ends[lo - 1] if lo else start
        previous = np.r_[before, ends[lo:hi]]
        gaps = np.r_[intervals[lo:hi, 0], stop] - np.maximum(previous, start)
        j, k = np.searchsorted(samples[:, 1], [start, stop])
        if not j or k >= len(samples):
            raise ValueError("Process samples do not cover the drive")
        faults = samples[k, 7] - samples[j - 1, 7]
        count = np.diff(np.searchsorted(presents, [start, stop]))[0]
        io = samples[k] - samples[j - 1]
        print(i, int(frames[i, 4]), int(frames[i, 1]), elapsed[i], round(max(0, gaps.max()) / 1000, 3),
              count, faults, io[6], io[13] if has_writes else "-", samples[j:k, 11:13].tolist())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    folder = parser.parse_args().folder
    log = (folder / "drive.log").read_text(encoding="utf-8")
    anchors = np.array(re.findall(r"CITY_CLOCK (\d+) (\d+) (\d+) (\d+)", log), dtype=np.int64)
    samples = np.loadtxt(folder / "samples.csv", dtype=np.int64, delimiter=",", skiprows=1)
    frames = np.loadtxt(folder / "drive.frames", delimiter=",", skiprows=1)
    if anchors.shape != (2, 4) or not np.all(anchors[:, 3] == samples[0, 0]):
        raise ValueError("Missing or mismatched process clock anchors")
    intervals, presents, missing = packets(folder / "drive.etl", samples[0, 0])
    print("Matched packets", len(intervals), "unmatched starts", missing)
    report(folder, frames, samples, anchors, intervals, presents)


if __name__ == "__main__":
    main()
