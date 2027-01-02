"""T9 foliage/ground-cover generation inspired by BeamNG.Earth, MIT reference.
Same ESA WorldCover + Meta/WRI CHMv2 layers; local crown maxima, stable world pixels,
road/building/water exclusion, additional deterministic verge/street proposals.
Output = visual mask + independently compressed 256 m cell records, no physics edits.
"""
from pathlib import Path
import collections, json, gzip, hashlib, math, sys
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t7_road_profiles as rp
import tomsk_t7_verify_district as vd
import tomsk_t7_city_landcover as lc
import shapely as S
from shapely.geometry import Polygon, Point, LineString
from scipy import ndimage as ndi
from scipy.spatial import cKDTree
import cv2
from PIL import Image
sys.path.insert(0,str(w.ROOT/'build/tomsk_t4_prep'));import pipeline as p
R=w.ROOT;O=R/'docs/tomsk-t9-urban-fill';B=R/'build/tomsk_t9_urban_fill';T8=R/'docs/tomsk-t8-city-foundation'
N=8192; DIM=np.array([p.W,p.D]);DX=DIM/N

def readgz(f):return json.load(gzip.open(f,'rt',encoding='utf8'))
def digest(f):return hashlib.sha256(f.read_bytes()).hexdigest()
def round3(a):return round(float(a),3)
def randomkey(s):return int.from_bytes(hashlib.blake2b(s.encode(),digest_size=8).digest(),'little')/2**64
def pospix(q,n=N):return np.clip(np.floor((q/DIM+.5)*n).astype(np.int32),0,n-1)
def raster(glist):
 a=np.zeros((N,N),np.uint8)
 for g in glist:lc.fill(a,g)
 return a

