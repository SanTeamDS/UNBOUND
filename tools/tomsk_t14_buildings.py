"""T14 building detail sidecar. Reads only frozen T12/T7 and tagged city sources.
Usage: python -B tools/tomsk_t14_buildings.py bake | verify | qa | gpu | install <isolated_project>
"""
from pathlib import Path
import math,sys,struct,gzip,json,zlib,hashlib,collections,shutil,subprocess,argparse,os
import tomsk_t12_buildings as t12
import numpy as np
import shapely as S
from shapely.geometry import Polygon
from shapely.geometry.polygon import orient
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
from scipy.spatial import cKDTree
ROOT=t12.ROOT;T=ROOT/'tools';D=ROOT/'docs/tomsk-t14-buildings';B=ROOT/'build/tomsk_t14_buildings'
BASE=ROOT/'build/tomsk_t10_t13_integrated/project';RES=t12.RES;PACK=t12.PACK;F12=t12.SIDE;SIDE='TomskT14BuildingDetail.t14b'
HDR=88;DS=20;N=1720
known3={'w1036613924','w1006895214','w111314824'}
save=t12.save;js=t12.js;jwrite=t12.jwrite;sha=t12.sha;gzj=t12.gzj
def metadata(a):
 d=hashlib.sha256(a['id'].encode()).digest();k=a['type'];series=a['tags'].get('building:architecture:series','')
 # No claim of a facade design from building series alone.
 var=d[0]%5
 return np.array([var,0,d[1],(1 if series else 0) | (2 if k in t12.apt and a['height']>=8.0 else 0) | (4 if a['tags'].get('building:material')=='wood' else 0)],np.uint8)
def attrs12(data,id,nv):
 off,size,n,crc=struct.unpack_from('<4I',data,56+id*16);assert n==nv;raw=zlib.decompress(data[off:off+size]);assert zlib.crc32(raw)==crc
 return np.frombuffer(raw[:n*8],'<f4').reshape(n,2),np.frombuffer(raw[n*8:],np.uint8).reshape(n,4)
def owners(rows,pts,tri,nn):
 ps=[];idx=[];bounds=[]
 for i,r in enumerate(rows):
  for sl in r[-1]:ps.append(Polygon(sl[2][0],sl[2][1:]));idx.append(i);bounds.append(sl[:2])
 bounds=np.array(bounds);idx=np.array(idx);tree=S.STRtree(ps);tc=pts[tri].mean(axis=1);tn=nn[tri[:,0],1]
 face,sl=tree.query(S.points(tc[:,[0,2]]),predicate='dwithin',distance=.002);cy=tc[face,1];ny=tn[face];bot=bounds[sl,0];top=bounds[sl,1]
 ok=(cy>=bot-.002)&(cy<=top+.002)&((abs(ny)<.001)|((ny>.999)&(abs(top-cy)<.003))|((ny<-.999)&(abs(bot-cy)<.003))|((ny>.001)&(ny<=.999)))
 f=face[ok];ows=idx[sl[ok]];lo=np.full(len(tri),len(rows),int);hi=np.full(len(tri),-1,int);np.minimum.at(lo,f,ows);np.maximum.at(hi,f,ows);fo=np.where(lo==hi,lo,-1)
 vl=np.full(len(pts),len(rows),int);vh=np.full(len(pts),-2,int)
 for k in range(3):np.minimum.at(vl,tri[:,k],fo);np.maximum.at(vh,tri[:,k],fo)
 vo=np.where(vl==vh,vl,-1)
 while True:
  w=vo[tri];bad=np.any(w!=w[:,0:1],axis=1)
  if not np.any(bad):break
  vo[tri[bad].ravel()]=-1
 return vo,vo[tri[:,0]],ps,idx
def path_index():
 src=ROOT/'build/tomsk_t7_city_walk';er=gzj(src/'city-walk-edge-report.json.gz')
 z=np.load(src/'city-walk-probes.npz');eo=z['edge_offsets'];ei=z['edge_ids'];idx=(eo[:-1]+eo[1:])//2
 ok={e['edge'] for e in er if e['physical_probe_pass'] and e.get('policy_strict')}
 # Existing verified centre samples only. No path is inferred from a decorative door.
 inc=np.isin(ei,list(ok));valid=idx[inc];pts=z['xz'][valid];return cKDTree(pts)
