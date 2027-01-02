"""Expand T7 Turgen corridor inside validated dry sector 872; keep pilot and local Basanda."""
import json,math
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t7_basanda_local as local

def trial(file,s,scale=1.):
    if file.name.startswith('basandayskaya'):return local.trial(file,s,scale)
    code,prior,data,info=local.original(file,s,scale);assert code==872
    r=next(r for r in json.loads((w.ROOT/'docs/tomsk-t7-road-profiles/profiles.json').read_text('utf8')) if r['name']=='turgenev_full_same_way')
    ss=np.array(r['s_m']);xy=np.array(r['xs_zs']);delta=np.array(r['guarded_y'])-np.array(r['base_y']);width=np.array(r['widths_m'])/2+1
    tangent=np.gradient(xy,axis=0);n=np.c_[-tangent[:,1],tangent[:,0]]/np.linalg.norm(tangent,axis=1)[:,None]
    u=np.linspace(-1,1,65);lat=(width[:,None]+8)*u;q=xy[:,None,:]+n[:,None,:]*lat[:,:,None]
    ids=w.cell_ids(w.cell_coords(q.reshape(-1,2))).reshape(lat.shape)
    valid=np.all(ids==872,axis=1);start=101;end=start
    while end+1<313 and valid[end+1]:end+=1
    assert end-start>170
    ix=slice(start,end+1);q=q[ix];lat=lat[ix];core=width[ix];x=ss[ix];center=xy[ix]
    sample=s.sample(q.reshape(-1,2));base=sample['solid_y'].reshape(lat.shape)
    weight=1-local.smooth5((abs(lat)-core[:,None])/8)
    d=delta[ix,None]*weight*local.smooth5(np.minimum(x-x[0],x[-1]-x)/12)[:,None]
    modified=abs(d)>1e-8
    assert np.isfinite(base).all() and np.all(sample['solid_kind'].reshape(lat.shape)[modified]==0) and not np.isfinite(sample['water_y'].reshape(lat.shape)[modified]).any()
    v=np.stack([q[:,:,0],d,q[:,:,1]],axis=2);a,b,c,e=v[:-1,:-1],v[:-1,1:],v[1:,:-1],v[1:,1:]
    t=np.concatenate([np.stack([a,b,c],axis=2).reshape(-1,3,3),np.stack([b,e,c],axis=2).reshape(-1,3,3)])
    t=t[np.any(abs(t[:,:,1])>1e-8,axis=1)];t[:,:,[0,2]]=t[:,:,[0,2]].astype('<f4').astype(float)
    t=w.orient(t);p=w.S.polygons(t[:,:,[0,2]]);pp=w.S.polygons(prior[:,:,[0,2]])
    pu=w.S.union_all(p);assert w.S.area(p).sum()-pu.area<1e-5 and pu.intersection(w.S.union_all(pp)).area<1e-6
    assert np.unique(w.cell_ids(w.cell_coords(t[:,:,[0,2]].reshape(-1,2)))).tolist()==[872]
    inc=np.max(abs(np.diff(base+d,axis=1)/np.diff(lat,axis=1))-abs(np.diff(base,axis=1)/np.diff(lat,axis=1)))
    assert inc<.05
    np.savez_compressed(w.OUT/'turgenev-expanded-grid.npz',s=x,xz=q,base=base,delta=d,lat=lat,core=core,center_xz=center)
    # Fixed independent longer chord (selected by geometric straightness, not ride data).
    a,b=158,248;aa,bb=xy[a],xy[b];v=bb-aa;L=float(np.linalg.norm(v));norm=np.array([-v[1],v[0]])/L
    path=aa+np.linspace(0,1,401)[:,None]*v;pts=(path[:,None,:]+norm[None,None,:]*np.array([-1.,0,1.])[None,:,None]).reshape(-1,2)
    original_ground=s.sample(pts);assert np.isfinite(original_ground['solid_y']).all() and not np.isfinite(original_ground['water_y']).any()
    runs=[]
    for i,j in [(aa,bb),(bb,aa)]:
        vv=j-i;runs.append(dict(start_xz=i.tolist(),end_xz=j.tolist(),yaw_rad=math.atan2(-vv[0],-vv[1]),distance_m=L,chord_error_m=float(np.max(abs(w.cross(xy[a:b+1]-aa,v)/L))),sector=872))
    (w.OUT/'long-fixture.json').write_text(json.dumps({'runs':runs},indent=2),encoding='utf8')
    info.update(expansion_start_s_m=float(x[0]),expansion_end_s_m=float(x[-1]),expansion_length_m=float(x[-1]-x[0]),expansion_max_delta_m=float(np.max(abs(d))),expansion_cross_grade_increase_pp=float(inc*100),expansion_triangles=len(t))
    return code,np.concatenate([prior,t]),data,info

if __name__=='__main__':
    w.OUT=w.OUT.parent/'patch-expanded';w.patch_from_strip=trial;w.main()
