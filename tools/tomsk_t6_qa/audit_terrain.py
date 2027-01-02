"""T6 terrain/hydro preflight: independent physical mesh vs runtime semantics.
Sampled diagnostics, not a proof of every surface polygon. Output only build/.
"""
from geometry_core import *
from collections import Counter
import time

def dist_stats(a):
    x=np.asarray(a,dtype=float);x=x[np.isfinite(x)]
    return dict(n=int(len(x)),p50=scalar(np.percentile(x,50)) if len(x) else None,p95=scalar(np.percentile(x,95)) if len(x) else None,p99=scalar(np.percentile(x,99)) if len(x) else None,max=scalar(np.max(x)) if len(x) else None)

def stratified(a,limit,rng):
    ix=np.arange(len(a)) if len(a)<=limit else np.sort(rng.choice(len(a),limit,replace=False))
    tri=a[ix];weights=rng.dirichlet([3,3,3],len(tri));pts=np.sum(tri*weights[:,:,None],axis=1)
    return pts[:,[0,2]],pts[:,1]

def report_cases(p,v,mask,score,reason,limit=60):
    ids=np.flatnonzero(mask);order=ids[np.argsort(-np.nan_to_num(score[ids],nan=1e9))]
    rows=[]
    for i in order[:limit]:
        xy=p[i];dist_wet=float(S.distance(S.points(xy),s.wet.boundary));dist_city=float(S.distance(S.points(xy),s.city.boundary));dist_shore=float(S.distance(S.points(xy),s.shore.boundary))
        tile_rem=np.mod(xy-ORIGIN,TILE);dist_tile=float(np.min(np.minimum(tile_rem,TILE-tile_rem)))
        rows.append(dict(reason=reason,xz=xy.tolist(),actual_solid_y=scalar(v['solid_y'][i]),runtime_y=scalar(v['runtime_solid_y'][i]),water_y=scalar(v['water_y'][i]),wet=bool(v['wet'][i]),ocean=bool(v['ocean'][i]),solid_layer=int(v['solid_kind'][i]),dist_wet_m=dist_wet,dist_city_m=dist_city,dist_outer_shore_m=dist_shore,dist_tile_edge_m=dist_tile,rank=scalar(score[i]),classification=('exact_tile_seam_review' if dist_tile<.0005 else ('edge_numeric_review' if min(dist_wet,dist_city,dist_shore)<.01 else 'candidate_actual_geometry'))))
    return rows

if __name__=='__main__':
    t0=time.time();s=Surfaces();rng=np.random.default_rng(20270101)
    report={'hashes':s.hashes,'mesh_counts':s.dry_mesh_stats,'samples':{},'cases':[]}
    pts=[]
    for label,idx,count in [('partial',s.partial,25000),('coast',s.coast,16000),('bank',s.bank,16000),('water',s.water,22000)]:
        p,y=stratified(idx.tri,count,rng);v=s.sample(p)
        actual=v['water_y'] if label=='water' else v['solid_y']
        err=np.abs(actual-y)
        report['samples'][label]={'count':len(p),'height_error_m':dist_stats(err),'missing':int(np.isnan(actual).sum()),'over_0_05m':int((err>.05).sum()),'water_below_solid_overlap_n':int((np.isfinite(v['solid_y'])&np.isfinite(v['water_y'])&(v['solid_y']<v['water_y']-.02)).sum())}
        pts.append(p)
    # Random XZ in city + outside apron and known original seam probes.
    bbox=np.array(s.shore.bounds);r=rng.uniform(bbox[:2],bbox[2:],(80000,2))
    r=r[np.asarray(S.intersects_xy(s.shore,r[:,0],r[:,1]))]
    # Explicit both-sides sector boundary probes, spread over the 1:1 city.
    c=np.array(np.meshgrid(np.arange(COLS),np.arange(ROWS))).reshape(2,-1).T
    seams=[]
    for direction in [0,1]:
        a=ORIGIN+c*TILE+TILE*.5;a[:,direction]-=TILE*.5
        a[:,1-direction]+=rng.uniform(-180,180,len(a))
        for dx in [-.10,-.002,0,.002,.10]:
            b=a.copy();b[:,direction]+=dx;seams.append(b)
    pts.extend([r,np.concatenate(seams),s.city_probes])
    p=np.concatenate(pts);v=s.sample(p)
    solid=v['solid_y'];rt=v['runtime_solid_y'];water=v['water_y']
    finite=np.isfinite(solid);runtime=np.isfinite(rt);wet=v['wet']|v['ocean']
    a=np.abs(solid-rt)
    below=finite&np.isfinite(water)&wet&(solid<water-.02)
    no_floor=(~finite)&runtime
    unreported=finite&~runtime
    large=finite&runtime&(a>.05)
    report['combined']={'sample_count':len(p),'runtime_vs_actual_m':dist_stats(a),'underwater_support_gt_2cm':int(below.sum()),'runtime_finite_actual_absent':int(no_floor.sum()),'actual_solid_runtime_absent':int(unreported.sum()),'runtime_abs_diff_gt_5cm':int(large.sum())}
    report['cases']+=report_cases(p,v,below,water-solid,'underwater_support',100)
    report['cases']+=report_cases(p,v,no_floor,np.ones(len(p)),'runtime_solid_without_mesh',100)
    report['cases']+=report_cases(p,v,unreported,np.ones(len(p)),'mesh_without_runtime_solid',100)
    report['cases']+=report_cases(p,v,large,a,'runtime_mesh_height_mismatch',100)
    report['case_classification']=dict(Counter(c['classification'] for c in report['cases']))
    report['elapsed_s']=time.time()-t0
    write_json(OUT/'terrain-preflight.json',report)
    print(json.dumps({k:v for k,v in report.items() if k!='cases'},ensure_ascii=False,indent=2,default=lambda v:v.item() if isinstance(v,np.generic) else str(v)))
