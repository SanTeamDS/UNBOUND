"""Summarize citywide headless QA without conflating first seam entry with adjacent shifts."""
from pathlib import Path
import json,statistics,math
R=Path(__file__).resolve().parents[1];O=R/'build/tomsk_t7_city_qa'
d=json.loads((O/'technical.json').read_text('utf8'))
q=[p for r in d['rows'] for p in r['probes']]
r=d['focus_measurements'];adj=[v for v in r if v['phase']=='adjacent_sector']
def times(v):
 a=sorted(x['focus_us'] for x in v)
 return dict(n=len(a),p50_us=statistics.median(a),p95_us=a[math.ceil(.95*len(a))-1],max_us=max(a),min_us=min(a))
summary={k:d[k] for k in ('method','fixture_site_count','fixture_probe_count','checks','failures','map_sync_us','physics_hz','reset_ok','spawn','timing_summary')}
summary['actor_checks']=[{'site':v['id'],**v['actor']} for v in d['rows'] if v['actor']]
summary['max_error_m']={k:max(p[k] for p in q if k in p) for k in ('wheel_error','static_error','skin_error_m')}
summary['minimum_bridge_water_clearance_m']=min(p['deck_y']-p['water_y'] for p in q if p.get('deck_y') is not None and p.get('water_y') is not None)
summary['max_counts']={k:max(v[k] for v in r) for k in ('support_active','coast_support_active','terrain_cache','coast_cache','index_cache','memory_static_bytes')}
summary['max_counts']['road_graph_cache']=max(v['road']['graph_cached'] for v in r)
summary['source_graph']={k:d['final_road'][k] for k in ('edge_count','sector_refs','t6_semantic_edge_count','errors')}
summary['adjacent_timing_detail']={'entry_from_disjoint_focus_us':adj[0]['focus_us'],'first_actual_adjacent_flip_us':adj[1]['focus_us'],'all_actual_flips':times(adj[1:]),'warm_flips':times(adj[2:])}
summary['worst_focus_rows']=[{k:v[k] for k in ('label','phase','focus_us','support_active','coast_support_active','index_cache')} for v in sorted(r,key=lambda x:-x['focus_us'])[:5]]
summary['qualification']='Headless CPU focus wall timing conditional: concurrent background work, far diagnostic jumps, not live render frametime. 19 sites are a stratified sample not exhaustive city coverage; no GPU/Android claim. Exact sector owner and independent body checks do not replace triangle-level duplicate analysis.'
(O/'technical-summary.json').write_text(json.dumps(summary,indent=2),encoding='utf8')
print(json.dumps(summary,indent=2))
