"""All-city projected terrain/hydro geometry audit, read-only baseline.
Checks every sector and all baked faces. No inferred DEM corrections.
Outputs exclusively build/tomsk_t7_city_terrain."""
import base64,zlib,json,gzip,math,sys,collections,time
from pathlib import Path
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t7_verify_district as vd
from geometry_core import Surfaces,MeshHeightIndex,read_text,ints,coords,tris
import shapely as S
O=w.ROOT/'build/tomsk_t7_city_terrain';O.mkdir(exist_ok=True)
T=w.OUT.parent/'patch-district-opt'
PREC=.002
def read(p):return json.loads(Path(p).read_text('utf8'))
def save(p,d):Path(p).write_text(json.dumps(d,ensure_ascii=True,separators=(',',':'),allow_nan=False),encoding='utf8')
def box_for(s,id):
 x,z=id%40,id//40
 return S.box(s.gx[x*32],s.gz[z*32],s.gx[(x+1)*32],s.gz[(z+1)*32])
def geom(a):
 if not len(a):return S.GeometryCollection(),0.,0
 q=a[:,:,[0,2]].astype(float);det=w.cross(q[:,1]-q[:,0],q[:,2]-q[:,0]);ok=abs(det)>1e-10
 pp=S.polygons(q[ok]);return S.union_all(pp),float(np.abs(det[ok]).sum()/2),int((~ok).sum())
def dry_owner_meshes(s):
 bd=read_text('TomskBoundarySmooth.tres');isl=read_text('TomskIsland.tres')
 old=tris(bd,'compressed');oo=ints(bd,'offsets')//3;dry=tris(isl,'dry_compressed');do=ints(isl,'dry_offsets')//3
 ret={}
 for i in np.flatnonzero(s.flags==2):
  id=int(i)
  if id in s.bridge_sectors:ret[id]=s.bridge_sectors[id]
  else:
   a,off=(dry,do) if s.modified[id]!=0 else (old,oo)
   ret[id]=a[off[id]:off[id+1]]
 return ret
def stats(v):
 v=np.asarray(v,float);v=v[np.isfinite(v)]
 return {'n':len(v),'p50':float(np.median(v)) if len(v) else None,'p95':float(np.percentile(v,95)) if len(v) else None,'p99':float(np.percentile(v,99)) if len(v) else None,'max':float(v.max()) if len(v) else None}
def poly_parts(g):
 if g.is_empty:return
 if g.geom_type=='Polygon':yield g
 elif hasattr(g,'geoms'):
  for x in g.geoms:yield from poly_parts(x)
def interior_critical(g):
 if g.is_empty:return g
 # Width-based issue filter ignores sub-millimetre projected float slivers.
 return S.union_all([p for p in poly_parts(g) if p.area>.002 and not p.buffer(-PREC).is_empty])
def representative_errors(id,kind,g,expected,s,limit=4):
 arr=[]
 for p in sorted(poly_parts(g),key=lambda q:q.area,reverse=True)[:limit]:
  # Representative point within width-qualified interior, not numerical edge.
  core=p.buffer(-PREC);r=(core if not core.is_empty else p).representative_point();q=np.array([[r.x,r.y]])
  zz=s.sample(q);arr.append({'sector':id,'kind':kind,'xz':[r.x,r.y],'area_m2':float(p.area),'expected_solid':expected,'grid_y':float(s.grid(q)[0]),'solid_y':float(zz['solid_y'][0]) if np.isfinite(zz['solid_y'][0]) else None,'wet':bool(zz['wet'][0]),'ocean':bool(zz['ocean'][0])})
 return arr
def direct_height(a,q,tol=.00005):
 if not len(a):return np.full(len(q),np.nan)
 xy=a[:,:,[0,2]];u=xy[:,1]-xy[:,0];v=xy[:,2]-xy[:,0];det=w.cross(u,v);ok=abs(det)>1e-10
 a=a[ok];xy=xy[ok];u=u[ok];v=v[ok];det=det[ok];out=np.full(len(q),np.nan)
 for k in range(0,len(q),16):
  pts=q[k:k+16];r=pts[:,None,:]-xy[None,:,0,:]
  x=(r[:,:,0]*v[:,1]-r[:,:,1]*v[:,0])/det;z=(u[:,0]*r[:,:,1]-u[:,1]*r[:,:,0])/det
  hit=(x>=-tol)&(z>=-tol)&(x+z<=1+tol)
  y=a[:,0,1]+x*(a[:,1,1]-a[:,0,1])+z*(a[:,2,1]-a[:,0,1])
  h=np.max(np.where(hit,y,-np.inf),axis=1);h[~np.isfinite(h)]=np.nan;out[k:k+len(pts)]=h
 return out
