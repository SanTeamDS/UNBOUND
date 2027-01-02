"""Offline prototype for explicitly mapped wood walk surfaces; no runtime installation.
Only existing T7 mesh vertices and source road footprints; no collision or replacement."""
import collections,json,gzip,base64,zlib,hashlib
import numpy as np
from PIL import Image
import tomsk_t7_world_patch as w
import tomsk_t7_road_profiles as p
O=w.ROOT/'build/tomsk_t7_stairs_next';ST=w.OUT.parent/'patch-district-opt'
def main():
 edges,tree,ids,build=p.read_sources();r=w.RoadPack(ST/'TomskT7Roads.t5r');old=json.loads((w.ROOT/'build/tomsk_t7_pedestrian/walk-materials.json').read_text('utf8')); data={};rows=[]
 for eid in [54681,54682,54683,48036]:
  e=edges[eid];c=e['classification'];f=e['conflicts'];rec=dict(id=eid,way=e['way_id'],length_m=e['length_m'],flags=e['flags']);rows.append(rec)
  if e['flags'] or f['footprint_building_m2_sum']>.1 or f['footprint_wet_m2_sum']>0:rec['status']='excluded_flags_or_overlap';continue
  # The only eligible tagged wood path has no building/water/terrain flags.
  assert eid==54683
  k=np.where(ids==eid)[0];assert len(k)==1
  target=tree.geometries[k[0]]
  conflicts=tree.query(target,predicate='intersects');other=conflicts[ids[conflicts]!=eid]
  excluded=w.S.union_all(tree.geometries[other]).buffer(.02) if len(other) else w.S.GeometryCollection()
  bh=build.query(target,predicate='intersects')
  if len(bh):excluded=excluded.union(w.S.union_all(build.geometries[bh]).buffer(.02))
  clean=target.difference(excluded);rec['candidate_m2']=clean.area
  xmin,zmin,xmax,zmax=target.bounds;cc=w.cell_coords([[xmin,zmin],[xmax,zmax]])
  for x in range(cc[0,0],cc[1,0]+1):
   for z in range(cc[0,1],cc[1,1]+1):
    id=int(z*40+x);groups=r.mesh(id)
    for group in (1,2):
     pts,ix=groups[group]
     if not len(ix):continue
     xy=pts[:,[0,2]]
     bb=(xy[:,0]>=xmin-.001)&(xy[:,0]<=xmax+.001)&(xy[:,1]>=zmin-.001)&(xy[:,1]<=zmax+.001);hit=np.zeros(len(pts),bool);hit[bb]=w.S.intersects_xy(clean,xy[bb,0],xy[bb,1]);ix=ix.reshape(-1,3)
     cand=hit[ix].all(axis=1)
     if not cand.any():continue
     # Restrict every triangle touching a painted vertex to exclusive wood footprint, no leaking to other material or road.
     poly=w.S.polygons(xy[ix[cand]])
     valid=np.zeros(len(ix),bool);valid[np.flatnonzero(cand)]=w.S.covered_by(poly,clean)
     any_invalid=np.unique(ix[~valid])
     safe=hit.copy();safe[any_invalid]=False
     if str(id) in old and str(group) in old[str(id)]:
      ol=old[str(id)][str(group)];assert ol['vertices']==len(pts)
      colors=np.frombuffer(zlib.decompress(base64.b64decode(ol['blob'])),dtype='uint8').reshape(-1,6)
      safe &= ~colors.any(axis=1)
     impacted=safe[ix].any(axis=1);assert not np.any(impacted&~valid)
     if not safe.any():continue
     v=(safe.astype('uint8')*255)
     data.setdefault(str(id),{})[str(group)]=dict(vertices=len(pts),mask_format='separate_u8_attribute',painted_vertices=int(safe.sum()),blob=base64.b64encode(zlib.compress(v.tobytes(),9)).decode('ascii'),affected_triangles=int(impacted.sum()),max_alpha=255,painted_xz=xy[safe].tolist())
     rec.setdefault('groups',[]).append(dict(sector=id,group=group,painted_vertices=int(safe.sum()),triangles=int(impacted.sum()),triangle_coverage_m2=float(w.S.area(w.S.polygons(xy[ix[impacted]])).sum())))
  rec['status']='prototype_ready' if rec.get('groups') else 'excluded_no_exclusive_interior_vertices'
 # Seeded original procedural wood material, not measured coloration or board orientation.
 n=256;rng=np.random.default_rng(4118);xx,yy=np.meshgrid(np.arange(n),np.arange(n))
 row_phase=2*np.pi*yy/n;grain=np.sin(2*np.pi*xx/n*8+.6*np.sin(row_phase*2)+.4*np.sin(row_phase*7));fine=rng.normal(0,1,(n,n));seams=np.exp(-np.minimum(yy%32,32-yy%32)**2/1.2);delta=3*grain+1.6*fine-15*seams
 colors=np.clip(np.array([122,101,77])[None,None,:]+delta[:,:,None],0,255).astype('uint8');Image.fromarray(colors,'RGB').save(O/'wood-procedural.png')
 (O/'wood-mask.json').write_text(json.dumps(data,separators=(',',':')),encoding='utf8')
 rep=dict(records=rows,sectors=len(data),painted_vertices=sum(v['painted_vertices'] for a in data.values() for v in a.values()),triangles=sum(v['affected_triangles'] for a in data.values() for v in a.values()),source_pack_sha256=w.sha(ST/'TomskT7Roads.t5r'),geometry_unchanged=True,existing_masks_unchanged=True,policy='No installation. Separate optional one-channel mask; reject ambiguous triangles, tagged or protected other surfaces, never duplicate geometry. Original wood texture is generic visual material, not actual color or orientation.')
 (O/'wood-prototype-report.json').write_text(json.dumps(rep,indent=2),encoding='utf8');print(json.dumps(rep,indent=2))
if __name__=='__main__':main()

