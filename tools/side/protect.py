import numpy as np
# Keep thin cut faces from folding when the modifier's original triangulation is retained.
def protect(p,x,i):
 _,first,ids=np.unique(p,axis=0,return_index=True,return_inverse=True)
 ids=ids.ravel()
 tri=ids[i]
 a,b,c=p[i].transpose(1,0,2)
 normal=np.cross(b-a,c-a)
 axis=np.cross(normal,[1.,0.,0.])
 coeff=np.column_stack([np.sum(axis*v,1) for v in (b-c,c-a,a-b)])
 # dot(new_normal,normal) is affine in the three X offsets
 limit=-.92*np.sum(normal*normal,1)
 shift=x[first,0].astype(float)-p[first,0]
 free=np.abs(shift)>0
 weight=coeff*free[tri]
 denom=(weight**2).sum(1)
 limit+=3.1e-8*np.abs(weight).sum(1)
 for step in range(60):
  gap=limit-(coeff*shift[tri]).sum(1)
  active=np.where((gap>0)&(denom>0))[0]
  if not len(active):break
  for f in active:
   j=tri[f]
   shift[j]+=weight[f]*max(0.,limit[f]-coeff[f]@shift[j])/denom[f]
 print('guard',len(active),abs(shift[ids]+p[:,0]-x[:,0]).max())
 x[:,0]=p[:,0]+shift[ids]


