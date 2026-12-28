"""Software z-buffered projection of the ACTUAL original skinned mesh. No photos."""
from pathlib import Path
import numpy as np,json,sys,math,argparse,os
from scipy.spatial.transform import Rotation as R
from scipy.ndimage import gaussian_filter
from PIL import Image,ImageDraw,ImageFont
HERE=Path(__file__).resolve().parent;ROOT=HERE.parents[1];QA=ROOT/'review/character-original-R4'
sys.path.insert(0,str(HERE))
from mesh_projection import raster # General z-buffer geometry. No donor assets or dependencies.
d=np.load(QA/'origin-surface.npz')
V,F,N,C,mi,J,W,names,pa,rest=(d[k] for k in ('v','f','normal','color','mi','joint','w','names','parents','rest'))
names=list(names);bi={n:i for i,n in enumerate(names)}
def unit(a):return a/np.maximum(np.linalg.norm(a,axis=-1,keepdims=True),1.e-10)
def pose(mode):
 rot=np.repeat(np.eye(3)[None],len(names),axis=0);p=np.zeros_like(rest);posefile=QA/'driver-poses.json';native=None;globalm=None
 if posefile.exists() and mode not in ('rest','neutral-study','joint-study'):
  src=json.loads(posefile.read_text(encoding='utf-8-sig'));native=src.get('poses',src)[mode]
  if 'bones' in native:native=native['bones']
  globalm={k:R.from_quat(b['q']).as_matrix() for k,b in native.items() if isinstance(b,dict) and 'q'in b}
 def setq(n,e):rot[bi[n]]=R.from_euler('xyz',e,degrees=True).as_matrix()
 if mode in ('neutral-study','joint-study'):
  for side,s in [('Left',1),('Right',-1)]:
   setq(side+'Shoulder',[0,0,-s*3])
   setq(side+'UpperArm',[0,-s*4,-s*72])
   setq(side+'LowerArm',[0,-s*9,-s*2])
   setq(side+'Hand',[0,0,s*3])
   if mode=='joint-study':
    setq(side+'UpperLeg',[-57,0,-s*4]);setq(side+'LowerLeg',[79,0,0]);setq(side+'Foot',[-18,0,0]);setq(side+'UpperArm',[-12,-s*6,-s*47]);setq(side+'LowerArm',[0,-s*71,-s*13])
  if mode=='joint-study':setq('Chest',[12,0,0])
 done=set()
 def visit(i):
  if i in done:return
  q=pa[i]
  if q>=0:
   visit(q);p[i]=p[q]+rot[q]@(rest[i]-rest[q]);rot[i]=globalm[names[i]] if globalm else rot[q]@rot[i]
  else:p[i]=rest[i];rot[i]=globalm[names[i]] if globalm else rot[i]
  if globalm and names[i] in ('Root','Hips') and 'p' in native[names[i]]:p[i]=np.asarray(native[names[i]]['p'])
  done.add(i)
 for i in range(len(names)):visit(i)
 v=np.sum(W[...,None]*(np.einsum('nkij,nkj->nki',rot[J],V[:,None,:]-rest[J])+p[J]),axis=1)
 # Actual LBS then recomputed angle-weighted normals from deformed skin, not rest.
 ny=np.zeros_like(v);p0=v[F[:,0]];p1=v[F[:,1]];p2=v[F[:,2]];s=unit(np.cross(p1-p0,p2-p0))
 for k in range(3):
  a=v[F[:,(k+1)%3]]-v[F[:,k]];b=v[F[:,(k+2)%3]]-v[F[:,k]]
  np.add.at(ny,F[:,k],s*np.arctan2(np.linalg.norm(np.cross(a,b),axis=1),np.sum(a*b,axis=1))[:,None])
 return v,unit(ny),p

