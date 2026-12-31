import json,csv,gzip,pathlib,math,base64,re,zlib
import numpy as np
from scipy import ndimage
import shapely
from shapely.geometry import LineString
from rasterio.merge import merge
from pipeline import *
H=HERE/'handoff'
edges=json.load(gzip.open(HERE/'graph/edges.json.gz','rt',encoding='utf8'));tags=json.load(gzip.open(HERE/'graph/source-way-tags.json.gz','rt',encoding='utf8'))
# Raw GLO30 DSM, not filtered terrain; reproject at identical geodetic coordinates.
co=[p for p in (REPO/'build/tomsk_t2/source').glob('*.tif')]
bbox=json.loads((REPO/'docs/tomsk-7261645.geojson').read_text('utf8'))['geometry']['coordinates'][0]
b=np.array(bbox);w,s=b.min(axis=0);e,n=b.max(axis=0)
a,tf=merge(co,bounds=[w-.004,s-.004,e+.004,n+.004]);A=a[0];iv=~tf
def raw(xz):
 lon,lat=proj(xz[:,0]+CENTER[0],CENTER[1]-xz[:,1],inverse=True);x,y=iv*(lon,lat)
 return ndimage.map_coordinates(A,[y-.5,x-.5],order=1,mode='constant',cval=np.nan,prefilter=False)-ORIGIN_Y
data=tw.DATA/'TomskIsland.tres';src=data.read_text('utf-8-sig')
v=np.frombuffer(zlib.decompress(base64.b64decode(re.search(r'^water_compressed = PackedByteArray\("(.*?)"\)$',src,re.M)[1])),dtype='<f4').reshape(-1,3,3).astype(float)
xy=v[:,:,[0,2]];tri=shapely.polygons(xy);tree=shapely.STRtree(tri)
def water_height(p):
 hit=tree.query(shapely.points(p),predicate='intersects');out=np.full(len(p),np.nan)
 for k,i in zip(*hit):
  t=xy[i];B=np.column_stack([t[1]-t[0],t[2]-t[0]])
  det=np.linalg.det(B)
  if abs(det)<1e-10:continue
  u,w=np.linalg.solve(B,p[k]-t[0])
  if min(u,w,1-u-w)<-1e-5:continue
  y=v[i,0,1]+(v[i,1,1]-v[i,0,1])*u+(v[i,2,1]-v[i,0,1])*w
  if not np.isfinite(out[k]) or y>out[k]:out[k]=y
 return out
rows=[];summary=[]
for ed in edges:
 k=ed['classification'];t=tags[str(ed['way_id'])]
 if not t.get('bridge') or t.get('bridge')=='no':continue
 if k['kind']=='inactive':continue
 ln=LineString(ed['geometry_xz']);d=np.linspace(0,ln.length,max(2,int(math.ceil(ln.length/8))+1));p=shapely.get_coordinates(shapely.line_interpolate_point(ln,d))
 rr=raw(p);gg=T.height(p);ww=water_height(p);wet=np.isfinite(ww)&np.isfinite(rr);nn=t.get('bridge:name') or t.get('name')
 for i,xz in enumerate(p):
  lon,lat=proj(xz[0]+CENTER[0],CENTER[1]-xz[1],inverse=True)
  rows.append([ed['id'],ed['way_id'],nn,round(float(d[i]),3),round(float(lon),9),round(float(lat),9),*np.round(xz,5),None if not np.isfinite(rr[i]) else round(float(rr[i]),3),round(float(gg[i]),3),None if not np.isfinite(ww[i]) else round(float(ww[i]),3)])
 summary.append({'edge':ed['id'],'osm_way':ed['way_id'],'name':nn,'length_m':ed['length_m'],'width_candidate_m':k['width_candidate_m'],'width_source':k['width_source'],'samples':len(d),'water_samples':int(wet.sum()),
  'raw_DSM_minus_rendered_T3_water_m_p50':round(float(np.median((rr-ww)[wet])),3) if wet.any() else None,'raw_DSM_minus_T3_water_max_m':round(float(np.max((rr-ww)[wet])),3) if wet.any() else None,
  'raw_DSM_minus_T3_water_pixels_le1m':int(((rr-ww)[wet]<=1).sum()) if wet.any() else None,'note':'DSM may measure mixed road/water pixels, T3 water approximate. No deck height or navigation clearance inferred.'})
with (H/'bridge-dsm-profile-evidence.csv').open('w',newline='',encoding='utf-8-sig') as f:
 wr=csv.writer(f);wr.writerow(['edge','osm_way','name','distance_m','longitude','latitude','world_x','world_z','raw_DSM_world_y','T2_world_y','T3_water_world_y']);wr.writerows(rows)
write(H/'bridge-dsm-profile-summary.json',{'source_T3_water_mesh_sha256':hashf(data),'profile_evidence':summary,'method':'Sample raw GLO30 at actual bridge centerline and find any current T3 water triangle at same XZ. All values world Y. Mixed pixels/approx water not survey. Never infer deck from this without independent evidence.'})
print('bridge edges',len(summary),'with water',sum(i['water_samples']>0 for i in summary),'raw DSM ~water',sum(i['raw_DSM_minus_T3_water_pixels_le1m'] or 0 for i in summary),'water pixels',sum(i['water_samples'] for i in summary),flush=True)
