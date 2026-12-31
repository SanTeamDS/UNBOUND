"""T5-specific one-collider dry/bridge handoff. Applies one agent-verified candidate only; preserves original T3 resource."""
from pathlib import Path
import sys,math,json,gzip,struct,hashlib,base64,re,zlib
import numpy as np
import shapely as S
from shapely.geometry import Polygon,LineString,Point,box
from shapely.ops import unary_union
ROOT=Path(__file__).resolve().parents[1]
for p in ('build/tomsk_py','build/tomsk_t2/py'):sys.path.insert(0,str(ROOT/p))
import tomsk_refine as rev
OUT=ROOT/'build/tomsk_t5_integration';G=ROOT/'godot/game/world/tomsk'
NX,NZ,SIDE=40,43,32;N=NX*NZ;SIZE=np.array(rev.dem.SIZE);ORIGIN=-SIZE/2;GROUPS=5
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def jsonp(p):return json.loads(p.read_text('utf-8-sig'))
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
def polys(g):
 if g.geom_type=='Polygon' and g.area>1e-10:yield g
 elif g.geom_type in ('MultiPolygon','GeometryCollection'):
  for q in g.geoms:yield from polys(q)
def lines(g):
 if g.geom_type=='LineString' and g.length>1e-7:yield g
 elif g.geom_type in ('MultiLineString','GeometryCollection'):
  for q in g.geoms:yield from lines(q)
def interp(f,p):
 a=f[0,[0,2]];u=f[1,[0,2]]-a;v=f[2,[0,2]]-a;w=p-a
 den=u[0]*v[1]-u[1]*v[0]
 if abs(den)<1e-12:raise RuntimeError('degenerate original surface')
 s=(w[...,0]*v[1]-w[...,1]*v[0])/den;t=(u[0]*w[...,1]-u[1]*w[...,0])/den
 return f[0,1]+s*(f[1,1]-f[0,1])+t*(f[2,1]-f[0,1])
def triangles_for(poly,f):
 out=[]
 for p in polys(poly):
  d=S.constrained_delaunay_triangles(p)
  for t in d.geoms:
   if t.area<=1e-10:continue
   xz=np.asarray(t.exterior.coords[:3]);y=interp(f,xz)
   v=np.c_[xz[:,0],y,xz[:,1]]
   if np.cross(v[1]-v[0],v[2]-v[0])[1]>0:v=v[[0,2,1]]
   out.append(v)
 return out
def orient(f):
 if np.cross(f[1]-f[0],f[2]-f[0])[1]>0:return f[[0,2,1]]
 return f
def rect(id):
 i,j=id%NX,id//NX;ox,oz=ORIGIN+np.array([i,j])*500
 return box(ox,oz,xx[(i+1)*SIDE],zz[(j+1)*SIDE])
def tile_ids(poly):
 a,b,c,d=poly.bounds
 for z in range(max(0,math.floor((b-ORIGIN[1])/500)),min(NZ,math.floor((d-ORIGIN[1])/500)+1)):
  for x in range(max(0,math.floor((a-ORIGIN[0])/500)),min(NX,math.floor((c-ORIGIN[0])/500)+1)):
   i=z*NX+x
   if poly.intersects(rect(i)):yield i
def pack_group(f,x,z):
 if not len(f):return b'',0,0
 p=np.asarray(f,float).copy();p[:,:,0]-=x;p[:,:,2]-=z
 p=np.asarray(p,dtype='<f4').reshape(-1,3)
 v,idx=np.unique(p,axis=0,return_inverse=True);ii=idx.reshape(-1,3)
 cross=np.cross(v[ii[:,1]]-v[ii[:,0]],v[ii[:,2]]-v[ii[:,0]])
 keep=(abs(cross[:,1])>2e-8)
 ii=ii[keep];sw=cross[keep,1]>0;ii[sw]=ii[sw][:,[0,2,1]]
 used,ii_remap=np.unique(ii,return_inverse=True);v=v[used];ii=ii_remap.reshape(-1,3).astype('<i4')
 return struct.pack('<II',len(v),ii.size)+v.tobytes()+ii.tobytes(),len(ii),len(v)
