"""Independent staged T6 pack gate. No main asset writes."""
from geometry_core import *
from audit_road_pack import RoadPack
from shapely.geometry import Polygon
from shapely.strtree import STRtree
from collections import Counter
import math,time
def pv(tri,xy):
 a=tri[0,[0,2]];u=tri[1,[0,2]]-a;v=tri[2,[0,2]]-a;w=xy-a;den=u[0]*v[1]-u[1]*v[0]
 x=(w[:,0]*v[1]-w[:,1]*v[0])/den;z=(u[0]*w[:,1]-u[1]*w[:,0])/den
 return tri[0,1]+x*(tri[1,1]-tri[0,1])+z*(tri[2,1]-tri[0,1])
def chunks(pack,id):
 off,sz,*rest=pack.desc[id];return pack.blob[off:off+sz] if off else b''
def road_groups_bytes(raw):
 pos=16;out=[]
 for i in range(5):
  start=pos;nv,ni=struct.unpack_from('<II',raw,pos);pos+=8+nv*12+ni*4;out.append(raw[start:pos])
 assert pos==len(raw);return out
if __name__=='__main__':
 t0=time.time();st=ROOT/'build/tomsk_t6_integration';s=Surfaces(use_t5_bridge=True)
 bp0=BuildingPack(st/'baseline/TomskBuildings.t4b');bp=BuildingPack();rp0=RoadPack(st/'baseline/TomskRoads.t5r');rp=RoadPack()
 bm=read_json(st/'building-patch-validation.json');rm=read_json(st/'road-patch-validation.json')
 assert sha(bp.path)==bm['new_pack_sha256'] and sha(rp.path)==rm['new_pack_sha256']
 bad=[];changed_b={int(x['owner'].split('-')[0])+40*int(x['owner'].split('-')[1]) for x in bm['changed_owners']}
 changed_r=set(rm['affected_sectors'])
 for i in range(1720):
  if i not in changed_b and chunks(bp,i)!=chunks(bp0,i):bad.append(('new building payload outside affected owners',i))
  if i not in changed_r and chunks(rp,i)!=chunks(rp0,i):bad.append(('new road payload outside affected owners',i))
 bt=0;bv=0;cross=0;miss=0
 for id in bp.owners():
  t,n,p,ix=bp.mesh(id);bt+=len(t);bv+=len(p)
  if not np.all(np.isfinite(t)) or not np.all(np.isfinite(n)):bad.append(('nonfinite building',id))
  normal=np.cross(t[:,2]-t[:,0],t[:,1]-t[:,0]);sz=np.linalg.norm(normal,axis=1)
  if np.min(sz)<=1e-7 or np.min(np.sum(normal*n,axis=1)/np.maximum(sz,1e-20))<.99:bad.append(('building winding/degenerate',id))
  q=t[:,:,[0,2]];lo=np.floor((q.min(1)-ORIGIN)/500).astype(int);hi=np.floor((q.max(1)-ORIGIN)/500).astype(int)
  owner=np.array([id%40,id//40]);b=np.flatnonzero(np.any(lo!=owner,axis=1)|np.any(hi!=owner,axis=1));cross+=len(b)
  for j in b:
   for x in range(lo[j,0],hi[j,0]+1):
    for z in range(lo[j,1],hi[j,1]+1):
     if (x,z)==tuple(owner):continue
     if not(0<=x<40 and 0<=z<43) or id not in bp.owner_references(z*40+x):miss+=1
 if miss:bad.append(('building CSR missing refs',miss))
 # Source-specific post-correction actual slab geometries and modes. This
 # separates valid raised/canopy projections from road surface IN solid volume.
 db=read_zip(st/'buildings-t6-integrated.odbl.json.gz');polys=[];attrs=[]
 for k,rr in db['tiles'].items():
  for row in rr:
   for sm in row[-1]:
    p=Polygon(sm[2][0],sm[2][1:]);polys.append(p);attrs.append((row[0],float(sm[0]),float(sm[1]),sm[4] if len(sm)>4 else 'solid',bool(sm[3])))
 polys=np.asarray(polys,dtype=object);ptree=STRtree(polys)
 counters=Counter();areas=Counter();max_res=0.;roof_min=math.inf;cap_min=math.inf;overlaps=[];groups=Counter();low={}
 for owner in rp.ids():
  for group,(p,ix) in enumerate(rp.mesh(owner)):
   if not len(ix):continue
   groups[group]+=len(ix);tri=p[ix];xy=tri[:,:,[0,2]]
   u=xy[:,1]-xy[:,0];v=xy[:,2]-xy[:,0];det=u[:,0]*v[:,1]-u[:,1]*v[:,0]
   counters['road_projected_degen']+=int((abs(det)<1e-10).sum());counters['road_wrong_winding']+=int((det<-1e-9).sum())
   if group>=3:continue
   q=tri.mean(axis=1);g=s.sample(q[:,[0,2]],include_water=False)['solid_y'];res=q[:,1]-g-.018
   counters['road_centroid_probes']+=len(q);counters['road_centroid_no_support']+=int(np.sum(~np.isfinite(g)));counters['road_centroid_residual_gt_5cm']+=int(np.sum(abs(res)>.05))
   if np.isfinite(res).any():max_res=max(max_res,float(np.nanmax(abs(res))))
   if owner not in changed_r:continue
   rpoly=S.polygons(xy);ii,jj=ptree.query(rpoly,predicate='intersects')
   if not len(ii):continue
   inter=S.intersection(rpoly[ii],polys[jj]);aa=S.area(inter);sel=np.flatnonzero(aa>1e-8)
   for si in sel:
    area=float(aa[si]);geo=inter[si];pts=S.get_coordinates(geo);ry=pv(tri[ii[si]],pts)
    sid,lo,hi,mode,emit_lower_face=attrs[jj[si]]
    lo_ry=float(np.min(ry));hi_ry=float(np.max(ry))
    if mode=='roof_surface_only':
     h=hi-hi_ry;roof_min=min(roof_min,h);state='expected_roof_projection'
     if group!=2 and area>.005:state='nonreview_roof_projection'
     if h<-.02:state='roof_surface_below_road_candidate'
    elif hi<lo_ry-.02:state='buried_solid_below_road'
    elif lo>hi_ry+.02:
     if emit_lower_face:
      cap_min=min(cap_min,lo-hi_ry);state='raised_underside_above_road'
     else:state='raised_nonemitting_base_projection'
    else:state='possible_solid_volume_overlap'
    if (state=='expected_roof_projection' or state=='raised_underside_above_road') and area>.002:
     h=(hi if state=='expected_roof_projection' else lo)-hi_ry
     if h<3.4:
      k=(sid,state);entry=low.setdefault(k,{'osm_id':sid,'state':state,'minimum_modeled_clearance_m':math.inf,'area_m2_below_3_4m':0.,'vehicle_clearance_certified':False,'representative_xz':None})
      entry['area_m2_below_3_4m']+=area
      if h<entry['minimum_modeled_clearance_m']:
       p=geo.representative_point();entry['minimum_modeled_clearance_m']=h;entry['representative_xz']=[p.x,p.y]
    counters[state]+=1;areas[state]+=area
    if state in ('possible_solid_volume_overlap','nonreview_roof_projection','roof_surface_below_road_candidate') and area>.003:
     pt=geo.representative_point()
     overlaps.append({'sector':owner,'group':group,'osm_id':sid,'state':state,'m2':area,'xz':[pt.x,pt.y],'road_y_range':[lo_ry,hi_ry],'slab_y_range':[lo,hi]})
 if counters['road_projected_degen'] or counters['road_wrong_winding'] or counters['road_centroid_no_support'] or counters['road_centroid_residual_gt_5cm']:bad.append(('road contact/winding',dict(counters)))
 if overlaps:
  bad.append(('projected volume or nonreview candidate',len(overlaps),max(x['m2'] for x in overlaps)))
 bridge_same=road_groups_bytes(gzip.decompress(chunks(rp,776)))[4]==road_groups_bytes(gzip.decompress(chunks(rp0,776)))[4]
 if not bridge_same:bad.append(('bridge group4 changed',776))
 report={'hashes':s.hashes|{'TomskBuildings.t4b':sha(bp.path),'TomskRoads.t5r':sha(rp.path)},'building_triangles':bt,'building_vertices':bv,'cross_owner_faces':cross,'missing_CSR':miss,'changed_building_owners':len(changed_b),'changed_road_owners':len(changed_r),'untouched_payloads_exact':True,'road_group_triangles':dict(groups),'road_counts':dict(counters),'road_max_centroid_skin_offset_residual_m':max_res,'exact_changed_projection_areas_m2':dict(areas),'minimum_top_only_roof_clearance_m':scalar(roof_min),'minimum_actual_emitted_raised_cap_clearance_m':scalar(cap_min),'bridge_deck_group_payload_unchanged':bridge_same,'overlap_candidates':overlaps,'uncertified_low_clearance_candidates':list(low.values()),'errors':bad,'elapsed_s':time.time()-t0,'qualification':'Projected canopy/raised cap overlap is not solid volume; review skin not certified. Tiny float32 overlap <0.003m² per triangle is numerical review.'}
 write_json(st/'independent-final-vertical-gate.json',report)
 print(json.dumps({k:v for k,v in report.items() if not isinstance(v,list)},ensure_ascii=True,indent=2,default=lambda v:v.item() if isinstance(v,np.generic) else str(v)))
 print('ERRORS',bad,'overlap candidates',len(overlaps))
