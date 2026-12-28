"""Compare the two paths at identical angular stations around the target centre."""
import argparse
import csv
import json
import math
from pathlib import Path
from compare_autodrive import write


def sample(folder):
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
        stations = iter([30,45,60,90])
        target = next(stations)
        prev = peak = beta = prev_err = 0.
        for i,r in enumerate(rows):
            x = radius-side*r["x"]
            angle = math.degrees(math.atan2(-r["z"],x))
            err = math.hypot(x,r["z"])-radius
            if angle >= target:
                if not i or angle <= prev:
                    raise ValueError(f"{key}: missing approach to {target} degrees")
                weight = (target-prev)/(angle-prev)
                speed = rows[i-1]["kmh"]*(1-weight)+r["kmh"]*weight
                station_err = prev_err*(1-weight)+err*weight
                station_beta = rows[i-1]["beta"]*(1-weight)+r["beta"]*weight
                result[key,target] = dict(kmh=speed,time_s=(i+weight)/60,err_m=station_err,
                                          peak_m=max(peak,abs(station_err)),
                                          beta_deg=max(beta,abs(station_beta)))
                target = next(stations,None)
                if target is None:
                    break
            peak = max(peak,abs(err))
            beta = max(beta,abs(r["beta"]))
            prev,prev_err = angle,err
        if target is not None:
            raise ValueError(f"{key} did not reach {target} degrees")
    return cases,result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("before",type=Path)
    parser.add_argument("after",type=Path)
    parser.add_argument("--archive", action="store_true",
                        help="Compare identical commands recorded across source revisions")
    args = parser.parse_args()
    a,old = sample(args.before)
    b,new = sample(args.after)
    if args.archive:
        if args.before.resolve() == args.after.resolve() or not a or a != b:
            raise ValueError("Use distinct archives with identical --circles commands")
    elif not all(c.pop("previous",False) for c in a) or a!=b or not a:
        raise ValueError("Use matching --circles runs, --previous first")
    rows = []
    for (name,angle),r in new.items():
        p = old[name,angle]
        rows.append(dict(case=name,deg=angle,delta_kmh=round(r["kmh"]-p["kmh"],3),
                         **{prefix+k:round(v,4) for prefix,item in [("old_",p),("new_",r)]
                            for k,v in item.items()}))
    write(args.after/"stations.csv", rows)


if __name__=="__main__":
    main()
