import csv,json,gzip,pathlib,collections,sys,math
from pipeline import *
GRAF=HERE/'graph'
P=HERE/'review';P.mkdir(exist_ok=True)
edges=json.load(gzip.open(GRAF/'edges.json.gz','rt',encoding='utf8'));nodes=json.load(gzip.open(GRAF/'nodes.json.gz','rt',encoding='utf8'))
tags=json.load(gzip.open(GRAF/'source-way-tags.json.gz','rt',encoding='utf8'))
turns=json.load(gzip.open(GRAF/'turn-restrictions.json.gz','rt',encoding='utf8'))
def ll(x,z):
 a,b=proj(x+CENTER[0],CENTER[1]-z,inverse=True);return [round(float(a),9),round(float(b),9)]
def tolon(g):
 return shapely.transform(g,lambda x: np.array([ll(*p) for p in x]))
def geom(g):return json.loads(shapely.to_geojson(g))
def add(issues,e,reason,priority,g,details=None):
 if g.is_empty:return
 pt=g.representative_point();issue={'edge':e['id'],'osm_way':e['way_id'],'reason':reason,'priority':priority,'road_class':e['classification']['highway'],'width_candidate_m':e['classification']['width_candidate_m'],'width_source':e['classification']['width_source'],'structure':e['classification']['structure'],'representative_world_xz':[round(pt.x,4),round(pt.y,4)],'representative_lonlat':ll(pt.x,pt.y),'geometry_xz':geom(g)}
 if details:issue['details']=details
 issues.append(issue)
def main():
 issues=[]
 for e in edges:
  fs=e['flags']
  if not fs:continue
  ln=LineString(e['geometry_xz']);k=e['classification'];fp=ln.buffer(k['width_candidate_m']/2,cap_style='flat',join_style='round')
  if 'water_overlap_review' in fs:
   for i in wet_tree.query(fp,predicate='intersects'):
    p=fp.intersection(wet_shapes[i]);c=ln.intersection(wet_shapes[i])
    if p.area<=.01 and c.length<=.05:continue
    add(issues,e,'water_overlap','P0' if k['structure']=='at_grade' else 'P1',p if p.area>.01 else c,{'osm_water_feature':FEATURES[i]['id'],'footprint_overlap_m2':round(p.area,3),'centerline_overlap_m':round(c.length,3),'candidate_only':True})
  if 'building_footprint_overlap_review' in fs:
   for i in bt.query(fp,predicate='intersects'):
    p=fp.intersection(BLD[i]);c=ln.intersection(BLD[i])
    if p.area<=.01:continue
    add(issues,e,'building_overlap','P0' if c.length>1 and k['structure']=='at_grade' else 'P1',p,{'t4_osm_id':blid[i],'footprint_overlap_m2':round(p.area,3),'centerline_overlap_m':round(c.length,3),'candidate_only':True})
  for f in fs:
   if f.endswith('_unknown') or f=='area_not_line':
    add(issues,e,f,'P0' if k['kind']=='motor' else 'P1',ln,{'claim':'Vertical placement or area support not inferred; no candidate deck','explicit_osm_tags':{x:tags[str(e['way_id'])].get(x) for x in ('bridge','tunnel','layer','covered','ford','area','ele','incline','maxheight')}})
  if 'endpoint_grade_infeasible' in fs:
   add(issues,e,'endpoint_grade_infeasible','P1',ln,{'raw_endpoint_grade':e['profile_stats']['terrain_endpoint_grade'],'candidate_grade_cap':e['profile_stats']['candidate_grade_cap']})
  for flag,reason,priority,limit,dtmindex in [('cut_fill_gt1p5m','cut_fill_delta','P1',1.5,3),('model_delta_gt8m','terrain_model_disagreement','P2',8.,4)]:
   if flag not in fs:continue
   ps=[r for r in e['profile'] if r[dtmindex] is not None and abs(r[dtmindex]-r[2])>limit]
   if ps:
    for r in ps:add(issues,e,reason,priority,Point(r[0],r[1]),{'terrain_y':r[2],'comparison_y':r[dtmindex],'difference_m':round(r[dtmindex]-r[2],3),'not_survey':True})
  if 'independent_altimetry_discrepancy_zone' in fs:
   g=ln.intersection(Point(*OUTLIER).buffer(200))
   add(issues,e,'independent_altimetry_discrepancy_zone','P0',g,{'site_lonlat':[85.0416,56.5430],'r_m':200,'NASA ATL08':'two segments independent ~43 m apart, residual T2 +16.2 & +18.1 m; GEDTM30 also high; no forced grade'})
 cross=json.load(gzip.open(GRAF/'unshared-crossings.json.gz','rt',encoding='utf8'))
 for q in cross:
  e=edges[q['edge_a']];b=edges[q['edge_b']]
  g=shapely.from_geojson(q['geometry'])
  add(issues,e,q['kind'],'P1' if q['kind'].startswith('same_layer') else 'P2',g,{'other_edge':b['id'],'other_osm_way':b['way_id'],'other_structure':b['classification']['structure'],'never_auto_connect':True})
 for i,a in enumerate(issues):a['issue_id']=i
 counts=collections.Counter(a['reason'] for a in issues);pri=collections.Counter(a['priority'] for a in issues)
 zipj(P/'issues.json.gz',{'coordinate_system':'world X east Z south in m, origin as T1; each representative also lonlat WGS84','issues':issues})
 fc={'type':'FeatureCollection','features':[{'type':'Feature','geometry':geom(tolon(shapely.from_geojson(json.dumps(i['geometry_xz'])))),'properties':{k:v for k,v in i.items() if k!='geometry_xz'}} for i in issues]}
 zipj(P/'issues-wgs84.geojson.gz',fc)
 with (P/'issues.csv').open('w',newline='',encoding='utf-8-sig') as f:
  wr=csv.writer(f);wr.writerow(['issue_id','priority','edge','osm_way','reason','x','z','longitude','latitude','details'])
  for i in issues:wr.writerow([i['issue_id'],i['priority'],i['edge'],i['osm_way'],i['reason'],*i['representative_world_xz'],*i['representative_lonlat'],json.dumps(i.get('details',{}),ensure_ascii=False)])
 write(P/'summary.json',{'issue_count':len(issues),'distinct_edges_with_issues':len({e['edge'] for e in issues}),'by_reason':dict(counts),'by_priority':dict(pri),'note':'Candidate widths and DSM are not surveys; overlap results are geometry review, not confirmed defects. Unshared crossings intentionally never merged.'})
 print('ISSUE SUMMARY',dict(counts),dict(pri),flush=True)

