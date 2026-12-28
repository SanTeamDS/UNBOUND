"""Audit actual frozen GLBs. Same camera, pose source, neutral material and lighting."""
import struct,json,zipfile,hashlib
import numpy as np
from PIL import Image,ImageDraw
import review_original as q
def load(raw):
 n=struct.unpack_from('<I',raw,12)[0];g=json.loads(raw[20:20+n]);b=memoryview(raw)[28+n:]
 def access(i):
  a=g['accessors'][i];v=g['bufferViews'][a['bufferView']];return np.frombuffer(b,dtype={5121:'u1',5123:'<u2',5125:'<u4',5126:'<f4'}[a['componentType']],offset=v.get('byteOffset',0)+a.get('byteOffset',0),count=a['count']*{'SCALAR':1,'VEC2':2,'VEC3':3,'VEC4':4,'MAT4':16}[a['type']]).reshape(a['count'],-1)
 v=[];f=[];c=[];m=[];j=[];w=[];start=0
 for p in g['meshes'][0]['primitives']:
  a=p['attributes'];pos=access(a['POSITION']);js=access(a['JOINTS_0']);ws=access(a['WEIGHTS_0']);fc=access(p['indices']).reshape(-1,3)
  col=access(a['COLOR_0']);lin=col[fc,:3].mean(1);mat=(lin[:,0]<.16).astype('i4') if p['material']==0 else np.where(lin.max(1)<.06,3,2)
  v.append(pos);f.append(fc.astype('i8')+start);c.append(np.maximum(col,0)**(1/2.2));j.append(js);w.append(ws);m.append(mat);start+=len(pos)
 v=np.vstack(v);faces=np.vstack(f);col=np.vstack(c);j=np.vstack(j);w=np.vstack(w)
 v,idx,inv=np.unique(v,axis=0,return_index=True,return_inverse=True)
 q.V=v.astype('f8');q.F=inv[faces].reshape(-1,3);q.J=j[idx];q.W=w[idx];q.mi=np.concatenate(m);q.C=col[idx]
 skin=g['skins'][0];nodes=g['nodes'];nd=skin['joints'];local={k:i for i,k in enumerate(nd)};pa=np.full(len(nd),-1)
 for ni in nd:
  for child in nodes[ni].get('children',[]):
   if child in local:pa[local[child]]=local[ni]
 q.names=[nodes[k]['name'] for k in nd];q.bi={s:i for i,s in enumerate(q.names)};q.pa=pa
 ib=access(skin['inverseBindMatrices']).reshape(-1,4,4).transpose(0,2,1);q.rest=np.linalg.inv(ib)[:,:3,3].astype('f8')
 q.N=np.zeros_like(v)
 return {'welded':len(v),'faces':len(q.F),'sha256':hashlib.sha256(raw).hexdigest()}
def canvas_build(filename,title,panels,models):
 width=288;height=464;gap=5;left=91;top=64;bottom=27
 can=Image.new('RGB',(left+len(panels)*(width+gap)+7,top+2*(height+bottom)+5),'#21292e');d=ImageDraw.Draw(can)
 d.text((14,5),title,font=q.font(23,True),fill='#f0f3f5');d.text((15,35),'Same cameras, lighting and neutral matte shading. Actual meshes and their skin weights; not artist illustrations.',font=q.font(13),fill='#c5d0d5')
 for row,(tag,raw) in enumerate(models):
  metrics=load(raw);y=top+row*(height+bottom);d.text((10,y+19),tag,font=q.font(22,True),fill='#dce8e7')
  for col,(caption,mode,angle,look,span,elev) in enumerate(panels):
   x=left+col*(width+gap);can.paste(q.render(mode,angle,width,height,look,span,elev,False),(x,y));d.text((x+1,y+height+2),caption,font=q.font(13),fill='#f0f2f3')
 can.save(q.QA/filename,quality=92,optimize=True)
if __name__=='__main__':
 import argparse
 ap=argparse.ArgumentParser();ap.add_argument('--base',default='R4C');ap.add_argument('--new',default='R4D');a=ap.parse_args()
 zipname=f'Unbound-origin-anatomy-{a.base}'+('-source.zip' if a.base not in ('R4B','R4C') else '.zip')
 with zipfile.ZipFile(q.QA/zipname) as z:c=z.read(next(x for x in z.namelist() if x.endswith('.glb')))
 d=(q.HERE/'OriginHuman.glb').read_bytes();models=[(a.base,c),(a.new,d)]
 P=[('Front','idle',0,(0,.92,0),1.96,2),('Three-quarter','idle',33,(0,.92,0),1.96,2),('Profile','idle',90,(0,.92,0),1.96,2),('Back','idle',180,(0,.92,0),1.96,2)]
 canvas_build(f'Origin-{a.base}-vs-{a.new}.jpg','UNBOUND   /   ORIGINAL BODY GEOMETRY    /    SAME GAME IDLE',P,models)
 P=[('Rest, upper torso','rest',18,(0,1.29,.013),.66,3),('Game idle, scapula and waist','idle',145,(0,1.26,.01),.68,3),('Game walk','walk',43,(0,1.00,0),1.92,2),('Authored flexion test','joint-study',43,(0,1.00,0),1.79,4)]
 canvas_build(f'Origin-{a.base}-vs-{a.new}-deformation.jpg','UNBOUND   /   ORIGINAL SKIN    /    MATCHED REST AND MOVEMENT',P,models)
 P=[('Face, front','idle',0,(0,1.662,.046),.32,2),('Face, three quarter','idle',38,(0,1.662,.046),.32,3),('Pectoral / axilla','idle',20,(0,1.353,.04),.48,2),('Flank and hip','idle',89,(0,1.116,0),.59,2)]
 canvas_build(f'Origin-{a.base}-vs-{a.new}-shape.jpg','UNBOUND   /   PORTRAIT AND TORSO    /    NO TEXTURE COMPARISON',P,models)
 for tag,raw in models:
  print(tag,load(raw))

