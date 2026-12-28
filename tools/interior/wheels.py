import json,struct,numpy as np
from pathlib import Path
from scipy.spatial import cKDTree
H=Path(__file__).parent
view=H.parents[1]/'godot/vehicles/unbound/view'
data=bytearray((H/'original.glb').read_bytes())
a=struct.unpack_from('<I',data,12)[0]
d=json.loads(data[20:20+a])
base=28+a
def unpack(j):
 x=d['accessors'][j]
 v=d['bufferViews'][x['bufferView']]
 return np.frombuffer(data,{5125:'<u4',5123:'<u2',5126:'<f4'}[x['componentType']],x['count']*(3 if x['type']=='VEC3' else 1),base+v['byteOffset']+x.get('byteOffset',0)).reshape((-1,3))
old=np.load(H/'old.npy')
xyz=np.concatenate([unpack(p['attributes']['POSITION']) for p in d['meshes'][0]['primitives']])
dist,idx=cKDTree(xyz).query(old)
print(len(old),np.percentile(dist,[10,50,90,95,99,100]),np.percentile(xyz[idx]-old,[5,50,95],axis=0))
assert dist.max()<.00065
tree=cKDTree(old)
removed=0
for m in d['meshes']:
 for p in m['primitives']:
  pos=p['attributes']['POSITION']
  x=unpack(pos)
  if m['name']=='Shell':
   tri=unpack(p['indices'])
   match=tree.query(x)[0]<.00065
   remove=match[tri].all(1)
   print(p['material'],remove.sum(),(match[tri].any(1)!=remove).sum())
   removed+=int(remove.sum())
   if p['material'] in (0,2):assert not remove.any()
   if not remove.any():continue
   keep=tri[~remove]
   if len(keep)==0: p['empty']=True;continue
   tri[:len(keep)]=keep
   ac=d['accessors'][p['indices']]
   ac.update(count=keep.size,min=[int(keep.min())],max=[int(keep.max())])
  else:
   # Contract the alloy, caliper and bead together, fade to the unchanged shoulder.
   yz=x[:,1:]
   r=np.linalg.norm(yz,axis=1)
   t=np.clip((r-.348)/.064,0,1)
   f=.94+.06*t*t*(3-2*t)
   normal=unpack(p['attributes']['NORMAL'])
   direction=yz/np.maximum(.00001,r[:,None])
   radial=(normal[:,1:]*direction).sum(1)
   normal[:,1:]/=f[:,None]
   normal[:,1:]+=direction*(radial*(1/(f+r*.36*t*(1-t)/.064)-1/f))[:,None]
   normal[:]/=np.maximum(.00001,np.linalg.norm(normal,axis=1)[:,None])
   yz*=f[:,None]
   d['accessors'][pos].update(min=x.min(0).tolist(),max=x.max(0).tolist())
 m['primitives']=[p for p in m['primitives'] if not p.get('empty')]
assert removed==7188+4690, removed
s=json.dumps(d,separators=(',',':')).encode()
s+=b' '*(-len(s)%4)
out=data[:12]+struct.pack('<I4s',len(s),b'JSON')+s+data[base-8:]
struct.pack_into('<I',out,8,len(out))
(view/'sport97.glb').write_bytes(out)
