"""Fetch explicit OSM mapped courtyard and urban detail features in pilot."""
import requests,json,gzip,time,hashlib
from pathlib import Path
O=Path(__file__).resolve().parents[1]/'build/tomsk_t7_urban'
bbox='56.44926,84.93323,56.46744,84.96590'
q=f'''[out:json][timeout:60];(
 nwr["amenity"="parking"]({bbox});
 nwr["leisure"~"^(playground|pitch|park|garden)$"]({bbox});
 nwr["landuse"~"^(grass|meadow|recreation_ground)$"]({bbox});
 nwr["natural"~"^(tree|tree_row|wood|scrub)$"]({bbox});
 nwr["barrier"~"^(fence|hedge|bollard)$"]({bbox});
 node["highway"="street_lamp"]({bbox});
 node["amenity"="bench"]({bbox});
);out geom;'''
for uri in ['https://overpass-api.de/api/interpreter','https://overpass.kumi.systems/api/interpreter','https://overpass.private.coffee/api/interpreter']:
 try:
  r=requests.get(uri,params={'data':q},timeout=75,headers={'User-Agent':'UNBOUND local map development OSM research'})
  r.raise_for_status();db=r.json();assert 'elements' in db and not db.get('remark');raw=r.content
  (O/'urban-osm.json.gz').write_bytes(gzip.compress(raw,mtime=0));(O/'urban-osm.manifest.json').write_text(json.dumps(dict(url=uri,query=q,license='ODbL 1.0, OpenStreetMap contributors',source_timestamp=db.get('osm3s',{}).get('timestamp_osm_base'),elements=len(db['elements']),raw_sha=hashlib.sha256(raw).hexdigest()),indent=2),encoding='utf8')
  print('OSM urban details',len(db['elements']),uri,flush=True);break
 except Exception as e:print(uri,repr(e),flush=True)
else:raise SystemExit(1)
