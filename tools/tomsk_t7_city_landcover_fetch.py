"""Whole-city landcover source, ODbL attribution retained. No roads/physics changed."""
from pathlib import Path
import requests,json,gzip,hashlib
O=Path(__file__).resolve().parents[1]/'build/tomsk_t7_city_materials';O.mkdir(exist_ok=True)
bbox='56.378,84.826,56.572,85.152'
q=f'''[out:json][timeout:120];(
 wr["landuse"~"^(grass|meadow|forest|village_green|recreation_ground)$"]({bbox});
 wr["natural"~"^(wood|scrub|grassland|heath)$"]({bbox});
 wr["leisure"~"^(park|garden)$"]({bbox});
 wr["surface"="grass"]["leisure"~"^(pitch|playground)$"]({bbox});
);out geom;'''
for uri in ['https://overpass-api.de/api/interpreter','https://overpass.kumi.systems/api/interpreter','https://overpass.private.coffee/api/interpreter']:
 try:
  r=requests.get(uri,params={'data':q},timeout=150,headers={'User-Agent':'UNBOUND local project OSM land-cover research'})
  r.raise_for_status();db=r.json();assert 'elements' in db and not db.get('remark');raw=r.content
  (O/'city-landcover.osm.json.gz').write_bytes(gzip.compress(raw,mtime=0))
  (O/'city-landcover.manifest.json').write_text(json.dumps(dict(url=uri,query=q,license='ODbL 1.0, OpenStreetMap contributors',source_timestamp=db.get('osm3s',{}).get('timestamp_osm_base'),elements=len(db['elements']),raw_sha=hashlib.sha256(raw).hexdigest()),indent=2),encoding='utf8')
  print('CITY LANDCOVER',len(db['elements']),uri,flush=True);break
 except Exception as e:print(uri,repr(e),flush=True)
else:raise SystemExit(1)