def main():
 t0=time.time();s=Surfaces(use_t5_bridge=True);owners=dry_owner_meshes(s)
 # Use actual runtime district-opt blobs; compare source-stage hash.
 rt=w.ROOT/'build/tomsk_t7_patch_world/project/game/world/tomsk'
 pfile=rt/'TomskT7TerrainDistrictOpt.json';vfile=rt/'TomskT7TerrainDistrictOptVisual.json'
 assert w.sha(pfile)==w.sha(T/'TomskT7Terrain.json') and w.sha(vfile)==w.sha(T/'TomskT7TerrainVisual.json')
 phy={int(k):vd.decode(v) for k,v in read(pfile).items()};vis={int(k):vd.decode(v) for k,v in read(vfile).items()}
 assert set(phy)==set(vis) and all(s.flags[i]==1 and i not in s.bridge_sectors for i in phy)
 # Dry coverage against exact resource polygons, not arbitrary map extent.
 rows=[];cases=[];tile_probes=[];tot=collections.Counter()
 for id in range(1720):
  if id%100==0:print('dry sector',id,'elapsed',round(time.time()-t0,1),flush=True)
  b=box_for(s,id);expected=s.city.intersection(b).difference(s.wet);flag=int(s.flags[id]);bridge=id in s.bridge_sectors
  if flag==1:u=b;sumarea=b.area;deg=0;ntri=2048
  elif flag==2:u,sumarea,deg=geom(owners[id]);ntri=len(owners[id])
  else:u=S.GeometryCollection();sumarea=0.;deg=0;ntri=0
  gap=expected.difference(u);outside=u.difference(expected);intersect_overlap=max(0.,sumarea-u.area)
  critical_gap=interior_critical(gap);critical_out=interior_critical(outside)
  row={'sector':id,'flag':flag,'bridge':bridge,'expected_m2':float(expected.area),'projected_m2':float(u.area),'hole_m2':float(gap.area),'outside_m2':float(outside.area),'overlap_m2':float(intersect_overlap),'critical_hole_m2':float(critical_gap.area),'critical_outside_m2':float(critical_out.area),'triangles':ntri,'degenerate_projection':deg}
  if id in phy:
   v={}
   for tag,a in [('physical',phy[id]),('visual',vis[id])]:
    pu,pa,pdeg=geom(a);v[tag]={'triangles':len(a),'gap_m2':float(b.difference(pu).area),'outside_m2':float(pu.difference(b).area),'overlap_m2':max(0.,pa-pu.area),'degenerate_projection':pdeg}
    v[tag]['critical_gap_m2']=float(interior_critical(b.difference(pu)).area);v[tag]['critical_outside_m2']=float(interior_critical(pu.difference(b)).area)
    if max(v[tag]['critical_gap_m2'],v[tag]['critical_outside_m2'],v[tag]['overlap_m2'])>.1:print('T7 projected issue',id,tag,v[tag],flush=True)
   row['T7']=v
  rows.append(row)
  if not bridge:
   for name,g,ex in [('dry_hole_gt_2mm',critical_gap,True),('dry_outside_gt_2mm',critical_out,False)]:
    if g.area>.002:cases.extend(representative_errors(id,name,g,ex,s))
  if expected.area>1e-5 and not expected.is_empty:
   pos=expected.representative_point();pt=[pos.x,pos.y];kind='T7' if id in phy else 'T6'
   zz=s.sample([pt]);h=float(zz['solid_y'][0]) if np.isfinite(zz['solid_y'][0]) else None
   if id in phy:
    hh=direct_height(phy[id],np.array([pt]))[0]
    h=float(hh) if np.isfinite(hh) else None
   tile_probes.append({'sector':id,'xz':pt,'expected_solid_y':h,'kind':kind,'dry_domain_area':float(expected.area)})
  if flag==0 and expected.area>.01:tot['empty_city_tile']+=1
  if not bridge:tot['critical_dry_hole_tiles']+=int(critical_gap.area>.002);tot['critical_dry_outside_tiles']+=int(critical_out.area>.002)
  if intersect_overlap>.01 and not bridge:tot['dry_overlap_tiles_gt_0_01m2']+=1
  tot['dry_total_expected_m2']+=expected.area;tot['dry_hole_m2']+=gap.area;tot['dry_outside_m2']+=outside.area;tot['dry_overlap_m2']+=intersect_overlap
  if bridge:tot['bridge_tiles']+=1
 save(O/'dry-sectors.json',rows);save(O/'dry-coverage-cases.json',cases);save(O/'city-tile-fixture.json',{'probes':tile_probes})
 print('dry complete',dict(tot),flush=True)
 # Every internal shared 500m edge, 33 equally spaced positions, exact left/right
 # owner surfaces rather than combined height max. Distinguish dry expected
 # seams and ambiguous close-to-water/coast geometry.
 seam=[];seam_cases=[];pairs=0;both=[];t7both=[];counts=collections.Counter()
 def get(id,q,mode):
  if mode=='T7' and id in phy:return direct_height(phy[id],q)
  if s.flags[id]==1:return s.grid(q)
  if id in owners:return direct_height(owners[id],q)
  return np.full(len(q),np.nan)
 for z in range(43):
  for x in range(40):
   id=z*40+x
   for direction,other in [('E',id+1),('S',id+40)]:
    if (direction=='E' and x==39) or (direction=='S' and z==42):continue
    pairs+=1
    if direction=='E':q=np.c_[np.full(33,s.gx[(x+1)*32]),np.linspace(s.gz[z*32],s.gz[(z+1)*32],33)]
    else:q=np.c_[np.linspace(s.gx[x*32],s.gx[(x+1)*32],33),np.full(33,s.gz[(z+1)*32])]
    # Exclude <2cm edge uncertainty relative to wet/boundary; corners counted.
    mask=S.contains_xy(s.city,q[:,0],q[:,1])&~S.intersects_xy(s.wet,q[:,0],q[:,1]);d=S.distance(S.points(q),s.wet.boundary);dc=S.distance(S.points(q),s.city.boundary)
    mask&=(d>.02)&(dc>.02)
    if not mask.any():continue
    qa=q[mask]
    # Snap seam to actual float32 emitted coordinate; both owners share it.
    qa=qa.astype('<f4').astype(float)
    one=get(id,qa,'T6');two=get(other,qa,'T6')
    for mode in ('T6','T7') if id in phy or other in phy else ('T6',):
     a,b=(one,two) if mode=='T6' else (get(id,qa,'T7'),get(other,qa,'T7'))
     finite=np.isfinite(a)&np.isfinite(b);err=abs(a-b)
     counts[mode+'_expected_seam_points']+=len(qa);counts[mode+'_missing_one_side']+=int((~finite).sum());counts[mode+'_height_jump_gt_1cm']+=int((err>.01).sum())
     vals=err[finite].tolist();(both if mode=='T6' else t7both).extend(vals)
     row={'a':id,'b':other,'direction':direction,'mode':mode,'n':len(qa),'finite_both':int(finite.sum()),'missing':int((~finite).sum()),'max_delta_m':max(vals,default=None)}
     seam.append(row)
     bad=np.flatnonzero((~finite)|(err>.01))
     for i in bad:seam_cases.append(dict(row,xz=qa[i].tolist(),left_y=float(a[i]) if np.isfinite(a[i]) else None,right_y=float(b[i]) if np.isfinite(b[i]) else None,bridge=id in s.bridge_sectors or other in s.bridge_sectors))
 save(O/'seam-sectors.json',seam);save(O/'seam-cases.json',seam_cases)
 print('seams complete',dict(counts),flush=True)
 # T7 physical/visual height query at all triangle centroids and all original
 # grid nodes inside patched owners. Independent exact affine interpolation.
 patch_checks=[];allpatch=[]
 for id in sorted(phy):
  vals=[]
  a=phy[id];b=vis[id];ia=MeshHeightIndex(a);ib=MeshHeightIndex(b)
  for tag,arr in [('physics_centers',a),('visual_centers',b)]:
   cc=arr.mean(axis=1);q=cc[:,[0,2]];p=ia.query(q,tolerance=1e-5);v=ib.query(q,tolerance=1e-5);hh=abs(p-v);pv=abs(p-s.grid(q))
   vals.append({'set':tag,'count':len(q),'missing_physical':int((~np.isfinite(p)).sum()),'missing_visual':int((~np.isfinite(v)).sum()),'physical_vs_visual_m':stats(hh),'physical_vs_base_m':stats(pv)})
   if len(hh):
    ibad=np.argsort(np.nan_to_num(hh,nan=1e9))[-8:]
    for k in ibad:allpatch.append({'sector':id,'sample_type':tag,'xz':q[k].tolist(),'expected_physical_y':float(p[k]) if np.isfinite(p[k]) else None,'visual_y':float(v[k]) if np.isfinite(v[k]) else None})
  patch_checks.append({'sector':id,'sets':vals})
 save(O/'t7-surface-checks.json',patch_checks);save(O/'t7-surface-fixture.json',{'probes':allpatch})
 summary={'status':'geometry_audit_not_new_height_survey','elapsed_s':time.time()-t0,'hashes':s.hashes,'T7_physical_sha':w.sha(pfile),'T7_visual_sha':w.sha(vfile),'flags':{str(k):int((s.flags==k).sum()) for k in range(3)},'protected_bridge_sectors':sorted(s.bridge_sectors),'T7_patch_sectors':sorted(phy),'dry_totals':dict(tot),'dry_width_qualified_cases':len(cases),'tile_probe_count':len(tile_probes),'seam_pairs_total':pairs,'seam_counts':dict(counts),'T6_exact_seam_error_m':stats(both),'T7_exact_seam_error_m':stats(t7both),'T7':patch_checks,'policy':'Projected exact all-city dry geometry vs resource domain. Critical holes exclude slivers narrower than 4mm. T7 is isolated and restricted to seven full sectors; no inferred terrain correction.'}
 save(O/'city-terrain-summary.json',summary);print(json.dumps(summary,indent=2),flush=True)
if __name__=='__main__':main()