def role(a,sty):
 if a['part'] or a['min_height']>.4:return 0
 if a['type'] in t12.house:return 1
 if a['type'] in t12.apt:return 2
 if a['type'] in ('retail','commercial','supermarket','kiosk'):return 3
 if a['type'] in t12.civic:return 4
 if a['type'] in t12.ind:return 5
 if a['type'] in t12.util:return 5
 return 0
def front_score(pt,n,length,access):
 # Only set one primary ground-oriented facade, based on existing nearby paths.
 # This never claims a mapped entrance position or adds a usable doorway.
 dist,i=access.query(pt+n*3.)
 near=access.data[int(i)];v=near-pt;d=np.linalg.norm(v)
 if d<2 or d>55 or float(v@n)/d<.28:return None
 return min(length,32)*.6-d+9*float(v@n)/d
def roof_tag(a):
 tags=a['tags'];shape=tags.get('roof:shape','')
 if shape not in ('hipped','gabled','pyramidal','skillion'):return None
 try:rh=float(tags['roof:height'])
 except (TypeError,KeyError,ValueError):return None
 return shape,rh
def roof_check(a,r,all_tree,all_ids):
 rt=roof_tag(a)
 if not rt:return None,'missing shape or explicit roof height'
 shape,rh=rt
 if r[0] in known3:return None,'preserve existing T7 roof geometry'
 if a['part'] or len(r[-1])!=1 or a['source']!='osm_height' or a['min_height']>.4:return None,'part/multi-slab/height provenance'
 sl=r[-1][0];bot,top=sl[:2];g=orient(Polygon(sl[2][0],sl[2][1:]),sign=1)
 if (len(sl)>4 and sl[4]!='solid') or len(g.interiors) or len(g.exterior.coords)!=5 or g.area<14 or not (.55<=rh<=6.5 and rh<a['height']*.57 and top-rh-a['ground_ref']>=2.40) or abs(top-(a['ground_ref']+float(a['explicit_height'])))>.012:return None,'outline/eave/height not qualified'
 q=np.asarray(g.exterior.coords)[:-1];dd=np.roll(q,-1,axis=0)-q;ls=np.linalg.norm(dd,axis=1)
 if min(ls)<2.4 or max(abs(np.sum(dd*np.roll(dd,-1,axis=0),axis=1)/(ls*np.roll(ls,-1))))>.10 or max(ls)/min(ls)>4.8 or rh/min(ls)>1.1:return None,'not near-rectangle or extreme slope'
 for ix in all_tree.query(g,predicate='dwithin',distance=.08):
  if all_ids[ix]!=r[0] and g.distance(all_tree.geometries[ix])<.08:return None,'adjacent or overlapping footprint'
 k=int(np.argmax(ls))
 if shape=='gabled' and a['tags'].get('roof:orientation')=='across':k=(k+1)%4
 q=np.roll(q,-k,axis=0)
 slope=None;direction_basis='outline orientation (approximation)'
 if shape=='skillion':
  try:deg=float(a['tags']['roof:direction'])
  except (KeyError,ValueError,TypeError):return None,'skillion direction missing'
  # OSM direction is down-slope, clockwise from geographic north; Tomsk X east, +Z south.
  bearing=np.radians(deg);down=np.array([np.sin(bearing),-np.cos(bearing)]);axes=np.array([(q[1]-q[0])/np.linalg.norm(q[1]-q[0]),(q[3]-q[0])/np.linalg.norm(q[3]-q[0])])
  if max(abs(axes@down))<.975:return None,'skillion direction not aligned to outline'
  slope=q@down;slope=(slope.max()-slope)/(slope.max()-slope.min());direction_basis='explicit OSM roof:direction'
 elif shape=='gabled' and a['tags'].get('roof:orientation') in ('along','across'):direction_basis='explicit roof:orientation + outline'
 return (shape,rh,q,bot,top,slope,direction_basis),None
