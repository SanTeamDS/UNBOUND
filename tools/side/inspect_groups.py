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
 if k=="Sport_Obsidian":np.save("comb.npy",np.isin(np.bincount(ids)[ids],[10256,10308]))
 sel=np.load('query.npz')[k][:,0].astype(int)
 match=np.zeros(len(x),bool);match[sel]=1
 for j in np.unique(ids[sel]):
  p=x[ids==j]
  if p[:,0].max()<0:continue
  if len(p)>10:print(j,len(p),match[ids==j].sum(),np.r_[p.min(0),p.max(0)].round(3))


