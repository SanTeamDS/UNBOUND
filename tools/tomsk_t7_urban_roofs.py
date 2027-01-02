"""Evidence-limited hipped roofs; replace only verified exact old building triangles.
Peak, footprint, all other meshes and spatial CSR remain unchanged."""
import json,gzip,struct,base64,zlib,collections
import numpy as np
from tomsk_t7_urban_facades import O,w,b,mesh_raw,BuildingPack,palette
from shapely.geometry.polygon import orient
def sig(t):return tuple(sorted(tuple(np.round(v,4)) for v in t))
def main():
 db=json.load(gzip.open(w.ROOT/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz','rt',encoding='utf8'))
 audit=json.loads((O/'height-audit.json').read_text('utf8'));records={a['id']:a for a in audit['records']}
 pack=BuildingPack(O/'TomskT7BuildingsUrban.t4b');old=pack.blob;fac=json.loads((O/'TomskT7Facades.json').read_text('utf8'));changed={};results=[];fixtures=[]
 for sid in ['w1036613924','w1006895214','w111314824']:
  a=records[sid];key=a['owner'];owner=b.idof(key);r=next(q for q in db['tiles'][key] if q[0]==sid);s=r[-1][0];bot,top=s[:2];rh=float(a['tags']['roof:height']);g=b.poly(s[2]);reason=None
  if len(r[-1])!=1 or r[3] or len(g.interiors) or len(g.exterior.coords)!=5 or a['tags']['roof:shape']!='hipped' or not .6<=rh<=4 or rh>=.55*r[5]:reason='source geometry/tag not qualified'
  if any(g.intersection(b.poly(sl[2])).area>.01 for q in db['tiles'][key] if q[0]!=sid for sl in q[-1]):reason='overlapping source footprint'
  q=np.asarray(orient(g,sign=1).exterior.coords)[:-1];dd=np.roll(q,-1,axis=0)-q;L=np.linalg.norm(dd,axis=1)
  if len(q)!=4 or min(L)<1 or max(abs(np.sum(dd*np.roll(dd,-1,axis=0),axis=1)/(L*np.roll(L,-1))))>.13:reason='not nearly rectangular'
  if reason:results.append(dict(id=sid,status='skipped',reason=reason));continue
  if owner not in changed:
   d=pack.desc[owner];p,n,i,x,z=mesh_raw(gzip.decompress(old[d[0]:d[0]+d[1]]));f=fac[str(owner)];attrs=np.frombuffer(zlib.decompress(base64.b64decode(f['blob'])),dtype='<f4').reshape(-1,7).copy()
  else:p,n,i,x,z,attrs=changed[owner]
  op,on,oi,ox,oz=mesh_raw(b.mesh_for(key,[r])[0]);assert x==ox and z==oz
  want=collections.Counter(sig(t) for t in op[oi].reshape(-1,3,3));have=collections.defaultdict(list)
  for k,tr in enumerate(p[i].reshape(-1,3,3)):have[sig(tr)].append(k)
  if any(len(have[k])!=v for k,v in want.items()):results.append(dict(id=sid,status='skipped',reason='old triangle match not unique'));continue
  drop={j for k in want for j in have[k]}
  q=np.roll(q,-int(np.argmax(L)),axis=0);L=np.linalg.norm(np.roll(q,-1,axis=0)-q,axis=1);mid0=(q[3]+q[0])/2;mid1=(q[1]+q[2])/2;frac=min(.45,(L[1]+L[3])/(2*(L[0]+L[2])));rr=[mid0+(mid1-mid0)*frac,mid1-(mid1-mid0)*frac]
  def xyz(v,y):return np.array([v[0]-x,y,v[1]-z])
  e=[xyz(v,top-rh) for v in q];base=[xyz(v,bot) for v in q];ridge=[xyz(v,top) for v in rr]
  pts=[];norm=[];uv=[];probes=[];style,wall,roof,seed=palette(r,a['tags']);pitch=max(2.1,(top-rh-bot)/max(1,a['levels'] or round((top-rh-bot)/3)))
  def add(v,kind,edge=0):
   v=np.array(v,dtype='float64');nn=np.cross(v[1]-v[0],v[2]-v[0]);nn/=np.linalg.norm(nn)
   if kind=='roof' and nn[1]<0 or kind=='base' and nn[1]>0:nn=-nn;v=v[::-1]
   if kind=='roof':assert nn[1]>.05;cent=v.mean(axis=0);probes.append([float(cent[0]+x),float(cent[2]+z),float(cent[1])])
   elif kind=='wall':assert abs(nn[1])<1e-6
   for pt in v[::-1]:
    pts.append(pt);norm.append(nn)
    if kind=='roof':uv.append([(pt[0]+x)/2.5,(pt[2]+z)/2.5,*roof,7,seed])
    elif kind=='base':uv.append([0,0,*(wall*.85),0,seed])
    else:
     delta=e[(edge+1)%4]-e[edge];u=float(np.dot(pt-e[edge],delta)/np.dot(delta,delta));uv.append([u*max(1,round(L[edge]/(3.2 if style==4 else 2.7))),(pt[1]-bot)/pitch,*wall,style,seed])
  add([e[0],e[1],ridge[1]],'roof');add([e[0],ridge[1],ridge[0]],'roof');add([e[1],e[2],ridge[1]],'roof');add([e[2],e[3],ridge[0]],'roof');add([e[2],ridge[0],ridge[1]],'roof');add([e[3],e[0],ridge[0]],'roof')
  for k in range(4):
   j=(k+1)%4;add([base[j],base[k],e[k]],'wall',k);add([base[j],e[k],e[j]],'wall',k)
  if s[3]:add([base[0],base[1],base[2]],'base');add([base[0],base[2],base[3]],'base')
  newp=np.asarray(pts,dtype='<f4');newn=np.asarray(norm,dtype='<f4');assert np.isfinite(newp).all() and abs(newp[:,1].max()-top)<.001
  keep=np.array([k not in drop for k in range(len(i)//3)]);newi=np.r_[i.reshape(-1,3)[keep].reshape(-1),np.arange(len(p),len(p)+len(newp),dtype='<u4')].astype('<u4')
  changed[owner]=(np.vstack([p,newp]),np.vstack([n,newn]),newi,x,z,np.vstack([attrs,np.asarray(uv,dtype='<f4')]))
  results.append(dict(id=sid,status='accepted',owner=owner,old_triangles=len(drop),new_triangles=len(newp)//3,peak=top,eave=top-rh,roof_height=rh))
  fixtures.append(dict(id=sid,owner=owner,peak=top,peak_xz=[float((rr[0][0]+rr[1][0])/2),float((rr[0][1]+rr[1][1])/2)],facets=probes))
 start=struct.unpack_from('<I',old,28)[0];idx=old[32+24*pack.nt:start];buf=bytearray();descs=[]
 for j,d in enumerate(pack.desc):
  if j in changed:
   p,n,i,x,z,a=changed[j];raw=struct.pack('<4sIIIdd',b'T4M1',1,len(p),len(i),x,z)+p.astype('<f4').tobytes()+n.astype('<f4').tobytes()+i.astype('<u4').tobytes();bb=gzip.compress(raw,compresslevel=5,mtime=0);rawsize=len(raw);tri=len(i)//3;nv=len(p)
   fac[str(j)]=dict(vertices=nv,raw_bytes=a.nbytes,blob=base64.b64encode(zlib.compress(a.astype('<f4').tobytes(),9)).decode('ascii'))
  elif d[0]:bb=old[d[0]:d[0]+d[1]];rawsize,tri,nv=d[2:]
  else:descs.append(struct.pack('<Q4I',0,0,0,0,0));continue
  descs.append(struct.pack('<Q4I',start+len(buf),len(bb),rawsize,tri,nv));buf.extend(bb)
 path=O/'TomskT7BuildingsUrbanRoof.t4b';path.write_bytes(old[:32]+b''.join(descs)+idx+buf);new=BuildingPack(path)
 assert idx==new.blob[32+24*new.nt:start]
 assert all(old[d[0]:d[0]+d[1]]==new.blob[new.desc[j][0]:new.desc[j][0]+new.desc[j][1]] for j,d in enumerate(pack.desc) if j not in changed)
 (O/'TomskT7FacadesRoof.json').write_text(json.dumps(fac,separators=(',',':')),encoding='utf8')
 (O/'roof-fixture.json').write_text(json.dumps(fixtures,indent=2),encoding='utf8');report=dict(results=results,changed_owners=sorted(changed),sha=w.sha(path),unchanged_payloads=pack.nt-len(changed),policy='OSM height and roof:height preserved, hipped geometry approximated from rectangular source outline; no invented heights')
 (O/'roof-report.json').write_text(json.dumps(report,indent=2),encoding='utf8');print(json.dumps(report,indent=2))
if __name__=='__main__':main()


