"""Build a new R4 skin with modular garments."""
import io, json, struct
from pathlib import Path
import numpy as np
from numpy import sin, cos
from form import ramp
from PIL import Image
from scipy.spatial import cKDTree
from scipy.ndimage import gaussian_filter

here = Path(__file__).resolve().parent
origin = here.parent / 'original-human-R4'
target = here / 'Denim.glb'

def read(path):
    raw = path.read_bytes()
    size = struct.unpack_from('<I', raw, 12)[0]
    doc = json.loads(raw[20:20+size])
    return doc, bytearray(raw[28+size:])

def array(doc, data, i):
    a = doc['accessors'][i]
    b = doc['bufferViews'][a['bufferView']]
    dtype = {5121:'u1',5123:'<u2',5125:'<u4',5126:'<f4'}[a['componentType']]
    width = dict(SCALAR=1,VEC2=2,VEC3=3,VEC4=4,MAT4=16)[a['type']]
    return np.frombuffer(data,dtype,a['count']*width,b.get('byteOffset',0)).reshape(-1,width).copy()

def unit(v):
    return v / np.maximum(np.linalg.norm(v,axis=-1,keepdims=True),1e-10)

class Outfit:
    def __init__(self,dressed=True,source=None):
        import anatomy as m
        self.names = m.names
        self.tree = cKDTree(m.body)
        self.weights = m.skin
        self.b = bytearray()
        self.parts,self.materials = {},{}
        g = self.g = dict(asset=dict(version='2.0',generator='UNBOUND / Denim R4'),
            scene=0,scenes=[dict(nodes=[0])],nodes=[dict(name='R4',children=[1+m.names.index('Root')])],
            buffers=[{}],bufferViews=[],accessors=[],meshes=[],materials=[],textures=[],images=[])
        inverse = []
        for key in m.names:
            parent = m.anchors[key]['parent']
            node = dict(name=key,translation=(m.rest[key]-m.rest.get(parent,0)).tolist())
            children = [1+i for i,k in enumerate(m.names) if m.anchors[k]['parent']==key]
            if children: node['children'] = children
            g['nodes'].append(node)
            a = np.eye(4)
            a[3,:3] = -m.rest[key]
            inverse.append(a.flatten())
        g['skins'] = [dict(joints=list(range(1,56)),skeleton=1+m.names.index('Root'),
                          inverseBindMatrices=self.acc(np.array(inverse,'f4'),'MAT4'))]
        import pigment
        if source:
            original,raw = read(source)
            binds = array(original,raw,original['skins'][0]['inverseBindMatrices'])
            assert np.allclose(binds,inverse), 'Rebuild Foundation before dressing'
            image = original['images'][0]
            block = original['bufferViews'][image['bufferView']]
            start = block['byteOffset']
            atlas = np.asarray(Image.open(io.BytesIO(raw[start:start+block['byteLength']])))
        else:
            atlas = pigment.atlas(m)
        self.texture('Skin',atlas,.65)
        self.texture('Eye',pigment.eye(),.23)
        x,y,z = m.body[m.faces].mean(1).T
        visible = (y>1.571) | ((y>1.48)&(abs(x)<.104)) | (abs(x)>.639)
        # Darken the actual oral cavity, including UV islands behind the lips.
        ax,h,d = m.body.T*1000
        cavity = ramp(abs(ax),31,24)*ramp(abs(h-1640),6,1)*ramp(d,130-.018*ax**2,126-.018*ax**2)
        wear = 1-.65*cavity*ramp(d,59,86)
        if not dressed:
            visible[:] = True
        pairs,f = np.unique(np.c_[m.faces[visible].ravel(),np.array(m.uvs)[visible].ravel()],
                            axis=0,return_inverse=True)
        self.body_ids,t = pairs.T
        visible_body = m.body[self.body_ids].copy()
        if dressed:
            # Tuck only the hidden trapezius border inside the collar stand.
            x,y,z = visible_body.T
            neck = ramp(y,1.589,1.541)*ramp(y,1.45,1.478)*ramp(abs(x),.152,.125)
            visible_body[:,0] *= 1-.36*neck
            visible_body[:,2] *= 1-.21*neck
        self.parts['Body']={'Skin':[(visible_body,m.tex[t],f.reshape(-1,3),wear[self.body_ids,None])]}
        # Recessed mouth backing behind the lip seam. It follows the mandible.
        self.texture('Mouth',np.full((8,8,3),[81,37,35],dtype='u1'),.86)
        self.grid('Oral','Mouth',[[(x,h,.117-20*x*x) for x in np.linspace(-.027,.027,13)]
                                  for h in [1.628,1.647]])
        for sign in (-1,1):
            center = m.joint('eye.L' if sign==1 else 'eye.R')+m.shift
            center += [sign*.0004,-.00058,-.00015]
            angles = np.linspace(-np.pi/2+.001,np.pi/2-.001,35)
            self.grid('Eyes','Eye',[[center+.0143*np.array([cos(b)*sin(a),sin(b),cos(b)*cos(a)])
                                   for a in angles] for b in angles])
            pts,_,idx,tint = self.parts['Eyes']['Eye'][-1]
            axis = np.linspace(0,1,len(angles))
            uv = np.stack(np.meshgrid(axis,axis),-1).reshape(-1,2)
            self.parts['Eyes']['Eye'][-1] = pts,uv,idx,tint

    def view(self,raw):
        self.b.extend(bytes(-len(self.b)%4))
        views = self.g['bufferViews']
        views.append(dict(buffer=0,byteOffset=len(self.b),byteLength=len(raw)))
        self.b.extend(raw)
        return len(views)-1

    def acc(self,a,t):
        i = len(self.g['accessors'])
        a = np.ascontiguousarray(a)
        info = dict(bufferView=self.view(a.tobytes()),type=t,count=len(a),
                    componentType={'uint16':5123,'uint8':5121,'float32':5126}[a.dtype.name])
        if t=='VEC3':
            info.update(min=a.min(0).tolist(),max=a.max(0).tolist())
        self.g['accessors'].append(info)
        return i

    def material(self,name,rgb,rough=.8):
        g = self.g
        if name in ('Coal','Indigo','Hide','Edge','Trim'):
            from textiles import fabric
            rgb,normal,orm = fabric(name,rgb)
            self.texture(name,rgb,rough)
            material = g['materials'][-1]
            material['normalTexture'] = dict(index=self.image(normal),scale=.87)
            pbr = material['pbrMetallicRoughness']
            pbr.update(roughnessFactor=1,metallicFactor=0,metallicRoughnessTexture=dict(index=self.image(orm)))
            return
        rng = np.random.default_rng(len(g['materials']))
        y,x = np.indices((512,512))/512
        noise = rng.normal(size=x.shape)
        tone = 1+.043*noise+.35*gaussian_filter(noise,3,mode='wrap')+.048*np.sin(2*np.pi*89*(x+y))
        col = np.broadcast_to(np.array(rgb,dtype=float),(*x.shape,3)).copy()
        if name=='Check':
            def thread(t):
                d = abs(t-.5)
                yarn = np.full((*t.shape,3),[151.,62.,49.])
                yarn[d<.175] = [41,44,55]
                yarn[abs(d-.22)<.036] = [187,162,136]
                yarn[abs(d-.35)<.023] = [64,47,45]
                yarn[d<.028] = [166,142,120]
                return yarn
            col = .5*(thread(x)+thread(y))
            tone *= .92+.06*np.sin(2*np.pi*42*x)*np.sin(2*np.pi*42*y)
        if name=='Hair':
            tone += .14*np.sin(2*np.pi*(86*x+.45*np.sin(6.28*y)))+.16*rng.normal(size=512)
        self.texture(name,np.clip(col*tone[:,:,None],0,255).astype('u1'),rough)

    def image(self,pixels):
        g = self.g
        stream = io.BytesIO()
        Image.fromarray(pixels).save(stream,'PNG')
        g['images'].append(dict(mimeType='image/png',bufferView=self.view(stream.getvalue())))
        g['textures'].append(dict(source=len(g['images'])-1))
        return len(g['textures'])-1

    def texture(self,name,pixels,rough):
        g = self.g
        self.image(pixels)
        self.materials[name] = len(g['materials'])
        pbr = dict(baseColorTexture=dict(index=len(g['textures'])-1),roughnessFactor=rough,
                   metallicFactor=.68 if name=='Stud' else 0)
        g['materials'].append(dict(name=name,pbrMetallicRoughness=pbr,doubleSided=True))

    def grid(self,part,mat,points,scale=.24,flip=False,tint=1):
        p = np.asarray(points)
        h,w,_ = p.shape
        u = np.linalg.norm(np.diff(p,axis=1),axis=2).mean(0)
        v = np.linalg.norm(np.diff(p,axis=0),axis=2).mean(1)
        uv = np.stack(np.meshgrid(np.r_[0,u.cumsum()],np.r_[0,v.cumsum()]),-1)/scale
        idx = np.arange(h*w).reshape(h,w)[:-1,:-1].ravel()
        f = (idx[:,None]+[0,1,w,1,w+1,w]).reshape(-1,3)
        c = np.broadcast_to(tint,(h,w)).reshape(-1,1)
        self.parts.setdefault(part,{}).setdefault(mat,[]).append(
            (p.reshape(-1,3),uv.reshape(-1,2),f[:,::-1] if flip else f,c))

    def save(self,path=target):
        g = self.g
        for name,materials in self.parts.items():
            g['scenes'][0]['nodes'].append(len(g['nodes']))
            g['nodes'].append(dict(name=name,mesh=len(g['meshes']),skin=0))
            mesh = dict(name=name,primitives=[])
            g['meshes'].append(mesh)
            for mat,blocks in materials.items():
                points,tex,faces,tints = zip(*blocks)
                v = np.vstack(points)
                offsets = np.cumsum([0]+list(map(len,points)))
                f = np.vstack([a+b for a,b in zip(faces,offsets)])
                assert len(v)<65535
                a,b,c = v[f].transpose(1,0,2)
                n = np.zeros_like(v)
                for k in range(3):
                    np.add.at(n,f[:,k],np.cross(b-a,c-a))
                if name=='Body':
                    merged = np.zeros((len(self.weights),3))
                    np.add.at(merged,self.body_ids,n)
                    n = merged[self.body_ids]
                n = unit(n)
                assert np.all(np.linalg.norm(n,axis=1)>.99),name
                if name=='Body':
                    weights = self.weights[self.body_ids]
                elif name in ('Crop','Eyes','Oral'):
                    weights = np.zeros((len(v),len(self.names)))
                    weights[:,self.names.index('Jaw' if name=='Oral' else 'Head')] = 1
                else:
                    dist,idx = self.tree.query(v,k=12)
                    weights = np.einsum('ij,ijk->ik',1/(dist+.003)**3,self.weights[idx])
                if name in ('Tee','Flannel','Trucker'):
                    # Keep lapels and collar on the chest when the head turns.
                    x,y,z = v.T
                    collar = ramp(y,1.425,1.51)*ramp(abs(x),.19,.114)
                    weights /= weights.sum(1,keepdims=True)
                    weights *= 1-collar[:,None]
                    weights[:,self.names.index('Chest')] += collar
                j = weights.argsort()[:,-4:][:,::-1]
                w = np.take_along_axis(weights,j,axis=1)
                w /= w.sum(1,keepdims=True)
                color = np.minimum(np.vstack(tints),1)**2.2
                attrs = {key:self.acc(value.astype(dtype),typ) for key,value,dtype,typ in [
                    ('POSITION',v,'f4','VEC3'),('NORMAL',n,'f4','VEC3'),('TEXCOORD_0',np.vstack(tex),'f4','VEC2'),
                    ('COLOR_0',np.repeat(color,3,axis=1),'f4','VEC3'),('JOINTS_0',j,'u1','VEC4'),('WEIGHTS_0',w,'f4','VEC4')]}
                mesh['primitives'].append(dict(attributes=attrs,indices=self.acc(f.flatten().astype('u2'),'SCALAR'),material=self.materials[mat]))
        self.b.extend(bytes(-len(self.b)%4))
        g['buffers'][0]['byteLength'] = len(self.b)
        js = json.dumps(g,separators=(',',':')).encode()
        js += b' '*(-len(js)%4)
        path.write_bytes(struct.pack('<4sII',b'glTF',2,28+len(js)+len(self.b))+
            struct.pack('<I4s',len(js),b'JSON')+js+struct.pack('<I4s',len(self.b),b'BIN\0')+self.b)


