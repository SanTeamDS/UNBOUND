"""Export only the missing Sport v97 cabin details into small runtime GLBs."""
from pathlib import Path
import bpy
from mathutils import Matrix, Vector

OUT = Path(r'D:\DS\Work\TeamDS\UNBOUND\godot\vehicles\unbound\view')
SCALE = 0.89

palette = {}
def make_material(name, color, roughness, metallic=0.0, emission=0.0):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*color, 1.0)
    mat.use_nodes = True
    shader = next(node for node in mat.node_tree.nodes if node.type == 'BSDF_PRINCIPLED')
    shader.inputs['Base Color'].default_value = (*color, 1.0)
    shader.inputs['Roughness'].default_value = roughness
    shader.inputs['Metallic'].default_value = metallic
    if emission:
        shader.inputs['Emission Color'].default_value = (*color, 1.0)
        shader.inputs['Emission Strength'].default_value = emission
    palette[name] = mat

make_material('Sport_Paint', (.83, .322, .024), .24)
make_material('Sport_Automotive_Glass', (.08, .095, .115), .055)
make_material('Sport_Tire_Rubber', (.012, .014, .017), .73)
make_material('Sport_Satin_Polymer', (.023, .026, .031), .5)
make_material('Sport_Obsidian', (.006, .008, .011), .51)
make_material('Sport_Graphite', (.102, .121, .149), .31, .75)
make_material('Sport_Steel', (.47, .52, .57), .3, .65)
make_material('Sport_Upholstery', (.052, .059, .069), .72)
make_material('Sport_Saffron', (.94, .492, .01), .31)
make_material('Sport_Signal', (.78, .01, .004), .2, 0, .64)
make_material('Sport_Daylight', (.75, .875, 1), .18, 0, 1.08)
make_material('Sport_Prism', (.153, .215, .297), .155, .72)

def mapped_material(source):
    name = source.name.lower() if source else ''
    rules = [
        ('Sport_Paint', ('neutralbody',)),
        ('Sport_Automotive_Glass', ('solar control',)),
        ('Sport_Tire_Rubber', ('rubber tread', 'sidewall rubber')),
        ('Sport_Daylight', ('white light', 'ice', 'silver paste')),
        ('Sport_Signal', ('ruby', 'garnet', 'stop led', 'redlens', 'prismatic', 'release', 'shift')),
        ('Sport_Saffron', ('saffron', 'caliper golden')),
        ('Sport_Prism', ('projector', 'reverse prism', 'instrument glass')),
        ('Sport_Steel', ('titanium', 'aluminium', 'brushed', 'reflective', 'silver', 'diamond cut')),
        ('Sport_Graphite', ('alloy', 'bearing', 'gunmetal', 'anodised', 'nickel', 'barrel')),
        ('Sport_Upholstery', ('microfibre', 'suede', 'leather')),
        ('Sport_Satin_Polymer', ('hide', 'graphite', 'satin', 'charcoal', 'wing', 'louver', 'black composite')),
    ]
    for material, tokens in rules:
        if any(token in name for token in tokens):
            return palette[material]
    return palette['Sport_Obsidian']

wheel_names = {
    'C8_Column', 'C8_Airbag', 'C8_Hub ring', 'C8_Spoke', 'C8_Spoke.001',
    'C8_Grip', 'C8_Grip.001', 'C8_Grip stitch', 'C8_Grip stitch.001', 'C8_Badge',
}
needle_names = {'C8_Needle', 'C8_Needle.001', 'C8_Needle.002'}
all_cabin = [obj for obj in bpy.data.objects if obj.type == 'MESH' and obj.name.startswith('C8_') and not obj.hide_render]
assert len(all_cabin) > 400, f'Unexpected cabin inventory {len(all_cabin)}'

