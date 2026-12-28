from mesh import *
m=Mesh(H/'after.glb')
def trace(xy):
 target=np.array([-.76,1.215,.78]);eye=target+[-4.2,.39,-.7566]
 d=target-eye; d/=np.linalg.norm(d)
 r=np.cross(d,[0,1,0]);r/=np.linalg.norm(r)
 ray=d+np.tan(np.radians(3.25))/230*((xy[0]-550)*r+(230-xy[1])*np.cross(r,d))
 hits=[]
 for k in m.parts:
  p,n,i=m.part(k)
  a,b,c=p[i].transpose(1,0,2)
  e=b-a;f=c-a
  h=np.cross(ray,f);s=eye-a; q=np.cross(s,e)
  dot=lambda a,b:np.sum(a*b,1)
  det=dot(e,h)+1e-17
  u=dot(s,h)/det;v=dot(ray,q)/det;t=dot(f,q)/det
  for j in np.flatnonzero((u>=0)&(v>=0)&(u+v<=1)&(t<4.6)):
   hits.append((round(float(t[j]),5),k,j,(eye+t[j]*ray).round(4)))
 print(xy,sorted(hits)[:3])
for xy in [(574,220),(590,220),(487,333),(480,333),(657,333),(678,336),(800,257)]:trace(xy)
