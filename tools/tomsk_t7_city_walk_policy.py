"""Citywide pedestrian route-policy audit; no runtime/graph changes.
Strict fail-closed semantics use actual T6 overlay schema and source graph nodes.
Crossing review is not an assertion of physical or legal danger."""
import gzip,json,collections
from pathlib import Path
import numpy as np
import tomsk_t7_world_patch as w
import shapely as S
R=w.ROOT/'build/tomsk_t5_prep/graph';O=w.ROOT/'build/tomsk_t7_city_walk';O.mkdir(exist_ok=True)
LOCAL={'service','unclassified','residential','living_street'}
MAJOR={'motorway','motorway_link','trunk','trunk_link','primary','primary_link','secondary','secondary_link','tertiary','tertiary_link'}
def gz(n):return json.load(gzip.open(R/n,'rt',encoding='utf8'))
def inputs():
 edges={e['id']:e for e in gz('edges.json.gz')};tags=gz('source-way-tags.json.gz');nodes=gz('nodes.json.gz');arcs=gz('foot-arcs.json.gz');arc_ids={int(a[0][:-1]) for a in arcs};return edges,tags,nodes,arcs,arc_ids
def local(e):
 c=e['classification'];return c['kind']=='motor' and c['highway'] in LOCAL and c.get('sidewalk')!='separate'
def source_reason(e,t,arc_ids):
 c=e['classification'];f=e['conflicts'];out=[]
 if e['id'] not in arc_ids:out.append('no_public_foot_arc')
 if c['kind']!='walk' and not local(e):out.append('not_walk_or_shared_local')
 if c['structure']!='at_grade':out.append('structure_unverified:'+c['structure'])
 if c['highway'] in ('steps','elevator'):out.append('stairs_or_elevator_unverified')
 if not c.get('foot_candidate_public',False) or t.get('access') in ('private','no','customers') or t.get('foot') in ('private','no'):out.append('access_not_public')
 if f.get('centerline_wet_m',0)>0 or f.get('footprint_wet_m2_sum',0)>0.1:out.append('source_water_conflict')
 if f.get('footprint_building_m2_sum',0)>.1:out.append('source_building_conflict')
 flags=set(e.get('flags',[]))
 if flags&{'endpoint_grade_infeasible','cut_fill_gt1p5m'}:out.append('source_grade_unresolved')
 return out
def old_allowed(e,t,arc_ids,with_shared=True):
 c=e['classification'];f=e['conflicts']
 return e['id'] in arc_ids and (c['kind']=='walk' or with_shared and local(e)) and c['structure']=='at_grade' and c['highway'] not in ('steps','elevator') and c.get('foot_candidate_public',False) and f.get('centerline_wet_m',0)==0 and f.get('footprint_building_m2_sum',0)<=.1 and t.get('access') not in ('private','no','customers') and t.get('foot') not in ('private','no')