def exact_box(face_ids,pts,tri,n,roof):
 shape,rh,q,bot,top,_,_=roof
 f=tri[face_ids];ny=n[f[:,0],1];nf=int(np.sum(ny>.9));wf=int(np.sum(abs(ny)<.01))
 if nf!=2 or wf!=8 or np.any((ny<-.9)&(abs(pts[f[:,0],1]-bot)>.003)):return None
 fids=face_ids[ny>-.9];a=pts[tri[fids]].reshape(-1,3)
 if np.any(np.minimum(abs(a[:,1]-bot),abs(a[:,1]-top))>.003):return None
 if np.max(np.min(np.linalg.norm(a[:,None,[0,2]]-q[None,:,:],axis=-1),axis=1))>.003:return None
 return fids
def geometry(a,roof,access,origin):
 shape,rh,q,bot,top,slope,basis=roof
 st,rs,wall,rc,_,seed=t12.style(a)[0];eave=top-rh
 floor=None
 try:
  f=float(a['explicit_levels'])
  if f>=1 and 2.0<=(eave-a['ground_ref'])/f<=4.2:floor=f
 except (TypeError,ValueError):pass
 pitch=(eave-a['ground_ref'])/floor if floor else max(2.6,min(3.35,(eave-a['ground_ref'])/max(1,round((eave-a['ground_ref'])/3.0))))
 height=np.full(4,eave) if slope is None else eave+rh*slope
 bot4=np.c_[q[:,0],np.full(4,bot),q[:,1]];e=np.c_[q[:,0],height,q[:,1]]
 normal=[];length=[]
 for k in range(4):
  dd=q[(k+1)%4]-q[k];L=np.linalg.norm(dd);length.append(L);normal.append(np.array([dd[1],-dd[0]])/L)
 roles=role(a,st);scores=[front_score((q[k]+q[(k+1)%4])*.5,normal[k],length[k],access) if length[k]>=3 else None for k in range(4)]
 front=max((k for k in range(4) if scores[k] is not None),key=lambda k:scores[k],default=-1) if roles else -1
 pts=[];ns=[];uv=[];rgb=[];meta=[];mids=np.asarray(q).mean(0)
 def add(v,up,k=0,st_override=None):
  v=np.asarray(v,dtype='f8');n=np.cross(v[1]-v[0],v[2]-v[0]);L=np.linalg.norm(n);assert L>1e-5;n/=L
  if (up and n[1]<0) or (not up and n[[0,2]]@normal[k]<0):v=v[::-1];n=-n
  for x in v[::-1]:
   pts.append(x-[origin[0],0,origin[1]]);ns.append(n)
   if up:uv.append((x[[0,2]]-mids)/2.5);rgb.append(rc+[rs]);m=metadata(a);m[1]=0
   else:
    d=q[(k+1)%4]-q[k];u=(x[[0,2]]-q[k])@d/(length[k]**2)*max(1,round(length[k]/(4.8 if st==6 else 3.5 if st in (5,7,9,12) else 2.85)))
    uv.append([u,(x[1]-a['ground_ref'])/pitch]);rgb.append(wall+[st if st_override is None else st_override]);m=metadata(a);m[1]=roles if k==front and st_override is None else 0
   meta.append(m)
 for k in range(4):
  j=(k+1)%4;add([bot4[j],bot4[k],e[k]],False,k);add([bot4[j],e[k],e[j]],False,k)
 if shape=='pyramidal':
  apex=[mids[0],top,mids[1]]
  for k in range(4):add([e[k],e[(k+1)%4],apex],True)
 elif shape=='skillion':
  add([e[0],e[1],e[2]],True);add([e[0],e[2],e[3]],True)
 else:
  a0=(q[3]+q[0])*.5;a1=(q[1]+q[2])*.5
  if shape=='hipped':
   f=min(.46,(length[1]+length[3])/(2*(length[0]+length[2])));a0,a1=a0+(a1-a0)*f,a1-(a1-a0)*f
  r0=[a0[0],top,a0[1]];r1=[a1[0],top,a1[1]]
  add([e[0],e[1],r1],True);add([e[0],r1,r0],True);add([e[2],e[3],r0],True);add([e[2],r0,r1],True)
  if shape=='hipped':add([e[1],e[2],r1],True);add([e[3],e[0],r0],True)
  else:add([e[1],e[2],r1],False,1,11 if st==4 else 10 if st==3 else 0);add([e[3],e[0],r0],False,3,11 if st==4 else 10 if st==3 else 0)
 parts=[np.asarray(z,dtype=dt) for z,dt in zip((pts,ns,uv,rgb,meta),('<f4','<f4','<f4','u1','u1'))]
 assert abs(max(parts[0][:,1])-top)<.001 and np.isfinite(parts[0]).all() and np.isfinite(parts[1]).all()
 return parts,front
