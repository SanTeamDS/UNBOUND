"""Run in Blender on the complete cabin-v02 source, with autoexec disabled."""
import bpy, math, pathlib, collections
from mathutils import Matrix, Vector
H=pathlib.Path(__file__).parent
scene=bpy.context.scene
dg=bpy.context.evaluated_depsgraph_get()
objects=list(scene.objects)
parts=collections.defaultdict(list)
mats={}
def material(name,color,metal=0,rough=.45):
 if name not in mats:
  m=bpy.data.materials.new(name)
  m.diffuse_color=(*color,1)
  m.metallic=metal
  m.roughness=rough
  m.use_nodes=True
  shader=m.node_tree.nodes.get('Principled BSDF')
  shader.inputs['Base Color'].default_value=(*color,1)
  shader.inputs['Metallic'].default_value=metal
  shader.inputs['Roughness'].default_value=rough
  mats[name]=m
 return mats[name]
def surface(o,m):
 k=m.name if m else ''
 n=o.name
 if n.startswith('Rear Reverse'): return material('Sport_Reverse',(.4,.55,.6))
 if n.startswith('Rear Stop'): return material('Sport_Signal',(.55,.008,.003))
 if n.startswith('Projector | convex'): return material('Sport_Daylight',(.5,.75,.9))
 if k.startswith('Automotive_Glass'):return material('Sport_Automotive_Glass',(.1,.14,.19))
 if k=='M_Clay':return material('Sport_Paint',(.16,.27,.11))
 if k.startswith('M02 | reflective') or k=='Cabin | smoked mirror':return material('TrailSilver',(.55,.65,.7),.91,.07)
 if k in ['Cabin | Instruments','Cabin | Trail computer']:return m
 if k.startswith('Cabin |'):return m
 if k in ['Ruby','Red prism']: return material('RubyTrim',(.24,.006,.003),.2,.2)
 if k.startswith('Amber'):return material('AmberTrim',(.74,.16,.004),.2,.23)
 if k.startswith(('Satin alloy','Reflector','Prismatic','Rack | optics','Rack | reflector','AT | zinc','AT | swept','AT | sand','Rack | fasteners')):return material('Alloy',(.37,.40,.42),.78,.24)
 if k.startswith(('AT | satin','AT | weather','AT | rubber')):return material('TrailRubber',(.024,.027,.029),0,.8)
 if k.startswith(('AT | burnished','AT | smoke','Rack | anodized')):return material('RimGrey',(.105,.12,.128),.81,.28)
 if k.startswith(('M_Bumper','M_Flare','Graphite','Anthracite','M02 | satin')):return material('Basalt',(.048,.056,.064),.2,.39)
 return material('EPDM',(.011,.013,.017),.06,.55)
def group(o):
 c=o.users_collection[0].name
 if c[2:]==' | assembly':
  return ('Brake' if 'fixed' in o.parent.name else 'Rim')+c[:2]
 if 'Driving controls' in c and not o.name.startswith(('Stalk','Steering jacket','Pedal')):return 'Steering'
 return 'Shell'
bpy.ops.object.select_all(action='DESELECT')
for o in objects:
 if o.hide_render or o.type not in ('MESH','CURVE','FONT'):continue
 k=group(o)
 if any(t and t.name in ('Cabin | Instruments','Cabin | Trail computer') for t in o.data.materials):
  k='Displays'
 e=o.evaluated_get(dg)
 m=bpy.data.meshes.new_from_object(e,depsgraph=dg)
 if not m or not m.polygons:continue
 m.transform(e.matrix_world)
 if e.matrix_world.to_3x3().determinant()<0:m.flip_normals()
 for j,mat in enumerate(m.materials):m.materials[j]=surface(o,mat)
 if not m.materials:m.materials.append(surface(o,None))
 if o.name.startswith(('Rear Amber | lens','Rear Stop | lens','Turn | lens','Rear Reverse | lens','Projector | convex','AT_FL | carcass','AT_FL | 264','Mirror_L | convex','SM_Tub_Hood','SM_Greenhouse','Steering rim','Spare | carcass')):
  print('BOUNDS',o.name,[tuple(round(f(v.co[i] for v in m.vertices),4) for i in range(3)) for f in (min,max)])
 ob=bpy.data.objects.new('part',m)
 parts[k].append(ob)
 n=len(m.loop_triangles)
 if n>420 and k not in ('Steering','Displays'):
  dec=ob.modifiers.new('Game','DECIMATE')
  dec.ratio=.10 if n>95000 else (.19 if n>4000 else .34)
  if o.name in ('SM_Greenhouse','SM_Tub_Hood') or 'door skin' in o.name:dec.ratio=.58
  if o.name.startswith('Glass_'): dec.ratio=.47
  dec.use_collapse_triangulate=True
for group_parts in parts.values():
 for ob in group_parts:scene.collection.objects.link(ob)
bpy.context.view_layer.update()
for k,group_parts in parts.items():
 for ob in group_parts:
  if ob.modifiers:
   mesh=bpy.data.meshes.new_from_object(ob.evaluated_get(dg),depsgraph=dg)
   ob.modifiers.clear()
   ob.data=mesh
  ob.select_set(True)
 bpy.context.view_layer.objects.active=group_parts[0]
 bpy.ops.object.join()
 ob=group_parts[0]
 ob.name=k
 origin=Vector((0,.095,0))
 if k.startswith(('Rim','Brake')):origin=Vector((1.01 if k[-1]=='L' else -1.01,-1.405 if k[-2]=='F' else 1.595,.56))
 if k=='Steering':origin=Vector((.477,-.265,1.728))
 ob.data.transform(Matrix.Rotation(math.pi,4,'Z')@Matrix.Translation(-origin))
 if k=='Steering':ob.location=(-.477,.36,1.728)
 print('GROUP',k,len(ob.data.loop_triangles),len(ob.data.materials))
 ob.select_set(False)
for k in parts:bpy.data.objects[k].select_set(True)
bpy.ops.export_scene.gltf(filepath=str(H.parents[1]/'godot/vehicles/unbound/view/offroad.glb'),use_selection=True,export_animations=False,export_cameras=False,export_lights=False,export_extras=False,export_yup=True,export_format='GLB')
