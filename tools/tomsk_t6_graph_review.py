"""Conservative T6 route-review metadata, never edits the OSM road graph.

The manifest is independently reviewed source geometry, not a road-clearance
survey. Every affected open roof/elevated passage remains uncertified.
"""
from pathlib import Path
import hashlib,json
ROOT=Path(__file__).resolve().parents[1]
D=ROOT/'docs/tomsk-t6';G=ROOT/'godot/game/world/tomsk'
P=G/'TomskT6GraphOverlay.json'
def read(p):return json.loads(p.read_text('utf8'))
def digest(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
 m=read(D/'building-corrections.json'); o=read(P)
 prior={int(r['source_edge_id']):r for r in o['road_semantic_overrides'] if r['effective_structure'] in ('explicit_nonzero_level_unresolved','mapped_provisional_aperture_review')}
 rows={k:dict(v,vehicle_clearance_certified=False) for k,v in prior.items()}; refs={}
 for b in m['corrections']:
  a=b['action'];sid=b['osm_id']
  if a=='open_roof_surface_only':
   for e in b.get('road_buffer_review',[]):
    n=int(e['edge_id']); refs.setdefault(n,[]).append({'building_osm_id':sid,'source_osm_way':int(e['osm_way']),'kind':e['kind'],'source_tags':e.get('source_tags',{}),'review':'open_roof_top_only_underside_unmeasured','buffer_overlap_m2':e['road_buffer_overlap_m2'],'centerline_overlap_m':e['centerline_overlap_m'],'modeled_upper_surface_clearance_m':e['current_top_minus_highest_ground_m'],'provisional_policy_clearance_m':e['provisional_policy_clearance_m'],'absolute_top_already_insufficient':e['absolute_top_already_insufficient'],'public_candidate':e.get('public_candidate',False)})
  if a in ('split_spans_unresolved','remove_documented_demolished_span'):
   for e in b.get('axis_intersections',[]):
    if e['kind'] not in ('motor','walk'):continue
    n=int(e['edge_id']);refs.setdefault(n,[]).append({'building_osm_id':sid,'source_osm_way':int(e['source_way']),'kind':e['kind'],'review':'documented_demolished_span_removed' if a=='remove_documented_demolished_span' else 'elevated_source_span_unresolved','centerline_overlap_m':e['axis_inside_candidate_span_m'],'modeled_former_top_minus_ground_m':b['span_current_top_y_m']-e['actual_ground_max_y_m'],'provisional_policy_clearance_m':e['provisional_3_4m_or_2_55m_lower_clearance_y_m']-e['actual_ground_max_y_m']})
 for n,review in sorted(refs.items()):
  assert all(r['source_osm_way']==review[0]['source_osm_way'] for r in review)
  if n not in rows:
   kinds={r['review'] for r in review}; mode='open_roof_clearance_unverified' if 'open_roof_top_only_underside_unmeasured' in kinds else ('elevated_source_span_unresolved_clearance' if 'elevated_source_span_unresolved' in kinds else 'documented_demolished_span_removed_ground_review')
   rows[n]={'source_edge_id':n,'source_osm_way':review[0]['source_osm_way'],'effective_structure':mode,'runtime_support':'terrain_review_skin_not_vehicle_certified','status':'Physical ground or review skin is not a certified vehicle route. Structural underside/current legal access unverified; OSM tags and source IDs remain unchanged.','vehicle_clearance_certified':False}
  else:assert int(rows[n]['source_osm_way'])==review[0]['source_osm_way']
  rows[n]['building_clearance_reviews']=review
  rows[n]['modeled_upper_surface_below_policy']=any(bool(r.get('absolute_top_already_insufficient')) for r in review)
 # Independent second-pass axis/solid intersection. The 71 active at-grade /
 # review edges have real modeled volume obstruction, even if raw OSM access
 # flags identify them as candidate roads. Do not cut walls from topology alone.
 # The raw source graph remains byte-identical; only game review fails closed.
 audit=read(D/'source-conflict-second-pass.json')
 residual=[x for x in audit['remaining_source_edge_records'] if x['kind'] in ('motor','walk') and x['semantic_state']!='explicit_nonzero_level_unresolved']
 assert len(residual)==71
 evidence=read(D/'residual-71-failclosed-proposal.json')
 categories={int(x['edge_id']):x for x in evidence['residual_edges']}
 assert set(categories)=={int(x['edge_id']) for x in residual}
 for x in residual:
  n=int(x['edge_id']); ev=categories[n];way=int(x['osm_way']);assert int(ev['source_osm_way'])==way
  if n not in rows:
   rows[n]={'source_edge_id':n,'source_osm_way':way,'effective_structure':'actual_source_axis_solid_conflict_unresolved','runtime_support':'blocked_by_retained_volume_review','status':'Actual retained modeled solid intersects source axis. No geometry cut or public routing promotion without source evidence.','vehicle_clearance_certified':False}
  else:assert int(rows[n]['source_osm_way'])==way
  rows[n]['runtime_support']='blocked_by_retained_volume_review'
  rows[n]['automatic_route_allowed']=False
  assert ev['building_osm_ids']==x['solid_source_ids_after'] and abs(ev['actual_T6_solid_axis_overlap_m']-x['after_T6_solid_axis_overlap_m'])<1e-8
  ae=list(ev.get('source_access_evidence',[]))
  # Include explicitly mapped boundary entrances, even when the source node
  # has no access tag (school entrance is not proof of public through access).
  for b in ev.get('building_reviews',[]):
   for node in b.get('boundary_nodes',[]):
    tags=node.get('tags',{})
    if node.get('axis_distance_m',1e9)<.10 and (tags.get('entrance') or tags.get('access') or tags.get('barrier')):
     if not any(r.get('osm_node')==node['osm_node'] for r in ae):ae.append({'source':'OSM building boundary node','osm_node':node['osm_node'],'entrance':tags.get('entrance'),'access':tags.get('access'),'barrier':tags.get('barrier'),'door':tags.get('door')})
  known={47620:'source_customer_garage_doors_no_public_through',11232:'source_private_gate_no_public_through',5923:'source_school_entrance_not_public_through'}
  access_status=known.get(n,ev['classification_group'])
  rows[n]['residual_ground_volume_conflict']=True
  rows[n]['residual_solid_review']={'classification':ev['classification_group'],'access_status':access_status,'access_evidence':ae,'source_tags':ev['source_tags'],'source_disposition':ev['geometry_action'],'source_reason':ev['reason'],'after_T6_solid_axis_overlap_m':x['after_T6_solid_axis_overlap_m'],'solid_source_ids_after':x['solid_source_ids_after'],'remaining_solid_intervals_xz':x['remaining_solid_intervals_xz']}
 for r in rows.values():r['automatic_route_allowed']=False;r['pedestrian_clearance_certified']=False
 o['residual_solid_review_count']=len(residual)
 o['residual_review_source_sha256']=digest(D/'source-conflict-second-pass.json')
 o['residual_classification_sha256']=digest(D/'residual-71-failclosed-proposal.json')
 o['road_semantic_overrides']=[rows[n] for n in sorted(rows)]
 o['road_pack_sha256']=digest(G/'TomskRoads.t5r');o['building_pack_sha256']=digest(G/'TomskBuildings.t4b')
 o['baseline_road_pack_sha256']='4962b67f6be59c8aa5a5ac471cad4c685b8b62066d08d4ad83311da6faf5e1ea'
 o['building_review_source_sha256']=digest(D/'building-corrections.json')
 o['clearance_policy']='All T6 affected roof/span and mapped-passage edges are explicitly not vehicle-certified. A modeled upper surface is not measured underside. Nonzero-level roads remain marker-only. All 71 residual active modeled volume conflicts are explicit fail-closed routing reviews; no auto routing through any T6 affected edge. No raw graph legal/access edits.'
 P.write_text(json.dumps(o,ensure_ascii=False,separators=(',',':'))+'\n','utf8')
 print('semantic edges',len(rows),'review edges',len(refs),'modeled top already below policy',sum(bool(r.get('modeled_upper_surface_below_policy')) for r in rows.values()))
if __name__=='__main__':main()