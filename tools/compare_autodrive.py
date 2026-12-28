"""Compare two normal_autodrive runs. Never combine unmatched command schedules."""
import argparse
import csv
import json
import statistics
from pathlib import Path
from normal_autodrive import clips


def load(path):
    cases = json.loads((path/"cases.json").read_text())
    with (path/"summary.csv").open() as f:
        summary = {r.pop("case"): {k:float(v) for k,v in r.items()} for r in csv.DictReader(f)}
    return cases, summary


def write(path, rows):
    with path.open("w", newline="") as f:
        out = csv.DictWriter(f, fieldnames=rows[0])
        out.writeheader()
        out.writerows(rows)


def live_report(path, live):
    rows = []
    with (path/"ticks.csv").open() as f:
        ticks = [r for r in csv.DictReader(f) if r["case"].startswith("live_")]
    for stamp,start,end,_ in clips(live):
        with (live/f"20261229_{stamp}.csv").open(encoding="utf-8-sig") as f:
            src = [r for r in csv.DictReader(f) if start <= float(r["time_s"]) < end]
        sim = [r for r in ticks if r["case"]=="live_"+stamp][3::4]
        if len(src) != len(sim):
            raise ValueError(f"Missing replay {stamp}")
        # Non-overlapping windows expose drift in open-loop reconstructions.
        for i in range(0,len(src),45):
            a,b = src[i:i+45],sim[i:i+45]
            def mae(left,right,scale=1):
                return round(statistics.mean(abs(float(x[left])-scale*float(y[right]))
                                             for x,y in zip(a,b)),3)
            rows.append(dict(clip=stamp,start=a[0]["time_s"],end=a[-1]["time_s"],
                live_kmh=a[-1]["speed_kmh"],sim_kmh=b[-1]["kmh"],
                speed_mae=mae("speed_kmh","kmh"),rack_mae=mae("steering_deg","rack"),
                gear_mismatch=sum(int(x["gear"])!=int(y["gear"]) for x,y in zip(a,b)),
                tcs_mae=mae("tcs_active","tcs"),esc_mae_pct=mae("esc_cut_pct","esc",100)))
    write(path/"live_windows.csv",rows)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("before",type=Path)
    parser.add_argument("after",type=Path)
    parser.add_argument("--live",type=Path)
    args=parser.parse_args()
    a,old=load(args.before)
    b,new=load(args.after)
    def revisions(items):
        return {(c.pop("baseline"), c.pop("previous",False), c.pop("pre_lift",False)) for c in items}
    old_revision = revisions(a)
    if len(old_revision)!=1 or sum(next(iter(old_revision)))!=1 or revisions(b)!={(False,False,False)}:
        raise ValueError("Expected --baseline, --previous or --pre-lift first, then current")
    if a!=b or old.keys()!=new.keys() or set(old)!={c["id"] for c in a}:
        raise ValueError("Unmatched cases")
    if args.live:
        for folder in (args.before,args.after):
            live_report(folder,args.live)
    rows=[]
    failures=[]
    for name,r in new.items():
        prev=old[name]
        diff={k:round(r[k]-prev[k],4) for k in r}
        rows.append(dict(case=name,**diff))
        if r["use"]>1.001 or abs(diff["entry"])>.01 or r["airborne"]>prev["airborne"]:
            failures.append(name+" contact or entry")
        if name.startswith("live_"):
            continue
        if name.startswith(("lift_hot_", "lift_fresh_", "lift_worn_")):
            if r["beta"]>7 or r["tcs"] or r["esc_loss"] or r["opposed"]:
                failures.append(name+" lift-off slide or unexpected assistance")
        elif "_auto_" not in name:
            if r!=prev:
                failures.append(name+" changed explicit profile")
            continue
        if r["beta"]>prev["beta"]+1 or r["exit"]<prev["exit"]-1:
            failures.append(name+" increased slide or speed loss")
        mirror=name.removesuffix("_1")+"_-1"
        if name.endswith("_1") and mirror in new and (abs(r["exit"]-new[mirror]["exit"])>.1
                or abs(r["yaw"]+new[mirror]["yaw"])>.5):
            failures.append(name+" left/right mismatch")
    write(args.after/"delta.csv",rows)
    print(len(rows),"matched scenarios;",len(failures),"review flags")
    if failures:
        raise SystemExit("\n".join(failures))


if __name__=="__main__":
    main()
