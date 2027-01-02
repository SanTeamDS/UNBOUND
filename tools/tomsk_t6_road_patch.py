"""T6 selected ground-skin rebake; preserve all unaffected T5R1 payloads.

Repairs false building ground masks and six explicit nonzero-level drapes.
Restores only QA-width skin through independently tested T4 apertures. Uses
actual T3 dry support; no new collider/terrain grading/deck geometry. Original
source graph and bridge group remain unchanged; uncertain structures are
diagnostic group2 or group3, not promoted to certified drive/walk routing.
"""
from pathlib import Path
import argparse,base64,gzip,hashlib,json,math,struct,re,zlib,time,collections,sys
import numpy as np
ROOT=Path(__file__).resolve().parents[1]
for p in ('build/tomsk_py','build/tomsk_t2/py'):sys.path.insert(0,str(ROOT/p))
import shapely as S
from shapely.geometry import Polygon,LineString,Point,box
from shapely.ops import unary_union
G=ROOT/'godot/game/world/tomsk';D=ROOT/'docs/tomsk-t6';STAGE=ROOT/'build/tomsk_t6_integration'
BASE_SHA='4962b67f6be59c8aa5a5ac471cad4c685b8b62066d08d4ad83311da6faf5e1ea'
GRAPH_SHA='d89c8cbd014373329ecc87b95e6966f020b58140c6fdd32a82fdadff2d878f7b'
NX,NZ,SIDE=40,43,32;N=NX*NZ;SIZE=np.array([19827.137455,21293.931121]);ORIGIN=-SIZE/2;GROUPS=5
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def js(p):return json.loads(Path(p).read_text('utf8'))
def gzj(p):return json.loads(gzip.decompress(Path(p).read_bytes()))
def jwrite(p,d):Path(p).write_text(json.dumps(d,ensure_ascii=False,indent=2,allow_nan=False)+'\n','utf8')
def arr(txt,name):
 q=re.search(r'^'+name+r' = Packed(?:Byte|Int32)Array\((.*?)\)$',txt,re.M)[1]
 if q.startswith('"'):return base64.b64decode(q.strip('"'))
 return np.fromstring(q,sep=',',dtype=np.int32)
def fverts(txt,key):return np.frombuffer(zlib.decompress(arr(txt,key+'_compressed')),dtype='<f4').reshape(-1,3)
def poly(rr):return S.make_valid(Polygon(rr[0],rr[1:]))
def union_rings(rr):return unary_union([poly(x) for x in rr])
def axis(length):return np.r_[np.concatenate([np.linspace(c*500,min((c+1)*500,length),33)[:-1] for c in range(math.ceil(length/500))]),length]-length/2
xx,zz=map(axis,SIZE)
t3=G/'TomskIsland.tres';t2=G/'TomskElevationSmooth.tres';bd=G/'TomskBoundarySmooth.tres';t3s=t3.read_text('utf-8-sig');bds=bd.read_text('utf-8-sig')
flags=np.frombuffer(arr(t3s,'flags'),dtype=np.uint8);modified=np.frombuffer(arr(t3s,'modified_tiles'),dtype=np.uint8)
dry=fverts(t3s,'dry');do=arr(t3s,'dry_offsets');rim=np.frombuffer(zlib.decompress(base64.b64decode(re.search(r'^compressed = PackedByteArray\("(.*?)"\)$',bds,re.M)[1])),dtype='<f4').reshape(-1,3);ro=arr(bds,'offsets')
gr=np.frombuffer(zlib.decompress(base64.b64decode(re.search(r'^compressed = PackedByteArray\("(.*?)"\)$',t2.read_text('utf-8-sig'),re.M)[1])),dtype='<f4').reshape(NZ*SIDE+1,NX*SIDE+1).astype(float)-60.0
def faces(id):
 if flags[id]==0:return np.empty((0,3,3),float)
 if modified[id]:return dry[do[id]:do[id+1]].reshape(-1,3,3).astype(float)
 if flags[id]==2:return rim[ro[id]:ro[id+1]].reshape(-1,3,3).astype(float)
 x,z=id%NX,id//NX
 X,Z=np.meshgrid(xx[x*SIDE:x*SIDE+SIDE+1],zz[z*SIDE:z*SIDE+SIDE+1]);v=np.stack([X,gr[z*SIDE:z*SIDE+SIDE+1,x*SIDE:x*SIDE+SIDE+1],Z],axis=2)
 a,b,c,d=v[:-1,:-1],v[:-1,1:],v[1:,:-1],v[1:,1:]
 return np.concatenate([np.stack([a,b,c],axis=2).reshape(-1,3,3),np.stack([b,d,c],axis=2).reshape(-1,3,3)])
