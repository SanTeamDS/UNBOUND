"""Refit the RC12 Denim legs and boots and its weighted collision witnesses offline."""
import json
import struct
import subprocess
from pathlib import Path

import numpy as np
from scipy.spatial import cKDTree

ROOT = Path(__file__).resolve().parents[2]
SOURCE = "1bd359fa98593cd282de0799493c4a751d7ea9b7"
MODEL = "godot/native_assets/denim/Denim.glb"


def source(path):
    return subprocess.check_output(["git", "show", f"{SOURCE}:{path}"], cwd=ROOT)


def smooth(t):
    x = np.clip(t, 0, 1)
    return x*x*(3-2*x)


def refit(v, boot):
    """Model-space displacement. The rig faces +Z, the tread stays at 4 mm."""
    x, y, z = v.T
    across = x - np.sign(x)*.118
    rear = smooth((.068-z)/.173)
    cuff = 1-smooth((y-.052)/.146)
    dz = .033*rear*cuff
    if boot:
        # Narrow heel cup, room at the ball, rounded toe. Let the upper
        # rise around the ankle while keeping the laces on the vamp.
        ball = smooth((z+.025)/.126)
        tip = smooth((z-.13)/.072)
        shaft = smooth((y-.064)/.067)
        width = .77+.085*ball-.065*tip+.072*shaft
        dx = across*(width-1)
        dy = -.004*smooth((y-.004)/.028)
        dy += smooth((y-.033)/.053)*(.009*(1-ball)-.009*ball)
        dz -= .005*shaft*rear
    else:
        # Keep folds and seams together. Taper through the Achilles,
        # shape the back of the calf and ease off below the knee.
        ankle = np.exp(-((y-.188)/.101)**2)
        calf = np.exp(-((y-.35)/.084)**2)
        hem = 1-smooth((y-.09)/.078)
        center = -.014+.025*np.clip((y-.1)/.42,0,1)
        dx = across*(-.151*ankle-.056*hem+.051*calf)
        dy = hem*(.018+.006*smooth((z+.02)/.075))
        dz += (z-center)*(-.105*ankle+.078*calf)
        dz -= .009*calf+.017*hem*smooth((z+.015)/.084)
        # Exclude upper leg and pockets entirely.
        mask = 1-smooth((y-.405)/.095)
        dx, dy, dz = dx*mask, dy*mask, dz*mask
    return np.column_stack((dx,dy,dz))


def update_probes(tree, offsets, name, rest):
    path = f"godot/game/player/denim_{name}_probes.gd"
    header, rows = source(path).decode().split("const DATA=")
    names = json.loads(header.split("const NAMES=")[1].strip())
    result = []
    count = 0
    for line in rows.splitlines():
        if line.startswith("[") and len(line)>1:
            row = json.loads(line.rstrip(","))
            start = int(name == "brace")
            slots = range(start, len(row), 5)
            i = max(slots, key=lambda a: row[a+4])
            joint = names[row[i]]
            if joint in rest:
                point = rest[joint]+np.array(row[i+1:i+4])/row[i+4]
                dist, vertex = tree.query(point)
                if dist < .00015 and np.linalg.norm(offsets[vertex]) > 1e-7:
                    for k in slots:
                        for dim in range(3):
                            row[k+1+dim] = round(row[k+1+dim]+float(offsets[vertex,dim])*row[k+4], 8)
                    line = json.dumps(row,separators=(",",":"))+("," if line.endswith(",") else "")
                    count += 1
        result.append(line)
    print(name, count)
    if count:
        (ROOT/path).write_text(header+"const DATA="+"\n".join(result)+"\n", encoding="utf8",newline="\n")


def main():
    raw = source(MODEL)
    size = struct.unpack_from("<I",raw,12)[0]
    doc = json.loads(raw[20:20+size])
    binary = bytearray(raw[28+size:])
    arrays, shifts = [], []
    rest = {}

    def visit(i, origin):
        node = doc["nodes"][i]
        p = origin + node.get("translation",[0,0,0])
        if node.get("name","").endswith(("Leg","Foot","Toes")):
            rest[node["name"]] = p
        for child in node.get("children",[]):
            visit(child,p)

    for i in doc["scenes"][0]["nodes"]:
        visit(i,np.zeros(3))

    def vec3(index):
        a = doc["accessors"][index]
        view = doc["bufferViews"][a["bufferView"]]
        assert a["type"]=="VEC3" and a["componentType"]==5126 and "byteStride" not in view
        offset = view.get("byteOffset",0)+a.get("byteOffset",0)
        return np.frombuffer(binary,"<f4",3*a["count"],offset).reshape(-1,3)

    for mesh in doc["meshes"]:
        if mesh["name"] not in ("Boots","Jeans"):
            continue
        for part in mesh["primitives"]:
            attributes = part["attributes"]
            v = vec3(attributes["POSITION"])
            normal = vec3(attributes["NORMAL"])
            arrays.append(v.copy())
            boot = mesh["name"] == "Boots"
            shift = refit(v,boot)
            shifts.append(shift)
            changed = np.linalg.norm(shift,axis=1)>1e-8
            if not changed.any():
                continue
            # Apply inverse transpose of the local deformation Jacobian.
            jac = np.eye(3)+np.stack([
                (refit(v+e,boot)-refit(v-e,boot))/.00002
                for e in np.eye(3)*.00001],axis=2)
            assert np.linalg.det(jac).min() > .15
            inverse = np.linalg.inv(jac[changed])
            normal[changed] = np.einsum("ni,nij->nj",normal[changed],inverse)
            normal[changed] /= np.linalg.norm(normal[changed],axis=1,keepdims=True)
            v += shift
            a = doc["accessors"][attributes["POSITION"]]
            a.update(min=v.min(0).tolist(),max=v.max(0).tolist())
    vertices = np.concatenate(arrays)
    tree = cKDTree(vertices)
    for name in ("brace","roll","low_wall"):
        update_probes(tree,np.concatenate(shifts),name,rest)
    meta = json.dumps(doc,separators=(",",":")).encode()
    meta += b" "*(-len(meta)%4)
    header = struct.pack("<4sIIII",b"glTF",2,28+len(meta)+len(binary),len(meta),0x4E4F534A)
    (ROOT/MODEL).write_bytes(header+meta+raw[20+size:28+size]+binary)


if __name__=="__main__":
    main()
