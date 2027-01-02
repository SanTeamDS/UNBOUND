"""Original procedural forest-floor material, only mapped natural=wood polygons.
Clipped on actual visual terrain triangles, all road/footway and building masks,
water and existing courtyard surfaces. No new physical geometry."""
from pathlib import Path
import collections,json,gzip,base64,zlib,hashlib,sys
import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter
import tomsk_t7_greenery_next as gr
import tomsk_t7_world_patch as w
import tomsk_t7_verify_district as vd
import tomsk_t7_road_profiles as p
import shapely as S
from shapely.geometry import Polygon
from tomsk_t7_greenery_next import pipeline
O=gr.O;URB=gr.URB;A=gr.A
def project_polys(pts,ix):
 q=pts[ix][:,:,[0,2]]
 cross=w.cross(q[:,1]-q[:,0],q[:,2]-q[:,0]);q=q[np.abs(cross)>1e-10]
 if not len(q):return S.GeometryCollection()
 a=S.polygons(q)
 return S.union_all(a)
def main():
 s=w.Surfaces(use_t5_bridge=True);_,rt,_,btbase=p.read_sources()
 t6=w.ROOT/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz';src=json.load(gzip.open(t6,'rt',encoding='utf8'));bshapes=list(btbase.geometries)
 for rr in src['tiles'].values():
  for r in rr:
   for sl in r[-1]:
    g=S.make_valid(Polygon(sl[2][0],sl[2][1:]))
    if g.area>1e-8:bshapes.append(g)
 e0=next(x for x in gr.read(w.ROOT/'build/tomsk_t7_pedestrian/extra-building-audit.json')['accepted_records'] if x['hoith_match'] and x['hoith_match']['iou']<.98)
 bshapes.append(Polygon(e0['rings_xz'][0],e0['rings_xz'][1:]));bt=S.STRtree(bshapes)
 stage=w.OUT.parent/'patch-district-opt';patch=gr.read(stage/'TomskT7Terrain.json');visual=gr.read(stage/'TomskT7TerrainVisual.json')
 phys={int(k):w.MeshHeightIndex(vd.decode(v)) for k,v in patch.items() if int(k) in A}
 road=w.RoadPack(stage/'TomskT7Roads.t5r');old=gr.read(URB/'TomskT7Courtyards.json')
 db=json.load(gzip.open(URB/'urban-osm.json.gz','rt',encoding='utf8'));count=collections.Counter();sources=[];facility=[]
 for e in db['elements']:
  if e['type']=='node':continue
  t=e.get('tags',{});wood=t.get('natural')=='wood';block=t.get('amenity')=='parking' or t.get('leisure') in ('playground','pitch') or t.get('landuse') in ('construction','industrial','plant_nursery')
  if not (wood or block):continue
  g=pipeline.source_geom(e,count)
  if g is None or g.is_empty or not g.is_valid or g.area<3:continue
  if block:facility.append(g)
  elif wood:sources.append((gr.sid(e),g))
 ft=S.STRtree(facility)
 full=[id for id in sorted(A) if s.flags[id]==1];protected=[id for id in sorted(A) if s.flags[id]!=1]
 out={};reports=[];probes=[]
 for id in full:
  o=w.ORIGIN+w.TILE*np.array([id%40,id//40]);bounds=w.box(o[0]+.03,o[1]+.03,o[0]+499.97,o[1]+499.97)
  ss=[(si,g.intersection(bounds)) for si,g in sources if g.intersects(bounds)]
  if not ss:continue
  g0=S.union_all([g for _,g in ss]).intersection(s.city).intersection(s.shore)
  if g0.is_empty or g0.area<3:continue
  # Use both graph buffers and projected actual road skin groups.
  road0=[rt.geometries[k] for k in rt.query(g0,predicate='dwithin',distance=.2)]
  actual=[]
  for nz in range(max(0,id//40-1),min(43,id//40+2)):
   for nx in range(max(0,id%40-1),min(40,id%40+2)):
    own=nz*40+nx
    if not road.desc[own][0]:continue
    for pts,ix in road.mesh(own):
     if not len(ix):continue
     xy=pts[ix][:,:,[0,2]];lo=xy.min(axis=1);hi=xy.max(axis=1);bb=np.array(g0.bounds);sel=(lo[:,0]<=bb[2]+.3)&(hi[:,0]>=bb[0]-.3)&(lo[:,1]<=bb[3]+.3)&(hi[:,1]>=bb[1]-.3)
     if sel.any():
      q=xy[sel];good=abs(w.cross(q[:,1]-q[:,0],q[:,2]-q[:,0]))>1e-10
      if good.any():actual.append(S.union_all(S.polygons(q[good])))
  roadmask=S.union_all(road0+actual)
  buildmask=S.union_all([bt.geometries[k] for k in bt.query(g0,predicate='dwithin',distance=.2)])
  facmask=S.union_all([ft.geometries[k] for k in ft.query(g0,predicate='dwithin',distance=.2)])
  cm=[]
  for key,d in old.get(str(id),{}).items():
   raw=zlib.decompress(base64.b64decode(d['blob']));nv,ni=int(d['vertices']),int(d['indices']);pts=np.frombuffer(raw,'<f4',count=nv*3).reshape(-1,3).astype(float);pts[:,[0,2]]+=o
   ix=np.frombuffer(raw,'<i4',count=ni,offset=nv*12).reshape(-1,3)
   cm.append(project_polys(pts,ix))
  courtmask=S.union_all(cm)
  g=g0.difference(s.wet.buffer(.25)).difference(roadmask.buffer(.18)).difference(buildmask.buffer(.18)).difference(courtmask.buffer(.15)).difference(facmask.buffer(.18))
  if g.is_empty or g.area<3:continue
  tr=vd.decode(visual[str(id)]) if str(id) in visual else w.grid_faces(s,id)
  polys=S.polygons(tr[:,:,[0,2]]);tree=S.STRtree(polys);ii=tree.query(g,predicate='intersects')
  q,own=w.tess(S.intersection(polys[ii],g),ii)
  if not len(q):continue
  yy=w.y_at(tr[own],q)+.025;v=np.stack([q[:,:,0],yy,q[:,:,1]],axis=2);cent=v.mean(axis=1);h=s.sample(cent[:,[0,2]]);ground=h['solid_y'].copy()
  if id in phys:ground=phys[id].query(cent[:,[0,2]],tolerance=1e-5)
  ok=np.isfinite(ground)&~np.isfinite(h['water_y'])&(abs(cent[:,1]-ground-.025)<.035)&(w.cell_ids(w.cell_coords(cent[:,[0,2]]))==id)
  count['terrain_triangles_rejected']+=int((~ok).sum())
  q=q[ok];v=v[ok];cent=cent[ok];ground=ground[ok]
  if not len(v):continue
  emitted=S.union_all(S.polygons(q));area=float(emitted.area)
  for key,mask in [('road',roadmask),('buildings',buildmask),('courtyard',courtmask),('facility',facmask),('water',s.wet)]:
   assert emitted.intersection(mask).area<1e-6,(id,key,emitted.intersection(mask).area)
  assert emitted.difference(g.buffer(.0001)).area<.001
  a=w.orient(v);a[:,:,[0,2]]-=o;a=a.astype('<f4');a=a.reshape(-1,3);verts,ix=np.unique(a,axis=0,return_inverse=True)
  raw=verts.astype('<f4').tobytes()+ix.astype('<i4').tobytes()
  # Reconstruct the actual quantized runtime triangles; prove overlap exclusions survive.
  vr=verts.astype(float);vr[:,[0,2]]+=o;actual2=project_polys(vr,ix.reshape(-1,3))
  assert actual2.difference(g.buffer(.001)).area<.002
  for key,mask in [('road',roadmask),('buildings',buildmask),('courtyard',courtmask),('facility',facmask),('water',s.wet)]:
   assert actual2.intersection(mask).area<1e-6,(id,key,'quantized')
  out[str(id)]={'forest_floor':dict(vertices=len(verts),indices=len(ix),raw_bytes=len(raw),blob=base64.b64encode(zlib.compress(raw,9)).decode('ascii'))}
  er=float(max(abs(cent[:,1]-ground-.025)));reports.append(dict(sector=id,source_ids=[si for si,_ in ss],source_area_m2=round(float(g0.area),3),accepted_area_m2=round(area,3),triangles=len(v),vertices=len(verts),max_terrain_discrepancy_m=er,existing_courtyard_overlap_m2=0,road_overlap_m2=0,building_overlap_m2=0,water_overlap_m2=0))
  for j in np.linspace(0,len(cent)-1,min(8,len(cent)),dtype=int):
   probes.append(dict(sector=id,xz=cent[j,[0,2]].tolist(),render_y=float(cent[j,1]),physical_y=float(ground[j])))
 gr.dump(O/'TomskT7ForestFloor.json',out)
 # Original tileable forest litter; mottled moss/earth so not a generic lawn.
 n=256;rng=np.random.default_rng(20270101)
 def noise(sigma):
  q=gaussian_filter(rng.normal(size=(n,n)),sigma,mode='wrap');return q/q.std()
 fine,mid,macro=noise(.65),noise(2.4),noise(13)
 mix=np.clip(.55+.16*macro+.08*mid,0,1);brown=np.array([112,91,60]);green=np.array([72,96,55]);rgb=brown[None,None,:]*(1-mix[:,:,None])+green[None,None,:]*mix[:,:,None]+(5*fine+6*mid)[:,:,None]
 Image.fromarray(np.clip(rgb,0,255).astype('uint8'),'RGB').save(O/'TomskT7ForestFloor.png')
 rep=dict(policy='Visual-only forest litter, strictly natural=wood polygons; no park paint/no new collision. Clipped against projected actual road mesh and road/footway source masks, existing courtyard triangles, building masks, water, facilities. Procedural original tileable texture.',source_sha256=gr.sha(URB/'urban-osm.json.gz'),court_mask_sha256=gr.sha(URB/'TomskT7Courtyards.json'),road_pack_sha256=gr.sha(stage/'TomskT7Roads.t5r'),full_sectors=full,protected_excluded=protected,total_area_m2=round(sum(x['accepted_area_m2'] for x in reports),3),total_triangles=sum(x['triangles'] for x in reports),rows=reports,counts=dict(count),fixtures=probes,texture_author='TeamDS prototype; seeded wrapped noise, no external asset')
 gr.dump(O/'forest-floor-report.json',rep);print(json.dumps({k:v for k,v in rep.items() if k!='fixtures'},indent=2),flush=True)
if __name__=='__main__':main()

