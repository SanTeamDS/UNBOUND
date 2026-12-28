"""Summarize measured durations only. Never converts counts or headless data to FPS."""
import argparse, json, math, sys
from pathlib import Path
from statistics import median

def pct(values, p):
    s=sorted(values)
    if not s: return None
    t=(len(s)-1)*p; i=int(t); f=t-i
    return s[i]*(1-f)+s[min(i+1,len(s)-1)]*f

def stats(data):
    if not isinstance(data,list) or any(isinstance(v,bool) or not isinstance(v,(float,int)) or not math.isfinite(v) or v<0 for v in data):
        raise ValueError("not a finite nonnegative sample vector")
    return {"n":len(data),"p50":pct(data,.50),"p95":pct(data,.95),"p99":pct(data,.99)}

def analyze(row):
    if row["schema"]!=1 or row["mode"] not in ("stock","sleep") or row["count"] not in (1,3,10,25):
        raise ValueError("invalid run metadata")
    n=row["frames"]; dt=row["wall_s"]
    if n!=len(row["wall_ms"]) or n<2 or dt<=0 or row["physics_ticks"]<=0 or row["physics_hz"]!=60: raise ValueError("invalid sample window")
    if abs(sum(row["wall_ms"])-dt*1000)>max(1.0,dt*.05): raise ValueError("wall-clock array does not cover measurement interval")
    headless = row["headless"]
    instrumented = row["diagnostic_counters_ray_count_ray_wall_us_substeps_probes"] is not None
    out={"id":row["id"],"os":row["os"],"engine":row["engine"],"count":row["count"],"mode":row["mode"],"headless":headless,"diagnostic_only":instrumented,"physics_Hz_observed":row["physics_ticks"]/dt,"asleep_at_end":row["asleep_at_end"]}
    out["app_frame_interval_ms"] = None if headless else stats(row["wall_ms"])
    out["mean_application_frames_per_s"] = None if headless else n/dt
    out["viewport_gpu_ms"] = None if headless else stats(row["viewport_gpu_ms"])
    out["viewport_render_cpu_ms"] = None if headless else stats(row["viewport_render_cpu_ms"])
    out["sampled_engine_physics_ms_NOT_trace"] = stats(row["sampled_engine_physics_ms"])
    out["wall_over_33_333ms_fraction"] = None if headless else row["wall_over_33_333ms"]/n
    if instrumented:
        c=row["diagnostic_counters_ray_count_ray_wall_us_substeps_probes"]
        if len(c)!=4 or any(type(v)!=int or v<0 for v in c): raise ValueError("invalid counters")
        out["measured_ray_calls_per_s"]=c[0]/dt
        out["measured_substeps_per_s"]=c[2]/dt
        out["measured_wheel_probes_per_s"]=c[3]/dt
        out["timed_ray_wrapper_us_per_call"]=(c[1]/c[0]) if c[0] else None
    return out

def verified_comparison(rows):
    if len(rows)<8 or len(rows)%4!=0 or len({r["id"] for r in rows})!=len(rows): raise ValueError("need >=2 nonoverlapping ABBA or BAAB blocks with distinct IDs")
    keys=("os","engine","physics_engine","device_model","renderer","display","headless","viewport","vsync","physics_hz","count","warm_s")
    if any(any(r[k]!=rows[0][k] for k in keys) for r in rows): raise ValueError("mismatched render/device/configuration")
    if any(r["headless"] or r["diagnostic_counters_ray_count_ray_wall_us_substeps_probes"] is not None for r in rows): raise ValueError("no headless or metered A/B claims")
    if max(r["wall_s"] for r in rows) / min(r["wall_s"] for r in rows) > 1.02: raise ValueError("measurement durations differ")
    for start in range(0,len(rows),4):
        modes=[r["mode"] for r in rows[start:start+4]]
        if modes not in (["stock","sleep","sleep","stock"],["sleep","stock","stock","sleep"]): raise ValueError("invalid counterbalanced block")
    table=[]
    for field in ("wall_ms","viewport_gpu_ms","viewport_render_cpu_ms"):
        vals = [pct(r[field],.95) for r in rows]
        if all(v is not None for v in vals):
            delta=[]
            for j in range(0,len(rows),4):
                a=[vals[i] for i in range(j,j+4) if rows[i]["mode"]=="stock"]
                b=[vals[i] for i in range(j,j+4) if rows[i]["mode"]=="sleep"]
                delta.append(median(b)-median(a))
            table.append({"field":field,"metric":"per-block median-of-run-p95 B minus A (ms)","block_delta_ms":delta,"median_delta_ms":median(delta)})
    return {"conditional_deltas":table,"warning":"Only descriptive. Check physical hardware, actual quality, thermal state, identical traffic and entry/wake outcomes before accepting."}

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--compare",action="store_true"); parser.add_argument("files",nargs="+",type=Path); args=parser.parse_args()
    rows=[json.loads(p.read_text(encoding="utf-8-sig")) for p in args.files]
    print(json.dumps({"runs":[analyze(r) for r in rows],"comparison":verified_comparison(rows) if args.compare else None},indent=2,allow_nan=False))
if __name__=="__main__": main()
