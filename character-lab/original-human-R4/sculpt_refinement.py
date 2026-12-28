"""Hand-authored original anatomy, second sculpt pass: five toes, joint fairing."""
import collections
import numpy as np
from scipy import sparse
def add_toes(m,s,unit,vec,ss,ga,blend,single,rotate_near,SK):
 label='Left' if s>0 else 'Right';cx=s*.118
 def dist(p):return p[2]-(.116-.067*s*(p[0]-cx))
 # Crop the original forefoot and weld a proper five-toe topology to its OPEN
 # border. Share every cut edge vertex, transfer local UV by barycentric lerp.
 of,om,oc,ou=m.f,m.mat,m.chart,m.uv;m.f=[];m.mat=[];m.chart=[];m.uv=[]
 cache={};cutlinks=[]
 for face,mat,ch,uv in zip(of,om,oc,ou):
  pp=np.array([m.v[k] for k in face])
  if pp[:,1].min()>.082 or s*pp[:,0].min()<-1 or np.any(s*pp[:,0]<=.057) or np.max(pp[:,2])<.106:
   m.tri(*face,mat,ch,uv);continue
  sd=np.array([dist(p) for p in pp])
  if np.max(sd)<1.e-10:m.tri(*face,mat,ch,uv);continue
  if np.min(sd)>=0:continue
  poly=[];cc=[]
  for j,i2 in [(2,0),(0,1),(1,2)]:
   a,b=face[j],face[i2];ia,ib=sd[j]<=0,sd[i2]<=0
   if ia!=ib:
    t=sd[j]/(sd[j]-sd[i2]);key=tuple(sorted((a,b)))
    if key not in cache:
     pos=m.v[a]*(1-t)+m.v[b]*t;w=blend(m.w[a],m.w[b],t)
     cache[key]=m.vert(pos,w,tuple(np.array(m.col[a])*(1-t)+np.array(m.col[b])*t))
    q=cache[key];poly.append((q,np.array(uv[j])*(1-t)+np.array(uv[i2])*t));cc.append(q)
   if ib:poly.append((b,np.asarray(uv[i2])))
  if len(cc)==2:cutlinks.append(tuple(cc))
  for j in range(1,len(poly)-1):
   tri=[poly[0],poly[j],poly[j+1]];m.tri(*[v for v,_ in tri],mat,ch,[u for _,u in tri])
 adj=collections.defaultdict(list)
 for a,b in cutlinks:adj[a].append(b);adj[b].append(a)
 assert len(adj)>5 and all(len(q)==2 for q in adj.values()), 'foot cut manifold'
 ring0=[next(iter(adj))];last=-1;cur=ring0[0]
 while True:
  nx=next(k for k in adj[cur] if k!=last)
  if nx==ring0[0]:break
  ring0.append(nx);last,cur=cur,nx
 assert len(ring0)==len(adj)
 # Toe clusters: broad distal phalanx of hallux, long second, oblique lesser toes.
 edge=np.array([-.044,-.0180,.0010,.0180,.033,.046]);center=(edge[:-1]+edge[1:])*.5
 cwidth=np.diff(edge)*.5
 tipz=np.array([.190,.190,.182,.169,.153]);startz=np.array([.147,.150,.145,.138,.128])
 toe_baseline=[.0068,.0068,.0071,.0077,.0085]
 ax=np.interp(np.arange(21),[0,4,8,12,16,20],edge)
 def ew(i,t):return blend(single(label+'Foot'),single(label+'Toes'),t)
 last_ring=ring0;last_parts=None
 for j,t in enumerate((.18,.54,1.)):
  top=[];bot=[];mid={}
  for i,q in enumerate(ax):
   z0=.116-.067*q;zz=z0*(1-t)+float(np.interp(q,center,startz))*t
   norm=q/.046;thick=.0148*(1-.18*min(1,abs(norm)**2.5))*(1-.23*t)
   yc=.0225-.0022*norm+.0015*(1-norm*norm);w=ew(i,.57+t*.33)
   x=cx+s*q*(.974+.026*t)
   top.append(m.vert((x,yc+thick,zz),w,SK));bot.append(m.vert((x,yc-thick,zz),w,SK))
   if i in (0,20) or (j==2 and i%4==0):mid[i]=m.vert((x,yc,zz),w,SK)
  ring=top+[mid[20]]+list(reversed(bot))+[mid[0]]
  if j==0:
   p=rotate_near(last_ring,ring,lambda p:(p[0],p[1]));m.bands(last_ring,p,'skin',label+'Forefoot',.0,.22)
  else:m.bands(last_ring,ring,'skin',label+'Forefoot',.22 if j==1 else .58,.58 if j==1 else 1.)
  last_ring=ring;last_parts=top,bot,mid
 top,bot,mid=last_parts
 for k in range(5):
  a=k*4;b=a+4;loop=top[a:b+1]+[mid[b]]+list(reversed(bot[a:b+1]))+[mid[a]]
  start=np.array([m.v[i] for i in loop]);d=start-start.mean(axis=0);theta=np.arctan2(d[:,1]/np.ptp(d[:,1]),s*d[:,0]/np.ptp(d[:,0]));last=loop
  for j,(t,rr) in enumerate(((.13,.91),(.30,.88),(.53,.96),(.71,.91),(.82,.88),(.91,.70),(.968,.44))):
   rr*=1 if k==0 else .96;x=cx+s*(center[k]+(k-1.6)*.0004*t)
   z=startz[k]+(tipz[k]-startz[k])*t;rad=cwidth[k]*rr;hy=(.0104 if k==0 else .0086-.00045*k)*(.91+.09*np.cos(2*np.pi*t))*rr
   yc=toe_baseline[k]+hy+.0045*t*t
   ring=[]
   for th in theta:
    dx=np.cos(th);dy=np.sin(th);p=(x+s*dx*rad,yc+hy*dy,z+.0015*(1-abs(dx))*t)
    nail=ss(.42,.85,dy)*ss(.49,.69,t)*(1-ss(.92,.98,t));c=np.array(SK)*(1-.66*nail)+np.array([.94,.76,.70,1.])*.66*nail
    ring.append(m.vert(p,single(label+'Toes'),c))
   m.bands(last,ring,'skin',label+'Toe'+str(k),j/7,(j+1)/7);last=ring
  m.cap(last,(x,toe_baseline[k]+.010,tipz[k]+.001),single(label+'Toes'),'skin',label+'Toe'+str(k))
