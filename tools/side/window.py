from mesh import *
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
m=Mesh(H/'after.glb')
x,n,i=m.part('Sport_Obsidian')
y,v,j=m.part('Sport_Automotive_Glass')
points=np.vstack((x,y))
f=np.vstack((i.astype(int),j.astype(int)+len(x)))
_,inv=np.unique(points,axis=0,return_inverse=True)
ids=inv.ravel()[f]
g=coo_matrix((np.ones(ids.size),(ids.ravel(),np.roll(ids,1,1).ravel())),shape=(inv.max()+1,)*2)
groups=connected_components(g,directed=False)[1][inv.ravel()]
for idx in np.unique(groups[len(x):]):
 p=points[groups==idx]
 print(idx,len(p),(groups[:len(x)]==idx).sum(),np.r_[p.min(0),p.max(0)].round(3))
from collections import Counter
edges=Counter(tuple(sorted((a,b))) for tri in ids[len(i):] for a,b in zip(tri,np.roll(tri,1)))
edges=np.array([k for k,v in edges.items() if v==1])
coords,first=np.unique(points,axis=0,return_index=True)
gid=groups[first]
for group in [78,150,398,1098,2009,2422]:
 e=edges[gid[edges[:,0]]==group]
 print(group,len(e),np.unique(np.bincount(e.flatten()),return_counts=True),np.percentile(np.linalg.norm(coords[e[:,0]]-coords[e[:,1]],axis=1),[0,50,100]))
