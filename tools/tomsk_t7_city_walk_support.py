"""Citywide offline walking support + source graph audit. No runtime edits.
All walk edges (including quarantined stairs/water) probed at <=2m along
original polyline, +-0.30m lateral; local-road conditional arcs center <=4m.
No headless or live contact claims; exact terrain/road faces only."""
import gzip,json,collections,heapq,argparse,math
from pathlib import Path
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t7_verify_district as vd
from tomsk_t7_city_walk_policy import O,inputs,local
from geometry_core import valid_cells
import shapely as S
from shapely.geometry import Polygon
from scipy.sparse import csr_matrix
from scipy.sparse.csgraph import connected_components
def safe(f):return json.loads(Path(f).read_text('utf8'))
def readgz(f):return json.load(gzip.open(f,'rt',encoding='utf8'))
def finite(v):return round(float(v),6) if np.isfinite(v) else None
def sample_path(xy,step):
 xy=np.array(xy,float);keep=np.r_[True,np.linalg.norm(np.diff(xy,axis=0),axis=1)>1e-6];xy=xy[keep]
 if len(xy)<2:return np.array([0.]),xy,np.array([[1.,0.]])
 s=np.r_[0,np.cumsum(np.linalg.norm(np.diff(xy,axis=0),axis=1))]
 ss=np.unique(np.r_[s,np.linspace(0,s[-1],int(np.ceil(s[-1]/step))+1)])
 q=np.c_[np.interp(ss,s,xy[:,0]),np.interp(ss,s,xy[:,1])]
 tang=np.gradient(q,axis=0);n=np.linalg.norm(tang,axis=1);bad=n<1e-7;tang[bad]=[1,0];n[bad]=1;tang/=n[:,None]
 return ss,q,tang
def components(arcs,allowed,edges,label):
 aa=[a for a in arcs if int(a[0][:-1]) in allowed]
 nodes=sorted({n for a,u,v in aa for n in (u,v)});ii={n:i for i,n in enumerate(nodes)}
 if not nodes:return dict(label=label,nodes=0,arcs=0,edges=0,weak_components=0,strong_components=0,largest=None,top_components=[])
 src=np.array([ii[u] for a,u,v in aa]);dst=np.array([ii[v] for a,u,v in aa]);A=csr_matrix((np.ones(len(src),dtype=np.int8),(src,dst)),shape=(len(nodes),len(nodes)))
 nw,lw=connected_components(A,directed=True,connection='weak');ns,ls=connected_components(A,directed=True,connection='strong')
 groups={};seen=set()
 for a,u,v in aa:
  eid=int(a[:-1])
  if eid in seen:continue
  seen.add(eid);k=int(lw[ii[u]]);e=edges[eid];r=groups.setdefault(k,dict(component=k,nodes=0,edges=0,length_m=0.,sectors=set(),walk_edges=0,shared_motor_edges=0));r['edges']+=1;r['length_m']+=e['length_m'];r['sectors'].add(e['owner_sector'][0]+40*e['owner_sector'][1]);r['walk_edges']+=e['classification']['kind']=='walk';r['shared_motor_edges']+=e['classification']['kind']=='motor'
 ncount=np.bincount(lw)
 for k,r in groups.items():r['nodes']=int(ncount[k]);r['length_m']=round(r['length_m'],3);r['sectors']=sorted(r['sectors'])
 top=sorted(groups.values(),key=lambda x:-x['length_m']);big=top[0];total=sum(x['length_m'] for x in top)
 return dict(label=label,nodes=len(nodes),arcs=len(aa),edges=len(seen),total_m=round(total,3),weak_components=int(nw),strong_components=int(ns),largest=big,largest_length_share=round(big['length_m']/total,6) if total else 0.,components_under_100m=sum(x['length_m']<100 for x in top),components_100m_to_1km=sum(100<=x['length_m']<1000 for x in top),components_over_1km=sum(x['length_m']>=1000 for x in top),top_components=top[:20])
