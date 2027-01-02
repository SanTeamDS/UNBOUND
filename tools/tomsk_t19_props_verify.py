"""Independent T19 envelope/road/building audit against preexisting anchor data.
Every replacement LOD must fit in the previous local XZ envelope; therefore no
new planar intersection is possible under exactly unchanged existing transforms.
Also census actual T7 group-0 skin and T6 integrated-building footprint hits
for all visible eligible anchors (lamp canopy over a road is intentional).
"""
from pathlib import Path
import collections as C,gzip,json,math,hashlib
import tomsk_t7_world_patch as w
import numpy as np
import shapely as S
from shapely.geometry import Polygon
R=w.ROOT;O=R/'docs/tomsk-t19-props';T9=R/'docs/tomsk-t9-urban-fill';T11=R/'docs/tomsk-t11-infrastructure';stage=w.OUT.parent/'patch-district-opt'
gz=lambda f:json.load(gzip.open(f,'rt',encoding='utf8'))
def read(f):return json.loads(f.read_text('utf8'))
def world(bounds,pos,yaw,scale):
 b=np.array([bounds['min'],bounds['max']]);x0,z0=b[0,[0,2]];x1,z1=b[1,[0,2]]
 q=np.array([[x0,z0],[x1,z0],[x1,z1],[x0,z1]])*np.array([scale,1.]);a=math.cos(yaw);b=math.sin(yaw)
 return q@np.array([[a,-b],[b,a]])+pos
def main():
 now={r['kind']:r for r in read(O/'mesh-report.json')['models']};baseline=read(O/'baseline-t11.json');t9_assets={r['name']:r['lod']['near'] for r in read(T9/'assets/asset-provenance.json')['files']}
 maps={'street_lamp':'bne_lamp_eu_steel','bench':'unbound_park_bench','fence_wood':'bne_fr_fence_wood','fence_iron':'bne_fr_fence_iron','fence_mesh':'bne_fr_fence_mesh'}
 for k,v in maps.items():
  b=t9_assets[v];baseline[k]={'min':b['bounds_min_xyz_m'],'max':b['bounds_max_xyz_m']}
 for kind,b in baseline.items():
  for lod in ('near','far'):
   n=now[kind][lod]
   assert n['triangles']>0 and n['invalid_triangles']==0 and np.array(n['min'])[[0,2]].min()>-3.5
   assert np.all(np.array(n['min'])[[0,2]]>=np.array(b['min'])[[0,2]]-2e-6),(kind,lod)
   assert np.all(np.array(n['max'])[[0,2]]<=np.array(b['max'])[[0,2]]+2e-6),(kind,lod)
   assert n['min'][1]>=-.001 and n['max'][1]<=b['max'][1]+.003,(kind,lod,n['min'],n['max'])
 skipped=set(read(R/'godot/game/world/tomsk/TomskT10T13T9Excluded.json'));rec=[];met=read(T9/'TomskT9Cells.index.json')
 with (T9/'TomskT9Cells.pack').open('rb') as f:
  for off,l,_ in met['cells'].values():
   f.seek(off)
   for i,k,x,y,z,h,yaw,*_ in json.loads(gzip.decompress(f.read(l))):
    if k not in maps or i in skipped:continue
    scale=h/2.2 if k.startswith('fence') else 1.
    yaw=yaw-math.pi*.5 if k.startswith('fence') else math.pi*.5-yaw if k=='street_lamp' else -yaw
    rec.append((i,k,x,z,yaw,scale))
 for rows in gz(T11/'TomskT11Data.json.gz')['cells'].values():
  for i,k,x,y,z,yaw,_ in rows:
   if k in baseline and k not in maps:rec.append((i,k,x,z,yaw,1.))
 assert len({x[0] for x in rec})==len(rec)
 ords=[];bound_new=[]
 for i,k,x,z,yaw,scale in rec:
  at=[x,z];b=baseline[k];u=now[k]['near'];v=now[k]['far'];n={'min':np.minimum(u['min'],v['min']),'max':np.maximum(u['max'],v['max'])}
  ords.append(world(b,at,yaw,scale));bound_new.append(world(n,at,yaw,scale))
 old=S.polygons(np.asarray(ords));new=S.polygons(np.asarray(bound_new));delta=S.area(S.difference(new,old));print('checked anchors',len(rec),'max extra footprint',float(delta.max()),flush=True)
 assert not np.any(delta>1e-8)
 buildings=[]
 for block in gz(R/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz')['tiles'].values():
  for r in block:
   for s in r[-1]:buildings.append(S.make_valid(Polygon(s[2][0],s[2][1:])))
 bt=S.STRtree(buildings);bound_old=np.array(ords);lo=w.cell_coords(bound_old.min(axis=1));hi=w.cell_coords(bound_old.max(axis=1));by=C.defaultdict(list)
 for i in range(len(old)):
  for xx in range(max(0,lo[i,0]),min(w.COLS-1,hi[i,0])+1):
   for zz in range(max(0,lo[i,1]),min(w.ROWS-1,hi[i,1])+1):by[zz*w.COLS+xx].append(i)
 oldhit=set();newhit=set();p=w.RoadPack(stage/'TomskT7Roads.t5r')
 for c,ix in by.items():
  if not p.desc[c][0]:continue
  m,indices=p.mesh(c)[0];road=S.STRtree(S.polygons(m[indices][:,:,[0,2]]));idx=np.array(ix,dtype=int)
  oldhit.update(idx[road.query(old[idx],predicate='intersects')[0]].tolist());newhit.update(idx[road.query(new[idx],predicate='intersects')[0]].tolist())
 a=set(bt.query(old,predicate='intersects')[0].tolist());b=set(bt.query(new,predicate='intersects')[0].tolist())
 assert newhit.issubset(oldhit) and b.issubset(a)
 def kinds(inds):return dict(C.Counter(rec[i][1] for i in inds))
 qa={'anchor_counts':dict(C.Counter(r[1] for r in rec)),'anchors':len(rec),'new_placement_ids':0,'max_new_union_footprint_minus_old_m2':float(delta.max()),'unique_anchor_ids':len(rec),'actual_t7_motor_old_footprint_hits':kinds(oldhit),'actual_t7_motor_new_footprint_hits':kinds(newhit),'new_exclusive_motor_hits':len(newhit-oldhit),'t6_building_old_hits':kinds(a),'t6_building_new_hits':kinds(b),'new_exclusive_building_hits':len(b-a),'old_hits_note':'Pre-existing static visual footprints are unchanged/shrunk; lamp canopy may project over road. This is footprint audit, not a claim that base city has zero overlap. New T18 placements not in this audit.','checked_classes':len(baseline),'checked_lods_per_class':2,'source_hashes':{f.name:hashlib.sha256(f.read_bytes()).hexdigest() for f in [T9/'TomskT9Cells.pack',T11/'TomskT11Data.json.gz',stage/'TomskT7Roads.t5r',R/'godot/game/world/tomsk/TomskT10T13T9Excluded.json']}}
 (O/'T19-envelope-qa.json').write_text(json.dumps(qa,indent=2),encoding='utf8');print(json.dumps(qa,ensure_ascii=False),flush=True)
if __name__=='__main__':main()
