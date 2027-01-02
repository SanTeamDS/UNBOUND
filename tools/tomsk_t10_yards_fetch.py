"""Freeze supplement to the T8 survey; never fabricate missing observations."""
from pathlib import Path
import gzip, json, hashlib, urllib.request, urllib.parse
OUT=Path(__file__).resolve().parents[1]/'docs/tomsk-t10-yards'
BOX='56.378,84.826,56.572,85.152'
SEL=['["amenity"="parking_space"]','["area:highway"="service"]','["highway"="service"]["area"="yes"]','["man_made"="courtyard"]','["landuse"="courtyard"]','["place"="courtyard"]','["landuse"="garages"]','["leisure"="playground"]["surface"]','["leisure"="pitch"]["surface"]']
Q='[out:json][timeout:90];('+''.join('wr'+s+'('+BOX+');' for s in SEL)+');out geom;'
def main():
 OUT.mkdir(parents=True,exist_ok=True)
 if (OUT/'yard-survey.osm.json.gz').is_file(): return
 for endpoint in ['https://overpass-api.de/api/interpreter','https://overpass.kumi.systems/api/interpreter']:
  try:
   req=urllib.request.Request(endpoint+'?'+urllib.parse.urlencode({'data':Q}),headers={'User-Agent':'UNBOUND Tomsk open map evidence (project user request)'})
   with urllib.request.urlopen(req,timeout=65) as r: buf=r.read()
   data=json.loads(buf)
   if 'remark' in data or not isinstance(data.get('elements'),list): raise ValueError('incomplete')
   (OUT/'yard-survey.osm.json.gz').write_bytes(gzip.compress(buf,mtime=0))
   (OUT/'yard-survey.manifest.json').write_text(json.dumps(dict(endpoint=endpoint,query=Q,licence='OSM contributors ODbL 1.0',utc=data['osm3s']['timestamp_osm_base'],elements=len(data['elements']),raw_sha256=hashlib.sha256(buf).hexdigest()),indent=2),encoding='utf8')
   print(len(data['elements']),flush=True);return
  except Exception as e: print(endpoint,repr(e),flush=True)
 raise SystemExit('Supplement unavailable; no replacement guessed.')
if __name__=='__main__':main()
