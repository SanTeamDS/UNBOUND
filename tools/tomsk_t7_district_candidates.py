"""T7 batch of all 20 prioritized public motor edges. Guarded local track smoothing.
Dry actual T6 terrain only; protect mapped buildings/other roads, original nodes,
sector boundaries and already validated pilot sectors. No surveyed-height claims.
"""
from pathlib import Path
import json,collections,argparse
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t7_road_profiles as p
import tomsk_t7_basanda_local as local
import tomsk_t7_adaptive_mesh as a
from scipy.ndimage import gaussian_filter1d,distance_transform_edt
OUT=w.OUT.parent/'district-candidates'
PRIOR={872,1459}

def contiguous(mask):
 return np.flatnonzero(np.diff(np.r_[False,mask,False])).reshape(-1,2)

def edge_grid(e):
 xy=np.array(e['geometry_xz']);keep=np.r_[True,np.linalg.norm(np.diff(xy,axis=0),axis=1)>1e-6];xy=xy[keep];old=np.r_[0,np.cumsum(np.linalg.norm(np.diff(xy,axis=0),axis=1))];L=float(old[-1]);ss=np.linspace(0,L,int(np.ceil(L/.5))+1);q=np.c_[np.interp(ss,old,xy[:,0]),np.interp(ss,old,xy[:,1])];t=np.gradient(q,axis=0);n=np.c_[-t[:,1],t[:,0]]/np.linalg.norm(t,axis=1)[:,None];width=float(e['classification']['width_candidate_m'] or 4.);core=np.full(len(ss),width/2+1);lat=(core[:,None]+8)*np.linspace(-1,1,65)[None,:];grid=q[:,None,:]+n[:,None,:]*lat[:,:,None];return ss,q,n,core,lat,grid

def smooth_tracks(base,ds):
 n=int(np.ceil(15/ds));k=np.arange(1,n+1)[:,None]*ds
 left=(base[3]-base[0])/(3*ds);right=(base[-1]-base[-4])/(3*ds)
 padded=np.concatenate([base[0]-k[::-1]*left,base,base[-1]+k*right])
 return gaussian_filter1d(padded,5/ds,axis=0,mode='nearest')[n:-n]

def clearance_field(q,edge,roadtree,roadids,buildtree):
 # Local 0.75m geometric exclusion + 3m C2 transition. A centreline
 # intersection is protected over the whole cross-section; nearby parallel
 # sidewalks are protected pointwise instead of disabling the whole street.
 pts=w.S.points(q.reshape(-1,2));limit=3.75;dist=np.full(len(pts),limit)
 for tree,ids in [(roadtree,roadids),(buildtree,None)]:
  hit=tree.query(pts,predicate='dwithin',distance=limit)
  if len(hit[0]):
   if ids is not None:hit=hit[:,ids[hit[1]]!=edge]
   if len(hit[0]):np.minimum.at(dist,hit[0],w.S.distance(pts[hit[0]],tree.geometries[hit[1]]))
 dist=dist.reshape(q.shape[:2]);return dist,local.smooth5((dist-.75)/3)

