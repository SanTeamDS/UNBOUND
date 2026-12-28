from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
exec(open("tools/hatch/convert.py").read().split("assert all(")[0])
for k in [34,49,51,54,55]:
 p=points(k)-shift
 f=read(part(k)["indices"]).reshape(-1,3)
 _,ids=np.unique(p.round(5),axis=0,return_inverse=True)
 f=ids.ravel()[f]
 g=coo_matrix((np.ones(f.size),(f.ravel(),np.roll(f,1,1).ravel())),shape=(ids.max()+1,)*2)
 groups=connected_components(g,directed=False)[1][ids.ravel()]
 for j in np.unique(groups):
  q=p[groups==j];c=(q.max(0)+q.min(0))/2
  if k==34 or (-.64<c[0]<-.2 and .9<c[1]<1.32 and -.22<c[2]<.0): print(k,j,len(q),c.round(3),np.ptp(q,axis=0).round(3))