def evaluated_world_mesh(obj, ratio=1.0):
    duplicate = obj.copy()
    duplicate.data = obj.data.copy()
    bpy.context.scene.collection.objects.link(duplicate)
    bpy.context.view_layer.objects.active = duplicate
    duplicate.select_set(True)
    if ratio < 0.999:
        modifier = duplicate.modifiers.new('Runtime cabin detail', 'DECIMATE')
        modifier.ratio = ratio
        modifier.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=modifier.name)
    depsgraph = bpy.context.evaluated_depsgraph_get()
    evaluated = duplicate.evaluated_get(depsgraph)
    mesh = bpy.data.meshes.new_from_object(evaluated)
    world = obj.matrix_world.copy()
    mesh.transform(Matrix.Scale(SCALE, 4) @ world)
    for i, source in enumerate(list(mesh.materials)):
        mesh.materials[i] = mapped_material(source)
    duplicate.select_set(False)
    bpy.data.objects.remove(duplicate, do_unlink=True)
    return mesh

def export_static_cabin():
    bpy.ops.object.select_all(action='DESELECT')
    joined = []
    for source in all_cabin:
        if source.name in wheel_names or source.name in needle_names:
            continue
        # Preserve small lettering and controls while reducing larger upholstery shells.
        polygons = len(source.data.polygons)
        ratio = 1.0 if polygons <= 100 else (0.70 if polygons <= 220 else (0.50 if polygons <= 500 else 0.38))
        mesh = evaluated_world_mesh(source, ratio)
        item = bpy.data.objects.new(source.name, mesh)
        bpy.context.scene.collection.objects.link(item)
        item.select_set(True)
        joined.append(item)
    active = joined[0]
    bpy.context.view_layer.objects.active = active
    bpy.ops.object.join()
    cabin = bpy.context.object
    cabin.name = 'SportCabin'
    cabin.data.name = 'SportCabin_Runtime'
    bpy.ops.object.material_slot_remove_unused()
    cabin.data.validate(clean_customdata=True)
    assert bpy.ops.export_scene.gltf(
        filepath=str(OUT / 'sport97_cabin.glb'), use_selection=True, export_format='GLB',
        export_texcoords=False, export_yup=True, export_cameras=False,
        export_lights=False, export_animations=False,
    ) == {'FINISHED'}
    return len(cabin.data.polygons)

def export_pivot_asset(filename, label, sources, pivot):
    bpy.ops.object.select_all(action='DESELECT')
    root = bpy.data.objects.new(label, None)
    bpy.context.scene.collection.objects.link(root)
    root.empty_display_type = 'PLAIN_AXES'
    root.location = Vector(pivot)
    root.location *= SCALE
    root.empty_display_size = 0.12
    objects = []
    inverse = Matrix.Translation(-Vector(pivot))
    for source in sources:
        mesh = evaluated_world_mesh(source, 1.0)
        mesh.transform(inverse)
        item = bpy.data.objects.new(source.name, mesh)
        bpy.context.scene.collection.objects.link(item)
        item.parent = root
        item.matrix_parent_inverse = Matrix.Identity(4)
        item.location = Vector((0, 0, 0))
        item.rotation_euler = (0, 0, 0)
        item.scale = (1, 1, 1)
        item.select_set(True)
        objects.append(item)
    root.select_set(True)
    bpy.context.view_layer.objects.active = root
    assert bpy.ops.export_scene.gltf(
        filepath=str(OUT / filename), use_selection=True, export_format='GLB',
        export_texcoords=False, export_yup=True, export_cameras=False,
        export_lights=False, export_animations=False,
    ) == {'FINISHED'}
    for item in objects:
        bpy.data.objects.remove(item, do_unlink=True)
    bpy.data.objects.remove(root, do_unlink=True)

def main():
    cabin_triangles = export_static_cabin()
    wheel_sources = [obj for obj in all_cabin if obj.name in wheel_names]
    assert len(wheel_sources) == len(wheel_names)
    export_pivot_asset('sport97_steering.glb', 'SteeringPivot', wheel_sources, (.39, .105, 1.055))
    for index, name in enumerate(sorted(needle_names)):
        source = bpy.data.objects[name]
        export_pivot_asset(f'sport97_needle{index}.glb', f'NeedlePivot{index}', [source], source.matrix_world.translation)
    print(f'CABIN_DETAIL objects={len(all_cabin)} triangles={cabin_triangles * 2}', flush=True)

main()
