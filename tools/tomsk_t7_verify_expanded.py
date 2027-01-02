"""Independent expanded-stage geometry/stitch checks and exact long-chord QA probes."""
import base64,zlib,json,sys
from pathlib import Path
import numpy as np
import tomsk_t7_world_patch as w
stage=w.OUT.parent/'patch-expanded';basepack=w.RoadPack();pack=w.RoadPack(stage/'TomskT7Roads.t5r')
prior=w.OUT.parent/'patch-basanda-local';other=w.RoadPack(prior/'TomskT7Roads.t5r')
def changed(a,b):
 return [i for i in range(a.nt) if (a.blob[a.desc[i][0]:a.desc[i][0]+a.desc[i][1]] if a.desc[i][0] else b'')!=(b.blob[b.desc[i][0]:b.desc[i][0]+b.desc[i][1]] if b.desc[i][0] else b'')]
assert changed(basepack,pack)==[872,1459] and changed(other,pack)==[872]
s=w.Surfaces(use_t5_bridge=True);patch=json.loads((stage/'TomskT7Terrain.json').read_text('utf8'));old=json.loads((prior/'TomskT7Terrain.json').read_text('utf8'));assert patch['1459']==old['1459']
seams=[];indices={}
for k,v in patch.items():
 i=int(k);raw=np.frombuffer(zlib.decompress(base64.b64decode(v['blob'])),dtype='<f4').reshape(-1,3,3);idx=w.MeshHeightIndex(raw);indices[i]=idx;x,z=i%40,i//40
 gx=s.gx[x*32:x*32+33];gz=s.gz[z*32:z*32+33];N=301;xb=np.linspace(gx[0],gx[-1],N);zb=np.linspace(gz[0],gz[-1],N)
 pts=np.r_[np.c_[xb,np.full(N,gz[0])],np.c_[xb,np.full(N,gz[-1])],np.c_[np.full(N,gx[0]),zb],np.c_[np.full(N,gx[-1]),zb]].astype('float32').astype(float)
 h=idx.query(pts,tolerance=1e-4);err=abs(h-s.grid(pts));assert np.all(np.isfinite(h)) and np.max(err)<.003
 seams.append(dict(sector=i,queries=len(pts),max_error_m=float(np.max(err))))
r=pack.mesh(872);road=w.MeshHeightIndex(np.concatenate([p[ix] for p,ix in r[:3] if len(ix)]));f=json.loads((stage/'long-fixture.json').read_text('utf8'));aa,bb=map(np.array,(f['runs'][0]['start_xz'],f['runs'][0]['end_xz']));v=bb-aa;L=np.linalg.norm(v);normal=np.array([-v[1],v[0]])/L
p=aa+np.linspace(0,1,401)[:,None]*v;q=(p[:,None,:]+normal[None,None,:]*np.array([-1.,0,1.])[None,:,None]).reshape(-1,2)
g=indices[872].query(q);skin=road.query(q);err=abs(skin-g-.018);assert np.isfinite(g).all() and np.isfinite(skin).all() and np.max(err)<.035
qa=json.loads((stage/'fixture.json').read_text('utf8'));qa['runs']=json.loads((w.OUT/'fixture.json').read_text('utf8'))['runs']
for j in np.linspace(0,len(q)//3-1,25).astype(int):
 for k in range(3):
  i=j*3+k;qa['probes'].append(dict(sector=872,xz=q[i].tolist(),solid_y=float(g[i]),skin_y=float(skin[i]),delta_m=0.))
(stage/'qa-fixture.json').write_text(json.dumps(qa,indent=2),encoding='utf8')
report=dict(changed_owner_payloads=changed(basepack,pack),unchanged_owner_payloads=basepack.nt-2,seams=seams,long_chord_probes=len(q),long_chord_max_skin_error_m=float(np.max(err)),long_chord_length_m=float(L),qa_probes=len(qa['probes']))
(stage/'independent-geometry.json').write_text(json.dumps(report,indent=2),encoding='utf8');print(json.dumps(report,indent=2))
