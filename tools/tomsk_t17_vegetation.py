"""T17 original botanical assets and independent integration patch.
No third-party geometry or textures. Source T9 coordinates are never changed.
"""
from pathlib import Path
import numpy as np, math, random, json, struct, hashlib, io, gzip, collections, shutil, argparse, os, subprocess, re
from PIL import Image,ImageDraw,ImageFilter
ROOT=Path(__file__).resolve().parents[1];T=ROOT/'tools';D=ROOT/'docs/tomsk-t17-vegetation';B=ROOT/'build/tomsk_t17_vegetation';BASE=ROOT/'godot';RES=Path('game/world/tomsk');PACK='TomskT17Plants.t17v'
PI=math.pi;TAU=math.tau;SIZE=512;AT=2048;PAD=10
def save(p,data):
 p=Path(p);p.parent.mkdir(parents=True,exist_ok=True);data=data.encode('utf8') if isinstance(data,str) else data
 if p.is_file() and p.read_bytes()==data:return
 q=p.with_suffix(p.suffix+'.tmp');q.write_bytes(data);q.replace(p)
def jwrite(p,a):save(p,json.dumps(a,ensure_ascii=False,indent=2)+'\n')
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def unit(v):
 v=np.asarray(v,dtype=float);return v/max(np.linalg.norm(v),1e-10)
def rgb(c,fac):
 return tuple(max(0,min(255,round(v*fac))) for v in c)
def leaf(draw,center,w,l,ang,col,rng,shape):
 # Organic leaf with curved elliptical outline, central vein, lumpy serration.
 n=16;co,si=math.cos(ang),math.sin(ang);pts=[]
 for i in range(n):
  a=TAU*i/n;x=math.cos(a)*w*.5;y=math.sin(a)*l*.5
  ripple=1+(.08 if shape=='birch' else .035)*math.sin(a*7)
  x*=ripple;y*=ripple
  if shape=='birch':x*=1-.28*math.sin(a)
  pts.append((center[0]+x*co-y*si,center[1]+x*si+y*co))
 draw.polygon(pts,fill=(*col,255))
 p0=(center[0]+l*.45*si,center[1]-l*.45*co);p1=(center[0]-l*.43*si,center[1]+l*.43*co)
 draw.line([p0,p1],fill=(*rgb(col,1.22),225),width=max(1,int(l/22)))
 if l>16:
  m=tuple(center);left=(m[0]-w*.37*co-l*.16*si,m[1]-w*.37*si+l*.16*co);right=(m[0]+w*.34*co-l*.13*si,m[1]+w*.34*si+l*.13*co)
  draw.line([m,left],fill=(*rgb(col,1.10),190),width=1);draw.line([m,right],fill=(*rgb(col,1.10),190),width=1)
def broad(seed,palette,shape):
 rng=random.Random(seed);im=Image.new('RGBA',(SIZE,SIZE),(0,0,0,0));d=ImageDraw.Draw(im)
 # A leaf spray, not a full tree billboard: 9 irregular mini sprays on actual twig lines.
 stems=[]
 for i in range(15):
  a=rng.uniform(0,TAU);r=rng.uniform(48,151);x=256+math.cos(a)*r;y=256+math.sin(a)*r*.80
  x0=256+math.cos(a)*r*.18;y0=287+math.sin(a)*r*.18
  tip=(x+math.cos(a)*rng.uniform(34,68),y+math.sin(a)*rng.uniform(25,57))
  stems.append((np.array([x0,y0]),np.array([x,y]),np.array(tip)))
 for aa,bb,cc in stems:d.line([tuple(aa),tuple(bb),tuple(cc)],fill=(109,103,52,241),width=rng.randint(2,5))
 items=[]
 for aa,bb,cc in stems:
  for i in range(rng.randint(14,22)):
   t=rng.uniform(.23,1.0);pos=aa*(1-t)**2+bb*2*t*(1-t)+cc*t*t
   rad=rng.uniform(12,65);an=rng.uniform(0,TAU);pos=pos+[rad*math.cos(an),rad*math.sin(an)]
   if pos.min()<19 or pos.max()>493:continue
   l=rng.uniform(22,46) if shape!='birch' else rng.uniform(18,38);w=l*rng.uniform(.47,.80)
   col=rgb(rng.choice(palette),rng.uniform(.78,1.16))
   items.append((pos,w,l,an,col))
 rng.shuffle(items)
 for p,w,l,a,col in items:leaf(d,p,w,l,a,col,rng,shape)
 return im
