"""T5 production geometry bake. Offline road surface only, existing T3 support is authoritative. No T2/T3/T4 resource edits."""
from pathlib import Path
import sys,math,json,gzip,struct,hashlib,base64,re,zlib,collections,time
import numpy as np
import shapely as S
from shapely.geometry import LineString,Polygon,Point,box
from shapely.ops import unary_union
ROOT=Path(__file__).resolve().parents[1]
for p in ('build/tomsk_py','build/tomsk_t2/py'):sys.path.insert(0,str(ROOT/p))
import tomsk_refine as rev
OUT=ROOT/'build/tomsk_t5_integration';OUT.mkdir(exist_ok=True)
CACHE=OUT/'sectors';CACHE.mkdir(exist_ok=True)
PREP=ROOT/'build/tomsk_t5_prep';G=ROOT/'godot/game/world/tomsk';DOC=ROOT/'docs/tomsk-t5'
NX,NZ,SIDE=40,43,32;N=NX*NZ;SIZE=np.array(rev.dem.SIZE);ORIGIN=-SIZE/2;GROUPS=5
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def jsonp(p):return json.loads(p.read_text('utf-8-sig'))
def gzj(p):return json.loads(gzip.decompress(p.read_bytes()))
def jwrite(p,d):p.write_text(json.dumps(d,ensure_ascii=False,indent=2,allow_nan=False),'utf8')
def arr(txt,name):
 q=re.search(r'^'+name+r' = Packed(?:Byte|Int32)Array\((.*?)\)$',txt,re.M)[1]
 if q.startswith('"'):return base64.b64decode(q.strip('"'))
 return np.fromstring(q,sep=',',dtype=np.int32)
def fverts(txt,key):return np.frombuffer(zlib.decompress(arr(txt,key+'_compressed')),dtype='<f4').reshape(-1,3)
t3=G/'TomskIsland.tres';t2=G/'TomskElevationSmooth.tres';bd=G/'TomskBoundarySmooth.tres';t3s=t3.read_text('utf-8-sig');bds=bd.read_text('utf-8-sig')
flags=np.frombuffer(arr(t3s,'flags'),dtype=np.uint8);modified=np.frombuffer(arr(t3s,'modified_tiles'),dtype=np.uint8)
dry=fverts(t3s,'dry');do=arr(t3s,'dry_offsets');rim=np.frombuffer(zlib.decompress(base64.b64decode(re.search(r'^compressed = PackedByteArray\("(.*?)"\)$',bds,re.M)[1])),dtype='<f4').reshape(-1,3);ro=arr(bds,'offsets')
gr=np.frombuffer(zlib.decompress(base64.b64decode(re.search(r'^compressed = PackedByteArray\("(.*?)"\)$',t2.read_text('utf-8-sig'),re.M)[1])),dtype='<f4').reshape(NZ*SIDE+1,NX*SIDE+1)-rev.dem.ORIGIN_Y
xx,zz=(rev.dense_axis(rev.axis(a)) for a in SIZE)
def faces(id):
 if flags[id]==0:return np.empty((0,3,3),float)
 if modified[id]:return dry[do[id]:do[id+1]].reshape(-1,3,3).astype(float)
 if flags[id]==2:return rim[ro[id]:ro[id+1]].reshape(-1,3,3).astype(float)
 x,z=id%NX,id//NX
 X,Z=np.meshgrid(xx[x*SIDE:x*SIDE+SIDE+1],zz[z*SIDE:z*SIDE+SIDE+1]);v=np.stack([X,gr[z*SIDE:z*SIDE+SIDE+1,x*SIDE:x*SIDE+SIDE+1],Z],axis=2)
 a,b,c,d=v[:-1,:-1],v[:-1,1:],v[1:,:-1],v[1:,1:]
 return np.concatenate([np.stack([a,b,c],axis=2).reshape(-1,3,3),np.stack([b,d,c],axis=2).reshape(-1,3,3)])