def bake():
 p=BASE/RES/PACK;geo=p.read_bytes();data=(BASE/RES/F12).read_bytes();rows,rec=t12.sources();access=path_index()
 ag=[];ai=[]
 for rr in rows.values():
  for r in rr:
   for s in r[-1]:ag.append(Polygon(s[2][0],s[2][1:]));ai.append(r[0])
 all_tree=S.STRtree(ag);header=hashlib.sha256(geo).digest()+hashlib.sha256(data).digest();buf=bytearray();des=[];stats=[];records=[];reject=collections.Counter();roof_records=[];vis=[];allroles=collections.Counter()
 for id in range(N):
  mesh=t12.geom(geo,id)
  if mesh is None:des.append(bytes(DS));continue
  pp,nn,tri,x,z=mesh;nv=len(pp);pts=pp.astype('f8');pts[:,0]+=x;pts[:,2]+=z;rr=rows[t12.__dict__.get('key',lambda j:'%02d-%02d'%(j%40,j//40))(id)];vo,fo,_,_=owners(rr,pts,tri,nn);uv,cols=attrs12(data,id,nv);meta=np.zeros((nv,4),np.uint8)
  perm=np.argsort(vo+1,kind='stable');off=np.r_[0,np.cumsum(np.bincount(vo+1,minlength=len(rr)+1))]
  wall=np.abs(nn[:,1])<.02;style=cols[:,3];eligible=wall&np.isin(style,[1,2,3,4,5,6,7,9,12]);wt=tri[np.all(eligible[tri],axis=1)];ei=np.r_[wt[:,0],wt[:,1]];ej=np.r_[wt[:,1],wt[:,2]]
  nc,cl=connected_components(coo_matrix((np.ones(len(ei),np.int8),(ei,ej)),shape=(nv,nv)),directed=False)
  parts=[];drop=[];new_count=0;sector_roofs=0;sector_front=0
  for i,r in enumerate(rr):
   a=rec[r[0]];vs=perm[off[i+1]:off[i+2]];meta[vs]=metadata(a);primary=0
   ww=vs[eligible[vs]];krole=role(a,0)
   if len(ww) and krole and len(r[-1])==1:
    best=None
    for g in np.unique(cl[ww]):
     ix=ww[cl[ww]==g]
     if len(ix)<4 or np.ptp(pp[ix,1])<2.1:continue
     xy=pts[ix][:,[0,2]];normal=nn[ix[0],[0,2]];length=np.ptp(xy@np.array([normal[1],-normal[0]]))
     if length<3.2 or np.min(nn[ix][:,[0,2]]@normal)<.999:continue
     score=front_score(xy.mean(0),normal,length,access)
     if score is not None and (best is None or score>best[0]):best=(score,ix)
    if best:
     meta[best[1],1]=krole;primary=krole
   accepted=None
   rt=roof_tag(a)
   if rt:
    roof,reason=roof_check(a,r,all_tree,ai)
    if roof:
     ids=np.flatnonzero(fo==i);selected=exact_box(ids,pts,tri,nn,roof)
     if selected is None:reason='ambiguous/non-box faces; retain T12'
     else:
      new,front=geometry(a,roof,access,(x,z));drop.extend(selected.tolist());parts.append(new);sector_roofs+=1;first=len(pp)+new_count;new_count+=len(new[0]);accepted=dict(source=r[0],owner=id,shape=roof[0],roof_height=roof[1],eave=round(roof[4]-roof[1],3),peak=roof[4],direction_basis=roof[-1],original_faces=len(selected),visual_faces=len(new[0])//3,collision='unchanged physical envelope',centroid=a['centroid'])
      roof_records.append(accepted)
      if len(vis)<32:vis.append(dict(**accepted,center=np.asarray(new[0]).mean(0).tolist(),extent=np.ptp(new[0],axis=0).tolist(),first_vertex=first,vertex_count=len(new[0])))
    if reason:reject[reason]+=1
   if primary:allroles[primary]+=1;sector_front+=1
   records.append(dict(id=r[0],owner=id,type=a['type'],facade_variant=int(metadata(a)[0]),entry_role=primary,entry_basis='nearest verified walking edge; decorative only' if primary else None,roof_tag=a['tags'].get('roof:shape'),roof_height_tag=a['tags'].get('roof:height'),roof_status=('tagged diagnostic candidate only; live T12 preserved' if accepted else ('preserved T7 roof' if r[0] in known3 else 'unchanged T12 form')),roof_rejection=reason if rt and not accepted else None))
  assert len(drop)==len(set(drop)) and np.all(meta[tri]==meta[tri[:,0],None,:])
  if parts:arrays=[np.concatenate([p[k] for p in parts]) for k in range(5)]
  else:arrays=[np.empty((0,k),dt) for k,dt in [(3,'<f4'),(3,'<f4'),(2,'<f4'),(4,'u1'),(4,'u1')]]
  raw=meta.tobytes()+struct.pack('<2I',len(drop),new_count)+np.asarray(sorted(drop),'<u4').tobytes()+b''.join(a.tobytes() for a in arrays)
  bb=zlib.compress(raw,6);des.append(struct.pack('<5I',HDR+N*DS+len(buf),len(bb),nv,len(raw),zlib.crc32(raw)));buf.extend(bb)
  stats.append(dict(owner=id,base_vertices=nv,raw_bytes=len(raw),compressed=len(bb),dropped_faces=len(drop),extra_visual_vertices=new_count,roofs=sector_roofs,decorative_entry_faces=sector_front))
 pack=struct.pack('<4s5I64s',b'T14D',1,N,DS,4,HDR+N*DS,header)+b''.join(des)+buf;save(D/SIDE,pack)
 rep=dict(geometry_sha256=header[:32].hex(),T12_sha256=header[32:].hex(),pack_sha256=sha(D/SIDE),records=len(records),sectors=len(stats),pack_bytes=len(pack),header_bytes=HDR+N*DS,max_raw_bytes=max(r['raw_bytes'] for r in stats),roofs=len(roof_records),roof_shapes=dict(collections.Counter(r['shape'] for r in roof_records)),roof_rejection=reject,role_counts=allroles,roof_policy='diagnostic candidates only; never applied by gameplay',runtime_geometry_modified=False,runtime_extra_draw_calls=0,roof_extra_vertices=sum(s['extra_visual_vertices'] for s in stats),roof_dropped_faces=sum(s['dropped_faces'] for s in stats),source_entrance_nodes=0,stats=stats)
 jwrite(D/'coverage.json',rep);jwrite(D/'roof-candidates.json',roof_records);jwrite(D/'roof-visual-fixture.json',vis);save(D/'provenance.odbl.json.gz',gzip.compress(json.dumps(records,separators=(',',':'),ensure_ascii=False).encode(),mtime=0));print({k:v for k,v in rep.items() if k!='stats'},flush=True)
def unpack(data,id):
 off,size,n,raw_n,crc=struct.unpack_from('<5I',data,HDR+id*DS)
 if not size:return None
 raw=zlib.decompress(data[off:off+size]);assert len(raw)==raw_n and zlib.crc32(raw)==crc
 d,a=struct.unpack_from('<2I',raw,n*4);assert raw_n==n*4+8+4*d+40*a and a%3==0
 m=np.frombuffer(raw[:n*4],np.uint8).reshape(n,4);o=n*4+8;drop=np.frombuffer(raw,'<u4',d,o);o+=4*d
 p=np.frombuffer(raw,'<f4',a*3,o).reshape(a,3);o+=12*a;norm=np.frombuffer(raw,'<f4',a*3,o).reshape(a,3);o+=12*a
 uv=np.frombuffer(raw,'<f4',a*2,o).reshape(a,2);o+=8*a;c=np.frombuffer(raw,'u1',a*4,o).reshape(a,4);o+=4*a;m2=np.frombuffer(raw,'u1',a*4,o).reshape(a,4)
 return m,drop,p,norm,uv,c,m2
def verify():
 geo=(BASE/RES/PACK).read_bytes();f12=(BASE/RES/F12).read_bytes();data=(D/SIDE).read_bytes();rep=js(D/'coverage.json')
 assert data[24:56].hex()==hashlib.sha256(geo).hexdigest()==rep['geometry_sha256'] and data[56:88].hex()==hashlib.sha256(f12).hexdigest()==rep['T12_sha256'] and sha(D/SIDE)==rep['pack_sha256']
 count=0;nva=0;roof=0
 for id in range(N):
  g=t12.geom(geo,id);a=unpack(data,id)
  assert bool(a is not None)==bool(g is not None)
  if not a:continue
  pp,nn,tri,x,z=g;m,drop,p,n,uv,c,m2=a
  assert len(m)==len(pp) and np.all(m[tri]==m[tri[:,0],None,:])
  if len(p):
   assert len(set(drop.tolist()))==len(drop) and max(drop)<len(tri) and np.isfinite(p).all() and np.isfinite(n).all() and np.isfinite(uv).all()
   v=p.reshape(-1,3,3).astype(float);norm=np.cross(v[:,2]-v[:,0],v[:,1]-v[:,0]);assert np.min(np.sum(norm*n[::3],axis=1)/np.linalg.norm(norm,axis=1))>.998
   roof+=len(p)
  nva+=len(pp);count+=1
 assert count==626 and nva==1040641 and roof==rep['roof_extra_vertices']
 print('PASS 626 sectors,',nva,'source vertex metadata; all CRC/alignment; roof diagnostic',roof//3,'triangles with validated winding; game never replaces geometry')
def install(where):
 dest=Path(where).resolve();build=(ROOT/'build').resolve();common=BASE.resolve();t9=t12.BASE.resolve()
 if dest in (common,t9,ROOT/'godot') or dest.is_relative_to(common) or dest.is_relative_to(t9) or not dest.is_relative_to(build) or not (dest/'project.godot').is_file():raise ValueError('Refusing to edit common integration or source; pass another isolated build project')
 res=dest/RES;rep=js(D/'coverage.json');h=rep['geometry_sha256'];h12=rep['T12_sha256']
 if sha(res/PACK)!=h or sha(res/F12)!=h12:raise ValueError('T14 requires exact T7 roof geometry / T12 skin pack')
 renderer=res/'TomskBuildings.gd';txt=renderer.read_text('utf-8-sig')
 def replace(old,new):
  nonlocal txt
  if txt.count(old)!=1:raise RuntimeError('Unexpected streamer revision at '+old[:60])
  txt=txt.replace(old,new)
 if 'var _t14_detail:' not in txt:
  replace('var _t12_skin:RefCounted','var _t12_skin:RefCounted\nvar _t14_detail:RefCounted')
  replace('\tif _t12_skin==null and _draw and _urban', '''	if _t12_skin!=null and OS.get_cmdline_user_args().has("--tomsk-t14-buildings"):
		var detail=preload("res://game/world/tomsk/TomskT14BuildingDetail.gd").new()
		if detail.open_detail(): _t14_detail=detail
		else: push_error("Tomsk T14 details unavailable; retaining T12")
	if _t12_skin==null and _draw and _urban''')
  replace('\t\t\tvar mesh:=ArrayMesh.new();mesh.add_surface_from_arrays', '\t\t\tvar t14_applied:bool=t12_applied and _t14_detail!=null and _t14_detail.call("apply",id,dec.pts.size(),a)==true\n\t\t\tvar mesh:=ArrayMesh.new();mesh.add_surface_from_arrays')
  replace('mesh.surface_set_material(0,_t12_skin.get("material") if t12_applied else (_facade_material if not facade.is_empty() else _material));','mesh.surface_set_material(0,_t14_detail.get("material") if t14_applied else (_t12_skin.get("material") if t12_applied else (_facade_material if not facade.is_empty() else _material)));')
  replace('if _t12_skin!=null and _entries[id].has("mesh"):total+=_vertices[id]*12','if _t12_skin!=null and _entries[id].has("mesh"):total+=_vertices[id]*12\n\t\t\tif _t14_detail!=null and _entries[id].has("mesh"):total+=_vertices[id]*4')
 assert sha(D/SIDE)==rep['pack_sha256']
 save(res/SIDE,(D/SIDE).read_bytes());save(res/'TomskT14BuildingDetail.gdshader',(T/'tomsk_t14_buildings.gdshader').read_bytes())
 save(res/'TomskT14BuildingDetail.gd',(T/'tomsk_t14_buildings_reader.gd').read_text('utf8').replace('__GEOMETRY_HASH__',h).replace('__T12_HASH__',h12))
 v=js(D/'roof-visual-fixture.json')
 save(dest/'tests/integration/TomskT14BuildingTest.gd',(T/'tomsk_t14_buildings_qa.gd').read_text('utf8').replace('__ROOF_OWNER__',str(v[0]['owner'])))
 save(renderer,txt);print('T14 GAME (visual materials only) installed in',dest,flush=True)
def stage():
 project=B/'project'
 if not project.exists():
  print('Copy separate integration project',flush=True);shutil.copytree(BASE,project)
 install(project);return project
def run(gpu=False):
 project=stage();profile=B/'qa_profile';profile.mkdir(parents=True,exist_ok=True)
 env=os.environ.copy();env.update({x:str(profile) for x in ('APPDATA','LOCALAPPDATA','HOME','XDG_DATA_HOME','XDG_CONFIG_HOME')})
 args=[str(ROOT/'build/engine48/Godot_v4.8-stable_win64_console.exe'),'--path',str(project)]
 if gpu:
  save(project/'tests/integration/TomskT14BuildingVisual.gd',(T/'tomsk_t14_buildings_visual.gd').read_bytes())
  args+=['--windowed','--resolution','900x570','--rendering-method','forward_plus','--rendering-driver','vulkan','--script','res://tests/integration/TomskT14BuildingVisual.gd']
 else:args+=['--headless','--script','res://tests/integration/TomskT14BuildingTest.gd']
 args+=['--','--tomsk-t7-urban-height','--tomsk-t7-urban-roofs','--tomsk-t12-buildings','--tomsk-t14-buildings','--output='+str(D)]
 startup=subprocess.STARTUPINFO();startup.dwFlags|=subprocess.STARTF_USESHOWWINDOW;startup.wShowWindow=0
 p=subprocess.run(args,env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=140,startupinfo=startup)
 log=p.stdout.decode('utf8','replace');save(D/('qa-gpu.log' if gpu else 'qa-headless.log'),log);print(log)
 if p.returncode or ('T14 GPU PASS' if gpu else 'T14 HEADLESS PASS') not in log or any(x in log for x in ('SCRIPT ERROR','SHADER ERROR','ERROR:')):raise RuntimeError('T14 Godot QA failed')
if __name__=='__main__':
 cli=argparse.ArgumentParser(description=__doc__);cli.add_argument('action',choices=['bake','verify','install','stage','qa','gpu']);cli.add_argument('project',nargs='?');a=cli.parse_args()
 if a.action=='install':
  if a.project is None:cli.error('install requires isolated project')
  install(a.project)
 elif a.action=='qa':verify();run()
 elif a.action=='gpu':run(True)
 else:globals()[a.action]()
