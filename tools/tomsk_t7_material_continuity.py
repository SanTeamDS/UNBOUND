"""Continuous source-tagged material coverage in the seven T7 sectors and
one surrounding tile ring. 5cm visual boundary tolerance avoids float-edge
holes; no collision or road triangle edits. Unknown surface remains whitebox.
"""
import json,gzip,base64,zlib
from pathlib import Path
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t7_road_profiles as p
O=w.OUT.parent/'patch-district-opt';D=w.OUT.parent/'district-details-patch-district-opt-fine'

def main():
 edges,rt,ri,bt=p.read_sources();r=w.RoadPack(O/'TomskT7Roads.t5r');stage=json.loads((O/'report.json').read_text('utf8'));sectors=set()
 for i in stage['new_sectors']+stage['previous_sectors']:
  x,z=i%40,i//40
  for a in range(max(0,x-1),min(w.COLS,x+2)):
   for b in range(max(0,z-1),min(w.ROWS,z+2)):sectors.add(b*w.COLS+a)
 with gzip.open(w.ROOT/'build/tomsk_t5_prep/graph/source-way-tags.json.gz','rt',encoding='utf8') as f:tags=json.load(f)
 masks={};stats=[]
 for id in sorted(sectors):
  x,z=id%40,id//40;o=w.ORIGIN+w.TILE*np.array([x,z]);rect=w.box(o[0]-.05,o[1]-.05,o[0]+500.05,o[1]+500.05);hits=rt.query(rect,predicate='intersects');asphalt=[];pavers=[]
  for h in hits:
   e=edges[int(ri[h])];t=tags.get(str(e['way_id']),{});surface=t.get('surface');
   if e['classification']['structure']!='at_grade':continue
   if surface=='asphalt':asphalt.append(rt.geometries[h])
   if surface=='paving_stones':pavers.append(rt.geometries[h])
  if not asphalt and not pavers:continue
  ap=w.S.union_all(asphalt).buffer(.05);pp=w.S.union_all(pavers).buffer(.05);groups=r.mesh(id);mm={};totals=[0,0]
  for g,(pts,ix) in enumerate(groups[:3]):
   if not len(pts):continue
   asphalt_mask=w.S.intersects_xy(ap,pts[:,0],pts[:,2]);stone=w.S.intersects_xy(pp,pts[:,0],pts[:,2]);
   # Prefer mapped footway paving on pedestrian group, asphalt in motor group.
   if g==1:asphalt_mask&=~stone
   else:stone&=~asphalt_mask
   colors=np.stack([asphalt_mask,stone],axis=1).astype('uint8')*255
   if np.any(colors):mm[str(g)]=dict(vertices=len(pts),asphalt_vertices=int(asphalt_mask.sum()),stone_vertices=int(stone.sum()),blob=base64.b64encode(zlib.compress(colors.tobytes(),9)).decode('ascii'));totals[0]+=int(asphalt_mask.sum());totals[1]+=int(stone.sum())
  if mm:masks[str(id)]=mm;stats.append(dict(sector=id,asphalt_vertices=totals[0],stone_vertices=totals[1]))
 out=D/'materials-continuous.json';out.write_text(json.dumps(masks,separators=(',',':')),encoding='utf8');report=dict(material_sectors=len(masks),asphalt_vertices=sum(q['asphalt_vertices'] for q in stats),stone_vertices=sum(q['stone_vertices'] for q in stats),geometry_unchanged=True,visual_boundary_tolerance_m=.05,stats=stats);(D/'materials-continuous-report.json').write_text(json.dumps(report,indent=2),encoding='utf8');print({k:v for k,v in report.items() if k!='stats'})
if __name__=='__main__':main()