def needle(seed,palette,spread):
 rng=random.Random(seed);im=Image.new('RGBA',(SIZE,SIZE),(0,0,0,0));d=ImageDraw.Draw(im)
 # Branch spray with many visible tiny needles and distinct daughter twigs.
 main0=np.array([45.,273.]);main1=np.array([470.,248.]);d.line([tuple(main0),tuple(main1)],fill=(106,87,58,255),width=7)
 stems=[]
 for i in range(13):
  f=(i+1)/14;center=main0*(1-f)+main1*f
  for s in (-1,1):
   L=(120+100*math.sin(f*PI))*spread*rng.uniform(.81,1.12)
   tip=center+np.array([L*.55,s*L*.65])+rng.uniform(-13,13)
   tip=np.clip(tip,[28,28],[484,484]);stems.append((center,tip))
 for a,b in stems:
  d.line([tuple(a),tuple(b)],fill=(101,91,51,255),width=3)
  v=unit(b-a);cross=np.array([-v[1],v[0]])
  for s in np.linspace(.10,1,25):
   center=a+(b-a)*s
   for side in (-1,1):
    for j in range(2):
     L=rng.uniform(14,32)*(1-.36*s);end=center+(v*.62+cross*side)*L+np.array([rng.uniform(-2,2),rng.uniform(-2,2)])
     c=rgb(rng.choice(palette),rng.uniform(.82,1.13));d.line([tuple(center),tuple(end)],fill=(*c,255),width=rng.randint(2,3))
 return im
def grass(seed):
 rng=random.Random(seed);im=Image.new('RGBA',(SIZE,SIZE),(0,0,0,0));d=ImageDraw.Draw(im)
 for i in range(23 if seed==17 else 15):
  x=256+rng.uniform(-104,98);base=np.array([x,488.+rng.uniform(-5,5)]);h=rng.uniform(67,430) if seed==17 else rng.uniform(60,313);bend=rng.uniform(-173,173);w=rng.uniform(2,7)
  p=[];q=[]
  c=rgb(rng.choice([(121,151,64),(143,168,80),(109,138,61),(153,169,94),(151,157,83)]),rng.uniform(.83,1.16))
  for j in range(14):
   u=j/13;center=base+np.array([bend*u**1.65,-h*u]);width=w*(1-u)**.68
   p.append((center[0]-width,center[1]));q.append((center[0]+width,center[1]))
  d.polygon(p+q[::-1],fill=(*c,255));d.line([p[k] for k in range(10)],fill=(*rgb(c,.72),255),width=1)
 return im
def bark(seed,birch=False):
 rng=random.Random(seed);base=(147,145,126) if birch else (101,84,66);im=Image.new('RGBA',(SIZE,SIZE),(*base,255));d=ImageDraw.Draw(im)
 for i in range(800):
  x=rng.randrange(512);y=rng.randrange(512);light=rng.uniform(.82,1.18);c=rgb(base,light)
  if birch:
   w=rng.randint(4,51);h=rng.randint(1,7)
   if i%7==0:c=rgb((73,66,59),rng.uniform(.75,1.35));h=rng.randint(5,14)
  else:w=rng.randint(1,8);h=rng.randint(10,115)
  d.rectangle((x,y,x+w,y+h),fill=(*c,255))
 return im
