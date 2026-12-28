"""Separate full-size original skin on the measured Sport97 driving fixture.
This reads only joints and their rest orientations, never old body geometry."""
from review_original import *
from check_pose import scalp
from pathlib import Path
src=ROOT/'QA/NativeCabinR4Pose-v1.json'
j=json.loads(src.read_bytes());bones=j['bone_names'];oldrest=json.loads((QA/'native-rest-q.json').read_text(encoding='utf-8-sig'))
posepath=QA/'driver-poses.json';data=json.loads(posepath.read_text());entries={}
err=np.array([np.linalg.norm(np.array(f['joints']['Hips'])-np.array(j['seated']['Hips'])) for f in j['frames']]);ref=int(np.argmin(err))
samples={'cabin_entry':84,'cabin_settle':145,'cabin_drive':ref,'cabin_exit':next(i for i,f in enumerate(j['frames']) if f['exiting'] and f['t']>=.37)}
for nam,i in samples.items():
 f=j['frames'][i];mat=np.array(f['matrices']).reshape(-1,4,4);o={}
 for k,m in zip(bones,mat):
  delta=R.from_matrix(m[:3,:3])*R.from_quat(oldrest[k]).inv();o[k]={'q':delta.as_quat().tolist(),'p':m[:3,3].tolist()}
 data[nam]=o;entries[nam]=(i,f)
posepath.write_text(json.dumps(data))
report={}
for k,(i,f) in entries.items():
 v,n,p=pose(k);t={}
 for side in ['Left','Right']:
  for b in ['UpperArm','LowerArm','Hand','MiddleProximal','MiddleDistal','UpperLeg','LowerLeg','Foot','Toes']:
   name=side+b;ii=bi[name];tar=np.asarray(data[k][name]['p']);t[name]={'actual_car_m':p[ii].round(5).tolist(),'native_anchor_error_mm':round(1000*float(np.linalg.norm(tar-p[ii])),2)}
 for side in ['Left','Right']:
  leg=[bi[side+'Foot'],bi[side+'Toes']];mask=(np.isin(J,leg)*W).sum(1)>.55
  t[side+'Sole']={'min_car_y':float(v[mask,1].min())}
 report[k]={'source_frame':i,'t':f['t'],'exiting':f['exiting'],'contacts':t}
 if k=='cabin_drive':
  pp=scalp(k);report[k]['triangle_intersections']=len(pp)
  cent=V[F].mean(1)
  from check_pose import region
  rs=[region(k) for k in cent];from collections import Counter;report[k]['regions']=dict(Counter('/'.join(sorted((rs[a],rs[b]))) for a,b in pp))
  np.save(QA/'cabin-v1-triangle-pairs.npy',np.asarray(list(pp),'i4'))
(QA/'original-cabin-v1.json').write_text(json.dumps(report,indent=2))
sheet('Origin-cabin-v1.jpg','UNBOUND   /   ORIGINAL BODY IN VEHICLE POSE','Actual Sport97 joint matrices in vehicle space. Source body is not shown. Skin-only check, cabin omitted.',[
 ('Front three-quarter','cabin_drive',148,(-.34,.83,-.02),1.35,7),
 ('Profile','cabin_drive',92,(-.34,.83,-.07),1.40,5),
 ('Rear three-quarter','cabin_drive',-28,(-.34,.83,-.05),1.34,6),
 ('Side of entry','cabin_entry',97,(-.72,.94,.18),1.69,3)])
print(json.dumps(report['cabin_drive']),flush=True)
