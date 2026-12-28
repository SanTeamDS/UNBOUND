import bpy

items = []
for obj in sorted(bpy.data.objects, key=lambda item: item.name):
    if obj.type != 'MESH':
        continue
    name = obj.name.lower()
    if name.startswith('c8_'):
        mesh = obj.data
        matrix = obj.matrix_world
        coords = [matrix @ vert.co for vert in mesh.vertices]
        if coords:
            mins = [min(v[i] for v in coords) for i in range(3)]
            maxs = [max(v[i] for v in coords) for i in range(3)]
        else:
            mins = maxs = [0, 0, 0]
        items.append((obj.name, len(mesh.vertices), len(mesh.polygons), mins, maxs))

with open(r'D:\DS\Work\TeamDS\UNBOUND\tools\interior_objects.txt', 'w', encoding='utf-8') as output:
    for item in items:
        output.write(f'{item[0]}|{item[1]}|{item[2]}|{item[3]}|{item[4]}\n')
