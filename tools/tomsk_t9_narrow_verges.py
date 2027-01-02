"""T9.1: procedural narrow verges between existing public footways and adjacent roadway.
The grass tint can lie under pavement (the existing skin renders above it); actual grass
anchors must be outside source road polygons, building, water and mapped hard surfaces.
Inspired by BeamNG.Earth curb-offset furnishing stations, not surveyed planting.
"""
from pathlib import Path
import collections, gzip, hashlib, json, math, shutil, sys
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t7_road_profiles as rp
import tomsk_t7_verify_district as vd
import shapely as S
from shapely.geometry import Polygon, Point, LineString
import cv2
from PIL import Image
sys.path.insert(0,str(w.ROOT/'build/tomsk_t4_prep'));import pipeline as p
R=w.ROOT;O=R/'docs/tomsk-t9-urban-fill';B=R/'build/tomsk_t9_urban_fill';T8=R/'docs/tomsk-t8-city-foundation';dims=np.array([p.W,p.D])
def rand(s):return int.from_bytes(hashlib.blake2b(s.encode(),digest_size=8).digest(),'little')/2**64
def r3(v):return round(float(v),3)
def pix(q,n):return np.clip(np.floor((q/dims+.5)*n).astype(np.int32),0,n-1)
def readgz(f):return json.load(gzip.open(f,'rt',encoding='utf8'))
mask=np.asarray(Image.open(O/'TomskT9Green.png'));N=mask.shape[0];near=cv2.dilate((mask>0).astype(np.uint8),cv2.getStructuringElement(cv2.MORPH_ELLIPSE,(9,9)))>0
surface=np.asarray(Image.open(T8/'TomskT8CitySurfaces.png')).max(axis=2);SN=surface.shape[0]
surf=w.Surfaces(use_t5_bridge=True);stage=w.OUT.parent/'patch-district-opt'/'TomskT7Terrain.json';patches={int(k):w.MeshHeightIndex(vd.decode(v)) for k,v in json.loads(stage.read_text('utf8')).items()}
edges,rt,rids,_=rp.read_sources();build=[]
for block in readgz(R/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz')['tiles'].values():
 for rec in block:
  for sl in rec[-1]:
   g=S.make_valid(Polygon(sl[2][0],sl[2][1:]));
   if g.area>0:build.append(g)
bt=S.STRtree(build);qs=[];ids=[]
for e in edges.values():
 c=e['classification'];
 if c.get('kind')!='walk' or c.get('structure')!='at_grade' or not c.get('foot_candidate_public') or c.get('highway') in ('steps','elevator') or len(e['geometry_xz'])<2:continue
 line=LineString(e['geometry_xz']);width=max(1.,float(c.get('width_candidate_m') or 0.)*.5)
 if line.length<3.:continue
 for i,s in enumerate(np.arange(1.+rand(str(e['id']))*.6,line.length-.8,2.4)):
  a=np.array(line.interpolate(max(0,s-.5)).coords[0]);b=np.array(line.interpolate(min(line.length,s+.5)).coords[0]);v=b-a;n=np.linalg.norm(v)
  if n<.01:continue
  normal=np.array([-v[1],v[0]])/n; q=np.array(line.interpolate(s).coords[0]);
  for side in (-1,1):qs.append(q+normal*side*(width+.65));ids.append(f'proposal:narrow-verge:{e["id"]}:{i}:{side}')
q=np.array(qs);pts=S.points(q);valid=S.contains_xy(surf.city,q[:,0],q[:,1])&~S.intersects_xy(surf.wet,q[:,0],q[:,1]);px=pix(q,N);valid&=near[px[:,1],px[:,0]];p2=pix(q,SN);valid&=surface[p2[:,1],p2[:,0]]==0
for tr,dist in ((rt,.22),(bt,.5)):
 hit=tr.query(pts,predicate='dwithin',distance=dist)
 if hit.size:valid[hit[0]]=False
q=q[valid];ids=np.array(ids)[valid];pts=S.points(q);hit=rt.query(pts,predicate='dwithin',distance=2.6);adj=np.zeros(len(q),bool)
# A distinct non-pedestrian/area road skin nearby makes this a narrow roadside gap rather than an arbitrary open field.
for u,j in zip(*hit):
 c=edges[int(rids[j])]['classification']
 if c.get('kind')!='walk' or c.get('highway')=='service':adj[u]=True
q=q[adj];ids=ids[adj];tint=np.zeros(mask.shape,np.uint8);new=[]
for st in range(0,len(q),25000):
 part=q[st:st+25000];v=surf.sample(part);yy=v['solid_y'].copy();cells=w.cell_ids(w.cell_coords(part))
 for c,idx in patches.items():
  good=cells==c
  if good.any():
   hh=idx.query(part[good],tolerance=1e-5);yy[good]=np.where(np.isfinite(hh),hh,yy[good])
 wet=v['wet']|v['ocean']|np.isfinite(v['water_y']);
 for xy,hh,ww,ident in zip(part,yy,wet,ids[st:st+25000]):
  if not np.isfinite(hh) or ww:continue
  x,z=pix(xy.reshape(1,2),N)[0];cv2.circle(tint,(int(x),int(z)),1,255,-1);new.append([str(ident),'verge_grass',r3(xy[0]),r3(hh),r3(xy[1]),r3(.75+rand(str(ident))*.4),r3(rand(str(ident)+'yaw')*math.tau),1.,r3(rand(str(ident)+'rank')),'procedural narrow verge between mapped footway and adjacent road; visual only'])
Image.fromarray(tint).save(O/'TomskT9VergeTint.png',optimize=True);Image.fromarray(tint).resize((4096,4096),Image.Resampling.BOX).save(O/'TomskT9VergeTintMobile.png',optimize=True)
# Rebuild cells once, excluding 10 sub-mm rounding-to-neighbour-pixel cases discovered by independent QA.
basepack=B/'TomskT9Cells.base.pack';baseindex=B/'TomskT9Cells.base.index.json'
if not basepack.exists():shutil.copyfile(O/'TomskT9Cells.pack',basepack);shutil.copyfile(O/'TomskT9Cells.index.json',baseindex)
meta=json.loads(baseindex.read_text('utf8'));by=collections.defaultdict(list);removed=[]
with basepack.open('rb') as f:
 for key,ref in meta['cells'].items():
  f.seek(int(ref[0]));rows=json.loads(gzip.decompress(f.read(int(ref[1]))))
  for row in rows:
   if row[1] in ('tree','pine','shrub'):
    x,z=pix(np.array([[row[2],row[4]]]),N)[0]
    if mask[z,x]==0:removed.append(row[0]);continue
   by[key].append(row)
for r in new:by[f'{math.floor(r[2]/256)}:{math.floor(r[4]/256)}'].append(r)
index={};counts=collections.Counter();sources=collections.Counter();marked=collections.Counter();center=np.array([-2727.759419755149,2208.9455960783685]);pack=O/'TomskT9Cells.pack'
with pack.open('wb') as f:
 for key,rows in sorted(by.items()):
  rows.sort(key=lambda r:r[0]);block=gzip.compress(json.dumps(rows,ensure_ascii=False,separators=(',',':'),allow_nan=False).encode(),mtime=0);index[key]=[f.tell(),len(block),len(rows)];f.write(block)
  for r in rows:
   counts[r[1]]+=1;sources[r[-1]]+=1
   if np.linalg.norm(np.array([r[2],r[4]])-center)<70:marked[r[1]]+=1
meta.update({'cells':index,'counts':dict(counts),'source_counts':dict(sources),'pack_sha256':hashlib.sha256(pack.read_bytes()).hexdigest(),'narrow_verges':{'candidate_count':len(new),'tint_m2':float(np.count_nonzero(tint)*dims.prod()/N**2),'rounding_rejected':removed,'note':'procedural grass stations; shader may tint below opaque road skins, anchor sites are source-road/building/water cleared'}})
(O/'TomskT9Cells.index.json').write_text(json.dumps(meta,indent=2),encoding='utf8');meta['marked_zone_within_70m']=dict(marked);(O/'T9-coverage-report.json').write_text(json.dumps(meta,indent=2),encoding='utf8');print('verges',meta['narrow_verges'],'marked',dict(marked),'total',sum(counts.values()),flush=True)
