"""Citywide pedestrian repair/verification backlog. No runtime changes.
Flag exact excluded edges; distinguish actual physical overlap from visual-only
skin and terminal/entrance geometry. Near components are not autojoined."""
import json,gzip,collections,math
from pathlib import Path
import numpy as np
import tomsk_t7_world_patch as w
from tomsk_t7_city_walk_policy import O,inputs
from scipy.spatial import cKDTree
def js(p):return json.loads(Path(p).read_text('utf8'))
def main():
 report=js(O/'city-walk-support-report.json');policy=js(O/'city-walk-policy.json');rr=json.load(gzip.open(O/'city-walk-edge-report.json.gz','rt',encoding='utf8'));pr={int(k):v for k,v in json.load(gzip.open(O/'city-walk-policy-edges.json.gz','rt',encoding='utf8')).items()};edges,tags,nodes,arcs,arc_ids=inputs();p=np.load(O/'city-walk-probes.npz')
 edge_ids=p['edge_ids'];offs=p['edge_offsets'];pts=p['xz'];sd=p['s_m'];lat=p['lateral'];ids=p['sector'];y=p['t7_ground'];skin=p['t7_skin'];wet=p['wet'];body=p['body'];rows=[]
 for k,r in enumerate(rr):
  if r['kind']!='walk' or not r['policy_strict'] or r['offline_route_candidate']:continue
  a,b=offs[k:k+2];g=y[a:b];sk=skin[a:b];ss=sd[a:b];L=float(ss.max());phys_bad=~np.isfinite(g)|wet[a:b]|body[a:b];skin_bad=~np.isfinite(sk)|~np.isfinite(g)|(abs(sk-g-.018)>=.035)
  ix=np.flatnonzero(phys_bad|skin_bad);bad_geom=np.flatnonzero(phys_bad);e=edges[r['edge']]
  terminal=bool(len(bad_geom) and np.all(np.minimum(ss[bad_geom],L-ss[bad_geom])<=1.05))
  ends=[dict(node=n,tags=nodes.get(n,{}).get('tags',{})) for n in (e['u'],e['v'])]
  category='visual_skin_only' if r['physical_probe_pass'] else 'terminal_geometry_review' if terminal else 'interior_physical_conflict'
  rows.append(dict(edge=e['id'],way=e['way_id'],source_link='https://www.openstreetmap.org/way/'+str(e['way_id']),sector=r['owner'],length_m=r['length_m'],category=category,source_entrance_tags=[u for u in ends if u['tags'].get('entrance') or u['tags'].get('barrier')],center_bad=r['center_bad'],lateral_bad=r['lateral_bad'],body_probes=r['building_body'],water_probes=r['water'],ground_missing=r['ground_missing'],skin_probes=r['skin_missing_or_mismatch'],bad_sample_examples=[dict(xz=pts[a+i].tolist(),sector=int(ids[a+i]),s_m=float(ss[i]),lateral_m=float(lat[a+i]),body=bool(body[a+i]),wet=bool(wet[a+i]),support_missing=bool(not np.isfinite(g[i])),skin_bad=bool(skin_bad[i])) for i in ix[:12]],recommended_action='Retain physical support; inspect source road skin/width at exact points.' if category=='visual_skin_only' else 'Check mapped entrance/terminal and real walk surface; retain original building and trim future outdoor route only after verified safe endpoint.' if category=='terminal_geometry_review' else 'Hold automatic route; verify actual obstacle, water or path location; no automatic earthworks or connection.'))
 # Weak components for exact source graph walk arcs, plus conditional local roads.
 aw=set(report['strict_walk_ids']);sh=set(report['strict_shared_local_ids']);uf={};used=set()
 def find(a):
  if a not in uf:uf[a]=a
  while uf[a]!=a:uf[a]=uf[uf[a]];a=uf[a]
  return a
 def join(a,b):
  a=find(a);b=find(b)
  if a!=b:uf[b]=a
 for arc,u,v in arcs:
  if int(arc[:-1]) in aw:join(u,v);used.update([u,v])
 comps={n:find(n) for n in used};cc=collections.Counter(comps.values())
 # Edges at exact same source node are already joined. Nearby distinct nodes
 # do not authorize a new edge: grade separation/private path/source gaps may matter.
 arr=sorted(used);q=np.array([nodes[n]['xz'] for n in arr]);tree=cKDTree(q);pairs=tree.query_pairs(1.5,output_type='ndarray')
 if len(pairs):dist=np.linalg.norm(q[pairs[:,0]]-q[pairs[:,1]],axis=1)
 else:dist=np.array([])
 candidates=[]
 incident=collections.defaultdict(list)
 for arc,u,v in arcs:
  eid=int(arc[:-1])
  if eid in aw:incident[u].append(eid);incident[v].append(eid)
 # After adding conditional local road paths, identify gaps that already have a source alternative.
 uf2={};union_allowed=aw|sh
 def f2(a):
  if a not in uf2:uf2[a]=a
  while uf2[a]!=a:uf2[a]=uf2[uf2[a]];a=uf2[a]
  return a
 for arc,u,v in arcs:
  if int(arc[:-1]) in union_allowed:
   a=f2(u);b=f2(v)
   if a!=b:uf2[b]=a
 counts=collections.Counter()
 for (i,j),d in zip(pairs,dist):
  u,v=arr[i],arr[j]
  if comps[u]==comps[v]:continue
  counts['distinct_component_pairs_within_1_5m']+=1
  if d<.05:counts['distinct_component_pairs_within_5cm']+=1
  if d<.5:counts['distinct_component_pairs_within_50cm']+=1
  if f2(u)==f2(v):counts['already_linked_by_conditional_local_roads']+=1
  candidates.append(dict(node_a=u,node_b=v,point_a=q[i].tolist(),point_b=q[j].tolist(),gap_m=float(d),component_a_nodes=cc[comps[u]],component_b_nodes=cc[comps[v]],conditional_alternative=f2(u)==f2(v),incident_edges_a=sorted(set(incident[u])),incident_edges_b=sorted(set(incident[v])),source_tags_a=nodes[u].get('tags',{}),source_tags_b=nodes[v].get('tags',{}),authorized_join=False,review='Verify same-level exact physical/legal connection and source node provenance; no synthetic graph edge.'))
 candidates.sort(key=lambda t:(t['conditional_alternative'],-min(t['component_a_nodes'],t['component_b_nodes']),t['gap_m']))
 out=dict(source='city-walk-support-report.json / city-walk-probes.npz and strict policy',new_offline_excluded_walk_edges=len(rows),categories=dict(collections.Counter(r['category'] for r in rows)),route_policy_proposal={'exclude_until_review':sorted(r['edge'] for r in rows),'strict_policy_excluded_ids':policy['strict_excluded_edge_ids'],'not_installed':True},body_conflict_edges=sum(r['body_probes']>0 for r in rows),wet_edges=sum(r['water_probes']>0 for r in rows),missing_ground_edges=sum(r['ground_missing']>0 for r in rows),near_gap_counts=dict(counts),near_gap_priority=candidates[:40],rows=rows,policy='No geometry or source graph changes. Near-XY pairs across components are only survey targets, not road links. A sampled supported visual skin does not prove runtime walkability. Endpoint collision can be intended access; preserve semantics and require evidence before clearing or moving it.')
 (O/'city-walk-repair-backlog.json').write_text(json.dumps(out,ensure_ascii=False,indent=2),encoding='utf8')
 print('route backlog',out['new_offline_excluded_walk_edges'],out['categories']);print('gap counts',counts);print('top gaps',[(t['node_a'],t['node_b'],t['gap_m'],t['component_a_nodes'],t['component_b_nodes'],t['conditional_alternative']) for t in candidates[:10]])
if __name__=='__main__':main()


