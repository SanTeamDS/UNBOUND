"""Select diverse connected citywide walk-only test fixtures after strict policy and physical audit.
Dense .30m support checks, exact source joins; no live QA claim."""
import json,gzip,collections,math
from pathlib import Path
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t7_verify_district as vd
from tomsk_t7_city_walk_policy import O,inputs
from tomsk_t7_city_walk_support import sample_path
import shapely as S
from shapely.geometry import Polygon
def js(p):return json.loads(Path(p).read_text('utf8'))
def main():
 report=js(O/'city-walk-support-report.json');ST=w.OUT.parent/report['stage'];allowed=set(report['strict_walk_ids']);edges,tags,nodes,arcs,arc_ids=inputs();rr={r['edge']:r for r in json.load(gzip.open(O/'city-walk-edge-report.json.gz','rt',encoding='utf8'))};ridx={};surf=w.Surfaces(use_t5_bridge=True);pack=w.RoadPack(ST/'TomskT7Roads.t5r');pidx={int(k):w.MeshHeightIndex(vd.decode(v)) for k,v in js(ST/'TomskT7Terrain.json').items()}
 # Actual ground, using the T6 T3 surfaces and affected T7 sector planes.
 def sample(q):
  ids=w.cell_ids(w.cell_coords(q));v=surf.sample(q);ground=v['solid_y'].copy();skin=np.full(len(q),np.nan)
  for id in np.unique(ids):
   sel=ids==id;i=int(id)
   if i in pidx:ground[sel]=pidx[i].query(q[sel],tolerance=1e-5)
   if i not in ridx:
    m=pack.mesh(i) if pack.desc[i][0] else [];tr=[x[ix] for x,ix in m[:3] if len(ix)];ridx[i]=w.MeshHeightIndex(np.concatenate(tr) if tr else np.empty((0,3,3)))
   skin[sel]=ridx[i].query(q[sel],tolerance=1e-5)
  return ground,skin,v['wet']|v['ocean']|np.isfinite(v['water_y'])
 db=json.load(gzip.open(w.ROOT/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz','rt',encoding='utf8'));bg=[];bottom=[];top=[]
 for rows in db['tiles'].values():
  for r in rows:
   for s in r[-1]:
    if len(s)>4 and s[4]=='roof_surface_only':continue
    g=Polygon(s[2][0],s[2][1:])
    if g.is_valid and not g.is_empty:bg.append(g);bottom.append(s[0]);top.append(s[1])
 for a in js(w.ROOT/'build/tomsk_t7_pedestrian/extra-building-audit.json')['accepted_records']:
  if a.get('hoith_match') and a['hoith_match']['iou']<.98:bg.append(Polygon(a['rings_xz'][0],a['rings_xz'][1:]));bottom.append(a['bottom_m']);top.append(a['top_m'])
 bt=S.STRtree(bg);bottom=np.asarray(bottom);top=np.asarray(top)
 # Candidate exact two-edge joins; prefer long enough but manageable R4 test segments.
 adj=collections.defaultdict(list);arcdata={}
 for arc,u,v in arcs:
  eid=int(arc[:-1]);e=edges[eid]
  if eid not in allowed or rr[eid]['longitudinal_max_deg']>15 or rr[eid]['lateral_max_deg']>15 or not 12<=e['length_m']<=135:continue
  q=np.array(e['geometry_xz']);q=q if arc[-1]=='+' else q[::-1]
  L=np.linalg.norm(np.diff(q,axis=0),axis=1).sum()
  if L<1 or np.linalg.norm(q[-1]-q[0])/L<.96:continue
  adj[u].append(arc);arcdata[arc]=(u,v,q)
 candidates=collections.defaultdict(list)
 for a,(u,v,x) in arcdata.items():
  for b in adj[v]:
   if int(a[:-1])==int(b[:-1]):continue
   _,w0,y=arcdata[b];d0=x[-1]-x[-2];d1=y[1]-y[0]
   if np.linalg.norm(d0)<.01 or np.linalg.norm(d1)<.01 or np.dot(d0,d1)/np.linalg.norm(d0)/np.linalg.norm(d1)<math.cos(math.radians(30)):continue
   if np.linalg.norm(x[-1]-y[0])>.01:continue
   L=edges[int(a[:-1])]['length_m']+edges[int(b[:-1])]['length_m']
   if not 60<=L<=160:continue
   # independent geographical 2km by 2km block; prefer sector-crossing connected routes.
   c=w.cell_coords([x[0]])[0];block=(int(c[0]//4),int(c[1]//4));xy=np.r_[x,y[1:]]
   sect=sorted(set(w.cell_ids(w.cell_coords(xy)).tolist()));score=min(L,140)+(30 if len(sect)>1 else 0)
   candidates[block].append((score,a,b,xy,sect))
 fixture=[];review=[];used=set()
 # Broadly distributed groups: choose blocks largest geographic distance from prior
 # fixture centroids, then prioritize strong route types and actual cross-sector routes.
 chosen_blocks=[];remaining=set(candidates)
 while remaining and len(fixture)<10:
  if not chosen_blocks:bl=max(remaining,key=lambda q:max(x[0] for x in candidates[q]))
  else:bl=max(remaining,key=lambda q:(min((q[0]-x[0])**2+(q[1]-x[1])**2 for x in chosen_blocks),max(x[0] for x in candidates[q])))
  remaining.remove(bl)
  for score,a,b,xy,sect in sorted(candidates[bl],key=lambda x:-x[0])[:16]:
   ee=[int(a[:-1]),int(b[:-1])]
   if any(i in used for i in ee):continue
   curve=[xy[0]]
   for i in range(1,len(xy)-1):
    x,y,z=xy[i-1:i+2];u=y-x;v=z-y;L0=np.linalg.norm(u);L1=np.linalg.norm(v);d=min(.35,L0*.2,L1*.2)
    if d<.08:curve.append(y);continue
    A=y-u/L0*d;B=y+v/L1*d;tt=np.linspace(0,1,5)[:,None];curve.extend((1-tt)**2*A+2*(1-tt)*tt*y+tt**2*B)
   curve.append(xy[-1]);ss,q,tang=sample_path(np.asarray(curve),.30);keep=(ss>=1)&(ss<=ss[-1]-1);q=q[keep];ss=ss[keep];ss-=ss[0];tang=tang[keep];n=np.c_[-tang[:,1],tang[:,0]]
   pts=(q[:,None,:]+n[:,None,:]*np.array([-.30,0,.30])[None,:,None]).reshape(-1,2);g,skin,wet=sample(pts);body=np.zeros(len(pts),bool);hit=bt.query(S.points(pts),predicate='intersects')
   if len(hit[0]):
    a0,k=hit;occupied=np.isfinite(g[a0])&(bottom[k]<=g[a0]+1.8)&(top[k]>=g[a0]+.15);body[a0[occupied]]=True
   valid=np.isfinite(g)&np.isfinite(skin)&~wet&~body&(abs(skin-g-.018)<.035)
   gc=g.reshape(-1,3)[:,1];grade=np.abs(np.diff(gc))/np.maximum(np.diff(ss),1e-8);cross=np.abs(g.reshape(-1,3)[:,0]-g.reshape(-1,3)[:,2])/.6
   maxdeg=math.degrees(math.atan(max(float(np.nanmax(grade)),float(np.nanmax(cross)))))
   rec=dict(block=bl,arcs=[a,b],edges=ee,route_m=float(ss[-1]),probes=len(valid),valid_probes=int(valid.sum()),max_grade_deg=maxdeg,sectors=sect)
   review.append(rec)
   if not valid.all() or maxdeg>20:continue
   fixture.append(dict(label='Citywalk sectors '+','.join(map(str,sect)),path_xz=q.tolist(),s_m=ss.tolist(),distance_m=float(ss[-1]),edges=ee,arcs=[a,b],trail_edge=ee[-1],route_probes=len(valid),sectors=sorted(set(w.cell_ids(w.cell_coords(q)).tolist())),max_grade_deg=maxdeg,source_block=list(bl)));used.update(ee);chosen_blocks.append(bl);print('ROUTE',ee,sect,round(ss[-1],2),len(valid),round(maxdeg,3),flush=True);break
 (O/'city-walk-route-fixtures.json').write_text(json.dumps({'routes':fixture},indent=2),encoding='utf8')
 (O/'city-walk-route-selection.json').write_text(json.dumps(dict(routes=len(fixture),distance_m=sum(r['distance_m'] for r in fixture),probes=sum(r['route_probes'] for r in fixture),review=review,policy='Dense sampled support/skin and dry unobstructed geometry, exact two source graph joins; route fixtures ready for actual independent R4/Jolt walking tests but not yet run.'),indent=2),encoding='utf8')
 print('TOTAL',len(fixture),sum(r['distance_m'] for r in fixture),sum(r['route_probes'] for r in fixture))
if __name__=='__main__':main()

