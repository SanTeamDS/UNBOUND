import argparse,json,struct,pathlib,time
import numpy as np
from scipy.spatial import cKDTree
ROOT=pathlib.Path(__file__).resolve().parents[1]
AUX=ROOT/'QA'
GLBS=ROOT/'godot/vehicles/unbound/view'
EPS=1e-5
def load_gltf(path):
 b=path.read_bytes(); n=struct.unpack_from('<I',b,12)[0]; j=json.loads(b[20:20+n]); raw=b[28+n:]
 types={5126:('<f4',4),5125:('<u4',4),5123:('<u2',2),5121:('u1',1)}
 def a(i):
  c=j['accessors'][i];v=j['bufferViews'][c['bufferView']];dt,sz=types[c['componentType']]; cols={'SCALAR':1,'VEC3':3,'VEC2':2}[c['type']]; stride=v.get('byteStride',cols*sz); off=v.get('byteOffset',0)+c.get('byteOffset',0)
  return np.ndarray((c['count'],cols),dtype=dt,buffer=raw,offset=off,strides=(stride,sz))
 def mesh(i):
  ret=[]
  for p in j['meshes'][i]['primitives']:
   v=a(p['attributes']['POSITION']); ind=a(p['indices']).reshape(-1,3)
   ret.append(np.asarray(v[ind],dtype=np.float32))
  return np.concatenate(ret)
 return j,mesh
def labels(t,default):
 c=t.mean(1); lab=np.full(len(t),default,dtype='<U20')
 if default=='cabin':
  x,y,z=c.T
  lab[(z<.075)&(y<.34)]='footwell/floor'
  lab[(z<.075)&(y>=.34)]='dashboard'
  lab[(z>=.075)&(x<-.10)&(y<1.38)]='driver seat/trim'
  lab[(abs(x)<=.18)&(y>.32)&(y<1.12)]='center console'
 return lab
class Broad:
 def __init__(self,t,label):
  self.t=t;self.labels=label
  self.mn=t.min(1);self.mx=t.max(1);self.c=t.mean(1);self.rad=np.linalg.norm(t-self.c[:,None],axis=-1).max(1)
  self.groups=[]
  for lo,hi in zip([0,.012,.03,.075,.16,.35,.8],[.012,.03,.075,.16,.35,.8,10.]):
   ids=np.flatnonzero((self.rad>=lo)&(self.rad<hi))
   if len(ids):self.groups.append((ids,cKDTree(self.c[ids]),self.rad[ids].max()))
 def intersections(self,a):
  amin=a.min(1);amax=a.max(1);ctr=a.mean(1);ar=np.linalg.norm(a-ctr[:,None],axis=-1).max(1)
  found=[]
  for ids,tree,r in self.groups:
   res=tree.query_ball_point(ctr,ar+r+EPS)
   lens=np.fromiter(map(len,res),dtype=np.int64,count=len(res)); total=lens.sum()
   if not total:continue
   bi=np.repeat(np.arange(len(a)),lens);ci=ids[np.concatenate(res).astype(int)]
   keep=((amin[bi]<=self.mx[ci]+EPS)&(amax[bi]>=self.mn[ci]-EPS)).all(1); bi=bi[keep];ci=ci[keep]
   if not len(bi):continue
   yes=sat(a[bi],self.t[ci])
   if yes.any():found.append(np.stack([bi[yes],ci[yes]],axis=1))
  return np.concatenate(found) if found else np.empty((0,2),dtype=np.int64)
def sat(A,B):
 # SAT for two triangle surfaces, with extra in-plane axes for coplanar.
 ea=np.roll(A,-1,axis=1)-A;eb=np.roll(B,-1,axis=1)-B
 na=np.cross(ea[:,0],ea[:,1]); nb=np.cross(eb[:,0],eb[:,1])
 axis=[na,nb]
 for i in range(3):
  for j in range(3):axis.append(np.cross(ea[:,i],eb[:,j]))
 for i in range(3):axis.append(np.cross(na,ea[:,i]));axis.append(np.cross(nb,eb[:,i]))
 active=np.ones(len(A),bool)
 for ax in axis:
  l=np.linalg.norm(ax,axis=1);ok=l>1e-8
  if not ok.any():continue
  ax=ax/np.maximum(l[:,None],1e-8)
  pa=np.einsum('nki,ni->nk',A,ax);pb=np.einsum('nki,ni->nk',B,ax)
  active&=((pa.max(1)+EPS>=pb.min(1))&(pb.max(1)+EPS>=pa.min(1)))|(~ok)
  if not active.any():break
 return active
