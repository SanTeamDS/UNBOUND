import bpy,numpy as np
from pathlib import Path
H=Path(__file__).parent
dg=bpy.context.evaluated_depsgraph_get()
obs={}
for ob in bpy.context.scene.objects:
 if ob.type!='MESH' or ob.hide_render or not ob.name.startswith(('C1_Sport_exterior_body','C5_v70_Door_','C5_v70_DoorReveal','C5_v68_Handle','C7_Vent_','C3_v53_SillSkirt')):continue
 mesh=bpy.data.meshes.new_from_object(ob.evaluated_get(dg))
 mesh.transform(ob.matrix_world)
 mesh.calc_loop_triangles()
 print(ob.name,len(mesh.loop_triangles),[(m.name if m else '',sum(t.material_index==i for t in mesh.loop_triangles)) for i,m in enumerate(mesh.materials)])
 obs[ob.name]=mesh
# Retopologise the full evaluated HD side on the existing UNBOUND support loops.
# Use the waist field only as a correspondence seed, not the mobile export.
from mathutils.bvhtree import BVHTree
from mathutils import Vector
assert bpy.data.filepath.endswith('v101-sport.blend')
verts=[]
faces=[]
for name,mesh in obs.items():
 off=len(verts)
 verts.extend(v.co.copy() for v in mesh.vertices)
 faces.extend(tuple(off+j for j in t.vertices) for t in mesh.loop_triangles)
print('HD triangles',len(faces))
tree=BVHTree.FromPolygons(verts,faces,all_triangles=True)
seed=np.load(H/'delta.npz')
results={}
for key,arr in np.load(H/'query.npz').items():
 idx,x,y,z=arr.T
 delta=seed[key][:,1].copy()
 err=[]
 for j in np.flatnonzero(abs(delta)>1e-6):
  pt=Vector((x[j]-delta[j]/.89,y[j],z[j]))
  # Avoid jumps to the opposite wall of an aperture or a different trim layer.
  pos,n,face,dist=tree.find_nearest(pt,.002)
  if pos is None:continue
  err.append(dist*.89)
  if abs(n.x)<.22:continue
  hit,n,face,dist=tree.ray_cast(pt+Vector((.002,0,0)),(-1,0,0),.004)
  if hit is None:continue
  other=tree.ray_cast(pt-Vector((.002,0,0)),(1,0,0),.004)[0]
  if other is None or abs(hit.x-other.x)>.00001:continue
  correction=hit.x-pt.x
  # Preserve local relief on reduced trim and constrain the transition.
  limit=.001 if key=='Sport_Paint' else .00045
  if abs(correction)<limit:
   delta[j]-=.89*correction*(1-(correction/limit)**2)**2
 print('HD projection',key,len(err),np.percentile(err,[50,95,100]),np.count_nonzero(delta!=seed[key][:,1]))
 results[key]=np.c_[idx,delta]
np.savez(H/'retopo.npz',**results)
