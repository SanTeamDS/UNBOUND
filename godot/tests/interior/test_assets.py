"""Offline asset checks for the Sport v97 cabin supplement."""
import json
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
VIEW = ROOT / 'vehicles' / 'unbound' / 'view'

def read_glb(path):
    data = path.read_bytes()
    magic, version, length = struct.unpack_from('<III', data)
    assert magic == 0x46546C67 and version == 2 and length == len(data), path.name
    json_size, chunk_type = struct.unpack_from('<II', data, 12)
    assert chunk_type == 0x4E4F534A
    return json.loads(data[20:20 + json_size])

def triangle_count(document):
    accessors = document['accessors']
    return sum(
        (accessors[primitive['indices']]['count'] if primitive.get('indices') is not None
         else accessors[primitive['attributes']['POSITION']]['count']) // 3
        for mesh in document.get('meshes', [])
        for primitive in mesh['primitives']
    )

base = read_glb(VIEW / 'sport97.glb')
cabin = read_glb(VIEW / 'sport97_cabin.glb')
steering = read_glb(VIEW / 'sport97_steering.glb')
base_triangles = triangle_count(base)
cabin_triangles = triangle_count(cabin)
steering_triangles = triangle_count(steering)

assert base_triangles > 100_000, base_triangles
assert cabin_triangles == 123_950, cabin_triangles
assert steering_triangles == 10_000, steering_triangles
assert len(cabin['meshes']) == 1, 'Static cabin must stay batched'
assert len(cabin.get('materials', [])) <= 12

assert len(steering['meshes']) == 1
assert len(steering['materials']) == 7
original = read_glb(ROOT.parent / 'tools/interior/original.glb')
for mesh, src in zip(base['meshes'],original['meshes'],strict=True):
    assert mesh['name']==src['name']
    if not mesh['name'].startswith('Rim'):
        continue
    for part, old in zip(mesh['primitives'],src['primitives'],strict=True):
        name = base['materials'][part['material']]['name']
        a = base['accessors'][part['attributes']['POSITION']]
        b = original['accessors'][old['attributes']['POSITION']]
        assert a['count']==b['count']
        if name in ('Sport_Tire_Rubber','Sport_Graphite'):
            factor = 1 if name=='Sport_Tire_Rubber' else .94
            for key in ('min','max'):
                assert a[key][0]==b[key][0]
                for i in (1,2):
                    assert abs(a[key][i]-factor*b[key][i]) < 1e-6
before = triangle_count(original)
after = base_triangles+cabin_triangles+steering_triangles
print(f'{before=} {after=} cabin={cabin_triangles} steering={steering_triangles} delta={after-before} ({100*(after/before-1):.2f}%)')

def buffer_bytes(path, glb, index):
    blob = path.read_bytes()
    start = 28 + struct.unpack_from('<I', blob, 12)[0]
    view = glb['bufferViews'][glb['accessors'][index]['bufferView']]
    start += view.get('byteOffset', 0)
    return blob[start:start+view['byteLength']]

def protected_surfaces(doc):
    return {doc['materials'][p['material']]['name']:p for p in doc['meshes'][0]['primitives']}

def face_normal(points, triangle):
    a, b, c = (points[i] for i in triangle)
    u, v, w = (j-i for i, j in zip(a, b))
    x, y, z = (j-i for i, j in zip(a, c))
    return v*z-w*y, w*x-u*z, u*y-v*x

def check_flanks():
    # Compare against the local model with its existing wheel wells and seals.
    path = ROOT.parent / 'tools/side/before.glb'
    previous = read_glb(path)
    for label, src in protected_surfaces(previous).items():
        dst = protected_surfaces(base)[label]
        assert src == dst
        indices = buffer_bytes(path, previous, src['indices'])
        assert indices == buffer_bytes(VIEW / 'sport97.glb', base, dst['indices'])
        pos = src['attributes']['POSITION']
        old = buffer_bytes(path, previous, pos)
        new = buffer_bytes(VIEW / 'sport97.glb', base, pos)
        if old == new:
            continue
        assert label in ('Sport_Paint', 'Sport_Obsidian', 'Sport_Satin_Polymer', 'Sport_Steel', 'Sport_Graphite')
        p, q = (list(struct.iter_unpack('<3f', data)) for data in (old, new))
        fmt = {5123: '<3H', 5125: '<3I'}[base['accessors'][dst['indices']]['componentType']]
        for tri in struct.iter_unpack(fmt, indices):
            if all(p[i] == q[i] for i in tri):
                continue
            a, b = face_normal(p, tri), face_normal(q, tri)
            if any(a):
                assert sum(x*y for x,y in zip(a,b)) > 0, (label, tri)
        print(label, 'winding OK')

check_flanks()

for label in ('Sport_Paint','Sport_Automotive_Glass'):
    a = protected_surfaces(base)[label]
    b = protected_surfaces(original)[label]
    assert a == b
    moved = [0, 0]
    for kind, index in dict(indices=a['indices'], **a['attributes']).items():
        current = buffer_bytes(VIEW / 'sport97.glb',base,index)
        reference = buffer_bytes(ROOT.parent / 'tools/interior/original.glb',original,index)
        if label == 'Sport_Paint' and kind in ('POSITION', 'NORMAL'):
            # v101 reshapes the flanks across X on the existing v97 topology.
            for new, old in zip(struct.iter_unpack('<3f', current), struct.iter_unpack('<3f', reference), strict=True):
                if kind == 'NORMAL':
                    assert abs(sum(c*c for c in new) - 1) < 1e-4
                elif new != old:
                    x, y, z = old
                    assert new[1:] == old[1:] and abs(new[0]-x) <= 0.11
                    assert abs(x) > 0.66 and 0.16 < y < 0.94 and -1.16 < z < 1.0
                    moved[int(x > 0)] += 1
        else:
            assert current == reference, (label, kind)
    if label == 'Sport_Paint':
        assert min(moved) > 10000, moved
        print(label, 'updated flank vertices', moved)
    else:
        print(label,'unchanged')
