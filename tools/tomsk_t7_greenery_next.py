"""OSM-source-constrained procedural greenery prototype. Offline only.
Individual synthetic plants are NOT mapped objects; original mapped markers unchanged.
No runtime edits, no main T6 edits, no collision resources generated.
"""
from pathlib import Path
import collections, gzip, hashlib, json, math, sys
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t7_road_profiles as p
import tomsk_t7_verify_district as vd
import shapely as S
from shapely.geometry import Polygon, Point, LineString
from scipy.spatial import cKDTree
sys.path.insert(0,str(w.ROOT/'build/tomsk_t4_prep'));import pipeline

O=w.ROOT/'build/tomsk_t7_greenery_next';URB=w.ROOT/'build/tomsk_t7_urban'
A={933,934,935,936,973,974,975,976,1013,1014,1015,1016,1053,1054,1055,1056}
DESKTOP={'tree':140,'shrub':140};MOBILE={'tree':65,'shrub':60}
RULES={'wood':(6.6,1.0,6.0,11.0),'scrub':(4.5,.80,1.1,2.4),'park':(12.5,.42,4.6,8.0)}
def sid(e):return e['type'][0]+str(e['id'])
def seed(*v):return int.from_bytes(hashlib.sha256('|'.join(map(str,v)).encode()).digest()[:8],'little')
def read(path):return json.loads(Path(path).read_text('utf8'))
def sha(path):return hashlib.sha256(Path(path).read_bytes()).hexdigest()
def dump(path,obj):Path(path).write_text(json.dumps(obj,ensure_ascii=True,separators=(',',':'),allow_nan=False),encoding='utf8')
def closest(tree,pt,clear):
    return not len(tree.query(pt,predicate='dwithin',distance=clear))
