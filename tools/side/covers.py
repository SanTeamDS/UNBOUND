import bpy,numpy as np
from pathlib import Path
H=Path(__file__).parent
dg=bpy.context.evaluated_depsgraph_get()
out={}
for o in bpy.context.scene.objects:
 if o.type!='MESH' or not any(s in o.name for s in ['TailLidCover','TailCornerCover','HeadCover','DoorGlass','QuarterGlass','SideGlass']):continue
 m=bpy.data.meshes.new_from_object(o.evaluated_get(dg));m.transform(o.matrix_world);m.calc_loop_triangles()
 v=np.array([v.co[:] for v in m.vertices])[:,[0,2,1]]*[-.89004868,.89,.8898638]-[0,0,.09477067]
 f=np.array([t.vertices[:] for t in m.loop_triangles])
 print(o.name,len(v),len(f),v.min(0).round(3),v.max(0).round(3))
 out[o.name+'_v']=v;out[o.name+'_f']=f
np.savez(H/'covers.npz',**out)
