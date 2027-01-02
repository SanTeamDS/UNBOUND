"""Audit all OSM walking edges and explicit step counts against actual T6 height.
Step counts on split source ways are not replicated per derived edge.
"""
from pathlib import Path
import sys,json,gzip,collections,math
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t7_road_profiles as p
O=w.ROOT/'build/tomsk_t7_pedestrian';O.mkdir(exist_ok=True)
R=w.ROOT/'build/tomsk_t5_prep/graph'
def gz(n):
 with gzip.open(R/n,'rt',encoding='utf8') as f:return json.load(f)
def main():
 edges=gz('edges.json.gz');tags=gz('source-way-tags.json.gz');nodes=gz('nodes.json.gz');walk=[e for e in edges if e['classification']['kind']=='walk'];flags=json.loads((w.ROOT/'build/tomsk_t6_roads_water/grade-extremes.json').read_text('utf8'));walk_flags=[r for r in flags if r['kind']=='walk'];ways=collections.Counter(e['way_id'] for e in walk);sources=collections.Counter();s=w.Surfaces(use_t5_bridge=True);q=[];decisions=collections.Counter();records=[];prior={430,431,827,872,974,1014,1459}
 for e in walk:
  t=tags.get(str(e['way_id']),{});c=e['classification'];sources[(c['highway'],t.get('surface','unknown'))]+=1
  if c['highway']!='steps':continue
  xy=np.array(e['geometry_xz']);L=float(np.linalg.norm(np.diff(xy,axis=0),axis=1).sum());count=t.get('step_count');record=dict(edge=e['id'],way=e['way_id'],length_m=L,tags={k:v for k,v in t.items() if k in ('step_count','incline','surface','width','handrail','ramp','access','foot','kerb','name')},source_segments=ways[e['way_id']],xz=xy.tolist())
  reason=None
  if count is None:reason='no_explicit_step_count'
  elif ways[e['way_id']]!=1:reason='split_source_way_count_not_per_edge'
  elif not str(count).isdigit() or not 2<=int(count)<=40:reason='ambiguous_or_long_stair_count'
  elif c['structure']!='at_grade' or not c.get('foot_candidate_public',False) or t.get('access') in ('private','no','customers') or t.get('foot') in ('private','no'):reason='protected_access_or_structure'
  elif t.get('ramp')=='yes':reason='mapped_ramp_requires_separate_design'
  elif len(xy)!=2 or not .22<=L/int(count)<=.85:reason='nonstraight_or_tread_length_outlier'
  else:
   width=float(c.get('width_candidate_m') or 1.8);sector=w.cell_ids(w.cell_coords(xy));record.update(width_candidate_m=width,width_source=c.get('width_source'),sector=int(sector[0]))
   if len(set(sector))!=1 or int(sector[0]) in prior or s.flags[sector[0]]!=1 or s.modified[sector[0]]!=0:reason='protected_or_nonregular_sector'
   else:
    n=int(count);pts=xy[0]+np.linspace(0,1,101)[:,None]*(xy[1]-xy[0]);v=s.sample(pts);h=v['solid_y'];rise=float(h[-1]-h[0]);record.update(terrain_rise_m=rise,per_step_rise_m=abs(rise)/n,terrain_max_line_deviation_m=float(np.max(abs(h-np.linspace(h[0],h[-1],len(h))))),tread_m=L/n)
    if not np.isfinite(h).all() or np.isfinite(v['water_y']).any() or np.any(v['solid_kind']!=0):reason='support_or_water'
    elif t.get('incline')=='up' and rise<0 or t.get('incline')=='down' and rise>0:reason='terrain_direction_conflict'
    elif not .075<=abs(rise)/n<=.22 or record['terrain_max_line_deviation_m']>.22:reason='terrain_rise_not_credible'
    else:reason='geometry_candidate'
  record['status']=reason;records.append(record);decisions[reason]+=1
 print('WALK',len(walk),dict(collections.Counter(e['classification']['highway'] for e in walk)),'FLAGS',len(walk_flags));print('STEPS',dict(decisions));
 for r in records:
  if r['status']=='geometry_candidate':print('CAND',r['edge'],r['way'],r['sector'],round(r['length_m'],2),r['tags'],round(r['per_step_rise_m'],3),round(r['terrain_max_line_deviation_m'],3),r['xz'])
 out=dict(walk_edges=len(walk),walk_flags=len(walk_flags),by_class=dict(collections.Counter(e['classification']['highway'] for e in walk)),by_surface=[dict(highway=k[0],surface=k[1],edges=v) for k,v in sorted(sources.items())],step_edges=len(records),step_decisions=dict(decisions),records=records)
 (O/'walk-audit.json').write_text(json.dumps(out,ensure_ascii=False,indent=2),encoding='utf8')
if __name__=='__main__':main()
