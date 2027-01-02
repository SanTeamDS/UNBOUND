from tomsk_t17_vegetation import *
import tomsk_t12_buildings as b
from shapely import points
res=BASE/RES;index=json.loads((res/'TomskT9Cells.index.json').read_text('utf8'))['cells'];raw=(res/'TomskT9Cells.pack').read_bytes();ex=set(json.loads((res/'TomskT10T13T9Excluded.json').read_text('utf8')))
pp=[];types=[];height=[]
for ref in index.values():
 for r in json.loads(gzip.decompress(raw[ref[0]:ref[0]+ref[1]])):
  if r[1] in ('tree','pine','shrub','verge_grass') and r[0] not in ex:pp.append([r[2],r[4]]);types.append(r[1]);height.append(r[5])
pt=np.array(pp);typ=np.array(types);h=np.array(height);rows,rec=b.sources();polys=[b.S.Polygon(s[2][0],s[2][1:]) for rr in rows.values() for r in rr for s in r[-1]];tree=b.S.STRtree(polys)
hit=tree.query(points(pt),predicate='intersects')
# T17 radius envelope is intentionally no larger than old T9 procedural plant bounding circle.
old={'tree':.335,'pine':.22,'shrub':.50,'verge_grass':.172};new={'tree':.285,'pine':.207,'shrub':.43,'verge_grass':.17}
stats={}
for k in old:
 ix=np.flatnonzero(typ==k);p=pt[ix];v=h[ix];m=hit[0,np.isin(hit[0],ix)]
 # Distances of cited source points to nearest mapped footprint. These are cylindrical max-envelope
 # estimates, not actual foliage collisions. Exclusions have been applied before sampling.
 pairs,d=tree.query_nearest(points(p),return_distance=True,all_matches=False)
 old_possible=np.count_nonzero(d<old[k]*v[pairs[0]]);new_possible=np.count_nonzero(d<new[k]*v[pairs[0]])
 stats[k]={'active_existing_plants':int(len(ix)),'source_centers_intersect_footprints':len(np.unique(m)),'old_max_envelope_possible_building_near':int(old_possible),'new_max_envelope_possible_building_near':int(new_possible),'new_envelope_expansions':int(np.count_nonzero(new[k]*v>old[k]*v+.0001))};assert new_possible<=old_possible
jwrite(D/'clearance-audit.json',dict(stats=stats,method='nearest mapped footprint; coarse horizontal canopy envelopes, not actual branch mesh intersections or road crown clearance; source exceptions unchanged. Existing footprint holes and overlaps tested in 2D only.'))
print(stats)
