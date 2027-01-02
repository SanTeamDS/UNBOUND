"""Analyze matched-distance T6/T7 Sport runs, no runtime edits.

Run after TomskT7RideBench.gd in both modes. Physical simulation samples,
not a real-road ride-comfort or certification test. Repeats share one route
and conditions; no independence or p-value claims.
"""
from pathlib import Path
import argparse,json,collections,hashlib
import numpy as np
ROOT=Path(__file__).resolve().parents[1]
AB=ROOT/"build/tomsk_t7_patch_world/ride_ab"
START_M=10.0
END_MARGIN_M=3.0
DX=.25
HZ=60.0
NAMES={0:"Басандайская →",1:"Басандайская ←",2:"Тургенева →",3:"Тургенева ←"}
FIELDS=["vertical_accel_rms_mps2","suspension_rate_rms_mps","pitch_rate_rms_deg_s",
        "vertical_accel_p95_mps2","compression_variation_rms_mm","load_cv_pct","all_four_contact_pct"]

def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def rms(v):return float(np.sqrt(np.mean(np.asarray(v)**2)))
def read(name):
    with (AB/f"{name}.json").open(encoding="utf-8-sig") as f:d=json.load(f)
    assert d["patch"]==(name=="patch") and d["physics_hz"]==HZ
    expected=[(r,s,i) for i in range(d["repeats"]) for r in range(4) for s in d["targets_kmh"]]
    keys=[key(r) for r in d["runs"]]
    assert set(keys)==set(expected) and len(keys)==len(set(keys))
    return d
def key(r):return int(r["route"]),float(r["target_kmh"]),int(r["repeat"])
def grid(r,d):
    a=np.asarray(r["samples"],float)
    assert a.ndim==2 and a.shape[1]==len(d["columns"]) and np.isfinite(a).all()
    sel=(a[:,1]>=START_M-1)&(a[:,1]<=r["distance_m"]-END_MARGIN_M+1)
    assert np.all(np.diff(a[sel,1])>0),"nonmonotonic progress in measurement window"
    x=np.arange(START_M,r["distance_m"]-END_MARGIN_M+1e-8,DX)
    assert a[:,1].min()<=x[0] and a[:,1].max()>=x[-1]
    cols={k:i for i,k in enumerate(d["columns"])}
    def interp(col):return np.interp(x,a[:,1],a[:,cols[col]])
    speed=interp("speed_kmh");lat=interp("lateral_m")
    ay=interp("accel_y_mps2");pitch=interp("pitch_rate_deg_s")
    compression=np.stack([interp(f"compression_{w}_m") for w in ("fl","fr","rl","rr")],axis=1)
    loads=np.stack([interp(f"load_{w}_n") for w in ("fl","fr","rl","rr")],axis=1)
    rates=[]
    midpoint=(a[1:,1]+a[:-1,1])/2
    for w in ("fl","fr","rl","rr"):
        rr=np.diff(a[:,cols[f"compression_{w}_m"]])*HZ
        rates.append(np.interp(x,midpoint,rr))
    rates=np.array(rates).T
    # Contact is discrete, sampled at the nearest physical tick without
    # averaging a lost-wheel event away. Report time-sampled contact also.
    ni=np.searchsorted(a[:,1],x).clip(1,len(a)-1);ni-=abs(x-a[ni-1,1])<abs(x-a[ni,1])
    contact=a[ni,cols["grounded_count"]]
    window=(a[:,1]>=x[0])&(a[:,1]<=x[-1])
    actual_contact=a[window,cols["grounded_count"]]
    metrics={
       "vertical_accel_rms_mps2":rms(ay),
       "vertical_accel_p95_mps2":float(np.quantile(abs(ay),.95)),
       "suspension_rate_rms_mps":rms(rates),
       "compression_variation_rms_mm":1000*rms(compression-compression.mean(axis=0)),
       "pitch_rate_rms_deg_s":rms(pitch),
       "load_cv_pct":100*float(np.mean(np.std(loads,axis=0)/np.maximum(np.mean(loads,axis=0),1e-6))),
       "all_four_contact_pct":100*float(np.mean(actual_contact==4)),
       "time_samples":int(window.sum()),"distance_samples":len(x),
       "mean_speed_kmh":float(speed.mean()),"mae_target_kmh":float(np.mean(abs(speed-r["target_kmh"]))),
       "max_abs_lateral_m":float(np.max(abs(lat))),
       "mean_gas":float(np.mean(interp("throttle"))),"mean_brake":float(np.mean(interp("brake"))),
    }
    return {"s":x,"speed":speed,"lat":lat,"ay":ay,"pitch":pitch,"compression":compression,
            "rates":rates,"contact":contact,"metrics":metrics}
