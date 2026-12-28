import bpy,numpy as np
from pathlib import Path
H=Path(__file__).parent
d=Path(bpy.data.filepath).parent
def read():
 data={}
 for o in bpy.context.scene.objects:
  if o.type!='MESH' or o.hide_render or not o.name.startswith(('C1_Sport_exterior_body','C5_v70_Door_','C5_v70_DoorReveal','C5_v68_Handle','C3_v53_SideGillSeat','C7_Vent_','C3_v53_SillSkirt','Arch_0_','Arch_1_')):continue
  o=o.evaluated_get(bpy.context.evaluated_depsgraph_get())
  m=np.array(o.matrix_world)
  x=np.array([v.co[:] for v in o.data.vertices])@m[:3,:3].T+m[:3,3]
  data[o.name]=x[:,[0,2,1]]*[-.89,.89,.89]-[0,0,.09443360567]
 return data
a=read()
bpy.ops.wm.open_mainfile(filepath=str(d/'sport-3.0-c7-v101-sport.blend'),load_ui=False,use_scripts=False)
b=read()
for k in a:
 print('COUNTS',k,len(a[k]),len(b[k]))
 if a[k].shape!=b[k].shape:continue
 diff=b[k]-a[k]
 print('DATA',k,len(diff),np.max(abs(diff),0))
np.savez(H/'ev.npz',**{k:np.column_stack((a[k],b[k])) for k in a if a[k].shape==b[k].shape})

