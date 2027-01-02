"""Pick a reproducible street-level view from actual visible-route poses."""
from tomsk_t13_pedestrians import *
from scipy.spatial import cKDTree
def at(r,t):
 p=np.asarray(r['p']);ss=np.r_[0,np.cumsum(np.linalg.norm(np.diff(p[:,[0,2]],axis=0),axis=1))]
 L=ss[-1];id=r['id'];speed=1.1+id%11*.043;m=L/speed;P=2*(m+1.6);tt=(t+((id*2654435761)%100000)*.001*P)%P
 back=tt>=m+1.6;u=tt-(m+1.6) if back else tt
 v=np.clip(u/m,0,1);a=min(.6/m,.12);f=1/(1-a)
 v=f*v*v/(2*a) if v<a else 1-f*(1-v)*(1-v)/(2*a) if v>1-a else f*(v-a*.5)
 return np.array([np.interp(L*(1-v if back else v),ss,p[:,i]) for i in [0,2]])
def main():
 idx=read(DOC/'TomskT13People.index.json');bb=(DOC/'TomskT13People.pack').read_bytes();rs=[r for o,n,c in idx['cells'].values() for r in json.loads(bb[o:o+n])]
 times=[0,5.75,10,15,20,30];pts=np.array([[at(r,t) for r in rs] for t in times]);kd=cKDTree(pts[1]);top=[]
 for i,r in enumerate(rs):
  pp=np.array(r['p'])[:,[0,2]]
  for o in (pp[0],pp[len(pp)//2],pp[-1]):
   ids=kd.query_ball_point(o,26)
   if len(ids)<2:continue
   for j in ids:
    for jj in ids:
     if j>=jj:continue
     between=pts[1,j]-pts[1,jj]
     if not 3.8<np.linalg.norm(between)<14:continue
     direction=(pts[1,j]+pts[1,jj])*.5-o
     direction/=max(.0001,np.linalg.norm(direction))
     dd=pts[:,[j,jj],:]-o;fw=np.dot(dd,direction);lateral=np.abs(dd[:,:,0]*direction[1]-dd[:,:,1]*direction[0])
     good=(fw>4)&(fw<28)&(lateral<fw*.51)
     if not good[1,:].all():continue
     score=np.min(good.sum(axis=1))*5+good.sum()+4-min(np.max(fw[1])*.16,3)+min(1.0,abs(lateral[1,0]+lateral[1,1])*.1)
     top.append((score,o.copy(),direction.copy(),j,jj, r['id']))
 top.sort(key=lambda t:-t[0])
 edges={e['id']:e for e in read(G/'edges.json.gz')};hard,deco,rad,_=obstacles(edges);treeT,fids,_=__import__('tomsk_t13_pedestrians_t11').features()
 for score,o,dir,j,jj,eid in top:
  lines=[S.LineString([o,p]) for pair in pts[:,[j,jj],:] for p in pair]
  if any(len(hard.query(line,predicate='intersects')) for line in lines):continue
  ok=True
  for line in lines:
   hits=deco.query(line,predicate='dwithin',distance=float(rad.max())+.1)
   if len(hits) and (S.distance(deco.geometries.take(hits),line)<=rad[hits]+.1).any():ok=False;break
   if len(treeT.query(line,predicate='dwithin',distance=.70)):ok=False;break
  if ok:
   rr={'name':'t13_mapped_walkers','kind':'road','xz':o.tolist(),'yaw':float(math.atan2(-dir[0],-dir[1])),'camera_height':2.1,'verified_at_seconds':times,'walkers':[rs[j]['id'],rs[jj]['id']],'camera_edge':eid,'poses_at_5p75_xz':pts[1,[j,jj],:].tolist(),'score':float(score)}
   (DOC/'T13-showcase.json').write_text(json.dumps(rr,indent=2)+'\n');print(rr);return
 raise ValueError('no geometrically clear candidate')
if __name__=='__main__':main()
