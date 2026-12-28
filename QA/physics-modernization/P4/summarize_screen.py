"""Print and save the complete short desktop screening run (not phone/production FPS)."""
import argparse,json,math,statistics
from pathlib import Path
from generate import HERE,BASE
def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--start",required=True)
    parser.add_argument("--output",type=Path,required=True)
    args=parser.parse_args()
    if args.output.exists() or args.output.resolve().parent!=HERE: raise SystemExit("output must be new filename in P4")
    rows=[]
    for p in sorted((HERE/"runs").glob("*/receipt.json")):
        r=json.loads(p.read_bytes())
        if r["id"]>=args.start:
            rows.append((r,p.parent))
    valid=[r for r,_ in rows if r["mode"]=="validate"]
    for r,_ in rows:
        if r["git"]!=BASE or r["physical_android"]: raise SystemExit("wrong platform/commit")
    abba=[]
    for n in (1,3,10,25):
        rs=[(r,p) for r,p in rows if r["mode"]!="validate" and r["population"]==n and r["summary"]["headless"] and not r["summary"]["diagnostic_only"]]
        if len(rs)!=4 or [r["mode"] for r,_ in rs]!=["stock","sleep","sleep","stock"]: raise ValueError(f"{n}: expected 1 complete ABBA block")
        if any(not r["functional"] or r["exit"] or r["engine_errors"] for r,p in rs): raise ValueError("unsuccessful timed run")
        dat=[]
        for r,p in rs:
            raw=json.loads((p/"raw.json").read_bytes())
            assert raw["warm_s"]==6 and 2.98<raw["wall_s"]<3.12 and raw["physics_hz"]==60
            assert raw["asleep_at_end"]==(0 if r["mode"]=="stock" else n-1)
            assert raw["active_end_mps"]>0.1
            sampled=r["summary"]["sampled_engine_physics_ms_NOT_trace"]
            dat.append(dict(id=r["id"],mode=r["mode"],active_end_m=raw["active_end_m"],active_end_mps=raw["active_end_mps"],ticks=raw["physics_ticks"],measured_s=raw["wall_s"],cpu_core_equivalents=r["logical_core_equivalents"],physics_monitor_p50_ms=sampled["p50"],physics_monitor_p95_ms=sampled["p95"],physics_monitor_p99_ms=sampled["p99"],asleep=raw["asleep_at_end"]))
        def med(mode,key): return statistics.median(x[key] for x in dat if x["mode"]==mode)
        coarse_cpu=tuple(med(m,"cpu_core_equivalents") for m in ("stock","sleep"))
        abba.append(dict(n=n,runs=dat,median_process_core_eq_stock_sleep=coarse_cpu,delta_core_eq=coarse_cpu[1]-coarse_cpu[0],median_monitor_p95_ms_stock_sleep=[med(m,"physics_monitor_p95_ms") for m in ("stock","sleep")]))
    diag=[]
    for r,p in rows:
        if r.get("summary",{}).get("diagnostic_only"):
            raw=json.loads((p/"raw.json").read_bytes())
            c=raw["diagnostic_counters_ray_count_ray_wall_us_substeps_probes"]
            diag.append(dict(id=r["id"],population=r["population"],mode=r["mode"],measured_s=raw["wall_s"],ticks=raw["physics_ticks"],ray_calls=c[0],sum_ray_wrapper_us=c[1],tire_substeps=c[2],wheel_probes=c[3],ray_calls_per_s=r["summary"]["measured_ray_calls_per_s"],asleep_at_end=raw["asleep_at_end"]))
    out=dict(commit=BASE,os="Windows DS-PC",engine="Godot 4.8/Jolt",physical_android=False,rendered=False,fps=None,gpu_ms=None,in_game_gain=None,notes="One exploratory headless ABBA per population; 6 s warm-up + 3 s, fixed cap, not fixed timestep. Process CPU is kernel+user CPU divided by sampled elapsed time. Percentiles use Godot coarse sampled physics monitor; not per-tick timings. No claim for Riverside, smartphone or frame rate.",validation=valid,abba=abba,diagnostic_counts_only=diag)
    args.output.write_bytes(json.dumps(out,indent=2,ensure_ascii=False).encode())
    for d in abba: print(d["n"],d["median_process_core_eq_stock_sleep"],d["median_monitor_p95_ms_stock_sleep"])
    print("DIAG",diag)
if __name__=="__main__": main()
