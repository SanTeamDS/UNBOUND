"""T7 offline experiment: adapt the documented BeamNG.Earth DSM ground filter.

Method reference (not a copy of the Rust implementation): TecnaGamer,
BeamNG.Earth, MIT, commit 8c09ea1d64a49fd1f9ee9e0eda95ba7edce76d9b,
server/dsmground.py. Uses scipy on the existing local GLO-30 input.
Never modifies Godot resources; optional candidate arrays go under build/.
"""
from __future__ import annotations

import argparse
import base64
import csv
import gzip
import hashlib
import json
import re
import sys
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
for entry in ("build/tomsk_relief_research/py", "build/tomsk_t2/py", "build/tomsk_py"):
    sys.path.append(str(ROOT / entry))

import numpy as np
from scipy import ndimage as ndi
import shapely
from shapely.geometry import LineString, Polygon
import rasterio
from rasterio.features import rasterize
from affine import Affine
import tomsk_elevation as dem
import tomsk_refine as rev

STEP = 31.25
PAD = 1000.0
G = ROOT / "godot/game/world/tomsk"
RESEARCH = ROOT / "build/tomsk_relief_research"
PIN = "8c09ea1d64a49fd1f9ee9e0eda95ba7edce76d9b"
FILES = {
    "T2": G / "TomskElevationSmooth.tres",
    "T3": G / "TomskIsland.tres",
    "T4": G / "TomskBuildings.t4b",
    "T5": G / "TomskRoads.t5r",
    "T5_graph": G / "TomskRoadGraph.t5g",
    "T6_overlay": G / "TomskT6GraphOverlay.json",
    "footprints": ROOT / "docs/tomsk-t4/buildings-attributes.json.gz",
    "road_source": ROOT / "build/tomsk_t5_prep/graph/edges.json.gz",
    "GEDTM": RESEARCH / "gedtm.tif",
    "ATL08": RESEARCH / "checkpoints.csv",
}


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def odd_cells(width_m, spacing):
    return max(3, int(round(width_m / spacing)) // 2 * 2 + 1)


def morphology_ground(surface, spacing):
    # Independent NumPy/SciPy re-expression of the documented algorithm.
    # A wider opening detects blocks of buildings; local slope, relief and
    # very deep cuts suppress the correction where it could erase real hills.
    win = odd_cells(400.0, spacing)
    plain = ndi.grey_opening(surface, size=win, mode="nearest")
    excess = np.maximum(surface - plain, 0)
    mean = ndi.uniform_filter(plain, size=max(1, win // 2), mode="nearest")
    dz, dx = np.gradient(mean, spacing)
    rise = np.hypot(dx, dz) * 200.0
    strength = np.clip((excess - 2.0 - 0.35 * rise) / 2.0, 0, 1)
    small = ndi.grey_opening(surface, size=odd_cells(150.0, spacing), mode="nearest")
    wide = odd_cells(600.0, spacing)
    relief = ndi.maximum_filter(small, size=wide, mode="nearest") - ndi.minimum_filter(small, size=wide, mode="nearest")
    strength *= np.clip((90.0 - relief) / 50.0, 0, 1)
    strength *= np.clip((55.0 - ndi.maximum_filter(excess, size=win, mode="nearest")) / 20.0, 0, 1)
    return surface - np.minimum(excess * strength, 45.0)


def synthetic_checks():
    spacing = 18.0
    z, x = np.indices((200, 200), dtype=np.float32)
    plain = 100.0 + 0.01 * x * spacing
    city = plain.copy()
    period = int(140 / spacing)
    raised = ((x % period) < period-1) & ((z % period) < period-1) & (x > 50) & (x < 150) & (z > 50) & (z < 150)
    city[raised] += 12.0
    city_error = np.abs(morphology_ground(city, spacing) - plain)
    hill = 50.0 + 120.0 * np.exp(-(np.hypot(x-100, z-100) * spacing / 150.0)**2)
    ridge = 50.0 + 60.0 * np.exp(-((x-100)*spacing/120.0)**2) + 0.02*z*spacing
    flat = np.full((64,64), 7.0, dtype=np.float32)
    result = {
        "town_center_max_abs_m": float(city_error[60:140,60:140].max()),
        "town_mean_abs_m": float(city_error.mean()),
        "hill_max_abs_m": float(np.max(np.abs(morphology_ground(hill, spacing)-hill))),
        "ridge_interior_max_abs_m": float(np.max(np.abs((morphology_ground(ridge, spacing)-ridge)[20:-20,20:-20]))),
        "flat_max_abs_m": float(np.max(np.abs(morphology_ground(flat, spacing)-flat))),
    }
    result["passes_reference_style_checks"] = (
        result["town_center_max_abs_m"] < 1.5 and result["town_mean_abs_m"] < 0.3
        and result["hill_max_abs_m"] <= 0.5 and result["ridge_interior_max_abs_m"] <= 0.5
        and result["flat_max_abs_m"] == 0
    )
    return result


def raw_grid():
    # Context beyond the entire city is essential: a tilewise filter would make seams.
    x = np.arange(-dem.SIZE[0]/2-PAD, dem.SIZE[0]/2+PAD+STEP, STEP)
    z = np.arange(-dem.SIZE[1]/2-PAD, dem.SIZE[1]/2+PAD+STEP, STEP)
    X,Z = np.meshgrid(x,z)
    lon,lat = dem.proj(X+dem.CENTER[0],dem.CENTER[1]-Z,inverse=True)
    for east in dem.HASHES:
        path = dem.CACHE / f"Copernicus_DSM_COG_10_N56_00_E{east:03d}_00_DEM.tif"
        if not path.is_file():
            raise FileNotFoundError(f"Local GLO-30 source required, no network: {path.name}")
    mosaic = np.concatenate([dem.tile(e)[0] for e in dem.HASHES], axis=1)
    raw = ndi.map_coordinates(mosaic,[(57-lat)*3600,(lon-84)*2400],order=1,prefilter=False)
    assert np.isfinite(raw).all() and raw.min() > 0
    return x,z,X,Z,lon,lat,raw


def t2_at(X,Z):
    txt=FILES["T2"].read_text("utf-8-sig")
    grid=np.frombuffer(zlib.decompress(base64.b64decode(re.search(r'compressed = PackedByteArray\("(.*?)"\)',txt)[1])),dtype="<f4").reshape(1377,1281)
    x,z=(rev.dense_axis(rev.axis(a)) for a in dem.SIZE)
    ix=np.clip(np.searchsorted(x,X,side="right")-1,0,len(x)-2)
    iz=np.clip(np.searchsorted(z,Z,side="right")-1,0,len(z)-2)
    u=np.clip((X-x[ix])/(x[ix+1]-x[ix]),0,1)
    v=np.clip((Z-z[iz])/(z[iz+1]-z[iz]),0,1)
    a,b,c,d=grid[iz,ix],grid[iz,ix+1],grid[iz+1,ix],grid[iz+1,ix+1]
    return np.where(u+v<=1,a+(b-a)*u+(c-a)*v,d+(c-d)*(1-u)+(b-d)*(1-v))


def protected_grid(x,z,X,Z,city):
    # Deliberately conservative. Exclude all T3-modified/partial sectors,
    # including T5 bridge owner 776. Rasterized source plan layers are only
    # exclusion masks, not claims about clearance or current collision.
    txt=FILES["T3"].read_text("utf-8-sig")
    def field(name):
        return np.frombuffer(base64.b64decode(re.search(r'^'+name+r' = PackedByteArray\("(.*?)"\)$',txt,re.M)[1]),dtype=np.uint8)
    flags=field("flags"); modified=field("modified_tiles")
    sx=np.floor((X+dem.SIZE[0]/2)/500).astype(int); sz=np.floor((Z+dem.SIZE[1]/2)/500).astype(int)
    valid=(sx>=0)&(sx<40)&(sz>=0)&(sz<43)
    i=np.clip(sz,0,42)*40+np.clip(sx,0,39)
    terrain_ok=valid&(flags[i]==1)&(modified[i]==0)&(i!=776)&city
    # Coordinates are local X/Z (increasing rows go south). Rasterio accepts
    # a positive row scale for the local numerical plane.
    transform=Affine(STEP,0,x[0]-STEP/2,0,STEP,z[0]-STEP/2)
    with gzip.open(FILES["footprints"],"rt",encoding="utf-8") as f:
        buildings=json.load(f)["tiles"]
    with gzip.open(FILES["road_source"],"rt",encoding="utf-8") as f:
        roads=json.load(f)
    shapes=[]
    for group in buildings.values():
        for record in group:
            for _,_,rings in record[-1]:
                p=shapely.make_valid(Polygon(rings[0],rings[1:]))
                if not p.is_empty and p.area>0:shapes.append(p)
    for road in roads:
        pts=road["geometry_xz"]
        if len(pts)<2:continue
        line=LineString(pts)
        width=road["classification"].get("width_candidate_m") or 0
        shapes.append(line.buffer(max(1.0,width/2),quad_segs=2))
    obstacles=rasterize(((s,1) for s in shapes),out_shape=X.shape,transform=transform,all_touched=True,dtype="uint8")!=0
    safe_dist=ndi.distance_transform_edt(~obstacles,sampling=STEP)
    terrain_dist=ndi.distance_transform_edt(terrain_ok,sampling=STEP)
    allowed=terrain_ok&(safe_dist>=75)&(terrain_dist>=75)
    fade=np.clip((safe_dist-75)/100,0,1)*np.clip((terrain_dist-75)/100,0,1)
    return allowed,fade,terrain_ok,obstacles


def grade_gate(base, delta):
    # Reject a connected tentative correction if it makes any grid edge
    # >5 percentage points steeper. No global regrading, no protected edits.
    labels,num=ndi.label(delta>1e-5,structure=np.ones((3,3),dtype=np.uint8))
    rejected=set()
    candidate=base-delta
    for axis in (0,1):
        diff=(np.abs(np.diff(candidate,axis=axis))-np.abs(np.diff(base,axis=axis)))*100/STEP
        bad=diff>5.0+1e-8
        lo,hi=(labels[:-1],labels[1:]) if axis==0 else (labels[:,:-1],labels[:,1:])
        rejected.update(int(v) for v in np.unique(np.r_[lo[bad],hi[bad]]) if v)
    accepted=delta.copy()
    if rejected:accepted[np.isin(labels,list(rejected))]=0
    after=base-accepted
    max_increase=max(float(np.max((np.abs(np.diff(after,axis=a))-np.abs(np.diff(base,axis=a)))*100/STEP)) for a in (0,1))
    assert max_increase<=5.0+1e-7
    return accepted,{"tentative_components":int(num),"rejected_components":len(rejected),"remaining_components":int(num-len(rejected)),"max_grade_increase_pp":max_increase}


def sample_grid(grid, x,z,px,pz):
    return ndi.map_coordinates(grid,[(pz-z[0])/STEP,(px-x[0])/STEP],order=1,prefilter=False)


def metric(pred, ref, mask=None):
    if mask is None:mask=np.ones(len(ref),bool)
    e=(pred-ref)[mask]; a=np.abs(e)
    return {"n":int(len(e)),"median_abs_m":float(np.median(a)),"mae_m":float(np.mean(a)),"rmse_m":float(np.sqrt(np.mean(e**2))),"p95_abs_m":float(np.quantile(a,.95)),"max_abs_m":float(a.max())}


def locate_candidates(delta,x,z,controls):
    from scipy.spatial import cKDTree
    labels,count=ndi.label(delta>1e-5,structure=np.ones((3,3),dtype=np.uint8))
    tree=cKDTree(controls)
    result=[]
    for i in range(1,count+1):
        iz,ix=np.where(labels==i)
        xy=np.c_[x[ix],z[iz]]
        values=delta[iz,ix]
        distances,nearest=tree.query(xy)
        strongest=int(np.argmax(values))
        closest=int(np.argmin(distances))
        peak=xy[strongest]
        lon,lat=dem.proj(peak[0]+dem.CENTER[0],dem.CENTER[1]-peak[1],inverse=True)
        result.append({
            "cluster":i,"nodes":int(len(values)),"max_lowering_m":float(values.max()),
            "peak_xz":peak.tolist(),"peak_lonlat":[float(lon),float(lat)],
            "nearest_control_m":float(distances[closest]),"nearest_control_index":int(nearest[closest]),
        })
    return {
        "count":int(count),
        "within_control_radius_m":{str(d):sum(r["nearest_control_m"]<=d for r in result) for d in (75,150,300)},
        "clusters":sorted(result,key=lambda r:r["nearest_control_m"]),
    }


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--stage",action="store_true",help="Save separate diagnostic NPZ and JSON in build/tomsk_t7_beamng; never Godot files.")
    args=parser.parse_args()
    before={k:sha(p) for k,p in FILES.items()}
    syn=synthetic_checks()
    x,z,X,Z,lon,lat,raw=raw_grid()
    filtered=morphology_ground(raw,STEP)
    base=t2_at(X,Z)
    with rasterio.open(FILES["GEDTM"]) as ds:
        cols,rows=(~ds.transform)*(lon,lat)
        dtm=ndi.map_coordinates(ds.read(1),[rows-.5,cols-.5],order=1,prefilter=False,mode="constant",cval=np.nan)
    _,poly,_=rev.outline()
    city=shapely.contains_xy(poly,X,Z)
    allowed,fade,terrain_ok,obstacles=protected_grid(x,z,X,Z,city)
    # Agreement of two models is corroboration, NOT independent evidence:
    # both ultimately draw on satellite DSM products. Use limited correction
    # and keep the result as a diagnostic candidate only.
    lower=np.minimum(base-filtered,base-dtm)
    lower=np.where(np.isfinite(lower),np.maximum(lower,0),0)
    strength=np.clip((lower-2.0)/4.0,0,1)
    delta=np.where(allowed,np.minimum(lower,3.0)*strength*fade,0.0)
    accepted,gate=grade_gate(base,delta)
    assert not np.any(accepted[~allowed]>0)
    rows=list(csv.DictReader(FILES["ATL08"].open(encoding="utf-8",newline="")))
    ll=np.array([[float(r["longitude"]),float(r["latitude"])] for r in rows])
    east,north=dem.proj(ll[:,0],ll[:,1])
    px=east-dem.CENTER[0]; pz=dem.CENTER[1]-north
    ref=np.array([float(r["H_egm2008"]) for r in rows])
    t2=np.array([float(r["T2"]) for r in rows])
    gedtm=np.array([float(r["GEDTM30"]) for r in rows])
    f=sample_grid(filtered,x,z,px,pz)
    c=t2-sample_grid(accepted,x,z,px,pz)
    veg=np.array([5<=float(r["canopy"])<100 for r in rows])
    models={"T2":t2,"GEDTM30":gedtm,"morphology_only":f,"protected_diagnostic":c}
    tracks=np.array([r["file"][21:25] for r in rows])
    result={
       "status":"diagnostic_only_no_runtime_patch",
       "upstream_commit":PIN,
       "spacing_m":STEP,"synthetic":syn,
       "inputs_sha256":before,
       "whole_sample":{k:metric(v,ref) for k,v in models.items()},
       "vegetated_sample":{k:metric(v,ref,veg) for k,v in models.items()},
       "other_sample":{k:metric(v,ref,~veg) for k,v in models.items()},
       "track_sample":{t:{k:metric(v,ref,tracks==t) for k,v in models.items()} for t in sorted(set(tracks))},
       "candidate_sample_changed":int(np.sum(np.abs(c-t2)>1e-5)),
       "candidate_sample_changes":[{"index":i,"lonlat":ll[i].tolist(),"delta_m":float(t2[i]-c[i]),"prior_error_m":float(t2[i]-ref[i]),"after_error_m":float(c[i]-ref[i])} for i in range(len(ref)) if abs(c[i]-t2[i])>1e-5],
       "candidate_clusters":locate_candidates(accepted,x,z,np.c_[px,pz]),
       "candidate_sample_worsened_gt1mm":int(np.sum(np.abs(c-ref)>np.abs(t2-ref)+0.001)),
       "morphology_sample_worsened_gt1mm":int(np.sum(np.abs(f-ref)>np.abs(t2-ref)+0.001)),
       "spatial":{
           "city_grid_nodes":int(city.sum()),"unmodified_full_T3_nodes":int(terrain_ok.sum()),
           "protected_allowed_grid_nodes":int(allowed.sum()),"obstacle_grid_nodes":int(obstacles.sum()),
           "raw_morphology_cut_gt1m_city_nodes":int(((raw-filtered>1)&city).sum()),
           "raw_morphology_city_cut_quantiles_m":[float(a) for a in np.percentile((raw-filtered)[city],[50,95,99,100])],
           "tentative_changed_nodes":int((delta>1e-5).sum()),"accepted_diagnostic_nodes":int((accepted>1e-5).sum()),
           "max_accepted_delta_m":float(accepted.max()),**gate,
       },
       "limits":"94 previous ATL08 controls, not new independent validation; grid slope gate not actual Godot collision; protected mask conservative, no terrain patch emitted to runtime."
    }
    assert {k:sha(p) for k,p in FILES.items()}==before
    if args.stage:
        out=ROOT/"build/tomsk_t7_beamng"
        out.mkdir(exist_ok=True)
        np.savez_compressed(out/"candidate-diagnostic.npz",x=x,z=z,t2=base.astype(np.float32),raw=raw.astype(np.float32),morphology=filtered.astype(np.float32),allowed=allowed,delta=accepted.astype(np.float32))
        (out/"report.json").write_text(json.dumps(result,ensure_ascii=False,indent=2)+"\n",encoding="utf-8")
    print(json.dumps(result,ensure_ascii=False,indent=2))


if __name__=="__main__":
    main()

