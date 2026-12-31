import collections,csv,gzip,json,sys,pathlib,math,hashlib
import numpy as np
import pipeline as m
from pipeline import *
GRAF=HERE/'graph';P=HERE/'review';H=HERE/'handoff';H.mkdir(exist_ok=True)
edges=json.load(gzip.open(GRAF/'edges.json.gz','rt',encoding='utf8'));nodes=json.load(gzip.open(GRAF/'nodes.json.gz','rt',encoding='utf8'));tags=json.load(gzip.open(GRAF/'source-way-tags.json.gz','rt',encoding='utf8'))
controls=json.load(gzip.open(GRAF/'candidate-control-profiles.json.gz','rt',encoding='utf8'));sector=json.load(gzip.open(GRAF/'sectors.json.gz','rt',encoding='utf8'))
issues=json.load(gzip.open(P/'issues.json.gz','rt',encoding='utf8'))['issues']
area_fix=0
for e in edges:
 k=e['classification']
 if k['structure']=='area_not_line':
  for mode in ('motor','foot','bicycle'):
   if k[mode+'_candidate_public']:area_fix+=1
   k[mode+'_candidate_public']=False
m.edges=edges;m.nmap=nodes;m.way_to_edges=collections.defaultdict(list)
for e in edges:m.way_to_edges[e['way_id']].append(e['id'])
con=m.connectivity();turn=m.resolve_turns();zipj(GRAF/'edges.json.gz',edges)
val=json.loads((GRAF/'validation.json').read_text('utf8'));val['connected_components']=con;val['turn_status']=turn;val['highway_area_mode_arcs_removed_from_candidate_graph']=area_fix
write(GRAF/'validation.json',val)
height_info={}
for f in building_dir.glob('*.json.gz'):
 for r in json.load(gzip.open(f,'rt',encoding='utf8')):
  height_info[r[0]]={'min_height':r[6],'source_height':r[4],'type':r[2],'raw_tags':r[9]}
wetmeta={q['id']:{'estimated_width':bool(q['width_estimate']),'kind':q['kind']} for q in FEATURES}
def classify_issue(i):
 e=edges[i['edge']];k=e['classification'];d=i.get('details',{});r=i['reason'];h=k['highway'];active=k['kind'] in ('motor','walk')
 if not active:return 'REFERENCE_ONLY','non_existing_or_non_line_feature','Keep future/reference geometry only; never build from a proposed/construction tag.'
 if r=='building_overlap':
  b=height_info.get(d['t4_osm_id'],{});d['building_height_evidence']=b
  if k['structure']!='at_grade' or b.get('min_height',0)>0:
   return 'CHECK_3D_CLEARANCE','structure_or_elevated_part','Keep road axis; reconcile bridge/passage and measured soffit/raised-part clearance, then intersect full 3D solids.'
  if d['centerline_overlap_m']>.5:
   return 'BLOCK_PHYSICS','confirmed_source_XY_centerline_conflict','Inspect real source building/road first; actual passage needs opening, otherwise correct footprint or lane alignment with authoritative source. Do not remove building or move axis automatically.'
  return 'CHECK_WIDTH','buffer_only_building_overlap','Verify road width/kerb; candidate buffer only, narrow width locally if observed or build junction edge exactly; no axis shift without evidence.'
 if r=='water_overlap':
  d['water_evidence']=wetmeta.get(d['osm_water_feature'],{})
  if k['structure']!='at_grade':
   return 'CHECK_3D_CLEARANCE','expected_structural_XY_crossing','Water overlap expected for bridge/ford/tunnel. Require actual deck or submerged passage data, no terrain-level road.'
  if d['centerline_overlap_m']>.5:
   return 'BLOCK_PHYSICS','confirmed_source_XY_centerline_conflict','Verify bridge/culvert/ford tags and water boundary. Preserve axis and classify crossing before any support mesh; never fill river to fake road.'
  return 'CHECK_WIDTH','buffer_only_water_overlap','Check mapped bank and real width; preserve dry bank and clip diagnostic mask only; no physical support until resolved.'
 if r=='same_layer_unshared_crossing_review':
  return 'BLOCK_TOPOLOGY','unshared_same_layer_crossing','Review source nodes and actual signs at crossing. If truly at grade create one legal shared junction; if different grade set structure. Never weld by proximity alone.'
 if r=='separated_or_unknown_vertical':
  return 'CHECK_3D_CLEARANCE','expected_or_unknown_grade_separation','No joining unless proven legal actual access; provide clearance envelope and deck profile.'
 if r=='independent_altimetry_discrepancy_zone':
  return 'BLOCK_PHYSICS','independent_lidar_residual','Obtain independent cross-track DSM/DTM or survey; inspect T2 canopy, no universal bias shift; re-bake water/building foundations only after terrain correction approved.'
 if r.endswith('_unknown'):
  return 'BLOCK_PHYSICS','vertical_unknown','Retain graph and entry markers, no physical surface. Require longitudinal profile and clearances in common datum; design only a labeled provisional deck with explicit user approval, not claimed real.'
 if r=='area_not_line':return 'REFERENCE_ONLY','OSM_highway_area','Use polygonal walk/driving surface only after area routing review, never the outer boundary as a route.'
 if r=='endpoint_grade_infeasible':return 'BLOCK_PHYSICS','design_grade_constraint_infeasible','Check adjacent junction elevation and DEM bias; solve continuous grade over adjacent chain with endpoint anchors rather than forcing each short edge.'
 if r=='cut_fill_delta':return 'CHECK_EARTHWORK','proposed_cut_fill_only','Inspect constrained grade, estimate volume with road cross-section; regenerate foundation and water/collision after authorized changes. Not a real measured road error.'
 return 'QA_EVIDENCE','DEM_difference_only','Two elevation models disagree; verify via independent altimetry/survey and neighborhood continuity. Do not assume GEDTM is truth.'
