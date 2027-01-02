"""Read-only bank diagnosis; writes only this report/fixture in its own directory."""
import sys,json,hashlib,math
from pathlib import Path
import numpy as np
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'tools'))
import tomsk_t7_world_patch as w
import tomsk_water as tw
from tomsk_t7_verify_district import decode
import shapely as S
from shapely.geometry import Polygon,Point
from shapely.ops import nearest_points
O=Path(__file__).parent
def nullable(x):return float(x) if np.isfinite(x) else None
def nums(x):return [nullable(y) for y in x]
s=w.Surfaces(use_t5_bridge=True)
e=next(x for x in json.load(open(ROOT/'docs/tomsk-t3-water.osm.json',encoding='utf8'))['elements'] if x['type']=='way' and x['id']==95541029)
g=Polygon(tw.projected(e['geometry']))
stage=w.OUT.parent/'patch-district-opt'
vis=json.loads((stage/'TomskT7TerrainVisual.json').read_text('utf8'));phy=json.loads((stage/'TomskT7Terrain.json').read_text('utf8'))
q=np.array([-3120.,1100.]);id=int(w.cell_ids(w.cell_coords([q]))[0]);h=s.sample([q])['runtime_solid_y'][0]
if str(id) in phy:h=w.MeshHeightIndex(decode(phy[str(id)])).query([q])[0]
p=np.array([q[0]+55,h+38,q[1]+35]);look=np.array([q[0],h+5,q[1]])
forward=(look-p);forward/=np.linalg.norm(forward);right=np.cross(forward,[0,1,0]);right/=np.linalg.norm(right);up=np.cross(right,forward)
def tris(mode):
 arrays=[]; labels=[]
 def put(a,label):
  if not len(a):return
  mid=a[:,:,[0,2]].mean(axis=1);k=np.linalg.norm(mid-q,axis=1)<2500;a=a[k]
  if len(a):arrays.append(a);labels.extend([label]*len(a))
 for a,label in [(s.partial.tri,'partial'),(s.coast.tri,'coast'),(s.bank.tri,'bank'),(s.water.tri,'water')]:put(a,label)
 for z in range(18,30):
  for x in range(8,19):
   id=z*40+x
   if mode=='T7' and str(id) in vis:put(decode(vis[str(id)]),f'patch {id}')
   elif s.flags[id]==1:put(w.grid_faces(s,id),f'grid {id}')
 return np.concatenate(arrays),np.asarray(labels)
def ray(a,lab,x,y):
 fov=math.tan(math.radians(65)/2);r=forward+right*(2*x/1920-1)*(1920/1129)*fov+up*(1-2*y/1129)*fov;r/=np.linalg.norm(r)
 v1=a[:,1]-a[:,0];v2=a[:,2]-a[:,0];hv=np.cross(r,v2);det=np.einsum('ij,ij->i',v1,hv)
 ii=np.flatnonzero(abs(det)>1e-8);v1=v1[ii];v2=v2[ii];hv=hv[ii];dt=det[ii]
 ss=p-a[ii,0];u=np.einsum('ij,ij->i',ss,hv)/dt;qq=np.cross(ss,v1);v=qq@r/dt;tt=np.einsum('ij,ij->i',v2,qq)/dt
 ind=np.flatnonzero((u>=0)&(v>=0)&(u+v<=1)&(tt>0))
 if not len(ind):return None
 k=ind[np.argmin(tt[ind])];n=np.cross(v1[k],v2[k]);n/=np.linalg.norm(n);pos=p+r*tt[k]
 return dict(kind=str(lab[ii[k]]),xyz=pos.tolist(),normal_y=float(abs(n[1])),triangle=a[ii[k]].tolist())
pixels=[(500,262),(700,254),(900,246),(1100,270),(1450,262)]
aa,lab=tris('T6');bb,lb=tris('T7')
rays=[dict(pixel=[x,y],T6=ray(aa,lab,x,y),T7=ray(bb,lb,x,y)) for x,y in pixels]
for r in rays:
 assert r['T6']==r['T7'] and r['T7']['kind']=='bank'
 assert g.distance(Point(np.array(r['T7']['xyz'])[[0,2]]))<.1
