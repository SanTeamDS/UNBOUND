"""T7 localized wheel-track-scale smoothing diagnostic, no production edits.
Geometry-only method fixed before driving: 0.5m grid, 5m longitudinal Gaussian,
0.18m cap, 8m C2 endpoint fade, road-width lateral support and 3m C2 sector fade.
"""
from pathlib import Path
import sys,json
import numpy as np
import tomsk_t7_world_patch as w
from scipy.ndimage import gaussian_filter1d

def smooth5(t):
    t=np.clip(t,0,1);return t**3*(10+t*(-15+6*t))

original=w.patch_from_strip

def trial(file,s,basanda_scale=1.):
    if not file.name.startswith('basandayskaya'):return original(file,s,basanda_scale)
    old=dict(np.load(file)); ss=old['s']; u=np.linspace(-1,1,65)
    x=np.linspace(ss[0],ss[-1],int(np.ceil((ss[-1]-ss[0])/.5))+1);ds=x[1]-x[0]
    q=np.stack([np.stack([np.interp(x,ss,old['xz'][:,j,k]) for j in range(len(u))],axis=1) for k in (0,1)],axis=-1)
    lat=np.stack([np.interp(x,ss,old['lat'][:,j]) for j in range(len(u))],axis=1)
    core=np.interp(x,ss,old['core']);center=q[:,32]
    sample=s.sample(q.reshape(-1,2));base=sample['solid_y'].reshape(lat.shape)
    assert np.isfinite(base).all()
    # Smooth each longitudinal track, not just the centreline. Linear edge
    # padding avoids treating the absolute road grade as an artificial bump.
    n=int(np.ceil(15/ds));k=np.arange(1,n+1)[:,None]*ds
    a=(base[3]-base[0])/(3*ds);b=(base[-1]-base[-4])/(3*ds)
    padded=np.concatenate([base[0]-k[::-1]*a,base,base[-1]+k*b])
    target=gaussian_filter1d(padded,5/ds,axis=0,mode='nearest')[n:-n]
    edge=s.gz[(1459//40)*32]
    long=smooth5(np.minimum(x-x[0],x[-1]-x)/8)
    lateral=1-smooth5((abs(lat)-core[:,None])/8)
    boundary=smooth5((q[:,:,1]-edge-1)/3)
    d=np.clip(target-base,-.18,.18)*long[:,None]*lateral*boundary
    modified=abs(d)>1e-8
    assert np.all(sample['solid_kind'].reshape(lat.shape)[modified]==0) and not np.isfinite(sample['water_y'].reshape(lat.shape)[modified]).any()
    inc=np.max(abs(np.diff(base+d,axis=1)/np.diff(lat,axis=1))-abs(np.diff(base,axis=1)/np.diff(lat,axis=1)))
    assert inc<.05,inc
    v=np.stack([q[:,:,0],d,q[:,:,1]],axis=2);a,b,c,e=v[:-1,:-1],v[:-1,1:],v[1:,:-1],v[1:,1:]
    t=np.concatenate([np.stack([a,b,c],axis=2).reshape(-1,3,3),np.stack([b,e,c],axis=2).reshape(-1,3,3)])
    t=t[np.any(abs(t[:,:,1])>1e-8,axis=1)];t[:,:,[0,2]]=t[:,:,[0,2]].astype('<f4').astype(float)
    t=w.orient(t);ids=np.unique(w.cell_ids(w.cell_coords(t[:,:,[0,2]].reshape(-1,2))))
    assert ids.tolist()==[1459] and s.flags[1459]==1 and s.modified[1459]==0,ids
    data=dict(s=x,xz=q,base=base,corrected=base+d,delta=d,lat=lat,center_xz=center,core=core)
    np.savez_compressed(w.OUT/'basanda-local-grid.npz',**data)
    return 1459,t,data,{'file':file.name,'method':'5m Gaussian track-wise','patch_triangles':len(t),'max_delta_m':float(abs(d).max()),'cross_grade_increase_pp':float(inc*100),'step_m':float(ds),'taper_reduction_m':None}

if __name__=='__main__':
    w.OUT=w.OUT.parent/'patch-basanda-local';w.patch_from_strip=trial;w.main()
