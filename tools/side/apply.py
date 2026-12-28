from stats import *
def unit(v):
 return v/np.maximum(np.linalg.norm(v,axis=1,keepdims=True),1e-14)
def normals(p,i):
 x,y,z=p[i].transpose(1,0,2)
 f=np.cross(y-x,z-x)
 return f,unit(sum(np.column_stack([np.bincount(j,w,minlength=len(p)) for w in f.T]) for j in i.T))
for k,arr in np.load(H/'retopo.npz').items():
 x,n,i=old.part(k)
 p=x.astype(float)
 j=arr[:,0].astype(int)
 x[j,0]+=arr[:,1]*A[0,0]
 d,r=tree.query(p[j])
 exact=d<1e-6
 err=np.abs(arr[exact,1]-(a[r[exact],3]-a[r[exact],0]))
 if len(err):print('error',k,len(err),np.percentile(err,[50,99,100]))
 from protect import protect
 protect(p,x,i)
 m=np.abs(p[:,0]-x[:,0])>0
 u,v=normals(p,i)
 w,z=normals(x.astype(float),i)
 tang=np.cross(v,z)
 ok=(np.linalg.norm(tang,axis=1)>1e-7)&(np.sum(v*z,axis=1)>0)
 # Rotate split normals with the local area-weighted surface.
 n[ok]=unit(n[ok]+np.cross(tang[ok],n[ok])+np.cross(tang[ok],np.cross(tang[ok],n[ok]))/(1+np.sum(v[ok]*z[ok],axis=1,keepdims=True)))
 # Blend the old partial split in the lower door highlight. Keep shut lines sharp.
 if k=='Sport_Paint':
  select=(abs(x[:,1]-.414)<.003)&(x[:,2]>-.54)&(x[:,2]<.13)&(abs(x[:,0])>.83)&(x[:,0]*n[:,0]>.75)
  _,groups=np.unique(x[select],axis=0,return_inverse=True)
  mean=unit(np.column_stack([np.bincount(groups.ravel(),w) for w in n[select].T]))
  n[select]=mean[groups.ravel()]
 flip=np.sum(unit(u)*unit(w),1)<0
 print(k,m.sum(),arr[:,1].min(),arr[:,1].max(),'flip',flip.sum(),'max area',np.linalg.norm(u[flip],axis=1).max(initial=0),'bounds',np.max(abs(x.min(0)-p.min(0))),np.max(abs(x.max(0)-p.max(0))))
 assert np.isfinite(n).all()

for k,p in old.parts.items():
 x=old.part(k)[0]
 old.d['accessors'][p['attributes']['POSITION']].update(min=x.min(0).tolist(),max=x.max(0).tolist())
s=json.dumps(old.d,separators=(',',':')).encode()
s+=b' '*(-len(s)%4)
out=old.data[:12]+struct.pack('<I4s',len(s),b'JSON')+s+old.data[old.base-8:]
struct.pack_into('<I',out,8,len(out))
(H/'after.glb').write_bytes(out)



