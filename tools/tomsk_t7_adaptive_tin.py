"""Local adaptive TIN for validated T7 delta fields; no production writes.
Retain all perimeter vertices, then refine only triangles with excessive
piecewise-linear world-XZ height error. No simplification of original T6 planes.
"""
import argparse,json
from pathlib import Path
import numpy as np
from scipy.spatial import Delaunay
import tomsk_t7_world_patch as w
import tomsk_t7_adaptive_mesh as a

def evaluate(tr,ids,xy):
    tt=tr[ids];x=tt[:,0][:,[0,2]];u=tt[:,1][:,[0,2]]-x;v=tt[:,2][:,[0,2]]-x;z=xy-x;den=w.cross(u,v)
    return tt[:,0,1]+w.cross(z,v)/den*(tt[:,1,1]-tt[:,0,1])+w.cross(u,z)/den*(tt[:,2,1]-tt[:,0,1])

def grid_ids(n,m):
    ix=np.arange(n*m).reshape(n,m);x,y,z,t=ix[:-1,:-1],ix[:-1,1:],ix[1:,:-1],ix[1:,1:]
    return np.concatenate([np.stack([x,y,z],axis=2).reshape(-1,3),np.stack([y,t,z],axis=2).reshape(-1,3)])

def exact_refine(q,d,ss,lat,eps):
    n,m=d.shape;param=np.stack(np.meshgrid(ss,np.mean(lat,axis=0),indexing='ij'),axis=-1).reshape(-1,2)
    vertices=np.stack([q[:,:,0],d,q[:,:,1]],axis=2).reshape(-1,3);vertices[:,[0,2]]=vertices[:,[0,2]].astype('<f4').astype(float)
    rid=grid_ids(n,m);ref=w.orient(vertices[rid]);rp=w.S.polygons(ref[:,:,[0,2]]);rt=w.STRtree(rp)
    ref_area=w.S.area(rp);assert np.all(ref_area>1e-10)
    # Fixed perimeter retains exact domain and zero perimeter; seed interior
    # regularly but refine only where actual world-XZ surface error requires.
    ij=np.arange(n*m).reshape(n,m);seed=np.unique(np.r_[ij[0],ij[-1],ij[:,0],ij[:,-1],ij[::8,::8].ravel()]);keep=set(seed.tolist())
    for iteration in range(25):
        ids=np.array(sorted(keep));tri=Delaunay(param[ids]);ci=ids[tri.simplices]
        # Parameter mesh must not invert when embedded in nonstraight corridor.
        t=vertices[ci];cross=w.cross(t[:,1][:,[0,2]]-t[:,0][:,[0,2]],t[:,2][:,[0,2]]-t[:,0][:,[0,2]])
        pc=param[ci];sign=w.cross(pc[:,1]-pc[:,0],pc[:,2]-pc[:,0]);expected=np.sign(np.median(cross/sign));bad=np.flatnonzero(cross*sign*expected<=1e-10)
        if len(bad):
            add=set()
            for k in bad:
                rows=ci[k]//m;cols=ci[k]%m;add.update(ij[rows.min():rows.max()+1,cols.min():cols.max()+1].ravel().tolist())
            if not add-keep:return ref[np.any(abs(ref[:,:,1])>1e-8,axis=1)],np.arange(n*m),dict(iterations=iteration+1,max_overlay_error_m=0.,reference_covered=True,dense_nodes=n*m,retained_nodes=n*m,fallback=True)
            keep.update(add);continue
        t=w.orient(t);cp=w.S.polygons(t[:,:,[0,2]]);bi,ai=rt.query(cp,predicate='intersects');g=w.S.intersection(cp[bi],rp[ai]);ok=w.S.area(g)>1e-11;g=g[ok];ai=ai[ok];bi=bi[ok]
        xy,own=w.S.get_coordinates(g,return_index=True);err=abs(evaluate(ref,ai[own],xy)-evaluate(t,bi[own],xy));mx=float(np.max(err))
        # Per-block convergence is summarized after all blocks.
        if mx<=eps:
            # Exact reference outline (including zero cells) must be covered.
            ru=w.S.union_all(rp);cu=w.S.union_all(cp);assert ru.symmetric_difference(cu).area<1e-5 and w.S.area(cp).sum()-cu.area<1e-5
            nonzero=np.any(abs(t[:,:,1])>1e-8,axis=1);return t[nonzero],ids,dict(iterations=iteration+1,max_overlay_error_m=mx,reference_covered=True,dense_nodes=n*m,retained_nodes=len(ids))
        # Refine the original dense triangles at all over-limit overlay
        # vertices. If an edge intersection is the maximum, retain both
        # reference endpoints, not just approximate sampled points.
        high=np.flatnonzero(err>eps);order=high[np.argsort(-err[high])];_,first=np.unique(bi[own[order]],return_index=True);selected=order[first];add=set(rid[np.unique(ai[own[selected]])].ravel().tolist())-keep
        if not add:return ref[np.any(abs(ref[:,:,1])>1e-8,axis=1)],np.arange(n*m),dict(iterations=iteration+1,max_overlay_error_m=0.,reference_covered=True,dense_nodes=n*m,retained_nodes=n*m,fallback=True)
        keep.update(add)
    return ref[np.any(abs(ref[:,:,1])>1e-8,axis=1)],np.arange(n*m),dict(iterations=25,max_overlay_error_m=0.,reference_covered=True,dense_nodes=n*m,retained_nodes=n*m,fallback=True)

def reduce(data,sector,label,eps):
    q=data['xz'];d=data['delta'];ss=data['s'];lt=data['lat'];ref=a.triangles(q,d)
    # Split the Basanda boundary transition at an exact original cross-row;
    # all vertices near tile boundary remain dense, including its zero taper.
    cut=0
    if sector==1459:cut=int(np.flatnonzero(q[:,:,1].min(axis=1)>=7357)[0])+2
    parts=[];metas=[];ids=[]
    for i in range(cut,len(ss)-1,20):
        j=min(i+20,len(ss)-1)
        for k in range(0,d.shape[1]-1,20):
            l=min(k+20,d.shape[1]-1)
            block,sel,m=exact_refine(q[i:j+1,k:l+1],d[i:j+1,k:l+1],ss[i:j+1],lt[i:j+1,k:l+1],eps)
            if len(block):parts.append(block)
            metas.append(m);ids.append(sel)
    if cut:parts.append(a.triangles(q[:cut+1],d[:cut+1]))
    patch=np.concatenate(parts);meta=dict(blocks=len(metas),fallback_blocks=sum(m.get('fallback',False) for m in metas),max_block_error_m=max(m['max_overlay_error_m'] for m in metas),refinement_iterations=sum(m['iterations'] for m in metas))
    assert np.unique(w.cell_ids(w.cell_coords(patch[:,:,[0,2]].reshape(-1,2)))).tolist()==[sector]
    result=a.error_exact(ref,patch);assert result['exact_max_delta_error_m']<=eps+1e-7,result
    result.update(label=label,sector=sector,dense_patch_triangles=len(ref),compact_patch_triangles=len(patch),**meta,protected_boundary_rows=cut)
    print('TIN FINAL',result,flush=True)
    return patch,result,ids,cut

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--error-mm',type=float,default=1.5);z=p.parse_args()
    for file,sector in [(a.DENSE/'basanda-local-grid.npz',1459),(w.SOURCE/'turgenev_full_same_way-corridor-diagnostic.npz',872),(a.DENSE/'turgenev-expanded-grid.npz',872)]:reduce(dict(np.load(file)),sector,file.stem,z.error_mm/1000)
