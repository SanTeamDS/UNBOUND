import pathlib,json,sys,numpy as np
from cabin_geometry_review import body,skin
Q=pathlib.Path(__file__).resolve().parent
def read(n):return np.fromfile(Q/'NativeSport97ImportedMesh'/f'{n}.f32',dtype='<f4').reshape(-1,3,3)
cabin=read('cabin');shell=read('shell')
T=np.concatenate([cabin,shell])
# Exact scalar ray intersection through triangle projections. Projected
# barycentrics, not the rigid-body collision volume.
def ray(P,axis,mesh=T):
 plane=[i for i in range(3) if i!=axis]
 A=mesh[:,0,:][:,plane];B=mesh[:,1,:][:,plane];C=mesh[:,2,:][:,plane]
 d=B-A;e=C-A;q=np.asarray(P,dtype=float)-A
 cross=lambda v,w:v[:,0]*w[:,1]-v[:,1]*w[:,0]
 den=cross(d,e);ok=np.abs(den)>1e-10;den=np.where(ok,den,1)
 u=cross(q,e)/den;w=cross(d,q)/den
 ok&=(u>=-1e-7)&(w>=-1e-7)&(u+w<=1.0000001)
 val=mesh[:,0,axis]+u*(mesh[:,1,axis]-mesh[:,0,axis])+w*(mesh[:,2,axis]-mesh[:,0,axis])
 return val[ok]
roof=T[(T.max(1)[:,1]>=1.25)&(T.min(1)[:,1]<=1.55)&(T.max(1)[:,0]>=-.50)&(T.min(1)[:,0]<=-.18)&(T.max(1)[:,2]>=.05)&(T.min(1)[:,2]<=.72)]
seat=cabin[(cabin.max(1)[:,1]>=.34)&(cabin.min(1)[:,1]<=.62)&(cabin.max(1)[:,0]>=-.58)&(cabin.min(1)[:,0]<=-.12)&(cabin.max(1)[:,2]>=.07)&(cabin.min(1)[:,2]<=.52)]
back=cabin[(cabin.max(1)[:,1]>=.50)&(cabin.min(1)[:,1]<=1.36)&(cabin.max(1)[:,0]>=-.60)&(cabin.min(1)[:,0]<=-.10)&(cabin.max(1)[:,2]>=.38)&(cabin.min(1)[:,2]<=.76)]
print('Actual imported vertical headroom at driver center x=-.347')
for z in [.18,.24,.30,.34,.38,.42,.46,.50,.54,.58]:
 r=ray([-.347,z],1,roof);r=r[r>1.25];s=ray([-.347,z],1,seat);s=s[(s>=.35)&(s<=.54)]; print(round(z,3),'roof',round(float(r.min()),4) if len(r) else None,'cushion',round(float(s.max()),4) if len(s) else None,'headroom',round(float(r.min()-s.max()),4) if len(r) and len(s) else None)
d,p,ids,w,tri,vr,fr=body(Q/'NativeSeatMeshExport-old.json')
for version in ('v2','v3'):
 source=json.loads((Q/f'NativeCabinR4Pose-{version}.json').read_text());r=next(x for x in source['frames'] if not x['exiting'] and x['t']>=.9999)
 v=skin(np.asarray(r['matrices'],np.float32).reshape(-1,4,4),p,ids,w)
 arr=v[(vr=='head')&(v[:,1]>1.30)]
 head=[]
 for x,y,z in arr:
  a=ray([x,z],1,roof);a=a[a>1.25]
  if len(a):head.append((float(a.min()-y),[float(x),float(y),float(z)],float(a.min())))
 arr=v[(vr=='pelvis')&(v[:,1]<.59)&(v[:,2]>.10)&(v[:,2]<.43)]
 butt=[]
 for x,y,z in arr:
  a=ray([x,z],1,seat);a=a[(a>=.35)&(a<=.54)]
  if len(a):butt.append((float(y-a.max()),[float(x),float(y),float(z)],float(a.max())))
 arr=v[(vr=='torso')&(v[:,1]>.58)&(v[:,1]<1.22)&(v[:,2]>.35)]
 backgap=[]
 for x,y,z in arr:
  a=ray([x,y],2,back);a=a[(a>=.38)&(a<=.76)]
  if len(a):backgap.append((float(a.min()-z),[float(x),float(y),float(z)],float(a.min())))
 print(version,'head max y',float(v[vr=='head'][:,1].max()),'roof gap worst',min(head) if head else None,'butt/cushion worst',min(butt) if butt else None,'backrest worst',min(backgap) if backgap else None)
