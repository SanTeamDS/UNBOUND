from mesh import *
pairs=np.load(H/'pair.npz')
v=pairs['C1_Sport_exterior_body'][:,:3]
x=old.part('Sport_Paint')[0]
t=cKDTree(x)
A=np.vstack((np.eye(3),np.zeros(3)))
v=np.c_[v,np.ones(len(v))]
for tol in [.0008,.0001,.000005]:
 d,j=t.query(v@A)
 ok=d<tol
 A=np.linalg.lstsq(v[ok],x[j[ok]],rcond=None)[0]
print(A,ok.sum())
a=np.concatenate(list(pairs.values()))
a=np.concatenate(list(np.load("ev.npz").values()))
tree=cKDTree(a[:,:3]@A[:3]+A[3])
for k in old.parts:
 x,n,i=old.part(k)
 d,j=tree.query(x)
 mask=(abs(x[:,0])>.668)&(x[:,1]<1.025)&(x[:,2]>-1.216)&(x[:,2]<.983)
 if mask.any():print(k,mask.sum(),(d[mask]<1e-5).sum(),np.percentile(d[mask],[50,80,95,100]))

