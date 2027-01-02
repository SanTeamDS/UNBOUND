"""Assemble protected-core and compact visual T7 district packs from checked strips.
Prior two sectors are copied unchanged; all other source payloads remain T6.
"""
import argparse,base64,gzip,json,math,struct,zlib,collections
from pathlib import Path
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t7_adaptive_mesh as a
import tomsk_t7_adaptive_tin as tin
import tomsk_t7_core_compact as core
import tomsk_t7_road_profiles as sources
import tomsk_t7_district_safe_tin as safe
D=w.OUT.parent/'district-candidates-guarded';OUT=w.OUT.parent/'patch-district'
HYBRID=w.OUT.parent/'patch-core-compact';VIS=w.OUT.parent/'patch-compact'

def encode_faces(f):
 return dict(count=int(f.size//3),blob=base64.b64encode(zlib.compress(f.astype('<f4').tobytes(),9)).decode('ascii'))

def split_patch(base,patch):
 pp=w.S.polygons(patch[:,:,[0,2]]);pu=w.S.union_all(pp);assert w.S.area(pp).sum()-pu.area<1e-5
 f,n=w.split(base,patch,w.STRtree(pp),pp,pu);f,dropped=w.quantize(f);stats=w.mesh_stats(f,base);stats.update(original_triangles_affected=n,dropped=dropped)
 assert stats['uncovered_m2']<.03 and stats['outside_m2']<.03 and stats['projected_overlap_m2']<.03,stats
 return f,stats,pu,pp

def road_owner(id,rp,patch,pu,pp,physical):
 origin=w.ORIGIN+w.TILE*np.array([id%w.COLS,id//w.COLS]);off,size,*_=rp.desc[id];raw=gzip.decompress(rp.blob[off:off+size]);groups=w.raw_group_bytes(raw);decoded=rp.mesh(id);tree=w.STRtree(pp);out=[];road=[];report=[]
 for g,(pts,ix) in enumerate(decoded):
  if g>=3 or not len(ix):out.append(groups[g]);continue
  orig=pts[ix];f,n=w.split(orig,patch,tree,pp,pu)
  if not n:out.append(groups[g]);road.append(orig);continue
  enc,nt,nv,removed=w.encode_group(f,origin);q,_=w.quantize(f,origin);q=q.astype(float);q[:,:,[0,2]]+=origin;road.append(q);out.append((enc,nt,nv));report.append(dict(group=g,affected=n,removed=removed,**w.mesh_stats(q,orig)))
 raw2=struct.pack('<4s3I',b'T5M1',1,5,0)+b''.join(x[0] for x in out);packed=gzip.compress(raw2,compresslevel=6,mtime=0);payload=(packed,len(raw2),sum(x[1] for x in out),sum(x[2] for x in out));rr=np.concatenate(road);idx=w.MeshHeightIndex(rr);center=rr.mean(axis=1);inside=w.S.intersects_xy(pu,center[:,0],center[:,2]);h=physical.query(center[inside][:,[0,2]],tolerance=1e-5);err=abs(center[inside,1]-h-.018);assert np.isfinite(h).all() and np.max(err)<.0025,(id,np.max(err));return payload,idx,dict(road_groups=report,road_skin_probe_count=int(inside.sum()),max_skin_error_m=float(np.max(err)))

def chord(data,ground,road):
 xy=data['center_xz'];ss=data['s'];d=data['delta'][:,32];peak=int(np.argmax(abs(d)));best=None
 # Geometry-only longest safe chord around strongest curvature correction.
 # Limit length to 180m so fixed 60Hz rolling bench can cover both directions.
 a0=max(0,peak-360);b0=min(len(xy)-1,peak+360)
 for i in range(a0,peak+1,4):
  for j in range(max(peak,i+44),min(b0,i+360)+1,4):
   v=xy[j]-xy[i];L=float(np.linalg.norm(v));
   if L<22 or L>180 or (best and L<=best[0]):continue
   err=float(np.max(abs(w.cross(xy[i:j+1]-xy[i],v)/L)))
   if err>.35:continue
   n=np.array([-v[1],v[0]])/L;path=xy[i]+np.linspace(0,1,65)[:,None]*v;pts=(path[:,None,:]+n[None,None,:]*np.array([-1.,0,1.])[None,:,None]).reshape(-1,2)
   gh=ground.query(pts);rh=road.query(pts)
   if not np.isfinite(gh).all() or not np.isfinite(rh).all() or np.max(abs(rh-gh-.018))>.035:continue
   best=(L,i,j,err)
 if best is None:return []
 L,i,j,err=best;start,end=xy[i],xy[j];runs=[]
 for aa,bb in [(start,end),(end,start)]:
  v=bb-aa;runs.append(dict(start_xz=aa.tolist(),end_xz=bb.tolist(),yaw_rad=math.atan2(-v[0],-v[1]),distance_m=L,chord_error_m=err))
 return runs

def main():
 global OUT
 parser=argparse.ArgumentParser();parser.add_argument('--safe',action='store_true');args=parser.parse_args()
 if args.safe:OUT=OUT.parent/'patch-district-safe'
 assert not OUT.exists();OUT.mkdir(parents=True);stage=json.loads((D/'report.json').read_text('utf8'));s=w.Surfaces(use_t5_bridge=True);rp=w.RoadPack();previous=w.RoadPack(VIS/'TomskT7Roads.t5r');physical_json=json.loads((HYBRID/'TomskT7Terrain.json').read_text('utf8'));visual_json=json.loads((VIS/'TomskT7Terrain.json').read_text('utf8'));owners={};sector_reports=[];fixture=dict(runs=[],probes=[],routes=[]);candidates=collections.defaultdict(list)
 if args.safe:_,rt,ri,bt=sources.read_sources()
 for e in stage['reports']:
  for x in e['segments']:
   if x['status']=='candidate_geometry_pass':candidates[x['sector']].append((e,x))
 for id,items in sorted(candidates.items()):
  assert str(id) not in physical_json;vp=[];hp=[];strips=[];infos=[]
  for e,x in items:
   data=dict(np.load(D/(x['key']+'.npz')))
   if args.safe:
    v,vr,_,_=safe.reduce(data,id,x['key'],.002,e['edge'],rt,ri,bt,False);h,hr,_,_=safe.reduce(data,id,x['key'],.002,e['edge'],rt,ri,bt,True)
   else:v,vr,_,_=tin.reduce(data,id,x['key'],.002);h,hr,_,_=core.reduce(data,id,x['key'],.002)
   vp.append(v);hp.append(h);strips.append((e,x,data));infos.append(dict(edge=e['edge'],key=x['key'],visual=vr,physical=hr));np.savez_compressed(OUT/(x['key']+'-meshes.npz'),visual=v,physics=h)
  base=w.grid_faces(s,id);h,hs,_,_=split_patch(base,np.concatenate(hp));v,vs,pu,pp=split_patch(base,np.concatenate(vp));physical_json[str(id)]=encode_faces(h);visual_json[str(id)]=encode_faces(v);idx=w.MeshHeightIndex(h)
  owner,road,rstats=road_owner(id,rp,np.concatenate(vp),pu,pp,idx);owners[id]=owner;report=dict(sector=id,physical=hs,visual=vs,candidates=infos,**rstats)
  # Canonical seam checks, plus exact new route probe heights.
  x,z=id%40,id//40;gx=s.gx[x*32:x*32+33];gz=s.gz[z*32:z*32+33];xb=np.linspace(gx[0],gx[-1],301);zb=np.linspace(gz[0],gz[-1],301);q=np.r_[np.c_[xb,np.full(301,gz[0])],np.c_[xb,np.full(301,gz[-1])],np.c_[np.full(301,gx[0]),zb],np.c_[np.full(301,gx[-1]),zb]].astype('float32').astype(float)
  hh=idx.query(q,tolerance=1e-4);err=abs(hh-s.grid(q));assert np.isfinite(hh).all() and np.max(err)<.003;report.update(seam_probes=len(q),max_seam_error_m=float(np.max(err)))
  for e,x,data in strips:
   rr=chord(data,idx,road)
   if rr:
    for r in rr:r['sector']=id;r['edge']=e['edge'];r['label']=e['name'];fixture['runs'].append(r)
   fixture['routes'].append(dict(edge=e['edge'],sector=id,label=e['name'],segment=x['key'],tested_chord_m=rr[0]['distance_m'] if rr else 0))
   xy=data['center_xz'];q=data['xz'];d=data['delta'];
   for k in np.linspace(2,len(xy)-3,9).astype(int):
    for j in (29,32,35):
     pt=q[k,j];h0=idx.query([pt])[0];r0=road.query([pt])[0]
     if np.isfinite(h0) and np.isfinite(r0) and abs(r0-h0-.018)<.035:fixture['probes'].append(dict(sector=id,edge=e['edge'],xz=pt.tolist(),solid_y=float(h0),skin_y=float(r0),delta_m=float(d[k,j])))
  sector_reports.append(report);print('DISTRICT SECTOR',id,'physics',len(h),'visual',len(v),'probes',rstats['road_skin_probe_count'],flush=True)
 # Preserve previous compact-road payloads for all other owners, including two pilots.
 payload=previous.payload;desc=[];chunks=[]
 for id,d in enumerate(previous.desc):
  if id in owners:b,rawsz,nt,nv=owners[id]
  elif d[0]:b=previous.blob[d[0]:d[0]+d[1]];rawsz,nt,nv=d[2:]
  else:desc.append(struct.pack('<Q4I',0,0,0,0,0));continue
  desc.append(struct.pack('<Q4I',payload,len(b),rawsz,nt,nv));chunks.append(b);payload+=len(b)
 pack=OUT/'TomskT7Roads.t5r';pack.write_bytes(previous.blob[:32]+b''.join(desc)+b''.join(chunks));(OUT/'TomskT7Terrain.json').write_text(json.dumps(physical_json,separators=(',',':')),encoding='utf8');(OUT/'TomskT7TerrainVisual.json').write_text(json.dumps(visual_json,separators=(',',':')),encoding='utf8');(OUT/'fixture.json').write_text(json.dumps(fixture,indent=2,ensure_ascii=False),encoding='utf8')
 source=json.loads((HYBRID/'report.json').read_text('utf8'))['source_sha256'];assert all(w.sha(w.DATA/k)==v for k,v in source.items());report=dict(status='district_staged_experiment',protected_mask_safe=args.safe,source_sha256=source,previous_sectors=[872,1459],new_sectors=sorted(owners),total_sectors=len(physical_json),route_count=len(fixture['runs']),probe_count=len(fixture['probes']),sector_reports=sector_reports,pack_sha256=w.sha(pack));(OUT/'report.json').write_text(json.dumps(report,indent=2),encoding='utf8');print('DISTRICT BUILT',json.dumps({k:v for k,v in report.items() if k not in ('sector_reports','source_sha256')},ensure_ascii=False),flush=True)
if __name__=='__main__':main()
