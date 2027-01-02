"""All-city hydro/shoreline QA against packed actual meshes and runtime CSR.
No changed assets, no invented bathymetry. Outputs only city terrain build folder."""
import base64,zlib,json,math,collections,time
import numpy as np

import tomsk_t7_city_terrain_audit as ta
import shapely as S
import tomsk_t7_world_patch as w
from geometry_core import Surfaces,read_text,bytes_prop,ints,tris,FC,FR,FINE_ORIGIN,FINE,SEA,ORIGIN,TILE
O=ta.O
EC=42;ER=45;EXT=ORIGIN-TILE
def decode_b(s,k):return np.frombuffer(zlib.decompress(bytes_prop(s,k)),'<i4')
def check_index(a,name,st,off):
 xy=a[:,:,[0,2]]
 lo=np.floor((xy.min(axis=1)-FINE_ORIGIN-.10)/FINE).astype(np.int32);hi=np.floor((xy.max(axis=1)-FINE_ORIGIN+.10)/FINE).astype(np.int32);lo=np.maximum(lo,0);hi=np.minimum(hi,[FC-1,FR-1]);span=hi-lo
 ids=[];refs=[]
 for dz in range(max(0,int(span[:,1].max()))+1):
  for dx in range(max(0,int(span[:,0].max()))+1):
   k=np.flatnonzero((span[:,0]>=dx)&(span[:,1]>=dz))
   if len(k):ids.append((lo[k,1]+dz)*FC+lo[k,0]+dx);refs.append(k*3)
 ci=np.concatenate(ids);r=np.concatenate(refs);want=np.sort(ci.astype(np.int64)*(len(a)*3)+r)
 offsets=decode_b(st,name+'_offsets');stored=decode_b(st,name+'_refs')
 assert len(offsets)==FC*FR+1 and offsets[0]==0 and offsets[-1]==len(stored) and np.all(np.diff(offsets)>=0) and np.all(stored>=0) and np.all(stored<len(a)*3) and np.all(stored%3==0)
 have=np.sort(np.repeat(np.arange(FC*FR),np.diff(offsets)).astype(np.int64)*(len(a)*3)+stored)
 missing=np.setdiff1d(want,have);extra=np.setdiff1d(have,want);dup=len(have)-len(np.unique(have))
 # Check ext-cell ownership vs triangle centroid and max AABB overreach relative
 # to owner; collider radius is two 500m ext sectors.
 cells=np.floor((xy.mean(axis=1)-EXT)/TILE).astype(int);cells=np.clip(cells,[0,0],[EC-1,ER-1]);owners=np.repeat(np.arange(EC*ER),np.diff(off)//3)
 actualid=cells[:,1]*EC+cells[:,0];lo0=np.floor((xy.min(axis=1)-EXT)/TILE).astype(int);hi0=np.floor((xy.max(axis=1)-EXT)/TILE).astype(int)
 reach=np.maximum(abs(lo0-cells),abs(hi0-cells)).max(axis=1)
 return {'triangles':len(a),'runtime_references':len(stored),'expected_guarded_references':len(want),'missing_refs':len(missing),'extra_refs':len(extra),'duplicate_refs':dup,'centroid_owner_disagreements':int((owners!=actualid).sum()),'max_aabb_reach_tiles':int(reach.max()),'reach_gt_stream_radius2_triangles':int((reach>2).sum()),'max_candidates_per_bin':int(np.diff(offsets).max())}
def main():
 t0=time.time();s=Surfaces(use_t5_bridge=True);isl=read_text('TomskIsland.tres');st=read_text('TomskSurfaceIndex.tres')
 arrays={name:tris(isl,name+'_compressed') for name in ('coast','water','bank')}
 indices={name:check_index(a,name,st,ints(isl,name+'_offsets')) for name,a in arrays.items()};print('CSR',indices,flush=True)
 tri={};tree={}
 for name,a in arrays.items():
  q=a[:,:,[0,2]];good=abs(w.cross(q[:,1]-q[:,0],q[:,2]-q[:,0]))>1e-10
  tri[name]=S.polygons(q[good]);tree[name]=S.STRtree(tri[name]);indices[name]['degenerate_projection']=int((~good).sum())
 rows=[];issues=[];tot=collections.defaultdict(collections.Counter)
 for z in range(ER):
  for x in range(EC):
   id=z*EC+x;o=EXT+TILE*np.array([x,z]);b=S.box(o[0],o[1],o[0]+TILE,o[1]+TILE)
   expected={'coast':s.shore.intersection(b).difference(s.city).difference(s.wet),'water':s.wet.intersection(b),'bank':s.wet.intersection(b)}
   row={'ext_sector':id,'ext_xz':[x,z]}
   for name in ('coast','water','bank'):
    ii=tree[name].query(b,predicate='intersects')
    if len(ii):pp=S.intersection(tri[name][ii],b);uu=S.union_all(pp);pa=float(S.area(pp).sum())
    else:uu=S.GeometryCollection();pa=0.
    exp=expected[name];outside=uu.difference(exp);gap=exp.difference(uu) if name!='bank' else S.GeometryCollection()
    ov=max(0.,pa-uu.area);critgap=ta.interior_critical(gap);critoutside=ta.interior_critical(outside)
    row[name]={'expected_m2':float(exp.area),'actual_m2':float(uu.area),'gap_m2':float(gap.area),'outside_m2':float(outside.area),'overlap_m2':float(ov),'critical_gap_m2':float(critgap.area),'critical_outside_m2':float(critoutside.area)}
    for k,v in row[name].items():tot[name][k]+=v
    for kind,g,expected0 in [('hole',critgap,name=='coast'),('outside',critoutside,False)]:
     if g.area>.002:
      issues.extend(ta.representative_errors(id,name+'_'+kind,g,expected0,s,2));tot[name][kind+'_critical_tiles']+=1
    if ov>.01:tot[name]['overlap_tiles_gt_0_01m2']+=1
   rows.append(row)
  if z%5==0:print('hydro strip',z,'elapsed',round(time.time()-t0,1),flush=True)
 ta.save(O/'hydro-ext-sector-coverage.json',rows);ta.save(O/'hydro-coverage-cases.json',issues)
 # All bank/coast triangle centroids and vertex samples; water is not solid.
 ba=arrays['bank'];cc=ba.mean(axis=1);q=cc[:,[0,2]];wy=s.water.query(q,tolerance=1e-5);free=cc[:,1]-wy;wet=S.intersects_xy(s.wet,q[:,0],q[:,1]);d=S.distance(S.points(q),s.wet.boundary)
 norm=np.cross(ba[:,1]-ba[:,0],ba[:,2]-ba[:,0]);nl=np.linalg.norm(norm,axis=1);sl=np.degrees(np.arccos(np.clip(abs(norm[:,1])/np.maximum(nl,1e-30),0,1)));area=abs(norm[:,1])*.5
 bad=(~np.isfinite(wy))|(free<.02)|(~wet&(d>.002));order=np.flatnonzero(bad)
 bankcases=[{'kind':'bank_centroid','xz':q[k].tolist(),'solid_y':float(cc[k,1]),'water_y':float(wy[k]) if np.isfinite(wy[k]) else None,'distance_wet_boundary_m':float(d[k]),'wet':bool(wet[k]),'triangle':int(k),'slope_deg':float(sl[k])} for k in order]
 ta.save(O/'bank-height-cases.json',bankcases)
 # Coast outer/inner seam at unique emitted vertices in <=2mm source edge band.
 cv=np.unique(arrays['coast'].reshape(-1,3),axis=0);xy=cv[:,[0,2]];p=S.points(xy);outer=S.distance(p,s.shore.boundary)<.002;inner=S.distance(p,s.city.boundary)<.002
 outer_err=abs(cv[outer,1]-SEA);inner_err=abs(cv[inner,1]-s.grid(xy[inner]))
 # At true inland dry-water boundary, T3 bank top should agree with grid.
 bv=np.unique(ba.reshape(-1,3),axis=0);xyb=bv[:,[0,2]];pb=S.points(xyb);top=S.distance(pb,s.wet.boundary)<.002;inc=S.intersects_xy(s.city,xyb[:,0],xyb[:,1]);bank_ref=top&inc
 berr=abs(bv[bank_ref,1]-s.grid(xyb[bank_ref]))
 # Exposed bank slopes are diagnostic widths, not surveyed profiles.
 summary={'status':'all_hydro_faces_and_ext_sectors_checked','hashes':{'TomskIsland.tres':w.sha(w.DATA/'TomskIsland.tres'),'TomskSurfaceIndex.tres':w.sha(w.DATA/'TomskSurfaceIndex.tres')},'sectors':EC*ER,'runtime_CSR':indices,'projected_totals':{k:dict(v) for k,v in tot.items()},'critical_coverage_case_count':len(issues),'bank_centroids':{'count':len(ba),'water_query_missing':int((~np.isfinite(wy)).sum()),'freeboard_lt_2cm':int((free<.02).sum()),'underwater_gt_2cm':int((free<-.02).sum()),'outside_wet_mask_gt_2mm':int((~wet&(d>.002)).sum()),'distance_wet_edge_max_m':float(d.max()),'slope_deg':ta.stats(sl),'slope_gt45_area_m2':float(area[sl>45].sum()),'slope_gt60_area_m2':float(area[sl>60].sum()),'slope_gt75_area_m2':float(area[sl>75].sum()),'freeboard_m':ta.stats(free)},'seam_vertex_checks':{'coast_outer_ocean_y':ta.stats(outer_err),'coast_inner_grid_y':ta.stats(inner_err),'bank_top_dry_grid_y':ta.stats(berr)},'elapsed_s':time.time()-t0,'policy':'All baked hydro triangles inspected; protected T3 coast and bank geometry retained. Bank has intentional exposed support within wet polygon; no bathymetry or surveyed water level inferred. Width-qualified coverage excludes sub-4mm numerical slivers.'}
 ta.save(O/'hydro-summary.json',summary);print(json.dumps(summary,indent=2),flush=True)
if __name__=='__main__':main()


