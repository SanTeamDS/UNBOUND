"""Compact deterministic runtime probe fixture from independently audited full city.
Terrain support (collision mask 32), water not an invented solid floor."""
import numpy as np
import tomsk_t7_city_terrain_audit as ta
import tomsk_t7_world_patch as w
import shapely as S
from geometry_core import Surfaces
s=Surfaces(use_t5_bridge=True);O=ta.O
rows=ta.read(O/'city-tile-fixture.json')['probes'];selected=[]
# All T7 owners plus provisional bridge sector and evenly separated T6 cells.
for r in rows:
 if r['kind']=='T7' or r['sector'] in s.bridge_sectors:selected.append(r)
for flag in (1,2):
 pool=[r for r in rows if s.flags[r['sector']]==flag and r not in selected and r['expected_solid_y'] is not None]
 selected.extend(pool[i] for i in np.linspace(0,len(pool)-1,16,dtype=int))
out=[{'kind':'bridge_sector_dry' if r['sector'] in s.bridge_sectors else 'dry_'+r['kind'],'sector':r['sector'],'xz':r['xz'],'expect_solid_y':r['expected_solid_y'],'expect_water_y':None,'mask':32} for r in selected]
# Each layer is probed on interior triangle centroids to avoid quantization edges.
for kind,idx in [('coast',s.coast),('bank',s.bank),('water',s.water)]:
 a=idx.tri;cc=a.mean(axis=1);q=cc[:,[0,2]]
 # Pre-select 500 points distributed in packed mesh order, then filter precise.
 ids=np.linspace(0,len(q)-1,500,dtype=int);q=q[ids];cc=cc[ids]
 v=s.sample(q);h=v['solid_y'];wy=v['water_y'];dw=S.distance(S.points(q),s.wet.boundary);dc=S.distance(S.points(q),s.city.boundary)
 if kind=='coast':ok=(v['solid_kind']==2)&np.isfinite(h)&(dw>.2)&(dc>.15)&~v['wet']&~v['ocean']
 elif kind=='bank':ok=(v['solid_kind']==3)&np.isfinite(h)&np.isfinite(wy)&(h-wy>.1)&(dw>.1)
 else:ok=~np.isfinite(h)&np.isfinite(wy)&(dw>2.1)
 keep=np.flatnonzero(ok);assert len(keep)>12,(kind,len(keep))
 for k in keep[np.linspace(0,len(keep)-1,12,dtype=int)]:
  out.append({'kind':kind,'xz':q[k].tolist(),'expect_solid_y':float(h[k]) if np.isfinite(h[k]) else None,'expect_water_y':float(wy[k]) if np.isfinite(wy[k]) else None,'mask':32})
# Deck-only probe where actual T5 bridge query exceeds base ground or water.
a=s.bridge_deck.tri;cc=a.mean(axis=1);q=cc[:,[0,2]];v=s.sample(q);h=s.bridge_deck.query(q,tolerance=1e-5);base=np.maximum(np.nan_to_num(v['grid'],nan=-1e9),np.nan_to_num(v['bank'],nan=-1e9))
ok=np.isfinite(h)&(h>base+.2)
for k in np.flatnonzero(ok)[::max(1,int(np.count_nonzero(ok)//3))][:3]:out.append({'kind':'provisional_bridge_deck','xz':q[k].tolist(),'expect_solid_y':float(h[k]),'expect_water_y':float(v['water_y'][k]) if np.isfinite(v['water_y'][k]) else None,'mask':32})
ta.save(O/'city-runtime-probe-fixture.json',{'policy':'Stratified full city actual support probes mask32; water body intentionally not collider, bridge deck provisional, no exact boundary points. Use prepare_focus then ray from y+/-150m. Compare runtime solid_height_at separately.','probes':out})
print('fixture',len(out),{k:sum(r['kind']==k for r in out) for k in sorted({r['kind'] for r in out})})

