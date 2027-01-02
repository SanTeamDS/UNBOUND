"""Summarize CityFrameTiming CSVs without synchronizing with the renderer."""

import argparse
import csv
import math
import sys
from pathlib import Path


def percentile(ordered, fraction):
    return ordered[math.ceil(len(ordered) * fraction) - 1]


def summarize(path):
    with path.open(encoding="utf-8-sig", newline="") as stream:
        reader = csv.DictReader(stream)
        counters = [key for key in reader.fieldnames if key.startswith("RENDERING_INFO_PIPELINE_COMPILATIONS_")]
        frames = [{k: int(v) for k, v in row.items()} for row in reader]
    if not frames or frames[-1]["stage"] != 3:
        raise ValueError(f"{path}: incomplete drive")
    for stage in range(3):
        indices = [i for i in range(1, len(frames))
                   if frames[i]["physics_tick"] > 90 and frames[i]["stage"] == stage]
        if len(indices) < 12:
            raise ValueError(f"{path}: missing lap {stage + 1}")
        durations = [frames[i]["process_us"] - frames[i - 1]["process_us"] for i in indices]
        ordered = sorted(durations)
        peak_index = indices[durations.index(ordered[-1])]
        peak = frames[peak_index]
        previous = frames[peak_index - 1]
        # A skipped draw can leave stale signal timestamps. Only split a host
        # interval when both signals actually belong to that interval.
        marks = (previous["process_us"], peak["previous_pre_draw_us"],
                 peak["previous_post_draw_us"], peak["process_us"])
        valid = marks[0] <= marks[1] < marks[2] <= marks[3]
        window = [frames[i] for i in indices[:12]]
        first = frames[indices[0] - 1]
        if not any(row["gpu_us"] for row in window):
            raise ValueError(f"{path}: missing GPU timings, use a rendered run")
        # Host transition and delayed main viewport samples are separate.
        yield {
            "run": path.stem, "lap": stage + 1, "frames": len(indices),
            "fps": round(len(indices) * 1_000_000 / sum(durations), 2),
            "p95_ms": percentile(ordered, .95) / 1000,
            "p99_ms": percentile(ordered, .99) / 1000,
            "max_ms": ordered[-1] / 1000,
            "over_60hz": sum(x * 60 > 1_000_000 for x in durations),
            "over_30hz": sum(x * 30 > 1_000_000 for x in durations),
            "first_ms": durations[0] / 1000, "second_ms": durations[1] / 1000,
            "draw_peak2_ms": max(r["previous_post_draw_us"] - r["previous_pre_draw_us"]
                                 for r in window[:2]) / 1000,
            "gpu_peak12_ms": max(r["gpu_us"] for r in window) / 1000,
            "render_cpu_peak12_ms": max(r["render_cpu_us"] for r in window) / 1000,
            **{key + "_mean": round(sum(frames[i][key] for i in indices) / len(indices), 2)
               if key in first else "" for key in ("calls", "triangles", "shadow_calls", "shadow_triangles")},
            **{key.split("COMPILATIONS_")[-1].lower() + "_12": window[-1][key] - first[key]
               for key in counters},
            "gpu_mean_ms": round(sum(frames[i]["gpu_us"] for i in indices) / len(indices) / 1000, 3),
            "max_tick": peak["physics_tick"],
            "max_before_draw_ms": (marks[1] - marks[0]) / 1000 if valid else "",
            "max_in_draw_ms": (marks[2] - marks[1]) / 1000 if valid else "",
            "max_after_draw_ms": (marks[3] - marks[2]) / 1000 if valid else "",
            "max_compilation_delta": sum(peak[k] - previous[k] for k in counters) if counters else "",
        }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("files", nargs="+", type=Path)
    rows = [row for file in parser.parse_args().files for row in summarize(file)]
    writer = csv.DictWriter(sys.stdout, fieldnames=rows[0].keys(), lineterminator="\n")
    writer.writeheader()
    writer.writerows(rows)
