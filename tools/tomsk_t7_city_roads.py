"""City-scale read-only road and motor-source QA. Never writes runtime or T6."""
import sys,json,gzip,math,collections,hashlib,time
from pathlib import Path
import numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'))
import tomsk_t7_world_patch as w
from tomsk_t7_verify_district import decode
from audit_road_pack import RoadPack,border_edges,merge_intervals,intersect_intervals,difference_intervals,length_intervals,h_on_edge
from shapely.geometry import LineString,Point
import shapely as S
O=ROOT/'build/tomsk_t7_city_roads';G=ROOT/'godot/game/world/tomsk';ST=w.OUT.parent/'patch-district-opt'
def read(p):return json.loads(Path(p).read_text('utf8'))
def save(p,a):Path(p).write_text(json.dumps(a,ensure_ascii=False,indent=2,allow_nan=False),encoding='utf8')
def qstats(x):
 a=np.asarray(x);a=a[np.isfinite(a)]
 return dict(n=len(a),p50=float(np.quantile(a,.5)),p95=float(np.quantile(a,.95)),p99=float(np.quantile(a,.99)),max=float(a.max())) if len(a) else dict(n=0)
def payload(a,i):
 off,n,*_=a.desc[i];return a.blob[off:off+n] if off else b''
def source_label(e,tags):return dict(edge_id=e['id'],osm_way=e['way_id'],name=tags.get(str(e['way_id']),{}).get('name'),highway=e['classification']['highway'],width_m=e['classification'].get('width_candidate_m'),structure=e['classification']['structure'],length_m=e['length_m'])
def main():
 t0=time.time();O.mkdir(exist_ok=True)
 s=w.Surfaces(use_t5_bridge=True);base=RoadPack();new=RoadPack(ST/'TomskT7Roads.t5r')
 t6=read(ROOT/'docs/tomsk-t6/final-road-pack-independent.json')
 bd=read(ROOT/'docs/tomsk-t6/final-road-support-boundary-independent.json')
 assert w.sha(base.path)==t6['runtime_road_pack_sha256']==bd['road_pack_sha256']
 inst=ROOT/'build/tomsk_t7_patch_world/project/game/world/tomsk'
 assert w.sha(new.path)==w.sha(inst/'TomskT7RoadsDistrictOpt.t5r')
 assert w.sha(G/'TomskRoadGraph.t5g')==w.sha(inst/'TomskRoadGraph.t5g')
 phys={int(k):w.MeshHeightIndex(decode(v)) for k,v in read(ST/'TomskT7Terrain.json').items()}
 vis={int(k):w.MeshHeightIndex(decode(v)) for k,v in read(ST/'TomskT7TerrainVisual.json').items()}
 changed=[i for i in range(base.nt) if payload(base,i)!=payload(new,i)]
 assert set(changed)==set(phys)==set(vis)
 assert not any(i in s.bridge_sectors for i in changed)
 def ground(q,sector=None):
  q=np.asarray(q);h=s.sample(q,include_water=False)['solid_y']
  ids=w.cell_ids(w.cell_coords(q))
  if sector is not None: ids=np.full(len(q),sector)
  for i in np.unique(ids):
   if int(i) in phys:
    k=ids==i;v=phys[int(i)].query(q[k],tolerance=1e-5);fallback=h[k];h[k]=np.where(np.isfinite(v),v,fallback)
  return h
 # Re-check all changed packed groups against actual terrain; unchanged cells
 # inherit full-city independent T6 proof only after payload/SHA comparison.
 geo=[];seam_edges={};fixtures=[]
 def get_seams(i):
  if i not in seam_edges:
   org=w.ORIGIN+w.TILE*np.array([i%40,i//40]);span=np.minimum(w.TILE,[19827.137455,21293.931121]-np.array([i%40,i//40])*w.TILE)
   z=collections.defaultdict(list)
   if new.desc[i][0]:
    for j,(p,ix) in enumerate(new.mesh(i)):
     if j>=3:continue
     for side,vv in border_edges(p[ix],org,span,j).items():z[side].extend(vv)
   seam_edges[i]=dict(z)
  return seam_edges[i]
 allres=[]
 for i in changed:
  counters=collections.Counter();errs=[];areas=[];maxs=0
  for group,(p,ix) in enumerate(new.mesh(i)):
   if not len(ix):continue
   tri=p[ix];xz=tri[:,:,[0,2]]
   det=w.cross(xz[:,1]-xz[:,0],xz[:,2]-xz[:,0])
   counters['triangles']+=len(ix);counters['degenerate']+=int((abs(det)<1e-10).sum());counters['wrong_winding']+=int((det<-1e-9).sum())
   if group>=3:continue
   tris=S.polygons(xz[abs(det)>1e-10]);area=float(S.area(tris).sum());union=S.union_all(tris);maxs=max(maxs,area-union.area);areas.append(union)
   for label,q in [('vertex',p),('centroid',tri.mean(axis=1))]:
    y=ground(q[:,[0,2]],i);res=q[:,1]-y-.018
    counters[label+'_probes']+=len(q);counters[label+'_missing']+=int((~np.isfinite(y)).sum());counters[label+'_gt5mm']+=int((abs(res)>.005).sum());counters[label+'_gt35mm']+=int((abs(res)>.035).sum())
    errs.extend(abs(res[np.isfinite(res)]).tolist())
    for k in np.flatnonzero((~np.isfinite(res))|(abs(res)>.035))[:20]:
     fixtures.append(dict(kind='changed_road_height',sector=i,group=group,probe=label,xz=q[k,[0,2]].tolist(),road_y=float(q[k,1]),actual_ground_y=float(y[k]) if np.isfinite(y[k]) else None))
   cent=tri.mean(axis=1);y=vis[i].query(cent[:,[0,2]],tolerance=1e-5)
   if len(y):counters['visual_terrain_missing']+=int((~np.isfinite(y)).sum());counters['road_visual_terrain_gt35mm']+=int((abs(cent[:,1]-y-.018)>.035).sum())
  allres+=errs;geo.append(dict(sector=i,counts=dict(counters),absolute_support_residual_m=qstats(errs),max_within_group_projection_dup_m2=maxs,inter_group_projection_dup_m2=max(0.,sum(a.area for a in areas)-S.union_all(areas).area)))
 seams=[];unique=set()
 for i in changed:
  for adj,a,b,axis in [(i+1,'e','w',0),(i-1,'w','e',0),(i+40,'s','n',1),(i-40,'n','s',1)]:
   if not 0<=adj<base.nt or (axis==0 and i//40!=adj//40):continue
   kk=tuple(sorted([i,adj]))
   if kk in unique:continue
   unique.add(kk);aa=get_seams(i).get(a,[]);bb=get_seams(adj).get(b,[])
   if not aa and not bb:continue
   x,y=merge_intervals(aa),merge_intervals(bb);ints=intersect_intervals(x,y)
   unmatched=length_intervals(difference_intervals(x,y))+length_intervals(difference_intervals(y,x));maxe=0.;n=0
   for lo,hi in ints:
    ss=[(lo+hi)/2,lo+min(.01,(hi-lo)/4),hi-min(.01,(hi-lo)/4)]
    ss += [z for r in aa+bb for z in r[:2] if lo+.001<z<hi-.001]
    for v in ss:
     ha=h_on_edge(aa,v);hb=h_on_edge(bb,v)
     if not ha or not hb:continue
     step=min(abs(p[0]-q[0]) for p in ha for q in hb);maxe=max(maxe,step);n+=1
     if step>.005:
      line=w.ORIGIN[axis]+w.TILE*((i%40 if axis==0 else i//40)+(a in ('e','s')))
      xy=[float(line),v] if axis==0 else [v,float(line)]
      fixtures.append(dict(kind='seam_vertical',sector=i,adjacent=adj,xz=xy,step_m=step))
   seams.append(dict(sector=i,adjacent=adj,side=a,matched_coverage_m=length_intervals(ints),unmatched_m=unmatched,probes=n,max_step_m=maxe))
 print('mesh changed',changed,'seams',len(seams),'fixture',len(fixtures),flush=True)
 edges=json.load(gzip.open(ROOT/'build/tomsk_t5_prep/graph/edges.json.gz','rt',encoding='utf8'));tags=json.load(gzip.open(ROOT/'build/tomsk_t5_prep/graph/source-way-tags.json.gz','rt',encoding='utf8'))
 overlay=read(G/'TomskT6GraphOverlay.json');blocked={r['source_edge_id'] for r in overlay['road_semantic_overrides']};derives={r['source_edge_id'] for r in overlay['derived_parts']}
 motor=[e for e in edges if e['classification']['kind']=='motor'];pub=[e for e in motor if e['classification']['motor_candidate_public']]
 strict=[e for e in pub if e['classification']['structure']=='at_grade' and e['id'] not in blocked]
 print('source motor',len(motor),'public',len(pub),'strict',len(strict),flush=True)
 # Directed connectivity ignoring turn restrictions and grade not legal certification.
 def components(rows,derived):
  er=[]
  for e in rows:
   if derived and e['id'] in derives:continue
   er.append(e)
  if derived:er.extend([d|{'length_m':d['length_m']} for d in overlay['derived_parts'] if d['source_edge_id'] in {e['id'] for e in rows}])
  nodes=sorted({n for e in er for n in (e['u'],e['v'])});nid={n:i for i,n in enumerate(nodes)};ii=[];jj=[]
  for e in er:
   u,v=nid[e['u']],nid[e['v']];dr=e['classification']['oneway_motor']
   if dr>=0:ii.append(u);jj.append(v)
   if dr<=0:ii.append(v);jj.append(u)
  m=coo_matrix((np.ones(len(ii),np.uint8),(ii,jj)),shape=(len(nodes),len(nodes))).tocsr()
  ret={}
  for mode in ('weak','strong'):
   nc,lab=connected_components(m,directed=True,connection=mode);count=np.bincount(lab);lens=np.zeros(nc);ec=np.zeros(nc,int)
   for e in er:
    u,v=nid[e['u']],nid[e['v']]
    if lab[u]==lab[v]:lens[lab[u]]+=e['length_m'];ec[lab[u]]+=1
   top=np.argsort(lens)[::-1][:12]
   ret[mode]=dict(components=int(nc),largest_by_length_m=[dict(nodes=int(count[k]),internal_edges=int(ec[k]),internal_length_m=float(lens[k])) for k in top],largest_node_count=int(count.max()),largest_internal_length_pct=float(lens[top[0]]/sum(e['length_m'] for e in er)*100))
  return dict(nodes=len(nodes),edges=len(er),length_m=float(sum(e['length_m'] for e in er)),directed_arcs=len(ii),**ret)
 conn={'all_public_source':components(pub,False),'strict_at_grade_no_overlay_blocks':components(strict,True)}
 coords={};node_err=[];maxnode=0.
 for e in edges:
  for n,q in ((e['u'],e['geometry_xz'][0]),(e['v'],e['geometry_xz'][-1])):
   if n in coords:
    d=math.dist(q,coords[n]);maxnode=max(maxnode,d)
    if d>.001:node_err.append(dict(node=n,xz=q,previous=coords[n],distance_m=d,edge=e['id']))
   else:coords[n]=q
 # Proper XY crossings only (not line endpoint touches or overlap); never weld automatically.
 lines=np.array([LineString(e['geometry_xz']) for e in strict],object);tree=S.STRtree(lines)
 iq,jq=tree.query(lines,predicate='crosses');crossings=[]
 for i,j in zip(iq,jq):
  if i>=j:continue
  a,b=strict[i],strict[j]
  if {a['u'],a['v']}&{b['u'],b['v']}:continue
  g=lines[i].intersection(lines[j]);pt=g.representative_point()
  ga=source_label(a,tags);gb=source_label(b,tags)
  crossings.append(dict(a=ga,b=gb,xz=[pt.x,pt.y],known_derived_overlay=a['id'] in derives and b['id'] in derives))
 print('connectivity',conn,'crossings',len(crossings),flush=True)
 # Full-city 6m-maximum spacing: center + two cross-section points at ±40%
 # candidate width. No claim measured road width; record by source and actual
 # group. Center and side rows from same edge; sample interiors to avoid endpoints.
 pts=[];eid=[];kind=[];meters=[];rowwidth=[]
 for e in strict:
  p=np.asarray(e['geometry_xz'],float);v=np.diff(p,axis=0);L=np.linalg.norm(v,axis=1);valid=L>1e-6
  if not valid.all():p=np.r_[p[:1],p[1:][valid]];v=np.diff(p,axis=0);L=np.linalg.norm(v,axis=1)
  if len(L)==0:continue
  ss=np.r_[0,np.cumsum(L)];N=max(1,int(math.ceil(ss[-1]/6.)));rr=(np.arange(N)+.5)*ss[-1]/N
  j=np.minimum(np.searchsorted(ss[1:],rr,side='right'),len(L)-1);d=v[j]/L[j,None];q=p[j]+d*(rr-ss[j])[:,None]
  normal=np.c_[-d[:,1],d[:,0]];width=float(e['classification']['width_candidate_m']);offs=np.array([0.,-.4*width,.4*width])
  qq=(q[:,None,:]+normal[:,None,:]*offs[None,:,None]).reshape(-1,2)
  pts.extend(qq.tolist());eid.extend([e['id']]*len(qq));kind.extend(np.tile([0,1,2],N));meters.extend(np.repeat(rr,3));rowwidth.extend([width]*len(qq))
 q=np.asarray(pts);eids=np.asarray(eid,np.int32);kind=np.asarray(kind,np.int8);meters=np.asarray(meters);ids=w.cell_ids(w.cell_coords(q))
 # Coverage categories: ordinary motor mesh, review/foot mesh only, no skin.
 # At-grade terrain support is separate; actual road center may be excluded by
 # a wet/solid/owner mask, so raw coverage failure is never proof of bug.
 code=np.zeros(len(q),np.int8);dy=np.full(len(q),np.nan);solid=np.full(len(q),np.nan);water=np.full(len(q),np.nan)
 city=np.asarray(S.intersects_xy(s.city,q[:,0],q[:,1]),bool)
 allsec=sorted(np.unique(ids).tolist())
 order=np.argsort(ids,kind='stable');so=ids[order];cuts=np.r_[0,np.flatnonzero(np.diff(so))+1,len(so)]
 for k,(a,b) in enumerate(zip(cuts[:-1],cuts[1:])):
  ii=order[a:b];id=int(ids[ii[0]])
  loc=q[ii]
  y=ground(loc);solid[ii]=y
  # wet polygon membership enough; no assumed underwater support.
  wet=S.intersects_xy(s.wet,loc[:,0],loc[:,1]);water[ii]=np.where(wet,1,np.nan)
  if 0<=id<new.nt and new.desc[id][0]:
   meshes=new.mesh(id);ys=[]
   for gi in range(3):
    p,ix=meshes[gi]
    ys.append(w.MeshHeightIndex(p[ix]).query(loc,tolerance=1e-5) if len(ix) else np.full(len(ii),np.nan))
   z=np.array(ys);valid=np.isfinite(z);has=valid.any(axis=0)
   sel=np.argmax(valid,axis=0);code[ii[has]]=sel[has]+1
   dy[ii[has]]=z[sel[has],np.arange(len(ii))[has]]-y[has]-.018
  if k%100==0:print('coverage sectors',k,'/',len(cuts)-1,'samples',len(q),flush=True)
 # Edge-level coverage summaries; raw missing center within city + dry is highest priority.
 lookup={e['id']:e for e in strict};counter=collections.Counter();bad=[];nwidth=[]
 for tp,m in [('center',kind==0),('lateral_40pct',kind!=0)]:
  counter[tp+'_probes']=int(m.sum())
  for i,n in enumerate(('no_skin','motor_skin','pedestrian_skin','review_skin')):counter[tp+'_'+n]=int(((code==i)&m).sum())
  counter[tp+'_dry_inside_missing_skin']=int(((code==0)&m&city&~np.isfinite(water)).sum())
  counter[tp+'_no_physical_support']=int((~np.isfinite(solid[m])).sum())
  counter[tp+'_residual_gt35mm']=int((abs(dy[m])>.035).sum())
  counter[tp+'_outside_city']=int((~city[m]).sum());counter[tp+'_inland_wet']=int(np.isfinite(water[m]).sum())
 missing=(kind==0)&(code!=1)&city&~np.isfinite(water)
 unique_counts=np.bincount(eids[kind==0],minlength=len(edges));miss_counts=np.bincount(eids[missing],minlength=len(edges))
 for idx in np.flatnonzero(miss_counts>0):
  oo=np.flatnonzero(missing&(eids==idx));e=lookup[idx];row=source_label(e,tags)
  row.update(center_probes=int(unique_counts[idx]),center_nonmotor_dry_inside=int(miss_counts[idx]),fraction=float(miss_counts[idx]/unique_counts[idx]),missing_m_estimate=float(e['length_m']*miss_counts[idx]/unique_counts[idx]),codes=dict(collections.Counter(map(str,code[oo]))),first_xz=q[oo[0]].tolist(),source_flags=e['flags'],source_conflicts=e['conflicts'],all_sample_xz=q[oo].tolist())
  bad.append(row)
 bad.sort(key=lambda r:r['missing_m_estimate'],reverse=True)
 # Candidate width source quality; no automatic width rewrite.
 width_sources=collections.Counter(e['classification']['width_source'] for e in motor)
 for e in motor:
  width=e['classification']['width_candidate_m'];lanes=e['classification'].get('lanes_osm')
  if width<2.1 or width>22. or (lanes and width/lanes<2.2):
   row=source_label(e,tags);row.update(lanes=lanes,width_source=e['classification']['width_source'],source_tags={k:v for k,v in tags.get(str(e['way_id']),{}).items() if k in ('width','lanes','highway','name','width:lanes')},xz=e['geometry_xz'][0])
   nwidth.append(row)
 for row in bad[:60]:
  fixtures.append(dict(kind='motor_center_no_motor_skin',edge=row['edge_id'],osm_way=row['osm_way'],xz=row['first_xz'],fraction=row['fraction'],codes=row['codes']))
 report=dict(status='GRAPH_AND_ROAD_QA_NOT_NAV_CERTIFICATION',road_base_sha=w.sha(base.path),road_runtime_sha=w.sha(new.path),graph_sha=w.sha(G/'TomskRoadGraph.t5g'),source_edges_sha=w.sha(ROOT/'build/tomsk_t5_prep/graph/edges.json.gz'),overlay_sha=w.sha(G/'TomskT6GraphOverlay.json'),terrain_physics_sha=w.sha(ST/'TomskT7Terrain.json'),terrain_visual_sha=w.sha(ST/'TomskT7TerrainVisual.json'),t6_full_city_previous_gate=dict(road_counts=t6['road_counts'],max_errors=t6['max_errors'],errors=t6['errors'],boundary_counts=bd['counts'],max_triangle_gap_after_1_5mm_buffer_m2=bd['max_triangle_gap_after_1_5mm_buffer_m2']),unchanged_payload_sectors=base.nt-len(changed),changed_owners=changed,actual_changed_geometry=geo,changed_support_error_m=qstats(allres),changed_seams=seams,motor_source=dict(edges=len(motor),public_candidates=len(pub),strict_candidates=len(strict),source_length_m=float(sum(e['length_m'] for e in motor)),structure_counts=dict(collections.Counter(e['classification']['structure'] for e in motor)),public_structure_counts=dict(collections.Counter(e['classification']['structure'] for e in pub)),width_sources=dict(width_sources),overlay_blocked_motor_count=sum(e['id'] in blocked for e in motor),explicit_bridge_candidate_unresolved_count=sum(e['classification']['structure']=='bridge_unknown' for e in pub),width_candidate_m=qstats([e['classification']['width_candidate_m'] for e in motor])),connectivity=conn,source_endpoint_coord_max_delta_m=maxnode,source_endpoint_coordinate_mismatches=node_err,xy_proper_crossings_count=len(crossings),xy_crossings=crossings,coverage_counts=dict(counter),coverage_residual_m=qstats(abs(dy)),edges_with_nonmotor_center_coverage_dry_inside=len(bad),coverage_candidate_rows=bad,width_review_rows=nwidth,fixture_count=len(fixtures),elapsed_s=time.time()-t0,qualification='Source candidate motor geometry, graph topology ignoring legal turn restrictions and clearance; sample spacing <=6m and lateral ±40% candidate width. Missing motor skin may be intended review/clip/alternate coverage. Unresolved structures not automatically navigable. T6 full mesh gate inherited only for unchanged exact owner payloads. Do not join crossings or modify widths automatically without source evidence.')
 save(O/'city-road-report.json',report);save(O/'city-road-fixtures.json',dict(probes=fixtures));np.savez_compressed(O/'coverage-probes.npz',xz=q,edge=eids,kind=kind,arc_m=meters,sector=ids,skin_code=code,skin_support_residual=dy,solid_y=solid,wet=np.isfinite(water),inside_city=city)
 print(json.dumps({k:v for k,v in report.items() if k not in ('coverage_candidate_rows','xy_crossings','width_review_rows','actual_changed_geometry','changed_seams','source_endpoint_coordinate_mismatches')},ensure_ascii=True,indent=2),flush=True)
if __name__=='__main__':main()

