import collections,csv,gzip,json,sys,pathlib,math,hashlib
import numpy as np
from shapely.geometry import Polygon
from shapely import make_valid
from pipeline import *
H=HERE/'handoff';GRAF=HERE/'graph'
edges=json.load(gzip.open(GRAF/'edges.json.gz','rt',encoding='utf8'));nodes=json.load(gzip.open(GRAF/'nodes.json.gz','rt',encoding='utf8'));turns=json.load(gzip.open(GRAF/'turn-restrictions.json.gz','rt',encoding='utf8'))
manifest=json.loads((H/'sector-manifest.json').read_text('utf8'));seen={};errs=[]
for key,entry in manifest['owner_chunks'].items():
 p=H/entry['file']
 if hashf(p)!=entry['sha256']:errs.append(('chunk_sha',key))
 item=json.load(gzip.open(p,'rt',encoding='utf8'))
 if item['sector']!=key or len(item['edge_records'])!=entry['edges']:errs.append(('chunk_count_key',key))
 for r in item['edge_records']:
  id=r['id']
  if id in seen:errs.append(('duplicate_edge',id))
  seen[id]=key
  if r['u'] not in item['nodes'] or r['v'] not in item['nodes']:errs.append(('missing_edge_node',id))
  if r['handoff_state']=='provisional_clean_skin_only' and str(id) not in item['candidate_s_world_y']:errs.append(('missing_clean_profile',id))
  if r['classification']['structure']!='at_grade' and str(id) in item['candidate_s_world_y']:errs.append(('invented_structural_height',id))
for key,s in manifest['sector_dependencies'].items():
 expected=sorted({seen[id] for id in s['edge_ids']})
 if expected!=s['owner_chunks']:errs.append(('dependency_mismatch',key))
 if any(o not in manifest['owner_chunks'] for o in s['owner_chunks']):errs.append(('dependency_missing',key))
if len(seen)!=len(edges):errs.append(('edge_count',len(seen),len(edges)))
area_out=[];bad=[]
for w in ways.values():
 if w.get('tags',{}).get('area')!='yes':continue
 if w['nodes'][0]!=w['nodes'][-1]:
  bad.append(w['id']);continue
 geom=make_valid(Polygon(coords(w))).intersection(CITY)
 if geom.area<=0.01:continue
 area_out.append({'osm_way':w['id'],'tags':w['tags'],'area_m2':float(geom.area),'local_geometry':json.loads(shapely.to_geojson(geom)),'routing':'not a perimeter; polygon surface review needed'})
zipj(H/'mapped-highway-areas.json.gz',{'areas':area_out,'invalid_non_closed_way_ids':bad})
# Explicit ordinary motorcar restrictions, preserving all conditional/exception modes separately.
motor_arcs=json.load(gzip.open(GRAF/'motor-arcs.json.gz','rt',encoding='utf8'));arc={a[0]:a for a in motor_arcs};outs=collections.defaultdict(list)
for a,u,v in motor_arcs:outs[u].append(a)
rule=[]
for t in turns:
 tags=t['tags'];r=tags.get('restriction:motorcar',tags.get('restriction:motor_vehicle',tags.get('restriction','')))
 if t['status']!='resolved_node_candidates':continue
 ex={x.strip() for x in tags.get('except','').split(';') if x.strip()}
 cond={k:v for k,v in tags.items() if k.endswith(':conditional')}
 if ex&{'motorcar','motor_vehicle','vehicle'} or cond or not r.startswith(('no_','only_')):
  rule.append({'relation':t['osm_relation'],'apply':'mode_or_conditional_review','tags':tags});continue
 incoming=t['incoming_motor_candidates'];outgoing=t['outgoing_motor_candidates']
 if any(x not in arc for x in incoming+outgoing):errs.append(('turn_arc_missing',t['osm_relation']));continue
 pairs=[]
 for f in incoming:
  u=arc[f][2]
  if r.startswith('no_'):pairs.extend([[f,a] for a in outgoing if arc[a][1]==u])
  else:pairs.extend([[f,a] for a in outs[u] if a not in outgoing])
 rule.append({'relation':t['osm_relation'],'apply':'ordinary_motorcar_candidate_no_turn_pairs','restriction':r,'pairs':pairs,'tags':tags})
zipj(H/'ordinary-motorcar-turn-candidates.json.gz',rule)
q={'owner_chunks_verified':len(manifest['owner_chunks']),'cross_sector_edges_verified':len(seen),'sector_dependencies_verified':len(manifest['sector_dependencies']),'closed_osm_highway_areas':len(area_out),'area_warnings_nonclosed':bad,
   'ordinary_motorcar_turn_restrictions_with_candidate_pairs':sum(x['apply']=='ordinary_motorcar_candidate_no_turn_pairs' for x in rule),'ordinary_motorcar_turn_pairs_count_before_dedup':sum(len(x.get('pairs',[])) for x in rule),'conditional_or_mode_review':sum(x['apply']=='mode_or_conditional_review' for x in rule),'errors':errs,'note':'No runtime routing deployed; barrier and conditional transit semantics remain explicit review. Explicit only/no traffic pairs are ordinary-motorcar proposals, not a fully validated route engine.'}
write(H/'verify.json',q);print(q,flush=True)
if errs:raise RuntimeError('handoff verify failed')
