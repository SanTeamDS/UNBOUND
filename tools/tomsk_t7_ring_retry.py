"""Local 75% guarded correction retry for the single marginal Kольцевая case.
All five other district/pilot owners preserved verbatim. Same fixed ride fixture.
"""
import json,gzip,struct,shutil
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t7_district_safe_tin as safe
import tomsk_t7_build_district as b
import tomsk_t7_road_profiles as p
O=w.OUT.parent/'patch-district-safe';R=w.OUT.parent/'patch-district-r075';D=w.OUT.parent/'district-candidates-guarded';sector=827

def main():
 assert not R.exists();R.mkdir(parents=True);stage=json.loads((O/'report.json').read_text('utf8'));s=w.Surfaces(use_t5_bridge=True);_,rt,ri,bt=p.read_sources();base=w.RoadPack();previous=w.RoadPack(O/'TomskT7Roads.t5r');file=D/'edge-2016-s11-sector-827.npz';d=dict(np.load(file));d['delta']*=.75
 v,vr,_,_=safe.reduce(d,sector,file.stem,.002,2016,rt,ri,bt,False);h,hr,_,_=safe.reduce(d,sector,file.stem,.002,2016,rt,ri,bt,True)
 gh,hs,_,_=b.split_patch(w.grid_faces(s,sector),h);gv,vs,pu,pp=b.split_patch(w.grid_faces(s,sector),v);idx=w.MeshHeightIndex(gh);owner,road,rstats=b.road_owner(sector,base,v,pu,pp,idx)
 for file,f in [('TomskT7Terrain.json',gh),('TomskT7TerrainVisual.json',gv)]:
  q=json.loads((O/file).read_text('utf8'));q[str(sector)]=b.encode_faces(f);(R/file).write_text(json.dumps(q,separators=(',',':')),encoding='utf8')
 pos=previous.payload;desc=[];chunks=[]
 for id,a0 in enumerate(previous.desc):
  if id==sector:chunk,rawsz,nt,nv=owner
  elif a0[0]:chunk=previous.blob[a0[0]:a0[0]+a0[1]];rawsz,nt,nv=a0[2:]
  else:desc.append(struct.pack('<Q4I',0,0,0,0,0));continue
  desc.append(struct.pack('<Q4I',pos,len(chunk),rawsz,nt,nv));chunks.append(chunk);pos+=len(chunk)
 pack=R/'TomskT7Roads.t5r';pack.write_bytes(previous.blob[:32]+b''.join(desc)+b''.join(chunks));fixture=json.loads((O/'fixture.json').read_text('utf8'));ring=[x for x in fixture['runs'] if x['sector']==sector];assert len(ring)==2
 for q in fixture['probes']:
  if q['sector']==sector:q['solid_y']=float(idx.query([q['xz']])[0]);q['skin_y']=float(road.query([q['xz']])[0]);q['delta_m']*=.75
 (R/'fixture.json').write_text(json.dumps(fixture,ensure_ascii=False,indent=2),encoding='utf8');(R/'ring-fixture.json').write_text(json.dumps({'runs':ring,'probes':[]},ensure_ascii=False,indent=2),encoding='utf8');(R/'qa-fixture.json').write_text(json.dumps({'runs':[],'probes':fixture['probes']},ensure_ascii=False,indent=2),encoding='utf8');np.savez_compressed(R/'edge-2016-s11-sector-827-meshes.npz',visual=v,physics=h)
 stage.update(ring_scale=.75,pack_sha256=w.sha(pack));stage['sector_reports']=[dict(sector=sector,physical=hs,visual=vs,candidates=[dict(edge=2016,visual=vr,physical=hr)],**rstats) if a0['sector']==sector else a0 for a0 in stage['sector_reports']];(R/'report.json').write_text(json.dumps(stage,ensure_ascii=False,indent=2),encoding='utf8')
 print('RING 75% STAGED',hs,vs,rstats,flush=True)
if __name__=='__main__':main()
