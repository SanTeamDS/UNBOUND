"""Whole-city evidence-based visual ground mask, independent of terrain/collision.
R=explicit grass/meadow; G=wood/scrub; B=park/garden generic mixed cover.
Rasterized over exact projected frame, clipped city polygon and source road/building/water.
Raster resolution is visual approximation, never used for navigation/physics."""
from pathlib import Path
import gzip,json,collections,sys,hashlib
import numpy as np
import cv2
from PIL import Image
import tomsk_t7_world_patch as w
import tomsk_t7_road_profiles as p
sys.path.insert(0,str(w.ROOT/'build/tomsk_t4_prep'));import pipeline as pipeline
import shapely as S
O=w.ROOT/'build/tomsk_t7_city_materials'
N=4096;dim=np.array([pipeline.W,pipeline.D]);scale=N/dim
def contours(poly):
 return [np.rint(((np.asarray(r.coords)[:-1]+dim/2)*scale-.5)*16).astype(np.int32) for r in [poly.exterior,*poly.interiors]]
def fill(img,g,val=255):
 for poly in pipeline.polylist(g):
  if not poly.is_empty and poly.area>.01:
   c=contours(poly)
   if len(c[0])>=3:cv2.fillPoly(img,c,val,shift=4)
def classify(tags):
 if tags.get('landuse') in ('grass','meadow','village_green') or tags.get('natural')=='grassland' or tags.get('surface')=='grass' and tags.get('leisure') in ('pitch','playground'):return 0
 if tags.get('landuse')=='forest' or tags.get('natural') in ('wood','scrub','heath'):return 1
 if tags.get('leisure') in ('park','garden') or tags.get('landuse')=='recreation_ground':return 2
 return None
def main():
 d=json.load(gzip.open(O/'city-landcover.osm.json.gz','rt',encoding='utf8'));stats=collections.Counter();categories=[np.zeros((N,N),np.uint8) for _ in range(3)];records=[];polys=[[] for _ in range(3)]
 for e in d['elements']:
  c=classify(e.get('tags',{}))
  if c is None:continue
  g=pipeline.source_geom(e,stats)
  if g is None or g.is_empty:continue
  g=g.intersection(pipeline.bound)
  if g.is_empty or g.area<3:continue
  fill(categories[c],g);polys[c].append(g);records.append(dict(id=e['type'][0]+str(e['id']),class_id=c,area_m2=g.area))
 boundary=np.zeros((N,N),np.uint8);fill(boundary,pipeline.bound)
 exclude=np.zeros((N,N),np.uint8);water=np.zeros((N,N),np.uint8)
 wd=json.loads((w.ROOT/'docs/tomsk-t3-water.osm.json').read_text('utf8'))
 for e in wd['elements']:
  t=e.get('tags',{})
  if e['type']=='node' or not (t.get('natural')=='water' or 'water' in t or t.get('waterway')=='riverbank' or t.get('landuse')=='reservoir'):continue
  g=pipeline.source_geom(e,stats)
  if g is not None and not g.is_empty:fill(water,g)
 # Same road footprint source used in T7 corrections; the actual road skin takes precedence.
 edges,rt,ri,bt=p.read_sources()
 for g in rt.geometries:fill(exclude,g)
 # Use integrated T6 slab footprints, including courtyard holes.
 bd=json.load(gzip.open(w.ROOT/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz','rt',encoding='utf8'))
 import tomsk_t6_building_patch as b
 for rows in bd['tiles'].values():
  for r in rows:
   for s in r[-1]:fill(exclude,b.poly(s[2]))
 # Conservative raster exclusions. Landcover never paints water, roads, or mapped buildings.
 legal=(boundary>0)&(exclude==0)&(water==0)
 masks=[(a>0)&legal for a in categories]
 masks[1]&=~masks[0];masks[2]&=~(masks[0]|masks[1])
 assert not np.any((masks[0]|masks[1]|masks[2])&~legal)
 out=np.stack(masks,axis=-1).astype('uint8')*255
 Image.fromarray(out,'RGB').save(O/'TomskT7CityLandcover.png',optimize=True)
 Image.fromarray(out,'RGB').resize((2048,2048),Image.Resampling.BOX).save(O/'TomskT7CityLandcoverMobile.png',optimize=True)
 px_area=float(np.prod(dim/N));counts=[int(a.sum()) for a in masks]
 # Deterministic interior points for actual material QA.
 probes=[]
 for c,a in enumerate(masks):
  dist=cv2.distanceTransform(a.astype(np.uint8),cv2.DIST_L2,3)
  for quadrant in [(0,N//2,0,N//2),(N//2,N,0,N//2),(0,N//2,N//2,N),(N//2,N,N//2,N)]:
   x0,x1,z0,z1=quadrant;sub=dist[z0:z1,x0:x1];j,i=np.unravel_index(np.argmax(sub),sub.shape)
   if sub[j,i]<2:continue
   x=i+x0;z=j+z0;q=(np.array([x+.5,z+.5])/N-.5)*dim
   probes.append(dict(class_id=c,xz=q.tolist(),interior_px=float(sub[j,i])))
 rep=dict(source_sha=w.sha(O/'city-landcover.osm.json.gz'),width=N,height=N,world_dimensions=dim.tolist(),pixel_m=(dim/N).tolist(),mobile_resolution=[2048,2048],source_features=len(records),source_counts=dict(collections.Counter(x['class_id'] for x in records)),rendered_pixels=counts,rendered_area_m2=[round(n*px_area,1) for n in counts],road_exclusion_pixels=int((exclude>0).sum()),water_exclusion_pixels=int((water>0).sum()),source_geometry_stats=dict(stats),classes=['explicit grass/meadow','wood/scrub sparse/forest proxy','park/garden mixed proxy'],fixtures=probes,records=records,policy='Visual raster approximation, source polygons only, excludes rasterized city exterior/water/road/footprints. Boundary resolution 4.84 x 5.20m; no changes to physical terrain. Unknown land stays soil.')
 (O/'city-landcover-report.json').write_text(json.dumps(rep,indent=2),encoding='utf8');print({k:v for k,v in rep.items() if k not in ('records','fixtures')},flush=True)
if __name__=='__main__':main()