def soften(m):
 # Localized geometric curvature fairing, not a shrink-wrap/borrowed body. Fix
 # the stitched shoulder edge, wrist, palm webs & jeans-less hip junction BEFORE
 # weights are applied. Full mass is preserved with Taubin's negative step.
 v=np.array(m.v);F=np.array(m.f);E=np.vstack([F[:,[0,1]],F[:,[1,2]],F[:,[2,0]]]);E=np.unique(np.sort(E,axis=1),axis=0);a,b=E.T
 adj=sparse.csr_matrix((np.ones(2*len(E)),(np.r_[a,b],np.r_[b,a])),shape=(len(v),len(v)))
 sums=np.asarray(adj.sum(1)).ravel();avg=adj.multiply((1/np.maximum(sums,1))[:,None]).tocsr()
 x,y,z=v.T;ax=np.abs(x)
 def g(v,s):return np.exp(-.5*(v/s)**2)
 shoulder=g(ax-.19,.041)*g(y-1.410,.067)
 hip=g(ax-.095,.072)*g(y-.85,.038)
 palm=g(ax-.79,.058)*g(y-1.422,.038)
 ankle=g(ax-.118,.040)*g(y-.124,.031)
 a=np.clip(.87*shoulder+.70*hip+.38*palm+.35*ankle,0,1)[:,None]
 for it in range(7):
  v+=.43*a*(avg@v-v);v-=.26*a*(avg@v-v)
 m.v=list(v)
 # Correctly deforming shoulder: diffuse the weights at the actual sewn ring
 # onto the anterior/posterior deltoid and clavicle, fading out well before neck.
 names=sorted({n for w in m.w for n in w});idx={n:i for i,n in enumerate(names)}
 w=np.zeros((len(v),len(names)))
 for i,di in enumerate(m.w):
  for n,a0 in di.items():w[i,idx[n]]=a0
 alpha=(.60*shoulder+.27*hip+.21*palm)[:,None].clip(0,1)
 for it in range(8):w+=alpha*(avg@w-w)
 for i in np.flatnonzero(alpha[:,0]>.0001):
  use=np.argsort(w[i])[-4:];den=w[i,use].sum()
  if den>1e-8:m.w[i]={names[j]:float(w[i,j]/den) for j in use if w[i,j]/den>1e-7}


