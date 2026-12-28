from pathlib import Path
import bpy,numpy as np
from mathutils.bvhtree import BVHTree
H=Path(__file__).parent
mesh=bpy.data.objects['C1_Sport_exterior_body'].data
mesh.calc_loop_triangles()
raw=BVHTree.FromPolygons([bpy.data.objects['C1_Sport_exterior_body'].matrix_world@v.co for v in mesh.vertices],[p.vertices[:] for p in mesh.loop_triangles],all_triangles=True)
def smooth(a,b,t):
 t=np.clip((t-a)/(b-a),0,1)
 return t*t*(3-2*t)
# Same waist profile as flanks101.py, evaluated on the UNBOUND tessellation.
def offset(x,y,z,sill,comb):
 q=np.where(sill,.305,z.clip(.305,1.055))
 skin=np.array([raw.ray_cast((1.6,u,v),(-1,0,0))[0].x for u,v in zip(y,q)])
 belt=.992+.069*y*y+.009*y
 target=belt-.012-.114*(q-.79)**2-.025*(1-smooth(.34,.48,q))+.012*smooth(.976,1.054,q)
 w=smooth(-1.26,-.744,y)*(1-smooth(.625,1.21,y))
 upper=.535*np.maximum(1.039-z,0)*(1-smooth(.67,.993,y))*smooth(-.92,-.45,y)
 t=smooth(.82,.96,q)
 dx=w*((1-t)*(target-skin)+t*upper)
 dx*=np.where(sill,1,smooth(.752,.838,abs(x)))
 return -.89*np.sign(x)*(dx-.00055*comb)
result={}
for key,arr in np.load(H/'query.npz').items():
 idx,x,y,z=arr.T
 sill=(key=='Sport_Satin_Polymer')&(z<.30)
 comb=np.zeros(len(z),bool)
 if key=='Sport_Obsidian':
  for sign in (-1,1):
   sub=(sign*x>0)&(y<-.55)&(z<.95)
   comb[sub]=np.load(H/'comb.npy')[idx[sub].astype(int)]
 result[key]=np.c_[idx,offset(x,y,z,sill,comb)]
np.savez(H/'delta.npz',**result)


