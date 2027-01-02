"""Independent QA of stored T8 coordinates and source identity, without invoking generator."""
import collections,gzip,json,sys,hashlib
from pathlib import Path
import numpy as np
import tomsk_t7_world_patch as w
import shapely as S
from PIL import Image
R=w.ROOT;O=R/'docs/tomsk-t8-city-foundation';sys.path.insert(0,str(R/'build/tomsk_t4_prep'));import pipeline as p

def read(f):return json.load(gzip.open(f,'rt',encoding='utf8'))
reg=read(O/'TomskT8ModelAnchors.json.gz');rep=json.loads((O/'city-foundation-report.json').read_text('utf8'));allrows=[r for rows in reg['sectors'].values() for r in rows];ids=set();bad=[];n=collections.Counter();maxerr=0.
source_paths=[O/'city-model-source.osm.json.gz',R/'docs/tomsk-t5/roads.osm.json.gz',R/'build/tomsk_t7_urban/urban-osm.json.gz',O/'city-landcover.osm.json.gz']
source={}
for f in source_paths:
 for e in read(f)['elements']:source[(f.name,e['type'][0]+str(e['id']))]=e
mask=np.asarray(Image.open(O/'TomskT8CitySurfaces.png'))
for row in allrows:
 rid=row['id'];q=np.array(row['xz']);x,z=p.cell(*q);n[row['confidence']]+=1
 if rid in ids or row['sector']!=z*40+x or not np.isfinite(q).all():bad.append([rid,'id_or_sector_or_coordinates'])
 ids.add(rid);el=source.get((row['source'],row['source_id']))
 if el is None:bad.append([rid,'missing_source']);continue
 if row['confidence']=='mapped_point':
  delta=np.linalg.norm(q-p.coords([el])[0]);maxerr=max(maxerr,float(delta));
  if delta>.001:bad.append([rid,'mapped_coordinate_moved',float(delta)])
 if row['confidence']=='procedural_candidate':
  if row['placement_status']!='anchor_only' or row['y_hint_m'] is None:bad.append([rid,'missing_ground'])
  px=np.floor((q/np.array([p.W,p.D])+.5)*np.array([mask.shape[1],mask.shape[0]])).astype(int)
  if not (0<=px[0]<mask.shape[1] and 0<=px[1]<mask.shape[0]) or np.any(mask[px[1],px[0]]>0):bad.append([rid,'mapped_surface_overlap'])
  if row['kind']=='street_lamp' and el.get('tags',{}).get('lit')!='yes':bad.append([rid,'no_lit_yes_source'])
  if row['kind']=='bench' and el.get('tags',{}).get('highway') not in ('path','footway','pedestrian'):bad.append([rid,'not_path_source'])
assert len(ids)==rep['total_anchors']
assert hashlib.sha256((O/'TomskT8ModelAnchors.json.gz').read_bytes()).hexdigest()==rep['anchor_sha256']
for path,sha in rep['input_sha256'].items():
 if hashlib.sha256((R/path).read_bytes()).hexdigest()!=sha:bad.append([path,'input_changed'])
result={'rows':len(allrows),'confidence_counts':dict(n),'maximum_exact_source_point_error_m':maxerr,'failures':len(bad),'details':bad[:100],'scope':'Stored source IDs, actual source point coordinate match, sector, proposal support, exclusion of new surface, lamp and bench source tags and hashes. No models or collisions.'}
(O/'qa-t8'/'anchor-independent.json').write_text(json.dumps(result,indent=2),encoding='utf8');print(json.dumps(result));raise SystemExit(1 if bad else 0)
