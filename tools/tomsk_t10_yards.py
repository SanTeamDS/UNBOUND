"""T10 independent Tomsk yards/empty-stall visual layer. Offline build from frozen OSM evidence."""
from pathlib import Path
from collections import Counter,defaultdict
from functools import lru_cache
import sys,math,json,gzip,hashlib,struct
import tomsk_t7_world_patch as w
import tomsk_t7_road_profiles as roads
import tomsk_t7_verify_district as vd
import shapely as S
import numpy as np
from shapely.geometry import Polygon,LineString,Point,box
from shapely.strtree import STRtree
from PIL import Image
sys.path.insert(0,str(w.ROOT/'build/tomsk_t4_prep'));import pipeline as p
R=w.ROOT; O=R/'docs/tomsk-t10-yards'; T8=R/'docs/tomsk-t8-city-foundation'; T9=R/'docs/tomsk-t9-urban-fill'
def loadgz(path):
 with gzip.open(path,'rt',encoding='utf8') as f:return json.load(f)
def gzwrite(path,value):
 with path.open('wb') as f:
  with gzip.GzipFile(filename='',fileobj=f,mode='wb',mtime=0) as g:g.write(json.dumps(value,ensure_ascii=False,separators=(',',':'),allow_nan=False).encode())
def key(e):return e['type'][0]+str(e['id'])
def near(tree,g):
 ii=tree.query(g,predicate='intersects')
 return list(tree.geometries.take(ii))
def ranges(x,z,xx,zz):
 for i in range(math.floor(x/256),math.floor(xx/256)+1):
  for j in range(math.floor(z/256),math.floor(zz/256)+1):yield f'{i}:{j}'
ROAD_PACK=w.OUT.parent/'patch-district-opt/TomskT7Roads.t5r'
@lru_cache(maxsize=256)
def road_skin(rp,sector):
 if not rp.desc[sector][0]:return Polygon()
 chunks=[]
 for group,(v,idx) in enumerate(rp.mesh(sector)):
  if group not in (0,1,2,4) or not len(idx):continue
  pp=S.polygons(v[idx][:,:,[0,2]]);good=(S.area(pp)>1e-10)&S.is_valid(pp)
  if good.any():chunks.extend(pp[good])
 return S.union_all(chunks)
def road_tiles(g):
 lo,hi=w.cell_coords(np.array([g.bounds[:2],g.bounds[2:]]))
 return [z*w.COLS+x for z in range(max(0,lo[1]),min(w.ROWS-1,hi[1])+1) for x in range(max(0,lo[0]),min(w.COLS-1,hi[0])+1)]
def horizontal(t):
 return t.get('location') not in ('underground','rooftop','roof','overground') and t.get('layer','0') in ('0','0.0') and t.get('level','0') in ('0','0.0') and t.get('indoor','no')=='no' and t.get('covered','no')=='no' and t.get('building','no')=='no' and t.get('parking','surface') in ('surface','street_side') and t.get('access','yes') not in ('no','private')
