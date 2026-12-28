import pathlib,json,time,numpy as np
from cabin_geometry_review import body,skin,Broad,labels
Q=pathlib.Path(__file__).resolve().parent
def read(n):return np.fromfile(Q/'NativeSport97ImportedMesh'/f'{n}.f32',dtype='<f4').reshape(-1,3,3)
cabin=read('cabin');shell=read('shell');door=read('door_inner');car=np.concatenate([cabin,shell,door])
d,pos,ids,w,tri,vreg,freg=body(Q/'NativeSeatMeshExport-old.json')
src=json.loads((Q/'NativeCabinR4Pose-v2.json').read_text());r=next(x for x in src['frames'] if not x['exiting'] and x['t']>=.9999)
base=np.asarray(r['matrices'],np.float32).reshape(-1,4,4); names=d['names'];parents=d['parents'];hip=names.index('Hips')
inside={}
for name in ['Hips','Spine','Chest','Neck','Head']:
 b=names.index(name);desc=[]
 for i in range(len(names)):
  j=i
  while j>=0 and j!=b:j=parents[j]
  if j==b:desc.append(i)
 inside[name]=(b,np.asarray(desc))
def turn(m,name,angle):
 a=np.deg2rad(angle);C=np.array([[1.,0,0],[0,np.cos(a),-np.sin(a)],[0,np.sin(a),np.cos(a)]],np.float32)
 b,ix=inside[name]; pivot=m[b,:3,3].copy();m[ix,:3,:3]=np.einsum('ij,njk->nik',C,m[ix,:3,:3]);m[ix,:3,3]=(m[ix,:3,3]-pivot)@C.T+pivot
def ray_grid(mesh,axis,limits,axis_bounds,pick,step=.015):
 plane=[i for i in range(3) if i!=axis]
 lo=np.array([q[0] for q in limits]);hi=np.array([q[1] for q in limits]);n=np.floor((hi-lo)/step).astype(int)+1
 mesh=mesh[((mesh.max(1)[:,plane]>=lo)&(mesh.min(1)[:,plane]<=hi)).all(1)&(mesh.max(1)[:,axis]>=axis_bounds[0])&(mesh.min(1)[:,axis]<=axis_bounds[1])]
 A=mesh[:,0,:][:,plane];B=mesh[:,1,:][:,plane];C=mesh[:,2,:][:,plane];d=B-A;e=C-A
 cross=lambda v,w:v[:,0]*w[:,1]-v[:,1]*w[:,0];den=cross(d,e);ok=np.abs(den)>1e-10;den=np.where(ok,den,1)
 grid=np.full(tuple(n),np.nan,np.float32)
 for i in range(n[0]):
  for j in range(n[1]):
   q=lo+step*np.array([i,j])-A;u=cross(q,e)/den;w0=cross(d,q)/den
   hit=ok&(u>=-1e-6)&(w0>=-1e-6)&(u+w0<=1.000001)
   z=mesh[:,0,axis]+u*(mesh[:,1,axis]-mesh[:,0,axis])+w0*(mesh[:,2,axis]-mesh[:,0,axis]);h=z[hit&(z>=axis_bounds[0])&(z<=axis_bounds[1])]
   if len(h):grid[i,j]=pick(h)
 return grid,lo,step,plane
def grid_at(g,v):
 a,lo,step,plane=g;coord=np.rint((v[:,plane]-lo)/step).astype(int);valid=((coord>=0)&(coord<np.array(a.shape))).all(1);ret=np.full(len(v),np.nan,np.float32);i=coord[valid];ret[valid]=a[i[:,0],i[:,1]];return ret
print('Build measured support/headroom/seatback grids',flush=True)
roof=ray_grid(car,1,[(-.60,-.10),(.06,.68)],(1.25,1.56),np.min)
cush=ray_grid(cabin,1,[(-.58,-.12),(.08,.44)],(.35,.545),np.max)
back=ray_grid(cabin,2,[(-.59,-.11),(.56,1.33)],(.38,.76),np.min)
core=np.isin(vreg,['pelvis','torso','head']);cp=pos[core];ci=ids[core];cw=w[core];cr=vreg[core]
def metrics(m):
 v=skin(m,cp,ci,cw)
 h=v[(cr=='head')&(v[:,1]>1.23)];rr=grid_at(roof,h);roofpen=max(0.,float(np.nanmax(h[:,1]-rr))) if np.isfinite(rr).any() else 0.
 butt=v[(cr=='pelvis')&(v[:,1]<m[hip,1,3]-.025)&(v[:,2]>.14)&(v[:,2]<.44)]
 rr=grid_at(cush,butt); bgap=butt[:,1]-rr; bp=max(0.,float(-np.nanpercentile(bgap,5))) if np.isfinite(bgap).any() else .10
 bfloat=max(0.,float(np.nanpercentile(bgap,12))) if np.isfinite(bgap).any() else .10
 posterior=v[(cr=='torso')&(v[:,1]>.58)&(v[:,1]<1.24)&(v[:,2]>.35)]
 rr=grid_at(back,posterior);g=rr-posterior[:,2];backpen=max(0.,float(-np.nanpercentile(g,2))) if np.isfinite(g).any() else 0.
 backgap=float(np.nanpercentile(g,15)) if np.isfinite(g).any() else .10
 return roofpen,bp,bfloat,backpen,backgap
results=[];start=time.time()
for z in [.28,.30,.32,.34,.36,.38]:
 for y in [.585,.595,.605,.615]:
  for pelvis in [0,5,10,15]:
   for spine in [-6,0,6,12]:
    for neck in [-12,-6,0]:
     m=base.copy();m[:,:3,3]+=np.array([0,y-base[hip,1,3],z-base[hip,2,3]],np.float32)
     turn(m,'Hips',pelvis);turn(m,'Spine',spine*.60);turn(m,'Chest',spine*.40);turn(m,'Neck',neck)
     roofpen,bp,bfloat,backpen,backgap=metrics(m)
     score=4*roofpen+max(0.,bp-.012)*2+max(0.,backpen-.008)*3+max(0.,bfloat-.018)+max(0.,backgap-.06)*.35
     results.append((score,z,y,pelvis,spine,neck,roofpen,bp,bfloat,backpen,backgap,m))
results.sort(key=lambda x:x[0]);print('grid poses',len(results),'elapsed',round(time.time()-start,1),flush=True)
# Exact triangle check for the strongest geometric candidates.
region=np.isin(freg,['pelvis','torso','head']);local_car=car[((car.max(1)>=np.array([-.65,.32,.07]))&(car.min(1)<=np.array([-.05,1.52,.76]))).all(1)]
B=Broad(local_car,np.full(len(local_car),'actual'))
out=[]
for x in results[:10]:
 m=x[-1];v=skin(m,pos,ids,w);t=tri[region];hit=B.intersections(v[t]);labels_body=freg[region];counts={}
 for a,b in hit:
  k=str(labels_body[a]);counts[k]=counts.get(k,0)+1
 row={'score':x[0],'hip_z':x[1],'hip_y':x[2],'pelvis_deg':x[3],'spine_deg':x[4],'neck_deg':x[5],'roof_pen_m':x[6],'cushion_pen_m':x[7],'butt_float_m':x[8],'back_pen_m':x[9],'back_gap_m':x[10],'actual_triangle_pairs':counts}
 out.append(row);print(row,flush=True)
(Q/'NativeCabinR4-torso-search.json').write_text(json.dumps(out,indent=2),encoding='utf-8')