def render(mode,angle,w,h,look=(0,.91,.01),span=2.0,elev=2,rich=False,wire=False):
 v,n,_=pose(mode);y,x=np.deg2rad([angle,elev]);fwd=unit(np.array([np.sin(y)*np.cos(x),np.sin(x),np.cos(y)*np.cos(x)]));up=np.array([0,1,0]);u=unit(np.cross(up,fwd));up=unit(np.cross(fwd,u));q=v-np.array(look)
 xy=np.column_stack((q@u*h/span+w/2,-q@up*h/span+h/2));dep=q@fwd;z=np.full(w*h,-np.inf);idx=np.full(w*h,-1,dtype=int);bary=np.zeros((w*h,3),'f4')
 for gy,gx,ti,B in raster(xy,F,w,h):
  zi=np.sum(dep[F[ti]]*B,axis=1);pix=gy*w+gx
  # Nearest surface at each pixel. Robust to multiple candidates in one batch.
  order=np.lexsort((-zi,pix));ix=order[np.r_[True,np.diff(pix[order])!=0]];ix=ix[zi[ix]>z[pix[ix]]];pp=pix[ix];z[pp]=zi[ix];idx[pp]=ti[ix];bary[pp]=B[ix]
 ys=np.linspace(0,1,h)[:,None,None];bg=np.broadcast_to((np.array([.80,.82,.84])*(1-ys)+np.array([.69,.72,.74])*ys),(h,w,3)).copy()
 mask=idx>=0
 if mask.any():
  off=F[idx[mask]];nn=unit(np.sum(n[off]*bary[mask,:,None],axis=1));cc=(C[off,:3]*bary[mask,:,None]).sum(1)
  m=mi[idx[mask]];base=cc*.80+.17 if rich else cc*.27+np.array([.49,.47,.44])
  base[m==1]=np.array([.23,.27,.29]);base[m==2]=cc[m==2];base[m==3]=[.13,.13,.12]
  if rich and 'uv' in d and (HERE/'original-skin-pigment.png').exists():
   uv=(d['uv'][idx[mask]]*bary[mask,:,None]).sum(1);atlas=np.asarray(Image.open(HERE/'original-skin-pigment.png'),dtype='f4')/255
   xx=np.minimum(1023,np.maximum(0,np.rint(uv[:,0]*1024).astype(int)));yy=np.minimum(1023,np.maximum(0,np.rint(uv[:,1]*1024).astype(int)));base[m<2]*=atlas[yy[m<2],xx[m<2]]
  key=unit(-.62*u+.70*up+.65*fwd);fill=unit(.69*u+.15*up+.62*fwd);rim=unit(.50*u+.68*up-.68*fwd)
  # Orthographic shadow atlas from this same posed surface, not painted AO.
  su=unit(np.cross(np.array([0,1,0]),key));sv=unit(np.cross(key,su));S=768;sp=np.stack((v@su,v@sv),axis=1)
  mn=sp.min(axis=0);extent=np.maximum(np.ptp(sp,axis=0),.001);qxy=9+(sp-mn)*(S-18)/extent
  sd=np.full(S*S,-np.inf);lz=v@key
  for sy,sx,st,sb in raster(qxy,F,S,S,batch=250):np.maximum.at(sd,sy*S+sx,np.sum(lz[F[st]]*sb,axis=1))
  wld=np.sum(v[off]*bary[mask,:,None],axis=1);sh_world=wld+nn*.005+key*.004;spix=np.rint(9+(np.stack((sh_world@su,sh_world@sv),axis=1)-mn)*(S-18)/extent).astype(int).clip(2,S-3)
  world_depth=sh_world@key;vis=np.zeros(len(nn))
  for dx,dy in [(0,0),(-2,0),(2,0),(0,2),(0,-2),(-1,1),(1,-1),(1,1),(-1,-1)]:
   vis+=(sd[(spix[:,1]+dy)*S+spix[:,0]+dx] < world_depth+.0044+.0092*(1-abs(nn@key)))
  vis=vis/9
  lam=np.maximum(nn@key,0)*.69*(.50+.50*vis)+np.maximum(nn@fill,0)*.124+np.maximum(nn@rim,0)*.13+.275
  if wire:
   edge=np.min(bary[mask],axis=1);base*=np.where(edge[:,None]<.048,.48,1.)
  px=base*lam[:,None]**.66;bg.reshape(-1,3)[mask]=np.clip(px,0,1)
  # Local screen-space occlusion only at true depth discontinuities.
 return Image.fromarray((np.clip(bg,0,1)*255).astype('u1'))
def font(n,b=False):
 for path in ([r'C:/Windows/Fonts/segoeuib.ttf',r'C:/Windows/Fonts/arialbd.ttf'] if b else [r'C:/Windows/Fonts/segoeui.ttf',r'C:/Windows/Fonts/arial.ttf']):
  if Path(path).exists():return ImageFont.truetype(path,n)
 return ImageFont.load_default()
def sheet(name,title,subtitle,panels,cols=4):
 width=400;ph=620;gap=10;rows=math.ceil(len(panels)/cols);canvas=Image.new('RGB',(26+cols*(width+gap)-gap,112+rows*(ph+52)+5),'#20262a');dr=ImageDraw.Draw(canvas)
 dr.text((18,10),title,font=font(30,True),fill='#f2f3f4');dr.text((19,60),subtitle,font=font(16),fill='#c0cbc8')
 for i,(tag,mode,a,look,span,elev) in enumerate(panels):
  frame=render(mode,a,width,ph,look,span,elev,True);x=13+(i%cols)*(width+gap);y=109+(i//cols)*(ph+52);canvas.paste(frame,(x,y));dr.text((x+3,y+ph+6),tag,font=font(18),fill='#eef2f1')
 canvas.save(QA/name,quality=94)
if __name__=='__main__':
 arg=argparse.ArgumentParser();arg.add_argument('--mode',default='neutral-study');a=arg.parse_args();mode=a.mode
 sheet('Origin-turnaround.jpg','UNBOUND   /   ORIGINAL BODY   /   MOTION STUDY','One original skinned surface  ·  neutral lighting  ·  '+mode+'  ·  orthographic views',[(t,mode,v,(0,.92,0),1.99,2) for t,v in [('Front',0),('Three-quarter',33),('Profile',90),('Back',180)]])
 sheet('Origin-detail.jpg','UNBOUND   /   ANATOMY STUDIES','Actual neutral-modeled surface. No wardrobe, second mesh or source character.',[('Head  /  three-quarter','rest',27,(0,1.681,.018),.342,3),('Hand / five articulated digits','rest',2,(.800,1.420,.003),.375,60),('Foot / arch and ankle','rest',39,(.118,.085,.062),.39,29),('Torso / hip transition',mode,29,(0,1.14,.015),.85,1)])
 if mode in ('neutral-study','rest'):
  sheet('Origin-joint-study.jpg','UNBOUND   /   BEND STUDY','Authored articulation stress pose, not a clip from the game. Actual skinning with new rest dimensions.',[(t,'joint-study',v,(0,.98,0),1.62,3) for t,v in [('Front',0),('Three-quarter',33),('Profile',90),('Back',180)]])
 print('wrote',QA) 
