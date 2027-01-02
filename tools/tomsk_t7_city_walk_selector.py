"""Select connected mapped pedestrian paths and verify actual emitted surfaces.
No invented crosswalks, stairs or private access. Exact original graph IDs retained.
"""
from pathlib import Path
import sys,json,gzip,collections,heapq,math,argparse
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t7_verify_district as vd
import tomsk_t7_district_network as dn
O=w.ROOT/'build/tomsk_t7_city_walk';R=w.ROOT/'build/tomsk_t5_prep/graph';ST=w.OUT.parent/'patch-district-opt'
def gz(n):
 with gzip.open(R/n,'rt',encoding='utf8') as f:return json.load(f)
def dijkstra(adj,start,end):
 q=[(0.,start)];best={start:0.};prev={}
 while q:
  ds,u=heapq.heappop(q)
  if ds!=best.get(u):continue
  if u==end:
   route=[]
   while u!=start:v,a=prev[u];route.append(a);u=v
   return ds,route[::-1]
  if ds>800:continue
  for v,c,a in adj[u]:
   n=ds+c
   if n<best.get(v,float('inf')):best[v]=n;prev[v]=(u,a);heapq.heappush(q,(n,v))
 return None

def main():
 parser=argparse.ArgumentParser();parser.add_argument('--connected',action='store_true');args=parser.parse_args()
 edges={e['id']:e for e in gz('edges.json.gz')};tags=gz('source-way-tags.json.gz');arcs=gz('foot-arcs.json.gz');policy=json.loads((O/'city-walk-policy.json').read_text('utf8'));assert policy['actual_overlay_key']=='road_semantic_overrides' and policy['overlay_sha256']==w.sha(w.DATA/'TomskT6GraphOverlay.json');blocked=set(policy['strict_excluded_edge_ids']);allowed=set(policy['strict_allowed_ids']);adj=collections.defaultdict(list);arcdata={}
 for arc,u,v in arcs:
  eid=int(arc[:-1]);e=edges[eid];c=e['classification'];f=e['conflicts'];t=tags.get(str(e['way_id']),{})
  shared=args.connected and c['kind']=='motor' and c['highway'] in ('service','unclassified','residential','living_street') and c.get('sidewalk')!='separate'
  if eid in blocked or eid not in allowed or (c['kind']!='walk' and not shared) or c['structure']!='at_grade' or c['highway'] in ('steps','elevator') or not c.get('foot_candidate_public',False) or f.get('centerline_wet_m',0)>0 or f.get('footprint_building_m2_sum',0)>0.1 or t.get('access') in ('private','no','customers') or t.get('foot') in ('private','no'):continue
  adj[u].append((v,float(e['length_m']),arc));arcdata[arc]=(u,v)
 s=w.Surfaces(use_t5_bridge=True);pack=w.RoadPack(ST/'TomskT7Roads.t5r');data=json.loads((ST/'TomskT7Terrain.json').read_text('utf8'));idx={int(k):w.MeshHeightIndex(vd.decode(v)) for k,v in data.items()};ridx={}
 def sample(q):
  ids=w.cell_ids(w.cell_coords(q));ground=s.sample(q)['solid_y'];skin=np.full(len(q),np.nan)
  for i in np.unique(ids):
   sel=ids==i
   if int(i) in idx:ground[sel]=idx[int(i)].query(q[sel],tolerance=1e-5)
   if int(i) not in ridx:
    m=pack.mesh(int(i));tris=[x[ix] for x,ix in m[:3] if len(ix)];ridx[int(i)]=w.MeshHeightIndex(np.concatenate(tris) if tris else np.empty((0,3,3)))
   skin[sel]=ridx[int(i)].query(q[sel],tolerance=1e-5)
  return ground,skin
 # Explicitly mapped unpaved trail south of Nakhimova and narrow trail in
 # the same pilot, connect to actual sidewalk if possible, otherwise use
 # intact mapped path segment. Selection never uses drive outcome.
 choices=[]
 for trail in [35633,61182,53072,42444,58986,53079,42656,46420]:
  for b in [str(trail)+'+',str(trail)+'-']:
   if b not in arcdata:continue
   for side in [6302,22559,19190,19191,18396,18395,8420]:
    for a in [str(side)+'+',str(side)+'-']:
     if a not in arcdata:continue
     rr=dijkstra(adj,arcdata[a][1],arcdata[b][0])
     if rr is None:continue
     route=[a,*rr[1],b]
     if len(route)!=len(set(route)):continue
     L=sum(edges[int(z[:-1])]['length_m'] for z in route)
     if L<800:choices.append((float(L),route))
 # Prioritize source-tagged unpaved path, then shortest viable connection.
 choices.sort(key=lambda x:(int(x[1][-1][:-1])!=35633,x[0]));review=[];fixtures=[];seen=set()
 for L,route in choices:
  target=int(route[-1][:-1]);
  if target in seen:continue
  xy=[]
  for arc in route:
   e=edges[int(arc[:-1])];q=np.array(e['geometry_xz']);q=q if arc[-1]=='+' else q[::-1]
   if not xy:xy.extend(q)
   else:
    if np.linalg.norm(np.array(xy[-1])-q[0])>.01:break
    xy.extend(q[1:])
  else:
   # Gentle sub-metre corner rounding within pedestrian route (tighter than
   # vehicle test). Preserve every original graph join in provenance.
   xy=np.array(xy);keep=np.r_[True,np.linalg.norm(np.diff(xy,axis=0),axis=1)>1e-4];xy=xy[keep];curve=[xy[0]]
   for i in range(1,len(xy)-1):
    x,y,z=xy[i-1:i+2];u=y-x;v=z-y;L0=np.linalg.norm(u);L1=np.linalg.norm(v);d=min(.45,L0*.2,L1*.2)
    if d<.08:curve.append(y);continue
    A=y-u/L0*d;B=y+v/L1*d;tt=np.linspace(0,1,5)[:,None];curve.extend((1-tt)**2*A+2*(1-tt)*tt*y+tt**2*B)
   curve.append(xy[-1]);ss,q=vd.interp_path(np.array(curve),.30);keep=(ss>=1)&(ss<=ss[-1]-1);q=q[keep];ss=ss[keep];ss-=ss[0];u=np.gradient(q,axis=0);u/=np.linalg.norm(u,axis=1)[:,None];n=np.c_[-u[:,1],u[:,0]];pts=(q[:,None,:]+n[:,None,:]*np.array([-.30,0,.30])[None,:,None]).reshape(-1,2);g,skin=sample(pts);valid=np.isfinite(g)&np.isfinite(skin)&(abs(skin-g-.018)<.035);z=sz=ss[-1];rec=dict(arcs=route,edges=[int(x[:-1]) for x in route],distance_m=float(z),probes=len(valid),valid_probes=int(valid.sum()),bad_xz=pts[~valid][:10].tolist(),trail_edge=target);review.append(rec)
   if valid.all():
    seen.add(target);fixtures.append(dict(label=f'Тротуар → тропинка {target}',path_xz=q.tolist(),s_m=ss.tolist(),distance_m=float(z),edges=rec['edges'],arcs=route,trail_edge=target,route_probes=len(valid),sectors=sorted(set(w.cell_ids(w.cell_coords(q)).tolist()))));print('PASS WALK ROUTE',target,z,len(route),len(valid),flush=True)
    if len(fixtures)>=2:break
 if not fixtures:
  # Independent intact source path without a claimed connecting route.
  for eid in [35633,53072,42444]:
   e=edges[eid];ss,q=vd.interp_path(np.array(e['geometry_xz']),.3);g,skin=sample(q);valid=np.isfinite(g)&np.isfinite(skin)&(abs(skin-g-.018)<.035)
   if valid.all():fixtures.append(dict(label=f'Самостоятельная тропинка {eid}',path_xz=q.tolist(),s_m=ss.tolist(),distance_m=float(ss[-1]),edges=[eid],trail_edge=eid,route_probes=len(valid),sectors=sorted(set(w.cell_ids(w.cell_coords(q)).tolist()))));print('PATH ONLY',eid,ss[-1],flush=True)
 (O/('walk-route-connected-review.json' if args.connected else 'walk-route-review.json')).write_text(json.dumps(review,ensure_ascii=False,indent=2),encoding='utf8');(O/('walk-fixture-connected.json' if args.connected else 'walk-fixture.json')).write_text(json.dumps({'routes':fixtures},ensure_ascii=False),encoding='utf8');print('routes',len(fixtures),'reviewed',len(review))
if __name__=='__main__':main()