def main():
 pa=argparse.ArgumentParser();pa.add_argument('--stage',default='patch-district-opt');pa.add_argument('--reuse-probes',action='store_true');args=pa.parse_args()
 ST=w.OUT.parent/args.stage;edges,tags,nodes,arcs,arc_ids=inputs();policy=safe(O/'city-walk-policy.json');pr={int(k):v for k,v in readgz(O/'city-walk-policy-edges.json.gz').items()};assert policy['overlay_sha256']==w.sha(w.DATA/'TomskT6GraphOverlay.json')
 walk=[e for e in edges.values() if e['classification']['kind']=='walk'];shared=[e for e in edges.values() if local(e) and e['id'] in arc_ids];order=walk+shared
 old=w.RoadPack();new=w.RoadPack(ST/'TomskT7Roads.t5r');pdata=safe(ST/'TomskT7Terrain.json');pidx={int(k):w.MeshHeightIndex(vd.decode(v)) for k,v in pdata.items()};surf=w.Surfaces(use_t5_bridge=True)
 # Conservative actual T6 slab occupancy and the existing T7 extra prototype.
 # Roof-only slabs do not claim grounded solid volume.
 db=readgz(w.ROOT/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz');bg=[];bottom=[];top=[];bid=[]
 for rows in db['tiles'].values():
  for r in rows:
   for slab in r[-1]:
    if len(slab)>4 and slab[4]=='roof_surface_only':continue
    g=Polygon(slab[2][0],slab[2][1:])
    if g.is_valid and not g.is_empty:bg.append(g);bottom.append(slab[0]);top.append(slab[1]);bid.append(r[0])
 ext=safe(w.ROOT/'build/tomsk_t7_pedestrian/extra-building-audit.json')['accepted_records'];solid=[a for a in ext if a.get('hoith_match') and a['hoith_match']['iou']<.98];assert len(solid)==1
 for a in solid:bg.append(Polygon(a['rings_xz'][0],a['rings_xz'][1:]));bottom.append(a['bottom_m']);top.append(a['top_m']);bid.append('ovt:'+a['id'])
 bt=S.STRtree(bg);bottom=np.asarray(bottom);top=np.asarray(top)
 probe_inputs={
 'stage_road':ST/'TomskT7Roads.t5r','stage_terrain':ST/'TomskT7Terrain.json',
 'base_road':w.DATA/'TomskRoads.t5r','base_elevation':w.DATA/'TomskElevationSmooth.tres','base_boundary':w.DATA/'TomskBoundarySmooth.tres','base_island':w.DATA/'TomskIsland.tres','base_bridge':w.DATA/'TomskBridgeData.tres','base_building':w.DATA/'TomskBuildings.t4b','overlay':w.DATA/'TomskT6GraphOverlay.json','graph_pack':w.DATA/'TomskRoadGraph.t5g',
 'integrated_building_rows':w.ROOT/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz','extra_audit':w.ROOT/'build/tomsk_t7_pedestrian/extra-building-audit.json',
 'graph_edges':w.ROOT/'build/tomsk_t5_prep/graph/edges.json.gz','foot_arcs':w.ROOT/'build/tomsk_t5_prep/graph/foot-arcs.json.gz','policy':O/'city-walk-policy.json'}
 probe_hashes={k:w.sha(v) for k,v in probe_inputs.items()}
 if args.reuse_probes:
  manifest=safe(O/'city-walk-probe-manifest.json');assert manifest['stage']==args.stage and manifest['source_sha256']==probe_hashes and manifest['probe_npz_sha256']==w.sha(O/'city-walk-probes.npz'),'Cannot reuse probes with changed source packs or policy'
 # All query points grouped by sector; keep original edge and sample order via offsets.
 if args.reuse_probes:
  q0=np.load(O/'city-walk-probes.npz');assert list(q0['edge_ids'])==[e['id'] for e in order]
  pts=q0['xz'];sd=q0['s_m'].astype(float);lat=q0['lateral'];offset=q0['edge_offsets'];ids=q0['sector'];y=q0['t7_ground'];skin=q0['t7_skin'];oldy=q0['t6_ground'];oldskin=q0['t6_skin'];wet=q0['wet'];body=q0['body']
 else:
  chunks=[];distance=[];lateral=[];offset=[0]
  for e in order:
   iswalk=e['classification']['kind']=='walk';ss,q,tang=sample_path(e['geometry_xz'],2.0 if iswalk else 4.0)
   sides=np.array([0.,-.30,.30]) if iswalk else np.array([0.]);nor=np.c_[-tang[:,1],tang[:,0]]
   pts=(q[:,None,:]+nor[:,None,:]*sides[None,:,None]).reshape(-1,2)
   chunks.append(pts);distance.append(np.repeat(ss,len(sides)));lateral.append(np.tile(sides,len(ss)));offset.append(offset[-1]+len(pts))
  pts=np.concatenate(chunks);sd=np.concatenate(distance);lat=np.concatenate(lateral);offset=np.asarray(offset,dtype=np.int64);del chunks,distance,lateral
  cells=w.cell_coords(pts);valid=valid_cells(cells);ids=np.where(valid,w.cell_ids(cells),-1)
  y=np.full(len(pts),np.nan,dtype='float32');skin=y.copy();oldy=y.copy();oldskin=y.copy();wet=np.zeros(len(pts),bool);body=np.zeros(len(pts),bool)
  at=np.argsort(ids,kind='stable');sis=ids[at];splits=np.r_[0,np.flatnonzero(np.diff(sis))+1,len(at)]
  for j,(a,b) in enumerate(zip(splits[:-1],splits[1:])):
   id=int(sis[a]);ii=at[a:b];q=pts[ii]
   if id<0:continue
   v=surf.sample(q);g=v['solid_y'];oldy[ii]=g
   if id in pidx:g=pidx[id].query(q,tolerance=1e-5)
   y[ii]=g;wet[ii]=v['wet']|v['ocean']|np.isfinite(v['water_y'])
   def skin_index(pack):
    if not pack.desc[id][0]:return np.empty((0,3,3))
    m=pack.mesh(id);a=[x[ix] for x,ix in m[:3] if len(ix)];return np.concatenate(a) if a else np.empty((0,3,3))
   t=skin_index(new)
   if len(t):skin[ii]=w.MeshHeightIndex(t).query(q,tolerance=1e-5)
   if id in pidx:
    t0=skin_index(old)
    if len(t0):oldskin[ii]=w.MeshHeightIndex(t0).query(q,tolerance=1e-5)
   else:oldskin[ii]=skin[ii]
   hit=bt.query(S.points(q),predicate='intersects')
   if len(hit[0]):
    u,k=hit;occupied=np.isfinite(g[u])&(bottom[k]<=g[u]+1.8)&(top[k]>=g[u]+.15);body[ii[u[occupied]]]=True
   if j%100==0:print('PROBE sector',id,'query_points',b,'/',len(pts),flush=True)
 ok=np.isfinite(y)&~wet&~body;skin_ok=np.isfinite(skin)&np.isfinite(y)&(abs(skin-y-.018)<.035)
 rows=[];zones=collections.defaultdict(collections.Counter);strict_walk=set();strict_shared=set();physical_walk=set();phys_first=[]
 for k,e in enumerate(order):
  a,b=offset[k:k+2];q=pts[a:b];g=y[a:b];S0=sd[a:b];l0=lat[a:b];center=l0==0;iswalk=e['classification']['kind']=='walk';mask=ok[a:b];skok=skin_ok[a:b];gr=g[center];ds=S0[center];delta=np.diff(ds);grades=abs(np.diff(gr))/np.maximum(delta,1e-8);grade_max=float(np.nanmax(grades)) if len(grades) and np.isfinite(grades).any() else 0.
  cross_max=0.
  if iswalk:
   gv=g.reshape(-1,3);cs=np.abs(gv[:,1]-gv[:,2])/.6;cross_max=float(np.nanmax(cs)) if np.isfinite(cs).any() else 0.
  max_deg=math.degrees(math.atan(max(grade_max,cross_max)));policyok=pr[e['id']]['strict_policy_allowed']
  physical=bool(mask.all() and max_deg<=40.0)
  strict=bool(policyok and physical and skok.all())
  if strict:(strict_walk if iswalk else strict_shared).add(e['id'])
  if iswalk and physical:physical_walk.add(e['id'])
  # Source policy and physical geometry remain distinct. Missing skin does not claim missing solid floor.
  r=dict(edge=e['id'],way=e['way_id'],kind=e['classification']['kind'],highway=e['classification']['highway'],owner=e['owner_sector'][0]+40*e['owner_sector'][1],length_m=e['length_m'],samples=int(b-a),center_samples=int(center.sum()),ground_missing=int((~np.isfinite(g)).sum()),water=int(wet[a:b].sum()),building_body=int(body[a:b].sum()),center_bad=int((~mask&center).sum()),lateral_bad=int((~mask&~center).sum()),skin_missing_or_mismatch=int((~skok).sum()),center_skin_bad=int((~skok&center).sum()),longitudinal_max_deg=round(math.degrees(math.atan(grade_max)),4),lateral_max_deg=round(math.degrees(math.atan(cross_max)),4),terrain_changed_samples=int((np.isfinite(g)&np.isfinite(oldy[a:b])&(abs(g-oldy[a:b])>.001)).sum()),t6_t7_delta_m=finite(np.nanmax(abs(g-oldy[a:b]))) if np.isfinite(g-oldy[a:b]).any() else None,policy_strict=policyok,physical_probe_pass=physical,offline_route_candidate=strict,policy_reasons=pr[e['id']]['reasons'])
  rows.append(r);z=zones[(r['owner'],r['kind'])];z['edges']+=1;z['length_m']+=e['length_m'];z['probes']+=b-a
  for key in ('ground_missing','water','building_body','skin_missing_or_mismatch','center_bad','lateral_bad'):z[key+'_probes']+=r[key];z[key+'_edges']+=bool(r[key])
  z['grade_over_40_edges']+=max_deg>40.;z['grade_over_46_edges']+=max_deg>46.;z['policy_excluded_edges']+=not policyok;z['offline_candidate_edges']+=strict;z['offline_candidate_length_m']+=e['length_m'] if strict else 0.
 records={r['edge']:r for r in rows}
 graph_profiles=[components(arcs,{e['id'] for e in walk},edges,'source_walk_foot_arcs'),components(arcs,{e['id'] for e in walk if pr[e['id']]['old_selector_allowed']},edges,'old_selector_walk'),components(arcs,{e['id'] for e in walk if pr[e['id']]['strict_policy_allowed']},edges,'strict_policy_walk'),components(arcs,strict_walk,edges,'strict_offline_walk'),components(arcs,strict_walk|strict_shared,edges,'strict_offline_walk_plus_conditional_shared_local')]
 # Fixture sample representative of both accepted/blocked geometry; points for actual future Jolt ray tests.
 fixture=[];perkind=collections.Counter();used=set()
 def pick(label,mask,r,a):
  ix=np.flatnonzero(mask)
  if not len(ix):return
  j=a+int(ix[len(ix)//2]);id=int(ids[j]);key=(label,id)
  if key in used or perkind[label]>=18:return
  used.add(key);perkind[label]+=1;fixture.append(dict(label=label,edge=r['edge'],way=r['way'],sector=id,xz=pts[j].tolist(),expected_ground_y=finite(y[j]),expected_skin_y=finite(skin[j]),expected_water=bool(wet[j]),building_body=bool(body[j]),policy_allowed=r['policy_strict'],physical_probe_ok=bool(ok[j]),expect_dry_floor=bool(ok[j])))
 for k,r in sorted(enumerate(rows),key=lambda p:(-p[1]['length_m'],p[1]['edge'])):
  if r['kind']!='walk':continue
  a,b=offset[k:k+2];m=np.ones(b-a,bool);pick('dry_supported',ok[a:b]&skin_ok[a:b]&m if r['offline_route_candidate'] else ~m,r,a)
  pick('no_terrain_support',~np.isfinite(y[a:b]),r,a);pick('water_review',wet[a:b],r,a);pick('body_overlap',body[a:b],r,a);pick('road_skin_missing',ok[a:b]&~skin_ok[a:b],r,a)
 (O/'city-walk-ray-fixture.json').write_text(json.dumps({'points':fixture,'policy':'Offline expected terrain and water, not actual Jolt tested. Use exact XZ and layer 1/32 ray around expected terrain; water/body points are hazards, never assume traversability.'},indent=2),encoding='utf8')
 # Stable numeric probes with exact original coordinates; no giant JSON needed.
 if not args.reuse_probes:np.savez_compressed(O/'city-walk-probes.npz',edge_ids=np.array([e['id'] for e in order],dtype='<i4'),edge_offsets=offset,xz=pts.astype('<f8'),s_m=sd.astype('<f4'),lateral=lat.astype('<f4'),sector=ids.astype('<i4'),t7_ground=y,t6_ground=oldy,t7_skin=skin,t6_skin=oldskin,wet=wet,body=body)
 if not args.reuse_probes:(O/'city-walk-probe-manifest.json').write_text(json.dumps(dict(stage=args.stage,source_sha256=probe_hashes,probe_npz_sha256=w.sha(O/'city-walk-probes.npz')),indent=2),encoding='utf8')
 (O/'city-walk-edge-report.json.gz').write_bytes(gzip.compress(json.dumps(rows,ensure_ascii=False,separators=(',',':'),allow_nan=False).encode(),mtime=0))
 def totals(kind):
  rr=[r for r in rows if r['kind']==kind];res=dict(edges=len(rr),length_m=round(sum(x['length_m'] for x in rr),3),samples=sum(x['samples'] for x in rr),center_samples=sum(x['center_samples'] for x in rr),policy_strict=sum(x['policy_strict'] for x in rr),physical_probe_pass=sum(x['physical_probe_pass'] for x in rr),offline_route_candidates=sum(x['offline_route_candidate'] for x in rr),offline_route_candidate_length_m=round(sum(x['length_m'] for x in rr if x['offline_route_candidate']),3))
  for key in ('ground_missing','water','building_body','skin_missing_or_mismatch','center_bad','lateral_bad','terrain_changed_samples'):res[key+'_probes']=sum(x[key] for x in rr);res[key+'_edges']=sum(x[key]>0 for x in rr)
  res['grade_over_40_edges']=sum(max(x['longitudinal_max_deg'],x['lateral_max_deg'])>40 for x in rr);res['grade_over_46_edges']=sum(max(x['longitudinal_max_deg'],x['lateral_max_deg'])>46 for x in rr);return res
 zr=[dict(sector=k[0],kind=k[1],**{kk:round(v,5) if isinstance(v,float) else int(v) for kk,v in val.items()}) for k,val in zones.items()]
 zone_priority=sorted([x for x in zr if x['kind']=='walk'],key=lambda x:-(10*x['water_edges']+10*x['ground_missing_edges']+6*x['building_body_edges']+4*x['grade_over_46_edges']+x['center_bad_edges']+x['skin_missing_or_mismatch_edges']))[:40]
 out=dict(stage=args.stage,source_hashes={'graph':w.sha(w.DATA/'TomskRoadGraph.t5g'),'overlay':policy['overlay_sha256'],'T6_road':w.sha(w.DATA/'TomskRoads.t5r'),'T7_road':w.sha(ST/'TomskT7Roads.t5r'),'T7_terrain':w.sha(ST/'TomskT7Terrain.json')},totals={'walk':totals('walk'),'shared_local_conditional':totals('motor')},graph_profiles=graph_profiles,priority_sectors=zone_priority,sectors=zr,strict_walk_ids=sorted(strict_walk),strict_shared_local_ids=sorted(strict_shared),ray_fixture_points=len(fixture),policy='All 23423 walk edges sampled <=2m center and +-0.30m; local motor arcs <=4m center only and conditional, not safe walking claims. Actual terrain sampled from T3/T7 triangle planes; water, body safety envelope and <=40deg grade guard separate from skin. These are sampled floor/support candidates, not continuous physics or legal safety certification. Steps/structures and unresolved crossings remain policy blocked. Weak components are graph topology, not proof of real physical isolation.')
 (O/'city-walk-support-report.json').write_text(json.dumps(out,ensure_ascii=False,indent=2),encoding='utf8');print(json.dumps(out['totals'],indent=2));print('components',[(x['label'],x['weak_components'],x['strong_components'],x.get('largest_length_share')) for x in graph_profiles]);print('fixture',len(fixture))
if __name__=='__main__':main()

