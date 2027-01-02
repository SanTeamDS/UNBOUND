"""Read-only comparison of full/half Basanday corridor and holdout 40 km/h."""
import argparse,json
from pathlib import Path
import numpy as np
import tomsk_t7_ride_analysis as a
AB=a.AB
def read(name):
    return json.loads((AB/(name+".json")).read_text("utf-8-sig"))
def compare(base,other,routes=(0,1)):
    lookup={a.key(r):r for r in base["runs"]}
    results=[]
    for r in other["runs"]:
        if int(r["route"]) not in routes:continue
        row,_,_=a.pair(lookup[a.key(r)],r,base,other)
        results.append(row)
    return a.summarize(results),results
def main():
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument("--stage",action="store_true");args=parser.parse_args()
    base,full,half=(read(s) for s in ("baseline","patch","half"))
    fresh_base,fresh_full,fresh_half=(read(s) for s in ("holdout-baseline","holdout-patch","holdout-half"))
    assert half.get("half") and fresh_half.get("half") and not fresh_full.get("half")
    f0,fp=compare(base,full);h0,hp=compare(base,half)
    f1,fhp=compare(fresh_base,fresh_full);h1,hhp=compare(fresh_base,fresh_half)
    f=sorted(f0+f1,key=lambda r:(r["route"],r["speed_kmh"]))
    h=sorted(h0+h1,key=lambda r:(r["route"],r["speed_kmh"]))
    assert [(r["route"],r["speed_kmh"]) for r in f]==[(r["route"],r["speed_kmh"]) for r in h]
    results=[]
    for r,t in zip(f,h):
        row={"route":r["route"],"speed_kmh":r["speed_kmh"],"holdout_speed":r["speed_kmh"]==40,
          "matched_full":r["matched"],"matched_half":t["matched"]}
        for field in a.FIELDS[:-1]:
            row[field]={"full_pct":r.get(field,{}).get("median_paired_change_pct"),"half_pct":t.get(field,{}).get("median_paired_change_pct")}
        row["full_contact_pct"]=r.get("all_four_contact_pct",{}).get("T7_median")
        row["half_contact_pct"]=t.get("all_four_contact_pct",{}).get("T7_median")
        results.append(row)
    report={"status":"exploratory_half_amplitude_Basanday", "full_amplitude_m":.17550509058489183,"half_amplitude_m":.08775254529244592,
           "holdout_speed_kmh":40,"matched_full":sum(r["matched_full"] for r in results),"matched_half":sum(r["matched_half"] for r in results),
           "scenarios":results,"comparison_pairs":{"full":fp+fhp,"half":hp+hhp},
           "limits":"40 km/h was not used in prior 30/50 km/h comparison but the road is the same. No independent route or surveyed elevation. Median paired changes, not p-values."}
    turg_base,turg_patch=(read(s) for s in ("turgenev-holdout-baseline","turgenev-holdout-patch"))
    tg,tgp=compare(turg_base,turg_patch,(2,3))
    report["turgenev_40kmh_holdout"]=tg
    report["turgenev_40kmh_pairs"]=tgp
    # Describe the worst suspension-rate sample, without claiming physical cause.
    select=lambda d: next(r for r in d["runs"] if r["route"]==1 and r["target_kmh"]==30 and r["repeat"]==0)
    _,x,y=a.pair(select(base),select(full),base,full)
    _,_,z=a.pair(select(base),select(half),base,half)
    rate=lambda d:np.sqrt(np.mean(d["rates"]**2,axis=1))
    v0,v1,v2=map(rate,(x,y,z));j=int(np.argmax(v1*v1-v0*v0))
    fixture=json.loads((AB.parent/"patch/fixture.json").read_text("utf-8"))["runs"][1]
    aa,bb=np.array(fixture["start_xz"]),np.array(fixture["end_xz"])
    q=aa+(bb-aa)/np.linalg.norm(bb-aa)*x["s"][j]
    report["basanda_30_reverse_local_peak"]={"s_m":float(x["s"][j]),"world_xz":q.tolist(),"rate_T6_cm_s":float(v0[j]*100),"rate_T7_full_cm_s":float(v1[j]*100),"rate_T7_half_cm_s":float(v2[j]*100)}
    if args.stage:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
        plt.rcParams.update({"font.family":"DejaVu Sans","font.size":11,"figure.facecolor":"#101820","axes.facecolor":"#182630",
        "axes.edgecolor":"#56717d","xtick.color":"#bfcdd5","ytick.color":"#bfcdd5","axes.labelcolor":"#bfcdd5","text.color":"#edf4f7","grid.color":"#445560"})
        x=np.arange(len(results));labels=[f"{a.NAMES[q['route']]}\n{q['speed_kmh']:.0f} км/ч"+(" *" if q["holdout_speed"] else "") for q in results]
        fig,axes=plt.subplots(2,1,figsize=(14,9),layout="constrained",sharex=True)
        fig.suptitle("Басандайская / T7 — подбор амплитуды поправки",fontsize=23,fontweight="bold")
        for ax,field,title in zip(axes,a.FIELDS[:2],("Вертикальные ускорения кузова, RMS","Скорость хода подвески, RMS")):
            full=[q[field]["full_pct"] for q in results];half=[q[field]["half_pct"] for q in results]
            ax.bar(x-.18,full,.34,color="#95b6e4",label="Исходная поправка (100%)")
            ax.bar(x+.18,half,.34,color="#6dd6c3",label="Уменьшенная поправка (50%)")
            ax.axhline(0,color="#dce8ed",lw=1);ax.axhline(3,color="#f3a55d",lw=.8,ls="--",label="Предварительный предел +3%")
            ax.set_title(title,loc="left",fontweight="bold");ax.set_ylabel("Изменение от T6, %");ax.grid(axis="y",alpha=.32)
            ax.legend(loc="best",facecolor="#101820",labelcolor="white",framealpha=.85)
        axes[-1].set_xticks(x,labels);axes[-1].set_xlabel("* 40 км/ч — дополнительная контрольная скорость после первичной проверки")
        fig.savefig(AB/"T7_basanda_variant_AB.png",dpi=145,bbox_inches="tight");plt.close(fig)
        (AB/"variant-analysis.json").write_text(json.dumps(report,ensure_ascii=False,indent=2)+"\n",encoding="utf-8")
    print(json.dumps({k:v for k,v in report.items() if k!="comparison_pairs"},ensure_ascii=False,indent=2))

if __name__=="__main__":main()