manifest=jsonp(PREP/'handoff/sector-manifest.json')
ed={};states=collections.Counter()
for k,desc in manifest['owner_chunks'].items():
 p=PREP/'handoff'/desc['file'];assert sha(p)==desc['sha256']
 d=gzj(p)
 for e in d['edge_records']:
  assert e['id'] not in ed;ed[e['id']]=e;states[e['handoff_state']]+=1
assert len(ed)==62897
# Actual integrated T4 geometry source. Column holds polygon rings; conservative ground mask also covers raised-part plan for now (no invented drive opening).
building_source=ROOT/'docs/tomsk-t4/buildings-attributes.json.gz'
B=[]
for group in gzj(building_source)['tiles'].values():
 for r in group:
  for low,top,rings in r[-1]:
   p=S.make_valid(Polygon(rings[0],rings[1:]))
   if p.area>1e-8:B.append(p)
B=np.array(B,dtype=object);bt=S.STRtree(B)
# Whole-city immutable XZ road footprints, every source geometry kept separately in handoff graph.
roadp=[];roadgrp=[];roadid=[];markers=[]
for i,e in sorted(ed.items()):
 k=e['classification'];st=e['handoff_state'];ln=LineString(e['geometry_xz'])
 if k['kind']=='inactive' or k['structure']=='area_not_line':continue
 if k['structure']!='at_grade':
  # No invented land deck over unknown water/vertical layers. Dry endpoint rings only, QA group 3.
  for q in (Point(ln.coords[0]),Point(ln.coords[-1])):
   p=q.buffer(2.0,quad_segs=5).difference(q.buffer(1.05,quad_segs=5))
   roadp.append(p);roadgrp.append(3);roadid.append(i)
  continue
 # Whitebox includes review geometry for alignment, distinct neutral ochre group.
 group=0 if k['kind']=='motor' else 1
 if st!='provisional_clean_skin_only':group=2
 p=ln.buffer(k['width_candidate_m']/2,quad_segs=4,cap_style='round',join_style='round')
 if not p.is_empty and p.area>1e-9:roadp.append(p);roadgrp.append(group);roadid.append(i)
# Actual highway area polygons visualized as non-routable pedestrian area geometry.
for a in gzj(PREP/'handoff/mapped-highway-areas.json.gz')['areas']:
 p=S.from_geojson(json.dumps(a['local_geometry']))
 if p.area>1e-9:roadp.append(p);roadgrp.append(2);roadid.append(-1)
RP=np.asarray(roadp,dtype=object);RG=np.array(roadgrp);RID=np.array(roadid);rt=S.STRtree(RP)
print('polygons',len(RP),'buildings',len(B),flush=True)
input_key={'t2':sha(t2),'t3':sha(t3),'boundary':sha(bd),'buildings':sha(building_source),'handoff':sha(PREP/'handoff/sector-manifest.json'),'areas':sha(PREP/'handoff/mapped-highway-areas.json.gz'),'bake':sha(Path(__file__))}
keyfile=OUT/'inputs.json'
if keyfile.exists() and jsonp(keyfile)!=input_key:raise RuntimeError('Sector cache inputs changed: choose fresh cache dir, never mix different mesh bases.')
jwrite(keyfile,input_key)
def components(polys,ix):
 # Flatten only polygon parts. Original per-triangle mapping carried through GeometryCollections.
 for _ in range(3):
  ty=S.get_type_id(polys);keep=(ty==3)&(S.area(polys)>1e-10)
  rem=(ty==6)|(ty==7)
  if not rem.any():return polys[keep],ix[keep]
  p,j=S.get_parts(polys[rem],return_index=True)
  keepidx=ix[rem][j]
  polys=np.r_[polys[keep],p];ix=np.r_[ix[keep],keepidx]
 return polys[S.get_type_id(polys)==3],ix[S.get_type_id(polys)==3]
