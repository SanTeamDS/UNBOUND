from stats import A,old,np,H,tree,a
selected={}
for k in old.parts:
 x,n,i=old.part(k)
 p=(x-A[3])@np.linalg.inv(A[:3])
 u,h,z=(p/np.array([-.89,.89,.89])).T
 y=z+.09443360567/.89
 mask=(abs(u)>.751)&(h<1.151)&(y>-1.26)&(y<1.21)
 if not mask.any():continue
 active=np.zeros(len(x),bool);active[i]=True
 mask&=active
 if 'Paint' not in k:
  mask&=h<1.096
  mask&=tree.query(x)[0]<.032
 indices=np.where(mask)[0]
 print(k,len(indices),p[indices].min(0),p[indices].max(0))
 selected[k]=np.column_stack((indices,u[indices],y[indices],h[indices]))
np.savez(H/'query.npz',**selected)
