import datetime,gzip,hashlib,json,time,re
from pathlib import Path
import requests
out=Path(__file__).parent/'sources';out.mkdir(exist_ok=True)
snapshot="2026-12-31T21:11:20Z"
bbox="56.372,84.810,56.577,85.170"
query='[out:json][timeout:180][date:"'+snapshot+'"];way["highway"]('+bbox+')->.roads;(.roads;node(w.roads);rel(bw.roads)["type"~"^restriction"];);out geom;'
p=out/'roads.osm.json.gz'
if not p.exists():
 (out/'roads.overpassql').write_text(query,'utf8')
 for endpoint in ['https://overpass-api.de/api/interpreter','https://overpass.private.coffee/api/interpreter','https://overpass.kumi.systems/api/interpreter']:
  try:
   r=requests.get(endpoint,params={'data':query},timeout=240,headers={'User-Agent':'UNBOUND-MapPrep/1.0'})
   r.raise_for_status(); d=r.json();print('result',endpoint,len(r.content),len(d.get('elements',[])),flush=True)
   if 'remark' in d or not d.get('elements'):raise ValueError(d.get('remark','empty'))
   ar=gzip.compress(r.content,compresslevel=5,mtime=0);p.write_bytes(ar)
   (out/'roads.manifest.json').write_text(json.dumps({'snapshot_requested':snapshot,'osm_base':d['osm3s'].get('timestamp_osm_base'),'endpoint':endpoint,'query':query,'license':'ODbL 1.0','license_url':'https://www.openstreetmap.org/copyright','credit':'© OpenStreetMap contributors','retrieved_utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),'elements':len(d['elements']),'sha256_json':hashlib.sha256(r.content).hexdigest(),'sha256_gzip':hashlib.sha256(ar).hexdigest()},ensure_ascii=False,indent=2),'utf8')
   break
  except Exception as e:print('attempt failed',endpoint,repr(e),flush=True);time.sleep(8)
else: print('already archived')