def main():
 global OUT
 parser=argparse.ArgumentParser();parser.add_argument('--adaptive-clearance',action='store_true');parser.add_argument('--guarded-scale',action='store_true');args=parser.parse_args()
 if args.adaptive_clearance:OUT=OUT.parent/'district-candidates-adaptive'
 if args.guarded_scale:assert args.adaptive_clearance;OUT=OUT.parent/'district-candidates-guarded'
 assert not OUT.exists();OUT.mkdir(parents=True)
 flags=json.loads((w.ROOT/'build/tomsk_t6_roads_water/grade-extremes.json').read_text('utf8'));priority=[r for r in flags if r['class_motor_public'] and r['highway'] in {'primary','secondary_link','tertiary'}];assert len(priority)==20
 edges,roadtree,roadids,buildtree=p.read_sources();surface=w.Surfaces(use_t5_bridge=True);reports=[];accepted=[]
 for r in sorted(priority,key=lambda x:x['edge']):
  edge=int(r['edge']);e=edges[edge];name=r['tags'].get('name') or '(без названия)';ss,xy,n,core,lat,q=edge_grid(e);ds=ss[1]-ss[0];L=ss[-1]
  record=dict(edge=edge,name=name,highway=r['highway'],length_m=float(L),original_flags=r['state_flags'],centerline_xz=xy[::max(1,round(10/ds))].tolist()+[xy[-1].tolist()],segments=[])
  if e['classification']['structure']!='at_grade' or e['conflicts']['centerline_wet_m']>0:
   record['status']='protected_structure_or_wet';reports.append(record);continue
  # All lateral nodes must lie in the same full dry sector; exclude previously
  # validated sectors. Do not silently overwrite the two-road prototype.
  ids=w.cell_ids(w.cell_coords(q.reshape(-1,2))).reshape(lat.shape);cell=ids[:,32];same=np.all(ids==cell[:,None],axis=1);regular=(surface.flags[cell]==1)&(surface.modified[cell]==0);prior=np.isin(cell,list(PRIOR));
  # Protect intersecting sources; use centre radius plus 2 m conservatism.
  # The same edge is the only own road; adjacent edges remain untouched.
  blocked,mi,_=p.geometry_mask(surface,xy,n,(core-1)*2,{edge},roadtree,roadids,buildtree)
  vals=surface.sample(q.reshape(-1,2));base=vals['solid_y'].reshape(lat.shape);dry=(np.isfinite(base)&(vals['solid_kind'].reshape(lat.shape)==0)&~np.isfinite(vals['water_y'].reshape(lat.shape))).all(axis=1)
  if args.adaptive_clearance:
   dist,local_clearance=clearance_field(q,edge,roadtree,roadids,buildtree)
   center_forbidden=dist[:,32]<1.75
   junction_taper=local.smooth5(distance_transform_edt(~center_forbidden,sampling=ds)/8) if center_forbidden.any() else np.ones(len(ss))
   blocked=center_forbidden
  else:local_clearance=np.ones(lat.shape);junction_taper=np.ones(len(ss))
  safe=~blocked&same&regular&~prior&dry;safe[0]=safe[-1]=False
  record.update(safe_rows=int(safe.sum()),rows=len(safe),mask=mi,protected_sector_rows=int(prior.sum()),sector_boundary_rows=int((~same).sum()),unsafe_surface_rows=int((~dry|~regular).sum()),safe_length_m=float(np.sum(safe)*ds))
  # Split disjoint safe runs at sector changes too. End rows use zero delta.
  for lo,hi in contiguous(safe):
   cuts=np.r_[lo,np.flatnonzero(np.diff(cell[lo:hi])!=0)+lo+1,hi]
   for start,end in zip(cuts[:-1],cuts[1:]):
    length=float(ss[end-1]-ss[start]);segment=dict(sector=int(cell[start]),start_m=float(ss[start]),end_m=float(ss[end-1]),length_m=length)
    if length<22:segment['status']='too_short_for_safe_taper';record['segments'].append(segment);continue
    sl=slice(start,end);s=ss[sl];b=base[sl];qq=q[sl];ll=lat[sl];cc=core[sl];
    target=smooth_tracks(b,ds);long=local.smooth5(np.minimum(s-s[0],s[-1]-s)/8);lateral=1-local.smooth5((abs(ll)-cc[:,None])/8);d=np.clip(target-b,-.18,.18)*long[:,None]*lateral*local_clearance[sl]*junction_taper[sl,None]
    base_delta=d.copy();alpha=1.0
    for alpha in ((1.0,.75,.5,.25) if args.guarded_scale else (1.0,)):
     d=base_delta*alpha;grade=p.grade_comparison(b[:,32],b[:,32]+d[:,32],ds);cross_increase=float(np.max(abs(np.diff(b+d,axis=1)/np.diff(ll,axis=1))-abs(np.diff(b,axis=1)/np.diff(ll,axis=1))))*100
     if np.max(abs(d))>=.002 and p.passes(grade) and cross_increase<=5:break
    segment.update(max_delta_m=float(np.max(abs(d))),grade=grade,cross_grade_increase_pp=cross_increase,scale=alpha)
    if np.max(abs(d))<.002 or not p.passes(grade) or cross_increase>5:segment['status']='rejected_grade_or_negligible';record['segments'].append(segment);continue
    try:
     tri=a.triangles(qq,d);polys=w.S.polygons(tri[:,:,[0,2]]);union=w.S.union_all(polys);overlap=w.S.area(polys).sum()-union.area;assert overlap<1e-6
     road_hits=roadtree.query(union,predicate='intersects');other=road_hits[roadids[road_hits]!=edge];building_hits=buildtree.query(union,predicate='intersects');assert not len(other) and not len(building_hits)
     assert np.unique(w.cell_ids(w.cell_coords(tri[:,:,[0,2]].reshape(-1,2)))).tolist()==[int(cell[start])]
     assert not any(union.intersection(old_union).area>1e-7 for _,old_union in accepted)
    except (ValueError,AssertionError):segment['status']='rejected_overlap_or_fold';record['segments'].append(segment);continue
    key=f'edge-{edge}-s{start}-sector-{int(cell[start])}';np.savez_compressed(OUT/(key+'.npz'),s=s,xz=qq,base=b,delta=d,lat=ll,core=cc,center_xz=xy[sl]);segment.update(status='candidate_geometry_pass',key=key,dense_triangles=len(tri));accepted.append((key,union));record['segments'].append(segment)
  record['status']='candidate_geometry_pass' if any(z['status']=='candidate_geometry_pass' for z in record['segments']) else ('previous_pilot_sector_protected' if prior.any() else 'no_safe_candidate')
  reports.append(record);print('EDGE',edge,name,record['status'],'safe m',round(record['safe_length_m'],1),'accepted',[(z.get('key'),round(z['length_m'],1)) for z in record['segments'] if z['status']=='candidate_geometry_pass'],flush=True)
 result=dict(status='candidate_geometry_only',adaptive_clearance=args.adaptive_clearance,guarded_scale=args.guarded_scale,priority_edges=len(priority),candidate_edges=sum(r['status']=='candidate_geometry_pass' for r in reports),candidate_segments=len(accepted),candidate_length_m=sum(z['length_m'] for r in reports for z in r['segments'] if z['status']=='candidate_geometry_pass'),reports=reports)
 (OUT/'report.json').write_text(json.dumps(result,ensure_ascii=False,indent=2),encoding='utf8');print('SUMMARY',{k:v for k,v in result.items() if k!='reports'})
if __name__=='__main__':main()
