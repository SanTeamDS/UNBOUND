from mesh import *
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
for k in list(old.parts)[:4]:
 x,n,i=old.part(k)
 _,inv=np.unique(x,axis=0,return_inverse=True)
 f=inv.ravel()[i]
 g=coo_matrix((np.ones(f.size),(f.ravel(),np.roll(f,1,1).ravel())),shape=(inv.max()+1,)*2)
 ids=connected_components(g,directed=False)[1][inv.ravel()]
 count=np.bincount(ids[i[:,0]])
 print(k)
 for idx in count.argsort()[-8:]:
  p=x[ids==idx]
  print(idx,count[idx],np.r_[p.min(0),p.max(0)].round(3))