def main():
 stats=Counter();record=[];areas=[];paint=[];clusters=defaultdict(list)
 print('loading city + roads',flush=True)
 surf=w.Surfaces(use_t5_bridge=True);edges,rt,rids,oldbt=roads.read_sources();del oldbt;rp=w.RoadPack(ROAD_PACK)
 st=loadgz(R/'build/tomsk_t5_prep/graph/source-way-tags.json.gz')
 bg=[]
 for block in loadgz(R/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz')['tiles'].values():
  for rec in block:
   for s in rec[-1]: bg.append(S.make_valid(Polygon(s[2][0],s[2][1:])))
 bt=STRtree(bg);del bg
 aisles=[];aids=[];drives=[]
 for eid,e in edges.items():
  g=LineString(e['geometry_xz']);t=st.get(str(e['way_id']),{})
  if e['classification'].get('structure')!='at_grade' or float(e['classification'].get('layer') or 0)!=0:continue
  if t.get('highway')=='service' and t.get('service','access') in ('parking_aisle','driveway','access') and t.get('access','yes') not in ('private','no'):
   aisles.append(g);aids.append(eid)
  if t.get('service')=='driveway':
   q=np.array(g.coords)[[0,-1]];_,d=bt.query_nearest(S.points(q),return_distance=True,all_matches=False)
   drives.append([eid,e['way_id'],[round(float(x),2) for x in d]])
 at=STRtree(aisles)
 soil=np.asarray(Image.open(T9/'TomskT9Green.png').convert('L')); nz,nx=soil.shape; origin=np.array([-p.W/2,-p.D/2]);step=np.array([p.W/nx,p.D/nz])
 ix=json.loads((T9/'TomskT9Cells.index.json').read_text('utf8'))['cells']; handle=(T9/'TomskT9Cells.pack').open('rb')
 @lru_cache(maxsize=256)
 def props(k):
  if k not in ix:return []
  off,n,_=ix[k];handle.seek(off);res=[]
  for r in json.loads(gzip.decompress(handle.read(n))):
   if r[1]=='verge_grass':continue
   rad=r[5]/2+.2 if r[1].startswith('fence') else (1.3 if r[1]=='bench' else .8)
   res.append(Point(r[2],r[4]).buffer(rad,quad_segs=3))
  return res
 def legal(g):
  if g is None or g.is_empty:return Polygon()
  g=g.intersection(surf.city)
  if g.is_empty:return Polygon()
  exclusions=near(rt,g)+near(bt,g)
  # Also include actual emitted T7 road-skin polygons, not solely source centerline buffers.
  for sector in road_tiles(g.buffer(.12)):
   q=road_skin(rp,sector)
   if q.intersects(g):exclusions.append(q.intersection(g.buffer(.12)))
  if surf.wet.intersects(g):exclusions.append(surf.wet.intersection(g))
  lo=np.array(g.bounds[:2]);hi=np.array(g.bounds[2:]);a=np.maximum(0,np.floor((lo-origin)/step).astype(int));b=np.minimum([nx,nz],np.ceil((hi-origin)/step).astype(int))
  if (b>a).all():
   jj,ii=np.where(soil[a[1]:b[1],a[0]:b[0]]>0)
   if len(ii):
    xy=origin+(np.stack([ii+a[0],jj+a[1]],axis=1))*step
    exclusions.extend(S.box(xy[:,0],xy[:,1],xy[:,0]+step[0],xy[:,1]+step[1]))
  envelope=g.envelope.buffer(12)
  for k in ranges(*envelope.bounds):exclusions.extend(x for x in props(k) if x.intersects(g))
  if exclusions:g=g.difference(S.union_all(exclusions).buffer(.10,quad_segs=2))
  return p.fix(g)
 raw=loadgz(O/'yard-survey.osm.json.gz')['elements'];base=loadgz(T8/'city-surface-source.osm.json.gz')['elements'];t8ids={r['id'] for r in json.loads((T8/'city-surfaces-report.json').read_text('utf8'))['records']}
 service=[];forbidden_bays=[];new_coverage=[];manifest=[]
 hard={'asphalt':'asphalt','paving_stones':'pavers','concrete':'concrete','concrete:plates':'concrete','paved':'paved','rubber':'rubber','tartan':'rubber','rubbercrumb':'rubber','acrylic':'rubber'}
 for e in sorted(raw,key=lambda e:(0 if e.get('tags',{}).get('amenity')=='parking_space' else 1,key(e))):
  t=e.get('tags',{});g=p.source_geom(e,stats)
  if g is None or g.is_empty:continue
  g=p.fix(g.intersection(surf.city))
  if g.area<1:continue
  ident=key(e); mat=hard.get(t.get('surface'));is_service=t.get('area:highway')=='service' or t.get('highway')=='service';is_bay=t.get('amenity')=='parking_space'
  entry=[ident,t,g.bounds,''];manifest.append(entry)
  if is_bay:forbidden_bays.append(g.buffer(.30))
  if t.get('landuse')=='garages':entry[-1]='mapped_site_only; no evidence of yard surface';continue
  if not horizontal(t):entry[-1]='elevated/restricted/covered';continue
  if not is_bay and not is_service and mat is None:entry[-1]='no extra evidenced material';continue
  if ident in t8ids and not is_service:entry[-1]='already T8; no repaint';continue
  if not is_bay and not is_service and t.get('leisure') not in ('pitch','playground'):entry[-1]='inventory only';continue
  if mat is None and not is_bay:entry[-1]='footprint only, unknown material';continue
  safe=legal(g)
  if safe.area<1:entry[-1]='excluded';continue
  if is_bay:
   # Surveyed outline, not capacity subdivisions nor a charging symbol.
   stripe=LineString(g.exterior.coords).buffer(.065).intersection(safe) if g.geom_type=='Polygon' else Polygon()
   if stripe.area>.10:paint.append((ident,'chalk',stripe));entry[-1]='surveyed_outline';continue
   entry[-1]='unpaintable outline';continue
  if new_coverage:safe=safe.difference(S.union_all([q for q in new_coverage if q.intersects(safe)]))
  if safe.area<.5:entry[-1]='excluded overlap';continue
  areas.append((ident,mat,safe));new_coverage.append(safe);entry[-1]='surface_rendered';stats['source_'+('service_areas' if is_service else 'recreation_areas')]+=1
 print('mapped surfaces',len(areas),'checking parking',flush=True)
 forbidden=STRtree(forbidden_bays+new_coverage)
 occ=defaultdict(list);borders=defaultdict(list);lotrecords=[];lot_surfaces=[];lot_coverage=[]
 for e in sorted(base,key=key):
  t=e.get('tags',{})
  if t.get('amenity')!='parking' or t.get('parking','surface')!='surface' or t.get('surface') not in {'asphalt','concrete','paved','paving_stones','concrete:plates'} or not horizontal(t):continue
  g=p.source_geom(e,stats)
  if g is None or g.area<40:continue
  ii=at.query(g,predicate='intersects')
  if not len(ii):continue
  # Exact visual base built only for a checked source lot with at least one approved space.
  # Subtract earlier material surfaces (not roads alone), avoiding duplicate coplanar sheets.
  site=legal(g)
  if site.is_empty:continue
  overlays=[q for q in new_coverage+lot_coverage if q.intersects(site)]
  if overlays:site=p.fix(site.difference(S.union_all(overlays)))
  safe=p.fix(site.intersection(g.buffer(-.30,quad_segs=2)))
  if safe.is_empty:continue
  if len(forbidden.geometries):safe=p.fix(safe.difference(S.union_all(near(forbidden,safe))))
  tag=t.get('capacity','');limit=int(tag) if tag.isdecimal() else 10000
  used=0;ident=key(e)
  filtered=[j for j in ii if st.get(str(edges[aids[j]]['way_id']),{}).get('service')=='parking_aisle']
  for j in sorted(filtered or ii,key=lambda j:aids[j]):
   eid=aids[j];line=aisles[j];wid=max(1.,edges[eid]['classification']['width_candidate_m']/2)
   prev={}
   for sta in np.arange(4.5,line.length-4.45,2.65):
    if used>=limit:break
    P=np.array(line.interpolate(sta).coords[0]);f=np.array(line.interpolate(sta+1.25).coords[0])-np.array(line.interpolate(sta-1.25).coords[0]);length=np.linalg.norm(f)
    if length<2.45:continue
    f/=length
    for side in (-1,1):
     if used>=limit:break
     n=np.array([-f[1],f[0]])*side; lip=P+n*(wid+.45);r=[lip-f*1.27,lip+f*1.27,lip+f*1.27+n*5.,lip-f*1.27+n*5.]
     poly=Polygon(r);ck=list(ranges(*poly.bounds))
     if not safe.covers(poly) or any(x.intersects(poly) for k in ck for x in occ[k]):continue
     # 13cm lines, centerlines inset .075m, not a closed rectangle facing the aisle.
     a=lip-f*1.20+n*.075;b=lip+f*1.20+n*.075;seq=[a+n*4.85,b+n*4.85,b] if abs(sta-prev.get(side,-9999)-2.65)<.002 else [a,a+n*4.85,b+n*4.85,b];l=LineString(seq).buffer(.06,cap_style='flat',join_style='mitre');prev[side]=sta
     assert poly.covers(l)
     for k in ck:occ[k].append(poly)
     sid=f'{ident}/{eid}/{sta:.2f}/{side}';paint.append((sid,'chalk',l));lotrecords.append([sid,ident,eid,round(sta,2),side,np.round(np.array(r),3).tolist()]);used+=1
  if used:
   stats['marked_lots']+=1
   parking_mat='lot_'+hard[t['surface']]
   lot_coverage.append(site);areas.append(('lot_surface:'+ident,parking_mat,site));lot_surfaces.append([ident,t['surface'],parking_mat,round(site.area,3)])
 print('parking slots',len(lotrecords),'terrain projection',flush=True)
 patches={int(k):vd.decode(v) for k,v in json.loads((w.OUT.parent/'patch-district-opt/TomskT7TerrainVisual.json').read_text('utf8')).items()}
 partial=surf.partial.tri;partial_owner=w.cell_ids(w.cell_coords(partial[:,:,[0,2]].mean(axis=1)))
 @lru_cache(maxsize=24)
 def faces(id):
  # Exact T7 visual overrides or regular elevation mesh. Omit partial/shore sectors rather than interpolate across cliffs.
  if id in patches:tris=patches[id].astype(float)
  elif surf.flags[id]==1:tris=w.grid_faces(surf,id)
  elif surf.flags[id]==2 and np.any(partial_owner==id):tris=partial[partial_owner==id]
  else:return None
  polys=S.polygons(tris[:,:,[0,2]]);return tris,STRtree(polys)
 bins=defaultdict(lambda:defaultdict(list));sources=Counter();areas_by_mat=Counter();byid={};stats['discarded_partial_sector_m2']=0.
 for ident,mat,g in areas+paint:
  if g.is_empty:continue
  lo,hi=w.cell_coords(np.array([g.bounds[:2],g.bounds[2:]])); emitted=0
  for iz in range(max(0,lo[1]),min(w.ROWS-1,hi[1])+1):
   for jx in range(max(0,lo[0]),min(w.COLS-1,hi[0])+1):
    id=iz*w.COLS+jx;block=faces(id)
    if block is None:
     ox,oz=w.ORIGIN+np.array([jx,iz])*500;stats['discarded_partial_sector_m2']+=g.intersection(box(ox,oz,ox+500,oz+500)).area;continue
    tris,tree=block;ii=tree.query(g,predicate='intersects')
    if not len(ii):continue
    parts=S.intersection(tree.geometries[ii],g)
    for k,obj in zip(ii,parts):
     for poly in p.polylist(obj):
      if poly.area<.0002:continue
      coll=S.constrained_delaunay_triangles(poly);tt=[np.asarray(z.exterior.coords)[:3] for z in coll.geoms if z.area>.00005]
      if not tt:continue
      pts=np.stack(tt);t=np.repeat(tris[k][None,:,:],len(tt),axis=0);ys=w.y_at(t,pts)+(.044 if mat=='chalk' else .025)
      tri=np.stack([pts[:,:,0],ys,pts[:,:,1]],axis=2).astype('<f4')
      assert np.isfinite(tri).all()
      projected=S.area(S.polygons(tri[:,:,[0,2]].astype(float)));valid=projected>1e-8
      stats['f32_degenerate_pruned']+=int((~valid).sum());tri=tri[valid];projected=projected[valid]
      if not len(tri):continue
      center=tri[0][:,[0,2]].mean(axis=0);keycell=f'{math.floor(center[0]/256)}:{math.floor(center[1]/256)}'
      bins[keycell][mat].append(tri);emitted+=len(tri);areas_by_mat[mat]+=float(projected.sum())
  if emitted:sources[mat]+=1;byid[ident]=emitted
 pack=O/'TomskT10Yards.pack';index={};triangle_count=0
 with pack.open('wb') as out:
  for cell,v in sorted(bins.items()):
   index[cell]={}
   for mat,q in sorted(v.items()):
    tri=np.concatenate(q);raw=tri.tobytes();buf=gzip.compress(raw,compresslevel=5,mtime=0)
    index[cell][mat]=[out.tell(),len(buf),len(raw),len(tri)];out.write(buf);triangle_count+=len(tri)
 meta=dict(schema=1,cell_m=256,coords='Godot global xyz f32 little endian triangle list',cells=index,sha256=hashlib.sha256(pack.read_bytes()).hexdigest())
 (O/'TomskT10Yards.index.json').write_text(json.dumps(meta,sort_keys=True,separators=(',',':')),encoding='utf8')
 for row in manifest:
  if row[-1] in ('surface_rendered','surveyed_outline') and row[0] not in byid:row[-1]='no verified terrain support'
 records=[r for r in lotrecords if r[0] in byid]
 lot_surfaces=[r for r in lot_surfaces if 'lot_surface:'+r[0] in byid]
 gzwrite(O/'yard-evidence.odbl.json.gz',dict(schema=1,supplement=manifest,parking=records,parking_surfaces=lot_surfaces,driveways=drives,columns={'parking_surfaces':['OSM lot','surveyed surface','mesh material','safe source polygon area m2'],'parking':['stable_id','OSM lot','T5 parking aisle or at-grade service access edge','station_m','side','candidate polygon xz'],'driveways':['existing T5 edge id','OSM driveway way id','endpoint distance to nearest building_m']}))
 stats.update({'survey_in_bound':len(manifest),'candidate_empty_bays':len(records),'rendered_source_ids':len(byid),'exact_parking_surfaces':len(lot_surfaces),'existing_driveway_edges':len(drives),'existing_driveway_ways':len({r[1] for r in drives}),'driveway_edges_endpoint_within_8m':sum(min(r[2])<=8 for r in drives),'triangles':triangle_count,'material_cells':sum(map(len,index.values())),'sectors_256m':len(index),'pack_bytes':pack.stat().st_size})
 stats['discarded_partial_sector_m2']=round(stats['discarded_partial_sector_m2'],3)
 report=dict(stats=dict(stats),rendered_features_by_material=dict(sources),actual_projected_m2={k:round(v,1) for k,v in areas_by_mat.items()},parking_lots_rendered=len({r[1] for r in records}),parking_surface_m2=round(sum(v for k,v in areas_by_mat.items() if k.startswith('lot_')),1),sha=meta['sha256'],qa={'road_pack_sha256':w.sha(ROAD_PACK),'road_building_water_nearby_green_and_props_excluded':'full polygon checks prior to visual terrain clipping','cars':0,'traffic':0,'physics_objects':0},fixture_cells=sorted(index,key=lambda k:-sum(x[3] for x in index[k].values()))[:4])
 (O/'report.json').write_text(json.dumps(report,indent=2),encoding='utf8');print(json.dumps(report))
if __name__=='__main__':main()
