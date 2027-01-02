"""Stage 3: recursive obstacle-aware TIN for dense Nakhimova sector only.
2mm outer tolerance; 0.15mm inside full road core. Recursively subdivide
mask-contact blocks rather than reverting an entire 20x20 block to dense.
"""
import json,gzip,struct,collections
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t7_adaptive_mesh as a
import tomsk_t7_adaptive_tin as tin
import tomsk_t7_district_safe_tin as safe
import tomsk_t7_build_district as b
import tomsk_t7_road_profiles as p
O=w.OUT.parent/'patch-district-r075';R=w.OUT.parent/'patch-district-opt';D=w.OUT.parent/'district-candidates-guarded';sector=1014;edge=4565

def remesh(data,rt,ri,bt,physical):
 q=data['xz'];d=data['delta'];ss=data['s'];lt=data['lat'];core=data['core'];ref=a.triangles(q,d);left=int(np.flatnonzero(np.all(lt<=-core[:,None],axis=0))[-1]);right=int(np.flatnonzero(np.all(lt>=core[:,None],axis=0))[0]);parts=[];coreparts=[];stats=collections.Counter()
 def block(i,j,k,l,eps,inner):
  if np.max(abs(d[i:j+1,k:l+1]))<1e-8:return
  t,sel,m=tin.exact_refine(q[i:j+1,k:l+1],d[i:j+1,k:l+1],ss[i:j+1],lt[i:j+1,k:l+1],eps)
  if safe.overlap(t,edge,rt,ri,bt)>1e-8:
   if max(j-i,l-k)>5:
    # Split the LONGER index dimension, keeping all new shared boundary points.
    stats['recursive_splits']+=1
    if j-i>=l-k:
     mid=(i+j)//2;block(i,mid,k,l,eps,inner);block(mid,j,k,l,eps,inner)
    else:
     mid=(k+l)//2;block(i,j,k,mid,eps,inner);block(i,j,mid,l,eps,inner)
    return
   t=a.triangles(q[i:j+1,k:l+1],d[i:j+1,k:l+1]);assert safe.overlap(t,edge,rt,ri,bt)<1e-8;stats['dense_due_mask']+=1
  if len(t):parts.append(t);stats['leaf_blocks']+=1
  if inner and len(t):coreparts.append(t)
 for i in range(0,len(ss)-1,20):
  j=min(i+20,len(ss)-1)
  cols=[(0,left,False),(left,right,True),(right,d.shape[1]-1,False)] if physical else [(k,min(k+20,d.shape[1]-1),False) for k in range(0,d.shape[1]-1,20)]
  for k,l,inner in cols:
   # Split wider central region once to avoid poor aspect ratio.
   ranges=[(k,min(m+20,l)) for m in []] # explicit below
   for m in range(k,l,20):block(i,j,m,min(m+20,l),.00015 if inner else .002,inner)
 patch=np.concatenate(parts);assert safe.overlap(patch,edge,rt,ri,bt)<1e-8;assert np.unique(w.cell_ids(w.cell_coords(patch[:,:,[0,2]].reshape(-1,2)))).tolist()==[sector]
 result=a.error_exact(ref,patch);assert result['exact_max_delta_error_m']<.002001
 if physical:
  old=a.triangles(q[:,left:right+1],d[:,left:right+1]);cr=a.error_exact(old,np.concatenate(coreparts));assert cr['exact_max_delta_error_m']<.000151;result['core_max_error_m']=cr['exact_max_delta_error_m']
 result.update(dict(stats),dense_triangles=len(ref),compact_triangles=len(patch),protected_overlap_m2=0);print('RECURSIVE',physical,result,flush=True);return patch,result

def main():
 assert not R.exists();R.mkdir(parents=True);stage=json.loads((O/'report.json').read_text('utf8'));s=w.Surfaces(use_t5_bridge=True);_,rt,ri,bt=p.read_sources();base=w.RoadPack();previous=w.RoadPack(O/'TomskT7Roads.t5r');d=dict(np.load(D/'edge-4565-s30-sector-1014.npz'));v,vr=remesh(d,rt,ri,bt,False);h,hr=remesh(d,rt,ri,bt,True)
 gh,hs,_,_=b.split_patch(w.grid_faces(s,sector),h);gv,vs,pu,pp=b.split_patch(w.grid_faces(s,sector),v);idx=w.MeshHeightIndex(gh);owner,road,rstats=b.road_owner(sector,base,v,pu,pp,idx)
 for file,f in [('TomskT7Terrain.json',gh),('TomskT7TerrainVisual.json',gv)]:
  q=json.loads((O/file).read_text('utf8'));q[str(sector)]=b.encode_faces(f);(R/file).write_text(json.dumps(q,separators=(',',':')),encoding='utf8')
 pos=previous.payload;desc=[];chunks=[]
 for id,a0 in enumerate(previous.desc):
  if id==sector:chunk,rawsz,nt,nv=owner
  elif a0[0]:chunk=previous.blob[a0[0]:a0[0]+a0[1]];rawsz,nt,nv=a0[2:]
  else:desc.append(struct.pack('<Q4I',0,0,0,0,0));continue
  desc.append(struct.pack('<Q4I',pos,len(chunk),rawsz,nt,nv));chunks.append(chunk);pos+=len(chunk)
 pack=R/'TomskT7Roads.t5r';pack.write_bytes(previous.blob[:32]+b''.join(desc)+b''.join(chunks));fixture=json.loads((O/'fixture.json').read_text('utf8'));local=[x for x in fixture['runs'] if x['sector']==sector];assert len(local)==2
 for q in fixture['probes']:
  if q['sector']==sector:q['solid_y']=float(idx.query([q['xz']])[0]);q['skin_y']=float(road.query([q['xz']])[0]);assert abs(q['skin_y']-q['solid_y']-.018)<.0025
 (R/'fixture.json').write_text(json.dumps(fixture,ensure_ascii=False,indent=2),encoding='utf8');(R/'nakhimova-fixture.json').write_text(json.dumps({'runs':local,'probes':[]},ensure_ascii=False,indent=2),encoding='utf8');(R/'qa-fixture.json').write_text(json.dumps({'runs':[],'probes':fixture['probes']},ensure_ascii=False,indent=2),encoding='utf8');np.savez_compressed(R/'edge-4565-s30-sector-1014-meshes.npz',visual=v,physics=h)
 stage.update(nakhimova_core_error_m=.00015,pack_sha256=w.sha(pack));stage['sector_reports']=[dict(sector=sector,physical=hs,visual=vs,candidates=[dict(edge=edge,visual=vr,physical=hr)],**rstats) if a0['sector']==sector else a0 for a0 in stage['sector_reports']];(R/'report.json').write_text(json.dumps(stage,ensure_ascii=False,indent=2),encoding='utf8');print('OPT SECTOR 1014',hs,vs,rstats,flush=True)
if __name__=='__main__':main()