def rect(id):
 x,z=id%NX,id//NX;ox,oz=ORIGIN+np.array([x,z])*500
 return box(ox,oz,xx[(x+1)*SIDE],zz[(z+1)*SIDE])
def touched(p):
 if p.is_empty:return set()
 a,b,c,d=p.bounds;out=set()
 for x in range(max(0,math.floor((a-ORIGIN[0]-.002)/500)),min(NX,int(math.floor((c-ORIGIN[0]+.002)/500))+1)):
  for z in range(max(0,math.floor((b-ORIGIN[1]-.002)/500)),min(NZ,int(math.floor((d-ORIGIN[1]+.002)/500))+1)):
   i=z*NX+x
   if rect(i).buffer(.002).intersects(p):out.add(i)
 return out
def graph(path):
 assert sha(path)==GRAPH_SHA
 b=Path(path).read_bytes()
 m,v,nx,nz,n,ne,nr,payload=struct.unpack_from('<4s7I',b)
 assert (m,v,nx,nz,n)==(b'T5G1',1,NX,NZ,N)
 ed={}
 for i in range(N):
  off,sz,rawsz,nedges,res=struct.unpack_from('<Q4I',b,32+24*i)
  if not sz:continue
  raw=gzip.decompress(b[off:off+sz]);assert len(raw)==rawsz
  d=json.loads(raw)
  for e in d['edge_records']:
   assert e['id'] not in ed;ed[e['id']]=e
 assert len(ed)==ne
 mo,ms,mr=struct.unpack_from('<QII',b,len(b)-16)
 raw=gzip.decompress(b[mo:mo+ms]);assert len(raw)==mr
 meta=json.loads(raw)
 return ed,meta
def components(polys,ix):
 for _ in range(3):
  ty=S.get_type_id(polys);keep=(ty==3)&(S.area(polys)>1e-10);rem=(ty==6)|(ty==7)
  if not rem.any():return polys[keep],ix[keep]
  p,j=S.get_parts(polys[rem],return_index=True);keepidx=ix[rem][j]
  polys=np.r_[polys[keep],p];ix=np.r_[ix[keep],keepidx]
 return polys[S.get_type_id(polys)==3],ix[S.get_type_id(polys)==3]
