"""Compare the two paths at identical angular stations around the target centre."""
import argparse
import csv
import json
import math
from pathlib import Path
from compare_autodrive import write


def sample(folder, extended=False):
    cases = json.loads((folder/"cases.json").read_text())
    data = {c["id"]: [] for c in cases}
    with (folder/"ticks.csv").open() as f:
        for row in csv.DictReader(f):
            data[row.pop("case")].append({k:float(v) for k,v in row.items()})
    result = {}
    for c in cases:
        key = c["id"]
        radius = c["radius"]
        side = c["commands"][0][0]
        rows = data[key]
        if len(rows) != len(c["commands"]) or any(r["tick"]!=i or r["contacts"]!=4 or
                r["force_use"]>1.001 or not all(map(math.isfinite,r.values())) for i,r in enumerate(rows)):
            raise ValueError(key)
        stations = iter([30,45,60,90] + (list(range(105,181,15)) if extended else []))
        points = {}
        target = next(stations)
        prev = peak = outward = inward = beta = prev_err = 0.
        for i,r in enumerate(rows):
            x = radius-side*r["x"]
            angle = math.degrees(math.atan2(-r["z"],x))
            if angle < prev - 180:
                angle += 360
            err = math.hypot(x,r["z"])-radius
            if angle >= target:
                if not i or angle <= prev:
                    raise ValueError(f"{key}: missing approach to {target} degrees")
                weight = (target-prev)/(angle-prev)
                speed = rows[i-1]["kmh"]*(1-weight)+r["kmh"]*weight
                station_err = prev_err*(1-weight)+err*weight
                station_beta = rows[i-1]["beta"]*(1-weight)+r["beta"]*weight
                # Fit the travelled arc through entry, halfway and exit.
                # This also detects a wide path that crosses the target at exit.
                points[target] = tuple(rows[i-1][k]*(1-weight)+r[k]*weight for k in ("x", "z"))
                result[key,target] = dict(kmh=speed,time_s=(i+weight)/60,err_m=station_err,
                                          peak_m=max(peak,abs(station_err)),
                                          outward_m=max(outward,station_err),
                                          inward_m=max(inward,-station_err),
                                          beta_deg=max(beta,abs(station_beta)))
                if target == 90:
                    mid, end = points[45], points[90]
                    cross = abs(mid[0]*end[1]-mid[1]*end[0])
                    if cross < 1e-6:
                        raise ValueError(f"{key}: degenerate arc")
                    result[key,target]["fit_radius_m"] = (
                        math.hypot(*mid)*math.hypot(*end)*math.dist(mid,end)/(2*cross))
                target = next(stations,None)
                if target is None:
                    break
            peak = max(peak,abs(err))
            outward = max(outward,err)
            inward = max(inward,-err)
            beta = max(beta,abs(r["beta"]))
            prev,prev_err = angle,err
        if target is not None and target <= 90:
            raise ValueError(f"{key} did not reach {target} degrees")
    return cases,result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("before",type=Path)
    parser.add_argument("after",type=Path)
    parser.add_argument("--archive", action="store_true",
                        help="Compare identical commands recorded across source revisions")
    parser.add_argument("--guard", action="store_true",
                        help="Reject slower exits or greater outward deviation at matched stations")
    parser.add_argument("--extended", action="store_true",
                        help="Also check every 15 degrees up to 180 reached by the baseline")
    args = parser.parse_args()
    a,old = sample(args.before, args.extended)
    b,new = sample(args.after, args.extended)
    if args.archive:
        if args.before.resolve() == args.after.resolve() or not a or a != b:
            raise ValueError("Use distinct archives with identical --circles commands")
    elif not all(c.pop("previous",False) for c in a) or a!=b or not a:
        raise ValueError("Use matching --circles runs, --previous first")
    rows = []
    for (name,angle),p in old.items():
        if (name,angle) not in new:
            raise ValueError(f"{name}: no longer reaches {angle} degrees")
        r = new[name,angle]
        row = dict(case=name,deg=angle,delta_kmh=round(r["kmh"]-p["kmh"],3))
        for prefix, item in [("old_",p),("new_",r)]:
            row.update({prefix+k:round(v,4) for k,v in item.items()})
            row.setdefault(prefix+"fit_radius_m", "")
        rows.append(row)
    write(args.after/"stations.csv", rows)
    if args.guard:
        failures = []
        for key, baseline in old.items():
            current = new[key]
            # Compare outward excursions, not the absolute value of a tighter line.
            if (current["kmh"] < baseline["kmh"] - .01 or
                    current["time_s"] > baseline["time_s"] + 1/60 or
                    max(0., current["err_m"]) > max(0., baseline["err_m"]) + .01 or
                    current["outward_m"] > baseline["outward_m"] + .01):
                failures.append(key)
        if failures:
            raise ValueError(f"Regression at {failures}, see {args.after/'stations.csv'}")
        print(f"Speed, time and outward deviation passed at {len(rows)} stations")


if __name__=="__main__":
    main()
