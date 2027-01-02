from tomsk_t17_vegetation import *
from scipy.spatial import cKDTree
import tomsk_t12_buildings as b
src=ROOT/'build/tomsk_t7_city_walk';er=b.gzj(src/'city-walk-edge-report.json.gz')
z=np.load(src/'city-walk-probes.npz');eo=z['edge_offsets'];ei=z['edge_ids'];idx=(eo[:-1]+eo[1:])//2
ok={e['edge'] for e in er if e['physical_probe_pass'] and e.get('policy_strict')}
idx=idx[np.isin(ei,list(ok))];path=z['xz'][idx]
res=BASE/RES;index=json.loads((res/'TomskT9Cells.index.json').read_text('utf8'))['cells'];raw=(res/'TomskT9Cells.pack').read_bytes();ex=set(json.loads((res/'TomskT10T13T9Excluded.json').read_text('utf8')))
plants=[];kinds=[];height=[]
for ref in index.values():
 for r in json.loads(gzip.decompress(raw[ref[0]:ref[0]+ref[1]])):
  if r[1] in ('tree','pine','shrub','verge_grass') and r[0] not in ex:plants.append([r[2],r[4]]);kinds.append(r[1]);height.append(r[5])
pt=np.asarray(plants);kind=np.asarray(kinds);height=np.asarray(height);tree=cKDTree(pt)
rows,rec=b.sources();polys=[b.S.Polygon(s[2][0],s[2][1:]) for rr in rows.values() for r in rr for s in r[-1]];bt=b.S.STRtree(polys)
keep=np.unique(np.floor(path/12),axis=0,return_index=True)[1];p=path[keep]
center=np.array([-2538.9,1099.5]);s=cKDTree(pt[kind=='pine']);ds=s.query(p,k=8)[0][:,-1];pi=np.argsort(ds)[:300]
tests=[('park_mixed',p[np.linalg.norm(p-center,axis=1)<600]),('pine_path',p[pi])]
out=[]
for name,qq in tests:
 best=None
 for q in qq:
  near=np.array(tree.query_ball_point(q,67),int)
  if len(near)<10:continue
  delta=pt[near]-q;dist=np.linalg.norm(delta,axis=1);ok=(dist>8)&(dist<62)&(height[near]>.65)&((height[near]<24)|(kind[near]=='pine'))
  near=near[ok];delta=delta[ok];dist=dist[ok]
  if len(near)<8:continue
  dirs=delta/dist[:,None]
  for a in range(12):
   d=np.array([math.cos(a*TAU/12),math.sin(a*TAU/12)]);vis=dirs@d>.83
   nn=near[vis];dd=dist[vis]
   if len(nn)<7:continue
   n=sum(kind[nn]=='pine');l=sum(kind[nn]=='tree');sh=sum(kind[nn]=='shrub');grass=sum(kind[nn]=='verge_grass')
   if name=='pine_path' and n<7:continue
   if name=='park_mixed' and (l<5 or sh<2):continue
   line=b.S.LineString([q,q+d*16]);ifcheck=bt.query(line,predicate='intersects')
   if len(ifcheck):continue
   sc=(min(l,14)*.9+min(sh,12)*.48+min(grass,15)*.20+min(n,20)*(1.08 if name=='pine_path' else .5))+min(n,l,4)*2+max(0,5-abs(float(np.median(dd))-24)*.22)
   if best is None or sc>best[0]:best=(sc,dict(name=name,kind='grass' if name=='park_mixed' else 'road',xz=q.tolist(),yaw=math.atan2(-d[0],-d[1]),camera_height=2.3,target_distance=30.0,target_height=3.0,near_counts=dict(tree=int(l),pine=int(n),shrub=int(sh),verge_grass=int(grass))))
 if best:out.append(best[1])
jwrite(D/'visual-fixture.json',out);print(json.dumps(out))
