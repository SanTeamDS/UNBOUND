"""Exact projected STRtree cross-check of all district-opt T7 centers.
Independent of runtime fine bins and full-city slow reference check."""
import math,collections,time
import numpy as np
import tomsk_t7_city_terrain_audit as ta
import tomsk_t7_world_patch as w
import shapely as S
from geometry_core import Surfaces
O=ta.O
class Height:
 def __init__(self,a):
  a=np.asarray(a,float);xy=a[:,:,[0,2]];u=xy[:,1]-xy[:,0];v=xy[:,2]-xy[:,0];den=w.cross(u,v);ok=abs(den)>1e-10
  self.a=a[ok];self.xy=xy[ok];self.u=u[ok];self.v=v[ok];self.den=den[ok];self.tree=S.STRtree(S.polygons(self.xy))
 def query(self,q):
  k,i=self.tree.query(S.points(q),predicate='intersects')
  out=np.full(len(q),-np.inf)
  if len(k):
   f=q[k]-self.xy[i,0];x=w.cross(f,self.v[i])/self.den[i];z=w.cross(self.u[i],f)/self.den[i]
   hh=self.a[i,0,1]+x*(self.a[i,1,1]-self.a[i,0,1])+z*(self.a[i,2,1]-self.a[i,0,1]);np.maximum.at(out,k,hh)
  out[~np.isfinite(out)]=np.nan;return out
def main():
 t0=time.time();s=Surfaces(use_t5_bridge=True);phy={int(k):ta.vd.decode(v) for k,v in ta.read(ta.T/'TomskT7Terrain.json').items()};vis={int(k):ta.vd.decode(v) for k,v in ta.read(ta.T/'TomskT7TerrainVisual.json').items()};checks=[];fixtures=[]
 for id in sorted(phy):
  a,b=phy[id],vis[id];ia=Height(a);ib=Height(b);rows=[]
  for tag,arr in [('physics_centers',a),('visual_centers',b)]:
   cc=arr.mean(axis=1);q=cc[:,[0,2]];p=ia.query(q);v=ib.query(q);pv=abs(p-s.grid(q));hh=abs(p-v)
   rows.append({'set':tag,'count':len(q),'missing_physical':int((~np.isfinite(p)).sum()),'missing_visual':int((~np.isfinite(v)).sum()),'physical_vs_visual_m':ta.stats(hh),'physical_vs_base_m':ta.stats(pv)})
   for j in np.argsort(np.nan_to_num(hh,nan=1e9))[-8:]:
    fixtures.append({'sector':id,'xz':q[j].tolist(),'expected_physical_y':float(p[j]) if np.isfinite(p[j]) else None,'visual_y':float(v[j]) if np.isfinite(v[j]) else None,'sample_type':tag})
  checks.append({'sector':id,'sets':rows});print(id,rows,flush=True)
 ta.save(O/'t7-surface-fast-checks.json',checks);ta.save(O/'t7-surface-fast-fixture.json',{'probes':fixtures})
 dry=ta.read(O/'dry-sectors.json');seams=ta.read(O/'seam-sectors.json');summ={'dry_sector_count':len(dry),'dry_expected_m2':sum(x['expected_m2'] for x in dry),'dry_nonbridge_critical_holes_m2':sum(x['critical_hole_m2'] for x in dry if not x['bridge']),'dry_nonbridge_critical_outside_m2':sum(x['critical_outside_m2'] for x in dry if not x['bridge']),'dry_overlap_m2':sum(x['overlap_m2'] for x in dry),'dry_tile_fixture_count':len(ta.read(O/'city-tile-fixture.json')['probes']),'seams':{mode:{'probes':sum(x['n'] for x in seams if x['mode']==mode),'missing':sum(x['missing'] for x in seams if x['mode']==mode),'max_error_m':max(x['max_delta_m'] for x in seams if x['mode']==mode and x['max_delta_m'] is not None)} for mode in ('T6','T7')},'T7':checks,'elapsed_fast_s':time.time()-t0,'hashes':s.hashes}
 ta.save(O/'city-terrain-summary-fast.json',summ);print('Done',summ['seams'],flush=True)
if __name__=='__main__':main()

