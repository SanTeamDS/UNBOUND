"""Evidence audit for mapped steps in T7 pilot, no geometry generation.
No direct elevations in raw OSM; terrain and DTM are diagnostic proxies only."""
import gzip,json,collections,math
from pathlib import Path
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t7_verify_district as vd
A={933,934,935,936,973,974,975,976,1013,1014,1015,1016,1053,1054,1055,1056}
O=w.ROOT/'build/tomsk_t7_stairs_next';O.mkdir(exist_ok=True)
R=w.ROOT/'build/tomsk_t5_prep/graph'
ST=w.OUT.parent/'patch-district-opt'
def g(p):return json.load(gzip.open(p,'rt',encoding='utf8'))
def safe(p):return json.loads(Path(p).read_text('utf8'))
def num(v):return round(float(v),5) if np.isfinite(v) else None
def main():
 raw=g(w.ROOT/'docs/tomsk-t5/roads.osm.json.gz')['elements'];steps={e['id']:e for e in raw if e['type']=='way' and e.get('tags',{}).get('highway')=='steps'};nodes={e['id']:e for e in raw if e['type']=='node'};src_nodes={n for e in steps.values() for n in e.get('nodes',[])};height_keys={'ele','height','step:height','step_height','rise','staircase:height','ele:start','ele:end','height:start','height:end','level','incline','step_count'}
 # incline up/down and step_count are independent tags but not metrology.
 elev_nodes=[n for n in src_nodes if n in nodes and set(nodes[n].get('tags',{}))&height_keys]
 source_height=[e for e in steps.values() if set(e.get('tags',{}))&(height_keys-{'incline','step_count','level'}) or e.get('tags',{}).get('incline','') not in ('','up','down')]
 es=g(R/'edges.json.gz');gsteps=[e for e in es if e['classification']['highway']=='steps'];groups=collections.defaultdict(list)
 for e in gsteps:groups[e['way_id']].append(e)
 prior=safe(w.ROOT/'build/tomsk_t7_pedestrian/walk-audit.json');before={r['edge']:r for r in prior['records']}
 s=w.Surfaces(use_t5_bridge=True);pd=safe(ST/'TomskT7Terrain.json');idx={int(k):w.MeshHeightIndex(vd.decode(v)) for k,v in pd.items()}
 routes=safe(w.ROOT/'build/tomsk_t7_pedestrian/walk-fixture-connected.json')['routes'];route_lines=[w.S.LineString(rr['path_xz']) for rr in routes]
 def sample(q):
  v=s.sample(q);ids=w.cell_ids(w.cell_coords(q));h=v['solid_y'].copy();h7=h.copy()
  for i in np.unique(ids):
   sel=ids==i
   if int(i) in idx:h7[sel]=idx[int(i)].query(q[sel],tolerance=1e-5)
  return ids,h,h7,v
 pilot=[];rank=[];edge_total=0
 for way,ee in groups.items():
  rr=steps.get(way,{})
  tag=rr.get('tags',{})
  touch=False
  for e in ee:
   _,q=vd.interp_path(np.array(e['geometry_xz']),1.)
   if any(int(i) in A for i in w.cell_ids(w.cell_coords(q))):touch=True;break
  if not touch:continue
  rows=[]
  for e in sorted(ee,key=lambda v:v['source_indices'][0]):
   xy=np.array(e['geometry_xz']);ss,q=vd.interp_path(xy,.25);ids,h,h7,v=sample(q);c=e['classification'];f=e['conflicts'];p=e['profile'];d0=p[0][4];d1=p[-1][4];dist=min(float(w.S.LineString(xy).distance(l)) for l in route_lines)
   # Width tags may be evidence, estimated widths remain estimate.
   contact=any(int(i) in A for i in ids);edge_total+=int(contact)
   row=dict(edge=e['id'],source_indices=e['source_indices'],sectors=sorted(set(ids.tolist())),in_pilot=contact,length_m=e['length_m'],geometry_xz=e['geometry_xz'],terrain6_endpoints=[num(h[0]),num(h[-1])],terrain7_endpoints=[num(h7[0]),num(h7[-1])],terrain6_rise_m=num(h[-1]-h[0]),terrain7_rise_m=num(h7[-1]-h7[0]),terrain7_curve_max_deviation_m=num(np.max(abs(h7-np.linspace(h7[0],h7[-1],len(h7))))) if np.isfinite(h7).all() else None,dtm_endpoints=[d0,d1],dtm_rise_m=round(d1-d0,5) if d0 is not None and d1 is not None else None,route_distance_m=round(dist,3),width_candidate_m=c.get('width_candidate_m'),width_source=c.get('width_source'),structure=c['structure'],public=c.get('foot_candidate_public'),protected_or_nonregular=before.get(e['id'],{}).get('status')=='protected_or_nonregular_sector' or any(s.flags[i]!=1 or s.modified[i]!=0 or i in idx for i in set(ids) if 0<=i<len(s.flags)),water=bool(np.isfinite(v['water_y']).any()),flags=e['flags'],conflicts=f,prior_status=before.get(e['id'],{}).get('status'))
   rows.append(row)
  n=tag.get('step_count');count=int(n) if n is not None and str(n).isdigit() else None
  geom=rr.get('geometry',[])
  if not geom:continue
  L=sum(r['length_m'] for r in rows);rise=sum(r['terrain7_rise_m'] for r in rows if r['terrain7_rise_m'] is not None) if all(r['terrain7_rise_m'] is not None for r in rows) else None;dtm=sum(r['dtm_rise_m'] for r in rows if r['dtm_rise_m'] is not None) if all(r['dtm_rise_m'] is not None for r in rows) else None
  reject=[]
  if not count or count<2:reject.append('no_positive_explicit_count')
  if tag.get('incline') not in ('up','down'):reject.append('direction_unverified')
  if len(rows)>1:reject.append('count_is_per_whole_source_way_not_per_segment')
  if tag.get('ramp') in ('yes','separate') or any(tag.get(k)=='yes' for k in ('ramp:wheelchair','ramp:stroller','ramp:bicycle')):reject.append('ramp_geometry_separate')
  if any(not r['public'] or r['structure']!='at_grade' for r in rows) or tag.get('access') in ('private','no','customers') or tag.get('foot') in ('private','no'):reject.append('access_or_structure')
  if any(r['water'] or r['conflicts']['footprint_building_m2_sum']>.1 or r['conflicts']['footprint_wet_m2_sum']>0 for r in rows):reject.append('wet_or_building_overlap')
  if any(r['protected_or_nonregular'] for r in rows):reject.append('protected_sector')
  if count and not .22<=L/count<=.85:reject.append('run_length_includes_landings_or_outlier')
  # Never authorize stair rise from DEM. The local ATL08 and 30m DEM
  # validation report documents meter-scale errors, not centimeter levels.
  if rise is None or count and not .075<=abs(rise)/count<=.22:reject.append('terrain_proxy_rise_implausible')
  if rise is not None and (tag.get('incline')=='up' and rise<0 or tag.get('incline')=='down' and rise>0):reject.append('terrain_proxy_direction_conflict')
  reject.append('no_surveyed_vertical_rise')
  rec=dict(way=way,osm_link=f'https://www.openstreetmap.org/way/{way}',tags=tag,source_start_wgs84=geom[0],source_end_wgs84=geom[-1],count=count,source_length_m=round(L,4),terrain7_rise_m=rise,dtm_rise_m=dtm,step_rise_m_proxy=round(abs(rise)/count,5) if rise is not None and count else None,run_per_step_m=round(L/count,5) if count else None,route_distance_m=min(r['route_distance_m'] for r in rows),edge_rows=rows,blockers=reject,geometry_authorized=False)
  pilot.append(rec)
  score=(count is not None and count>=2)*6+(tag.get('incline') in ('up','down'))*2+(tag.get('surface') is not None)*1+(tag.get('width') is not None)*1+(not 'access_or_structure' in reject)*5+(not 'ramp_geometry_separate' in reject)*3+(not 'wet_or_building_overlap' in reject)*4+(len(rows)==1)*2+(not 'run_length_includes_landings_or_outlier' in reject)*3+max(0.,2-rec['route_distance_m']/150)
  if all(r['in_pilot'] for r in rows):score+=1
  if 'protected_sector' in reject:score-=5
  if 'terrain_proxy_direction_conflict' in reject:score-=3
  if 'terrain_proxy_rise_implausible' in reject:score-=2
  rank.append((score,rec))
 rank.sort(key=lambda x:(-x[0],x[1]['route_distance_m']))
 photos=[dict(way=e['id'],tags=e['tags'],source_start_wgs84=e['geometry'][0],source_end_wgs84=e['geometry'][-1],photo_accessed=False) for e in steps.values() if e.get('tags',{}).get('image')]
 result=dict(source='docs/tomsk-t5/roads.osm.json.gz (OSM snapshot)',source_way_count=len(steps),all_positive_step_count=sum(str(e['tags'].get('step_count','')).isdigit() and int(e['tags']['step_count'])>0 for e in steps.values()),source_step_count_tagged=sum('step_count' in e['tags'] for e in steps.values()),numeric_height_or_grade_ways=len(source_height),stair_nodes=len(src_nodes),stair_nodes_vertical_metadata=len(elev_nodes),city_graph_step_edges=len(before),pilot_way_count=len(pilot),pilot_edge_count=edge_total,pilot_step_count_tagged=sum(p['count'] is not None for p in pilot),pilot_step_count_positive=sum(p['count'] is not None and p['count']>0 for p in pilot),physical_geometry_authorized=0,photos=photos,pilot=pilot,priority_survey=[dict(score=round(score,2),**{k:r[k] for k in ('way','osm_link','source_start_wgs84','source_end_wgs84','tags','count','source_length_m','terrain7_rise_m','dtm_rise_m','step_rise_m_proxy','route_distance_m','blockers')}) for score,r in rank[:20]],required_survey=['verified total rise and both landing elevations in same vertical datum; actual tread depth/riser height and count','usable width, landing breaks and path centerline; handrail or ramp layout; photo of both ends','source link/date and coordinate provenance; public access, clashes and terrain transition review'],policy='Step_count belongs to full OSM source way. Numerical T6/T7/30m DTM values are estimates for prioritization only; no runtime or mesh emitted. OSM image references from local tags, photos not accessed.')
 (O/'stair-evidence-audit.json').write_text(json.dumps(result,ensure_ascii=False,indent=2),encoding='utf8');print({k:v for k,v in result.items() if isinstance(v,(int,str))});print('PRIORITY',[(r['way'],r['count'],r['terrain7_rise_m'],r['dtm_rise_m'],r['route_distance_m']) for r in result['priority_survey'][:10]])
if __name__=='__main__':main()


