from window import *
m.data=m.data.copy()
from scipy.ndimage import gaussian_filter1d

covers=np.load(H/'covers.npz')
def append(name,parts,color,rough):
 P=[];N=[];I=[];off=0
 for p,idx in parts:
  a,b,c=p[idx].transpose(1,0,2)
  face=np.cross(b-a,c-a)
  normal=sum(np.column_stack([np.bincount(j,w,minlength=len(p)) for w in face.T]) for j in idx.T)
  normal/=np.maximum(np.linalg.norm(normal,axis=1,keepdims=True),1e-14)
  P.append(p);N.append(normal);I.append(idx+off);off+=len(p)
 mat=dict(name=name,doubleSided=True,pbrMetallicRoughness=dict(baseColorFactor=color,metallicFactor=0,roughnessFactor=rough))
 if color[-1]<1:mat.update(alphaMode='BLEND',doubleSided=False)
 d=m.d
 def store(array,kind):
  blob=np.vstack(array).astype('<u2' if kind=='SCALAR' else '<f4')
  v=dict(buffer=0,byteLength=blob.nbytes,byteOffset=len(m.data)-m.base)
  m.data.extend(blob.tobytes());m.data.extend(b'\0'*(-len(m.data)%4))
  d['bufferViews'].append(v)
  ac=dict(bufferView=len(d['bufferViews'])-1,count=blob.size if kind=='SCALAR' else len(blob),componentType=5123 if kind=='SCALAR' else 5126,type=kind)
  if kind=='VEC3':ac.update(min=blob.min(0).tolist(),max=blob.max(0).tolist())
  d['accessors'].append(ac)
  return len(d['accessors'])-1
 d['meshes'][0]['primitives'].append(dict(material=len(d['materials']),indices=store(I,'SCALAR'),attributes=dict(POSITION=store(P,'VEC3'),NORMAL=store(N,'VEC3'))))
 d['materials'].append(mat)

parts=[]
for group in [78,150,2009,2422]:
 e=edges[gid[edges[:,0]]==group]
 comp=connected_components(coo_matrix((np.ones(len(e)),e.T),shape=g.shape),directed=False)[1]
 for label in np.unique(comp[e[:,0]]):
  q=coords[comp==label]
  side=np.sign(q[0,0])
  outer=abs(q[:,0]).max()>abs(coords[e.ravel(),0]).max()-.002
  from scipy.spatial import ConvexHull
  hull=ConvexHull(coords[gid==group,1:])
  eq=hull.equations
  center=coords[gid==group,1:].mean(0)
  size=240
  angle=np.arange(size)*2*np.pi/size
  ray=np.c_[np.sin(angle),np.cos(angle)]
  def inset(offset):
   d=-(center@eq[:,:2].T+eq[:,2]+offset)
   return np.min(d/np.maximum(ray@eq[:,:2].T,.000001),axis=1)
  quarter=group in (78,2422)
  offset=.018 if not quarter else .021+.015*np.maximum(-eq[:,0],0)**2
  inner=gaussian_filter1d(inset(offset),2.5,mode='wrap')
  outer_r=gaussian_filter1d(inset(.00025),1,mode='wrap')
  yz=np.vstack([center+ray*radius[:,None] for radius in (inner,(inner+outer_r)*.5,outer_r)])
  # Sample the original convex and concave glass faces separately.
  tris=points[f[groups[f[:,0]]==group]].astype(float)
  a,b,c=tris.transpose(1,0,2)
  u=b-a;v=c-a
  det=u[:,1]*v[:,2]-u[:,2]*v[:,1]
  fit=[]
  for chunk in np.array_split(yz,32):
   h,z=(chunk[:,None,:]-a[:,1:]).transpose(2,0,1)
   t=(h*v[:,2]-z*v[:,1])/(det+1e-18)
   r=(z*u[:,1]-h*u[:,2])/(det+1e-18)
   proj=a[:,0]+t*u[:,0]+r*v[:,0]
   sign=side if outer else -side
   fit.extend(sign*np.max(np.where((t>=0)&(r>=0)&(t+r<=1),sign*proj,-100),axis=1))
  fit=np.array(fit)
  valid=abs(fit)<2
  if not valid.all():fit[~valid]=fit[valid][cKDTree(yz[valid]).query(yz[~valid])[1]]
  extrap=2*fit[size:size*2]-fit[:size]
  fit[2*size:]=np.clip(fit[2*size:],extrap-.001,extrap+.001)
  p=np.c_[fit+side*(.0016 if outer else -.0016),yz]
  z=np.arange(size*2);w=z//size*size+(z+1)%size
  idx=np.vstack((np.c_[z,w,w+size],np.c_[z,w+size,z+size]))
  if (side<0)==outer:idx=idx[:,::-1]
  parts.append((p,idx))
append('Sport_Frit',parts,[.006,.008,.011,1],.74)
parts=[]
for k in covers:
 if k.startswith('C6_Tail') and k.endswith('_v'):
  parts.append((covers[k],covers[k[:-1]+'f']))
append('Sport_ClearLens',parts,[.12,.15,.18,.15],.105)
d=m.d
d['buffers'][0]['byteLength']=len(m.data)-m.base
struct.pack_into('<I',m.data,m.base-8,len(m.data)-m.base)
s=json.dumps(d,separators=(',',':')).encode();s+=b' '*(-len(s)%4)
out=m.data[:12]+struct.pack('<I4s',len(s),b'JSON')+s+m.data[m.base-8:]
struct.pack_into('<I',out,8,len(out))
(H/'detail.glb').write_bytes(out)