counts=collections.Counter();reason=collections.Counter();records=[]
for i in issues:
 state,typ,fix=classify_issue(i);i['handoff_status']=state;i['evidence_type']=typ;i['resolution_rule']=fix;counts[state]+=1;reason[typ]+=1;records.append(i)
zipj(H/'triage.json.gz',{'by_status':dict(counts),'by_evidence_type':dict(reason),'issues':records})
with (H/'triage.csv').open('w',newline='',encoding='utf-8-sig') as f:
 wr=csv.writer(f);wr.writerow(['issue_id','status','evidence_type','edge_id','way_id','reason','longitude','latitude','resolution_rule','details'])
 for i in records:wr.writerow([i['issue_id'],i['handoff_status'],i['evidence_type'],i['edge'],i['osm_way'],i['reason'],*i['representative_lonlat'],i['resolution_rule'],json.dumps(i.get('details',{}),ensure_ascii=False)])
state_edge=collections.defaultdict(set)
for i in records:state_edge[i['edge']].add(i['handoff_status'])
owners=collections.defaultdict(list);readiness=collections.Counter();road_candidates=collections.Counter()
for e in edges:
 k=e['classification'];st=state_edge[e['id']];t=tags[str(e['way_id'])];node_bar=any(nodes[n]['tags'].get('barrier') not in (None,'no') for n in (e['u'],e['v']))
 if k['kind']=='inactive' or k['structure']=='area_not_line':state='excluded_reference'
 elif k['structure']!='at_grade':state='vertical_unresolved'
 elif 'BLOCK_PHYSICS' in st or 'BLOCK_TOPOLOGY' in st:state='blocked_geometric'
 elif 'CHECK_WIDTH' in st or 'CHECK_3D_CLEARANCE' in st:state='width_clearance_review'
 elif 'CHECK_EARTHWORK' in st or 'QA_EVIDENCE' in st:state='model_or_cutfill_review'
 elif str(e['id']) in controls:state='provisional_clean_skin_only'
 else:state='review_other'
 e['handoff_state']=state;e['conditional_or_barrier_route_review']=node_bar or any(x.endswith(':conditional') for x in t)
 readiness[state]+=1;road_candidates[(k['kind'],state)]+=1
 x,z=e['owner_sector'];owners[f'{x},{z}'].append(e)
manifest={}
for key,es in owners.items():
 nkeys=sorted({n for e in es for n in (e['u'],e['v'])})
 part={'sector':key,'edge_records':es,'nodes':{n:nodes[n] for n in nkeys},'candidate_s_world_y':{str(e['id']):controls[str(e['id'])] for e in es if str(e['id']) in controls}}
 p=H/'owner-chunks'/(key.replace(',','_')+'.json.gz');zipj(p,part)
 manifest[key]={'file':str(p.relative_to(H)).replace('\\','/'),'edges':len(es),'compressed_bytes':p.stat().st_size,'sha256':hashf(p)}
deps={}
for k,es in sector['index'].items():
 owner_keys=sorted({f'{edges[i]["owner_sector"][0]},{edges[i]["owner_sector"][1]}' for i in es})
 deps[k]={'edge_ids':es,'owner_chunks':owner_keys}
assert sum(d['edges'] for d in manifest.values())==len(edges)
write(H/'sector-manifest.json',{'origin_xz':sector['origin_xz'],'size_m':500,'owner_chunks':manifest,'sector_dependencies':deps,'note':'Read each owner chunk once, refcount by streaming sector; use exact edge ids; repeated references are not duplicate geometry. gzip JSON is offline build input, not game resource imported yet.'})
bridge_inventory=[]
for e in edges:
 k=e['classification'];t=tags[str(e['way_id'])]
 if t.get('bridge') not in (None,'no','0') or t.get('tunnel') not in (None,'no','0') or k['structure'] in ('explicit_layer_unknown','ford_unknown','covered_unknown','elevator_unknown'):
  p=e['profile']; bridge_inventory.append({'edge':e['id'],'osm_way':e['way_id'],'name':t.get('bridge:name') or t.get('name'),'kind':k['kind'],'status':e['handoff_state'],'structure':k['structure'],
    'length_m':e['length_m'],'width_m':k['width_candidate_m'],'width_source':k['width_source'],'source_tags':{x:t[x] for x in t if x in ('bridge','tunnel','layer','name','bridge:name','ref','width','lanes','height','ele','bridge:height','min_height','incline','maxheight','maxheight:physical','highway','covered','ford')},
    'deck_height_verified':False,'endpoints_world_xz':[[p[0][0],p[0][1]],[p[-1][0],p[-1][1]]],
    'endpoint_T2_world_y_reference_not_deck':[p[0][2],p[-1][2]],'water_ids':e['conflicts']['water_ids']})
zipj(H/'bridge-tunnel-inventory.json.gz',bridge_inventory)
q={'issue_status_counts':dict(counts),'evidence_type_counts':dict(reason),'dedup_edges_by_readiness':dict(readiness),'class_readiness':{':'.join(k):v for k,v in road_candidates.items()},'owner_chunks':len(manifest),'sector_index_count':len(deps),'owner_chunk_bytes':sum(r['compressed_bytes'] for r in manifest.values()),'mapped_bridge_tunnel_and_other_structures':len(bridge_inventory),'area_perimeter_candidate_modes_removed':area_fix,'connected_components':con,'turn_status':turn}
write(H/'summary.json',q)
print(json.dumps(q,ensure_ascii=False,indent=2)[:5000],flush=True)
