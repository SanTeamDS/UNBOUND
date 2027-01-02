"""City foundation probes against exact baseline T3/T5 and active T7 district-opt terrain.
Creates citywide Jolt fixture, no edits to geometry/runtime."""
import json,gzip,collections,math
from pathlib import Path
import numpy as np
from tomsk_t7_city_buildings_audit import w,b,OUT,UR,SOURCE,gz,read,save,digest,source_expected
from tomsk_t7_urban_facade_next import extra_row
import shapely as S
from shapely.geometry import Point,box
import tomsk_t7_verify_district as vd
from geometry_core import valid_cells
TERRAIN=w.ROOT/'build/tomsk_t7_patch_world/project/game/world/tomsk/TomskT7TerrainDistrictOpt.json'
def rows7():
 rows=gz(SOURCE)['tiles'];supp=read(w.ROOT/'build/tomsk_t7_pedestrian/extra-building-audit.json');solid=next(x for x in supp['accepted_records'] if x['hoith_match'] and x['hoith_match']['iou']<.98);rows['13-24'].append(extra_row(solid));fix=read(UR/'height-correction.json');target=next(q for q in rows['13-24'] if q[0]==fix['osm_id']);target[5]=fix['new_height'];target[-1][0][1]=fix['new_roof'];return rows
def edge_samples(g):
 pts=[]
 for ring in [g.exterior,*g.interiors]:
  p=np.asarray(ring.coords)[:-1];q=np.roll(p,-1,axis=0)
  for a,c in zip(p,q):
   n=max(1,int(np.ceil(np.linalg.norm(c-a)/2.7)));pts.append(a+(c-a)*np.arange(n)[:,None]/n)
 rep=g.representative_point();pts.append(np.asarray([[rep.x,rep.y]]));return np.concatenate(pts)
