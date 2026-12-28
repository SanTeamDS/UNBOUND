"""Numerical gates on the delivered Foundation GLB, including welded UV seams."""
import numpy as np
from asset import array,read,here
import anatomy as m

g,data = read(here/'Foundation.glb')
joints = g['skins'][0]['joints']
assert [g['nodes'][i]['name'] for i in joints]==m.names
rest = -array(g,data,g['skins'][0]['inverseBindMatrices'])[:,12:15]
assert np.allclose(rest,[m.rest[k] for k in m.names])
for mesh in g['meshes']:
    for prim in mesh['primitives']:
        p,n,j,w = [array(g,data,prim['attributes'][k])
                   for k in ('POSITION','NORMAL','JOINTS_0','WEIGHTS_0')]
        f = array(g,data,prim['indices']).reshape(-1,3)
        assert np.isfinite(p).all() and np.allclose(np.linalg.norm(n,axis=1),1)
        assert j.max()<55 and (w>=0).all() and np.allclose(w.sum(1),1)
        a,b,c = p[f].transpose(1,0,2)
        assert np.min(np.linalg.norm(np.cross(b-a,c-a),axis=1))>0
        print(mesh['name'],len(f),'triangles')
        if mesh['name']!='Body':
            continue
        verts,first,ids = np.unique(p,axis=0,return_index=True,return_inverse=True)
        assert np.allclose(j[first][ids],j) and np.allclose(w[first][ids],w)
        tris = ids[f]
        edges = np.vstack([tris[:,[0,1]],tris[:,[1,2]],tris[:,[2,0]]])
        unique,counts = np.unique(np.sort(edges,axis=1),axis=0,return_counts=True)
        assert np.all(counts==2)
        assert len(np.unique(edges,axis=0))==len(edges)
        print(len(verts),'welded vertices;',len(unique),'paired edges')
        print('Height, span (m)',np.ptp(p,axis=0)[[1,0]])
