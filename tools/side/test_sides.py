from mesh import H, Mesh, target, old, np
from sys import argv
m=Mesh(H/'detail.glb' if '--preview' in argv else target)
assert old.d['materials']==m.d['materials'][:-2] and old.d['nodes']==m.d['nodes']
assert old.d['meshes'][1:]==m.d['meshes'][1:]
assert all(m.parts[k]==p for k,p in old.parts.items())
for k in ('Sport_Frit','Sport_ClearLens'):
 x,n,i=m.part(k)
 a,b,c=x[i].astype(float).transpose(1,0,2)
 assert np.min(np.sum(np.cross(b-a,c-a)*n[i].mean(1),axis=1))>0
 assert np.max(abs(np.linalg.norm(n,axis=1)-1))<.0001
 print(k,len(i),'triangles')
regions={'Sport_'+k for k in ('Paint','Obsidian','Satin_Polymer','Steel','Graphite')}
total=0
for k in old.parts:
 p,n,i=old.part(k)
 x,v,j=m.part(k)
 assert np.array_equal(i,j) and np.array_equal(p[:,1:],x[:,1:])
 if k not in regions:
  assert np.array_equal(p,x) and np.array_equal(n,v)
  continue
 changed=x[:,0]!=p[:,0]
 q=p[changed]
 assert abs(q[:,0]).min()>.66 and q[:,1].max()<.94
 assert abs(x-p).max()<.11 and np.isfinite(v).all()
 assert np.max(abs(np.linalg.norm(v,axis=1)-1))<.0001
 def areas(a):
  t,b,c=a[i].astype(float).transpose(1,0,2)
  return np.cross(b-t,c-t)
 u,w=areas(p),areas(x)
 assert np.min(np.sum(u*w,axis=1))>=0
 assert not np.any((np.linalg.norm(w,axis=1)==0)&(np.linalg.norm(u,axis=1)>0))
 print(k,len(q),int((q[:,0]<0).sum()),int((q[:,0]>0).sum()))
 total+=len(q)
for mesh in old.d['meshes'][1:]:
 for part in mesh['primitives']:
  for j in [part['indices'],*part['attributes'].values()]:
   assert np.array_equal(old.arr(j),m.arr(j))
print(total,'modified vertices, zero flipped or newly collapsed triangles')

