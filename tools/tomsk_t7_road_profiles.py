"""UNBOUND T7 read-only road profile experiments inspired by BeamNG.Earth.

Reference: TecnaGamer BeamNG.Earth (MIT), pinned commit
8c09ea1d64a49fd1f9ee9e0eda95ba7edce76d9b/server/grading.py.
Independent adaptation; never changes Godot resources. Stage outputs under build/.
"""
from __future__ import annotations
import argparse
import collections
import gzip
import hashlib
import json
import math
import sys
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
for entry in ("build/tomsk_relief_research/py","build/tomsk_t2/py","build/tomsk_py","tools/tomsk_t6_qa"):
    sys.path.append(str(ROOT/entry))
import numpy as np
from scipy import ndimage as ndi
import shapely as S
from shapely.geometry import LineString,Polygon
from shapely.strtree import STRtree
from geometry_core import Surfaces
import tomsk_elevation as dem

DATA=ROOT/"godot/game/world/tomsk"
RESEARCH=ROOT/"docs/tomsk-t6/road-grade-major-chain-local-qa.json"
GRAPH=ROOT/"build/tomsk_t5_prep/graph/edges.json.gz"
BUILDINGS=ROOT/"docs/tomsk-t4/buildings-attributes.json.gz"
OUT=ROOT/"build/tomsk_t7_road_profiles"
PIN="8c09ea1d64a49fd1f9ee9e0eda95ba7edce76d9b"
FILES=[DATA/n for n in ("TomskElevationSmooth.tres","TomskBoundarySmooth.tres","TomskIsland.tres","TomskBridgeData.tres","TomskBuildings.t4b","TomskRoads.t5r","TomskRoadGraph.t5g","TomskT6GraphOverlay.json")]
SIGMA={"motorway":40.0,"trunk":40.0,"primary":40.0,"secondary":25.0,"tertiary":20.0,"unclassified":16.0,"residential":14.0,"secondary_link":12.0,"service":12.0}

NAMES={
 "turgenev_full_same_way":"Тургенева · полная цепочка",
 "turgenev_steep_185m":"Тургенева · крутой отрезок",
 "irkutsk_directional_short_chain":"Иркутский тракт · короткий участок",
 "irkutsk_main_approach":"Иркутский тракт · основной подход",
 "zerkalnaya_full_chain":"Зеркальная · плохое покрытие",
 "basandayskaya_full_chain":"Басандайская · полная цепочка",
 "basandayskaya_bridge_dry_approach":"Басандайская · подход к мосту",
 "arkady_ivanov":"Аркадия Иванова",
 "ring_street":"Кольцевая",
 "svetly_lane":"Светлый переулок",
 "botanichesky_lane":"Ботанический переулок",
 "nakhimov_chain":"Нахимова",
 "smirnov_chain":"Смирнова",
 "lazarev_link":"Лазарева · примыкание",
 "sibirskaya_link":"Сибирская · примыкание",
}
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def smoothstep(t):
    t=np.clip(t,0,1)
    return t*t*(3-2*t)
def rms(a):return float(np.sqrt(np.mean(a*a)))
def classify(records):
    tags=[e["tags"] for e in records]
    rough=any(t.get("surface") in {"dirt","earth","gravel","unpaved","ground","sand","mud","grass"} or t.get("smoothness") in {"horrible","very_horrible","impassable"} or t.get("highway")=="track" for t in tags)
    classes=sorted({t.get("highway","unclassified") for t in tags})
    return classes,rough,16.0 if rough else min(SIGMA.get(t,12.0) for t in classes)
def read_sources():
    with gzip.open(GRAPH,"rt",encoding="utf-8") as f:edges=json.load(f)
    with gzip.open(BUILDINGS,"rt",encoding="utf-8") as f:tiles=json.load(f)["tiles"]
    roads=[]; road_ids=[]
    for e in edges:
        if len(e["geometry_xz"])<2:continue
        line=LineString(e["geometry_xz"])
        width=e["classification"].get("width_candidate_m") or 0
        roads.append(line.buffer(max(1.0,width/2),quad_segs=2));road_ids.append(e["id"])
    shapes=[]
    for group in tiles.values():
        for r in group:
            for _,_,rings in r[-1]:
                p=S.make_valid(Polygon(rings[0],rings[1:]))
                if p.area>1e-8:shapes.append(p)
    return {e["id"]:e for e in edges},STRtree(roads),np.array(road_ids),STRtree(shapes)