def atlas():
 tiles=[broad(10,[(86,124,50),(123,156,63),(79,117,43),(105,143,51)],'birch'),broad(11,[(67,104,48),(86,124,51),(119,144,61),(77,116,43)],'linden'),broad(12,[(99,135,58),(112,144,65),(81,117,49),(129,156,73)],'aspen'),needle(13,[(53,92,53),(64,105,58),(77,115,66),(43,81,48)],.91),needle(14,[(60,100,53),(77,121,63),(93,132,68),(50,91,45)],1.0),broad(15,[(93,127,46),(110,146,62),(68,103,40),(128,150,65)],'shrub'),broad(16,[(72,113,49),(92,129,54),(114,143,67),(77,118,57)],'shrub'),grass(17),bark(18,True),bark(19),grass(20)]
 at=Image.new('RGBA',(AT,AT),(0,0,0,0))
 for i,im in enumerate(tiles):
  if i not in (8,9):
   # Preserve adjacent transparent pixel RGB for cleaner mips/alpha edges.
   ar=np.array(im);mask=ar[:,:,3]==0
   fill=(100,132,60) if i not in (3,4) else (66,101,57)
   ar[mask,:3]=fill;im=Image.fromarray(ar)
  at.paste(im,((i%4)*SIZE,(i//4)*SIZE))
 s=io.BytesIO();at.save(s,format='PNG',optimize=True);return s.getvalue(),at
class Mesh:
 def __init__(self):self.p=[];self.n=[];self.uv=[];self.colors=[];self.idx=[]
 def vert(self,p,n,uv,shade):
  self.p.append(p);self.n.append(unit(n));self.uv.append(uv);self.colors.append([shade,shade,shade,255]);return len(self.p)-1
 def tex(self,slot,u,v):
  return [(slot%4*SIZE+PAD+(SIZE-2*PAD)*u)/AT,(slot//4*SIZE+PAD+(SIZE-2*PAD)*v)/AT]
 def tube(self,a,b,r0,r1,slot,rng,segments=6):
  a=np.asarray(a);b=np.asarray(b);axis=unit(b-a);side=unit(np.cross(axis,[0.,0.,1.]) if abs(axis[2])<.9 else np.cross(axis,[1.,0.,0.]));other=unit(np.cross(axis,side));ix=[]
  for j in range(segments+1):
   t=TAU*j/segments;rr=side*math.cos(t)+other*math.sin(t)
   for f,c,r in [(0,a,r0),(1,b,r1)]:
    shade=round(245+rng.uniform(-9,6))
    ix.append(self.vert(c+rr*r,rr,self.tex(slot,j/segments,1-f),shade))
  for j in range(segments):
   i=2*j;self.idx += [ix[i],ix[i+1],ix[i+2],ix[i+2],ix[i+1],ix[i+3]]
 def card(self,c,u,v,w,h,slot,rng,canopy=None,bend=.0):
  c=np.asarray(c);u=unit(u);v=unit(v);normal=unit(np.cross(u,v));ix=[]
  for i in range(3 if bend else 2):
   f=i/(2 if bend else 1);off=(f-.5)*w;bow=(1-abs(2*f-1))*bend*w
   for y in (0.,1.):
    p=c+u*off+v*((y-.5)*h)+normal*bow
    n=unit(normal*.17+unit(p-canopy)*.67+np.array([0.,.20,0.])) if canopy is not None else normal
    shade=round(rng.uniform(177,239)) if canopy is not None else round(rng.uniform(211,250))
    ix.append(self.vert(p,n,self.tex(slot,f,1-y),shade))
  for i in range(len(ix)//2-1):
   j=i*2;self.idx += [ix[j],ix[j+1],ix[j+2],ix[j+2],ix[j+1],ix[j+3]]
 def fit(self,radius,height):
  p=np.asarray(self.p,float);lo=p[:,1].min();hi=p[:,1].max()
  p[:,1]=(p[:,1]-min(0.,lo))*height/(hi-min(0.,lo))
  rad=np.max(np.linalg.norm(p[:,[0,2]],axis=1));k=min(1.,radius/rad);p[:,[0,2]]*=k
  # Fit norms to nonuniform scaling, as the mesh geometry is still in world-local coordinates.
  n=np.asarray(self.n,dtype=float);n[:,[0,2]]/=k;n[:,1]/=height/(hi-min(0.,lo));n/=np.linalg.norm(n,axis=1)[:,None]
  self.p=p;self.n=n
 def bytes(self):
  p=np.asarray(self.p,'<f4');n=np.asarray(self.n,'<f4');uv=np.asarray(self.uv,'<f4');c=np.asarray(self.colors,np.uint8);idx=np.asarray(self.idx,'<u4')
  assert len(p)==len(n)==len(uv)==len(c) and len(idx)%3==0 and idx.max()<len(p) and np.isfinite(p).all()
  return struct.pack('<2I',len(p),len(idx))+p.tobytes()+n.tobytes()+uv.tobytes()+c.tobytes()+idx.tobytes()
def plant(typ,variant,far):
 rng=random.Random(1691+variant*17+{'tree':0,'pine':100,'shrub':200,'grass':300}[typ])
 mesh=Mesh();rad=lambda a:np.array([math.cos(a),0,math.sin(a)])
 if typ=='grass':
  for k in range(3 if far else 4):
   a=TAU*k/(3 if far else 5)+rng.uniform(-.12,.12);v=unit([math.cos(a)*.10,1,math.sin(a)*.10])
   mesh.card(np.array([0,.115+(k%2)*.015,0])+rad(a)*(.020+.013*k),rad(a+PI/2),v,.28+rng.uniform(-.035,.035),.220+rng.uniform(-.026,.028),7 if k%3 else 10,rng,None,.04 if not far else 0)
  mesh.fit(.17,.28);return mesh
 if typ=='shrub':
  slot=5+variant;core=np.array([0,.42,0.])
  for i in range(9 if far else 15):
   a=i*2.399963+rng.uniform(-.3,.3);h=rng.uniform(.25,.76);r=rng.uniform(.18,.34)*(1-.33*h);e=rad(a)*r+np.array([0,h,0.])
   if not far:mesh.tube(rad(a)*.035+np.array([0,.035,0]),e,.018,.005,9,rng,4)
   for j in range(1 if far else 2):
    k=a+j*PI/2;c=e+np.array([0,.055,0]);mesh.card(c,rad(k),unit([.13*math.cos(k),.82,.13*math.sin(k)]),.37 if far else .30,.39 if far else .31,slot,rng,core,.07 if not far else 0)
  for i in range(3):
   a=i*PI/3;mesh.card(np.array([.012,.73,0]),rad(a),unit([.08,1,.08]),.39,.45,slot,rng,core,.05 if not far else 0)
  mesh.fit(.43,1.0);return mesh
 if typ=='tree':
  slot=variant;birch=variant==0;core=np.array([0,.69,0]);steps=4 if far else 6
  lean=np.array([rng.uniform(-.043,.043),0,rng.uniform(-.037,.04)])
  thick=.021 if birch else .030 if variant==1 else .018
  curve=lambda f:np.array([0,f,0])+lean*(f*f)+np.array([math.sin(f*5)*.009*f,0,math.sin(f*3)*.008*f])
  for i in range(steps):
   f0=i/steps;f1=(i+1)/steps
   mesh.tube(curve(.90*f0),curve(.90*f1),max(.002,thick*(1-f0)**.85),max(.0018,thick*(1-f1)**.85),8 if birch else 9,rng,5 if far else 6)
  number=8 if far else 12
  for i in range(number):
   f=i/(number-1);a=i*2.399963+rng.uniform(-.19,.19)
   y=.39+.46*f
   envelope=(.245 if variant==1 else .21 if birch else .173)*(.54+.46*math.sin(PI*(f*.84+.08)))
   root=curve(y-.08);elbow=curve(y)+rad(a)*envelope*.52+np.array([0,.01,0]);tip=curve(y)+rad(a)*envelope*.91+np.array([0,.075-.02*f,0])
   r0=(.012 if variant==1 else .008)*(1-f*.70);r1=r0*.54
   if not far or i%2==0:mesh.tube(root,elbow,r0,r1,8 if birch else 9,rng,4)
   if not far and i%2==0:mesh.tube(elbow,tip,r1,.002,8 if birch else 9,rng,4)
   # Several inward/outward leaf sprays at actual twig ends.
   for j in range(2 if far else 3):
    off=(j-1)*(.13 if far else .22);a2=a+off*TAU
    e=tip+rad(a2)*(.024 if far else .029)+np.array([0,(j%2)*.027,0])
    if not far and j==0 and i%3==0:mesh.tube(elbow,e,r1*.60,.0018,8 if birch else 9,rng,4)
    for k in range(1 if far else 2):
     ang=a2+k*1.35+rng.uniform(-.34,.34);u=rad(ang);v=unit([.26*math.cos(ang+PI/2),.82,.26*math.sin(ang+PI/2)])
     w=(.25 if far else .175)*rng.uniform(.83,1.20);h=w*rng.uniform(.88,1.34)
     mesh.card(e,u,v,w,h,slot,rng,core,.065 if not far else 0)
  for j in range(8 if far else 12):
   a=j*2.4;c=curve(.64+.25*(j/(7 if far else 11)))+rad(a)*(.045+(j%3)*.027)+np.array([0,.05-.014*(j%3),0])
   mesh.card(c,rad(a),unit([.18*math.cos(a+PI/2),1,.18*math.sin(a+PI/2)]),.18 if far or variant==1 else .15,.20,slot,rng,core,.05 if not far else 0)
  mesh.fit(.285 if variant==1 else .25 if birch else .205,1.0);return mesh
 # Pine/spruce: tapering continuous trunk + whorls of downward curved branch sprays.
 slot=3+variant;core=np.array([0,.64,0]);steps=5 if far else 8
 for i in range(steps):
  a=i/steps;b=(i+1)/steps
  mesh.tube(np.array([0,a*.97,0]),np.array([.005*math.sin(b*4),b*.97,0]),max(.002,.021*(1-a)),max(.0018,.021*(1-b)),9,rng,5 if far else 7)
 levels=5 if far else 7
 for i in range(levels):
  f=i/(levels-1);y=.29+.58*f+rng.uniform(-.019,.025);length=(.182 if variant==0 else .155)*(1-f*.87)
  if variant==1:length*=max(.72,math.sin(f*PI*.92+.48))
  n=4 if far else 5
  for j in range(n):
   a=TAU*j/n+i*.63+rng.uniform(-.2,.2)
   root=np.array([0,y,0.]);elbow=rad(a)*length*.50+np.array([0,y-.025*(1-f),0]);end=rad(a)*length+np.array([0,y+.016*(1-f),0])
   if not far and j%2==0:mesh.tube(root,elbow,.006*(1-f*.7),.003,9,rng,4)
   if not far and j%2==0 and i%2==0:mesh.tube(elbow,end,.003,.0015,9,rng,4)
   for k in range(2 if far else 4):
    # Small separate needle sprays on differently angled daughter twigs.
    side=-1 if k%2 else 1;along=(.39+.38*k if far else .26+.20*k)
    kj=a+side*rng.uniform(.26,.65);slope=rng.uniform(-.23,.47)+.10*f
    e=root+rad(a)*(length*along)+rad(a+PI/2)*(side*length*.13*(1-along))+np.array([0,rng.uniform(-.023,.031)+(k%2)*.018,0])
    u=unit(rad(kj)+np.array([0,slope,0]))
    roll=rng.uniform(.48,1.27);v=unit(rad(kj+PI/2)*math.cos(roll)+np.array([0,math.sin(roll),0]))
    w=length*(1.17 if far else .82)+.026;h=length*(.93 if far else .64)+.019
    mesh.card(e,u,v,w,h,slot,rng,core,0)
  # Ascending inner sprays fill the gaps between whorls, particularly at the peak.
  for k in range(2 if far else 3):
   a=i*2.4+TAU*k/(2 if far else 3);e=rad(a)*(length*.25)+np.array([0,y+.045,0])
   mesh.card(e,unit(rad(a)*.22+np.array([0,1,0])),rad(a+PI/2),.12*(1-f*.41),.105*(1-f*.45),slot,rng,core,0)
 for j in range(6 if far else 9):
  a=j*2.399963;c=rad(a)*(.014+(j%3)*.008)+np.array([0,.84+.017*j,0])
  mesh.card(c,unit(rad(a)*.35+np.array([0,1,0])),rad(a+PI/2),.118,.097,slot,rng,core,0)
 mesh.fit(.207,1.0);return mesh
def bake():
 tex,im=atlas();models=[]
 for typ,n in [('tree',3),('pine',2),('shrub',2),('grass',1)]:
  for variant in range(n):
   for far in ((False,True) if typ!='grass' else (False,)):
    key=f'{typ}:{variant}:'+('far' if far else 'near')
    m=plant(typ,variant,far);p=np.array(m.p);stats=dict(key=key,vertices=len(p),triangles=len(m.idx)//3,surfaces=1,radius=round(float(np.max(np.linalg.norm(p[:,[0,2]],axis=1))),4),height=round(float(np.max(p[:,1])),4),minimum_y=round(float(np.min(p[:,1])),4),species_model=('birch-like','broad lime-like','aspen/poplar-like')[variant] if typ=='tree' else ('spruce-like','pine-like')[variant] if typ=='pine' else 'irregular shrub' if typ=='shrub' else 'tuft with fine blades')
    raw=m.bytes();models.append((key,raw,stats))
 blob=bytearray(struct.pack('<4s3I',b'T17V',1,len(tex),len(models)));blob.extend(tex)
 for k,raw,stats in models:
  name=k.encode('ascii');blob+=struct.pack('<2I',len(name),len(raw))+name+raw
 save(D/PACK,bytes(blob));save(D/'T17-leaf-atlas-preview.png',tex);jwrite(D/'model-report.json',dict(pack_sha256=sha(D/PACK),pack_bytes=len(blob),atlas_pixels=[AT,AT],atlas= 'original generated botanical cards and bark',models=[s for k,r,s in models],source='Procedural artwork and geometry authored for UNBOUND; no external model or image',collision_nodes=0))
 print([(k,s['triangles'],s['radius'])for k,r,s in models],len(blob),flush=True)
def unpack(data):
 magic,version,n,c=struct.unpack_from('<4s3I',data);assert magic==b'T17V' and version==1 and c==15
 offset=16;img=Image.open(io.BytesIO(data[offset:offset+n]));assert img.size==(AT,AT);offset+=n
 out={}
 for i in range(c):
  l,r=struct.unpack_from('<2I',data,offset);offset+=8;k=data[offset:offset+l].decode('ascii');offset+=l;raw=data[offset:offset+r];offset+=r
  nv,ni=struct.unpack_from('<2I',raw);assert len(raw)==8+36*nv+4*ni
  p=np.frombuffer(raw,'<f4',nv*3,8).reshape(nv,3);nn=np.frombuffer(raw,'<f4',nv*3,8+nv*12).reshape(nv,3);uv=np.frombuffer(raw,'<f4',nv*2,8+nv*24).reshape(nv,2);idx=np.frombuffer(raw,'<u4',ni,8+nv*36)
  assert np.isfinite(p).all() and np.isfinite(nn).all() and np.isfinite(uv).all() and uv.min()>=0 and uv.max()<=1 and idx.max()<nv and np.all(abs(np.linalg.norm(nn,axis=1)-1)<1e-4)
  assert np.min(np.linalg.norm(np.cross(p[idx].reshape(-1,3,3)[:,1]-p[idx].reshape(-1,3,3)[:,0],p[idx].reshape(-1,3,3)[:,2]-p[idx].reshape(-1,3,3)[:,0]),axis=1))>1.e-10
  radius=float(np.max(np.linalg.norm(p[:,[0,2]],axis=1)));kind=k.split(':')[0];limit={'tree':.295,'pine':.22,'shrub':.47,'grass':.17}[kind];assert radius<=limit+.001 and p[:,1].min()>=-.00001
  assert abs(float(p[:,1].max())-(.28 if kind=='grass' else 1.0))<.001
  out[k]=dict(vertices=nv,triangles=ni//3,radius=radius)
 assert offset==len(data)
 return out
def verify():
 models=unpack((D/PACK).read_bytes());rep=json.loads((D/'model-report.json').read_text('utf8'));assert rep['pack_sha256']==sha(D/PACK)
 # Source coordinates and exclusion products untouched; verify exact source rows and existing rank.
 res=BASE/RES;index=json.loads((res/'TomskT9Cells.index.json').read_text('utf8'))['cells'];raw=(res/'TomskT9Cells.pack').read_bytes()
 ex=set(json.loads((res/'TomskT10T13T9Excluded.json').read_text('utf8')));c=collections.Counter();excluded=collections.Counter();ids=set();samples=0
 for key,ref in index.items():
  rs=json.loads(gzip.decompress(raw[ref[0]:ref[0]+ref[1]]));assert len(rs)==ref[2]
  for r in rs:
   assert r[0] not in ids;ids.add(r[0]);c[r[1]]+=1
   if r[0] in ex:excluded[r[1]]+=1
   if r[1] in ('tree','pine','shrub','verge_grass'):
    assert all(math.isfinite(float(x)) for x in r[2:9]) and 0<=r[8]<=1;samples+=1
 solids={f.name:sha(f) for f in [res/'TomskT9Cells.index.json',res/'TomskT9Cells.pack',res/'TomskT10T13T9Excluded.json',res/'TomskT10T13Green.png',res/'TomskT10T13GreenMobile.png',res/'TomskT15Geometry.pack']}
 jwrite(D/'source-verification.json',dict(records=sum(c.values()),plant_records=samples,excluded_ids=len(ex),found_exclusions=dict(excluded),counts=c,unchanged_inputs=solids,model_counts=models,policy='same placement, scale, opacity/cell tier/grass-mask and all source exclusions; no physical collisions. Crowns may overlap naturally, not a census of real species.'))
 print('T17 PACK PASS',len(models),'meshes;',len(ids),'existing records;',samples,'plant records;',len(ex),'excluded source IDs; no coordinate changes')
def install(where):
 dest=Path(where).resolve();base=BASE.resolve();build=(ROOT/'build').resolve()
 if dest==base or dest.is_relative_to(base) or not dest.is_relative_to(build) or not (dest/'project.godot').is_file():raise ValueError('Refuse to edit Godot/main or non-isolated project')
 res=dest/RES
 ref=json.loads((D/'source-verification.json').read_text('utf8'))['unchanged_inputs']
 for name in ('TomskT9Cells.index.json','TomskT9Cells.pack','TomskT10T13Green.png','TomskT10T13GreenMobile.png','TomskT15Geometry.pack'):
  if sha(res/name)!=ref[name]:raise ValueError('T17 requires frozen city positions/masks: '+name)
 # Other visual stages may add additional exclusions, but T17 never bypasses them.
 renderer=res/'TomskT9UrbanFill.gd';txt=renderer.read_text('utf-8-sig')
 def replace(old,new):
  nonlocal txt
  if txt.count(old)!=1:raise RuntimeError('T17 insertion anchor count !=1: '+old[:60])
  txt=txt.replace(old,new)
 if 'var _t17_plants:' not in txt:
  replace('var mesh_by:Dictionary={}','var mesh_by:Dictionary={}\nvar _t17_plants:RefCounted')
  replace('\tfor typ:String in ["tree","pine","shrub"]:\n\t\tmesh_by[typ+":near"]=plant_mesh(typ,false)\n\t\tmesh_by[typ+":far"]=plant_mesh(typ,true)', '''	if RuntimeFlags.args().has("--tomsk-t17-vegetation"):
		var helper=preload("res://game/world/tomsk/TomskT17Plants.gd").new()
		if helper.load_plants(mobile):
			_t17_plants=helper
			for key:String in helper.models:mesh_by[key]=helper.models[key]
		else:
			errors+=1;push_warning("T17 vegetation pack rejected, using existing T9 models")
	if _t17_plants==null:
		for typ:String in ["tree","pine","shrub"]:
			mesh_by[typ+":near"]=plant_mesh(typ,false)
			mesh_by[typ+":far"]=plant_mesh(typ,true)''')
  replace('grass_model=grass_mesh();mesh_by["verge_grass:near"]=grass_model','grass_model=mesh_by["grass:0:near"] if _t17_plants!=null else grass_mesh();mesh_by["verge_grass:near"]=grass_model')
  replace('\t\tvar mesh_key:=kind+(":near" if tier==0 else ":far") if plant else kind','\t\tvar mesh_key:=kind+(":near" if tier==0 else ":far") if plant else kind\n\t\tif plant and _t17_plants!=null:mesh_key=_t17_plants.call("key_for",kind,str(r[0]),tier)')
  replace('colors[mesh_key].append(Color(c.r*tone,c.g*tone,c.b*tone))','colors[mesh_key].append(_t17_plants.call("tone",kind,tone) if _t17_plants!=null else Color(c.r*tone,c.g*tone,c.b*tone))')
  replace('colors.append(Color("#678749").lerp(Color("#b0a86a"),hx*.55))','colors.append(_t17_plants.call("tone","verge_grass",.82+hx*.36) if _t17_plants!=null else Color("#678749").lerp(Color("#b0a86a"),hx*.55))')
 if 'if helper.load_plants():' in txt:txt=txt.replace('if helper.load_plants():','if helper.load_plants(mobile):')
 if 'var _t17_plants:RefCounted' in txt:
  replace('var _t17_plants:RefCounted','const T17PlantModels=preload("res://game/world/tomsk/TomskT17Plants.gd")\nvar _t17_plants:T17PlantModels')
  txt=txt.replace('_t17_plants.call("key_for",kind,str(r[0]),tier)','_t17_plants.key_for(kind,str(r[0]),tier)').replace('_t17_plants.call("tone",kind,tone)','_t17_plants.tone(kind,tone)').replace('_t17_plants.call("tone","verge_grass",.82+hx*.36)','_t17_plants.tone("verge_grass",.82+hx*.36)')
 if 'var grass_scale:Vector3' not in txt:
  replace('var s:=.55+h*.62;list.append(Transform3D(Basis(Vector3.UP,h*TAU)*Basis.from_scale(Vector3(s,s,s)),Vector3(px,hh+.01,pz)))','var s:=.55+h*.62;var grass_scale:Vector3=Vector3(s,s,s)\n\t\t\tif _t17_plants!=null:grass_scale=Vector3(s*(.74+.26*hx),s*(.65+.35*hx),s*(.75+.25*h))\n\t\t\tlist.append(Transform3D(Basis(Vector3.UP,h*TAU)*Basis.from_scale(grass_scale),Vector3(px,hh+.01,pz)))')
 save(res/PACK,(D/PACK).read_bytes())
 save(res/'TomskT17Plants.gd',(T/'tomsk_t17_vegetation_reader.gd').read_bytes());save(res/'TomskT17Plants.gdshader',(T/'tomsk_t17_vegetation.gdshader').read_bytes())
 save(dest/'tests/integration/TomskT17VegetationTest.gd',(T/'tomsk_t17_vegetation_qa.gd').read_bytes())
 save(renderer,txt)
 exp=dest/'export_presets.cfg'
 if exp.exists():
  et=exp.read_text('utf8');entry='game/world/tomsk/'+PACK
  if entry not in et:save(exp,re.sub(r'(?m)^include_filter="([^"]*)"(\s*)$',lambda m:'include_filter="'+m.group(1).rstrip(',')+','+entry+'"'+m.group(2),et))
 print('T17 installed; opt-in --tomsk-t17-vegetation; into',dest,flush=True)
def stage():
 project=B/'project'
 if not project.exists():
  print('Copy source project without private QA outputs; copy only imported runtime cache',flush=True)
  shutil.copytree(BASE,project,ignore=shutil.ignore_patterns('.godot'))
  (project/'.godot').mkdir(exist_ok=True)
  shutil.copytree(BASE/'.godot/imported',project/'.godot/imported')
  for p in (BASE/'.godot').iterdir():
   if p.is_file():shutil.copy2(p,project/'.godot'/p.name)
 install(project);return project
def flags(project=None):
 txt=((project or BASE)/RES/'TomskRuntimeFlags.gd').read_text('utf8');m=re.search(r'CITY_DEFAULTS: Array\[String\] = (\[[^\n]*\])',txt);assert m
 return json.loads(m.group(1))+['--unbound-audio-fx']
def run_qa():
 project=stage();profile=B/'qa_profile';profile.mkdir(parents=True,exist_ok=True)
 env=os.environ.copy();env.update({k:str(profile) for k in ('APPDATA','LOCALAPPDATA','HOME','XDG_DATA_HOME','XDG_CONFIG_HOME')})
 args=[str(ROOT/'build/engine48/Godot_v4.8-stable_win64_console.exe'),'--headless','--path',str(project),'--script','res://tests/integration/TomskT17VegetationTest.gd','--',*flags(project),'--tomsk-t17-vegetation']
 p=subprocess.run(args,env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=100);log=p.stdout.decode('utf8','replace');save(D/'qa-headless.log',log);print(log)
 if p.returncode or 'T17 HEADLESS PASS' not in log or any(x in log for x in ('SCRIPT ERROR','SHADER ERROR','ERROR:')):raise RuntimeError('T17 Godot headless failed')

def gpu():
 project=stage();save(project/'tests/integration/TomskT17VegetationVisual.gd',(T/'tomsk_t17_vegetation_visual.gd').read_bytes())
 allf=flags(project)
 for mode in ('before','after'):
  profile=B/('gpu_v2_'+mode);profile.mkdir(parents=True,exist_ok=True)
  env=os.environ.copy();env.update({k:str(profile) for k in ('APPDATA','LOCALAPPDATA','HOME','XDG_DATA_HOME','XDG_CONFIG_HOME')})
  args=[str(ROOT/'build/engine48/Godot_v4.8-stable_win64_console.exe'),'--path',str(project),'--windowed','--resolution','1280x720','--rendering-method','forward_plus','--rendering-driver','vulkan','--script','res://tests/integration/TomskT17VegetationVisual.gd','--',*allf,'--fixture='+str(D/'visual-fixture.json'),'--output='+str(D/('ab-v2-'+mode))]
  if mode=='after':args.append('--tomsk-t17-vegetation')
  startup=subprocess.STARTUPINFO();startup.dwFlags|=subprocess.STARTF_USESHOWWINDOW;startup.wShowWindow=0
  p=subprocess.run(args,env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=140,startupinfo=startup)
  log=p.stdout.decode('utf8','replace');save(D/('ab-v2-'+mode+'.log'),log);print(log,flush=True)
  if p.returncode or 'T17 WORLD PASS failures=0' not in log or any(x in log for x in ('SCRIPT ERROR','SHADER ERROR','ERROR: Shader compilation failed','^FAIL ')):raise RuntimeError('T17 Godot GPU A/B failed')
 a=json.loads((D/'ab-v2-before.json').read_text('utf8'));b=json.loads((D/'ab-v2-after.json').read_text('utf8'));pairs=[]
 for old,new in zip(a['rows'],b['rows']):
  assert old['name']==new['name'] and old['plant_instances']==new['plant_instances'] and old['fill']['visual_objects']==new['fill']['visual_objects'] and old['fill']['grass_clumps']==new['fill']['grass_clumps']
  pairs.append(dict(name=old['name'],before=old,after=new))
 jwrite(D/'ab-v2-comparison.json',dict(device=b['device'],viewport=b['viewport'],pairs=pairs))
if __name__=='__main__':
 cli=argparse.ArgumentParser(description=__doc__);cli.add_argument('action',choices=['bake','verify','install','stage','qa','gpu']);cli.add_argument('project',nargs='?');a=cli.parse_args()
 if a.action=='install':
  if a.project is None:cli.error('install requires isolated project')
  install(a.project)
 elif a.action=='qa':verify();run_qa()
 else:globals()[a.action]()