def mesh_region(p,tri3):
 if p.is_empty or not len(tri3):return np.empty((0,3,3),float),0.,0.
 xy=tri3[:,:,[0,2]];tri=S.polygons(xy);ids=np.flatnonzero(S.intersects(tri,p)&(S.area(tri)>1e-10))
 if not len(ids):return np.empty((0,3,3),float),0.,0.
 inter=S.intersection(tri[ids],p);polys,mapping=components(inter,ids)
 if not len(polys):return np.empty((0,3,3),float),0.,0.
 wanted=float(np.sum(S.area(polys)));cds=S.constrained_delaunay_triangles(polys)
 vv,at=S.get_parts(cds,return_index=True);keep=(S.get_type_id(vv)==3)&(S.area(vv)>1e-10)
 vv,at=vv[keep],at[keep];owner=mapping[at];coord,ind=S.get_coordinates(vv,return_index=True)
 assert np.all(np.bincount(ind,minlength=len(vv))==4)
 xz=coord.reshape(-1,4,2)[:,:3];tri3=tri3[owner];a=tri3[:,0][:,[0,2]];u=tri3[:,1][:,[0,2]]-a;v=tri3[:,2][:,[0,2]]-a;w=xz-a[:,None,:]
 den=u[:,0]*v[:,1]-u[:,1]*v[:,0];alpha=(w[:,:,0]*v[:,None,1]-w[:,:,1]*v[:,None,0])/den[:,None];beta=(u[:,None,0]*w[:,:,1]-u[:,None,1]*w[:,:,0])/den[:,None]
 yy=tri3[:,0,1][:,None]+alpha*(tri3[:,1,1]-tri3[:,0,1])[:,None]+beta*(tri3[:,2,1]-tri3[:,0,1])[:,None]
 out=np.stack([xz[:,:,0],yy+.018,xz[:,:,1]],axis=2);assert np.isfinite(out).all()
 area=float(np.sum(S.area(vv)));assert abs(area-wanted)<=max(.02,wanted*1e-6)
 return out,wanted,area
def encode_mesh(f,x,z):
 if not len(f):return struct.pack('<II',0,0),0,0
 p=f.copy();p[:,:,0]-=x;p[:,:,2]-=z;p=p.astype('<f4').reshape(-1,3);v,iv=np.unique(p,axis=0,return_inverse=True)
 ids=iv.reshape(-1,3);a=v[ids[:,1]]-v[ids[:,0]];b=v[ids[:,2]]-v[ids[:,0]]
 cross=np.cross(a,b);keep=abs(cross[:,1])>2e-8;ids=ids[keep];sw=cross[keep,1]>0;ids[sw]=ids[sw][:,[0,2,1]]
 used,remap=np.unique(ids,return_inverse=True);v=v[used];ids=remap.reshape(-1,3).astype('<i4')
 return struct.pack('<II',len(v),ids.size)+v.tobytes()+ids.tobytes(),int(len(ids)),len(v)