def profile_metrics(h,d):
    grade=np.diff(h)*100/d
    turn=np.diff(grade)
    return {"max_grade_pct":float(np.max(abs(grade))),"grade_change_rms_pp":rms(turn),
            "grade_change_max_pp":float(np.max(abs(turn))),"grade_p95_pct":float(np.quantile(abs(grade),.95))}
def grade_comparison(base,cand,d):
    before=profile_metrics(base,d);after=profile_metrics(cand,d)
    g0=np.diff(base)*100/d;g1=np.diff(cand)*100/d
    reduction=(100*(1-after["grade_change_rms_pp"]/before["grade_change_rms_pp"])) if before["grade_change_rms_pp"]>1e-9 else 0
    return {"before":before,"after":after,"rms_reduction_pct":float(reduction),
      "peak_grade_increase_pp":after["max_grade_pct"]-before["max_grade_pct"],
      "max_local_grade_increase_pp":float(np.max(abs(g1)-abs(g0))),
      "peak_grade_change_increase_pp":after["grade_change_max_pp"]-before["grade_change_max_pp"],
      "max_abs_shift_m":float(np.max(abs(cand-base)))}
def passes(m):
    return (m["rms_reduction_pct"]>3 and m["peak_grade_increase_pp"]<=.5 and
            m["max_local_grade_increase_pp"]<=1.5 and m["peak_grade_change_increase_pp"]<=.3)
def geometry_mask(surface, points, normals, widths, own,roadtree,roadids,buildtree):
    # A sampled 2 m longitudinal corridor with 8 m lateral transition; source
    # polygons are conservative exclusions, not measured clearance.
    r=widths/2+1+8
    pt=S.points(points);blocked_build=np.zeros(len(points),bool);blocked_road=blocked_build.copy()
    hit=buildtree.query(pt,predicate="dwithin",distance=r+2)
    if hit.size:blocked_build[hit[0]]=True
    hit=roadtree.query(pt,predicate="dwithin",distance=r+2)
    if hit.size:
        keep=~np.isin(roadids[hit[1]],np.array(list(own)))
        blocked_road[hit[0][keep]]=True
    # Test the actual supported T3 surface; only regular, dry terrain can
    # take part in this first experiment. Sample centre + six cross offsets.
    factors=np.array([-1,-.65,-.3,0,.3,.65,1.0])
    q=points[:,None,:]+normals[:,None,:]*(r[:,None,None]*factors[None,:,None])
    v=surface.sample(q.reshape(-1,2))
    good=(np.isfinite(v["solid_y"])&(v["solid_kind"]==0)&~np.isfinite(v["water_y"])).reshape(len(points),len(factors))
    blocked_terrain=~good.all(axis=1)
    blocked=blocked_build|blocked_road|blocked_terrain
    return blocked,{"building":int(blocked_build.sum()),"other_road":int(blocked_road.sum()),"terrain_or_water":int(blocked_terrain.sum()),"any":int(blocked.sum()),"lateral_probes":int(good.size)},r