def main():
 rows=rows7();surf=w.Surfaces(use_t5_bridge=True);patch={int(k):w.MeshHeightIndex(vd.decode(v)) for k,v in read(TERRAIN).items()};print('patch cells',list(patch),flush=True)
 gg=[];slabs=[];q0=[];si=[];owners=[]
 for own,rr in rows.items():
  for r in rr:
   for s in r[-1]:
    g=b.poly(s[2]);mode=b.slab_mode(s);q=edge_samples(g);id=len(gg);gg.append(g);slabs.append(dict(osm_id=r[0],owner=b.idof(own),bottom=s[0],top=s[1],mode=mode,raised=bool(r[6]>0 or s[3] and s[0]>r[7]+.02),ground_ref=r[7],ground_range=r[8],area=g.area,building_type=r[2]));q0.append(q);si.append(np.full(len(q),id,dtype='<i4'))
 q=np.concatenate(q0);ids=np.concatenate(si);N=len(q);print('probes',N,'slabs',len(gg),flush=True)
 baseline=np.empty(N);active=np.empty(N);water=np.empty(N);sector=np.empty(N,dtype='<i4');bot=np.asarray([s['bottom'] for s in slabs]);top=np.asarray([s['top'] for s in slabs]);solid=np.asarray([s['mode']=='solid' for s in slabs]);raised=np.asarray([s['raised'] for s in slabs])
 def ground(q):
  c=w.cell_coords(q);good=valid_cells(c);cell=w.cell_ids(c);cell[~good]=-1
  h=surf.sample(q);y=h['solid_y'].copy();y2=y.copy()
  for id,idx in patch.items():
   mask=cell==id
   if mask.any():y2[mask]=idx.query(q[mask],tolerance=1e-5)
  return y,y2,h['water_y'],cell
 for i in range(0,N,40000):
  j=min(N,i+40000);baseline[i:j],active[i:j],water[i:j],sector[i:j]=ground(q[i:j])
 nonraised=solid[ids]&~raised[ids];anysolid=solid[ids]
 # Determine exact support through one or more continuous overlapping solids, only when needed.
 gg=np.asarray(gg,dtype=object);tree=S.STRtree(gg)
 def floating(y):
  suspect=np.flatnonzero(nonraised&np.isfinite(y)&(bot[ids]>y+.02));unresolved=[];through=0
  for i in suspect:
   near=tree.query(Point(q[i]),predicate='dwithin',distance=.002);other=[j for j in near if j!=ids[i] and solid[j] and bot[j]<=bot[ids[i]]+.02]
   reach=y[i]+.02
   for j in sorted(other,key=lambda j:bot[j]):
    if bot[j]<=reach:reach=max(reach,top[j]+.02)
   if reach>=bot[ids[i]]:through+=1
   else:unresolved.append(int(i))
  return suspect,np.array(unresolved,dtype='<i8'),through
 old_s,old_bad,old_through=floating(baseline);new_s,new_bad,new_through=floating(active)
 def report_issues(ix,y,reason):
  groups=collections.defaultdict(list)
  for i in ix:groups[int(ids[i])].append(i)
  out=[]
  for j,qq in groups.items():
   bad=qq[np.argmax(abs(bot[j]-y[qq]))] if np.isfinite(y[qq]).any() else qq[0]
   out.append(dict(**slabs[j],issue=reason,samples=len(qq),point=q[bad].tolist(),base_terrain_y=float(baseline[bad]) if np.isfinite(baseline[bad]) else None,active_terrain_y=float(active[bad]) if np.isfinite(active[bad]) else None,sector=int(sector[bad]),bottom_to_ground_m=float(bot[j]-y[bad]) if np.isfinite(y[bad]) else None))
  return sorted(out,key=lambda r:-(r['bottom_to_ground_m'] or 0))
 base_pen_raw=np.flatnonzero(anysolid&np.isfinite(baseline)&(top[ids]<baseline-.02));new_pen_raw=np.flatnonzero(anysolid&np.isfinite(active)&(top[ids]<active-.02))
 def exposed_pen(ix,y):
  # Internal horizontal partition faces are not external roofs; discard when a higher solid at this same point extends above ground.
  return np.array([i for i in ix if not any(j!=ids[i] and solid[j] and top[j]>=y[i]-.02 and bot[j]<=y[i]+.02 for j in tree.query(Point(q[i]),predicate='dwithin',distance=.002))],dtype='<i8')
 base_pen=exposed_pen(base_pen_raw,baseline);new_pen=exposed_pen(new_pen_raw,active);base_missing=np.flatnonzero(nonraised&~np.isfinite(baseline));new_missing=np.flatnonzero(nonraised&~np.isfinite(active))
 new_only=np.setdiff1d(new_bad,old_bad)
 rep=dict(terrain_hash=digest(TERRAIN),patch_cells=sorted(patch),probes=N,solid_probes=int(anysolid.sum()),nonraised_probes=int(nonraised.sum()),raised_slabs=int(raised.sum()),roof_surface_only_slabs=int((~solid).sum()),old=dict(suspect_floating=len(old_s),supported_through_solids=old_through,unresolved_floating=len(old_bad),internal_partition_faces_below_ground=len(base_pen_raw)-len(base_pen),roof_penetration=len(base_pen),missing_ground=len(base_missing)),active=dict(suspect_floating=len(new_s),supported_through_solids=new_through,unresolved_floating=len(new_bad),internal_partition_faces_below_ground=len(new_pen_raw)-len(new_pen),roof_penetration=len(new_pen),missing_ground=len(new_missing)),new_only_floating_probes=len(new_only),base_floating=report_issues(old_bad,baseline,'floating'),active_floating=report_issues(new_bad,active,'floating'),new_only_floating=report_issues(new_only,active,'new_patch_floating'),base_penetration=report_issues(base_pen,baseline,'roof_below_ground'),active_penetration=report_issues(new_pen,active,'roof_below_ground'),missing_active=report_issues(new_missing,active,'missing_ground'),policy='Exact emitted T3/T5 ground layer and active T7 district-opt terrain triangles, sampled at <=2.7m wall edges and one interior point per source slab. Distinguish intentional raised geometry and support through continuous other solids. Roof peak is conservative for three documented hipped roofs; no ground edits.')
 rep['missing_ground_boundary_precision']=[{'osm_id':slabs[int(ids[i])]['osm_id'],'point':q[i].tolist(),'city_boundary_distance_m':float(surf.city.boundary.distance(Point(q[i]))),'wet_boundary_distance_m':float(surf.wet.boundary.distance(Point(q[i])))} for i in new_missing]
 rep['max_missing_ground_distance_to_city_or_wet_boundary_m']=max((min(r['city_boundary_distance_m'],r['wet_boundary_distance_m']) for r in rep['missing_ground_boundary_precision']),default=0.)
 save('city-foundation-audit.json',rep);print('FOUNDATION',rep['old'],rep['active'],'new-only',rep['new_only_floating_probes'],flush=True)
 # Build citywide fixture: every owner and every CSR-query cell that contains actual footprint interior.
 # Candidate roofs: flat solids only; skip three pitch-tested roofs, no detached speculative proxy.
 refs=source_expected(rows);exclude={'w1036613924','w1006895214','w111314824'}
 owner_candidates=collections.defaultdict(list);cell_candidates=collections.defaultdict(list)
 for j,g in enumerate(gg):
  s=slabs[j]
  if s['mode'] not in ('solid','roof_surface_only') or s['raised'] or s['osm_id'] in exclude or (s['mode']=='solid' and s['top']-s['bottom']<1) or s['area']<5:continue
  # Use representative point of clipped intersection with tile interior, never boundary.
  lo=b.cell(g.bounds[0],g.bounds[1]);hi=b.cell(g.bounds[2],g.bounds[3])
  for x in range(lo[0],hi[0]+1):
   for z in range(lo[1],hi[1]+1):
    cell=z*40+x;xx=x*500-b.W/2;zz=z*500-b.H/2
    clipped=g.intersection(box(xx+.05,zz+.05,xx+499.95,zz+499.95))
    if clipped.is_empty or clipped.area<.25:continue
    pt=clipped.representative_point();clear=g.boundary.distance(pt)
    if clear<.05:continue
    # No other slab with a higher top at probe location; direct roof ray should hit exact target.
    near=tree.query(pt,predicate='intersects')
    if any(k!=j and slabs[k]['top']>s['top']+.002 for k in near):continue
    v=dict(osm_id=s['osm_id'],owner=s['owner'],focus_sector=cell,point=[pt.x,pt.y],expected_roof_y=s['top'],bottom=s['bottom'],roof_mode=s['mode'],footprint_clearance=float(clear));owner_candidates[s['owner']].append(v);cell_candidates[cell].append(v)
 rows0=[]
 def rank(v):return (v['footprint_clearance'],v['expected_roof_y']-v['bottom'])
 for o,c in owner_candidates.items():rows0.append(max(c,key=rank))
 covered={r['focus_sector'] for r in rows0}
 for cell,c in cell_candidates.items():
  if cell not in covered:rows0.append(max(c,key=rank));covered.add(cell)
 qfit=np.array([v['point'] for v in rows0]);y,y2,wet,ct=ground(qfit);correct=[]
 for i,r in enumerate(rows0):
  if not np.isfinite(y2[i]) or np.isfinite(wet[i]) or r['expected_roof_y']<y2[i]+.2:continue
  r['expected_wheel_ground_y']=float(y2[i]);r['baseline_terrain_y']=float(y[i]) if np.isfinite(y[i]) else None;r['expected_owner_refs']=sorted(refs[r['focus_sector']]);assert r['owner'] in r['expected_owner_refs'];correct.append(r)
 owners={v['owner'] for v in correct};cells={v['focus_sector'] for v in correct};target_owners={b.idof(k) for k in rows};target_cells={i for i,v in enumerate(refs) if v}
 fixture=dict(probes=sorted(correct,key=lambda v:(v['focus_sector'],v['owner'])),counts={'probes':len(correct),'owners_covered':len(owners),'query_cells_covered':len(cells),'all_source_owners':len(target_owners),'all_query_cells_with_bbox_refs':len(target_cells)},uncovered_owners=sorted(target_owners-owners),uncovered_query_cells=sorted(target_cells-cells),notes='Pick one flat-roof representative inside each owner and each actual query cell where possible. Skip wet or non-grounded geometry, sloped roofs separately tested, bbox-only or narrow intersections may lack a probe. Ray mask1 expected roof, mask32 existing terrain support; compare actual ground with .007m tolerance and roof .007m; fixture does not yet execute engine.')
 save('city-building-jolt-fixture.json',fixture);print('FIXTURE',fixture['counts'],flush=True)
if __name__=='__main__':main()