def resource_pack(patch,deck,keys,source_meta,out):
 p_off=[0];d_off=[0];pv=[];dv=[]
 for i in keys:
  a=np.asarray(patch[i],dtype='<f4').reshape(-1,3);b=np.asarray(deck[i],dtype='<f4').reshape(-1,3)
  pv.append(a);dv.append(b);p_off.append(p_off[-1]+len(a));d_off.append(d_off[-1]+len(b))
 a=np.concatenate(pv) if pv else np.empty((0,3),dtype='<f4')
 b=np.concatenate(dv) if dv else np.empty((0,3),dtype='<f4')
 b64=lambda a:base64.b64encode(zlib.compress(np.asarray(a,dtype='<f4').tobytes(),9)).decode('ascii')
 ints=lambda a:', '.join(map(str,a))
 text='[gd_resource type="Resource" load_steps=2 format=3]\n\n[ext_resource type="Script" path="res://game/world/tomsk/BridgeData.gd" id="1"]\n\n[resource]\nscript = ExtResource("1")\n'
 text+=f'tile_ids = PackedInt32Array({ints(keys)})\npatch_offsets = PackedInt32Array({ints(p_off)})\ndeck_offsets = PackedInt32Array({ints(d_off)})\npatch_compressed = PackedByteArray("{b64(a)}")\ndeck_compressed = PackedByteArray("{b64(b)}")\n'
 # Metadata lives in documented source JSON, not required for physics.
 out.write_text(text,'utf8')
 return {'patch_vertices':len(a),'deck_vertices':len(b),'sha256':sha(out)}
def prep_candidate(c):
 # c is already explicitly gate-approved by independent candidate report. Require finite nondegenerate XY deck.
 d=np.array(c['triangles_world_xyz'],dtype=float).reshape(-1,3,3)
 assert len(d) and np.isfinite(d).all()
 d=np.array([orient(f) for f in d])
 p=S.polygons(d[:,:,[0,2]])
 assert np.all(S.area(p)>1e-8)
 fp=unary_union(p)
 assert fp.is_valid and fp.geom_type=='Polygon'
 area=sum(S.area(p));assert abs(area-fp.area)<.002,(area,fp.area)
 return d,p,fp
def patch_geometry(c):
 d,dp,foot=prep_candidate(c);decktree=S.STRtree(dp)
 def deck_y(xz):
  hit=decktree.query(Point(*xz).buffer(.00001))
  for i in hit:
   if dp[i].buffer(.00001).covers(Point(*xz)):return float(interp(d[i],np.array(xz)))
  raise RuntimeError(('deck boundary unsupported',xz))
 patch={};deck={};reports=[]
 for id in sorted(tile_ids(foot)):
  cell=rect(id);mask=foot.intersection(cell)
  if mask.area<1e-9:continue
  # Exact bridge triangle clipped to sector edge, no gaps from ownership.
  dd=[]
  for i in decktree.query(cell,predicate='intersects'):dd.extend(triangles_for(dp[i].intersection(cell),d[i]))
  deck[id]=np.array(dd).reshape(-1,3,3)
  tri=faces(id);dry_orig=0.;dry_removed=0.;dry_remain=0.;retained=[];skirts=[];max_side=0.;min_side=1e9
  for f in tri:
   p=Polygon(f[:,[0,2]])
   if p.area<=1e-10:continue
   dry_orig+=p.area
   if not p.intersects(mask):
    retained.append(f);dry_remain+=p.area;continue
   inter=p.intersection(mask);rem=p.difference(mask)
   dry_removed+=inter.area;dry_remain+=rem.area
   retained.extend(triangles_for(rem,f))
   # Dry-side retaining strip: only actual footprint boundary, not artificial sector split.
   side=p.intersection(foot.boundary)
   if inter.area<=1e-9:continue
   for ln in lines(side):
    coords=np.array(ln.coords)
    for a,b in zip(coords[:-1],coords[1:]):
     if np.linalg.norm(b-a)<=1e-6:continue
     ya,yb=interp(f,a),interp(f,b);aa,bb=deck_y(a),deck_y(b)
     va=aa-ya;vb=bb-yb
     max_side=max(max_side,abs(va),abs(vb));min_side=min(min_side,va,vb)
     if max(abs(va),abs(vb))>.002:
      a0=np.array([a[0],ya,a[1]]);a1=np.array([a[0],aa,a[1]]);b0=np.array([b[0],yb,b[1]]);b1=np.array([b[0],bb,b[1]])
      for s in (np.array([a0,b0,a1]),np.array([b0,b1,a1])):
       if np.linalg.norm(np.cross(s[1]-s[0],s[2]-s[0]))>1e-9:skirts.append(s)
  assert abs(dry_orig-dry_removed-dry_remain)<.005
  allf=np.concatenate([np.asarray(retained).reshape(-1,3,3),deck[id],np.array(skirts).reshape(-1,3,3)])
  patch[id]=allf
  reports.append({'id':id,'dry_original_area':dry_orig,'dry_removed_area':dry_removed,'dry_retained_area':dry_remain,'deck_area':float(mask.area),'deck_triangles':len(deck[id]),'side_skirt_triangles':len(skirts),'dry_deck_side_delta_max_m':max_side,'dry_deck_side_min_signed_m':None if min_side==1e9 else min_side})
 return patch,deck,foot,reports
