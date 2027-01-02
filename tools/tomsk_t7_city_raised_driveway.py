"""Restore only visual review-layer skin under explicit raised part w800952929.
No terrain/collider/graph/source edits. Separate proposed RoadPack stage."""
import sys,json,gzip,struct,math
from pathlib import Path
import numpy as np
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'))
import tomsk_t7_world_patch as w
from audit_road_pack import RoadPack
import shapely as S
from shapely.geometry import Polygon,LineString,Point
O=ROOT/'build/tomsk_t7_city_roads'/'raised-driveway-proposal';O.mkdir(exist_ok=True)
ID=895;EDGE=13470;BID='w800952929'
def save(p,a):Path(p).write_text(json.dumps(a,ensure_ascii=False,indent=2,allow_nan=False),encoding='utf8')
def payload(pack,i):
 off,n,*_=pack.desc[i];return pack.blob[off:off+n] if off else b''
def polys(tri):
 q=tri[:,:,[0,2]]
 det=w.cross(q[:,1]-q[:,0],q[:,2]-q[:,0]);return S.union_all(S.polygons(q[abs(det)>1e-10]))
def main():
 edges=json.load(gzip.open(ROOT/'build/tomsk_t5_prep/graph/edges.json.gz','rt',encoding='utf8'))
 tags=json.load(gzip.open(ROOT/'build/tomsk_t5_prep/graph/source-way-tags.json.gz','rt',encoding='utf8'))
 src=json.load(gzip.open(ROOT/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz','rt',encoding='utf8'))
 e=edges[EDGE];assert e['way_id']==125571000 and e['classification']['structure']=='at_grade'
 assert tags[str(e['way_id'])]['service']=='driveway'
 r=next(r for rr in src['tiles'].values() for r in rr if r[0]==BID);sl=r[-1][0]
 assert r[9]['min_height']=='4.5' and r[9]['layer']=='1' and sl[3] and len(r[-1])==1
 lo,hi=sl[:2];raised=Polygon(sl[2][0],sl[2][1:])
 line=LineString(e['geometry_xz']);width=e['classification']['width_candidate_m'];corridor=line.buffer(width/2,quad_segs=4)
 demand=corridor.intersection(raised)
 other=[]
 for rr in src['tiles'].values():
  for row in rr:
   if row[0]==BID:continue
   for sl2 in row[-1]:
    p=Polygon(sl2[2][0],sl2[2][1:])
    if p.intersects(demand):other.append(p)
 overlap=sum(demand.intersection(p).area for p in other);assert overlap<1e-7
 s=w.Surfaces(use_t5_bridge=True);assert s.flags[ID]==1 and not s.modified[ID]
 stage=w.OUT.parent/'patch-district-opt';assert str(ID) not in json.loads((stage/'TomskT7Terrain.json').read_text('utf8'))
 assert demand.difference(s.city).area<1e-8 and demand.intersection(s.wet).area<1e-8
 base=RoadPack(stage/'TomskT7Roads.t5r');old=base.blob;mesh=base.mesh(ID)
 used=S.union_all([polys(p[ix]) for p,ix in mesh if len(ix)])
 wanted=demand.difference(used)
 assert wanted.area>10. and wanted.area<=demand.area+1e-8
 # Exact visual triangles based on immutable terrain; no new collider.
 tr=w.grid_faces(s,ID);xy=tr[:,:,[0,2]];p0=S.polygons(xy);ids=np.flatnonzero(S.intersects(p0,wanted))
 q,own=w.tess(S.intersection(p0[ids],wanted),ids)
 yy=w.y_at(tr[own],q)+.018;v=w.orient(np.stack([q[:,:,0],yy,q[:,:,1]],axis=2))
 assert lo-v[:,:,1].max()>3.4
 origin=w.ORIGIN+w.TILE*np.array([ID%40,ID//40]);group,ntri,nv,removed=w.encode_group(v,origin)
 print("candidate quantization removed degenerate",removed,flush=True)
 nv0,ni0=struct.unpack_from('<II',group);assert nv0==nv and ni0==ntri*3
 # Read actual newly quantized additions; verify no overlap and source bounds.
 p=np.frombuffer(group,'<f4',nv0*3,8).reshape(-1,3).astype(float);p[:,[0,2]]+=origin
 ix=np.frombuffer(group,'<i4',ni0,8+nv0*12).reshape(-1,3)
 world=p[ix];geo=polys(world)
 assert geo.difference(wanted.buffer(.0001)).area<1e-5
 dup=geo.intersection(used).area;assert dup<.001;assert wanted.difference(geo.buffer(.0001)).area<.001
 assert geo.difference(raised.buffer(.0001)).area<1e-6 and geo.intersection(s.wet).area<1e-8
 assert lo-world[:,:,1].max()>3.4
 centers=world.mean(axis=1);check=s.sample(centers[:,[0,2]],include_water=False)['solid_y'];res=abs(centers[:,1]-check-.018)
 assert np.isfinite(check).all() and res.max()<.005
 # Append to group2 only, retaining the exact original vertex and index bytes.
 raw=gzip.decompress(payload(base,ID));groups=w.raw_group_bytes(raw);a=groups[2][0]
 na,nia=struct.unpack_from('<II',a);oldv=a[8:8+na*12];oldi=a[8+na*12:];newv=group[8:8+nv0*12];newi=np.frombuffer(group,'<i4',ni0,8+nv0*12)+na
 joined=struct.pack('<II',na+nv0,nia+ni0)+oldv+newv+oldi+newi.astype('<i4').tobytes()
 rest=[a[0] for a in groups];rest[2]=joined;raw2=raw[:16]+b''.join(rest);chunk=gzip.compress(raw2,compresslevel=5,mtime=0)
 start=base.payload;desc=[];chunks=[];at=start
 for i,d in enumerate(base.desc):
  if i==ID:
   b=chunk;rawsz=len(raw2);nt=d[3]+ntri;nn=d[4]+nv0
  elif d[0]:b=payload(base,i);rawsz,nt,nn=d[2:]
  else:desc.append(struct.pack('<Q4I',0,0,0,0,0));continue
  desc.append(struct.pack('<Q4I',at,len(b),rawsz,nt,nn));chunks.append(b);at+=len(b)
 path=O/'TomskT7RoadsRaisedDrivewayReview.t5r';path.write_bytes(old[:32]+b''.join(desc)+b''.join(chunks));new=RoadPack(path)
 assert [i for i in range(base.nt) if payload(base,i)!=payload(new,i)]==[ID]
 newm=new.mesh(ID)
 for gi in (0,1,3,4):
  assert np.array_equal(newm[gi][0],mesh[gi][0]) and np.array_equal(newm[gi][1],mesh[gi][1])
 assert np.array_equal(newm[2][0][:na],mesh[2][0]) and np.array_equal(newm[2][1][:nia//3],mesh[2][1])
 # Centerline and lateral 80%-width probes under source projection, before/after.
 d=np.linspace(0,line.length,int(math.ceil(line.length/.25))+1);q=[];kind=[]
 for dd in d:
  p0=np.array(line.interpolate(dd).coords[0]);a0=np.array(line.interpolate(max(dd-.05,0)).coords[0]);b0=np.array(line.interpolate(min(dd+.05,line.length)).coords[0]);vv=b0-a0
  if np.linalg.norm(vv)<1e-8:continue
  n=np.array([-vv[1],vv[0]])/np.linalg.norm(vv)
  for k,o in enumerate([0,-.4*width,.4*width]):
   pt=p0+n*o
   if demand.covers(Point(pt)):q.append(pt);kind.append(k)
 q=np.asarray(q);assert len(q)
 oldh=w.MeshHeightIndex(np.concatenate([p[ix] for p,ix in mesh[:3] if len(ix)])).query(q,tolerance=1e-5)
 newh=w.MeshHeightIndex(np.concatenate([p[ix] for p,ix in newm[:3] if len(ix)])).query(q,tolerance=1e-5)
 assert np.isfinite(newh).all()
 gy=s.sample(q,include_water=False)['solid_y'];rr=abs(newh-gy-.018)
 assert np.isfinite(gy).all() and rr.max()<.005
 fixtures=[dict(xz=x.tolist(),support_y=float(y),skin_y=float(h),modeled_cap_y=float(lo),modeled_clearance_m=float(lo-h),before_skin=bool(np.isfinite(oldh[j])),offset_kind=int(kind[j])) for j,(x,y,h) in enumerate(zip(q,gy,newh))]
 rep=dict(edge=EDGE,way=e['way_id'],source_tags=tags[str(e['way_id'])],source_building=BID,building_tags=r[9],owner=ID,changed_payloads=[ID],other_payloads_unchanged=base.nt-1,source_pack_sha=w.sha(base.path),proposal_pack_sha=w.sha(path),source_candidate_width_m=width,actual_emitted_cap_lower_y=lo,ground_skin_max_y=float(world[:,:,1].max()),min_modeled_cap_clearance_m=float(lo-world[:,:,1].max()),other_building_overlap_m2=overlap,source_demand_area_m2=demand.area,added_mesh_area_m2=geo.area,existing_skin_overlap_m2=dup,added_triangles=ntri,added_vertices=nv0,quantized_degenerate_removed=removed,max_support_residual_m=float(max(res.max(),rr.max())),center_and_lateral_probes=len(q),before_covered=int(np.isfinite(oldh).sum()),after_covered=int(np.isfinite(newh).sum()),probe_fixture=fixtures,policy='Visual group2 review skin only under source explicitly raised part min_height=4.5 layer=1, modeled lower cap above 3.4m. Driveway width candidate not measured. No graph promotion, physical geometry change, or universal clearance certification. Do NOT install without adapting/remaking per-vertex material masks for group2 owner 895. Existing other group bytes/payloads preserved. Requires real Jolt 1/32 and clearance QA before adoption.')
 save(O/'raised-driveway-report.json',rep);save(O/'raised-driveway-fixture.json',dict(probes=fixtures));print(json.dumps({k:v for k,v in rep.items() if k!='probe_fixture'},ensure_ascii=True,indent=2),flush=True)
if __name__=='__main__':main()


