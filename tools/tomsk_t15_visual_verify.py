"""Audit runtime paint independently against T7 motor triangles, T11 crossings and source tags."""
import json,gzip,struct,hashlib,collections as C,math,re
import tomsk_t7_world_patch as w
import numpy as np
import shapely as S
from shapely.geometry import Point,LineString,Polygon
R=w.ROOT;O=R/'docs/tomsk-t15-visual';G=R/'build/tomsk_t5_prep/graph';T11=R/'docs/tomsk-t11-infrastructure';stage=w.OUT.parent/'patch-district-opt'
gz=lambda p:json.load(gzip.open(p,'rt',encoding='utf8'))
def main():
 j=json.loads((O/'TomskT15Paint.index.json').read_text('utf8'));report=json.loads((O/'T15-report.json').read_text('utf8'));b=(O/'TomskT15Paint.pack').read_bytes();assert hashlib.sha256(b).hexdigest()==j['sha256']
 a=gz(O/'T15-paint-evidence.json.gz');ee={x['edge_id']:x for x in a['edges']};graph={e['id']:e for e in gz(G/'edges.json.gz')};tags=gz(G/'source-way-tags.json.gz')
 for i,e in ee.items():
  g=graph[i];c=g['classification'];t=tags[str(g['way_id'])];assert t.get('surface')=='asphalt' and t.get('lane_markings')==(None if e['tier']==1 else 'yes') and c['kind']=='motor' and c['structure']=='at_grade'
  assert e['tier'] in (0,1) and int(t['lanes'])>1 and e['width_m']==c['width_candidate_m']
  wid=e['width_m'];lane=wid/int(t['lanes'])
  for offset in e['offsets_m']:
   assert abs(offset)<wid*.5-lane*.99
   if not c['oneway_motor']:
    backward=int(t.get('lanes:backward',int(t['lanes'])//2));assert abs(offset-(backward-int(t['lanes'])*.5)*lane)>.5
 cross=S.STRtree([Point(x['source_xz']).buffer(6.19) for x in gz(T11/'T11-evidence.json.gz') if x['kind'] in ('crossing','traffic_signals','stop','give_way')]);p=w.RoadPack(stage/'TomskT7Roads.t5r')
 bare=[]
 for e in graph.values():
  t=tags[str(e['way_id'])];c=e['classification']
  if c['kind']=='motor' and c.get('structure')=='at_grade' and t.get('surface') in ('gravel','ground','unpaved','compacted','dirt','pebblestone','grass','fine_gravel','sand','crushed_limestone','unhewn_cobblestone','wood') and len(e['geometry_xz'])>=2:bare.append(LineString(e['geometry_xz']).buffer((c.get('width_candidate_m') or 3)*.5+.24,quad_segs=2))
 naked=S.STRtree(bare)
 n=C.Counter();worst=0;bad=0;checks=0;crossing_hits=0;unpaved_hits=0;overlaps=0;total_overlap=0.;species=C.Counter();owner_counts=C.Counter();duplicate_examples=[]
 for k,r in sorted(j['sectors'].items(),key=lambda z:int(z[0])):
  c=int(k);off,l,n0,n1=r;raw=gzip.decompress(b[off:off+l]);assert struct.unpack_from('<4s2I',raw)==(b'T15P',n0,n1)
  arr=np.frombuffer(raw,'<f4',offset=12).reshape(-1,3,3).astype(float);assert len(arr)*3==n0+n1 and np.isfinite(arr).all();o=np.array([w.ORIGIN[0]+(c%w.COLS)*w.TILE,0,w.ORIGIN[1]+(c//w.COLS)*w.TILE]);arr+=o
  ids=a['owners'][str(c)][0]+a['owners'][str(c)][1];assert len(ids)==len(arr)
  for tier,ns in enumerate((n0//3,n1//3)):
   n[str(tier)]+=ns;lst=ids[:ns] if tier==0 else ids[n0//3:];assert all(ee[i]['tier']==tier for i in lst);owner_counts.update(lst)
  xy=arr[:,:,[0,2]];poly=S.polygons(xy);assert np.all(S.area(poly)>.00000001)
  crossing_hits+=len(cross.query(poly,predicate='intersects')[0]);unpaved_hits+=len(naked.query(poly,predicate='intersects')[0])
  ptree=S.STRtree(poly);ii,jj=ptree.query(poly,predicate='intersects');lt=ii<jj;ii=ii[lt];jj=jj[lt];inter=S.area(S.intersection(poly[ii],poly[jj]));valid=inter>1e-5
  overlaps+=sum(valid);total_overlap+=sum(inter[valid])
  if valid.any():duplicate_examples.extend([(c,int(ids[u]),int(ids[v]),float(area)) for u,v,area in zip(ii[valid][:3],jj[valid][:3],inter[valid][:3])])
  m,ix=p.mesh(c)[0];road=m[ix];rxy=road[:,:,[0,2]];st=S.STRtree(S.polygons(rxy));q=np.concatenate((arr.reshape(-1,3),arr.mean(axis=1)));pts=q[:,[0,2]];ii,jj=st.query(S.points(pts),predicate='dwithin',distance=.00025);t=road[jj];a0=rxy[jj,1]-rxy[jj,0];b0=rxy[jj,2]-rxy[jj,0];v=pts[ii]-rxy[jj,0];det=w.cross(a0,b0);valid=abs(det)>1e-12;zval=t[valid,0,1]+w.cross(v[valid],b0[valid])/det[valid]*(t[valid,1,1]-t[valid,0,1])+w.cross(a0[valid],v[valid])/det[valid]*(t[valid,2,1]-t[valid,0,1])+.027;delta=np.full(len(q),np.inf);np.minimum.at(delta,ii[valid],abs(q[ii[valid],1]-zval));bad+=sum(~np.isfinite(delta));worst=max(worst,float(delta[np.isfinite(delta)].max(initial=0)));checks+=len(q)
 print('paint',dict(n),'resid',worst,'unsupported',bad,'crossing',crossing_hits,'unpaved',unpaved_hits,'overlaps',overlaps,total_overlap,duplicate_examples[:10],flush=True)
 assert crossing_hits==0 and unpaved_hits==0 and bad==0 and worst<.0005
 assert overlaps==0,(overlaps,total_overlap,duplicate_examples[:10])
 assert all(owner_counts[i]==e['triangle_count'] for i,e in ee.items())
 u=lambda p:set(re.findall(r'uniform\s+\w+\s+(\w+)',p.read_text('utf8')))
 assert u(O/'TomskT15CityRoad.gdshader')==u(R/'docs/tomsk-t8-city-foundation/TomskT8CityRoad.gdshader')
 for path,sha in report['inputs'].items():assert hashlib.sha256((R/path).read_bytes()).hexdigest()==sha
 qa={'sectors':len(j['sectors']),'triangle_counts':dict(n),'points_checked':checks,'unsupported_points':int(bad),'worst_height_error_m':worst,'crossing_control_overlap':crossing_hits,'explicit_unpaved_overlap':unpaved_hits,'overlap_pairs_gt_1e5_m2':int(overlaps),'overlap_area_m2':float(total_overlap),'source_inputs_hashes_verified':len(report['inputs']),'T8_shader_uniforms_unchanged':True}
 (O/'T15-geometry-qa.json').write_text(json.dumps(qa,indent=2),encoding='utf8')
if __name__=='__main__':main()