def pair(a,b,base,patch):
    x=grid(a,base);y=grid(b,patch)
    assert np.array_equal(x["s"],y["s"])
    dv=abs(x["speed"]-y["speed"]);lat=abs(x["lat"]-y["lat"])
    speed_p95=float(np.quantile(dv,.95));lat_p95=float(np.quantile(lat,.95))
    passed=bool(a["passed"] and b["passed"] and x["metrics"]["mae_target_kmh"]<=1.6
                and y["metrics"]["mae_target_kmh"]<=1.6 and speed_p95<=1.0 and lat_p95<=.25
                and max(x["metrics"]["max_abs_lateral_m"],y["metrics"]["max_abs_lateral_m"])<=1.25)
    changes={k:100*(y["metrics"][k]/x["metrics"][k]-1) if abs(x["metrics"][k])>1e-8 else None for k in FIELDS[:-1]}
    result={"route":a["route"],"sector":a["sector"],"speed_kmh":a["target_kmh"],"repeat":a["repeat"],"valid_matched":passed,
            "speed_pair_p95_diff_kmh":speed_p95,"lateral_pair_p95_diff_m":lat_p95,
            "T6":x["metrics"],"T7":y["metrics"],"relative_change_pct":changes,
            "contact_change_pp":y["metrics"]["all_four_contact_pct"]-x["metrics"]["all_four_contact_pct"]}
    return result,x,y
def summarize(rows):
    by=collections.defaultdict(list)
    for r in rows:by[(r["route"],r["speed_kmh"])].append(r)
    out=[]
    for (route,speed),items in sorted(by.items()):
        valid=[x for x in items if x["valid_matched"]]
        record={"route":route,"sector":items[0]["sector"],"speed_kmh":speed,"pairs":len(items),"matched":len(valid)}
        if valid:
            for field in FIELDS:
                record[field]={"T6_median":float(np.median([r["T6"][field] for r in valid])),
                               "T7_median":float(np.median([r["T7"][field] for r in valid]))}
                if field!="all_four_contact_pct":
                    q=[r["relative_change_pct"][field] for r in valid if r["relative_change_pct"][field] is not None]
                    if q:record[field].update(median_paired_change_pct=float(np.median(q)),range_paired_change_pct=[float(min(q)),float(max(q))])
            record["median_speed_pair_p95_diff_kmh"]=float(np.median([r["speed_pair_p95_diff_kmh"] for r in valid]))
            record["median_lateral_pair_p95_diff_m"]=float(np.median([r["lateral_pair_p95_diff_m"] for r in valid]))
        out.append(record)
    return out
def plots(scenarios,pairs,details):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    plt.rcParams.update({"font.family":"DejaVu Sans","font.size":11,"figure.facecolor":"#101820","axes.facecolor":"#182630",
                         "axes.edgecolor":"#56717d","xtick.color":"#bfcdd5","ytick.color":"#bfcdd5",
                         "axes.labelcolor":"#bfcdd5","text.color":"#edf4f7","grid.color":"#445560"})
    BASE="#dce8ed"; PATCH="#6dd6c3"; ORANGE="#f3a55d"
    valid=[r for r in scenarios if r["matched"]]
    if not valid:return
    labels=[f"{NAMES[r['route']]}\n{r['speed_kmh']:.0f} км/ч" for r in valid]
    x=np.arange(len(valid))
    fig,ax=plt.subplots(figsize=(15,7.8),layout="constrained")
    fig.suptitle("UNBOUND / T7 — фактический A/B тест езды Sport",fontsize=23,fontweight="bold")
    for j,(field,label,color) in enumerate([(FIELDS[0],"Вертикальное ускорение кузова RMS",PATCH),(FIELDS[1],"Скорость хода подвески RMS",ORANGE),(FIELDS[2],"Скорость качки кузова RMS","#95b6e4")]):
        values=[r[field].get("median_paired_change_pct",0) for r in valid]
        ax.bar(x+(j-1)*.25,values,width=.24,label=label,color=color)
    ax.axhline(0,color=BASE,lw=1.1);ax.grid(axis="y",alpha=.4);ax.set_xticks(x,labels)
    ax.set_ylabel("Изменение T7 относительно T6, % (медиана пар)")
    ax.legend(loc="best",facecolor="#101820",labelcolor="white",framealpha=.85)
    ax.set_title(f"Отрицательное значение — уменьшение показателя • {sum(r['matched'] for r in valid)} совпавших пар, 60 Гц",loc="left",fontsize=13)
    fig.savefig(AB/"T7_ride_AB_summary.png",dpi=145,bbox_inches="tight");plt.close(fig)

    # Show median curves for the best and worst median primary metric.
    ranked=sorted(valid,key=lambda r:r[FIELDS[0]].get("median_paired_change_pct",0))
    cases=[ranked[0],ranked[-1]] if len(ranked)>1 else ranked
    fig,axes=plt.subplots(len(cases),2,figsize=(15,4.7*len(cases)+.8),layout="constrained",squeeze=False)
    fig.suptitle("T6 / T7 — измерения на одной и той же дистанции",fontsize=22,fontweight="bold")
    for j,r in enumerate(cases):
        chosen=[(x,y) for row,x,y in details if row["valid_matched"] and row["route"]==r["route"] and row["speed_kmh"]==r["speed_kmh"]]
        s=chosen[0][0]["s"]
        for col,field in enumerate(("ay","rates")):
            ax=axes[j,col]
            if field=="ay":
                bv=np.stack([a[field] for a,b in chosen]);pv=np.stack([b[field] for a,b in chosen]);unit="Локальное вертикальное ускорение, м/с²"
            else:
                bv=np.stack([np.sqrt(np.mean(a[field]**2,axis=1))*100 for a,b in chosen]);pv=np.stack([np.sqrt(np.mean(b[field]**2,axis=1))*100 for a,b in chosen]);unit="RMS скорости хода 4 колёс, см/с"
            ax.plot(s,np.median(bv,axis=0),color=BASE,lw=1.6,label="T6")
            ax.plot(s,np.median(pv,axis=0),color=PATCH,lw=1.8,label="T7")
            ax.fill_between(s,np.min(bv,axis=0),np.max(bv,axis=0),color=BASE,alpha=.12)
            ax.fill_between(s,np.min(pv,axis=0),np.max(pv,axis=0),color=PATCH,alpha=.15)
            ax.set_title(f"{NAMES[r['route']]} / {r['speed_kmh']:.0f} км/ч",loc="left",fontweight="bold")
            ax.set_xlabel("Дистанция по контрольной траектории, м");ax.set_ylabel(unit);ax.grid(True,alpha=.32)
            ax.legend(loc="best",facecolor="#101820",labelcolor="white",framealpha=.85)
    fig.savefig(AB/"T7_ride_AB_detail.png",dpi=145,bbox_inches="tight");plt.close(fig)

