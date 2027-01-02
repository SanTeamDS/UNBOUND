"""Deeper bank diagnostics: identify source topology vs packed ring boundary, check overlapping projections."""
import json,collections
import numpy as np
import tomsk_t7_city_terrain_audit as ta
import tomsk_t7_world_patch as w
import tomsk_water as tw
import shapely as S
from geometry_core import Surfaces
from pathlib import Path
O=ta.O
s=Surfaces(use_t5_bridge=True);a=s.bank.tri;cc=a.mean(axis=1);q=cc[:,[0,2]]
d=S.distance(S.points(q),s.wet.boundary);ind=np.flatnonzero(d>2.05);area=np.abs(w.cross(a[:,1][:,[0,2]]-a[:,0][:,[0,2]],a[:,2][:,[0,2]]-a[:,0][:,[0,2]]))/2
print('bank centers >2.05m (resource boundary)',len(ind),'area',float(area[ind].sum()),'max',d.max(),flush=True)
t=tw.Terrain();_,features,_,_,sourcewet=tw.ingest(t)
qd=q[ind];sd=S.distance(S.points(qd),sourcewet.boundary);srccases=[]
for k,ss in zip(ind,sd):
 if d[k]>4 or ss>2.05:srccases.append({'triangle':int(k),'xz':q[k].tolist(),'packed_boundary_distance_m':float(d[k]),'source_boundary_distance_m':float(ss),'area_m2':float(area[k]),'inside_source_wet':bool(sourcewet.intersects(S.Point(q[k])))})
print('source width >2.05m',int((sd>2.05).sum()),'max source',float(sd.max()),'packed discrepancy >4m',len(srccases),flush=True)
# Runtime triangle projection positive-area overlaps. Pairwise projected
# geometries and width-qualified overlapping regions, then exact plane heights.
out={}
for name,idx in [('bank',s.bank),('water',s.water)]:
 a=idx.tri;pp=S.polygons(a[:,:,[0,2]]);tree=S.STRtree(pp);pairs=tree.query(pp,predicate='intersects');m=(pairs[0]<pairs[1]);u,v=pairs[:,m];over=S.intersection(pp[u],pp[v]);ar=S.area(over);good=ar>1e-8;u,v,over,ar=u[good],v[good],over[good],ar[good];crit=~S.is_empty(S.buffer(over,-.002));rows=[]
 for i in np.flatnonzero(crit):
  pt=S.buffer(over[i],-.002).representative_point();q0=np.array([[pt.x,pt.y]]);h0=ta.direct_height(a[u[i]:u[i]+1],q0)[0];h1=ta.direct_height(a[v[i]:v[i]+1],q0)[0]
  rows.append({'pair':[int(u[i]),int(v[i])],'projected_area_m2':float(ar[i]),'xz':[pt.x,pt.y],'height_delta_m':float(abs(h0-h1))})
 out[name]={'positive_area_pairs':len(ar),'sum_pair_overlap_m2':float(ar.sum()),'width_gt_4mm_pairs':int(crit.sum()),'width_gt_4mm_pair_area_m2':float(ar[crit].sum()),'max_height_delta_width_gt4mm_m':max((r['height_delta_m'] for r in rows),default=0),'rows':rows}
 print(name,{k:v for k,v in out[name].items() if k!='rows'},flush=True)
bad=ta.read(O/'bank-height-cases.json')
rep={'packed_mask_apparent_bank_width_gt2_05_count':len(ind),'packed_mask_apparent_bank_width_gt2_05_area_m2':float(area[ind].sum()),'source_wet_boundary_max_distance_m':float(sd.max()),'source_width_gt2_05_count':int((sd>2.05).sum()),'source_width_gt2_05_area_m2':float(area[ind][sd>2.05].sum()),'source_wet_mask_issues':srccases,'bank_centroids_missing_water_query_count':len(bad),'bank_centroids_missing_water_query_max_distance_to_packed_wet_m':max(x['distance_wet_boundary_m'] for x in bad),'overlap_pair_check':out}
ta.save(O/'hydro-deep-diagnostic.json',rep);print('finished hydro deep',flush=True)

