"""Download public Tomsk OSM street furniture and model anchor geometry. Offline generator can run without this refresh."""
from pathlib import Path
import gzip, json, hashlib, requests
ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/'docs/tomsk-t8-city-foundation'
B='56.378,84.826,56.572,85.152'
Q=f'''[out:json][timeout:100];(
 nwr["natural"~"^(tree|tree_row)$"]({B});
 nwr["amenity"~"^(bench|shelter|waste_basket|waste_disposal|bus_station|bicycle_parking|drinking_water|fountain)$"]({B});
 nwr["highway"~"^(street_lamp|bus_stop|traffic_signals|traffic_sign|crossing)$"]({B});
 nwr["public_transport"~"^(platform|stop_position)$"]({B});
 nwr["barrier"~"^(bollard|fence|hedge|guard_rail|gate)$"]({B});
 nwr["leisure"~"^(playground|picnic_table)$"]({B});
);out geom;'''
if __name__=='__main__':
 OUT.mkdir(parents=True,exist_ok=True)
 target=OUT/'city-model-source.osm.json.gz'
 if target.exists(): raise SystemExit('Frozen input exists; preserve it and use a new snapshot for refresh')
 for uri in ['https://overpass-api.de/api/interpreter','https://overpass.kumi.systems/api/interpreter','https://overpass.private.coffee/api/interpreter']:
  try:
   r=requests.get(uri,params={'data':Q},timeout=130,headers={'User-Agent':'UNBOUND local Tomsk map public data research'});r.raise_for_status(); d=r.json(); assert isinstance(d.get('elements'),list) and not d.get('remark')
   target.write_bytes(gzip.compress(r.content,mtime=0))
   (OUT/'city-model-source.manifest.json').write_text(json.dumps({'source':uri,'query':Q,'timestamp':d.get('osm3s',{}).get('timestamp_osm_base'),'raw_sha256':hashlib.sha256(r.content).hexdigest(),'elements':len(d['elements']),'license':'OpenStreetMap contributors, ODbL 1.0'},indent=2),encoding='utf8')
   print('Fetched',len(d['elements']),uri,flush=True);break
  except Exception as e: print(uri,repr(e),flush=True)
 else: raise SystemExit(1)