def main():
 O.mkdir(exist_ok=True)
 s=w.Surfaces(use_t5_bridge=True)
 _,rt,_,btbase=p.read_sources()
 # Conservative union: frozen T4 source footprints plus actual T6 integrated
 # slabs, and exactly the accepted physical extra-building footprint.
 bshapes=list(btbase.geometries)
 t6=w.ROOT/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz'
 src=json.load(gzip.open(t6,'rt',encoding='utf8'))
 for rows in src['tiles'].values():
  for r in rows:
   for sl in r[-1]:
    g=S.make_valid(Polygon(sl[2][0],sl[2][1:]))
    if g.area>1e-8:bshapes.append(g)
 extra=w.ROOT/'build/tomsk_t7_pedestrian/extra-building-audit.json'
 e0=next(x for x in read(extra)['accepted_records'] if x['hoith_match'] and x['hoith_match']['iou']<.98)
 bshapes.append(Polygon(e0['rings_xz'][0],e0['rings_xz'][1:]))
 bt=S.STRtree(bshapes)
 stage=w.OUT.parent/'patch-district-opt'
 pjson=stage/'TomskT7Terrain.json';vjson=stage/'TomskT7TerrainVisual.json'
 phys={int(k):w.MeshHeightIndex(vd.decode(v)) for k,v in read(pjson).items() if int(k) in A}
 visual={int(k):w.MeshHeightIndex(vd.decode(v)) for k,v in read(vjson).items() if int(k) in A}
 db=json.load(gzip.open(URB/'urban-osm.json.gz','rt',encoding='utf8'));counts=collections.Counter()
 # All explicitly mapped trees (including rejected point markers) inhibit
 # duplicates. Preserve mapped benches/hedges/fences as well.
 pp=read(URB/'TomskT7UrbanProps.json')
 mapped=[]
 for e in db['elements']:
  if e['type']=='node' and e.get('tags',{}).get('natural')=='tree':
   mapped.append(Point(pipeline.coords([e])[0]))
 blockedprops=[]
 for sec,d in pp.items():
  for typ in ('bench','tree'):
   for q in d.get(typ,[]):blockedprops.append(Point(q[0],q[2]))
  for typ in ('fence','hedge'):
   for q in d.get(typ,[]):blockedprops.append(LineString([(q[0],q[2]),(q[3],q[5])]))
 mt=S.STRtree(mapped);ptree=S.STRtree(blockedprops)
 good={};blocks=[];land=[]
 for e in db['elements']:
  if e['type']=='node':continue
  t=e.get('tags',{});nat=t.get('natural');le=t.get('leisure');lu=t.get('landuse')
  kind='wood' if nat=='wood' else 'scrub' if nat=='scrub' else 'park' if le in ('park','garden') else None
  is_block=(t.get('amenity')=='parking' or le in ('playground','pitch') or lu in ('construction','industrial','plant_nursery'))
  # green lawn is not proof of trees: preserve grass surfaces, but do not plant
  # merely because landuse=grass; use independently mapped wood/scrub/park.
  if not (kind or is_block):continue
  g=pipeline.source_geom(e,counts)
  if g is None or g.is_empty or not g.is_valid or g.area<3:continue
  if is_block:blocks.append(g)
  # Botanical nurseries can have planned beds; do not generate general trees there.
  if kind and not is_block:land.append((sid(e),kind,g,t))
 blocktree=S.STRtree(blocks)
 protected=[i for i in sorted(A) if s.flags[i]!=1];full=[i for i in sorted(A) if s.flags[i]==1]
 source_union={k:S.union_all([g for sid0,kind,g,tags in land if kind==k]) for k in RULES}
 # Coordinate-based deterministic candidate grid per source. Source polygons
 # prioritized: explicit wood/scrub before less certain park, and cap per tile.
 candidate_rows=collections.defaultdict(list);sources={}
 for si,kind,geom,tags in sorted(land,key=lambda x:(('wood','scrub','park').index(x[1]),x[0])):
  spacing,keep,hmin,hmax=RULES[kind];n0=0.;ids=[]
  for sec in full:
   o=w.ORIGIN+w.TILE*np.array([sec%40,sec//40]);bounds=w.box(o[0]+.08,o[1]+.08,o[0]+499.92,o[1]+499.92)
   if not geom.intersects(bounds):continue
   g=geom.intersection(bounds).intersection(s.city).intersection(s.shore)
   if g.is_empty or g.area<2:continue
   n0+=g.area;ids.append(sec)
   rng=np.random.default_rng(seed('greenery-v1',si,sec));xmin,zmin,xmax,zmax=g.bounds
   gx=np.arange(math.floor(xmin/spacing)*spacing,xmax+spacing,spacing);gz=np.arange(math.floor(zmin/spacing)*spacing,zmax+spacing,spacing)
   xx,zz=np.meshgrid(gx,gz);q=np.c_[xx.ravel(),zz.ravel()]+rng.uniform(.12,.88,(xx.size,2))*spacing
   q=q[S.contains_xy(g,q[:,0],q[:,1])]
   for xy in q:
    if rng.random()>keep:continue
    pt=Point(xy);h=float(rng.uniform(hmin,hmax))
    # Keep park centers mostly open, independent named/planned tree objects remain.
    if kind=='park' and geom.boundary.distance(pt)>13:counts['park_interior_open']+=1;continue
    # Prefer explicit cover vs generic park; prevent cross-type double inference.
    if kind=='park' and (source_union['wood'].distance(pt)<2.5 or source_union['scrub'].distance(pt)<2.5):counts['park_explicit_cover_excluded']+=1;continue
    leaf=tags.get('leaf_type','');typ='shrub' if kind=='scrub' else 'pine' if leaf=='needleleaved' or (leaf!='broadleaved' and rng.random()<(.4 if leaf=='mixed' else .18)) else 'tree'
    r=float(h*(.16 if typ=='pine' else .25 if typ=='tree' else .38))
    # Require canopy footprint inside actual source geometry and tile bounds.
    # Margin to roadway >= canopy radius + 0.6m; building 0.75m.
    if geom.boundary.distance(pt)<r+.15 or bounds.boundary.distance(pt)<r+.15:counts['boundary_clearance']+=1;continue
    if not closest(rt,pt,r+.65):counts['road_clearance']+=1;continue
    if not closest(bt,pt,r+.75):counts['building_clearance']+=1;continue
    if not closest(blocktree,pt,r+.45):counts['parking_playground_pitch_clearance']+=1;continue
    if not closest(mt,pt,max(3.,r+2.)):counts['mapped_tree_clearance']+=1;continue
    if not closest(ptree,pt,r+.5):counts['mapped_fixture_clearance']+=1;continue
    if s.wet.distance(pt)<=r+1.:counts['wet_clearance']+=1;continue
    candidate_rows[sec].append(dict(source=si,kind=kind,type=typ,xz=xy.tolist(),height=h,radius=r,yaw=float(rng.uniform(0,math.tau)),tone=float(rng.uniform(.78,1.1))))
  if ids:sources[si]=dict(kind=kind,leaf_type=tags.get('leaf_type'),source_area_m2=round(float(geom.area),3),pilot_full_area_m2=round(float(n0),3),sectors=ids)
 # Height is sampled in actual patched physics and visual mesh. Reject >0.10m
 # visual-ground discontinuity; reject steep terrain to prevent floating plants.
 out=collections.defaultdict(lambda:collections.defaultdict(list));records=[];occupied=[];grid=collections.defaultdict(list);sec_count=collections.defaultdict(collections.Counter)
 def yvalues(q,sec,which):
  h=s.sample(q);v=h['solid_y'].copy();idx=(phys if which=='phys' else visual).get(sec)
  if idx is not None:v=idx.query(q,tolerance=1e-5)
  return v,h['water_y']
 for sec in full:
  rr=candidate_rows[sec]
  if not rr:continue
  q=np.array([r['xz'] for r in rr]);offset=np.array([[0,0],[.45,0],[-.45,0],[0,.45],[0,-.45]])
  qq=(q[:,None,:]+offset).reshape(-1,2)
  yp,wet=yvalues(qq,sec,'phys');yv,_=yvalues(qq,sec,'visual')
  yp=yp.reshape(-1,5);yv=yv.reshape(-1,5);wet=wet.reshape(-1,5)
  for i,r in enumerate(rr):
   ok=np.isfinite(yp[i]).all() and np.isfinite(yv[i]).all() and not np.isfinite(wet[i]).any()
   if not ok or np.max(abs(yp[i]-yv[i]))>.10:counts['terrain_inconsistent_or_invalid']+=1;continue
   if np.ptp(yp[i])>.45:counts['slope_reject']+=1;continue
   r['ground_y']=float(yp[i,0]);r['visual_y']=float(yv[i,0]);r['slope_sample_range']=float(np.ptp(yp[i]))
  rr=[r for r in rr if 'ground_y' in r]
  rr.sort(key=lambda r:(('wood','scrub','park').index(r['kind']),seed('pick',r['source'],*r['xz'])))
  for r in rr:
   cul='shrub' if r['type']=='shrub' else 'tree'
   if sec_count[sec][cul]>=DESKTOP[cul]:counts['desktop_budget_reject']+=1;continue
   x,z=r['xz'];rrad=r['radius'];k=(math.floor(x/8),math.floor(z/8));near=[i for kx in range(k[0]-1,k[0]+2) for kz in range(k[1]-1,k[1]+2) for i in grid[kx,kz]]
   if any(math.hypot(x-occupied[i]['xz'][0],z-occupied[i]['xz'][1])<max(2.5,rrad+occupied[i]['radius']+.45) for i in near):counts['spacing_reject']+=1;continue
   grid[k].append(len(occupied));occupied.append(r);sec_count[sec][cul]+=1
   r['sector']=sec;r['mobile']=False
   records.append(r);sources[r['source']]['accepted']=sources[r['source']].get('accepted',0)+1
 # Deterministic mobile subset interleaved by source and type; no re-generated positions.
 for sec in full:
  rows=[r for r in records if r['sector']==sec]; mc=collections.Counter()
  for r in sorted(rows,key=lambda a:seed('mobile',a['source'],*a['xz'])):
   cul='shrub' if r['type']=='shrub' else 'tree'
   r['mobile']=mc[cul]<MOBILE[cul]
   if r['mobile']:mc[cul]+=1
  for r in rows:
   x,z=r['xz'];out[str(sec)][r['type']].append([round(x,4),round(r['visual_y'],4),round(z,4),round(r['height'],3),round(r['yaw'],5),round(r['tone'],4),int(r['mobile'])])
 # Independent post-build clearance and support checks on output-rounded tuples.
 report_counts=collections.Counter();minim={k:float('inf') for k in ('road','building','wet','mapped_tree','blocked_area','source_edge','plant_separation')};source_map={sid0:g for sid0,k,g,tags in land}
 ppairs=[]
 for sec,types in out.items():
  for typ,trows in types.items():
   for ar in trows:
    report_counts[typ]+=1
 for r in records:
  x,z=[round(c,4) for c in r['xz']];pt=Point(x,z);rad=r['radius']
  geom=source_map[r['source']]
  assert geom.contains(pt) and geom.boundary.distance(pt)>=rad+.149
  assert closest(rt,pt,rad+.649) and closest(bt,pt,rad+.749)
  assert closest(blocktree,pt,rad+.449) and closest(mt,pt,max(3,rad+2)-.001)
  assert closest(ptree,pt,rad+.499) and s.wet.distance(pt)>rad+.999
  assert r['sector'] in full and not r['sector'] in protected
  assert abs(r['visual_y']-r['ground_y'])<=.10
  for key,tree in [('road',rt),('building',bt),('mapped_tree',mt),('blocked_area',blocktree)]:
   if len(tree.geometries):
    ix=tree.nearest(pt)
    if ix is not None:minim[key]=min(minim[key],tree.geometries[ix].distance(pt)-rad)
  minim['wet']=min(minim['wet'],s.wet.distance(pt)-rad)
  minim['source_edge']=min(minim['source_edge'],geom.boundary.distance(pt)-rad)
  ppairs.append((x,z))
 if len(ppairs)>1:
  pairs=cKDTree(ppairs).query_pairs(12)
  for a,b in pairs:
   dist=math.dist(ppairs[a],ppairs[b]);minimum=max(2.5,records[a]['radius']+records[b]['radius']+.45)
   assert dist>=minimum-.001
   minim['plant_separation']=min(minim['plant_separation'],dist-minimum)
 for sec in full:
  assert sec_count[sec]['tree']<=DESKTOP['tree'] and sec_count[sec]['shrub']<=DESKTOP['shrub']
  rows=[r for r in records if r['sector']==sec and r['mobile']]
  assert sum(r['type']!='shrub' for r in rows)<=MOBILE['tree'] and sum(r['type']=='shrub' for r in rows)<=MOBILE['shrub']
 meta={'schema_version':1,'policy':'Procedural visual plants, not surveyed trees. OSM wood/scrub and sparse park edges only; excludes parking, sport/playground, industry/nurseries, water, road/paths, building footprints, mapped fixtures, protected terrain. No collision bodies. Existing mapped markers unchanged.','source_url':'https://www.openstreetmap.org/copyright','source_sha256':sha(URB/'urban-osm.json.gz'),'physical_terrain_sha256':sha(pjson),'visual_terrain_sha256':sha(vjson),'building_sha256':sha(t6),'extra_buildings_audit_sha256':sha(extra),'full_sectors':full,'protected_sectors_excluded':protected,'source_polygons':sources,'candidate_rejections':dict(counts),'desktop_budget_per_sector':DESKTOP,'mobile_budget_per_sector':MOBILE,'desktop_type_counts':dict(report_counts),'mobile_type_counts':dict(collections.Counter(r['type'] for r in records if r['mobile'])),'source_kind_counts':dict(collections.Counter(r['kind'] for r in records)),'per_sector':{str(k):dict(v) for k,v in sec_count.items()},'output_sectors':sorted(map(int,out.keys())),'min_clearance_beyond_canopy_m':{k:round(v,5) if math.isfinite(v) else None for k,v in minim.items()},'max_visual_vs_physics_m':max((abs(r['ground_y']-r['visual_y']) for r in records),default=0),'max_slope_sample_height_range_m':max((r['slope_sample_range'] for r in records),default=0),'independent_recheck':'All output points, rounded to runtime precision, independently rechecked for polygon containment, clearance, spacing, protected-cell exclusion, and ground discrepancy.','total':len(records),'mobile_total':sum(r['mobile'] for r in records),'records':records}
 dump(O/'TomskT7ProceduralGreenery.json',out);dump(O/'greenery-report.json',meta)
 print(json.dumps({k:v for k,v in meta.items() if k not in ('records','source_polygons')},indent=2),flush=True)
if __name__=='__main__':main()

