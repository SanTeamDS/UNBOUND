"""Find a connected legal-source motor route between two accepted city corridors.
Verify actual T6/T7 skin/ground along rounded junction path before driving.
"""
import json,gzip,heapq,math,base64,zlib,collections
from pathlib import Path
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t7_verify_district as verify
O=w.OUT.parent/'patch-district-safe';R=w.ROOT/'build/tomsk_t5_prep/graph'

def gz(n):
 with gzip.open(R/n,'rt',encoding='utf8') as f:return json.load(f)
def dijkstra(adj,start,goal,ban):
 queue=[(0.,start)];best={start:0.};prev={}
 while queue:
  dist,u=heapq.heappop(queue)
  if dist!=best.get(u):continue
  if u==goal:
   route=[]
   while u!=start:v,arc=prev[u];route.append(arc);u=v
   return dist,route[::-1]
  for v,c,arc in adj[u]:
   if arc in ban:continue
   d=dist+c
   if d<best.get(v,float('inf')):best[v]=d;prev[v]=(u,arc);heapq.heappush(queue,(d,v))
 return None

def fillet(xy):
 # A 2.5–5m tangent cut only at real polyline/source-node corners.
 xy=np.array(xy);keep=np.r_[True,np.linalg.norm(np.diff(xy,axis=0),axis=1)>1e-4];xy=xy[keep];out=[xy[0]]
 for i in range(1,len(xy)-1):
  a,b,c=xy[i-1:i+2];u=b-a;v=c-b;L=np.linalg.norm(u);M=np.linalg.norm(v);u/=L;v/=M;ang=math.acos(np.clip(u@v,-1,1))
  if ang<.10:out.append(b);continue
  cut=min(5.,L*.3,M*.3)
  if cut<.3:out.append(b);continue
  a0=b-u*cut;c0=b+v*cut;steps=np.linspace(0,1,max(4,int(cut/.3)))[:,None];curve=(1-steps)**2*a0+2*(1-steps)*steps*b+steps**2*c0;out.extend(curve)
 out.append(xy[-1]);return np.array(out)

def main():
 edges={e['id']:e for e in gz('edges.json.gz')};arcs=gz('motor-arcs.json.gz');overlay=json.loads((w.DATA/'TomskT6GraphOverlay.json').read_text('utf8'));blocked={int(r['source_edge_id']) for r in overlay.get('semantic_edge_overrides',[]) if not r.get('t6_automatic_route_allowed',False)}
 restrictions=gz("turn-restrictions.json.gz");adj=collections.defaultdict(list);arcdata={}
 for arc,u,v in arcs:
  eid=int(arc[:-1]);e=edges[eid];c=e['classification'];f=e['conflicts']
  if eid in blocked or c['kind']!='motor' or c['structure']!='at_grade' or f.get('centerline_wet_m',0)>0 or f.get('footprint_building_m2_sum',0)>1e-4:continue
  adj[u].append((v,float(e['length_m']),arc));arcdata[arc]=(u,v)
 choices=[]
 for a0 in ['999+','999-']:
  for b0 in ['4565+','4565-']:
   if a0 not in arcdata or b0 not in arcdata:continue
   route=dijkstra(adj,arcdata[a0][1],arcdata[b0][0],{a0,b0,'999+' if a0=='999-' else '999-','4565+' if b0=='4565-' else '4565-'})
   if route:choices.append((route[0],[a0,*route[1],b0]))
 assert choices;print('CONNECTED CHOICES',[(round(d),arcs) for d,arcs in sorted(choices)],flush=True)
 s=w.Surfaces(use_t5_bridge=True);pack=w.RoadPack(O/'TomskT7Roads.t5r');data=json.loads((O/'TomskT7Terrain.json').read_text('utf8'));idx={int(k):w.MeshHeightIndex(verify.decode(v)) for k,v in data.items()};ridx={}
 def sample(q):
  ids=w.cell_ids(w.cell_coords(q));ground=s.sample(q)['solid_y'];skin=np.full(len(q),np.nan)
  for i in np.unique(ids):
   sel=ids==i
   if int(i) in idx:ground[sel]=idx[int(i)].query(q[sel],tolerance=1e-5)
   if int(i) not in ridx:
    m=pack.mesh(int(i));tris=[x[ix] for x,ix in m[:3] if len(ix)];ridx[int(i)]=w.MeshHeightIndex(np.concatenate(tris) if tris else np.empty((0,3,3)))
   skin[sel]=ridx[int(i)].query(q[sel],tolerance=1e-5)
  return ground,skin
 report=[]
 for _,route in sorted(choices):
  bad=[]
  for x,y in zip(route,route[1:]):
   for t in restrictions:
    inc=t.get('incoming_motor_candidates',[]);out=t.get('outgoing_motor_candidates',[]);tag=t['tags'].get('restriction','')
    if x in inc and (t['status']!='resolved_node_candidates' or tag.startswith('no_') and y in out or tag.startswith('only_') and y not in out):bad.append((x,y,t['osm_relation'],tag))
  if bad:report.append(dict(arcs=route,turn_restriction_conflicts=bad));continue
  xy=[]
  for arc in route:
   e=edges[int(arc[:-1])];q=np.array(e['geometry_xz']);q=q if arc[-1]=='+' else q[::-1]
   if not xy:xy.extend(q)
   else:assert np.linalg.norm(np.array(xy[-1])-q[0])<.01;xy.extend(q[1:])
  # Start/end 10m inside road, avoiding exactly on junction stop line.
  ss,q=verify.interp_path(fillet(xy),.5);keep=(ss>=10)&(ss<=ss[-1]-10);q=q[keep];ss=ss[keep];ss-=ss[0];t=np.gradient(q,axis=0);u=t/np.linalg.norm(t,axis=1)[:,None];n=np.c_[-u[:,1],u[:,0]];pts=(q[:,None,:]+n[:,None,:]*np.array([-0.8,0,0.8])[None,:,None]).reshape(-1,2);g,r=sample(pts);valid=np.isfinite(g)&np.isfinite(r)&(abs(r-g-.018)<.035)
  row=dict(arcs=route,turn_restriction_conflicts=[],edges=[int(z[:-1]) for z in route],distance_m=float(ss[-1]),probes=len(valid),valid_probes=int(valid.sum()),sectors=sorted(set(w.cell_ids(w.cell_coords(q)).tolist())),bad_xz=pts[~valid][:20].tolist());report.append(row);print('NETWORK ROUTE',row,flush=True)
  if valid.all():
   fixture=dict(label='Аркадия Иванова — Нахимова, связанный маршрут',path_xz=q.tolist(),s_m=ss.tolist(),distance_m=float(ss[-1]),edges=row['edges'],sectors=row['sectors'],yaw_rad=math.atan2(-u[0,0],-u[0,1]),route_probes=len(valid));(O/'network-fixture.json').write_text(json.dumps(fixture,ensure_ascii=False),encoding='utf8');break
 (O/'network-route-review.json').write_text(json.dumps(report,indent=2,ensure_ascii=False),encoding='utf8')
if __name__=='__main__':main()