def main():
 O.mkdir(exist_ok=True);lc.N=N;lc.scale=N/DIM
 surf=w.Surfaces(use_t5_bridge=True);stage=w.OUT.parent/'patch-district-opt'/'TomskT7Terrain.json';patches={int(k):w.MeshHeightIndex(vd.decode(v)) for k,v in json.loads(stage.read_text('utf8')).items()}
 edges,rt,_,_=rp.read_sources();print('source roads',len(rt.geometries),flush=True)
 buildings=[]
 for block in readgz(R/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz')['tiles'].values():
  for rec in block:
   for sl in rec[-1]:
    g=S.make_valid(Polygon(sl[2][0],sl[2][1:]));
    if g.area>0:buildings.append(g)
 bt=S.STRtree(buildings);print('buildings',len(buildings),flush=True)
 rd=raster(rt.geometries);bd=raster(buildings);wet=raster([surf.wet]);city=raster([surf.city]);paved=cv2.resize(np.max(np.asarray(Image.open(T8/'TomskT8CitySurfaces.png').convert('RGB')),axis=2),(N,N),interpolation=cv2.INTER_NEAREST)
 wc=np.load(B/'landcover.npz')['data']; canopy=np.load(B/'canopy.npz')['data'];wc8=cv2.resize(wc,(N,N),interpolation=cv2.INTER_NEAREST);cc8=cv2.resize(canopy,(N,N),interpolation=cv2.INTER_NEAREST)
 old=cv2.resize(np.max(np.asarray(Image.open(T8/'TomskT7CityLandcover.png').convert('RGB')),axis=2),(N,N),interpolation=cv2.INTER_NEAREST)>0
 legal=(city>0)&(rd==0)&(bd==0)&(wet==0)&(paved==0)&(wc8!=80)&(wc8!=90)
 natural=np.isin(wc8,[10,20,30])|old; canopy_green=(cc8>=2)&(cc8<70)
 # Actual remote sensing + OSM; class-50 canopy can be a roof, so require nearby mapped/WorldCover green or a roadside position and roof clearance.
 near_green=cv2.dilate(natural.astype(np.uint8),cv2.getStructuringElement(cv2.MORPH_ELLIPSE,(7,7)))>0
 near_road=cv2.dilate(rd,cv2.getStructuringElement(cv2.MORPH_ELLIPSE,(7,7)))>0
 clear_house=cv2.dilate(bd,cv2.getStructuringElement(cv2.MORPH_ELLIPSE,(3,3)))==0
 canopy_support=canopy_green&clear_house&((wc8!=50)|near_green|near_road)
 explicit=legal&(natural|canopy_support)
 verge=legal&near_road&near_green&~explicit&(wc8!=40)&(wc8!=60)
 # 255 = evidence-supported green; 176 = planned verge on neighbouring evidence, not a surveyed strip.
 mask=np.where(explicit,255,np.where(verge,176,0)).astype(np.uint8)
 Image.fromarray(mask).save(O/'TomskT9Green.png',optimize=True);Image.fromarray(mask).resize((4096,4096),Image.Resampling.BOX).save(O/'TomskT9GreenMobile.png',optimize=True)
 area={'explicit_green_m2':float(np.count_nonzero(explicit)*DX.prod()),'proposed_verge_m2':float(np.count_nonzero(verge)*DX.prod()),'t8_green_pixels':int(np.count_nonzero(old&legal)),'new_green_pixels':int(np.count_nonzero((mask>0)&~old))};print('green mask',area,flush=True)
 # Release large temporary arrays before per-cell peak extraction.
 del rd,bd,wet,city,paved,wc8,cc8,old,legal,natural,canopy_green,near_green,near_road,clear_house,canopy_support,explicit,verge
 t8=readgz(T8/'TomskT8ModelAnchors.json.gz');oldrows=[r for rows in t8['sectors'].values() for r in rows];mapped=[r for r in oldrows if r['kind']=='tree' and r['confidence']=='mapped_point' and r['placement_status']=='anchor_only'];mappedtree=cKDTree([r['xz'] for r in mapped]) if mapped else None
 H,W=canopy.shape;dxy=DIM/np.array([W,H]); records=[]; counts=collections.Counter();
 def safe(q,kinds):
  if not len(q):return np.zeros(0,bool)
  pts=S.points(q);valid=S.contains_xy(surf.city,q[:,0],q[:,1])&~S.intersects_xy(surf.wet,q[:,0],q[:,1]);px=pospix(q);valid&=mask[px[:,1],px[:,0]]>0
  for tree,distances in ((rt,np.where(kinds==1,.55,1.5)),(bt,np.where(kinds==1,.75,2.0))):
   hit=tree.query(pts,predicate='dwithin',distance=distances)
   if hit.size:valid[hit[0]]=False
  return valid
 def terrain(q):
  v=surf.sample(q);y=v['solid_y'].copy();cells=w.cell_ids(w.cell_coords(q));
  for c,idx in patches.items():
   good=cells==c
   if good.any():
    h=idx.query(q[good],tolerance=1e-5);y[good]=np.where(np.isfinite(h),h,y[good])
  return y, v['wet']|v['ocean']|np.isfinite(v['water_y'])
 def emit(q,kind,height,ident,source):
  rk=randomkey(ident+'rank');yaw=randomkey(ident+'yaw')*math.tau;tone=.8+.36*randomkey(ident+'tone');
  records.append([ident,kind,round3(q[0]),None,round3(q[1]),round3(height),round3(yaw),round3(tone),round3(rk),source]);counts[source]+=1
 # Mapped OSM tree points take precedence over inferred crown positions.
 for r in mapped:
  q=np.array(r['xz']);coord=pospix(q,np.array([W,H]));x,z=coord;h=float(canopy[z,x]);h=h if 3<=h<50 else 7.
  if safe(q.reshape(1,2),np.array([0]))[0]:emit(q,'tree',h,r['id'],'OSM mapped tree; height CHM or default if unavailable')
 # Local maxima in a 3x3 smoothed canopy model; scale-dependent neighbourhood, stable global-pixel tie break. Process strips/cells with overlapping halo, never duplicate edges.
 step=256;halo=5
 for top in range(0,H,step):
  for left in range(0,W,step):
   bot=min(H,top+step);right=min(W,left+step);a=max(0,top-halo);b=min(H,bot+halo);c=max(0,left-halo);d=min(W,right+halo)
   raw=canopy[a:b,c:d];raw=np.where(raw==255,0,raw).astype(np.float32);smooth=ndi.uniform_filter(raw,size=3,mode='nearest');ii,jj=np.indices(raw.shape,dtype=np.uint32);hashed=((ii+a)*73856093)^((jj+c)*19349663);score=smooth+(hashed%10000).astype(np.float32)*.00000005
   maxima3=score==ndi.maximum_filter(score,size=3,mode='nearest');maxima5=score==ndi.maximum_filter(score,size=5,mode='nearest');maxima7=score==ndi.maximum_filter(score,size=7,mode='nearest')
   sel=(raw>=2)&(raw<55)&((raw<4)&maxima3|(raw>=4)&(raw<12)&maxima5|(raw>=12)&maxima7)&(smooth>=1.8)
   rr,cc=np.where(sel);rr+=a;cc+=c;inter=(rr>=top)&(rr<bot)&(cc>=left)&(cc<right);rr=rr[inter];cc=cc[inter];
   if not len(rr):continue
   q=(np.c_[cc+.5,rr+.5]*dxy)-DIM*.5; h=canopy[rr,cc].astype(float);k=(h<4).astype(int);valid=safe(q,k)
   if mappedtree is not None:valid&=mappedtree.query(q)[0]>2.5
   for row,col,xy,hh,kk in zip(rr[valid],cc[valid],q[valid],h[valid],k[valid]):
    ident=f'chm:v2:{row}:{col}';kind='shrub' if kk else ('pine' if randomkey(ident+'conifer')<.27 else 'tree');emit(xy,kind,hh,ident,'Meta/WRI canopy peak, reprojected 2m')
  if top%2048==0:print('canopy rows',top,'records',len(records),flush=True)
 print('canopy done',len(records),flush=True)
 # Streetside tree rows like the reference mod: 50% deterministic per street, 11m stations; shorter low shrubs on public footpaths.
 existing_tree=cKDTree([[r[2],r[4]] for r in records]) if records else None;tags=readgz(R/'build/tomsk_t5_prep/graph/source-way-tags.json.gz');groups=collections.defaultdict(list)
 for e in edges.values():
  cl=e['classification'];t=tags.get(str(e['way_id']),{});kind=cl['kind']; highway=cl.get('highway')
  if cl.get('structure')!='at_grade' or t.get('access') in ('private','no','customers') or highway in ('steps','elevator','motorway','motorway_link','trunk','trunk_link'):continue
  if len(e['geometry_xz'])<2 or e['length_m']<1.:continue
  if ((kind=='motor' and highway in ('residential','tertiary','secondary','primary','unclassified','living_street') and randomkey(str(e['way_id'])+'streetrow')<.5) or (kind=='walk' and cl.get('foot_candidate_public') and highway in ('path','footway','pedestrian'))):groups[(kind,e['way_id'])].append(e)
 occupied=collections.defaultdict(list)
 for (kind,way),es in sorted(groups.items()):
  if any(e['classification'].get('width_candidate_m') is None for e in es):continue
  width=max(float(e['classification']['width_candidate_m']) for e in es);line=S.line_merge(S.MultiLineString([e['geometry_xz'] for e in es]));parts=[line] if line.geom_type=='LineString' else list(line.geoms);parts=sorted([S.normalize(g) for g in parts if g.length>12],key=lambda g:tuple(g.coords[0]))
  spacing=11. if kind=='motor' else 6.5;ptype='tree' if kind=='motor' else 'shrub';offset=width*.5+(2.2 if kind=='motor' else 1.1)
  for li,g in enumerate(parts):
   q=[];ids=[]
   for s,dist in enumerate(np.arange(3.+randomkey(f'{way}:{li}:phase')*spacing,g.length-3.,spacing)):
    a=np.asarray(g.interpolate(max(0,dist-1)).coords[0]);b=np.asarray(g.interpolate(min(g.length,dist+1)).coords[0]);v=b-a;n=np.linalg.norm(v)
    if n<.01:continue
    v/=n;mid=np.asarray(g.interpolate(dist).coords[0]);normal=np.array([-v[1],v[0]])
    for side in (-1,1):q.append(mid+normal*side*offset);ids.append(f'proposal:verge:{way}:{li}:{s}:{side}')
   if not q:continue
   q=np.array(q);valid=safe(q,np.full(len(q),int(ptype=='shrub')))
   if existing_tree is not None:valid&=existing_tree.query(q)[0]>(4.5 if ptype=='tree' else 2.)
   gap=5. if ptype=='tree' else 2.8
   for ident,xy in zip(np.array(ids)[valid],q[valid]):
    cell=np.floor(xy/gap).astype(int);key=(ptype,int(cell[0]),int(cell[1]));neighbors=[x for dx in (-1,0,1) for dz in (-1,0,1) for x in occupied[(ptype,key[1]+dx,key[2]+dz)]]
    if any(np.linalg.norm(xy-x)<gap for x in neighbors):continue
    occupied[key].append(xy);emit(xy,ptype,(5.+3.*randomkey(ident) if ptype=='tree' else .7+1.*randomkey(ident)),ident,'proposed street/footpath greenery on vegetated ground, not surveyed')
 print('street rows done',len(records),flush=True)
 # Terrain heights are queried in bounded chunks, preserve dry support. No new colliders.
 for start in range(0,len(records),25000):
  rows=records[start:start+25000];q=np.array([[r[2],r[4]] for r in rows]);y,water=terrain(q)
  for r,hh,wet in zip(rows,y,water):
   if np.isfinite(hh) and not wet:r[3]=round3(hh)
 records=[r for r in records if r[3] is not None]
 # Known furniture anchors are original T8 source records. Preserve all in T8; runtime packs only supported, drawable instances.
 for r in oldrows:
  if r['kind'] not in ('street_lamp','bench') or r['y_hint_m'] is None or r['placement_status']!='anchor_only':continue
  x,z=r['xz'];ident=r['id'];kind=r['kind'];rank=randomkey(ident+'rank');bearing=r.get('bearing_deg');yaw=0. if bearing is None else math.radians(float(bearing));records.append([ident,kind,x,r['y_hint_m'],z,1.,round3(yaw),1.,round3(rank),r['confidence']+' T8'])
 # Fence panels split only explicit mapped lines; preserve geometry and source in original T8. No physics. A panel cannot cross water/building/road; endpoints tested.
 frows=[]
 for r in oldrows:
  if r['kind']!='fence' or r['confidence']=='procedural_candidate':continue
  geom=r.get('geometry',{});typ=geom.get('type');lines=[geom.get('coordinates',[])] if typ=='LineString' else geom.get('coordinates',[]) if typ=='MultiLineString' else []
  ft=r.get('tags',{}).get('fence_type','');kind='fence_wood' if ft in ('wood','paling','board') else 'fence_iron' if ft in ('metal','iron','railing') else 'fence_mesh'
  for li,line in enumerate(lines):
   if len(line)<2:continue
   for seg,(a,b) in enumerate(zip(line[:-1],line[1:])):
    a=np.asarray(a);b=np.asarray(b);v=b-a;n=np.linalg.norm(v)
    if n<.3:continue
    num=max(1,int(math.ceil(n/2.5)))
    for i in range(num):
     q=a+v*(i+.5)/num;frows.append((q,n/num,math.atan2(v[0],v[1]),f'{r["id"]}:panel:{li}:{seg}:{i}',kind))
 if frows:
  q=np.asarray([r[0] for r in frows]);valid=S.contains_xy(surf.city,q[:,0],q[:,1])&~S.intersects_xy(surf.wet,q[:,0],q[:,1]);pts=S.points(q)
  for tr in (rt,bt):
   hit=tr.query(pts,predicate='dwithin',distance=.4)
   if hit.size:valid[hit[0]]=False
  for st in range(0,len(frows),20000):
   inds=np.flatnonzero(valid[st:st+20000])+st
   if not len(inds):continue
   y,wet=terrain(q[inds]);
   for i,hh,ww in zip(inds,y,wet):
    if not np.isfinite(hh) or ww:continue
    xy,n,yaw,ident,kind=frows[i];records.append([ident,kind,round3(xy[0]),round3(hh),round3(xy[1]),round3(n),round3(yaw),1.,round3(randomkey(ident+'rank')),'mapped fence line T8, segments visual only'])
 # 256m tile cache: each gzip block independently addressable to avoid loading all city records at runtime.
 by=collections.defaultdict(list)
 for r in records:by[f'{math.floor(r[2]/256)}:{math.floor(r[4]/256)}'].append(r)
 ids=set();idx={};pack=O/'TomskT9Cells.pack'
 with pack.open('wb') as f:
  for key,rs in sorted(by.items()):
   rs.sort(key=lambda r:r[0]);
   for r in rs:assert r[0] not in ids;ids.add(r[0]);
   payload=gzip.compress(json.dumps(rs,ensure_ascii=False,separators=(',',':'),allow_nan=False).encode(),mtime=0);idx[key]=[f.tell(),len(payload),len(rs)];f.write(payload)
 meta={'schema_version':1,'cell_size_m':256,'columns':['stable_id','kind','world_x','world_y','world_z','height_or_fence_length_m','yaw_rad','tone','thinning_rank','source'],'cells':idx,'counts':dict(collections.Counter(r[1] for r in records)),'source_counts':dict(collections.Counter(r[-1] for r in records)),'green_mask':area,'asset_policy':'no proprietary stock BeamNG models; data and geometry references independent','pack_sha256':digest(pack)}
 (O/'TomskT9Cells.index.json').write_text(json.dumps(meta,indent=2,ensure_ascii=False),encoding='utf8');print('records',len(records),'cells',len(idx),'counts',meta['counts'],flush=True)
 # Target marked camera evidence, nearest canopy and source/plan density in its surroundings.
 center=np.array([-2727.759419755149,2208.9455960783685]);local=[r for r in records if np.linalg.norm(np.array([r[2],r[4]])-center)<70.];meta['marked_zone_within_70m']=dict(collections.Counter(r[1] for r in local));(O/'T9-coverage-report.json').write_text(json.dumps(meta,indent=2),encoding='utf8');print('marked area',meta['marked_zone_within_70m'],flush=True)
if __name__=='__main__':main()