def mesh_region(poly,tri3):
 if poly.is_empty or not len(tri3):return np.empty((0,3,3),float),0.,0.
 xy=tri3[:,:,[0,2]]
 tri=S.polygons(xy)
 take=S.intersects(tri,poly)&(S.area(tri)>1e-10)
 ids=np.flatnonzero(take)
 if not len(ids):return np.empty((0,3,3),float),0.,0.
 inter=S.intersection(tri[ids],poly)
 polys,mapping=components(inter,ids)
 if not len(polys):return np.empty((0,3,3),float),0.,0.
 wanted=float(np.sum(S.area(polys)))
 cds=S.constrained_delaunay_triangles(polys)
 vv,at=S.get_parts(cds,return_index=True)
 keep=(S.get_type_id(vv)==3)&(S.area(vv)>1e-10)
 vv,at=vv[keep],at[keep];owner=mapping[at]
 coord,ind=S.get_coordinates(vv,return_index=True)
 expected=np.bincount(ind,minlength=len(vv))
 assert np.all(expected==4),'nontriangular result'
 xz=coord.reshape(-1,4,2)[:,:3]
 tri3=tri3[owner];a=tri3[:,0][:,[0,2]];u=tri3[:,1][:,[0,2]]-a;v=tri3[:,2][:,[0,2]]-a;w=xz-a[:,None,:]
 den=u[:,0]*v[:,1]-u[:,1]*v[:,0]
 alpha=(w[:,:,0]*v[:,None,1]-w[:,:,1]*v[:,None,0])/den[:,None];beta=(u[:,None,0]*w[:,:,1]-u[:,None,1]*w[:,:,0])/den[:,None]
 yy=tri3[:,0,1][:,None]+alpha*(tri3[:,1,1]-tri3[:,0,1])[:,None]+beta*(tri3[:,2,1]-tri3[:,0,1])[:,None]
 out=np.stack([xz[:,:,0],yy+.018,xz[:,:,1]],axis=2)
 assert np.isfinite(out).all()
 area=float(np.sum(S.area(vv)))
 if abs(area-wanted)>max(.02,wanted*1e-6):raise RuntimeError(('area',area,wanted))
 return out,wanted,area
def encode_mesh(faces,x,z):
 if not len(faces):return struct.pack('<II',0,0),0,0
 p=faces.copy();p[:,:,0]-=x;p[:,:,2]-=z
 p=np.asarray(p,dtype='<f4').reshape(-1,3);v,iv=np.unique(p,axis=0,return_inverse=True)
 ids=iv.reshape(-1,3);a=v[ids[:,1]]-v[ids[:,0]];b=v[ids[:,2]]-v[ids[:,0]]
 # Godot clockwise front faces (+Y support winding matches source T2 x east/z south, renderer uses cull disabled).
 cross=np.cross(a,b)
 keep=np.linalg.norm(cross,axis=1)>1e-7
 ids=ids[keep].astype('<i4')
 # Use clockwise from above; Godot default front face clockwise.
 flip=cross[keep,1]>0;ids[flip]=ids[flip][:,[0,2,1]]
 return struct.pack('<II',len(v),ids.size)+v.tobytes()+ids.tobytes(),int(len(ids)),len(v)