def main():
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument("--stage",action="store_true");args=parser.parse_args()
    base=read("baseline");patch=read("patch")
    assert base["repeats"]==patch["repeats"] and base["columns"]==patch["columns"]
    lookup={key(r):r for r in patch["runs"]}
    results=[];details=[];errors=[]
    for a in base["runs"]:
        b=lookup[key(a)]
        try:r,x,y=pair(a,b,base,patch)
        except (ValueError,AssertionError) as e:
            errors.append({"key":list(key(a)),"reason":str(e)});continue
        results.append(r);details.append((r,x,y))
    scenarios=summarize(results)
    matched=[r for r in results if r["valid_matched"]]
    total={"status":"diagnostic_simulation_comparison","runs_T6":len(base["runs"]),"runs_T7":len(patch["runs"]),
           "T6_failures":base["failures"],"T7_failures":patch["failures"],"paired_total":len(base["runs"]),"paired_matched":len(matched),
           "unusable":errors,"distance_window_m":[START_M,"route length minus 3"],"distance_step_m":DX,"physics_hz":HZ,
           "matching":{"mae_target_kmh_max":1.6,"pair_speed_p95_diff_kmh_max":1.0,"pair_lateral_p95_diff_m_max":.25,"absolute_lateral_m_max":1.25},
           "scenarios":scenarios,"pairs":results,"sha256":{"baseline":sha(AB/"baseline.json"),"patch":sha(AB/"patch.json")},
           "limits":"Repeated deterministic simulation routes; pair and scenario descriptive statistics only. Equal-distance RMS of actual chassis acceleration and suspension metrics, not standardized ride-comfort or surveyed road data. No runtime terrain changes."}
    if matched:
        total["matched_speed_p95_max_kmh"]=max(r["speed_pair_p95_diff_kmh"] for r in matched)
        total["matched_lateral_p95_max_m"]=max(r["lateral_pair_p95_diff_m"] for r in matched)
        total["minimum_all_four_contact_pct_each_mode"]={mode:min(r[mode]["all_four_contact_pct"] for r in matched) for mode in ("T6","T7")}
        total["median_paired_changes_pct"]={k:float(np.median([r["relative_change_pct"][k] for r in matched if r["relative_change_pct"][k] is not None])) for k in FIELDS[:-1]}
    if args.stage:
        (AB/"analysis.json").write_text(json.dumps(total,ensure_ascii=False,indent=2)+"\n",encoding="utf8")
        plots(scenarios,results,details)
    print(json.dumps({k:v for k,v in total.items() if k!="pairs"},ensure_ascii=False,indent=2))

if __name__=="__main__":main()

