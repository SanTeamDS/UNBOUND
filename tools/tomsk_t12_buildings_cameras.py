from tomsk_t12_buildings import *
import math
rows,rec=sources();geoms=[];sid=[]
for rr in rows.values():
 for r in rr:
  for sl in r[-1]:geoms.append(Polygon(sl[2][0],sl[2][1:]));sid.append(r[0])
tree=S.STRtree(geoms);gcent=np.array([[g.centroid.x,g.centroid.y] for g in geoms]);st=np.array([style(rec[s])[0][0] for s in sid])
src=ROOT/'build/tomsk_t7_city_walk';er=gzj(src/'city-walk-edge-report.json.gz')
z=np.load(src/'city-walk-probes.npz');eo=z['edge_offsets'];ei=z['edge_ids'];idx=(eo[:-1]+eo[1:])//2;p=z['xz'][idx]
okids={e['edge'] for e in er if e['physical_probe_pass'] and e.get('policy_strict')}
ground=np.isin(ei,list(okids)) & ~(z['wet'][idx]|z['body'][idx])
from scipy.spatial import cKDTree
o=np.flatnonzero(ground);ix=np.unique(np.floor(p[o]/18),axis=0,return_index=True)[1];o=o[ix]
q=p[o];ds=np.stack([cKDTree(gcent[st==j]).query(q)[0] for j in [2,3,4,5,6]],axis=1)
d_cost=np.sort(ds,axis=1)[:,:4].mean(1)+np.minimum(ds[:,0],100)*.3
wids=o[np.argsort(d_cost)[:420]]
out=[]
for center,radius,typ in [((-3200,-5300),210,'city'),((-3425,581),145,'wood'),((-2690,2210),150,'mixed'),((0,0),0,'rich')]:
 best=None
 for i in (wids if typ=='rich' else np.flatnonzero(ground&(np.linalg.norm(p-center,axis=1)<radius))[::2]):
  q=p[i];pt=S.Point(q);near=tree.query(pt,predicate='dwithin',distance=105)
  if tree.query(pt,predicate='dwithin',distance=1.5).size:continue
  visible=[]
  for j in near:
   delta=gcent[j]-q;dist=np.linalg.norm(delta)
   if dist<12 or dist>97 or st[j] in (0,7,8,9,10,11,13):continue
   line=S.LineString([q,q+delta*.98]);hits=tree.query(line,predicate='intersects')
   if any(sid[h]!=sid[j] for h in hits):continue
   visible.append((j,delta/dist,dist))
  for j,d,dist in visible:
   if typ=='wood' and st[j]!=4:continue
   if typ=='city' and st[j]!=2:continue
   seen=[(k,dd) for k,v,dd in visible if v@d>.875]
   vals={st[k] for k,dd in seen};score=4*len(vals)+3*int(4 in vals and typ=='wood')+min(5,len(seen))-.09*abs(dist-34)
   if typ=='rich':score+=2*int(2 in vals)+min(len(seen),8)*.21
   if typ=='city':score+=min(2,rec[sid[j]]['height']/14)
   if best is None or score>best[0]:best=(score,dict(name=typ,xz=q.tolist(),edge=int(ei[i]),height=3.0,yaw=math.atan2(-d[0],-d[1]),target=sid[j],nearby=[dict(id=sid[k],distance=round(dd,1),type=rec[sid[k]]['type'],height=rec[sid[k]]['height'],mat=rec[sid[k]]['tags'].get('building:material'),rgb=rec[sid[k]]['tags'].get('building:colour'),style=int(st[k])) for k,dd in sorted(seen,key=lambda n:n[1])][:8]))
 if best:out.append(best[1])
jwrite(D/'street-view-fixtures.json',out);print(json.dumps(out,ensure_ascii=True))
