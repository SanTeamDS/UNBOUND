"""Prioritize unresolved structural links and missing skin from existing full road QA."""
from pathlib import Path
import json,gzip,collections,math
import numpy as np
ROOT=Path(__file__).resolve().parents[1];O=ROOT/'build/tomsk_t7_city_roads'
edges=json.load(gzip.open(ROOT/'build/tomsk_t5_prep/graph/edges.json.gz','rt',encoding='utf8'));tags=json.load(gzip.open(ROOT/'build/tomsk_t5_prep/graph/source-way-tags.json.gz','rt',encoding='utf8'))
overlay=json.loads((ROOT/'godot/game/world/tomsk/TomskT6GraphOverlay.json').read_text('utf8'));blocked={r['source_edge_id'] for r in overlay['road_semantic_overrides']};derives={r['source_edge_id'] for r in overlay['derived_parts']}
strict=[e for e in edges if e['classification']['kind']=='motor' and e['classification']['motor_candidate_public'] and e['classification']['structure']=='at_grade' and e['id'] not in blocked]
public=[e for e in edges if e['classification']['kind']=='motor' and e['classification']['motor_candidate_public']]
strictids={e['id'] for e in strict};excluded=[e for e in public if e['id'] not in strictids]
class DSU:
 def __init__(self):self.p={}
 def get(self,x):
  self.p.setdefault(x,x)
  while self.p[x]!=x:self.p[x]=self.p[self.p[x]];x=self.p[x]
  return x
 def join(self,a,b):
  a,b=self.get(a),self.get(b)
  if a!=b:self.p[a]=b
d=DSU()
rows=[e for e in strict if e['id'] not in derives]+overlay['derived_parts']
for e in rows:d.join(e['u'],e['v'])
lens=collections.Counter()
for e in rows:lens[d.get(e['u'])]+=e['length_m']
# Excluded source chains may connect through internal bridge nodes.
x=DSU()
for e in excluded:x.join(e['u'],e['v'])
groups=collections.defaultdict(list)
for e in excluded:groups[x.get(e['u'])].append(e)
priorities=[]
for rr in groups.values():
 roots={d.get(n) for e in rr for n in (e['u'],e['v']) if n in d.p}
 ll=sorted((lens[k] for k in roots),reverse=True)
 if len(roots)<2:continue
 rec=[]
 for e in rr:
  t=tags[str(e['way_id'])];rec.append(dict(edge=e['id'],osm_way=e['way_id'],structure=e['classification']['structure'],name=t.get('name'),source_tags={k:v for k,v in t.items() if k in ('bridge','tunnel','layer','name','highway','lanes','width','surface','covered','access','service')},overlay_blocked=e['id'] in blocked,length_m=e['length_m'],endpoints_xz=[e['geometry_xz'][0],e['geometry_xz'][-1]]))
 priorities.append(dict(component_count=len(roots),component_lengths_m=ll,potential_extra_connected_length_m=sum(ll)-ll[0],excluded_chain_length_m=sum(e['length_m'] for e in rr),contains_provisional_aptekarsky=any(e['id']==2095 for e in rr),edges=rec))
priorities.sort(key=lambda r:r['potential_extra_connected_length_m'],reverse=True)
(O/'structural-priority.json').write_text(json.dumps(dict(policy='Graph topology only, does not certify any structure or legal turn; gain computed independently for each chain, not additive. Investigate actual source survey first. No route changes.',strict_component_count=len(lens),links=priorities),ensure_ascii=False,indent=2),encoding='utf8')
for r in priorities[:15]:
 print(round(r['potential_extra_connected_length_m'],1),[round(x,1) for x in r['component_lengths_m']],json.dumps([(e['edge'],e['osm_way'],e['structure'],e['name'],e['length_m']) for e in r['edges']],ensure_ascii=True))

