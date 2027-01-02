"""T12 visual-only sidecar for the exact T7 urban roof mesh (never writes its geometry).
Usage: python tools/tomsk_t12_buildings.py bake | verify | stage | install <isolated_project> | qa.
All resources go in docs/tomsk-t12-buildings; game-stage writes require an isolated build/* project.
"""
from pathlib import Path
import sys, gzip, json, struct, hashlib, collections, zlib, os, shutil, argparse, subprocess, re
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'build/tomsk_t2/py'))
import numpy as np
import shapely as S
from shapely.geometry import Polygon
from PIL import ImageColor
D=ROOT/'docs/tomsk-t12-buildings'; B=ROOT/'build/tomsk_t12_buildings'; T=ROOT/'tools'
BASE=ROOT/'build/tomsk_t7_patch_world/project'; RES=Path('game/world/tomsk')
PACK='TomskT7BuildingsUrbanRoof.t4b'; SIDE='TomskT12BuildingSkins.t12b'
LIM=1720; HDR=56; DS=16
def js(p):return json.loads(Path(p).read_text('utf-8-sig'))
def gzj(p):return json.loads(gzip.decompress(Path(p).read_bytes()))
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def save(p,data):
 p=Path(p);p.parent.mkdir(parents=True,exist_ok=True);data=data.encode('utf8') if isinstance(data,str) else data
 if p.is_file() and p.read_bytes()==data:return
 q=p.with_suffix(p.suffix+'.tmp');q.write_bytes(data);q.replace(p)
def jwrite(p,x):save(p,json.dumps(x,indent=2,ensure_ascii=False)+'\n')
def color(s,f):
 try:return list(ImageColor.getrgb(str(s).strip().lower())[:3]),True
 except (TypeError,ValueError):return list(bytes.fromhex(f)),False
palettes=['aaa094 b7afa4 b2b0a5 a5a8a2','b19572 a29880 b9afa0 a5afa5 b0a790','b5b4ac b6ab97 bdb5a8 b1b3ac','b97c63 a77461 b39077 a67e6c','a48764 978465 ab9981 a38362','b9b6aa b3b7b6 c2b7a8 b1a99c','9ea5a4 a5a9a7 a6a299 a5a59c','a58d79 9b9e95 aba294','aa9f90 a79b90','a4a8a8 a5a5a0','aa846e b18a72','a69075 aa9579','879d9c 8c9fa7']
house={'house','detached','semidetached_house','bungalow','cabin','hut','terrace'}
apt={'apartments','residential','dormitory','hotel'}
civic={'office','school','college','university','hospital','retail','commercial','public','government','kindergarten','library','clinic','civic','supermarket'}
ind={'industrial','warehouse','hangar','manufacture','factory','barn'}
util={'garage','garages','shed','service','transformer_tower'}
def style(a):
 t=a['tags'];k=a['type'];h=float(a['height']);area=a['area'];m=t.get('building:material','');hr=a.get('hoith') or {};known=None;ev='estimated_band_spacing'
 for n,e in [(a.get('explicit_levels'),'osm_levels'),(hr.get('floors') if (a['source']=='external_hoith_floors' and hr.get('iou',0)>=.9) else None,'hoith_matched')]:
  try:
   n=float(n)
   if n.is_integer() and 1<=n<=100 and 1.8<=h/n<=5.2:known=int(n);ev=e;break
  except (TypeError,ValueError):pass
 if a['id']=='w1107970427': h=77.11;known=24;ev='T7_verified_24'
 plausible=(k in house|apt|civic or (k=='yes' and known and area>=60 and (known>=2 or (bool(a.get('address')) and 65<=area<=250))))
 if a['part'] or k in ('roof','carport','destroyed','abandoned','bunker','steps','stadium','church','chapel','mosque','synagogue','greenhouse','cellar','ruins'):sty=0
 elif k=='construction':sty=8
 elif k in ind:sty=6
 elif k in util:sty=7
 elif m=='wood':sty=4 if plausible else 11
 elif m=='brick':sty=3 if plausible else 10
 elif m in ('metal','steel','plastic'):sty=9
 elif m in ('glass','mirror'):sty=12
 elif k in civic:sty=5
 elif k in house or (plausible and h<10):sty=1
 elif plausible:sty=2
 else:sty=0
 s=int.from_bytes(hashlib.sha256(a['id'].encode()).digest()[:4],'little')
 c=palettes[sty].split();wall,explicit=color(t.get('building:colour'),c[s%len(c)])
 if not explicit:wall=[min(255,max(0,int(ch*(.97+(s%61)/1000)))) for ch in wall]
 rc=t.get('roof:colour');rm=t.get('roof:material','');rs=t.get('roof:shape','')
 # No faux pitched geometry on an already baked flat roof. Coherent topcoat/joints only.
 roofstyle=15 if rm in ('metal','metal_sheet','sheet_metal','copper') else 14 if rs and rs!='flat' else 13
 roof,rc_ok=color(rc,('75797a','807a70','80847e','93897c','7e827e')[s%5])
 return (sty,roofstyle,wall,roof,max(1.8,min(5.2,h/known)) if known else (3.4 if sty in (5,6) else 3.05),s),ev,explicit,rc_ok