def patch_agent_verified(c):
 v=c['validation']
 assert c['status']=='PROVISIONAL_GAME_ENGINEERING_REQUIRES_JOLT_GATE'
 assert v['source_hashes']['T3']==sha(t3) and v['source_hashes']['T2']==sha(t2) and v['source_hashes']['boundary']==sha(bd)
 assert v['source_hashes']['buildings']==sha(ROOT/'docs/tomsk-t4/buildings-attributes.json.gz')
 assert v['min_clearance_underside_to_rendered_T3_water_m']>=.6 and v['min_clearance_underside_to_T3_bank_m']>=.2
 assert v['long_grade_max_pct']<8. and v['cross_grade_max_pct']<4. and v['dry_end_contact_error_max_m']<.03
 assert v['building_overlap_m2']<.003 and v['nonconnected_road_overlap_m2']<.003
 d,dp,foot=prep_candidate(c);patch={};deck={};reports=[]
 sides=np.asarray(c.get('vertical_skin_side_retaining_triangles_world_xyz',[]),float).reshape(-1,3,3)
 for e in c['sectors']:
  p=ROOT/e['path'];assert sha(p)==e['sha256']
  z=json.loads(gzip.decompress(p.read_bytes()));id=e['id'];assert id==z['id']
  dd=np.asarray(z['deck_triangles_world_xyz'],float).reshape(-1,3,3);rr=np.asarray(z['dry_triangles_world_xyz'],float).reshape(-1,3,3)
  assert len(faces(id))==e['original_dry_triangles'] and len(dd)==e['deck_triangles'] and len(rr)==e['replacement_dry_triangles']
  pp=unary_union(S.polygons(dd[:,:,[0,2]]));ro=unary_union(S.polygons(rr[:,:,[0,2]]))
  assert pp.intersection(ro).area<.003
  assert abs(pp.area-e['deck_area_m2'])<.003
  assert abs(ro.area-e['new_dry_area_m2'])<.003
  rc=rect(id);sel=[]
  for f in sides:
   xy=np.asarray(f)[:,[0,2]]
   if rc.buffer(1e-5).covers(Point(*xy.mean(axis=0))):
    assert all(rc.buffer(.001).covers(Point(*q)) for q in xy);sel.append(f)
  deck[id]=np.array([orient(f) for f in dd])
  patch[id]=np.concatenate([rr,deck[id],np.array(sel).reshape(-1,3,3)])
  reports.append({**e,'dry_deck_actual_overlap_m2':float(pp.intersection(ro).area),'side_skirt_triangles':len(sel),'deck_area_m2':float(pp.area),'dry_retained_union_area_m2':float(ro.area)})
 return patch,deck,foot,reports
def decode_groups(raw):
 assert struct.unpack_from('<4sIII',raw)==(b'T5M1',1,5,0);at=16;out=[]
 for i in range(GROUPS):
  nv,ni=struct.unpack_from('<II',raw,at);at+=8
  xyz=np.frombuffer(raw,'<f4',count=nv*3,offset=at).reshape(-1,3).astype(float);at+=nv*12
  idx=np.frombuffer(raw,'<i4',count=ni,offset=at).reshape(-1,3);at+=ni*4
  out.append(xyz[idx])
 assert at==len(raw)
 return out
