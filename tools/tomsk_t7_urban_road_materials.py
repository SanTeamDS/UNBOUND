"""Pilot motor material extension + generic fallback. Existing known mask values are immutable.
No geometry, constraints, or collision changes. No claims of actual surface for fallback."""
import json,gzip,base64,zlib,collections
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t7_road_profiles as p
from tomsk_t7_walk_materials import TAGS,NAMES,AOI
O=w.ROOT/'build/tomsk_t7_urban_road_next';O.mkdir(exist_ok=True)
def main():
 edges,tree,ids,_=p.read_sources()
 tags=json.load(gzip.open(w.ROOT/'build/tomsk_t5_prep/graph/source-way-tags.json.gz','rt',encoding='utf8'))
 old=json.loads((w.ROOT/'build/tomsk_t7_pedestrian/walk-materials.json').read_text('utf8'));out=dict(old)
 path=w.OUT.parent/'patch-district-opt/TomskT7Roads.t5r';rp=w.RoadPack(path)
 report=[];src=collections.defaultdict(set)
 for id in sorted(AOI):
  o=w.ORIGIN+w.TILE*np.array([id%40,id//40]);bounds=w.box(o[0]-.05,o[1]-.05,o[0]+500.05,o[1]+500.05)
  pp=[[] for _ in NAMES]
  for h in tree.query(bounds,predicate='intersects'):
   e=edges[int(ids[h])];c=e['classification'];t=tags.get(str(e['way_id']),{});k=TAGS.get(t.get('surface'))
   if k is None or c['kind']!='motor' or c['structure']!='at_grade' or not c.get('motor_candidate_public',False) or t.get('access') in ('private','no','customers') or t.get('motor_vehicle') in ('private','no'):continue
   pp[k].append(tree.geometries[h]);src[NAMES[k]].add(e['id'])
  unions=[w.S.union_all(q).buffer(.025) for q in pp];mm=dict(old.get(str(id),{}))
  for g,(pts,ix) in enumerate(rp.mesh(id)[:2]):
   if not len(pts) or not len(ix):continue
   prev=mm.get(str(g));a=np.zeros((len(pts),6),dtype='uint8')
   if prev:
    assert prev['vertices']==len(pts)
    a[:]=np.frombuffer(zlib.decompress(base64.b64decode(prev['blob'])),dtype='uint8').reshape(-1,6)
   b=a.copy()
   known=a.any(axis=1)
   if g==0:
    hit=np.stack([w.S.intersects_xy(q,pts[:,0],pts[:,2]) for q in unions],axis=1)
    accepted=(hit.sum(axis=1)==1)&~known
    b[accepted]=255*hit[accepted].astype('uint8')
   assert np.array_equal(a[known],b[known])
   mm[str(g)]=dict(vertices=len(pts),counts=dict(zip(NAMES,map(int,(b>0).sum(axis=0)))),blob=base64.b64encode(zlib.compress(b.tobytes(),9)).decode('ascii'))
   report.append(dict(sector=id,group=g,vertices=len(pts),triangles=len(ix)//3,old_known=int(known.sum()),new_known=int((b.any(axis=1)&~known).sum()),fallback=int((~b.any(axis=1)).sum()),added_counts=dict(zip(NAMES,map(int,((b>0)&~known[:,None]).sum(axis=0))))))
  out[str(id)]=mm
 assert all(out[k]==old[k] for k in old if int(k) not in AOI)
 (O/'TomskT7UrbanRoadMasks.json').write_text(json.dumps(out,separators=(',',':')),encoding='utf8')
 rep=dict(sectors=sorted(AOI),pack_sha=w.sha(path),source_motor_edges={k:len(v) for k,v in src.items()},old_known=sum(x['old_known'] for x in report),new_known=sum(x['new_known'] for x in report),generic_fallback=sum(x['fallback'] for x in report),rows=report,policy='Old masks unchanged; unique tagged motor surface applied to previously untagged group 0 vertices. Unknown group 0/1 use neutral generic aggregate shader only; review/bridge groups untouched. No changed geometry or support.')
 (O/'road-material-report.json').write_text(json.dumps(rep,indent=2),encoding='utf8')
 print({k:v for k,v in rep.items() if k!='rows'})
if __name__=='__main__':main()

