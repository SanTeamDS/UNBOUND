"""Independent of animation implementation: actual LBS probes and triangle strain."""
from review_original import *
from scipy.spatial import cKDTree
def scalp(mode):
 v,n,p=pose(mode);fs=F
 # Full welded triangle broad-phase spatial hash by centroid and circumradius;
 # exclude shared vertices and triangle pairs already intersecting in bind pose.
 f=v[fs];cent=f.mean(1);rad=np.linalg.norm(f-cent[:,None],axis=2).max(1);tree=cKDTree(cent)
 lo=f.min(1);hi=f.max(1);pairs=[];eps=1.e-7
 for i in range(0,len(F),600):
  ids=np.arange(i,min(i+600,len(F)));nb=tree.query_ball_point(cent[ids],rad[ids]+rad.max(),workers=1)
  a=np.repeat(ids,[len(t) for t in nb]);b=np.concatenate(nb).astype(int);ok=(b>a)&(np.sum((cent[b]-cent[a])**2,axis=1)<(rad[a]+rad[b])**2)
  a,b=a[ok],b[ok];ok=np.all((hi[a]+eps>lo[b])&(hi[b]+eps>lo[a]),axis=1)
  a,b=a[ok],b[ok];ok=np.all(fs[a,:,None]!=fs[b,None,:],axis=(1,2))
  a,b=a[ok],b[ok]
  if len(a)==0:continue
  def edgehits(A,B):
   va=f[A];vb=f[B];n1=vb[:,1]-vb[:,0];n2=vb[:,2]-vb[:,0];hit=np.zeros(len(A),'?')
   for k in range(3):
    st=va[:,k];dr=va[:,(k+1)%3]-st;pvec=np.cross(dr,n2);det=np.sum(n1*pvec,axis=1)
    ok=np.abs(det)>1.e-15;inv=1/np.where(ok,det,1);tv=st-vb[:,0];u=np.einsum('ij,ij->i',tv,pvec)*inv;qv=np.cross(tv,n1)
    vv=np.einsum('ij,ij->i',dr,qv)*inv;t=np.einsum('ij,ij->i',n2,qv)*inv
    hit|=ok&(u>1.e-5)&(vv>1.e-5)&(u+vv<.99999)&(t>1.e-5)&(t<.99999)
   return hit
  ok=edgehits(a,b)|edgehits(b,a)
  if ok.any():pairs.extend(zip(a[ok].tolist(),b[ok].tolist()))
 return set(pairs)
def region(x):
 ax,y,z=abs(x[0]),x[1],x[2]
 if y>1.564:return 'face/head'
 if y<.15:return 'foot'
 if y<.780:return 'leg/knee'
 if y<.995:return 'pelvis/thigh'
 if ax>.69:return 'hand'
 if ax>.27:return 'arm'
 if ax>.145 and y>1.32:return 'shoulder'
 return 'trunk'
if __name__=='__main__':
 import argparse
 ap=argparse.ArgumentParser();ap.add_argument('--intersections',action='store_true');args=ap.parse_args()
 edges=np.unique(np.sort(np.vstack((F[:,[0,1]],F[:,[1,2]],F[:,[2,0]])),axis=1),axis=0);a,b=edges.T
 restedge=np.linalg.norm(V[a]-V[b],axis=1)
 reg=np.array([region(v) for v in (V[a]+V[b])*.5]);trireg=np.array([region(v) for v in V[F].mean(1)])
 mods=['rest','idle','walk','brace','seat'];report={};basepairs=set()
 for mode in mods:
  v,n,p=pose(mode);length=np.linalg.norm(v[a]-v[b],axis=1);ratio=length/np.maximum(restedge,1e-8)
  stats={r:dict(zip(['p01','p50','p99'],np.round(np.percentile(ratio[(reg==r)&(restedge>.001)],(1,50,99)),4).tolist())) for r in np.unique(reg)}
  fwd={}
  for k in ('Left','Right'):
   for nm in ('Hand','MiddleDistal','Foot'):
    ki=bi[k+nm];delta=np.linalg.norm(p[ki]-np.asarray(json.loads((QA/'driver-poses.json').read_text())[mode][k+nm]['p'])) if mode!='rest' else 0
    fwd[k+nm]=round(float(delta)*1000,3)
  report[mode]={'edge_factors':stats,'display_vs_driver_origins_mm':fwd}
  if args.intersections:
   pairs=scalp(mode);diff=pairs-basepairs if mode!='rest' else pairs
   if mode=='rest':basepairs=pairs
   regcount={}
   for t,u in diff:
    k='/'.join(sorted((trireg[t],trireg[u])));regcount[k]=regcount.get(k,0)+1
   report[mode].update(crossing_triangle_pairs=len(pairs),new_versus_bind=len(diff),locations=regcount)
   np.save(QA/('triangle-pairs-'+mode+'.npy'),np.asarray(sorted(diff),dtype='i4'));print(mode,len(pairs),len(diff),regcount,flush=True)
 (QA/'pose-report.json').write_text(json.dumps(report,indent=2))
 sheet('Origin-native-actions.jpg','UNBOUND   /   FOUR GAME POSES','Independent Godot player driver samples; CPU projection of the original new skin, not Android footage.',[(label,mode,28,(0,.92,0),1.99,3) for label,mode in [('Idle','idle'),('Walk','walk'),('Landing / brace','brace'),('Seated','seat')]])