def resolve_via():
 by=collections.defaultdict(list);by_start=collections.defaultdict(list)
 for e in edges:
  for a in arcs_for(e,'motor'):
   t=tuple(a)+(e['way_id'],);by[e['way_id']].append(t);by_start[e['way_id'],a[1]].append(t)
 stats=collections.Counter()
 for t in turns:
  if t['status']!='via_way_present_requires_sequence_solver':continue
  fw=[m['ref'] for m in t['members'] if m['role']=='from' and m['type']=='way'];vw=[m['ref'] for m in t['members'] if m['role']=='via' and m['type']=='way'];twids=[m['ref'] for m in t['members'] if m['role']=='to' and m['type']=='way']
  paths=[]
  for fr in fw:
   for f_arc in by[fr]:
    if not vw:continue
    starts=by_start[vw[0],f_arc[2]]
    for s in starts:
     q=collections.deque([(0,s[2],[f_arc[0],s[0]])]);visited=set()
     while q and len(visited)<1500:
      ii,node,path=q.popleft();state=(ii,node)
      if state in visited:continue
      visited.add(state)
      if ii==len(vw)-1:
       for to in twids:
        for aa in by_start[to,node]:
         paths.append(path+[aa[0]])
       if len(paths)>=30:break
      else:
       for aa in by_start[vw[ii+1],node]:q.append((ii+1,aa[2],path+[aa[0]]))
      for aa in by_start[vw[ii],node]:
       if aa[0] not in path:q.append((ii,aa[2],path+[aa[0]]))
     if len(paths)>=30:break
    if len(paths)>=30:break
   if len(paths)>=30:break
  p=sorted(set(tuple(x) for x in paths))[:30]
  t['via_way_arc_candidates']=[list(a) for a in p]
  t['status']='resolved_via_way_candidate' if p else 'via_way_no_directed_motor_path_recheck'
  stats[t['status']]+=1
 zipj(P/'turn-restrictions-with-via.json.gz',turns)
 print('VIA RESOLUTION',dict(stats),flush=True)

if __name__=='__main__':main();resolve_via()
