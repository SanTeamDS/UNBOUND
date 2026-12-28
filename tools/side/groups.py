from stats import *
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
for k in old.parts:
 x,n,i=old.part(k)
 _,inv=np.unique(x,axis=0,return_inverse=True)
 f=inv.ravel()[i]
 g=coo_matrix((np.ones(f.size),(f.ravel(),np.roll(f,1,1).ravel())),shape=(inv.max()+1,)*2)
 ids=connected_components(g,directed=False)[1][inv.ravel()]
 mask=(abs(x[:,0])>.668)&(x[:,1]<1.025)&(x[:,2]>-1.216)&(x[:,2]<.983)
 if not mask.any():continue
 print(k)
 groups={}
 for idx in np.unique(ids[mask]):
  p=x[ids==idx]
  if p[:,0].max()<0:continue
  label=tuple(np.round(np.r_[p.min(0),p.max(0)],1))
  groups.setdefault(label,[]).append(len(p))
 for key,vals in sorted(groups.items(),key=lambda z:-sum(z[1]))[:12]: print(len(vals),sum(vals),np.array(key))