def evaluate():
 edges,tags,nodes,arcs,arc_ids=inputs();ov=json.loads((w.DATA/'TomskT6GraphOverlay.json').read_text('utf8'))
 # Require current schema, never treat a missing key as an empty exclusion list.
 assert 'road_semantic_overrides' in ov and isinstance(ov['road_semantic_overrides'],list)
 assert len(ov['road_semantic_overrides'])==148
 for r in ov['road_semantic_overrides']:assert 'source_edge_id' in r and 'automatic_route_allowed' in r and 'pedestrian_clearance_certified' in r
 ob={int(r['source_edge_id']):r for r in ov['road_semantic_overrides'] if not (r['automatic_route_allowed'] and r['pedestrian_clearance_certified'])}
 cross=gz('unshared-crossings.json.gz');unshared={int(x[k]) for x in cross for k in ('edge_a','edge_b')}
 motor=[];mids=[]
 for e in edges.values():
  c=e['classification']
  if c['kind']=='motor' and c['structure']=='at_grade' and (c['highway'] in MAJOR or int(c.get('lanes_osm') or 0)>=3):
   g=S.LineString(e['geometry_xz'])
   if g.length>1e-5:motor.append(g);mids.append(e['id'])
 mt=S.STRtree(motor);records={};cross_events=[]
 for eid,e in edges.items():
  c=e['classification'];t=tags.get(str(e['way_id']),{})
  if c['kind']!='walk' and not local(e):continue
  reasons=source_reason(e,t,arc_ids)
  if eid in ob:reasons.append('T6_semantic_clearance_uncertified')
  if eid in unshared:reasons.append('source_unshared_vertical_crossing')
  # Explicit closed/locked barriers at endpoints; do not infer a gate without access tags.
  for n in (e['u'],e['v']):
   nt=nodes.get(n,{}).get('tags',{})
   if nt.get('foot') in ('private','no') or (nt.get('barrier') and (nt.get('access') in ('private','no') or nt.get('locked')=='yes') and nt.get('foot') not in ('yes','permissive','designated')):reasons.append('endpoint_barrier_access_review');break
  crossing=t.get('footway')=='crossing' or t.get('highway')=='crossing'
  contradictory=t.get('crossing')=='unmarked' or t.get('crossing:markings')=='no'
  if crossing and contradictory:reasons.append('unmarked_or_conflicting_crossing_review')
  if c['kind']=='walk' and c['structure']=='at_grade':
   line=S.LineString(e['geometry_xz'])
   for k in mt.query(line,predicate='intersects'):
    me=edges[mids[k]];shared={e['u'],e['v']}&{me['u'],me['v']};g=line.intersection(motor[k]);pt=[]
    if g.geom_type=='Point':pt=[g]
    elif g.geom_type=='MultiPoint':pt=list(g.geoms)
    else:
     # Collinear mapped road/walk coincidence is review-only unless source joins and explicit crossing.
     if not shared and g.length>.15:reasons.append('major_road_centerline_overlap_review');cross_events.append(dict(edge=eid,motor_edge=me['id'],kind='overlap',length_m=g.length))
     continue
    for hit in pt:
     joins=[n for n in shared if np.linalg.norm(np.asarray(nodes[n]['xz'])-np.array(hit.coords[0]))<.02]
     if not joins:
      reasons.append('major_road_crossing_without_source_node');cross_events.append(dict(edge=eid,motor_edge=me['id'],kind='no_shared_source_node',xz=list(hit.coords[0])))
      continue
     # Crossing at a genuinely shared node of a major road needs explicit source evidence, 
     # either on the crossing way or the graph node. A sidewalk ending beside a road 
     # centerline is not a certified crossing if no designation is present.
     marked=[]
     for n in joins:
      nt=nodes[n].get('tags',{});marked.append(nt.get('highway')=='crossing' and nt.get('crossing')!='unmarked' and nt.get('crossing:markings')!='no')
     if not (crossing and not contradictory or any(marked)):
      reasons.append('major_road_shared_node_without_crossing_evidence');cross_events.append(dict(edge=eid,motor_edge=me['id'],kind='shared_node_crossing_untagged',nodes=joins,xz=list(hit.coords[0])))
  reasons=sorted(set(reasons));records[eid]=dict(edge=eid,way=e['way_id'],kind=c['kind'],highway=c['highway'],owner=e['owner_sector'][0]+40*e['owner_sector'][1],length_m=e['length_m'],old_selector_allowed=old_allowed(e,t,arc_ids),strict_policy_allowed=not reasons,reasons=reasons)
 result=dict(overlay_sha256=w.sha(w.DATA/'TomskT6GraphOverlay.json'),actual_overlay_key='road_semantic_overrides',all_overlay_rows=len(ov['road_semantic_overrides']),fail_closed_overlay_ids=sorted(ob),source_unshared_crossings=cross,major_crossing_events=cross_events,strict_excluded_edge_ids=sorted(i for i,r in records.items() if not r['strict_policy_allowed']),old_allowed_ids=sorted(i for i,r in records.items() if r['old_selector_allowed']),strict_allowed_ids=sorted(i for i,r in records.items() if r['strict_policy_allowed']),newly_blocked_old_ids=sorted(i for i,r in records.items() if r['old_selector_allowed'] and not r['strict_policy_allowed']),counts={})
 for k in ('walk','motor'):
  rr=[x for x in records.values() if x['kind']==k]
  result['counts'][k]=dict(edges=len(rr),old_allowed=sum(x['old_selector_allowed'] for x in rr),strict_allowed=sum(x['strict_policy_allowed'] for x in rr),old_newly_blocked=sum(x['old_selector_allowed'] and not x['strict_policy_allowed'] for x in rr),old_newly_blocked_overlay=sum(x['old_selector_allowed'] and 'T6_semantic_clearance_uncertified' in x['reasons'] for x in rr),reasons=dict(collections.Counter(b for x in rr for b in x['reasons'])),old_newly_blocked_reasons=dict(collections.Counter(b for x in rr if x['old_selector_allowed'] for b in x['reasons'])))
 prior=json.loads((w.ROOT/'build/tomsk_t7_pedestrian/walk-fixture-connected.json').read_text('utf8'))
 result['prior_test_routes']=[dict(trail_edge=r['trail_edge'],edges=r['edges'],overlay_hits=[x for x in r['edges'] if x in ob],strict_blocked=[dict(edge=x,reasons=records[x]['reasons']) for x in r['edges'] if x in records and not records[x]['strict_policy_allowed']]) for r in prior['routes']]
 result['policy']='Audit only: source arc and explicit public eligibility, current T6 pedestrian clearance fail closed, uncertain stairs/vertical/water/building/grade/barrier/major crossings withheld. Shared local motor arcs are conditional topology, not designated pedestrian paths. No inferred connection on XY crossings.'
 (O/'city-walk-policy.json').write_text(json.dumps(result,ensure_ascii=False,indent=2),encoding='utf8')
 (O/'city-walk-policy-edges.json.gz').write_bytes(gzip.compress(json.dumps(records,separators=(',',':'),ensure_ascii=False).encode(),mtime=0))
 print(json.dumps(result['counts'],indent=2,ensure_ascii=False));print('prior',result['prior_test_routes'])
 return result,records
if __name__=='__main__':evaluate()

