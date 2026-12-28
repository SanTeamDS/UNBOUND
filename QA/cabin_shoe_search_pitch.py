import json,pathlib,time
import numpy as np
from cabin_geometry_review import body,skin,Broad,labels
Q=pathlib.Path(__file__).resolve().parent
def read(n):return np.fromfile(Q/'NativeSport97ImportedMesh'/f'{n}.f32',dtype='<f4').reshape(-1,3,3)
d,pos,ids,w,tri,vreg,freg=body(Q/'NativeSeatMeshExport-old.json')
data=json.loads((Q/'NativeCabinR4Pose-v2.json').read_text(encoding='utf-8'))
r=next(x for x in data['frames'] if not x['exiting'] and x['t']>=.9999)
m=np.asarray(r['matrices'],np.float32).reshape(-1,4,4);v=skin(m,pos,ids,w)
names=np.asarray(d['names']);primary=names[ids[np.arange(len(v)),w.argmax(1)]]
car=np.concatenate([read('cabin'),read('shell'),read('door_inner'),read('door_shell')])
lo=np.array([-.80,.26,-.77]);hi=np.array([.02,.65,.10]); sel=((car.max(1)>=lo)&(car.min(1)<=hi)).all(1);car=car[sel]
print('actual imported footwell triangles',len(car),flush=True)
B=Broad(car,np.full(len(car),'actual'))
out={}
for side in ('Left','Right'):
 ank=np.array(r['joints'][side+'Foot'])
 region=np.array([x.startswith(side) and ('Foot' in x or 'Toes' in x) for x in primary])
 f=tri[(np.sum(region[tri],axis=1)>=2)]
 shoe=v[f];print(side,'shoe triangles',len(shoe),'base exact contacts',len(B.intersections(shoe)),flush=True)
 result=[];start=time.time()
 # Exact rigid shoe geometry under admissible stance orientations, seated
 # foot contacts on measured carpet. No body/asset changes.
 for dx in [-.05,0.,.05]:
  for dz in [-.19,-.16,-.13,-.10,-.075,-.05,-.025,0.]:
   for yaw in [-10,0,10]:
    for pitch in [-18,-9,9,18]:
     a=np.deg2rad(yaw);C=np.array([[np.cos(a),0,np.sin(a)],[0,1,0],[-np.sin(a),0,np.cos(a)]])
     t=np.deg2rad(pitch);P=np.array([[1,0,0],[0,np.cos(t),-np.sin(t)],[0,np.sin(t),np.cos(t)]])
     sh=(shoe-ank)@(C@P).T+ank+np.array([dx,0,dz]);dy=.305-sh[...,1].min();sh[...,1]+=dy
     count=len(B.intersections(sh))
     result.append(dict(x=float(ank[0]+dx),z=float(ank[2]+dz),y=float(ank[1]+dy),yaw=yaw,pitch=pitch,pairs=count,dx=dx,dz=dz))
 best=sorted(result,key=lambda r:(r['pairs'],r['z']+abs(r['dx'])*.45+abs(r['yaw'])*.0004+abs(r['pitch'])*.0006))[:12]
 print(side,'elapsed',round(time.time()-start,1),'best',best[:5],flush=True);out[side]=best
(Q/'NativeCabinR4-v2-shoe-pitch-search.json').write_text(json.dumps(out,indent=2),encoding='utf-8')