def work(id):
 key=CACHE/f'{id:04}.t5m.gz';report=CACHE/f'{id:04}.json'
 if key.exists() and report.exists():return jsonp(report)
 x,z=id%NX,id//NX;ox,oz=ORIGIN+np.array([x,z])*500
 cell=box(ox,oz,xx[(x+1)*SIDE],zz[(z+1)*SIDE])
 hits=rt.query(cell,predicate='intersects')
 if flags[id]==0 or not len(hits):
  return None
 f=faces(id)
 if not len(f):return None
 bl=bt.query(cell,predicate='intersects');block=unary_union(B[bl]) if len(bl) else Polygon()
 # Flat dry XZ geometry is cut by exact support triangle polygons. No wet or missing support road mesh.
 parts={};used=Polygon()
 for group in (2,0,1,3):
  ii=hits[RG[hits]==group]
  if not len(ii):continue
  # Snap to millimetre precision for robust GEOS unions. Nothing is re-centered or welded across layer.
  # Per-sector clipping to shared, exact x/z rectangle keeps seam vertices deterministic.
  pp=unary_union(RP[ii]).intersection(cell).difference(block).difference(used)
  pp=S.make_valid(pp) if not pp.is_valid else pp
  if pp.is_empty:continue
  parts[group]=pp;used=unary_union([used,pp])
 encoded=[];nt=0;nv=0;qa=[]
 for group in range(GROUPS):
  if group not in parts:encoded.append(struct.pack('<II',0,0));qa.append([0,0,0,0]);continue
  tri,want,area=mesh_region(parts[group],f)
  payload,tc,vc=encode_mesh(tri,ox,oz);encoded.append(payload);nt+=tc;nv+=vc
  qa.append([tc,vc,want,area])
 if nt==0:return None
 data=struct.pack('<4sIII','T5M1'.encode(),1,GROUPS,0)+b''.join(encoded)
 rawlen=len(data);gdata=gzip.compress(data,compresslevel=5,mtime=0);key.write_bytes(gdata)
 r={'id':id,'grid':[x,z],'triangles':nt,'vertices':nv,'raw_bytes':rawlen,'gzip_bytes':len(gdata),'sha256':sha(key),'groups':qa,'block_intersection_xz_m2':float(used.intersection(block).area),'union_planned_xz_m2':float(used.area)}
 jwrite(report,r)
 return r
def main():
 t=time.time();rr=[]
 for id in range(N):
  r=work(id)
  if r:rr.append(r)
  if id%100==0:print('sector',id,'/1720',len(rr),'elapsed',round(time.time()-t,1),flush=True)
 # Binary header fixed index, every visual sector independent data. Last group reserved for separately validated bridge decks.
 header=struct.pack('<4s7I',b'T5R1',1,NX,NZ,N,GROUPS,24,32+24*N)
 pos=32+24*N;ind=[];chunks=[]
 by={r['id']:r for r in rr}
 for id in range(N):
  r=by.get(id)
  if r is None:ind.append(struct.pack('<Q4I',0,0,0,0,0));continue
  p=CACHE/f'{id:04}.t5m.gz';assert sha(p)==r['sha256'];b=p.read_bytes()
  ind.append(struct.pack('<Q4I',pos,len(b),r['raw_bytes'],r['triangles'],r['vertices']));chunks.append(b);pos+=len(b)
 pack=OUT/'TomskRoads.t5r';pack.write_bytes(header+b''.join(ind)+b''.join(chunks))
 q={'source':input_key,'loaded_sector_count':len(rr),'sector_geometry':rr,'pack_sha256':sha(pack),'pack_bytes':pack.stat().st_size,'total_triangles':sum(r['triangles'] for r in rr),'total_vertices':sum(r['vertices'] for r in rr),'total_raw_bytes':sum(r['raw_bytes'] for r in rr),
    'group_triangles':[sum(r['groups'][i][0] for r in rr) for i in range(GROUPS)],'total_area_by_groups_m2':[sum(r['groups'][i][2] for r in rr) for i in range(GROUPS)],
    'overlap_with_building_mask_m2':sum(r['block_intersection_xz_m2'] for r in rr),'max_sector_area_error_m2':max(abs(r['groups'][i][2]-r['groups'][i][3]) for r in rr for i in range(GROUPS)),
    'visual_offset_m':.018,'physics':'At-grade one exact T3 terrain collider, layer33; no duplicate road collider. Bridge group reserved separate.'}
 jwrite(OUT/'surface-validation.json',q);print('PACK',q['loaded_sector_count'],q['total_triangles'],q['pack_bytes'],q['overlap_with_building_mask_m2'],flush=True)
if __name__=='__main__':main()
