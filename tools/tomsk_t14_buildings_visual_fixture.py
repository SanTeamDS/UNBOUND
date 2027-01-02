from tomsk_t14_buildings import *
r=t12.sources()[1];data=(D/SIDE).read_bytes();geo=(BASE/RES/PACK).read_bytes();t12v=js(ROOT/'docs/tomsk-t12-buildings/visual-fixture.json')
new=[]
for row in t12v:
 m,drop,p,n,uv,c,m2=unpack(data,row['owner']);pp,nn,tri,x,z=t12.geom(geo,row['owner']);ix=np.array(row['faces']);sample=np.unique(tri[ix]);chosen=sample[m[sample,1]>0]
 if len(chosen):
  avg=np.mean(nn[chosen][:,[0,2]],axis=0);v=avg/max(np.linalg.norm(avg),1e-8)
  tangent=np.array([-v[1],v[0]])
  d=v*.91+tangent*.29;row['direction']=(d/np.linalg.norm(d)).tolist()
 row['candidate']=False;new.append(row)
# Two isolated roof examples; no game world or collisions.
allroof=js(D/'roof-visual-fixture.json');a=[next(v for v in allroof if v['shape']==shape) for shape in ('hipped','gabled')]
for row in a:
 row['candidate']=True;row['direction']=[.7,.714];
 p=unpack(data,row['owner'])[2]
 sub=p[row['first_vertex']-len(unpack(data,row['owner'])[0]):row['first_vertex']-len(unpack(data,row['owner'])[0])+row['vertex_count']]
 row['center']=((sub.max(0)+sub.min(0))/2).tolist();row['extent']=np.ptp(sub,axis=0).tolist()
 new.append(row)
jwrite(D/'visual-fixture.json',new)
