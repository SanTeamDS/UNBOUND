import bpy
for o in bpy.context.scene.objects:
 if o.type!='MESH' or o.hide_render or o.name.startswith('C8_'):continue
 ps=[o.matrix_world@v.co for v in o.data.vertices]
 if not ps:continue
 a=[min(v[i] for v in ps) for i in range(3)]
 b=[max(v[i] for v in ps) for i in range(3)]
 if b[2]<1.13 or b[1]<-.96 or a[1]>.22 or b[0]<0:continue
 print('OBJ',o.name,len(ps),[round(x,3) for x in a+b])
