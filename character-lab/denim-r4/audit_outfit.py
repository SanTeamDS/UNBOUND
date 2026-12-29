"""Audit exported skinned surfaces against the current Foundation, including UV seams."""
import numpy as np
from asset import array,read,here,target

base,src = read(here/'Foundation.glb')
g,data = read(target)
def binds(doc,raw):
    return array(doc,raw,doc['skins'][0]['inverseBindMatrices'])
assert np.array_equal(binds(g,data),binds(base,src))
assert g['nodes'][:56] == base['nodes'][:56]
names = [g['nodes'][i]['name'] for i in g['skins'][0]['joints']]
assert len(names)==55
assert {m['name'] for m in g['meshes']} == {
    'Body','Eyes','Oral','Crop','Tee','Flannel','Trucker','Jeans','Boots'}
for mesh in g['meshes']:
    total=0
    for part in mesh['primitives']:
        p,n,t,j,w = [array(g,data,part['attributes'][k])
                     for k in ('POSITION','NORMAL','TEXCOORD_0','JOINTS_0','WEIGHTS_0')]
        f = array(g,data,part['indices']).reshape(-1,3)
        assert np.isfinite(p).all() and np.isfinite(t).all()
        assert np.allclose(np.linalg.norm(n,axis=1),1)
        assert j.max()<55 and (w>=0).all() and np.allclose(w.sum(1),1)
        if mesh['name']=='Crop':
            assert np.all(j[w>0]==names.index('Head'))
        a,b,c = p[f].transpose(1,0,2)
        assert np.all(np.linalg.norm(np.cross(b-a,c-a),axis=1)>0)
        total += len(f)
    print(mesh['name'],total)

for material in g['materials']:
    if material['name'] in ('Coal','Indigo','Hide','Edge','Trim'):
        for entry in (material['normalTexture'],material['pbrMetallicRoughness']['metallicRoughnessTexture']):
            assert g['textures'][entry['index']]['source'] < len(g['images'])