def rewrite_visual_pack(base,out,deck,foot):
 old=base.read_bytes();hdr=struct.unpack_from('<4s7I',old);assert hdr==(b'T5R1',1,NX,NZ,N,GROUPS,24,32+24*N)
 pos=hdr[-1];desc=[];chunks=[];removed=0;changed=0;count=0;tot=0;grp_counts=[0]*5
 for id in range(N):
  offset,size,rawsize,nt,nv=struct.unpack_from('<Q4I',old,32+24*id)
  origin=ORIGIN+np.array([id%NX,id//NX])*500;ox,oz=origin
  if not size and id not in deck:desc.append(struct.pack('<Q4I',0,0,0,0,0));continue
  groups=decode_groups(gzip.decompress(old[offset:offset+size])) if size else [np.empty((0,3,3),float) for _ in range(GROUPS)]
  # Always re-encode only when a sector contains degenerate plan triangles or bridge.
  has_thin=False
  for g in groups:
   if len(g):
    cross=np.cross(g[:,1]-g[:,0],g[:,2]-g[:,0]);has_thin=has_thin or bool((abs(cross[:,1])<=2e-8).any())
  if not has_thin and id not in deck:
   desc.append(struct.pack('<Q4I',pos,size,rawsize,nt,nv));chunks.append(old[offset:offset+size]);pos+=size;count+=1;tot+=nt;grp_counts=np.array(grp_counts)+np.array([len(g) for g in groups]);continue
  changed+=1;encoded=[];tc=0;vc=0
  for gi,g in enumerate(groups):
   if len(g):g[:,:,0]+=ox;g[:,:,2]+=oz
   if gi==4 and id in deck:
    g=deck[id].copy();g[:,:,1]+=.018
   elif id in deck and len(g):
    rem=[]
    for f in g:
     p=Polygon(f[:,[0,2]])
     if p.area<=1e-10:continue
     if p.intersects(foot):rem.extend(triangles_for(p.difference(foot),f))
     else:rem.append(f)
    g=np.array(rem).reshape(-1,3,3)
   if not len(g):b,ct,vv=struct.pack('<II',0,0),0,0
   else:b,ct,vv=pack_group(g,ox,oz)
   encoded.append(b);tc+=ct;vc+=vv;grp_counts[gi]+=ct
  if tc==0:desc.append(struct.pack('<Q4I',0,0,0,0,0));continue
  data=struct.pack('<4sIII',b'T5M1',1,GROUPS,0)+b''.join(encoded);b=gzip.compress(data,compresslevel=5,mtime=0)
  desc.append(struct.pack('<Q4I',pos,len(b),len(data),tc,vc));chunks.append(b);pos+=len(b);count+=1;tot+=tc
  if id not in deck:removed+=nt-tc
 out.write_bytes(old[:32]+b''.join(desc)+b''.join(chunks))
 return {'new_sha256':sha(out),'new_bytes':out.stat().st_size,'sectors':count,'triangles':tot,'group_triangles':list(map(int,grp_counts)),'changed_sectors':changed,'thin_triangles_removed_outside_bridge':removed}
def main():
 import argparse
 q=argparse.ArgumentParser();q.add_argument('--candidate-file',type=Path);q.add_argument('--index',type=int,default=0);q.add_argument('--no-bridge',action='store_true');args=q.parse_args()
 if args.no_bridge:
  patch,deck,foot,rep={},{},Polygon(),[];c=None
 else:
  if not args.candidate_file:raise RuntimeError('explicit gate-approved candidate input required')
  b=jsonp(args.candidate_file)
  c=b['candidates'][args.index] if 'candidates' in b else b
  assert c['triangles_world_xyz'],'empty candidate'
  patch,deck,foot,rep=patch_agent_verified(c) if c.get("sectors") else patch_geometry(c)
 keys=sorted(patch)
 res=resource_pack(patch,deck,keys,c,OUT/'TomskBridgeData.tres')
 report=rewrite_visual_pack(OUT/'TomskRoads.t5r',OUT/'TomskRoads.final.t5r',deck,foot)
 info={'candidate_file':str(args.candidate_file),'accepted_candidate':None if c is None else {k:v for k,v in c.items() if k not in ('triangles_world_xyz','sections','collision_triangles_world_xyz')},
       'source_t3_sha256':sha(t3),'source_base_pack_sha256':sha(OUT/'TomskRoads.t5r'),'resource':res,'pack':report,'patch_qa':rep,
       'note':'T5 patch owns exact clipped original dry geometry + provisional deck + dry-side retaining faces, one terrain collider. Historical T3 unchanged. Skin offset 0.018m from actual deck. No bridge deck claimed survey.'}
 jwrite(OUT/'final-pack-validation.json',info);print(json.dumps(info,ensure_ascii=False,indent=2)[:5000],flush=True)
if __name__=='__main__':main()
