from __future__ import annotations

import collections
import csv
import json
import math
import statistics
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RESEARCH = ROOT / "build" / "tomsk_relief_research"
GRADE = ROOT / "build" / "tomsk_t6_roads_water" / "grade-extremes.json"


def percentile(values, fraction):
    a = sorted(values)
    i = (len(a) - 1) * fraction
    lo, hi = math.floor(i), math.ceil(i)
    return a[lo] + (a[hi] - a[lo]) * (i - lo)


def candidate(row):
    # Diagnostic only: a smooth one-sided blend when T2 exceeds GEDTM.
    # No measured canopy or ATL08 target is used to calculate the candidate.
    d = row["T2"] - row["GEDTM30"]
    t = max(0.0, min(1.0, (d - 4.0) / 8.0))
    return row["T2"] - d * t * t * (3.0 - 2.0 * t)


def metrics(rows, predict):
    errors = [predict(row) - row["H_egm2008"] for row in rows]
    absolute = list(map(abs, errors))
    return {
        "n": len(errors),
        "median_abs_m": statistics.median(absolute),
        "mean_abs_m": statistics.mean(absolute),
        "rmse_m": math.sqrt(statistics.mean(e * e for e in errors)),
        "p95_abs_m": percentile(absolute, 0.95),
        "max_abs_m": max(absolute),
    }


def compare(rows):
    return {
        "T2": metrics(rows, lambda r: r["T2"]),
        "GEDTM30": metrics(rows, lambda r: r["GEDTM30"]),
        "blend_diagnostic": metrics(rows, candidate),
        "changed_points": sum(abs(candidate(r) - r["T2"]) > 1e-6 for r in rows),
        "worsened_points_gt_1mm": sum(
            abs(candidate(r) - r["H_egm2008"])
            > abs(r["T2"] - r["H_egm2008"]) + 0.001 for r in rows
        ),
    }


def local_radius_diagnostic():
    """Trial taper on saved QA grid: do not use it as a terrain patch."""
    local = json.loads((GRADE.parent / "outlier-area.json").read_text(encoding="utf-8"))
    center, baseline, dtm = local["center_xz"], local["t2_y"], local["gedtm_y"]
    corrected, deltas, affected = [], [], set()
    for i, xz in enumerate(local["xz"]):
        distance = math.dist(center, xz)
        t = max(0.0, min(1.0, (baseline[i] - dtm[i] - 4.0) / 8.0))
        s = max(0.0, min(1.0, (100.0 - distance) / 50.0))
        delta = (baseline[i] - dtm[i]) * t*t*(3-2*t) * s*s*(3-2*s)
        corrected.append(baseline[i] - delta)
        if abs(delta) > 1e-6:
            affected.add(i)
            deltas.append(delta)
    pairs = []
    width = local["shape"][1]
    for i in range(len(baseline)):
        for j in (i+1 if i % width < width-1 else -1, i+width if i+width < len(baseline) else -1):
            if j >= 0 and (i in affected or j in affected):
                pairs.append((i, j))
    before = [100 * abs(baseline[i] - baseline[j]) / math.dist(local["xz"][i], local["xz"][j]) for i, j in pairs]
    after = [100 * abs(corrected[i] - corrected[j]) / math.dist(local["xz"][i], local["xz"][j]) for i, j in pairs]
    diffs = [abs(local["solid_y"][i] - baseline[i]) for i in sorted(affected)]
    return {
        "status": "reject_trial_not_safe_to_integrate",
        "center_xz": center,
        "outer_radius_m": 100,
        "core_radius_m": 50,
        "affected_grid_nodes": len(affected),
        "max_candidate_lowering_m": max(deltas),
        "mean_candidate_lowering_m": statistics.mean(deltas),
        "max_abs_T3_minus_T2_affected_m": max(diffs),
        "affected_T3_minus_T2_gt0p1m": sum(d > 0.1 for d in diffs),
        "affected_T3_minus_T2_gt1m": sum(d > 1.0 for d in diffs),
        "edge_pairs": len(pairs),
        "max_base_grid_edge_grade_pct": max(before),
        "max_trial_grid_edge_grade_pct": max(after),
        "max_increase_percentage_points": max(b-a for a,b in zip(before, after)),
        "pairs_increase_gt5pp": sum(b-a > 5 for a,b in zip(before, after)),
        "note": "The simple radial mask increases gradients and touches areas where live T3 already differs from dry T2. Any further candidate requires actual T3 coastal/land masking and slope validation, not extrapolation from two laser segments.",
    }


def main():
    with (RESEARCH / "checkpoints.csv").open(encoding="utf-8", newline="") as fp:
        rows = list(csv.DictReader(fp))
    for row in rows:
        for field in ("T2", "GEDTM30", "H_egm2008", "canopy"):
            row[field] = float(row[field])
    grades = json.loads(GRADE.read_text(encoding="utf-8"))
    major = [
        r for r in grades
        if r["class_motor_public"]
        and r["highway"] in {"primary", "secondary", "secondary_link", "tertiary"}
    ]
    assert len({r["edge"] for r in grades}) == len(grades)
    veg = [r for r in rows if 5 <= r["canopy"] < 100]
    remaining = [r for r in rows if not 5 <= r["canopy"] < 100]
    tracks = sorted({r["file"][21:25] for r in rows})
    result = {
        "status": "diagnostic_only_no_runtime_changes",
        "note": "The existing 94 ATL08 points are a sparse, previously inspected dataset; the blend is exploratory, not a new independent holdout or surveyed road profile.",
        "sample": compare(rows),
        "local_radial_trial": local_radius_diagnostic(),
        "vegetated_canopy_ge5": compare(veg),
        "others_including_unknown_canopy": compare(remaining),
        "by_track": {t: compare([r for r in rows if r["file"][21:25] == t]) for t in tracks},
        "road_review": {
            "unique_edges": len(grades),
            "by_kind": dict(collections.Counter(r["kind"] for r in grades)),
            "by_highway": dict(collections.Counter(r["highway"] for r in grades)),
            "flags": dict(collections.Counter(f for r in grades for f in r["state_flags"])),
            "public_motor": sum(r["class_motor_public"] for r in grades),
            "nearest_altimetry_within_m": {
                str(d): sum(bool(r["grade_nearest_lidar"]) and r["grade_nearest_lidar"][0]["distance_m"] <= d for r in grades)
                for d in (75, 150, 300)
            },
            "major_candidates": [{
                "edge": r["edge"], "way": r["way"], "name": r["tags"].get("name"),
                "highway": r["highway"], "xz": r["steepest_segment_xz"],
                "lonlat": r["steepest_segment_lonlat"],
                "t2_grade_pct": r["t2_grade_segment_pct"],
                "gedtm_grade_pct": r["gedtm_grade_same_segment_pct"],
                "nearest_altimetry_m": r["grade_nearest_lidar"][0]["distance_m"] if r["grade_nearest_lidar"] else None,
                "flags": r["state_flags"],
            } for r in sorted(major, key=lambda a: abs(a["t2_grade_segment_pct"] or 0), reverse=True)],
        },
    }
    print(json.dumps(result, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()

