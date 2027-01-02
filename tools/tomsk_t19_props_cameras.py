import sys,gzip,json,math,numpy as np
from pathlib import Path
sys.path.insert(0,'tools');import tomsk_t7_world_patch as w;import tomsk_t7_verify_district as vd
from shapely.geometry import Point,LineString,Polygon
s=w.Surfaces(use_t5_bridge=True);patches={int(k):w.MeshHeightIndex(vd.decode(v)) for k,v in json.loads((w.OUT.parent/'patch-district-opt'/'TomskT7Terrain.json').read_text('utf8')).items()}
def height(q):
 c=int(w.cell_ids(w.cell_coords([q]))[0]);y=np.nan if c not in patches else patches[c].query([q],tolerance=1e-5)[0]
 if not np.isfinite(y):y=s.sample(np.array([q]))['solid_y'][0]
 return float(y)
r=Path('.');t9=r/'docs/tomsk-t9-urban-fill';j=json.loads((t9/'TomskT9Cells.index.json').read_text('utf8')); props=[];tree=[]
with (t9/'TomskT9Cells.pack').open('rb') as f:
 for off,l,n in j['cells'].values():
  f.seek(off)
  for q in json.loads(gzip.decompress(f.read(l))):
   if q[1] in ('fence_wood','fence_iron','fence_mesh','street_lamp','bench'):props.append(q)
   elif q[1] in ('tree','pine'):tree.append(q)
roof=[]
for block in json.load(gzip.open('docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz','rt',encoding='utf8'))['tiles'].values():
 for rr in block:
  for ss in rr[-1]:roof.append(w.S.make_valid(Polygon(ss[2][0],ss[2][1:])))
bt=w.S.STRtree(roof);tq=np.array([[a[2],a[4]] for a in tree])
from scipy.spatial import cKDTree
ttree=cKDTree(tq)
def safe(a,b):
 if len(bt.query(LineString([a,b]).buffer(.15),predicate='intersects')):return False
 if not s.city.covers(Point(a)) or s.wet.intersects(Point(a)):return False
 d=np.linalg.norm(np.array(a)-b);test=np.linspace(a,b,max(3,int(d)+1))[1:-1]
 if np.min(ttree.query(test)[0],initial=100.)<.85:return False
 return True
fixtures=[]
fixtures.append(json.loads((r/'docs/tomsk-t9-urban-fill/furniture-fixture.json').read_text('utf8'))[0] | {'name':'t19_bench_readable'})
infra=[a for rr in json.load(gzip.open('docs/tomsk-t11-infrastructure/TomskT11Data.json.gz','rt',encoding='utf8'))['cells'].values() for a in rr]
def infra_cam(id,kind,dist,side,target_height):
 a=next(x for x in infra if x[0]==id);p=np.array([a[2],a[4]]);yaw=a[5];v=np.array([math.sin(yaw),math.cos(yaw)]);t=np.array([v[1],-v[0]])
 for side0 in (side,-side,side*.5,-side*.5,0.):
  q=p+v*dist+t*side0
  if not safe(q,p):continue
  y=height(q)+2.05;ty=a[3]+target_height;delta=p-q;yaw=math.atan2(-delta[0],-delta[1]); return {'name':'t19_'+kind,'kind':'infra','xz':q.tolist(),'camera_height':2.05,'camera_xyz':[float(q[0]),y,float(q[1])],'target_xyz':[float(p[0]),ty,float(p[1])],'yaw':yaw,'source':id}
 return None
for args in [('osm:n920043153','shelter_close',5.9,3.8,1.3),('osm:n1416111369','signal_close',6.5,2.4,2.2)]:
 a=infra_cam(*args)
 if a:fixtures.append(a)
# Find a wood fence with clear view in central city; choose site on actual sidewalk/road after visibility check.
for k in ('fence_wood','fence_iron'):
 found=False
 for a in sorted([a for a in props if a[1]==k and abs(a[2])<4500 and abs(a[4])<4000],key=lambda a:abs(a[2]+2600)+abs(a[4]-500)):
  p=np.array([a[2],a[4]]);yaw=a[6]-math.pi*.5;v=np.array([math.sin(yaw),math.cos(yaw)]);t=np.array([v[1],-v[0]])
  for sign in (-1.,1.):
   q=p+v*sign*4.2+t*1.6
   if not safe(q,p):continue
   y=height(q)+1.85
   if abs(y-(a[3]+1.85))>1.2:continue
   delta=p-q;fixtures.append({'name':'t19_'+k,'kind':'road','xz':q.tolist(),'camera_height':1.85,'camera_xyz':[float(q[0]),y,float(q[1])],'target_xyz':[float(p[0]),float(a[3]+.64),float(p[1])],'yaw':math.atan2(-delta[0],-delta[1]),'source':a[0]});found=True;break
  if found:break
print(json.dumps(fixtures,indent=2));(r/'docs/tomsk-t19-props/visual-fixture.json').write_text(json.dumps(fixtures,indent=2),encoding='utf8')
