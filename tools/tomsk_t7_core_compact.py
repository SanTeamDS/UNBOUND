"""Preserve the accepted road core exactly, remesh only the off-core transition.
The 2mm everywhere experiment retained T6 gains but worsened some suspension
rates versus dense T7, so this geometry-only hybrid protects the whole road.
"""
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t7_adaptive_mesh as a
import tomsk_t7_adaptive_tin as tin
import tomsk_t7_compact_world as compact
import shutil

def reduce(data,sector,label,eps):
    q=data['xz'];d=data['delta'];ss=data['s'];lt=data['lat'];core=data['core'];ref=a.triangles(q,d)
    # Full core, inclusive one sample outside the road/shoulder radius.
    left=int(np.flatnonzero(np.all(lt<=-core[:,None],axis=0))[-1]);right=int(np.flatnonzero(np.all(lt>=core[:,None],axis=0))[0]);assert left<32<right
    cut=0
    if sector==1459:cut=int(np.flatnonzero(q[:,:,1].min(axis=1)>=7357)[0])+2
    parts=[];metas=[]
    if cut:parts.append(a.triangles(q[:cut+1],d[:cut+1]))
    parts.append(a.triangles(q[cut:,left:right+1],d[cut:,left:right+1]))
    for i in range(cut,len(ss)-1,20):
        j=min(i+20,len(ss)-1)
        for k,l in [(0,left),(right,d.shape[1]-1)]:
            block,sel,m=tin.exact_refine(q[i:j+1,k:l+1],d[i:j+1,k:l+1],ss[i:j+1],lt[i:j+1,k:l+1],eps)
            if len(block):parts.append(block)
            metas.append(m)
    patch=np.concatenate(parts);assert np.unique(w.cell_ids(w.cell_coords(patch[:,:,[0,2]].reshape(-1,2)))).tolist()==[sector]
    result=a.error_exact(ref,patch);assert result['exact_max_delta_error_m']<=eps+1e-7,result
    result.update(label=label,sector=sector,dense_patch_triangles=len(ref),compact_patch_triangles=len(patch),protected_core_columns=[left,right],protected_core_halfwidth_m=float(np.min(lt[:,right])),protected_boundary_rows=cut,blocks=len(metas),fallback_blocks=sum(m.get('fallback',False) for m in metas),max_block_error_m=max(m['max_overlay_error_m'] for m in metas))
    print('CORE COMPACT',result,flush=True);return patch,result,None,cut

if __name__=='__main__':
    w.OUT=w.OUT.parent/'patch-core-compact';tin.reduce=reduce;w.patch_from_strip=compact.trial;w.main();shutil.copyfile(a.DENSE/'long-fixture.json',w.OUT/'long-fixture.json')