def body(path):
 d=json.loads(path.read_text(encoding='utf-8')); names=d['names']; binds=d['binds']; mi=np.asarray([x[1] for x in binds],np.float32).reshape(-1,4,4);bm=np.asarray([x[0] for x in binds]);pos=[]; wg=[]; ids=[]; tris=[];regions=[];o=0
 def region(n):
  n=n.lower()
  if 'toes' in n or 'foot' in n:return 'shoe'
  if 'lowerleg' in n:return 'shin'
  if 'upperleg' in n:return 'thigh'
  if n=='hips':return 'pelvis'
  if n in ('root','spine','chest','neck'):return 'torso'
  if 'head' in n:return 'head'
  if 'upperarm' in n or 'shoulder' in n:return 'upperarm'
  if 'lowerarm' in n:return 'forearm'
  return 'hand'
 for s in d['surfaces']:
  v=np.asarray(s['vertices'],np.float32);b=np.asarray(s['bones']).reshape(len(v),-1);w=np.asarray(s['weights'],np.float32).reshape(len(v),-1);h=np.concatenate([v,np.ones((len(v),1),np.float32)],axis=1)
  pos.append(np.einsum('nkij,nj->nki',mi[b],h));ids.append(bm[b]);wg.append(w)
  f=np.asarray(s['triangles']).reshape(-1,3) if len(s['triangles']) else np.arange(len(v)).reshape(-1,3);tris.append(f+o);o+=len(v)
  major=bm[b[np.arange(len(v)),w.argmax(1)]];regions.extend(region(names[i]) for i in major)
 tri=np.concatenate(tris); regs=np.asarray(regions); freq=np.asarray([np.sum(regs[tri]==q,axis=1) for q in ['shoe','shin','thigh','pelvis','torso','head','upperarm','forearm','hand']]); tr=np.asarray(['shoe','shin','thigh','pelvis','torso','head','upperarm','forearm','hand'])[freq.argmax(0)]
 return d,np.concatenate(pos),np.concatenate(ids),np.concatenate(wg),tri,regs,tr
def skin(m,pos,ids,w):return (np.einsum('nkij,nkj->nki',m[ids],pos)[...,:3]*w[...,None]).sum(1)
def inv_door(t,ratio):
 h=np.array([-.83,.78,-.553]);ang=np.deg2rad(68.*ratio); c=np.cos(ang);s=np.sin(ang);R=np.array([[c,0,s],[0,1,0],[-s,0,c]])
 return (t-h)@R.T+h
def main():
 ap=argparse.ArgumentParser();ap.add_argument('pose',type=pathlib.Path);ap.add_argument('--step',type=int,default=3);ap.add_argument('--cabin-only',action='store_true');ap.add_argument('--output',type=pathlib.Path,required=True);aa=ap.parse_args()
 d,pos,ids,w,f,vreg,freg=body(AUX/'NativeSeatMeshExport-old.json')
 j,m=load_gltf(GLBS/'sport97_cabin.glb');ct=m(0);inner=m(1)
 if aa.cabin_only:
  car=ct;car_l=labels(ct,'cabin');dtri=inner;d_l=labels(inner,'door inner')
 else:
  j2,m2=load_gltf(GLBS/'sport97.glb');shell=m2(0);door=m2(9)
  # Door mesh node and hinge translations in actual GLB cancel.
  car=np.concatenate([ct,shell]);car_l=np.concatenate([labels(ct,'cabin'),labels(shell,'shell')]);dtri=np.concatenate([inner,door]);d_l=np.concatenate([labels(inner,'door inner'),labels(door,'door shell')])
 # Only vehicle geometry plausibly reachable from driver's side.
 lo=np.array([-2.3,.03,-.9]);hi=np.array([.22,1.90,1.25])
 keep=((car.max(1)>=lo)&(car.min(1)<=hi)).all(1);car=car[keep];car_l=car_l[keep]
 static=Broad(car,car_l);doors=Broad(dtri,d_l)
 source=json.loads(aa.pose.read_text(encoding='utf-8'))
 assert source['bone_names']==d['names'], 'pose rig is not the exported actual skin'
 rows=[]; totals={}; start=time.time()
 # Exact triangles over all selected frames. Step=1 for final exhaustive gate.
 for i,rec in enumerate(source['frames']):
  if i%aa.step and not (.97<=rec['t']<=1.):continue
  if rec['t']<.18:continue
  mtx=np.asarray(rec['matrices'],np.float32).reshape(-1,4,4);v=skin(mtx,pos,ids,w)
  A=v[f]
  ok=((A.max(1)>=lo)&(A.min(1)<=hi)).all(1);fid=np.flatnonzero(ok);A=A[ok]
  hits=static.intersections(A); dh=doors.intersections(inv_door(A,rec['door']))
  summary={}
  for p,l in [(hits,static.labels),(dh,doors.labels)]:
   if len(p):
    for x,y in zip(freg[fid[p[:,0]]],l[p[:,1]]):
     key=str(x)+' / '+str(y);summary[key]=summary.get(key,0)+1;totals[key]=totals.get(key,0)+1
  rows.append({'frame':i,'t':rec['t'],'exiting':rec['exiting'],'contacts':summary})
  if i%45==0:print('frame',i,'pairs',sum(summary.values()),'sec',round(time.time()-start,1),flush=True)
 result={'frames':rows,'totals':totals,'static_triangles':len(car),'door_triangles':len(dtri),'elapsed':time.time()-start,'warning':'triangle crossings/coincident contacts, not penetration depth; pelvis/cushion and soles/carpet contact may be intentional'}
 aa.output.write_text(json.dumps(result,indent=2),encoding='utf-8')
 print('checked',len(rows),'frames',len(car),'static tris /',len(dtri),'door tris; elapsed',round(result['elapsed'],2),'s')
 for k,n in sorted(totals.items(),key=lambda x:-x[1])[:40]:
  worst=max((r['contacts'].get(k,0),r['frame'],round(r['t'],3)) for r in rows);print(k,n,'worst',worst)
if __name__=='__main__':main()
