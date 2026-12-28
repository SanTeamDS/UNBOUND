from pathlib import Path
import bpy, math, numpy as np
from mathutils import Matrix,Vector
from collections import defaultdict
H=Path(__file__).parent
view=H.parents[1]/'godot/vehicles/unbound/view'
obs=[o for o in bpy.context.scene.objects if o.name.startswith('C8_') and o.type=='MESH' and not o.hide_render]
M=Matrix.Rotation(math.pi,4,'Z')@Matrix.Translation((0,-.09443360567,0))@Matrix.Scale(.89,4)
def name(o):return o.name[3:].split('.')[0]
# Reproduce the old collapse pass to identify embedded parts without cutting body panels.
skip='Legend|Scale|Speaker fins|Tread|Pedal|Runner|Slide|Status|Rev bar|Mark|Rocker|H pattern|Recliner|Pivot|Rear driver|Rear grille'.split('|')
def collapse(o,r):
 m=o.modifiers.new('Reduction','DECIMATE');m.ratio=r;m.use_collapse_triangulate=True
seals=[o for o in bpy.context.scene.objects if o.name.startswith(('C5_v70_Seal_Windshield','C5_v70_Seal_DoorGlass'))]
for o in seals:collapse(o,.19)
for o in obs:collapse(o,.085)
dg=bpy.context.evaluated_depsgraph_get()
old=[]
obs+=seals
for o in obs:
 if name(o).startswith(tuple(skip)):continue
 if o in seals:print(o.name,len(o.evaluated_get(dg).data.polygons))
 ev=o.evaluated_get(dg)
 for v in ev.data.vertices:
  x,y,z=M@ev.matrix_world@v.co
  old.append((x,z,-y))
np.save(H/'old.npy',old)
print('OLD',len(old),flush=True)
for o in obs:
 o.modifiers.clear()
# Preserve the original material separation, including anodised trim and LCD.
mats={'Soft':next(a for a in bpy.data.materials if 'C8 | Soft black' in a.name),'Hide':next(a for a in bpy.data.materials if 'C8 | Graphite hide' in a.name)}
dg=bpy.context.evaluated_depsgraph_get()
groups=defaultdict(list)
for o in obs:
 n=name(o)
 if n in ['Status value','Rev bar','Needle']:continue
 if o.name in ['C8_Legend.009','C8_Legend.010','C8_Legend.011','C8_Legend.012','C8_Legend.013','C8_Legend.014','C8_Legend.015']:continue
 k='Cabin'
 tr=M@o.matrix_world
 if 'Steering' in o.users_collection[0].name and n!='Column':
  k='Steering'
  tr=(Matrix.Translation((.39,.116,1.059))@Matrix.Rotation(.283,4,'X')).inverted()@o.matrix_world
  tr=Matrix.Rotation(math.pi,4,'Z')@Matrix.Scale(.89,4)@tr
 ev=o.evaluated_get(dg);mesh=bpy.data.meshes.new_from_object(ev)
 mesh.transform(tr)
 if o in seals:
  for i in range(len(mesh.materials)):mesh.materials[i]=mats["Soft"]
 ob=bpy.data.objects.new('Part',mesh);bpy.context.scene.collection.objects.link(ob);groups[k].append(ob)
# Separate floor pan and longitudinal ribs, tucked behind the sills.
def box(loc,size,mat,bevel):
 bpy.ops.mesh.primitive_cube_add(size=1,location=loc)
 ob=bpy.context.object;ob.dimensions=size
 bpy.ops.object.transform_apply(location=True,rotation=True,scale=True)
 mod=ob.modifiers.new('Edge','BEVEL');mod.width=bevel;mod.segments=2
 bpy.ops.object.modifier_apply(modifier=mod.name)
 ob.data.materials.append(mats[mat]);groups['Cabin'].append(ob)
box((0,.06,.168),(1.21,3.98,.034),'Soft',.015)
box((0,.0,.169),(1.74,1.67,.031),'Soft',.015)
for side in [-1,1]:
 for x in [.24,.46,.54]:box((side*x,0,.149),(.042,3.68,.016),'Hide',.007)
 box((side*.706,0,.15),(.1,1.53,.023),'Hide',.009)
# The lower edge of the side window needs a continuous return to the door card.
for side in [-1,1]:
 box((side*.675,-.12,1.032),(.139,1.02,.04),'Hide',.015)

exec((H/"reveal.py").read_text())
for key,items in groups.items():
 bpy.ops.object.select_all(action='DESELECT')
 for ob in items:ob.select_set(True)
 bpy.context.view_layer.objects.active=items[0];bpy.ops.object.join()
 ob=bpy.context.object;ob.data.validate();ob.data.update();ob.name=key;ob.data.name=key
 bpy.ops.object.material_slot_remove_unused()
 print(key,len(items),sum(len(f.vertices)-2 for f in ob.data.polygons))
 bpy.ops.export_scene.gltf(filepath=str(view/('sport97_'+key.lower()+'.glb')),use_selection=True,export_format='GLB',export_texcoords=False,export_animations=False)


