"""Build the UNBOUND hatch from the original Slipstream mesh. Requires numpy."""
import json, struct, sys
from pathlib import Path
import numpy as np
root = Path(__file__).resolve().parents[2]
src = Path(sys.argv[1]) if len(sys.argv)>1 else Path("D:/DS/Work/Projects/Slipstream/godot/art/cars_hd/hatch/hatch_3.glb")
data = src.read_bytes()
size = struct.unpack_from("<I",data,12)[0]
d = json.loads(data[20:20+size])
blob = memoryview(data)[28+size:]
out = bytearray()
views, acc, meshes, nodes = [], [], [], []
def view(raw):
    out.extend(bytes(-len(out)%4))
    views.append(dict(buffer=0,byteOffset=len(out),byteLength=len(raw)))
    out.extend(raw)
    return len(views)-1
def read(j):
    a=d["accessors"][j]
    v=d["bufferViews"][a["bufferView"]]
    return np.frombuffer(blob,{5126:"<f4",5125:"<u4",5123:"<u2",5121:"u1"}[a["componentType"]],offset=v.get("byteOffset",0)+a.get("byteOffset",0),count=a["count"]*{"VEC2":2,"VEC3":3,"SCALAR":1}[a["type"]]).reshape(a["count"],-1)
def write(a,pos=False):
    a=np.asarray(a,dtype="<u4" if a.ndim==1 else "<f4")
    t=dict(bufferView=view(a.tobytes()),componentType=5125 if a.ndim==1 else 5126,count=len(a),type="SCALAR" if a.ndim==1 else "VEC"+str(a.shape[1]))
    if pos: t.update(min=a.min(0).tolist(),max=a.max(0).tolist())
    acc.append(t)
    return len(acc)-1
def node(name,prims):
    nodes.append(dict(name=name,mesh=len(meshes)))
    meshes.append(dict(name=name,primitives=prims))
def part(k):
    return d["meshes"][k]["primitives"][0]
def points(k):
    return read(part(k)["attributes"]["POSITION"])*[-1,1,-1]
def quadrant(p,i):
    return (p[:,0]*(-1 if i%2==0 else 1)>0)&(p[:,2]*(-1 if i<2 else 1)>0)
p=points(28)
centers=[]
for i in range(4):
    q=p[quadrant(p,i)]
    centers.append((q.min(0)+q.max(0))/2)
print(centers)
shift=np.mean(centers,axis=0)*[1,0,1]
steering_center=np.array([-.382,1.134,-.123])
def steering_mask(k,faces):
    from scipy.sparse import coo_matrix
    from scipy.sparse.csgraph import connected_components
    p=points(k)-shift
    _,ids=np.unique(p.round(5),axis=0,return_inverse=True)
    f=ids.ravel()[faces]
    g=coo_matrix((np.ones(f.size),(f.ravel(),np.roll(f,1,1).ravel())),shape=(ids.max()+1,)*2)
    groups=connected_components(g,directed=False)[1][ids.ravel()]
    keep=[]
    for j in np.unique(groups):
        q=p[groups==j]
        x,y,z=(q.max(0)+q.min(0))/2
        if -.64<x<-.2 and .9<y<1.32 and -.22<z<0: keep.append(j)
    assert len(keep)==(5 if k==49 else 1)
    return np.isin(groups[faces[:,0]],keep)
def primitive(k,corner=None,index=0,steering=False):
    old=d["meshes"][k]["primitives"][index]
    a={key:read(j).copy() for key,j in old["attributes"].items()}
    a["POSITION"][:]=a["POSITION"]*[-1,1,-1]-shift
    a["NORMAL"]*=np.array([-1,1,-1],dtype=np.float32)
    faces=read(old["indices"]).reshape(-1,3)
    if k in (49,51):
        ids,faces=np.unique(faces[steering_mask(k,faces)==steering],return_inverse=True)
        a={key:v[ids] for key,v in a.items()}
        if steering: a["POSITION"]-=steering_center
    if corner is not None:
        mask=quadrant(points(k),corner)[faces]
        if k==31:
            # Cross-car shafts remain with the body, calipers steer with the hub.
            shaft=np.ptp(points(k)[faces,0],axis=1)>1
            keep=shaft if corner==4 else mask.all(1)
        else:
            assert np.all(mask.all(1)==mask.any(1))
            keep=mask.all(1)
        ids,faces=np.unique(faces[keep],return_inverse=True)
        a={key:v[ids] for key,v in a.items()}
        if corner<4: a["POSITION"]-=centers[corner]-shift
    return dict(attributes={key:write(v,key=="POSITION") for key,v in a.items()},indices=write(faces.flatten()),material=old["material"])
assert all("matrix" not in o and "translation" not in o and "rotation" not in o and "scale" not in o for o in d["nodes"])
node("Shell",[primitive(k,index=j) for k,m in enumerate(d["meshes"]) if k not in range(28,32) for j in range(len(m["primitives"]))]+[primitive(31,4)])
node("Steering",[primitive(k,steering=True) for k in (49,51)])
nodes[-1]["translation"]=steering_center.tolist()
for i,side in enumerate(["FL","FR","RL","RR"]):
    node("Rim"+side,[primitive(k,i) for k in [28,29,30]])
    node("Brake"+side,[primitive(31,i)])
for image in d["images"]:
    v=d["bufferViews"][image["bufferView"]]
    image["bufferView"]=view(blob[v["byteOffset"]:v["byteOffset"]+v["byteLength"]])
d.update(accessors=acc,bufferViews=views,meshes=meshes,nodes=nodes,scenes=[dict(nodes=list(range(len(nodes))))],buffers=[dict(byteLength=len(out))])
meta=json.dumps(d,separators=(",",":")).encode()
meta+=b" "*(-len(meta)%4)
out+=bytes(-len(out)%4)
target=root/"godot/vehicles/unbound/view/hatch.glb"
target.write_bytes(struct.pack("<4sIIII",b"glTF",2,28+len(meta)+len(out),len(meta),0x4e4f534a)+meta+struct.pack("<I4s",len(out),b"BIN\0")+out)
