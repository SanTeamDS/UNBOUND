"""Offline proof from the exported GLB and sampled game transforms."""
import sys,json,io
import numpy as np
from PIL import Image
from scipy.spatial.transform import Rotation
from asset import array,read,here,origin,unit,target
sys.path.insert(0,str(origin))
from mesh_projection import raster
def select(path):
    global g,data,bones,names,rest,parents
    g,data = read(path)
    bones = g['skins'][0]['joints']
    names = [g['nodes'][i]['name'] for i in bones]
    rest = -array(g,data,g['skins'][0]['inverseBindMatrices'])[:,12:15]
    parents = {k:i for i,node in enumerate(g['nodes']) for k in node.get('children',[])}
select(target)
poses = json.loads((here.parents[1]/'review/character-original-R4/driver-poses.json').read_text(encoding='utf-8-sig'))
def pose(key):
    src = poses.get(key,{})
    src = src.get('bones',src)
    r = np.array([Rotation.from_quat(src[n]['q']).as_matrix() if src else np.eye(3) for n in names])
    p = {}
    def place(i):
        if i not in p:
            b = parents[bones[i]]
            if names[i] in ('Root','Hips') and src:
                p[i] = np.array(src[names[i]]['p'])
            elif b==0: p[i] = rest[i]
            else:
                j = bones.index(b)
                p[i] = place(j)+r[j]@(rest[i]-rest[j])
        return p[i]
    return r,np.array([place(i) for i in range(len(names))])

def render(key,angle,h=840,w=370,span=1.98,center=None,study=False):
    r,p = pose(key)
    a = np.radians(angle)
    view = np.array([[np.cos(a),0,-np.sin(a)],[0,1,0],[np.sin(a),0,np.cos(a)]])
    bg = np.linspace([45,46,49],[89,89,90],h)
    rgb = np.broadcast_to(bg[:,None,:],(h,w,3)).copy().reshape(-1,3)
    depth = np.full(w*h,-np.inf)
    if center is None: center = p[names.index('Hips')]+[0,-.055,0]
    for mesh in g['meshes']:
        for prim in mesh['primitives']:
            v,n,j,weights,uv,c = [array(g,data,prim['attributes'][k]) for k in
                ('POSITION','NORMAL','JOINTS_0','WEIGHTS_0','TEXCOORD_0','COLOR_0')]
            assert np.isfinite(v).all() and np.allclose(weights.sum(1),1) and j.max()<55
            f = array(g,data,prim['indices']).reshape(-1,3)
            mat = g['materials'][prim['material']]
            img = g['images'][mat['pbrMetallicRoughness']['baseColorTexture']['index']]
            b = g['bufferViews'][img['bufferView']]
            tex = np.asarray(Image.open(io.BytesIO(data[b['byteOffset']:b['byteOffset']+b['byteLength']])))
            q = np.sum(weights[:,:,None]*(np.einsum('nkij,nkj->nki',r[j],v[:,None,:]-rest[j])+p[j]),1)
            q = (q-center)@view.T
            nn = unit(np.einsum('nk,nkij,nj->ni',weights,r[j],n))@view.T
            xy = q[:,:2]*[h/span,-h/span]+[w/2,h/2]
            for y,x,t,bary in raster(xy,f,w,h):
                ids = f[t]
                z = (q[ids,2]*bary).sum(1)
                pix = y*w+x
                order = np.lexsort((-z,pix))
                keep = order[np.r_[True,np.diff(pix[order])!=0]]
                keep = keep[z[keep]>depth[pix[keep]]]
                if not len(keep): continue
                dst = pix[keep]
                depth[dst] = z[keep]
                def interp(attr):
                    return (attr[ids[keep]]*bary[keep,:,None]).sum(1)
                normal = unit(interp(nn))
                normal[normal[:,2]<0]*=-1
                light = .36+.74*np.maximum(0,normal@unit(np.array([-.61,.78,.64])))+.34*np.maximum(0,normal@np.array([.86,.42,-.22]))
                u,vv = ((interp(uv)%1)*tex.shape[0]).astype(int).T%tex.shape[0]
                albedo = tex[vv,u]*interp(c)**(1/2.2)
                if study and mesh['name']=='Body':
                    height = interp(v)[:,1]
                    albedo[(height>.688)&(height<1.035)] = [34,44,58]
                rgb[dst] = albedo*light[:,None]**.77
                if mat['name']=='Eye':
                    shine = np.maximum(0,normal@unit(np.array([-.15,-.013,1.])))**515
                    rgb[dst] += 172*shine[:,None]
    return Image.fromarray(rgb.reshape(h,w,3).clip(0,255).astype('u1'))

def sheet(name,panels):
    Image.fromarray(np.hstack(panels)).save(here/name)
if __name__=='__main__':
    sheet('Turn.png',[render('idle',a) for a in [0,38,90,180]])
    sheet('Motion.png',[render(k,a,650,510,2.1) for k,a in [('walk',33),('brace',65),('seat',75)]])

def stride():
    sequence = json.loads((here.parents[1]/'build/denim-r4/stride.json').read_text())
    poses.update(sequence)
    frames = [render(key,47,520,340,2.1,[0,.94,0]) for key in sorted(sequence,key=int)]
    frames[0].save(here/'Walk.gif',save_all=True,append_images=frames[1:],duration=50,loop=0)
    sheet('Stride.png',frames[::5])

if __name__=='__main__' and '--walk' in sys.argv:
    stride()
