"""Offline audio lookup only: 2 m surface cells + actual nearest-to-cell-centre T9 tree per 15.625 m bin.
Provenance: UNBOUND's own OSM-derived road meshes/masks and T9 canopy placement. No new map geometry."""
import sys,json,struct,gzip,zlib,base64,math
from pathlib import Path
import numpy as np
from PIL import Image,ImageDraw
from collections import defaultdict, Counter
Image.MAX_IMAGE_PIXELS=100000000
src=Path(sys.argv[1])/'game/world/tomsk'
D=np.array([19827.137455,21293.931121]); root=Path(__file__).parent
trees=defaultdict(dict); exc=set(json.loads((src/'TomskT10T13T9Excluded.json').read_text('utf8')))
with (src/'TomskT9Cells.pack').open('rb') as f:
 for off,n,num in json.loads((src/'TomskT9Cells.index.json').read_text())['cells'].values():
    f.seek(off)
    for r in json.loads(gzip.decompress(f.read(n))):
        if r[1] not in ('tree','pine') or r[0] in exc:continue
        x=(r[2]+D[0]/2)/500;z=(r[4]+D[1]/2)/500
        i,j=math.floor(x),math.floor(z)
        if not(0<=i<40 and 0<=j<43):continue
        sx=(x-i)*32;sz=(z-j)*32;u,v=int(sx),int(sz);dx=sx-u;dz=sz-v;dist=(dx-.5)**2+(dz-.5)**2
        k=v*32+u;d=trees[j*40+i]
        if k not in d or d[k][0]>dist:d[k]=(dist,1+round(dx*254),1+round(dz*254))
green=Image.open(src/'TomskT10T13Green.png').convert('L')
surf=Image.open(src/'TomskT8CitySurfaces.png').convert('RGB')
masks=json.loads((src/'TomskT7CityRoadMasks.json').read_text())
raw=(src/'TomskT7RoadsDistrictOpt.t5r').read_bytes();assert raw[:4]==b'T5R1'
def sample(img,i,j):
 x=np.clip(((i*500+np.arange(250)*2+1)*img.width/D[0]).astype('int32'),0,img.width-1)
 y=np.clip(((j*500+np.arange(250)*2+1)*img.height/D[1]).astype('int32'),0,img.height-1)
 box=(x[0],y[0],x[-1]+1,y[-1]+1)
 return np.asarray(img.crop(box))[np.ix_(y-y[0],x-x[0])]
alltiles=[];counts=Counter();materials=Counter()
for tid in range(40*43):
 i,j=tid%40,tid//40
 patch=np.zeros((250,250),'uint8');a=sample(surf,i,j)
 patch[sample(green,i,j)>133]=3;patch[a[:,:,1]>127]=2;patch[a[:,:,0]>127]=1
 im=Image.fromarray(patch);draw=ImageDraw.Draw(im)
 off,n,*_=struct.unpack_from('<QIIII',raw,32+24*tid)
 if n:
    b=gzip.decompress(raw[off:off+n]);assert b[:4]==b'T5M1';p=16
    for g in range(5):
        nv,ni=struct.unpack_from('<II',b,p);p+=8
        vs=np.frombuffer(b,dtype='<f4',count=nv*3,offset=p).reshape(-1,3)[:,[0,2]]*.5;p+=nv*12
        ix=np.frombuffer(b,dtype='<u4',count=ni,offset=p).reshape(-1,3);p+=ni*4
        if not ni or g==3:continue
        code=np.full(len(ix),0 if g==2 else 1);mr=masks.get(str(tid),{}).get(str(g))
        if mr and mr['vertices']==nv:
            tt=np.frombuffer(zlib.decompress(base64.b64decode(mr['blob'])),dtype='uint8').reshape(-1,6)[ix].astype('uint16').sum(axis=1)
            use=np.any(tt,axis=1);code[use]=np.array([1,1,2,0,1,3])[tt[use].argmax(axis=1)]
        for tri,c in zip(vs[ix].reshape(-1,6).tolist(),code.tolist()):draw.polygon(tri, fill=c)
 patch=np.asarray(im)
 tc=bytearray(2048)
 for k,(_,a,b) in trees[tid].items():tc[2*k:2*k+2]=bytes([a,b])
 if not patch.any() and not any(tc):continue
 for m in set(patch.flat):materials[int(m)]+=int(np.sum(patch==m))
 blob=zlib.compress(patch.tobytes()+tc,8)
 alltiles.append(f'{tid}: PackedByteArray("{base64.b64encode(blob).decode()}")')
 counts['raw_bytes']+=64548;counts['zlib_bytes']+=len(blob);counts['tree_bins']+=len(trees[tid])
(root/'AudioAtlas.tres').write_text('[gd_resource type="Resource" load_steps=2 format=3]\n[ext_resource type="Script" path="res://game/audio_fx/AudioAtlas.gd" id="1"]\n[resource]\nscript = ExtResource("1")\ntiles = {\n'+',\n'.join(alltiles)+'\n}\n',encoding='ascii')
print('baked tiles',len(alltiles),'counts',dict(counts),'materials',dict(materials))
