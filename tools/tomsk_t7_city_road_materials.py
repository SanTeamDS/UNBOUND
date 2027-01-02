"""Whole-city evidence-based road surface masks. Never change geometry or physics.
Known source masks preserved, unknown values remain unclassified (generic shader)."""
import base64,zlib,gzip,json,collections
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t7_road_profiles as p
from tomsk_t7_walk_materials import TAGS,NAMES
O=w.ROOT/'build/tomsk_t7_city_materials'
def main():
 edges,tree,ids,_=p.read_sources();tags=json.load(gzip.open(w.ROOT/'build/tomsk_t5_prep/graph/source-way-tags.json.gz','rt',encoding='utf8'))
 old=json.loads((w.ROOT/'build/tomsk_t7_urban_road_next/TomskT7UrbanRoadMasks.json').read_text('utf8'))
 path=w.OUT.parent/'patch-district-opt/TomskT7Roads.t5r';rp=w.RoadPack(path)
 out={};records=[];src=collections.defaultdict(set);fallback_by_group=collections.Counter();known_by_group=collections.Counter();changed=0
 for id,d in enumerate(rp.desc):
  if not d[0]:continue
  o=w.ORIGIN+w.TILE*np.array([id%40,id//40]);bounds=w.box(o[0]-.05,o[1]-.05,o[0]+500.05,o[1]+500.05)
  pp=[[[] for _ in NAMES] for _ in range(2)]
  for h in tree.query(bounds,predicate='intersects'):
   e=edges[int(ids[h])];c=e['classification'];t=tags.get(str(e['way_id']),{});k=TAGS.get(t.get('surface'));g={'motor':0,'walk':1}.get(c['kind'])
   if k is None or g is None or c['structure']!='at_grade' or c['highway'] in ('steps','elevator'):continue
   if not c.get('motor_candidate_public' if g==0 else 'foot_candidate_public',False) or t.get('access') in ('private','no','customers'):continue
   pp[g][k].append(tree.geometries[h]);src[f'{g}_{NAMES[k]}'].add(e['id'])
  mm=dict(old.get(str(id),{}));row={'sector':id,'groups':[]}
  for g,(pts,ix) in enumerate(rp.mesh(id)[:2]):
   if not len(pts) or not len(ix):continue
   prev=mm.get(str(g));a=np.zeros((len(pts),6),dtype='uint8')
   if prev:
    assert prev['vertices']==len(pts),(id,g,prev['vertices'],len(pts))
    a[:]=np.frombuffer(zlib.decompress(base64.b64decode(prev['blob'])),dtype='uint8').reshape(-1,6)
   b=a.copy();known=a.any(axis=1)
   if any(pp[g]):
    unions=[w.S.union_all(q).buffer(.025) for q in pp[g]]
    hit=np.stack([w.S.intersects_xy(q,pts[:,0],pts[:,2]) for q in unions],axis=1);accept=(hit.sum(axis=1)==1)&~known
    b[accept]=255*hit[accept].astype('uint8')
   assert np.array_equal(a[known],b[known])
   mask=b.any(axis=1);fallback_by_group[g]+=int((~mask).sum());known_by_group[g]+=int(mask.sum());changed+=int((mask&~known).sum())
   if mask.any():mm[str(g)]=dict(vertices=len(pts),counts=dict(zip(NAMES,map(int,(b>0).sum(axis=0)))),blob=base64.b64encode(zlib.compress(b.tobytes(),9)).decode('ascii'))
   elif str(g) in mm:del mm[str(g)]
   row['groups'].append(dict(group=g,vertices=len(pts),triangles=len(ix)//3,old_known=int(known.sum()),new_known=int((mask&~known).sum()),fallback=int((~mask).sum()),counts=dict(zip(NAMES,map(int,(b>0).sum(axis=0))))))
  if mm:out[str(id)]=mm
  records.append(row)
  if id%100<2:print('mask sector',id,flush=True)
 for id,d in old.items():
  for g,m in d.items():
   if int(g)>=2:assert out[id][g]==m
 (O/'TomskT7CityRoadMasks.json').write_text(json.dumps(out,separators=(',',':')),encoding='utf8')
 rep=dict(road_sectors=len(records),material_mask_sectors=len(out),new_known_vertices=changed,known_vertices_by_group=dict(known_by_group),generic_vertices_by_group=dict(fallback_by_group),source_edges={k:len(v) for k,v in src.items()},road_pack_sha=w.sha(path),policy='Strict unique explicit highway surface, existing masks preserved; public at-grade source only. All unclassified group 0/1 visual generic with clear no-material-claim. Review and bridge groups untouched.',sectors=records)
 (O/'city-road-material-report.json').write_text(json.dumps(rep,indent=2),encoding='utf8');print({k:v for k,v in rep.items() if k!='sectors'})
if __name__=='__main__':main()

