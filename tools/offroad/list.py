import bpy, collections, pathlib
dg=bpy.context.evaluated_depsgraph_get()
H=pathlib.Path(__file__).parent
rows=[]
for o in bpy.context.scene.objects:
 if o.type=='CAMERA': print(o.name,o.matrix_world.translation[:])
 if o.hide_render or o.type not in ('MESH','CURVE','FONT'): continue
 e=o.evaluated_get(dg)
 m=e.to_mesh()
 if not m: continue
 rows.append([o.users_collection[0].name,o.name,o.parent.name if o.parent else '-',str(len(m.loop_triangles)),','.join(t.name for t in m.materials if t),str(tuple(round(x,3) for x in e.matrix_world.translation))])
 e.to_mesh_clear()
(H/'parts.tsv').write_text('\n'.join('\t'.join(r) for r in rows),encoding='utf8')
print(len(rows),sum(int(r[3]) for r in rows))
print(collections.Counter(r[0] for r in rows))
