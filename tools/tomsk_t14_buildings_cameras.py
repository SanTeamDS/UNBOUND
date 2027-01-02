from tomsk_t14_buildings import *
import math
rows,rec=t12.sources();data=(D/SIDE).read_bytes();geo=(BASE/RES/PACK).read_bytes()
allg=[];allids=[]
for rr in rows.values():
 for r in rr:
  for s in r[-1]:allg.append(Polygon(s[2][0],s[2][1:]));allids.append(r[0])
tree=S.STRtree(allg)
access=path_index();out=[];chosen={}
for id in range(N):
 a=unpack(data,id)
 if a is None:continue
 meta=a[0];pp,nn,tri,x,z=t12.geom(geo,id)
 if not np.any(meta[:,1]>0):continue
 center=np.array([x+250,z+250])
 # Broad areas with plausible dense housing, plus historical south/city centre.
 if not any(np.linalg.norm(center-c)<1250 for c in [(-3200,-5300),(-3400,580),(-2200,1648),(-2800,2210)]):continue
 pts=pp.astype('f8');pts[:,0]+=x;pts[:,2]+=z;rr=rows['%02d-%02d'%(id%40,id//40)]
 vo,fo,_,_=owners(rr,pts,tri,nn);uv,style=attrs12((BASE/RES/F12).read_bytes(),id,len(pp))
 for i,r in enumerate(rr):
  a=rec[r[0]];vs=np.flatnonzero((vo==i)&(meta[:,1]>0)); 
  if len(vs)<4:continue
  kind='apartment' if a['type']=='apartments' and a['height']>=12 and len(vs)>3 else 'wood' if a['tags'].get('building:material')=='wood' and a['type'] in t12.house else 'commercial' if a['type'] in ('retail','commercial') else None
  if kind is None:continue
  v=pts[vs][:,[0,2]];p=v.mean(0);normal=nn[vs[0],[0,2]];length=np.ptp(v@np.array([normal[1],-normal[0]])); 
  if length<3.0 or np.min(nn[vs][:,[0,2]]@normal)<.999:continue
  ds,ids=access.query(p+normal*(28 if kind=='apartment' else 17),k=24)
  for j in np.atleast_1d(ids):
   q=access.data[j];d=q-p;dist=np.linalg.norm(d)
   if dist<12 or dist>65 or d@normal/dist<.70:continue
   if tree.query(S.Point(q),predicate='dwithin',distance=.9).size:continue
   line=S.LineString([q,q+(p-q)*.985]);hits=tree.query(line,predicate='intersects')
   if any(allids[k]!=r[0] for k in hits):continue
   near=tree.query(S.Point(q),predicate='dwithin',distance=60);other=len(set(allids[k] for k in near));width=(length+a['height']*.5)/dist;desired=(35 if kind=='apartment' else 19)
   score=min(1.,width)*14 + min(20,other)*.24 + 5*d@normal/dist - abs(dist-desired)*.06 + (2 if a['explicit_levels'] is not None else 0)
   if kind not in chosen or score>chosen[kind][0]:chosen[kind]=(score,dict(name='t14-'+kind,xz=q.tolist(),yaw=math.atan2(d[0],d[1]),camera_height=2.7,source=r[0],distance=round(dist,2),facade_normal=normal.tolist(),height=a['height'],source_type=a['type'],material=a['tags'].get('building:material'),levels=a['explicit_levels'],entrance_geometry='decorative only'))
for kind,(_,fix) in chosen.items():out.append(fix)
jwrite(D/'street-view-fixtures.json',out);print(json.dumps(out,ensure_ascii=True))
