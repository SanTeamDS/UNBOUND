"""Source-constrained courtyard/green surfaces and detail previews.
All added geometry visual-only, actual terrain plane clipping, no road/building
overlap. Mapped points retain source locations. No fictional lamp placements."""
import json,gzip,collections,base64,zlib,sys,math
from pathlib import Path
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t7_road_profiles as p
import tomsk_t7_verify_district as vd
import shapely as S
from shapely.geometry import Polygon,LineString,Point
O=w.ROOT/'build/tomsk_t7_urban';A={933,934,935,936,973,974,975,976,1013,1014,1015,1016,1053,1054,1055,1056}
sys.path.insert(0,str(w.ROOT/'build/tomsk_t4_prep'));import pipeline as pipeline
def main():
 db=json.load(gzip.open(O/'urban-osm.json.gz','rt',encoding='utf8'));s=w.Surfaces(use_t5_bridge=True);edges,rt,ri,bt=p.read_sources();stage=w.OUT.parent/'patch-district-opt';patch=json.loads((stage/'TomskT7Terrain.json').read_text('utf8'));visual=json.loads((stage/'TomskT7TerrainVisual.json').read_text('utf8'));phys={int(k):w.MeshHeightIndex(vd.decode(v)) for k,v in patch.items()}
 count=collections.Counter();records=[];areas=[];props=collections.defaultdict(lambda:collections.defaultdict(list));groups=collections.defaultdict(lambda:collections.defaultdict(list));fixtures=[]
 def ground(q):
  q=np.asarray(q);h=s.sample(q);y=h['solid_y'].copy();ids=w.cell_ids(w.cell_coords(q))
  for id in np.unique(ids):
   if int(id) in phys:
    m=ids==id;y[m]=phys[int(id)].query(q[m],tolerance=1e-5)
  return y,h['water_y'],ids
 def classify(t):
  if t.get('amenity')=='parking' and t.get('parking') not in ('underground','multi-storey','rooftop','garage','garages') and t.get('location') not in ('underground','roof') and t.get('layer','0')=='0':
   return {'asphalt':'asphalt','paving_stones':'paving','concrete':'concrete','concrete:plates':'concrete','gravel':'gravel','fine_gravel':'gravel','ground':'earth','unpaved':'earth','grass':'grass'}.get(t.get('surface'),'parking_generic')
  if t.get('landuse') in ('grass','meadow') or t.get('surface')=='grass' and t.get('leisure') in ('park','garden','pitch','playground'):return 'grass'
  if t.get('leisure')=='pitch' and t.get('surface') in ('artificial_turf','tartan','asphalt','concrete'):return {'artificial_turf':'sport_grass','tartan':'sport_red','asphalt':'asphalt','concrete':'concrete'}[t['surface']]
  return None
 for e in db['elements']:
  t=e.get('tags',{});sid=e['type'][0]+str(e['id'])
  if e['type']!='node':
   c=classify(t)
   if c:
    g=pipeline.source_geom(e,count)
    if g is not None and not g.is_empty and g.is_valid and g.area>=3:areas.append((sid,c,g,t))
  if e['type']=='node':
   typ='tree' if t.get('natural')=='tree' else 'bench' if t.get('amenity')=='bench' else 'lamp' if t.get('highway')=='street_lamp' else 'bollard' if t.get('barrier')=='bollard' else ''
   if typ:
    q=pipeline.coords([e])[0];g=Point(q);margin={'tree':1.4,'bench':.35,'lamp':.35,'bollard':.2}[typ];y,wet,ids=ground([q]);id=int(ids[0])
    if id not in A or not np.isfinite(y[0]) or np.isfinite(wet[0]) or len(bt.query(g,predicate='dwithin',distance=.55 if typ!='tree' else 1.5)) or len(rt.query(g,predicate='dwithin',distance=margin)):count['point_clearance_reject_'+typ]+=1;continue
    ht=t.get('height');height=6.0
    try:height=float(ht)
    except (ValueError,TypeError):height=5.0+((e['id']%100)/100)*3
    if not 2.5<=height<=15:height=6.
    props[id][typ].append([float(q[0]),float(y[0]),float(q[1]),height,float((e['id']%360)*math.pi/180)])
    records.append(dict(id=sid,type=typ,sector=id,position_xz=q.tolist(),height_proxy=height if typ=='tree' else None,tags=t));count['point_'+typ]+=1
  if e['type']=='way' and t.get('barrier') in ('fence','hedge') and len(e.get('geometry',[]))>=2:
   q=pipeline.coords(e['geometry']);typ=t['barrier'];height=1.2 if typ=='fence' else 1.0
   try:height=float(t.get('height',height))
   except (ValueError,TypeError):pass
   height=min(3,max(.4,height));len0=0.;n0=0
   for a,b in zip(q[:-1],q[1:]):
    L=np.linalg.norm(b-a)
    if L<.3:continue
    nn=max(1,int(math.ceil(L/2.5)));qq=np.linspace(a,b,nn+1);y,wet,ids=ground(qq)
    for i in range(nn):
     if ids[i]!=ids[i+1] or int(ids[i]) not in A or not np.isfinite(y[i:i+2]).all() or np.isfinite(wet[i:i+2]).any() or abs(y[i]-y[i+1])>1.:continue
     segment=LineString(qq[i:i+2])
     if len(rt.query(segment,predicate='dwithin',distance=.25)) or len(bt.query(segment,predicate='dwithin',distance=.25)):continue
     props[int(ids[i])][typ].append([float(qq[i,0]),float(y[i]),float(qq[i,1]),float(qq[i+1,0]),float(y[i+1]),float(qq[i+1,1]),height]);n0+=1;len0+=segment.length
   if n0:records.append(dict(id=sid,type=typ,segments=n0,length_m=len0,tags=t));count['linear_'+typ]+=1;count['segments_'+typ]+=n0
 # Clip against real road/building footprints, other accepted material polygons,
 # water and edges; use existing visual terrain faces (never change physical support).
 # Parking/pitches first; grass fills nonoverlapping ground only.
 areas.sort(key=lambda x:(x[1]=='grass',x[2].area,x[0]));occupied={};tiles={}
 for id in sorted(A):
  if s.flags[id]!=1:count['protected_sector_skip']+=1;continue
  t=vd.decode(visual[str(id)]) if str(id) in visual else w.grid_faces(s,id)
  polys=S.polygons(t[:,:,[0,2]]);tiles[id]=(t,polys,S.STRtree(polys))
 for sid,c,g0,tags in areas:
  accepted_area=0.;ntri=0;cells=[]
  for id,(tr,tri,tree) in tiles.items():
   o=w.ORIGIN+w.TILE*np.array([id%40,id//40]);bounds=w.box(o[0]+.03,o[1]+.03,o[0]+499.97,o[1]+499.97)
   if not g0.intersects(bounds):continue
   g=g0.intersection(bounds).intersection(s.city).intersection(s.shore).difference(s.wet.buffer(.15))
   if g.is_empty:continue
   bh=bt.query(g,predicate='dwithin',distance=.15);rh=rt.query(g,predicate='dwithin',distance=.12);block=[*(x.buffer(.15) for x in bt.geometries[bh]),*(x.buffer(.12) for x in rt.geometries[rh])]
   if id in occupied:block.append(occupied[id])
   if block:g=g.difference(S.union_all(block))
   if g.is_empty or g.area<3:continue
   ix=tree.query(g,predicate='intersects');inte=S.intersection(tri[ix],g);q,own=w.tess(inte,ix)
   if not len(q):continue
   yy=w.y_at(tr[own],q)+.025;v=np.stack([q[:,:,0],yy,q[:,:,1]],axis=2)
   # Validate every emitted triangle center against the actual physical surface.
   centers=v.mean(axis=1);ground_y,wet,ids=ground(centers[:,[0,2]]);ok=np.isfinite(ground_y)&~np.isfinite(wet)&(abs(centers[:,1]-ground_y-.025)<.035)&(ids==id)
   v=v[ok];q=q[ok]
   if not len(v):continue
   emitted=S.union_all(S.polygons(q));area=float(emitted.area)
   if area<1:continue
   assert emitted.difference(g.buffer(.0001)).area<.001
   groups[id][c].extend(v.tolist());occupied[id]=emitted if id not in occupied else occupied[id].union(emitted);accepted_area+=area;ntri+=len(v);cells.append(id)
   if len(fixtures)<36:
    a=v[len(v)//2].mean(axis=0);fixtures.append(dict(id=sid,type=c,sector=id,xz=a[[0,2]].tolist(),render_y=float(a[1]),physical_y=float(ground([a[[0,2]]])[0][0])))
  if ntri:records.append(dict(id=sid,type=c,source_area_m2=g0.area,visual_area_m2=accepted_area,triangles=ntri,sectors=cells,tags=tags));count['area_'+c]+=1;count['area_triangles']+=ntri
  else:count['area_rejected_'+c]+=1
 # ArrayMesh groups encoded as compact flat triangles (clockwise), indexed runtime.
 out={};tri_count=0
 for id,gg in groups.items():
  o=w.ORIGIN+w.TILE*np.array([id%40,id//40]);out[str(id)]={}
  for k,v in gg.items():
   a=np.array(v,float);a=w.orient(a);a[:,:,[0,2]]-=o;a=a.astype('<f4');a=a.reshape(-1,3)
   verts,ix=np.unique(a,axis=0,return_inverse=True);raw=verts.astype('<f4').tobytes()+ix.astype('<i4').tobytes();out[str(id)][k]=dict(vertices=len(verts),indices=len(ix),raw_bytes=len(raw),blob=base64.b64encode(zlib.compress(raw,9)).decode('ascii'));tri_count+=len(ix)//3
 (O/'TomskT7Courtyards.json').write_text(json.dumps(out,separators=(',',':')),encoding='utf8');(O/'TomskT7UrbanProps.json').write_text(json.dumps(props,separators=(',',':')),encoding='utf8')
 rep=dict(source_features=len(db['elements']),counts=dict(count),surface_sectors=len(out),prop_sectors=len(props),triangles=tri_count,visual_area_m2=sum(x.get('visual_area_m2',0) for x in records),records=records,fixtures=fixtures,policy='Visual-only mapped surfaces and markers; parking unknown surface is generic, details are nominal prototypes; no colliders, no invented lamps, steps, trees or parking spaces.')
 (O/'urban-detail-report.json').write_text(json.dumps(rep,ensure_ascii=False,indent=2),encoding='utf8');print({k:v for k,v in rep.items() if k not in ('records','fixtures')})
if __name__=='__main__':main()
