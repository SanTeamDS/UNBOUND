"""Freeze OSM facts for T18 yards, surfaces and yard fixtures. No generated source observations."""
from pathlib import Path
import gzip,json,hashlib,urllib.request,urllib.parse
O=Path(__file__).resolve().parents[1]/'docs/tomsk-t18-yards'
B='56.378,84.826,56.572,85.152'
Q=('[out:json][timeout:105];('+''.join('wr'+s+'('+B+');' for s in [
 '["area:highway"~"^(service|footway|path|pedestrian|living_street)$"]',
 '["highway"~"^(service|footway|path|pedestrian|living_street)$"]["area"="yes"]',
 '["landuse"~"^(residential|allotments|garages|courtyard)$"]',
 '["man_made"="courtyard"]','["place"="courtyard"]',
 '["leisure"~"^(playground|pitch|sports_centre|dog_park)$"]',
 '["barrier"~"^(fence|wall|hedge)$"]',
 '["highway"~"^(service|footway|path|pedestrian|living_street|track)$"]["surface"]'])+
 ''.join('node'+s+'('+B+');' for s in [
 '["barrier"~"^(gate|lift_gate|swing_gate|kissing_gate|entrance|stile|turnstile)$"]',
 '["playground"]','["fitness_station"]','["entrance"~"^(main|yes|service|home)$"]'])+');out geom;')
def main():
 O.mkdir(parents=True,exist_ok=True)
 if (O/'yard-observations.osm.json.gz').is_file():return
 for endpoint in ['https://overpass-api.de/api/interpreter','https://overpass.kumi.systems/api/interpreter']:
  try:
   req=urllib.request.Request(endpoint+'?'+urllib.parse.urlencode({'data':Q}),headers={'User-Agent':'UNBOUND OpenStreetMap Tomsk visual yard evidence'})
   with urllib.request.urlopen(req,timeout=140) as r:b=r.read()
   d=json.loads(b);assert 'remark' not in d and isinstance(d['elements'],list)
   (O/'yard-observations.osm.json.gz').write_bytes(gzip.compress(b,mtime=0))
   (O/'yard-observations.manifest.json').write_text(json.dumps({'query':Q,'endpoint':endpoint,'timestamp':d['osm3s']['timestamp_osm_base'],'raw_sha256':hashlib.sha256(b).hexdigest(),'elements':len(d['elements']),'license':'OSM contributors ODbL 1.0'},indent=2),encoding='utf8')
   print('features',len(d['elements']),flush=True);return
  except Exception as exc:print(endpoint,repr(exc),flush=True)
 raise SystemExit('No complete OSM response')
if __name__=='__main__':main()

