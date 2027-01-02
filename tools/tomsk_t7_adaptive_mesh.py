"""Conservative adaptive strip remesh for T7; exact XY-plane delta overlay error.
RDP-style row/column coarsening with independent geometric error thresholds.
Only dry, existing staged corrections are simplified; original T6 is untouched.
"""
import argparse,json,math,sys
from pathlib import Path
import numpy as np
import tomsk_t7_world_patch as w
DENSE=w.OUT.parent/'patch-expanded'

def triangles(q,d):
    v=np.stack([q[:,:,0],d,q[:,:,1]],axis=2);a,b,c,e=v[:-1,:-1],v[:-1,1:],v[1:,:-1],v[1:,1:]
    t=np.concatenate([np.stack([a,b,c],axis=2).reshape(-1,3,3),np.stack([b,e,c],axis=2).reshape(-1,3,3)])
    t=t[np.any(abs(t[:,:,1])>1e-8,axis=1)];t[:,:,[0,2]]=t[:,:,[0,2]].astype('<f4').astype(float)
    t=w.orient(t);return t

def choose(axis,q,d,dist,height_tol,xy_tol,span,forced):
    if axis==1:q=q.transpose(1,0,2);d=d.T
    keep=set([0,len(dist)-1,*forced]);stack=list(zip(sorted(keep)[:-1],sorted(keep)[1:]))
    while stack:
        a,b=stack.pop()
        if b<=a+1:continue
        t=(dist[a+1:b]-dist[a])/(dist[b]-dist[a]);x=q[a][None,:,:]+t[:,None,None]*(q[b]-q[a])[None,:,:];y=d[a][None,:]+t[:,None]*(d[b]-d[a])[None,:]
        err=np.maximum(np.max(abs(y-d[a+1:b]),axis=1)/height_tol,np.max(np.linalg.norm(x-q[a+1:b],axis=-1),axis=1)/xy_tol)
        k=int(np.argmax(err))+a+1
        if np.max(err)<=1 and dist[b]-dist[a]<=span:continue
        if np.max(err)<=1:k=(a+b)//2
        keep.add(k);stack.extend(((a,k),(k,b)))
    return np.array(sorted(keep))

def error_exact(ref,t):
    # The difference of two linear surfaces attains extrema at vertices of
    # their projected triangle intersections. Include outside pieces vs 0.
    a=w.S.polygons(ref[:,:,[0,2]]);b=w.S.polygons(t[:,:,[0,2]]);au=w.S.union_all(a);bu=w.S.union_all(b)
    assert w.S.area(b).sum()-bu.area<1e-6
    ia,ib=w.STRtree(b).query(a,predicate='intersects');g=w.S.intersection(a[ia],b[ib]);ok=w.S.area(g)>1e-11;g=g[ok];ia=ia[ok];ib=ib[ok]
    xyz,owner=w.S.get_coordinates(g,return_index=True)
    def evaluate(tr,ids,xy):
        tt=tr[ids];a=tt[:,0][:,[0,2]];u=tt[:,1][:,[0,2]]-a;v=tt[:,2][:,[0,2]]-a;z=xy-a;den=w.cross(u,v)
        return tt[:,0,1]+w.cross(z,v)/den*(tt[:,1,1]-tt[:,0,1])+w.cross(u,z)/den*(tt[:,2,1]-tt[:,0,1])
    err=abs(evaluate(ref,ia[owner],xyz)-evaluate(t,ib[owner],xyz));extra=[]
    for polys,tri,union in [(a,ref,bu),(b,t,au)]:
        g=w.S.difference(polys,union);parts,ids=w.parts(g,np.arange(len(g)));xyz0,own=w.S.get_coordinates(parts,return_index=True)
        if len(xyz0):extra.append(abs(evaluate(tri,ids[own],xyz0)))
    err=np.concatenate([err,*extra]);return dict(exact_max_delta_error_m=float(np.max(err)),overlay_vertices=len(err),p95_error_m=float(np.quantile(err,.95)),added_footprint_m2=float(bu.difference(au).area),removed_footprint_m2=float(au.difference(bu).area))

def reduce(data,sector,label,eps):
    q=data['xz'];d=data['delta'];ss=data['s'];lt=data['lat'];lateral=np.mean(lt,axis=0);ref=triangles(q,d)
    # Keep road centre and retain densely sampled first rows where the sector
    # boundary cuts the Basanda outer strip; no cross-tile modification.
    force=np.flatnonzero(q[:,:,1].min(axis=1)<7360) if sector==1459 else []
    rows=choose(0,q,d,ss,eps/3,.025,2.0 if sector==1459 else 8.0,force)
    cols=choose(1,q,d,lateral,eps/3,.025,2.0,[32])
    t=triangles(q[rows][:,cols],d[rows][:,cols]);ids=w.cell_ids(w.cell_coords(t[:,:,[0,2]].reshape(-1,2)))
    # If sector edge was crossed because a large cell spans the zero taper,
    # restore original columns near the edge. Globally enforce the same cap.
    if np.any(ids!=sector):
        cols=np.arange(q.shape[1]);t=triangles(q[rows][:,cols],d[rows][:,cols]);ids=w.cell_ids(w.cell_coords(t[:,:,[0,2]].reshape(-1,2)))
    assert np.all(ids==sector),(label,np.unique(ids))
    report=error_exact(ref,t);report.update(label=label,sector=sector,dense_patch_triangles=len(ref),compact_patch_triangles=len(t),dense_rows=q.shape[0],dense_columns=q.shape[1],rows=len(rows),columns=len(cols),requested_error_m=eps)
    print('ADAPT',report,flush=True)
    return t,report,rows,cols

def inspect(eps):
    for f,sec in [(DENSE/'basanda-local-grid.npz',1459),(w.SOURCE/'turgenev_full_same_way-corridor-diagnostic.npz',872),(DENSE/'turgenev-expanded-grid.npz',872)]:
        reduce(dict(np.load(f)),sec,f.stem,eps)

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--error-mm',type=float,default=1.0);a=p.parse_args();inspect(a.error_mm/1000)
