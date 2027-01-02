from pathlib import Path
import urllib.request,urllib.parse,gzip,json,hashlib,time
R=Path(__file__).resolve().parents[1];D=R/'docs/tomsk-t22-world-framework';D.mkdir(parents=True,exist_ok=True)
bbox='56.372,84.810,56.577,85.170'
queries=[f'wr["landuse"]({bbox});',f'wr["leisure"]({bbox});',f'wr["natural"~"^(wood|scrub|grassland|heath|wetland|water|bare_rock|sand|scree|beach|shingle|fell)$"]({bbox});',f'wr["amenity"~"^(parking|marketplace|school|kindergarten|college|university|hospital|clinic|community_centre|social_facility|grave_yard|place_of_worship|bus_station|fuel|prison|fire_station|police|sports_centre)$"]({bbox});',f'wr["tourism"~"^(camp_site|caravan_site|zoo|theme_park|attraction|picnic_site)$"]({bbox});',f'wr["waterway"="riverbank"]({bbox});',f'wr["man_made"~"^(courtyard|works|wastewater_plant|water_works)$"]({bbox});',f'wr["aeroway"~"^(aerodrome|apron|runway|taxiway)$"]({bbox});',f'wr["railway"="yard"]({bbox});']
q='[out:json][timeout:105];('+''.join(queries)+');out geom;'
url='https://overpass-api.de/api/interpreter'
file=D/'city-semantics-extra.osm.json.gz'
if file.exists():
 a=json.load(gzip.open(file));print('T22 already archived',len(a['elements']));raise SystemExit(0)
req=urllib.request.Request(url,data=urllib.parse.urlencode({'data':q}).encode(),headers={'User-Agent':'UNBOUND-T22-map-offline-qa (OSM attribution)'})
with urllib.request.urlopen(req,timeout=110) as f:raw=f.read()
a=json.loads(raw);assert 'remark' not in a and len(a['elements'])>500
file.write_bytes(gzip.compress(raw,compresslevel=5,mtime=0))
(D/'city-semantics-extra.manifest.json').write_text(json.dumps(dict(endpoint=url,query=q,timestamp=a.get('osm3s',{}).get('timestamp_osm_base'),elements=len(a['elements']),raw_sha256=hashlib.sha256(raw).hexdigest(),archive_sha256=hashlib.sha256(file.read_bytes()).hexdigest(),license='ODbL-1.0, OpenStreetMap contributors',purpose='supplement broad areal OSM tags; no point or guessed parcel creation'),ensure_ascii=False,indent=2),'utf8')
print('T22 full landuse archive',len(a['elements']),flush=True)
