"""T8 frozen surface areas: mapped parking, plazas, sports/play areas. Generates visual-only land-use masks; never changes terrain or collision."""
from pathlib import Path
import collections,gzip,hashlib,json,sys
import requests,numpy as np
import tomsk_t7_city_landcover as lc
import tomsk_t7_road_profiles as p
import tomsk_t7_world_patch as w
import tomsk_t6_building_patch as b
from PIL import Image
O=w.ROOT/'docs/tomsk-t8-city-foundation';N=lc.N;B='56.378,84.826,56.572,85.152'
Q=f'''[out:json][timeout:100];(wr["amenity"="parking"]({B});wr["highway"="pedestrian"]["area"="yes"]({B});wr["leisure"~"^(pitch|playground|sports_centre)$"]({B});wr["landuse"="recreation_ground"]({B}););out geom;'''

def fetch():
 target=O/'city-surface-source.osm.json.gz'
 if target.exists():return
 for uri in ['https://overpass-api.de/api/interpreter','https://overpass.kumi.systems/api/interpreter']:
  try:
   r=requests.get(uri,params={'data':Q},timeout=130,headers={'User-Agent':'UNBOUND local Tomsk public surface research'});r.raise_for_status();d=r.json();assert isinstance(d.get('elements'),list) and not d.get('remark')
   target.write_bytes(gzip.compress(r.content,mtime=0));(O/'city-surface-source.manifest.json').write_text(json.dumps({'source':uri,'query':Q,'timestamp':d.get('osm3s',{}).get('timestamp_osm_base'),'raw_sha256':hashlib.sha256(r.content).hexdigest(),'elements':len(d['elements']),'license':'OSM contributors, ODbL 1.0'},indent=2),encoding='utf8');return
  except Exception as e: print(uri,repr(e),flush=True)
 raise RuntimeError('No complete current OSM input')

def main():
 fetch();data=json.load(gzip.open(O/'city-surface-source.osm.json.gz','rt',encoding='utf8'));stats=collections.Counter();records=[];m=[np.zeros((N,N),np.uint8) for _ in range(3)]
 for el in data['elements']:
  t=el.get('tags',{});surface=t.get('surface');parking=t.get('amenity')=='parking';plaza=t.get('highway')=='pedestrian';rec=t.get('leisure') in ('pitch','playground','sports_centre') or t.get('landuse')=='recreation_ground'
  if t.get('location')=='underground' or t.get('parking') in ('underground','multi-storey') or t.get('building') not in (None,'no') or t.get('access')=='no':continue
  # Hard/paving and loose aggregate are explicit; parking/plaza without surface gets visually neutral proxy. Never mark grass pitches as pavement.
  if surface in ('asphalt','concrete','concrete:plates','paved','paving_stones','sett','cobblestone'):c=0
  elif surface in ('gravel','fine_gravel','compacted','sand','earth','ground','dirt','unpaved','woodchips'):c=1
  elif surface is None and (parking or plaza):c=2
  else:continue
  g=lc.pipeline.source_geom(el,stats)
  if g is None or g.is_empty:continue
  g=g.intersection(lc.pipeline.bound)
  if g.area<3.:continue
  lc.fill(m[c],g);records.append({'id':el['type'][0]+str(el['id']),'category':c,'source_type':'parking' if parking else 'plaza' if plaza else 'recreation','source_surface':surface,'area_m2':g.area})
 bound=np.zeros((N,N),np.uint8);lc.fill(bound,lc.pipeline.bound);ex=np.zeros_like(bound)
 _,rt,_,_=p.read_sources()
 for g in rt.geometries:lc.fill(ex,g)
 db=json.load(gzip.open(w.ROOT/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz','rt',encoding='utf8'))
 for rows in db['tiles'].values():
  for r in rows:
   for s in r[-1]:lc.fill(ex,b.poly(s[2]))
 wd=json.loads((w.ROOT/'docs/tomsk-t3-water.osm.json').read_text('utf8'))
 for e in wd['elements']:
  t=e.get('tags',{});
  if e['type']=='node' or not(t.get('natural')=='water' or 'water' in t or t.get('waterway')=='riverbank' or t.get('landuse')=='reservoir'):continue
  g=lc.pipeline.source_geom(e,stats)
  if g is not None and not g.is_empty:lc.fill(ex,g)
 legal=(bound>0)&(ex==0);masks=[(x>0)&legal for x in m];masks[1]&=~masks[0];masks[2]&=~(masks[0]|masks[1]);assert not np.any((masks[0]|masks[1]|masks[2])&~legal)
 img=Image.fromarray(np.stack(masks,axis=-1).astype('uint8')*255,'RGB');img.save(O/'TomskT8CitySurfaces.png',optimize=True);img.resize((2048,2048),Image.Resampling.BOX).save(O/'TomskT8CitySurfacesMobile.png',optimize=True)
 pxarea=lc.dim.prod()/N**2;report={'source_records':len(records),'source_types':dict(collections.Counter(r['source_type'] for r in records)),'classes':['mapped hard/paved','mapped loose/earth','generic unspecifed parking/plaza'],'area_m2':[float(x.sum()*pxarea) for x in masks],'source_sha':w.sha(O/'city-surface-source.osm.json.gz'),'clipping':'exclude actual mapped roads, building footprints, water, outside city. Visual raster only; no colliders, exact paving materials not claimed.','records':records}
 (O/'city-surfaces-report.json').write_text(json.dumps(report,indent=2,ensure_ascii=False),encoding='utf8');print({k:v for k,v in report.items() if k!='records'},flush=True)
if __name__=='__main__':main()
