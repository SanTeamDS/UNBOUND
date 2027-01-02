"""District-specific compact blocks fail closed at every protected feature.
Dense validated geometry is retained wherever TIN connects across a zero mask.
"""
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t7_adaptive_mesh as a
import tomsk_t7_adaptive_tin as tin

def overlap(tri,edge,roadtree,roadids,buildtree):
 if not len(tri):return 0.0
 u=w.S.union_all(w.S.polygons(tri[:,:,[0,2]]));hits=roadtree.query(u,predicate='intersects');other=hits[roadids[hits]!=edge];bh=buildtree.query(u,predicate='intersects')
 return sum(float(u.intersection(roadtree.geometries[j]).area) for j in other)+sum(float(u.intersection(buildtree.geometries[j]).area) for j in bh)

def reduce(data,sector,label,eps,edge,roadtree,roadids,buildtree,protect_core):
 q=data['xz'];d=data['delta'];ss=data['s'];lt=data['lat'];core=data['core'];ref=a.triangles(q,d)
 left=int(np.flatnonzero(np.all(lt<=-core[:,None],axis=0))[-1]);right=int(np.flatnonzero(np.all(lt>=core[:,None],axis=0))[0]);parts=[];metas=[];mask_fallback=0
 if protect_core:parts.append(a.triangles(q[:,left:right+1],d[:,left:right+1]));cols=[(0,left),(right,d.shape[1]-1)]
 else:cols=[(k,min(k+20,d.shape[1]-1)) for k in range(0,d.shape[1]-1,20)]
 for i in range(0,len(ss)-1,20):
  j=min(i+20,len(ss)-1)
  for k,l in cols:
   block,sel,m=tin.exact_refine(q[i:j+1,k:l+1],d[i:j+1,k:l+1],ss[i:j+1],lt[i:j+1,k:l+1],eps)
   if overlap(block,edge,roadtree,roadids,buildtree)>1e-8:
    block=a.triangles(q[i:j+1,k:l+1],d[i:j+1,k:l+1]);assert overlap(block,edge,roadtree,roadids,buildtree)<1e-8;mask_fallback+=1
   if len(block):parts.append(block)
   metas.append(m)
 patch=np.concatenate(parts);assert np.unique(w.cell_ids(w.cell_coords(patch[:,:,[0,2]].reshape(-1,2)))).tolist()==[sector]
 hazard=overlap(patch,edge,roadtree,roadids,buildtree);assert hazard<1e-8,(label,hazard)
 result=a.error_exact(ref,patch);assert result['exact_max_delta_error_m']<=eps+1e-7,result
 result.update(label=label,sector=sector,dense_patch_triangles=len(ref),compact_patch_triangles=len(patch),protected_core=protect_core,blocks=len(metas),fallback_blocks=sum(m.get('fallback',False) for m in metas),protected_mask_fallback_blocks=mask_fallback,protected_overlap_m2=hazard)
 print('SAFE TIN',result,flush=True);return patch,result,None,None