def group_bytes(raw):
 m,v,ng,res=struct.unpack_from('<4s3I',raw);assert(m,v,ng,res)==(b'T5M1',1,5,0)
 pos=16;out=[]
 for i in range(5):
  start=pos;nv,ni=struct.unpack_from('<II',raw,pos);pos+=8+nv*12+ni*4
  out.append((raw[start:pos],ni//3,nv))
 assert pos==len(raw)
 return out
def main():
 a=argparse.ArgumentParser()
 a.add_argument('--base-pack',type=Path,default=G/'TomskRoads.t5r')
 a.add_argument('--graph',type=Path,default=G/'TomskRoadGraph.t5g')
 a.add_argument('--corrections',type=Path,default=D/'building-corrections.json')
 a.add_argument('--passages',type=Path,default=D/'mapped-passage-qa.json')
 a.add_argument('--out',type=Path,default=STAGE)
 o=a.parse_args();o.out.mkdir(parents=True,exist_ok=True)
 assert sha(o.base_pack)==BASE_SHA
 source=js(o.corrections);actions={r['osm_id']:r for r in source['corrections']}
 level={r['edge_id']:r for r in source['road_source_level_corrections']}
 ps=js(o.passages)['passages'];ed,meta=graph(o.graph)
 review=[];affected=set();B=[]
 for group in gzj(ROOT/'docs/tomsk-t4/buildings-attributes.json.gz')['tiles'].values():
  for r in group:
   c=actions.get(r[0])
   for lo,top,rr in r[-1]:
    p=poly(rr)
    if c:
     affected|=touched(p)
     mode=c['action']
     if mode=='quarantine_above_ground':continue
     if mode=='open_roof_surface_only':
      review.append(p);continue
     if mode in ('split_spans_unresolved','remove_documented_demolished_span'):
      span=union_rings(c['span_polygon_xz'])
      if mode=='split_spans_unresolved':review.append(p.intersection(span))
      p=p.difference(span)
    if not p.is_empty and p.area>1e-8:B.append(p)
 B=np.asarray(B,dtype=object);bt=S.STRtree(B)
 RV=np.asarray([p for p in review if not p.is_empty and p.area>1e-8],dtype=object);rvt=S.STRtree(RV)
 roadp=[];roadgrp=[]
 def add(p,group):
  if not p.is_empty and p.area>1e-9:roadp.append(p);roadgrp.append(group)
 for i,e in sorted(ed.items()):
  k=e['classification'];st=e['handoff_state'];ln=LineString(e['geometry_xz'])
  if k['kind']=='inactive' or k['structure']=='area_not_line':continue
  if i in level:
   affected|=touched(ln.buffer(k['width_candidate_m']/2+3.0))
  if k['structure']!='at_grade' or i in level:
   for q in (Point(ln.coords[0]),Point(ln.coords[-1])):add(q.buffer(2.,quad_segs=5).difference(q.buffer(1.05,quad_segs=5)),3)
   continue
  group=0 if k['kind']=='motor' else 1
  if st!='provisional_clean_skin_only':group=2
  add(ln.buffer(k['width_candidate_m']/2,quad_segs=4,cap_style='round',join_style='round'),group)
 for ar in meta['highway_areas']['areas']:add(S.from_geojson(json.dumps(ar['local_geometry'])),2)
 aperture=[]
 for p in ps:
  assert p['centerline_policy_pass'] and p['interior_width_80_percent_policy_pass'] and not p['errors']
  g=S.from_geojson(json.dumps(p['candidate_narrow_skin_geojson_xz']))
  aperture.append(g);affected|=touched(g);add(g,2)
 AP=np.asarray(aperture,dtype=object);apt=S.STRtree(AP)
 RP=np.asarray(roadp,dtype=object);RG=np.asarray(roadgrp);rt=S.STRtree(RP)
 # Retain exact existing provisional Aptekarsky deck payload if its tile is
 # selected. Original dry faces are clipped OUT of the deck footprint, which
 # is the same support as the T5 patch outside the cut.
 btxt=(G/'TomskBridgeData.tres').read_text('utf8');deck=fverts(btxt,'deck').reshape(-1,3,3)
 deckmask=unary_union(S.polygons(deck[:,:,[0,2]]));bridge_ids=set(map(int,arr(btxt,'tile_ids')))
 old=o.base_pack.read_bytes();m,v,nx,nz,n,ng,ds,start=struct.unpack_from('<4s7I',old)
 assert (m,v,nx,nz,n,ng,ds)==(b'T5R1',1,NX,NZ,N,5,24)
 desc=[struct.unpack_from('<Q4I',old,32+24*i) for i in range(N)]
 outdesc=[];chunks=[];pos=start;reports=[];owners=[]
 print('T6 road affected sectors',len(affected),'bridge selected',bool(affected&bridge_ids),flush=True)
 for id,d in enumerate(desc):
  if id not in affected:
   if not d[0]:outdesc.append(struct.pack('<Q4I',0,0,0,0,0));continue
   off,sz,rawsz,nt,nv=d;chunk=old[off:off+sz]
  else:
   x,z=id%NX,id//NX;ox,oz=ORIGIN+np.array([x,z])*500;cell=rect(id);h=rt.query(cell,predicate='intersects')
   block_ids=bt.query(cell,predicate='intersects');block=unary_union(B[block_ids]) if len(block_ids) else Polygon()
   aa=apt.query(cell,predicate='intersects')
   if len(aa):block=block.difference(unary_union(AP[aa])) # independently checked narrow apertures
   if id in bridge_ids:block=block.union(deckmask)
   rv=rvt.query(cell,predicate='intersects');rz=unary_union(RV[rv]) if len(rv) else Polygon()
   used=Polygon();parts={};f=faces(id)
   for group in (2,0,1,3):
    ii=h[RG[h]==group]
    pp=unary_union(RP[ii]).intersection(cell) if len(ii) else Polygon()
    if group==2 and not rz.is_empty:
     clean_idx=h[np.isin(RG[h],[0,1])]
     if len(clean_idx):pp=pp.union(unary_union(RP[clean_idx]).intersection(cell).intersection(rz))
    elif group in (0,1) and not rz.is_empty:pp=pp.difference(rz)
    pp=pp.difference(block).difference(used)
    if not pp.is_valid:pp=S.make_valid(pp)
    if pp.is_empty:continue
    parts[group]=pp;used=used.union(pp)
   groups=[];nt=0;nv=0;areas=[]
   for group in range(4):
    if group not in parts:payload,ntri,nvert=struct.pack('<II',0,0),0,0;want=ar=0.
    else:mesh,want,ar=mesh_region(parts[group],f);payload,ntri,nvert=encode_mesh(mesh,ox,oz)
    groups.append(payload);nt+=ntri;nv+=nvert;areas.append([ntri,nvert,want,ar])
   if id in bridge_ids:
    oldraw=gzip.decompress(old[d[0]:d[0]+d[1]])
    payload,ntri,nvert=group_bytes(oldraw)[4]
   else:payload,ntri,nvert=struct.pack('<II',0,0),0,0
   groups.append(payload);nt+=ntri;nv+=nvert;areas.append([ntri,nvert,0.,0.])
   if not nt:
    outdesc.append(struct.pack('<Q4I',0,0,0,0,0));reports.append({'sector':id,'before_triangles':d[3],'after_triangles':0});continue
   raw=struct.pack('<4sIII',b'T5M1',1,5,0)+b''.join(groups);rawsz=len(raw);chunk=gzip.compress(raw,compresslevel=5,mtime=0)
   reports.append({'sector':id,'before_triangles':d[3],'after_triangles':nt,'groups':areas,'mask_overlap_m2':float(used.intersection(block).area),'bridge_payload_preserved':id in bridge_ids})
   if len(reports)%8==0:print('rebaked',len(reports),'/',len(affected),flush=True)
  outdesc.append(struct.pack('<Q4I',pos,len(chunk),rawsz,nt,nv));chunks.append(chunk);pos+=len(chunk)
  owners.append({'id':id,'triangles':nt,'vertices':nv,'payload_sha256':hashlib.sha256(chunk).hexdigest(),'changed':id in affected})
 header=struct.pack('<4s7I',b'T5R1',1,NX,NZ,N,5,24,start);p=o.out/'TomskRoads.t5r';p.write_bytes(header+b''.join(outdesc)+b''.join(chunks))
 report={'baseline_pack_sha256':BASE_SHA,'new_pack_sha256':sha(p),'source_graph_sha256':GRAPH_SHA,'corrections_sha256':sha(o.corrections),'passage_qa_sha256':sha(o.passages),'affected_sectors':sorted(affected),'owner_sectors':len(owners),'unchanged_payload_count':sum(not x['changed'] for x in owners),'triangles':sum(x['triangles'] for x in owners),'vertices':sum(x['vertices'] for x in owners),'six_nonzero_level_edges':sorted(level),'mapped_passage_count':len(ps),'changed_sectors':reports,'owners':owners,'policy':'Removed false aboveground building masks only as source-evidenced. Open canopy/unresolved central elevated span overlap road skin is review group2, no clearance or routing claim. Explicit nonzero level only endpoint markers. Narrow passage QA skin over existing terrain. Existing Aptekarsky patch/deck unaffected. No added ground collider.'}
 jwrite(o.out/'road-patch-validation.json',report);print(json.dumps({k:v for k,v in report.items() if not isinstance(v,(list,dict))},indent=2))
if __name__=='__main__':main()