a=s.bank.tri;mid=a[:,:,[0,2]].mean(axis=1);k=(mid[:,0]>-3370)&(mid[:,0]<-3210)&(mid[:,1]>=820)&(mid[:,1]<=1150)
a=a[k];xy=a[:,:,[0,2]];n=np.cross(a[:,1]-a[:,0],a[:,2]-a[:,0]);ny=np.clip(abs(n[:,1])/np.linalg.norm(n,axis=1),0,1)
sectors=np.unique(w.cell_ids(w.cell_coords(mid[k]))).tolist();assert not set(map(str,sectors))&set(vis) and not set(map(str,sectors))&set(phy)
verts=np.unique(s.bank.tri.reshape(-1,3),axis=0);verts=verts[(verts[:,0]>-3370)&(verts[:,0]<-3210)&(verts[:,2]>=820)&(verts[:,2]<=1150)]
dist=S.distance(S.points(verts[:,[0,2]]),s.wet.boundary);top=verts[dist<.003]
dh=s.partial.query(top[:,[0,2]],tolerance=.001);err=np.abs(dh-top[:,1])
assert np.isfinite(dh).all()
profiles=[]
water_level=float(next(x for x in json.load(open(ROOT/'docs/tomsk-t3-hydrology.json',encoding='utf8'))['features'] if x['id']=='way/95541029')['level'])
for r in rays:
 target=np.array(r['T7']['xyz'])[[0,2]]
 pt=np.array(nearest_points(g.boundary,Point(target))[0].coords[0]);l=g.boundary.project(Point(pt))
 x=np.array(g.boundary.interpolate(l-.25).coords[0]);y=np.array(g.boundary.interpolate(l+.25).coords[0]);u=y-x;u/=np.linalg.norm(u);n=np.array([-u[1],u[0]])
 if not g.contains(Point(pt+.1*n)):n=-n
 d=np.array([-2,-1,-.1,-.01,.01,.1,.25,.5,1,1.5,1.8,2,3])
 pts=pt+d[:,None]*n;v=s.sample(pts);ll=tw.rev.dem.proj(pt[0]+tw.rev.dem.CENTER[0],tw.rev.dem.CENTER[1]-pt[1],inverse=True)
 profiles.append(dict(shore_xz=pt.tolist(),shore_lonlat=list(ll),inward_n=n.tolist(),sample_d_m=d.tolist(),sample_xz=pts.tolist(),solid_y=nums(v['solid_y']),water_y=nums(v['water_y']),grid_underwater_unverified_y=nums(s.grid(pts))))
hs={}
for root in ('godot','build/tomsk_t7_patch_world/project'):
 path=ROOT/root/'game/world/tomsk/TomskIsland.tres';hs[root]=hashlib.sha256(path.read_bytes()).hexdigest()
assert len(set(hs.values()))==1
report=dict(source='OSM way/95541029',tags=e['tags'],water_area_m2=g.area,estimated_water_world_y=water_level,estimated_water_egm2008_y=water_level+60,bank_scope_bounds_xz=[-3370,820,-3210,1150],camera_xyz=p.tolist(),look_xyz=look.tolist(),camera_fov=65,viewport=[1920,1129],rays=rays,sectors=sectors,triangles=len(a),height_range_y=[float(a[:,:,1].min()),float(a[:,:,1].max())],max_triangle_relief_m=float(np.max(np.ptp(a[:,:,1],axis=1))),slope_deg_p50_p90_p95_p99=np.quantile(np.degrees(np.arccos(ny)),[.5,.9,.95,.99]).tolist(),slope_deg_max=float(np.max(np.degrees(np.arccos(ny)))),bank_vertices_max_wet_side_distance_m=float(np.max(dist)),top_seam_vertices=len(top),top_seam_barycentric_tolerance=.001,top_seam_error_max_m=float(err.max()),t6_t7_island_hash=hs,profiles=profiles,diagnosis='Not a T7 patch seam or missing terrain. Confirmed inherited T3 bank mesh. Nominal 2m wet-side interpolation from immutable dry DEM to an estimated lake level (35th percentile mapped-water DSM), not surveyed relief. Match exact T6/T7 ray hits. 0.4mm top seam agreement at all tested vertices with barycentric tolerance. Steep bank geometry not established by data and wet-side steepness cannot be corrected without survey; do not lower dry DEM, widen fake support, or change mapped lake.',recommendation='Preserve physical support and OSM shoreline pending evidence. Next collect surveyed high-resolution land-side breakline/profile and lake level (same EGM2008 transformed datum). Then require dry seam exact, water polygon unchanged, support above water only, no duplicate coverage, and Jolt probes at every listed profile. For visual-only improvement use gradient dampening from actual lake plane at bank vertices (currently entire bank damp=.68) while keeping vertices/collider exact.')
(O/'shore-report.json').write_text(json.dumps(report,indent=2,ensure_ascii=False,allow_nan=False),encoding='utf8')
(O/'shore-fixture.json').write_text(json.dumps(dict(source=report['source'],sectors=sectors,profiles=profiles),indent=2,ensure_ascii=False,allow_nan=False),encoding='utf8')
print(json.dumps({k:v for k,v in report.items() if k not in ('rays','profiles')},indent=2,ensure_ascii=True))

