"""Independently verify all paint triangles on actual T7 group-0 skin and T9 lamp IDs."""
from pathlib import Path
import math,collections as C,gzip,json,sys,hashlib
import tomsk_t7_world_patch as w
import numpy as np
import shapely as S
R=w.ROOT;O=R/'docs/tomsk-t11-infrastructure';T9=R/'docs/tomsk-t9-urban-fill'
def main():
 j=json.load(gzip.open(O/'TomskT11Data.json.gz','rt',encoding='utf8')); ev=json.load(gzip.open(O/'T11-evidence.json.gz','rt',encoding='utf8'));e={v['id']:v for v in ev};cells=j['cells'];ids=set();lamps={};samples=C.defaultdict(list);counts=C.Counter();scope=0;allpolys=0;noncross=C.defaultdict(list)
 sources=json.loads((O/'T11-report.json').read_text('utf8'));assert sources['data_sha256']==w.sha(O/'TomskT11Data.json.gz')
 allowed={'t9_light_socket','bus_shelter','stop_marker','signal','stop','give_way','zebra','zebra_bicolour'}
 for key,rs in cells.items():
  for i,t,x,y,z,yaw,faces in rs:
   assert i not in ids and t in allowed and np.isfinite([x,y,z,yaw]).all() and f'{math.floor(x/256)}:{math.floor(z/256)}'==key;ids.add(i);counts[t]+=1
   if t=='t9_light_socket':lamps[i]=np.array([x,y,z]);continue
   p=e[i];assert p['status']=='render'
   if t=='bus_shelter':assert p['evidence'].get('shelter')=='yes'
   if t.startswith('zebra'):
    assert p['evidence'].get('crossing:markings') in ('zebra','zebra:bicolour') or p['evidence'].get('crossing')=='zebra'
    assert faces
    for ring in faces:
     col=ring[0];assert col in (0,1) and len(ring)>=4;vs=np.array(ring[1:]);vs[:,0]+=x;vs[:,2]+=z;avg=np.mean(vs,axis=0);q=np.vstack([avg,vs]);assert np.isfinite(q).all();owner=int(w.cell_ids(w.cell_coords([avg[[0,2]]]))[0]);samples[owner].append(q);allpolys+=1
   else:
    assert not faces;noncross[int(w.cell_ids(w.cell_coords([[x,z]]))[0])].append([x,z,i,t])
 assert dict(counts)==sources['stats'] and sum(p['status']=='render' for p in ev)==len(ids)-len(lamps)
 t9meta=json.loads((T9/'TomskT9Cells.index.json').read_text('utf8'));matched=set()
 with (T9/'TomskT9Cells.pack').open('rb') as f:
  for offset,l,num in t9meta['cells'].values():
   f.seek(offset)
   for i,t,x,y,z,h,yaw,*_ in json.loads(gzip.decompress(f.read(l))):
    if t!='street_lamp':continue
    a=math.pi/2-yaw;assert np.linalg.norm(lamps[i]-[x+2.16*math.cos(a),y+8.76,z-2.16*math.sin(a)])<.00015;matched.add(i)
 assert matched==set(lamps)
 pack=w.RoadPack(w.OUT.parent/'patch-district-opt'/'TomskT7Roads.t5r');worst=0;unsupported=0;pole_on_motor=[]
 for owner in set(samples)|set(noncross):
  m,ix=pack.mesh(owner)[0] if pack.desc[owner][0] else (np.empty([0,3]),np.empty([0,3],int));tri=m[ix];xyz=tri[:,:,[0,2]];tree=S.STRtree(S.polygons(xyz));r=samples.get(owner)
  # A point exactly on a rounded tile boundary may belong on adjoining tile. Marking rings are grouped by their retained polygon's centroid/owner.
  if r:
   q=np.concatenate(r);xy=q[:,[0,2]];near,idx=tree.query(S.points(xy),predicate='dwithin',distance=.00035)
   d=tri[idx];axis1=xyz[idx,1]-xyz[idx,0];axis2=xyz[idx,2]-xyz[idx,0];v=xy[near]-xyz[idx,0];det=w.cross(axis1,axis2);valid=abs(det)>1e-9;near=near[valid];d=d[valid];target=d[:,0,1]+w.cross(v[valid],axis2[valid])/det[valid]*(d[:,1,1]-d[:,0,1])+w.cross(axis1[valid],v[valid])/det[valid]*(d[:,2,1]-d[:,0,1])+.027
   delta=np.full(len(q),np.inf);np.minimum.at(delta,near,np.abs(q[near,1]-target));unsupported+=int(np.sum(~np.isfinite(delta)));worst=max(worst,float(delta[np.isfinite(delta)].max(initial=0)));scope+=len(q)
  if owner in noncross:
   recs=noncross[owner];pr,ti=tree.query(S.points(np.array([[rr[0],rr[1]] for rr in recs])),predicate='intersects')
   pole_on_motor.extend(sorted(set(recs[k][2] for k in pr)))
 print(f'Paint: {allpolys} clipped faces, {scope} vertices + centroids, unsupported={unsupported}, max error={worst:.7f}m. Lamp anchor matches={len(matched)}. Pole origins on motor skin={len(pole_on_motor)}',flush=True)
 assert unsupported==0 and worst<.001 and not pole_on_motor,pole_on_motor[:10]
 qa={'paint_polygons':allpolys,'paint_points_checked':scope,'paint_unsupported':unsupported,'max_residual_m_from_road_plus_27mm':worst,'lamp_ids_and_pose_matched':len(matched),'pole_origins_on_motor_skin':0,'skipped_anchors':sum(v['status']=='anchor_only' for v in ev),'runtime_data_sha256':sources['data_sha256']}
 (O/'T11-geometry-qa.json').write_text(json.dumps(qa,indent=2),encoding='utf8')
if __name__=='__main__':main()