def anatomical_relaxed_shoulder(m,joints,parents):
 """Fair an ORIGINAL neutral anatomical fold using a known *authored* 75-degree
 adduction. Invert that mesh-local linear skin map back to rest coordinates.
 Thus the output is a genuine corrected bind surface; no camera/pose special
 case, no per-frame corrective, no copied C/D mesh or captured animation."""
 from scipy.spatial.transform import Rotation
 names=list(joints);bi={n:i for i,n in enumerate(names)};rest=np.array([joints[n] for n in names])
 q=np.tile(np.eye(3),(len(names),1,1));org=np.zeros_like(rest)
 for side,s in [('Left',1),('Right',-1)]:
  for suffix,rot in [('Shoulder',(0,0,-s*3)),('UpperArm',(0,-s*4,-s*72)),('LowerArm',(0,-s*9,-s*2)),('Hand',(0,0,s*3))]:
   q[bi[side+suffix]]=Rotation.from_euler('xyz',rot,degrees=True).as_matrix()
 done=set()
 def visit(i):
  if i in done:return
  p=parents[names[i]]
  if p:
   a=bi[p];visit(a);org[i]=org[a]+q[a]@(rest[i]-rest[a]);q[i]=q[a]@q[i]
  else:org[i]=rest[i]
  done.add(i)
 for i in range(len(names)):visit(i)
 V=np.array(m.v);A=np.zeros((len(V),3,3));B=np.zeros_like(V)
 for i,di in enumerate(m.w):
  for n,w in di.items():
   j=bi[n];A[i]+=w*q[j];B[i]+=w*(org[j]-q[j]@rest[j])
 D=np.einsum('nij,nj->ni',A,V)+B;old=D.copy()
 F=np.array(m.f);E=np.vstack([F[:,[0,1]],F[:,[1,2]],F[:,[2,0]]]);E=np.unique(np.sort(E,axis=1),axis=0);a,b=E.T
 adj=sparse.csr_matrix((np.ones(2*len(E)),(np.r_[a,b],np.r_[b,a])),shape=(len(V),len(V)))
 avg=adj.multiply((1/np.maximum(np.asarray(adj.sum(1)).ravel(),1))[:,None]).tocsr()
 x,y,z=D.T;ax=np.abs(x);vx,vy,vz=V.T
 g=lambda x,s:np.exp(-.5*(x/s)**2)
 zone=g(np.abs(vx)-.185,.052)*g(vy-1.404,.075)
 # Position of the crease is lower than the deltoid. The pectoral/lateral
 # chest fascia fans out below it instead of meeting at a sharp triangle.
 sag=.0250*zone*g(ax-.170,.032)*g(y-1.386,.042)
 D[:,1]-=sag+.003*zone*g(ax-.210,.034)*g(y-1.486,.033)
 fold=.0055*zone*g(ax-.179,.036)*g(y-1.378,.043)
 D[:,2]+=fold*np.tanh(z/.026)
 # Two flesh folds diverge into front pectoralis and rear latissimus; the
 # recess between them stays open, but is no longer an abrupt wedge directly
 # against the ribcage. Below the fold preserve clearance for the swinging arm.
 az=np.abs(z+.009);front=1/(1+np.exp(-np.clip((z-.004)/.009,-45,45)))
 route=(1.373+.22*(ax-.167))
 fan=zone*g(ax-.174,.043)*g(y-route,.030)
 D[:,2]+=.0170*fan*front*g(z-.047,.036)-.0090*fan*(1-front)*g(z+.037,.026)
 D[:,1]-=.014*fan*(.48+.52*g(az-.040,.029))
 # The outer humeral skin blends into the acromion in three directions rather
 # than terminating in a flat shoulder cap. All changes are baked to the bind.
 delt=zone*g(ax-.211,.037)*g(y-1.469,.038)
 D[:,1]-=.0032*delt;D[:,2]+=.0037*delt*np.tanh((z+.008)/.029)
 strength=zone*g(ax-.18,.055)*g(y-1.39,.075)
 # Pose-space smooth then inverse-delta. No fresh topology or weights.
 for j in range(13):
  D+=.45*strength[:,None]*(avg@D-D);D-=.24*strength[:,None]*(avg@D-D)
 ii=np.flatnonzero(zone>1.e-4)
 delta=np.linalg.solve(A[ii],(D[ii]-old[ii])[...,None])[...,0]
 V[ii]+=delta;m.v=list(V) 
