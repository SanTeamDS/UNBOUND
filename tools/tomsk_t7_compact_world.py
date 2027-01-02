"""Build compact T7 experiment from the accepted dense staged delta fields."""
import json,shutil
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t7_adaptive_mesh as a
import tomsk_t7_adaptive_tin as tin

def trial(file,s,scale=1.):
    is_b=file.name.startswith('basandayskaya');sector=1459 if is_b else 872
    files=[a.DENSE/'basanda-local-grid.npz'] if is_b else [file,a.DENSE/'turgenev-expanded-grid.npz']
    out=[];reports=[];data=None
    for f in files:
        d=dict(np.load(f));t,report,_,_=tin.reduce(d,sector,f.stem,.002)
        # Check actual dry solid samples at all modified vertices and centroids.
        pts=t[:,:,[0,2]].reshape(-1,2);pts=np.r_[pts,t[:,:,[0,2]].mean(axis=1)]
        samp=s.sample(pts);assert np.isfinite(samp['solid_y']).all() and np.all(samp['solid_kind']==0) and not np.isfinite(samp['water_y']).any()
        np.savez_compressed(w.OUT/(f.stem+'-compact.npz'),triangles=t)
        reports.append(report);out.append(t)
        if data is None:data=d
    t=np.concatenate(out);polys=w.S.polygons(t[:,:,[0,2]]);assert w.S.area(polys).sum()-w.S.union_all(polys).area<1e-5
    return sector,t,data,dict(method='local block adaptive TIN, exact 2mm bound',file=file.name,patch_triangles=len(t),max_delta_m=float(np.max(abs(t[:,:,1]))),simplification=reports)

if __name__=='__main__':
    w.OUT=w.OUT.parent/'patch-compact';w.patch_from_strip=trial;w.main()
    shutil.copyfile(a.DENSE/'long-fixture.json',w.OUT/'long-fixture.json')