def geom(pack,id):
 off,csize,_,nt,nv=struct.unpack_from('<Q4I',pack,32+id*24)
 if not csize:return None
 raw=gzip.decompress(pack[off:off+csize]);magic,ver,n,ni,x,z=struct.unpack_from('<4sIIIdd',raw)
 assert magic==b'T4M1' and ver==1 and n==nv and ni==nt*3
 return (np.frombuffer(raw,'<f4',n*3,32).reshape(-1,3),np.frombuffer(raw,'<f4',n*3,32+n*12).reshape(-1,3),np.frombuffer(raw,'<u4',ni,32+n*24).reshape(-1,3),x,z)
def sources():
 rows=gzj(ROOT/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz')['tiles']
 rec={a['id']:a for a in gzj(ROOT/'build/tomsk_t7_city_buildings/city-building-source-records.json.gz')}
 extra=next(x for x in js(ROOT/'build/tomsk_t7_pedestrian/extra-building-audit.json')['accepted_records'] if x['hoith_match'] and x['hoith_match']['iou']<.98)
 rows['13-24'].append(['ovt:'+extra['id'],[[extra['bottom_m'],extra['top_m'],extra['rings_xz'],False]]])
 fix=js(ROOT/'build/tomsk_t7_urban/height-correction.json');next(r for r in rows['13-24'] if r[0]==fix['osm_id'])[-1][0][1]=fix['new_roof']
 assert len(rec)==sum(len(rr) for rr in rows.values())==36575
 return rows,rec
def bake():
 rows,rec=sources();p=BASE/RES/PACK;raw=p.read_bytes();headhash=hashlib.sha256(raw).digest();buf=bytearray();des=[];stats=[];records=[];styles={};look={};evs=collections.Counter();picks=[]
 for sid,a in rec.items():
  colors,ev,c,rc=style(a);styles[sid]=colors;evs[ev]+=1
  records.append(dict(id=sid,owner=a['owner'],source_type=a['type'],facade=colors[0],roof_finish=colors[1],floor_band_basis=ev,source_wall_colour=c,source_roof_colour=rc,estimate='facade layout, apertures and untagged finishes are visual hypotheses'))
  look[sid]=[0,0]
 for id in range(LIM):
  mesh=geom(raw,id)
  if mesh is None:des.append(bytes(DS));continue
  p0,n,tri,x,z=mesh;nv=len(p0);pts=p0.astype('f8');pts[:,0]+=x;pts[:,2]+=z;tc=pts[tri].mean(axis=1);tn=n[tri[:,0],1];ps=[];bounds=[];owners=[]
  rr=rows['%02d-%02d'%(id%40,id//40)]
  for i,r in enumerate(rr):
   for sl in r[-1]:
    try:ps.append(Polygon(sl[2][0],sl[2][1:]));bounds.append(sl[:2]);owners.append(i)
    except Exception as e:raise RuntimeError((id,r[0])) from e
  bounds=np.array(bounds);owners=np.array(owners);tree=S.STRtree(ps)
  face,sl=tree.query(S.points(tc[:,[0,2]]),predicate='dwithin',distance=.002)
  cy=tc[face,1];ny=tn[face];bot=bounds[sl,0];top=bounds[sl,1]
  # Candidate by real face centroid, depth (unlike same-XY roof/wall) and roof elevation.
  ok=(cy>=bot-.002)&(cy<=top+.002)&((abs(ny)<.001)|((ny>.999)&(abs(top-cy)<.003))|((ny<-.999)&(abs(bot-cy)<.003))|((ny>.001)&(ny<=.999)))
  f=face[ok];ows=owners[sl[ok]];lo=np.full(len(tri),len(rr),int);hi=np.full(len(tri),-1,int);np.minimum.at(lo,f,ows);np.maximum.at(hi,f,ows);fo=np.where(lo==hi,lo,-1)
  # A wall on a party boundary can belong to both sources. A connected render
  # primitive cannot mix two style IDs. Neutralize full affected components.
  vl=np.full(nv,len(rr),int);vh=np.full(nv,-2,int)
  for k in range(3):np.minimum.at(vl,tri[:,k],fo);np.maximum.at(vh,tri[:,k],fo)
  vo=np.where(vl==vh,vl,-1)
  while True:
   w=vo[tri];bad=np.any(w!=w[:,0:1],axis=1)
   if not np.any(bad):break
   vo[tri[bad].ravel()]=-1
  assert np.all(vo[tri]==vo[tri[:,0],None])
  # Group vertices by owner once; wall folds are encoded on the existing split normals.
  uv=np.zeros((nv,2),'<f4');c=np.zeros((nv,4),np.uint8);c[:,:3]=[157,155,148]
  ico=vo+1;perm=np.argsort(ico,kind='stable');counts=np.bincount(ico,minlength=len(rr)+1);offset=np.r_[0,np.cumsum(counts)]
  for i,r in enumerate(rr):
   vs=perm[offset[i+1]:offset[i+2]]
   if not len(vs):continue
   sid=r[0];a=rec[sid];sty,rs,wall,roof,pitch,seed=styles[sid];q=pts[vs];dx=q[:,0]-a['centroid'][0];dz=q[:,2]-a['centroid'][1];nn=n[vs];roofmask=nn[:,1]>.10;wallmask=np.abs(nn[:,1])<.10
   c[vs,:3]=wall;c[vs,3]=np.where(wallmask,sty,0);c[vs[roofmask],:3]=roof;c[vs[roofmask],3]=rs
   bay=4.8 if sty==6 else 3.5 if sty in (5,7,9,12) else 2.85
   uv[vs,0]=(dx*nn[:,2]-dz*nn[:,0])/bay + (seed%127)/127
   uv[vs,1]=(q[:,1]-a['ground_ref'])/pitch
   uv[vs[roofmask],0]=dx[roofmask]/2.5;uv[vs[roofmask],1]=dz[roofmask]/2.5
   look[sid]=[int(wallmask.sum()),int(roofmask.sum())]
  # Resolve real connected wall planes, not isolated triangles or city-axis stripes.
  # Each plane starts/ends at a full bay (as in BeamNG.Earth); prevent chopped windows on returns.
  from scipy.sparse import coo_matrix
  from scipy.sparse.csgraph import connected_components
  st=c[:,3];has_bays=np.isin(st,[1,2,3,4,5,6,7,12]);wall_ids=np.flatnonzero(has_bays)
  if len(wall_ids):
   wt=tri[has_bays[tri[:,0]]];ei=np.r_[wt[:,0],wt[:,1]];ej=np.r_[wt[:,1],wt[:,2]]
   nc,cl=connected_components(coo_matrix((np.ones(len(ei),np.int8),(ei,ej)),shape=(nv,nv)),directed=False)
   cu=uv[:,0].astype(float);g=cl[wall_ids]
   low=np.full(nc,np.inf);high=np.full(nc,-np.inf)
   np.minimum.at(low,g,cu[wall_ids]);np.maximum.at(high,g,cu[wall_ids]);span=high[g]-low[g]
   pitch=np.where(st[wall_ids]==6,4.8,np.where(np.isin(st[wall_ids],[5,7,12]),3.5,2.85))
   edge_metres=span*pitch;valid=edge_metres>=2.15
   aligned=np.maximum(1,np.rint(span))
   uv[wall_ids[valid],0]=((cu[wall_ids[valid]]-low[g[valid]])/span[valid])*aligned[valid]
   short=wall_ids[~valid];c[short,3]=np.select([st[short]==3,st[short]==4,np.isin(st[short],[6,7])],[10,11,9],default=0)
  assert np.isfinite(uv).all() and np.all(c[tri,3]==c[tri[:,0],3,None])
  for i,r in enumerate(rr):
   if r[0] not in ('w118791748','w110910046','w174246219'):continue
   faceids=np.flatnonzero(vo[tri[:,0]]==i);part=p0[np.unique(tri[faceids])]
   if not len(part):continue
   mid=(part.max(0)+part.min(0))/2;g=part[:,[0,2]]
   va,axes=np.linalg.eigh(np.cov(g.T));short=axes[:,0];long=axes[:,1]
   direction=short*.84+long*.36;direction=direction/np.linalg.norm(direction)
   picks.append(dict(source=r[0],owner=id,faces=faceids.tolist(),center=mid.tolist(),extent=(part.max(0)-part.min(0)).tolist(),direction=direction.tolist()))
  payload=uv.tobytes()+c.tobytes();bb=zlib.compress(payload,6);des.append(struct.pack('<4I',HDR+DS*LIM+len(buf),len(bb),nv,zlib.crc32(payload)));buf.extend(bb)
  stats.append(dict(owner=id,vertices=nv,triangles=len(tri),neutral_boundary_vertices=int((vo<0).sum()),mapped_triangles=int(np.sum(vo[tri[:,0]]>=0)),ambiguous_triangles=int(np.sum(hi>lo)),chunk_bytes=len(bb),raw_bytes=len(payload)))
 mat=struct.pack('<4s5I32s',b'T12F',1,LIM,DS,12,HDR+DS*LIM,headhash)+b''.join(des)+buf;save(D/SIDE,mat)
 for a in records:a['attributed_wall_vertices'],a['attributed_roof_vertices']=look[a['id']]
 save(D/'style-provenance.odbl.json.gz',gzip.compress(json.dumps(records,separators=(',',':'),ensure_ascii=False).encode(),mtime=0))
 jwrite(D/'visual-fixture.json',picks)
 rep=dict(building_pack=PACK,geometry_sha256=headhash.hex(),sidecar_sha256=hashlib.sha256(mat).hexdigest(),selected_records=len(records),with_attributed_vertices=sum(any(v) for v in look.values()),with_attributed_walls=sum(bool(v[0]) for v in look.values()),source_types=dict(collections.Counter(a['type'] for a in rec.values())),floor_basis=evs,style_counts=dict(collections.Counter(v[0] for v in styles.values())),grid=LIM,nonempty_sectors=len(stats),sidecar_bytes=len(mat),header_bytes=HDR+DS*LIM,max_decoded_chunk=max(u['raw_bytes'] for u in stats),vertices=sum(u['vertices'] for u in stats),triangles=sum(u['triangles'] for u in stats),attributed_triangles=sum(u['mapped_triangles'] for u in stats),neutral_boundary_vertices=sum(u['neutral_boundary_vertices'] for u in stats),extra_physical_geometry=0,extra_draw_calls=0,sectors=stats)
 jwrite(D/'coverage.json',rep);print({k:v for k,v in rep.items() if k not in ('sectors','source_types')},flush=True)
def verify():
 src=BASE/RES/PACK;geo=src.read_bytes();data=(D/SIDE).read_bytes();rep=js(D/'coverage.json')
 assert sha(src)==data[24:HDR].hex()==rep['geometry_sha256'] and sha(D/SIDE)==rep['sidecar_sha256']
 last=HDR+DS*LIM;count=0;verts=0
 for i in range(LIM):
  off,size,n,crc=struct.unpack_from('<4I',data,HDR+i*DS);d=struct.unpack_from('<Q4I',geo,32+i*24)
  assert bool(size)==bool(d[1]) and n==d[4]
  if not size:continue
  assert off==last and off+size<=len(data);last=off+size;raw=zlib.decompress(data[off:last]);assert len(raw)==12*n and zlib.crc32(raw)==crc
  uv=np.frombuffer(raw[:n*8],'<f4').reshape(n,2);c=np.frombuffer(raw[n*8:],np.uint8).reshape(n,4);assert np.isfinite(uv).all() and c[:,3].max()<=15
  geo_tri=geom(geo,i)[2];assert np.all(c[geo_tri,3]==c[geo_tri[:,0],3,None]);verts+=n;count+=1
 assert last==len(data) and count==rep['nonempty_sectors'] and verts==rep['vertices']
 print('PASS all',count,'nonempty /',LIM,'sectors,',verts,'source vertices; SHA, chunks/CRC32, finite UV, uniform face styles; geometry unmodified')
def install(where):
 dest=Path(where).resolve();base=BASE.resolve();src=ROOT/'godot';build=(ROOT/'build').resolve()
 if dest==base or dest.is_relative_to(base) or dest==src.resolve() or not dest.is_relative_to(build) or not (dest/'project.godot').is_file():raise ValueError('Refusing to edit shared/source project; use a separate existing UNBOUND/build/<stage>/project')
 res=dest/RES;report=js(D/'coverage.json');h=report['geometry_sha256']
 if sha(res/PACK)!=h:raise ValueError('T12 calibrated for a different geometry pack')
 renderer=res/'TomskBuildings.gd';txt=renderer.read_text('utf-8-sig')
 def replace(old,new):
  nonlocal txt
  if txt.count(old)!=1:raise RuntimeError('Unexpected streamer revision at '+old[:60])
  txt=txt.replace(old,new)
 if 'var _t12_skin:' not in txt:
  replace('var _header_ok := false','var _t12_skin:RefCounted\nvar _header_ok := false')
  replace('\tif _draw and _urban and OS.get_cmdline_user_args().has("--tomsk-t7-urban-facades"):', '''	if _urban_roofs and OS.get_cmdline_user_args().has("--tomsk-t12-buildings"):
		var skin=preload("res://game/world/tomsk/TomskT12BuildingSkins.gd").new()
		if skin.open_sidecar(): _t12_skin=skin
		else: push_error("Tomsk T12 visual attribute pack rejected, using base buildings")
	if _t12_skin==null and _draw and _urban and OS.get_cmdline_user_args().has("--tomsk-t7-urban-facades"):''')
  replace('\t\t\tvar mesh:=ArrayMesh.new();mesh.add_surface_from_arrays', '\t\t\tvar t12_applied:bool=(_t12_skin!=null and _t12_skin.call("apply",id,dec.pts.size(),a)==true)\n\t\t\tvar mesh:=ArrayMesh.new();mesh.add_surface_from_arrays')
  replace('mesh.surface_set_material(0,_facade_material if not facade.is_empty() else _material);','mesh.surface_set_material(0,_t12_skin.get("material") if t12_applied else (_facade_material if not facade.is_empty() else _material));')
  replace('\t\tif _entries.has(id):total+=_raw_sizes[id]', '\t\tif _entries.has(id):\n\t\t\ttotal+=_raw_sizes[id]\n\t\t\tif _t12_skin!=null and _entries[id].has("mesh"):total+=_vertices[id]*12')
 assert sha(D/SIDE)==report['sidecar_sha256']
 save(res/SIDE,(D/SIDE).read_bytes())
 save(res/'TomskT12BuildingSkin.gdshader',(T/'tomsk_t12_buildings.gdshader').read_bytes())
 save(res/'TomskT12BuildingSkins.gd',(T/'tomsk_t12_buildings_reader.gd').read_text('utf8').replace('__GEOMETRY_HASH__',h))
 save(dest/'tests/integration/TomskT12BuildingTest.gd',(T/'tomsk_t12_buildings_qa.gd').read_bytes())
 save(dest/'tests/integration/TomskT12BuildingVisual.gd',(T/'tomsk_t12_buildings_visual.gd').read_bytes())
 save(renderer,txt);print('T12 installed (opt-in) into',dest,flush=True)
def stage():
 project=B/'project'
 if not project.exists():
  print('Copying T9 into separate stage (no hardlinks)',flush=True);shutil.copytree(BASE,project)
 install(project);return project
def qa():
 verify();project=stage();profile=B/'qa_profile';profile.mkdir(parents=True,exist_ok=True)
 env=os.environ.copy();env.update({x:str(profile) for x in ('APPDATA','LOCALAPPDATA','HOME','XDG_DATA_HOME','XDG_CONFIG_HOME')})
 args=[str(ROOT/'build/engine48/Godot_v4.8-stable_win64_console.exe'),'--headless','--path',str(project),'--script','res://tests/integration/TomskT12BuildingTest.gd','--','--tomsk-t7-urban-height','--tomsk-t7-urban-roofs','--tomsk-t12-buildings']
 p=subprocess.run(args,env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=120);log=p.stdout.decode('utf8','replace');save(D/'qa-headless.log',log);print(log)
 if p.returncode or 'T12 HEADLESS PASS' not in log or any(x in log for x in ('SCRIPT ERROR','SHADER ERROR','ERROR:')):raise RuntimeError('Headless QA failed; see qa-headless.log')
def gpu():
 project=stage();profile=B/'qa_profile';profile.mkdir(parents=True,exist_ok=True)
 env=os.environ.copy();env.update({x:str(profile) for x in ('APPDATA','LOCALAPPDATA','HOME','XDG_DATA_HOME','XDG_CONFIG_HOME')})
 args=[str(ROOT/'build/engine48/Godot_v4.8-stable_win64_console.exe'),'--path',str(project),'--windowed','--resolution','900x570','--rendering-method','forward_plus','--rendering-driver','vulkan','--script','res://tests/integration/TomskT12BuildingVisual.gd','--','--tomsk-t7-urban-height','--tomsk-t7-urban-roofs','--tomsk-t12-buildings','--output='+str(D)]
 startup=subprocess.STARTUPINFO();startup.dwFlags|=subprocess.STARTF_USESHOWWINDOW;startup.wShowWindow=0
 p=subprocess.run(args,env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=80,startupinfo=startup);log=p.stdout.decode('utf8','replace');save(D/'qa-gpu.log',log);print(log)
 if p.returncode or 'T12 GPU PASS' not in log or any(x in log for x in ('SCRIPT ERROR','SHADER ERROR','ERROR:')):raise RuntimeError('GPU QA failed')
if __name__=='__main__':
 cli=argparse.ArgumentParser(description=__doc__);cli.add_argument('action',choices=['bake','verify','install','stage','qa','gpu']);cli.add_argument('project',nargs='?');a=cli.parse_args()
 if a.action=='install':
  if a.project is None:cli.error('install requires an isolated project path')
  install(a.project)
 else:globals()[a.action]()