def calculate(name,v,surface,edges,roadtree,roadids,buildtree):
    p=v["profile"]; old_s=np.array(p["s_m"],float); old_xy=np.array(p["xz"],float)
    L=float(old_s[-1]);s=np.linspace(0,L,int(np.ceil(L/2))+1);ds=float(s[1]-s[0])
    xy=np.c_[np.interp(s,old_s,old_xy[:,0]),np.interp(s,old_s,old_xy[:,1])]
    sampled=surface.sample(xy)
    base=sampled["solid_y"]
    if not np.isfinite(base).all() or np.isfinite(sampled["water_y"]).any():
        raise ValueError(f"{name}: current centreline lacks dry support")
    check=surface.sample(old_xy)["solid_y"]
    if not np.isfinite(check).all():raise ValueError(f"{name}: prior profile has missing support")
    residual=float(np.max(abs(check-np.array(p["actual_physics_y"]))))
    if residual>0.005:raise ValueError(f"{name}: stored profile stale, residual {residual}")
    records=v["edge_records"]; own={int(e["edge"]) for e in records}
    classes,rough,sigma=classify(records)
    pins=np.unique([a for e in records for a in (e["s0"],e["s1"])]+[0.,L])
    median_n=max(3,round(24/ds)//2*2+1)
    naive=ndi.gaussian_filter1d(ndi.median_filter(base,size=median_n,mode="nearest"),sigma=sigma/ds,mode="nearest")
    # Keep every original graph split pinned, even ordinary degree-two nodes,
    # for the first experiment. No edits to adjoining or crossing paths.
    widths=np.full(len(s),4.)
    for e in records:
        a=(s>=e["s0"]-1e-7)&(s<=e["s1"]+1e-7)
        widths[a]=edges[e["edge"]]["classification"].get("width_candidate_m") or 4.
    vxy=np.gradient(xy,axis=0);norm=np.linalg.norm(vxy,axis=1)
    normals=np.c_[-vxy[:,1],vxy[:,0]]/np.maximum(norm[:,None],1e-9)
    blocked,mask_info,radius=geometry_mask(surface,xy,normals,widths,own,roadtree,roadids,buildtree)
    pin_dist=np.min(abs(s[:,None]-pins[None,:]),axis=1)
    pin_fade=smoothstep(pin_dist/20)
    safe_fade=np.ones(len(s)) if not blocked.any() else smoothstep(ndi.distance_transform_edt(~blocked,sampling=ds)/20)
    delta=np.clip(naive-base,-.5,.5)*pin_fade*safe_fade;delta[blocked]=0
    best=None
    for alpha in (1,.75,.5,.25):
        semi=base+alpha*delta
        m=grade_comparison(base,semi,ds)
        if passes(m):
            best=(alpha,m,semi);break
    status="guarded_pass_diagnostic" if best else "rejected_by_profile_gate"
    if rough:status="rough_surface_review_only"
    selected=base.copy() if best is None else best[2]
    selected_delta=selected-base
    # Store every pinned point explicitly in the candidate profile. Compute
    # correction there as zero, rather than interpolating across a split.
    stages=np.unique(np.r_[s,pins])
    ds_stage=np.interp(stages,s,selected_delta)
    pin_ix=np.isin(stages,pins);ds_stage[pin_ix]=0.
    stage_xy=np.c_[np.interp(stages,old_s,old_xy[:,0]),np.interp(stages,old_s,old_xy[:,1])]
    stage_base=surface.sample(stage_xy)["solid_y"]
    assert np.isfinite(stage_base).all() and np.max(abs(ds_stage[pin_ix]))==0
    old_gedtm=np.array(p["GEDTM_y"],float);gedtm=np.interp(s,old_s,old_gedtm)
    # Display metrics in world Y +60 (EGM2008). Use the same values for all plots.
    return {"name":name,"label":NAMES.get(name,name),"classes":classes,"rough":rough,"sigma_m":sigma,"step_m":ds,
      "length_m":L,"source_edges":sorted(own),"changed_source_edges":[int(e["edge"]) for e in records if np.any((stages>e["s0"])&(stages<e["s1"])&(abs(ds_stage)>1e-5))],"changed_length_m_approx":float(np.sum(np.diff(s)[(abs(selected_delta[:-1])>1e-5)|(abs(selected_delta[1:])>1e-5)])),"status":status,"qa_previous_max_residual_m":residual,
      "naive":grade_comparison(base,naive,ds),"guarded":grade_comparison(base,selected,ds),
      "alpha":0 if best is None else best[0],"mask":mask_info,"max_pin_delta_m":float(np.max(abs(ds_stage[pin_ix]))),
      "nearest_prior_altimetry_m":v["nearest_selected_laser"][0]["distance_m"] if v["nearest_selected_laser"] else None,
      "s_m":s.tolist(),"xs_zs":xy.tolist(),"base_y":base.tolist(),"naive_y":naive.tolist(),"guarded_y":selected.tolist(),
      "gedtm_y":gedtm.tolist(),"blocked":blocked.tolist(),"pins_m":pins.tolist(),"widths_m":widths.tolist(),
      "stage_profile":{"s_m":stages.tolist(),"xz":stage_xy.tolist(),"base_y":stage_base.tolist(),"delta_y":ds_stage.tolist()}}

def unique_selection(results):
    # Full chains take precedence. A shorter overlapping example may still be
    # plotted, but cannot create a competing road patch. No actual patch here.
    taken=set()
    for r in sorted(results,key=lambda a:a["length_m"],reverse=True):
        own=set(r["source_edges"])
        if taken&own:
            r["selection"]="overlap_example_only"
        else:
            taken|=own
            r["selection"]="candidate_only" if r["status"]=="guarded_pass_diagnostic" else "not_selected"
    return [r for r in results if r["selection"]=="candidate_only"]

def make_figures(results,surface,folder):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    from matplotlib.lines import Line2D
    from matplotlib.colors import LightSource
    plt.rcParams.update({"font.family":"DejaVu Sans","font.size":10,
                         "figure.facecolor":"#101820","axes.facecolor":"#182630",
                         "axes.edgecolor":"#50616f","xtick.color":"#c3d0d7","ytick.color":"#c3d0d7",
                         "axes.labelcolor":"#c3d0d7","text.color":"#e7eef0","grid.color":"#445560"})
    BASE="#dce8ed";NAIVE="#f59e52";SAFE="#6dd6c3";GEO="#7d94ad";RED="#f4a195"
    selected=[r for r in results if r["selection"]=="candidate_only"]
    chosen=sorted(selected,key=lambda r:r["guarded"]["rms_reduction_pct"],reverse=True)[:3]
    rejects=sorted([r for r in results if r["selection"]=="not_selected"],key=lambda r:r["naive"]["max_abs_shift_m"],reverse=True)[:3]
    cases=(chosen+rejects)[:6]
    if len(cases)<6:
        cases += [r for r in results if r not in cases and r["selection"]!="overlap_example_only"][:6-len(cases)]
    fig,axes=plt.subplots(3,2,figsize=(15.2,10.6),layout="constrained")
    fig.suptitle("UNBOUND / ТОМСК 1:1  •  T7 — продольные профили дорог",fontsize=24,fontweight="bold")
    for ax,r in zip(axes.flat,cases):
        s=np.array(r["s_m"]);b=np.array(r["base_y"]);n=np.array(r["naive_y"]);g=np.array(r["guarded_y"])
        ax.plot(s,b+60,color=BASE,lw=2.2); ax.plot(s,n+60,color=NAIVE,ls="--",lw=1.6);ax.plot(s,g+60,color=SAFE,lw=1.5)
        for pin in r["pins_m"]:ax.axvline(pin,color="#536775",lw=.65,alpha=.6)
        ax.set_title(r["label"],fontsize=13,fontweight="bold",loc="left")
        choice=r["selection"]=="candidate_only"
        badge=(f"кандидат: −{r['guarded']['rms_reduction_pct']:.1f}% RMS перегиба; Δ≤{r['guarded']['max_abs_shift_m']:.2f} м" if choice else f"не принят: свободный фильтр Δ≤{r['naive']['max_abs_shift_m']:.2f} м")
        ax.text(.02,.95,badge,ha="left",va="top",transform=ax.transAxes,color=SAFE if choice else RED,fontsize=9,
                bbox=dict(facecolor="#101820",edgecolor="none",alpha=.85,pad=3))
        ax.set_ylabel("Высота EGM2008, м");ax.set_xlabel("Дистанция по улице, м");ax.grid(True,alpha=.33)
    fig.legend(handles=[Line2D([0],[0],color=BASE,lw=2,label="существующая T6"),Line2D([0],[0],color=NAIVE,ls="--",label="свободное сглаживание"),Line2D([0],[0],color=SAFE,lw=2,label="защищённая проба"),Line2D([0],[0],color="#536775",label="зафиксированный узел")],loc="outside lower center",ncol=4,frameon=False)
    fig.savefig(folder/"T7_01_road_profiles.png",dpi=145,bbox_inches="tight");plt.close(fig)

    # Map derived from the actual current grid and city outline; no aerial
    # imagery or fictional visual assets. North is -Z (top).
    fig,ax=plt.subplots(figsize=(11.8,11.8),layout="constrained")
    fig.suptitle("UNBOUND  •  T7 — участки проверки дорог",fontsize=24,fontweight="bold")
    elevation=surface.elev
    shade=LightSource(azdeg=315,altdeg=45).hillshade(elevation,vert_exag=1,dx=15.625,dy=15.625)
    rgb=plt.get_cmap("bone")(np.clip(.18+.7*shade,0,1))
    stride=3; gx,gz=np.meshgrid(surface.gx[::stride],surface.gz[::stride])
    inside=S.intersects_xy(surface.city,gx,gz)
    step_rgb=rgb[::stride,::stride].copy();step_rgb[...,3]=inside.astype(float)
    ax.imshow(step_rgb,extent=[surface.gx[0],surface.gx[-1],surface.gz[-1],surface.gz[0]],origin="upper",interpolation="nearest")
    ring=np.asarray(surface.city.exterior.coords); ax.plot(ring[:,0],ring[:,1],color="#9bacb6",lw=1.0)
    for r in results:
        if r["selection"]=="overlap_example_only":continue
        xy=np.array(r["xs_zs"]);chosen=r["selection"]=="candidate_only"
        ax.plot(xy[:,0],xy[:,1],color="#6f9fa4" if chosen else NAIVE,lw=2.5 if chosen else 1.6,alpha=.95)
        if chosen:
            change=abs(np.array(r["guarded_y"])-np.array(r["base_y"]))>1e-5
            ax.plot(np.where(change,xy[:,0],np.nan),np.where(change,xy[:,1],np.nan),color=SAFE,lw=3.4)
        if r["selection"]!="overlap_example_only":
            mid=xy[len(xy)//2]
            label=r["label"].split(" · ")[0]
            ax.scatter(*mid,s=22,color=SAFE if chosen else NAIVE,zorder=5)
            # Label a subset of paths to avoid unreadable piles in the centre.
            if r["name"] in ("turgenev_full_same_way","irkutsk_main_approach","nakhimov_chain","basandayskaya_full_chain","smirnov_chain","zerkalnaya_full_chain","arkady_ivanov"):
                ax.annotate(label,mid,xytext=(7,-9),textcoords="offset points",color="#ffffff",fontsize=9,
                            bbox=dict(facecolor="#101820",alpha=.8,edgecolor="none",pad=2))
    ax.set_aspect("equal");ax.set_xlim(surface.gx[0],surface.gx[-1]);ax.set_ylim(surface.gz[-1],surface.gz[0])
    ax.set_xlabel("X восток, м");ax.set_ylabel("Z юг, м");ax.text(.02,.98,"↑ СЕВЕР",transform=ax.transAxes,va="top",fontsize=12,fontweight="bold")
    ax.legend(handles=[Line2D([0],[0],color=SAFE,lw=3,label="кандидат с локальными поправками"),Line2D([0],[0],color=NAIVE,lw=2,label="требует проверки")],loc="lower right",facecolor="#101820",labelcolor="white",framealpha=.9)
    ax.text(.02,.02,"Геометрия T6 / GLO-30, © OpenStreetMap\nГрафическое QA, не новый рендер игры",transform=ax.transAxes,fontsize=9,va="bottom",
            bbox=dict(facecolor="#101820",alpha=.85,edgecolor="none",pad=4))
    fig.savefig(folder/"T7_02_road_map.png",dpi=140,bbox_inches="tight");plt.close(fig)

    if selected:
        # Pick an actual candidate with the greatest RMS improvement and show
        # its most affected interval, so sub-metre correction is visible.
        r=max(selected,key=lambda a:a["guarded"]["rms_reduction_pct"])
        s=np.array(r["s_m"]);b=np.array(r["base_y"]);g=np.array(r["guarded_y"]);n=np.array(r["naive_y"])
        k=int(np.argmax(abs(g-b)));a=max(0,s[k]-70);e=min(s[-1],s[k]+70);m=(s>=a)&(s<=e)
        fig,axes=plt.subplots(3,1,figsize=(13.8,9.4),layout="constrained",sharex=True)
        fig.suptitle(f"T7 / {r['label']} — увеличение участка",fontsize=24,fontweight="bold")
        ax=axes[0];ax.plot(s[m],b[m]+60,color=BASE,lw=2,label="T6");ax.plot(s[m],g[m]+60,color=SAFE,lw=2.2,label="защищённый кандидат");ax.plot(s[m],n[m]+60,color=NAIVE,ls="--",label="свободное сглаживание")
        ax.set_ylabel("Высота, м");ax.legend(loc="best",facecolor="#101820",labelcolor="#e7eef0",framealpha=.85)
        ax=axes[1];ax.fill_between(s[m],0,(g-b)[m]*100,color=SAFE,alpha=.5);ax.plot(s[m],(g-b)[m]*100,color=SAFE);ax.set_ylabel("Поправка, см");ax.axhline(0,color=BASE,lw=.8)
        ax=axes[2];sm=(s[:-1]+s[1:])/2;ms=(sm>=a)&(sm<=e)
        ax.plot(sm[ms],(np.diff(b)/r["step_m"]*100)[ms],color=BASE,lw=1.8);ax.plot(sm[ms],(np.diff(g)/r["step_m"]*100)[ms],color=SAFE,lw=2.1);ax.set_ylabel("Уклон, %");ax.set_xlabel("Дистанция по улице, м")
        for ax in axes:
            ax.set_xlim(a,e);ax.grid(True,alpha=.33)
            for pin in r["pins_m"]:
                if a<=pin<=e:ax.axvline(pin,color="#536775",lw=.8,alpha=.65)
        fig.savefig(folder/"T7_03_candidate_zoom.png",dpi=145,bbox_inches="tight");plt.close(fig)

def corridor_trial(r,surface):
    delta=np.array(r["guarded_y"])-np.array(r["base_y"])
    k=int(np.argmax(abs(delta)))
    lo=hi=k
    while lo>0 and abs(delta[lo-1])>1e-5:lo-=1
    while hi<len(delta)-1 and abs(delta[hi+1])>1e-5:hi+=1
    lo=max(0,lo-1);hi=min(len(delta)-1,hi+1)
    if hi-lo<2:return {"status":"too_short"},None
    all_xy=np.array(r["xs_zs"]);t=np.gradient(all_xy,axis=0);n=np.c_[-t[:,1],t[:,0]]/np.maximum(np.linalg.norm(t,axis=1)[:,None],1e-9)
    xy=all_xy[lo:hi+1];n=n[lo:hi+1];s=np.array(r["s_m"])[lo:hi+1]
    core=np.array(r["widths_m"])[lo:hi+1]/2+1;outer=core+8
    u=np.linspace(-1,1,65);lat=outer[:,None]*u[None,:]
    q=xy[:,None,:]+n[:,None,:]*lat[:,:,None]
    v=surface.sample(q.reshape(-1,2))
    base=v["solid_y"].reshape(lat.shape);kind=v["solid_kind"].reshape(lat.shape)
    wet=np.isfinite(v["water_y"]).reshape(lat.shape)
    weight=1-smoothstep((abs(lat)-core[:,None])/8)
    d=delta[lo:hi+1,None]*weight
    modified=abs(d)>1e-8
    if not np.isfinite(base).all() or np.any(modified&((kind!=0)|wet)):return {"status":"rejected_no_dry_surface","modified_probes":int(modified.sum())},None
    a=q[:-1,:-1];b=q[:-1,1:];c=q[1:,:-1];e=q[1:,1:]
    cross=lambda p,q:p[...,0]*q[...,1]-p[...,1]*q[...,0]
    projected=np.r_[cross(b-a,c-a).ravel(),cross(e-b,c-b).ravel()]
    if np.min(abs(projected))<1e-8 or not (np.all(projected>0) or np.all(projected<0)):
        return {"status":"rejected_folded_strip"},None
    corrected=base+d
    base_cross=np.diff(base,axis=1)/np.diff(lat,axis=1)*100
    new_cross=np.diff(corrected,axis=1)/np.diff(lat,axis=1)*100
    max_cross_increase=float(np.max(abs(new_cross)-abs(base_cross)))
    boundary_delta=float(np.max(abs(d[:,[0,-1]])))
    assert boundary_delta<1e-9
    status="dry_nonfolded_strip_diagnostic" if max_cross_increase<=5 else "rejected_cross_grade"
    stats={"status":status,"start_s_m":float(s[0]),"end_s_m":float(s[-1]),
       "grid_rows":len(s),"cross_samples":len(u),"modified_grid_nodes":int(modified.sum()),
       "max_shift_m":float(np.max(abs(d))),"max_cross_slope_increase_pp":max_cross_increase,
       "boundary_delta_m":boundary_delta,"min_projected_triangle_area_m2":float(np.min(abs(projected))/2)}
    mesh={"s":s,"xz":q,"base":base,"corrected":corrected,"delta":d,"lat":lat,"center_xz":xy,"core":core}
    return stats,mesh

def corridor_figure(r,mesh,folder):
    import matplotlib.pyplot as plt
    from matplotlib.colors import TwoSlopeNorm
    from matplotlib.ticker import MaxNLocator
    q=mesh["xz"];base=mesh["base"]+60;after=mesh["corrected"]+60;d=mesh["delta"]*100
    x=q[...,0]-q[0,32,0];z=q[...,1]-q[0,32,1]
    v=max(float(np.max(abs(d))),.1);norm=TwoSlopeNorm(vmin=-v,vcenter=0,vmax=v);cmap=plt.get_cmap("coolwarm")
    fig=plt.figure(figsize=(16,9.5),layout="constrained")
    fig.suptitle("UNBOUND / T7 — диагностическая полоса реального рельефа",fontsize=23,fontweight="bold")
    for slot,title,h,colors in [(1,"T6 · исходная физическая поверхность",base,None),(2,"T7 · экспериментальная коррекция",after,cmap(norm(d)))]:
        ax=fig.add_subplot(2,2,slot,projection="3d")
        if colors is None:ax.plot_surface(x,z,h,cmap="bone",linewidth=0,antialiased=True,shade=True)
        else:ax.plot_surface(x,z,h,facecolors=colors,linewidth=0,antialiased=True,shade=False)
        ax.plot(x[:,32],z[:,32],h[:,32]+.03,color="#2a8b7c",lw=2)
        ax.set_title(title,fontsize=12,fontweight="bold")
        ax.set_xlabel("X, м");ax.set_ylabel("Z, м");ax.set_zlabel("H, м")
        for axis in (ax.xaxis,ax.yaxis,ax.zaxis):axis.set_major_locator(MaxNLocator(nbins=3))
        ax.set_xlim(x.min(),x.max());ax.set_ylim(z.min(),z.max());ax.set_zlim(min(base.min(),after.min()),max(base.max(),after.max())+.1)
        ax.set_box_aspect((max(np.ptp(x),1),max(np.ptp(z),1),max(np.ptp(base),1)));ax.view_init(elev=27,azim=-72)
        ax.xaxis.pane.set_facecolor("#182630");ax.yaxis.pane.set_facecolor("#182630");ax.zaxis.pane.set_facecolor("#182630")
    ax=fig.add_subplot(2,2,3)
    im=ax.pcolormesh(mesh["s"],np.linspace(-1,1,65),d.T,shading="nearest",cmap=cmap,norm=norm)
    ax.set_title("Карта поправки, сантиметры",loc="left",fontweight="bold");ax.set_xlabel("Продольная дистанция, м");ax.set_ylabel("Поперёк полосы (−1…1)")
    fig.colorbar(im,ax=ax,label="ΔY, см")
    ax=fig.add_subplot(2,2,4);j=int(np.argmax(np.max(abs(d),axis=1)))
    ax.plot(mesh["lat"][j],base[j],color="#dce8ed",lw=2,label="T6")
    ax.plot(mesh["lat"][j],after[j],color="#6dd6c3",lw=2,label="T7")
    ax.axvspan(-mesh["core"][j],mesh["core"][j],color="#6dd6c3",alpha=.12,label="ядро дороги/обочины")
    ax.set_title(f"Поперечник на s={mesh['s'][j]:.0f} м",loc="left",fontweight="bold");ax.set_xlabel("От оси дороги, м");ax.set_ylabel("Высота EGM2008, м");ax.grid(True,alpha=.3)
    ax.legend(loc="best",facecolor="#101820",labelcolor="white",framealpha=.8)
    fig.savefig(folder/"T7_04_corridor_geometry.png",dpi=145,bbox_inches="tight");plt.close(fig)


def main():
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument("--stage",action="store_true");args=parser.parse_args()
    fingerprints={p.name:sha(p) for p in FILES+[RESEARCH,GRAPH,BUILDINGS]}
    data=json.loads(RESEARCH.read_text("utf-8"))
    surface=Surfaces(use_t5_bridge=True)
    edges,roadtree,roadids,buildtree=read_sources()
    results=[]
    for name,v in data.items():
        results.append(calculate(name,v,surface,edges,roadtree,roadids,buildtree))
    selected=unique_selection(results)
    strips={}
    for r in selected:
        stats,mesh=corridor_trial(r,surface)
        r["corridor_trial"]=stats
        if mesh is not None and stats["status"]=="dry_nonfolded_strip_diagnostic":strips[r["name"]]=(r,mesh)
    assert {p.name:sha(p) for p in FILES+[RESEARCH,GRAPH,BUILDINGS]}==fingerprints
    summarized=[{k:v for k,v in r.items() if k not in {"s_m","xs_zs","base_y","naive_y","guarded_y","gedtm_y","blocked","pins_m","widths_m","stage_profile"}} for r in results]
    summary={"status":"diagnostic_profiles_no_runtime_changes","upstream_commit":PIN,"chains":len(results),
       "selected_unique_chains":len(selected),"selected_unique_source_edges":len(set().union(*(set(r["source_edges"]) for r in selected))) if selected else 0,
       "selected_names":[r["name"] for r in selected],"changed_unique_source_edges":len(set().union(*(set(r["changed_source_edges"]) for r in selected))) if selected else 0,"changed_length_m_approx":float(sum(r["changed_length_m_approx"] for r in selected)),"inputs_sha256":fingerprints,
       "results":summarized,
       "limits":"Existing T6 ground, not measured road elevation. Mask and grid gate do not establish drivable road or a final 3D terrain modifier. No T6 files touched."}
    if args.stage:
        OUT.mkdir(exist_ok=True)
        (OUT/"report.json").write_text(json.dumps(summary,ensure_ascii=False,indent=2)+"\n",encoding="utf8")
        (OUT/"profiles.json").write_text(json.dumps(results,ensure_ascii=False,separators=(",",":"))+"\n",encoding="utf8")
        make_figures(results,surface,OUT)
        for name,(r,mesh) in strips.items():np.savez_compressed(OUT/(name+'-corridor-diagnostic.npz'),**mesh)
        if strips:
            r,mesh=max(strips.values(),key=lambda item:item[0]['guarded']['rms_reduction_pct'])
            corridor_figure(r,mesh,OUT)
    print(json.dumps(summary,ensure_ascii=False,indent=2))

if __name__=="__main__":main()

