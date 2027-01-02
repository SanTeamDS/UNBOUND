"""Independent district safety checks: protected features, untouched owners,
actual terrain/road continuity and genuine cross-sector/source-node routes."""
import base64,zlib,json,gzip,math,collections
from pathlib import Path
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t7_road_profiles as p
import tomsk_t7_adaptive_mesh as a
O=w.OUT.parent/'patch-district-safe';D=w.OUT.parent/'district-candidates-guarded'

def decode(v):return np.frombuffer(zlib.decompress(base64.b64decode(v['blob'])),dtype='<f4').reshape(-1,3,3)

def interp_path(xy,step=.5):
 ss=np.r_[0,np.cumsum(np.linalg.norm(np.diff(xy,axis=0),axis=1))];s=np.linspace(0,ss[-1],int(np.ceil(ss[-1]/step))+1);return s,np.c_[np.interp(s,ss,xy[:,0]),np.interp(s,ss,xy[:,1])]

def main():
 stage=json.loads((O/'report.json').read_text('utf8'));cand=json.loads((D/'report.json').read_text('utf8'));s=w.Surfaces(use_t5_bridge=True);edges,roadtree,roadids,buildtree=p.read_sources();base=w.RoadPack();new=w.RoadPack(O/'TomskT7Roads.t5r');previous=w.RoadPack(w.OUT.parent/'patch-compact/TomskT7Roads.t5r');data=json.loads((O/'TomskT7Terrain.json').read_text('utf8'));visual=json.loads((O/'TomskT7TerrainVisual.json').read_text('utf8'));idx={int(k):w.MeshHeightIndex(decode(v)) for k,v in data.items()};ridx={};report=dict(protected_features=[],junction_nodes=[],routes=[],owner_changed=[],unsafe=[])
 def payload(pack,i):
  off,n,*_=pack.desc[i];return pack.blob[off:off+n] if off else b''
 changed=[i for i in range(base.nt) if payload(base,i)!=payload(new,i)];assert changed==sorted(stage['new_sectors']+stage['previous_sectors']);assert all(payload(previous,i)==payload(new,i) for i in stage['previous_sectors']);report['owner_changed']=changed
 for e in cand['reports']:
  for seg in e['segments']:
   if seg['status']!='candidate_geometry_pass':continue
   d=np.load(O/(seg['key']+'-meshes.npz'));row=dict(edge=e['edge'],sector=seg['sector'],key=seg['key'])
   for mode in ('physics','visual'):
    t=d[mode];union=w.S.union_all(w.S.polygons(t[:,:,[0,2]]));hits=roadtree.query(union,predicate='intersects');other=hits[roadids[hits]!=e['edge']];bh=buildtree.query(union,predicate='intersects');area=sum(float(union.intersection(roadtree.geometries[j]).area) for j in other)+sum(float(union.intersection(buildtree.geometries[j]).area) for j in bh)
    row[mode+'_protected_overlap_m2']=area
    if area>1e-6:report['unsafe'].append(dict(edge=e['edge'],key=seg['key'],mode=mode,area=area))
   report['protected_features'].append(row)
 # Actual ground and road-skin queries by physical tile, including unmodified
 # T6 terrain. Bridge/structure roads remain protected by existing T6 logic.
 def ground(q):
  q=np.asarray(q);ids=w.cell_ids(w.cell_coords(q));out=s.sample(q)['solid_y']
  for i in np.unique(ids):
   if i in idx:
    k=ids==i;out[k]=idx[int(i)].query(q[k],tolerance=1e-5)
  return out
 def road_height(q):
  q=np.asarray(q);ids=w.cell_ids(w.cell_coords(q));out=np.full(len(q),np.nan)
  for i in np.unique(ids):
   if int(i) not in ridx:
    d=new.mesh(int(i));tris=[x[ix] for x,ix in d[:3] if len(ix)];ridx[int(i)]=w.MeshHeightIndex(np.concatenate(tris) if tris else np.empty((0,3,3)))
   k=ids==i;out[k]=ridx[int(i)].query(q[k],tolerance=1e-5)
  return out
 # Every reviewed priority graph node remains unchanged from T6 unless in
 # the previous accepted pilot. New corridors always fade before endpoint.
 seen=set();points=[];names=[]
 for er in cand['reports']:
  e=edges[er['edge']]
  for key,xy in ((e['u'],e['geometry_xz'][0]),(e['v'],e['geometry_xz'][-1])):
   if key not in seen:seen.add(key);points.append(xy);names.append(key)
 q=np.array(points);ids=w.cell_ids(w.cell_coords(q));old=s.sample(q)['solid_y'];h=ground(q)
 for i in range(len(q)):
  if int(ids[i]) in stage['previous_sectors']:continue
  if np.isfinite(old[i]) and np.isfinite(h[i]):
   err=abs(h[i]-old[i]);assert err<.003,(names[i],err);report['junction_nodes'].append(dict(node=names[i],sector=int(ids[i]),xz=q[i].tolist(),height_change_m=float(err)))
 # Straight chord around known source junctions; use the actual lane geometry,
 # not invented road continuation. Select from data, independent of drive results.
 def route_pair(xy,label,edge_ids,required_sectors=None,join_s=None):
  ss,q=interp_path(xy,.5);ids=w.cell_ids(w.cell_coords(q));best=None
  for i in range(0,len(q)-44,4):
   for j in range(i+44,min(len(q),i+800),4):
    if join_s is not None and not(ss[i]<join_s-5 and ss[j]>join_s+5):continue
    v=q[j]-q[i];L=float(np.linalg.norm(v));
    if L<22 or L>400 or best and L<=best[0]:continue
    if required_sectors and not set(required_sectors).issubset(set(ids[i:j+1])):continue
    err=float(np.max(abs(w.cross(q[i:j+1]-q[i],v)/L)))
    if err>.35:continue
    best=(L,i,j,err)
  if best is None:return [],dict(label=label,status='no_straight_geometry_chord')
  L,i,j,err=best;aa=q[i];bb=q[j];u=(bb-aa)/L;normal=np.array([-u[1],u[0]]);p0=aa+np.linspace(0,1,int(np.ceil(L*4))+1)[:,None]*(bb-aa);pts=(p0[:,None,:]+normal[None,None,:]*np.array([-1.,0,1.])[None,:,None]).reshape(-1,2)
  g=ground(pts);r=road_height(pts);valid=np.isfinite(g)&np.isfinite(r)&(abs(r-g-.018)<.035)
  if not valid.all():return [],dict(label=label,status='source_support_gap_or_skin',valid=int(valid.sum()),probes=len(valid),length_m=L)
  runs=[]
  for x,y in [(aa,bb),(bb,aa)]:
   v=y-x;sec=int(w.cell_ids(w.cell_coords([x]))[0]);runs.append(dict(start_xz=x.tolist(),end_xz=y.tolist(),yaw_rad=math.atan2(-v[0],-v[1]),distance_m=L,chord_error_m=err,sector=sec,edge=edge_ids[0],label=label))
  return runs,dict(label=label,status='verified_geometry',length_m=L,sectors=sorted(set(w.cell_ids(w.cell_coords(p0)).tolist())),probes=len(pts),max_skin_error_m=float(np.max(abs(r-g-.018))))
 runs=[]
 rr,rec=route_pair(np.array(edges[60869]['geometry_xz']),'Иркутский тракт: переход 430↔431',[60869],{430,431});runs.extend(rr);report['routes'].append(rec)
 for a0,b0,label in [(999,1000,'Аркадия Иванова: общий узел 999/1000'),(4565,28663,'Нахимова: общий узел 4565/28663'),(60869,18079,'Иркутский тракт: конец ребра 60869/18079')]:
  a1=np.array(edges[a0]['geometry_xz']);b1=np.array(edges[b0]['geometry_xz']);assert np.linalg.norm(a1[-1]-b1[0])<.01
  join=np.linalg.norm(np.diff(a1,axis=0),axis=1).sum();rr,rec=route_pair(np.concatenate([a1,b1[1:]]),label,[a0,b0],join_s=join);runs.extend(rr);report['routes'].append(rec)
 (O/'transition-fixture.json').write_text(json.dumps({'runs':runs,'probes':[]},ensure_ascii=False,indent=2),encoding='utf8');report['seam_probe_count']=sum(x['seam_probes'] for x in stage['sector_reports']);report['source_hashes_unchanged']=all(w.sha(w.DATA/k)==v for k,v in stage['source_sha256'].items());(O/'independent-district.json').write_text(json.dumps(report,indent=2,ensure_ascii=False),encoding='utf8');print(json.dumps({k:v for k,v in report.items() if k!='junction_nodes'},ensure_ascii=False,indent=2));assert not report['unsafe'] and report['source_hashes_unchanged']
if __name__=='__main__':main()
