"""T18 citywide source-only yard geometry, private enclosure candidates and object anchors.
OSM ODbL evidence, BeamNG.Earth MIT design reference, no physics/traffic; current T16 read-only.
"""
from pathlib import Path
from collections import Counter,defaultdict
from functools import lru_cache
import sys,math,json,gzip,hashlib,struct,zlib
import tomsk_t10_yards as y
import tomsk_t10_streets as streets
from shapely.geometry import Polygon,LineString,Point,box
from shapely.strtree import STRtree
from shapely.ops import substring
import shapely as S
import numpy as np
from PIL import Image
w=y.w;p=y.p;R=y.R;D=R/'docs';O=D/'tomsk-t18-yards';RT=R/'godot/game/world/tomsk'
SRC=O/'yard-observations.osm.json.gz'
MAT={'asphalt':'asphalt','concrete':'concrete','concrete:plates':'concrete','paved':'paved','paving_stones':'pavers','sett':'pavers','cobblestone':'pavers','rubber':'rubber','tartan':'rubber','rubbercrumb':'rubber','acrylic':'rubber','sand':'sand','gravel':'gravel','fine_gravel':'gravel','compacted':'gravel','ground':'earth','earth':'earth','dirt':'earth','unpaved':'earth','woodchips':'woodchips'}
def js(path):return json.loads(Path(path).read_text('utf-8-sig'))
def query(tree,g,d=0):
 ix=tree.query(g,predicate='dwithin',distance=d) if d else tree.query(g,predicate='intersects')
 return list(tree.geometries[ix])
def poly(g):return p.fix(g)
def tree(x):return STRtree([v for v in x if not v.is_empty and v.area>1e-10])
def unpack_prior():
 out=[]
 for stem in ('TomskT10Streets','TomskT15Geometry','TomskT10Yards'):
  d=js(RT/(stem+'.index.json'));raw=(RT/(stem+'.pack')).read_bytes()
  if 'cells' in d:
   for sec,v in d['cells'].items():
    for o,n,_,c in v.values():
     q=np.frombuffer(gzip.decompress(raw[o:o+n]),'<f4').reshape(c,3,3).astype(float);out.extend(streets.polys(q))
  else:
   for sec,v in d['sectors'].items():
    origin=w.ORIGIN+500*np.array([int(sec)%40,int(sec)//40])
    for o,n,c in v.values():
     q=np.frombuffer(zlib.decompress(raw[o:o+n]),'<f4').reshape(c,3,3).astype(float);q[:,:,[0,2]]+=origin
     out.extend(streets.polys(q))
 return tree(out)
def number(v,default,lo,hi):
 try:return min(hi,max(lo,float(str(v).replace('m','').strip().replace(',','.'))))
 except (ValueError,TypeError):return default
def pointxy(el):
 a,b=p.loc(el['lon'],el['lat']);return np.array([float(a),float(b)])
def lines(el):
 if el['type']=='way' and len(el.get('geometry',[]))>=2:
  return [LineString(p.coords(el['geometry']))]
 if el['type']=='relation':
  return [LineString(p.coords(m['geometry'])) for m in el.get('members',[]) if len(m.get('geometry',[]))>=2]
 return []
class Ctx:
 def __init__(self):
  self.s=w.Surfaces(use_t5_bridge=True);self.rp=w.RoadPack(RT/'TomskT7RoadsDistrictOpt.t5r')
  self.patches={int(k):y.vd.decode(v) for k,v in js(RT/'TomskT7TerrainDistrictOptVisual.json').items()}
  self.curbs=js(RT/'TomskT7Curbs.json');self.extra=js(RT/'TomskT7ExtraBuildingsVisual.json');self.yards=js(RT/'TomskT7Courtyards.json')
  self.prior=unpack_prior();self.build=[];self.houses=[];self.houseid=[]
  for group in y.loadgz(D/'tomsk-t6/buildings-t6-integrated.odbl.json.gz')['tiles'].values():
   for r in group:
    for s in r[-1]:
     g=poly(Polygon(s[2][0],s[2][1:]));self.build.append(g)
     if r[9].get('building') in ('house','detached','semidetached_house','bungalow','cabin','residential','farm','terrace'):
      self.houses.append(g);self.houseid.append(r[0])
  self.bt=tree(self.build);self.ht=STRtree(self.houses);self.edges,self.rt,self.rids,_=y.roads.read_sources()
  self.tags=y.loadgz(R/'build/tomsk_t5_prep/graph/source-way-tags.json.gz');self.covids={r['source_edge_id'] for q in ('road_semantic_overrides','derived_parts') for r in js(RT/'TomskT6GraphOverlay.json').get(q,[])}
  self.patch_height={k:w.MeshHeightIndex(v) for k,v in self.patches.items()}
  self.nodes=y.loadgz(R/'build/tomsk_t5_prep/graph/nodes.json.gz');self.protected=tree([Point(r['xz']).buffer(.8 if r['tags'].get('barrier') or r['tags'].get('entrance') else 1.5) for r in self.nodes.values() if r['tags'].get('barrier') or r['tags'].get('entrance') or r['tags'].get('highway') in ('crossing','traffic_signals','steps','elevator')])
  self.t9_idx=js(RT/'TomskT9Cells.index.json')['cells'];self.t9_file=(RT/'TomskT9Cells.pack').open('rb');self.t11=y.loadgz(D/'tomsk-t11-infrastructure/TomskT11Data.json.gz')['cells']
  self.green=np.asarray(Image.open(RT/'TomskT9Green.png').convert('L'));self.dims=np.array([p.W,p.D]);self.wh=np.array([self.green.shape[1],self.green.shape[0]]);self.step=self.dims/self.wh
  partial=self.s.partial.tri;self.partial=partial;self.po=w.cell_ids(w.cell_coords(partial[:,:,[0,2]].mean(axis=1)))
 @lru_cache(maxsize=128)
 def old(self,sec):
  return streets.cached_obstacles(sec,self.rp,self.curbs,self.extra,self.yards)
 @lru_cache(maxsize=64)
 def terrain(self,sec):
  q=self.patches.get(sec)
  if q is None:q=w.grid_faces(self.s,sec) if self.s.flags[sec]==1 else self.partial[self.po==sec] if self.s.flags[sec]==2 else np.empty((0,3,3))
  pp=S.polygons(q[:,:,[0,2]]);ix=(S.area(pp)>1e-10)&S.is_valid(pp);return q[ix],STRtree(pp[ix])
 @lru_cache(maxsize=256)
 def props(self,k):
  rows=[];fs=[]
  if k in self.t9_idx:
   off,n,_=self.t9_idx[k];self.t9_file.seek(off);a=json.loads(gzip.decompress(self.t9_file.read(n)))
   for r in a:
    kind=r[1]
    if kind=='verge_grass':continue
    pt=np.array([r[2],r[4]])
    if kind.startswith('fence'):
     u=np.array([math.sin(r[6]),math.cos(r[6])]);g=LineString([pt-u*r[5]/2,pt+u*r[5]/2]).buffer(.18,cap_style='flat');fs.append(r)
    else:g=Point(pt).buffer(1.0 if kind=='bench' else .45)
    rows.append(g)
  for r in self.t11.get(k,[]):rows.append(Point(r[2],r[4]).buffer(.9))
  return rows,fs
 def prop_near(self,g):
  out=[]
  for k in y.ranges(*g.buffer(4).bounds):
   out.extend(q for q in self.props(k)[0] if q.intersects(g))
  return out
 def greenparts(self,g):
  lo=np.array(g.bounds[:2]);hi=np.array(g.bounds[2:]);a=np.maximum(0,np.floor((lo+self.dims/2)/self.step).astype(int));b=np.minimum(self.wh,np.ceil((hi+self.dims/2)/self.step).astype(int))
  if not (b>a).all():return []
  j,i=np.where(self.green[a[1]:b[1],a[0]:b[0]]>0)
  if not len(i):return []
  q=-self.dims/2+(np.stack([i+a[0],j+a[1]],axis=1))*self.step
  return list(S.box(q[:,0],q[:,1],q[:,0]+self.step[0],q[:,1]+self.step[1]))
 def actual_road(self,g):
  out=[]
  for sec in y.road_tiles(g.buffer(.12)):
   old=self.old(sec);out.extend(query(old,g,.08))
  return out
 def legal(self,g,source_road=True,green=False,way=None,props=True,protect=True):
  g=poly(g.intersection(self.s.city).intersection(self.s.shore))
  if g.is_empty:return g
  obs=query(self.bt,g,.12)+query(self.prior,g,.08)+self.actual_road(g)
  if self.s.wet.intersects(g):obs.append(self.s.wet.intersection(g.buffer(.2)))
  if source_road:
   ii=self.rt.query(g,predicate='dwithin',distance=.08)
   for i in ii:
    if way is None or self.edges[int(self.rids[i])]['way_id']!=way:obs.append(self.rt.geometries[i])
  if protect:obs+=query(self.protected,g,.08)
  if props:obs+=self.prop_near(g)
  if green:obs+=self.greenparts(g)
  if obs:g=poly(g.difference(S.union_all(obs).buffer(.075,quad_segs=2)))
  return g
 def height(self,q):
  q=np.asarray(q,dtype=float);h=self.s.sample(q)['solid_y'];cc=w.cell_ids(w.cell_coords(q))
  for sec in np.unique(cc):
   if int(sec) not in self.patches:continue
   sel=cc==sec;v=self.patch_height[int(sec)].query(q[sel],tolerance=1e-5);h[sel]=np.where(np.isfinite(v),v,h[sel])
  return h
def main():
 print('index main T16',flush=True);c=Ctx();rows=y.loadgz(SRC)['elements'];stats=Counter();evidence=[];anchors=[];surfaces=[];wall_segments=[];registry=[];occupied=[];bins=defaultdict(lambda:defaultdict(list));tri_count=Counter();surface_stats=Counter()
 # Exact covered areas, no unknown surface guessed.
 sites=[];res=[];fences=[];fenceids=[];walls=[];gates=[];equipment=[]
 for el in rows:
  t=el.get('tags',{});ident=y.key(el)
  if el['type']=='node':
   if t.get('barrier') in ('gate','lift_gate','swing_gate','kissing_gate','entrance','stile','turnstile'):gates.append(el)
   if t.get('playground') or t.get('fitness_station'):equipment.append(el)
   continue
  if t.get('barrier') in ('fence','wall','hedge'):
   for ln in lines(el):
    if ln.length<.1:continue
    fences.append(ln);fenceids.append(ident)
    if t['barrier']=='wall':walls.append((ident,t,ln))
   continue
  is_play=t.get('leisure') in ('pitch','playground','sports_centre','dog_park')
  is_area='area:highway' in t or (t.get('highway') and t.get('area')=='yes')
  is_res=t.get('landuse') in ('residential','allotments')
  if not (is_play or is_area or is_res):continue
  g=p.source_geom(el,stats)
  if g is None or g.is_empty:continue
  g=poly(g.intersection(c.s.city))
  if g.area<3:continue
  if is_res:res.append(g);continue
  if is_play:
   sites.append((ident,t,g));rep=g.representative_point()
   if not c.s.wet.intersects(rep): registry.append([ident,'play_zone',t.get('leisure'),t.get('surface'),[round(rep.x,3),round(rep.y,3)],round(g.area,2),'mapped extent, layout not surveyed'])
  mat=MAT.get(t.get('surface'))
  if mat is None:stats['unknown_or_vegetated_surface_not_painted']+=1;continue
  if t.get('location') in ('underground','rooftop','roof','overground') or t.get('layer','0') not in ('0','0.0') or t.get('level','0') not in ('0','0.0') or t.get('indoor','no')!='no' or t.get('covered','no')!='no':continue
  if is_play or is_area:
   safe=c.legal(g,green=True)
   if occupied:safe=poly(safe.difference(S.union_all([x for x in occupied if x.intersects(safe)])))
   if safe.area<max(2,min(6,g.area*.04)):stats['mapped_area_already_or_blocked']+=1;continue
   sid='surface:'+ident;surfaces.append((sid,mat,safe));occupied.append(safe);evidence.append({'id':sid,'source':ident,'kind':'mapped_play_surface' if is_play else 'mapped_area_surface','tags':t,'source_area':round(g.area,3),'safe_area':round(safe.area,3),'confidence':'mapped material, visual-only'})
   stats['new_mapped_play_surface' if is_play else 'new_mapped_area_surface']+=1
 print('mapped additional surfaces',len(surfaces),'play zones',len(sites),flush=True)
 ftr=STRtree(fences);rtr=tree(res);site_tree=tree([g for _,_,g in sites]);wall_seen=set()
 # All explicitly surfaced ways from this city are in the T5 graph. Audit visual support at several stations.
 edge_probe=defaultdict(list);eligible={}
 for eid,e in c.edges.items():
  t=c.tags.get(str(e['way_id']),{});cl=e['classification']
  if cl.get('structure')!='at_grade' or cl.get('kind') not in ('walk','motor') or e.get('flags') or eid in c.covids or t.get('area')=='yes' or t.get('surface') not in MAT or t.get('highway') not in ('path','footway','service','track','pedestrian') or t.get('access')=='no':continue
  if t.get('highway')=='service' and t.get('service') not in ('driveway','alley') and t.get('access')!='private':continue
  ln=LineString(e['geometry_xz'])
  if ln.length<3 or ln.length>300:continue
  pts=[ln.interpolate(f,normalized=True) for f in (.15,.35,.55,.75,.9)];mid=pts[2]
  if not len(rtr.query(mid,predicate='intersects')):continue
  eligible[eid]=(e,t,ln)
  for pt in pts:
   sec=int(w.cell_ids(w.cell_coords([[pt.x,pt.y]]))[0]);edge_probe[sec].append((eid,pt))
 counts=Counter()
 for sec,items in edge_probe.items():
  if sec<0 or sec>=c.rp.nt:continue
  tr=c.old(sec);pts=np.array([r[1] for r in items]);q=tr.query(pts,predicate='dwithin',distance=.12)
  for i in set(q[0]):counts[items[i][0]]+=1
 stats['audited_existing_internal_edges']=len(eligible);stats['already_rendered_or_partly']=sum(counts[e]>0 for e in eligible)
 for eid,(e,t,ln) in eligible.items():
  if counts[eid]!=0:continue
  width=max(.8,min(3.8,float(e['classification'].get('width_candidate_m') or 1.4)))
  g=ln.buffer(width/2,quad_segs=2,cap_style='flat')
  safe=c.legal(g,green=True,way=e['way_id'])
  if occupied:safe=poly(safe.difference(S.union_all([q for q in occupied if q.intersects(safe)])))
  if safe.area<g.area*.35 or safe.area<3:stats['unrendered_edges_unsafe_or_green']+=1;continue
  # Candidate is actual mapped alignment (never a guessed path), but deliberately not a replacement road or navigation edge.
  ident=f'path:{eid}';mat=MAT[t['surface']];surfaces.append((ident,mat,safe));occupied.append(safe)
  evidence.append({'id':ident,'source':'w'+str(e['way_id']),'edge':eid,'kind':'mapped_internal_path_missing_visual','tags':t,'source_area':round(g.area,3),'safe_area':round(safe.area,3),'confidence':'mapped alignment, visual patch; no graph alteration'})
  stats['mapped_internal_path_visuals']+=1
 print('internal edges',stats['audited_existing_internal_edges'],'new',stats['mapped_internal_path_visuals'],flush=True)
 # Existing T9 fence coverage is not copied. Closed fence curves provide enclosure evidence only.
 for el in rows:
  t=el.get('tags',{});ident=y.key(el)
  if t.get('barrier')!='fence' or el['type']!='way' or not len(el.get('geometry',[]))>=4 or el['geometry'][0]!=el['geometry'][-1]:continue
  g=p.source_geom(el,stats)
  if g is None or g.area<130 or g.area>2800 or not c.s.city.covers(g) or c.s.wet.intersects(g):continue
  if not len(rtr.query(g.representative_point(),predicate='intersects')) or len(site_tree.query(g,predicate='intersects')):continue
  ii=c.ht.query(g,predicate='intersects');houses=[int(j) for j in ii if g.covers(c.ht.geometries[j].representative_point())]
  if not 1<=len(houses)<=3:continue
  # Enclosure is surveyed fence, but yard use/layout is not. Keep proposals in registry, not hardscape.
  avail=c.legal(g.buffer(-1.3),green=False,props=True,protect=True)
  if avail.area<35:continue
  best=max(p.polylist(avail),key=lambda q:q.area)
  if best.area<20:continue
  q=S.maximum_inscribed_circle(best);pos=np.asarray(q.coords[0]);rad=float(q.length)
  if rad<1.6:continue
  registry.append([ident,'private_yard_candidate',None,None,[round(float(pos[0]),3),round(float(pos[1]),3)],round(g.area,2),'PROPOSAL: enclosed house plot; possible yard furnishing, not a surveyed yard feature',{'house_ids':[c.houseid[j] for j in houses],'clear_radius_m':round(rad,2)}]);stats['private_yard_candidates']+=1
 # Inventory already mapped fences without duplicating T9's panels.
 stats['mapped_fence_wall_hedge_lines']=len(fences)
 # Exact barrier=wall sections with separate estimated styling. Do not span roads/gates or copy T9 fences.
 blocked_gate=tree([Point(pointxy(e)).buffer(1.2) for e in gates if c.s.city.covers(Point(pointxy(e)))])
 surface_occ=tree(occupied);walls_by_cell=defaultdict(list)
 for ident,t,ln in walls:
  if t.get('wall')=='noise_barrier' or number(t.get('height'),1.0,0.,20.)>3.0:stats['unsupported_wall_shape']+=1;continue
  h=number(t.get('height'),1.0,.4,3.0);width=number(t.get('width'),.22,.13,.6);mat='wall_brick' if t.get('wall')=='brick' else 'wall_neutral';hits=0
  for sta in np.arange(0,ln.length,2.4):
   a=np.array(ln.interpolate(sta).coords[0]);b=np.array(ln.interpolate(min(sta+2.4,ln.length)).coords[0]);d=b-a;length=np.linalg.norm(d)
   if length<.45:continue
   if ln.interpolate((sta+min(sta+2.4,ln.length))/2).distance(LineString([a,b]))>.15:continue
   d/=length;n=np.array([-d[1],d[0]])*width*.5;foot=Polygon([a+n,b+n,b-n,a-n])
   if not c.s.city.covers(foot) or c.s.wet.intersects(foot) or len(blocked_gate.query(foot,predicate='intersects')):continue
   legal=c.legal(foot,green=False)
   if not legal.buffer(.002).covers(foot) or len(surface_occ.query(foot,predicate='intersects')):continue
   cells=list(y.ranges(*foot.bounds))
   if any(x.intersects(foot) and x.intersection(foot).area>.002 for k in cells for x in walls_by_cell[k]):continue
   for k in cells:walls_by_cell[k].append(foot)
   sid=f'wall:{ident}:{sta:.2f}';wall_segments.append((sid,mat,a,b,width,h,foot));hits+=1
   anchors.append([sid,ident,'wall_panel',a.round(3).tolist(),b.round(3).tolist(),width,h,'mapped alignment; height source' if t.get('height') else 'mapped alignment; proposed 1m height'])
  if hits:stats['wall_sources_rendered']+=1
 stats['wall_segments']=len(wall_segments)
 # Gate/entrance and explicitly mapped equipment anchors. No closed geometry across any access.
 for el in gates+equipment:
  pt=Point(pointxy(el))
  if not c.s.city.covers(pt) or c.s.wet.intersects(pt):continue
  t=el['tags'];ident=y.key(el);kind=t.get('barrier') or t.get('playground') or t.get('fitness_station')
  xy=np.array(pt.coords[0]);yaw=None;linked=None
  ii=ftr.query(pt,predicate='dwithin',distance=2.2)
  if len(ii):
   jj=min(ii,key=lambda k:fences[k].distance(pt));ln=fences[jj];sta=ln.project(pt);a=np.array(ln.interpolate(max(0,sta-.8)).coords[0]);b=np.array(ln.interpolate(min(ln.length,sta+.8)).coords[0]);delta=b-a
   if np.linalg.norm(delta)>.15:yaw=round(math.atan2(delta[0],delta[1]),5);linked=fenceids[jj]
  registry.append([ident,'gate_or_entrance' if t.get('barrier') else 'mapped_play_equipment',kind,None,xy.round(3).tolist(),None,'mapped point, keep passage open',{'yaw_from_near_fence':yaw,'fence_source':linked,'width_osm':t.get('width')}])
  stats['mapped_gate_anchors' if t.get('barrier') else 'mapped_play_equipment_anchors']+=1
  # Only mapped gates crossed by a mapped at-grade route and a nearby measured fence direction.
  # Two side posts, no closed leaf; no post is put on the path or an already emitted fence/pole.
  if t.get('barrier') not in ('gate','swing_gate') or yaw is None:continue
  direct=np.array([math.sin(yaw),math.cos(yaw)]);cand=[]
  for j in c.rt.query(pt,predicate='dwithin',distance=.8):
   e=c.edges[int(c.rids[j])];cl=e['classification']
   if cl.get('structure')!='at_grade' or cl.get('kind') not in ('motor','walk'):continue
   line=LineString(e['geometry_xz']);sta=line.project(pt);a=np.array(line.interpolate(max(0,sta-.8)).coords[0]);b=np.array(line.interpolate(min(line.length,sta+.8)).coords[0]);d=b-a
   if np.linalg.norm(d)<.15:continue
   d/=np.linalg.norm(d)
   if abs(d@direct)>.48:continue
   cand.append((line.distance(pt),e,d))
  if not cand:continue
  _,edge,route=min(cand,key=lambda q:q[0]);minimum=max(1.7,float(edge['classification'].get('width_candidate_m') or 1.4)+.48)
  width=number(t.get('width'),minimum,1.3,9.)
  width=max(minimum,width);posts=[]
  for side in (-1,1):
   pos=xy+direct*side*(width/2+.18);a=pos-direct*.10;b=pos+direct*.10;n=np.array([-direct[1],direct[0]])*.10
   foot=Polygon([a+n,b+n,b-n,a-n]);safe=c.legal(foot,green=False,protect=False)
   if not safe.buffer(.002).covers(foot) or len(surface_occ.query(foot,predicate='intersects')) or any(x.intersects(foot) for k in y.ranges(*foot.bounds) for x in walls_by_cell[k]):break
   posts.append((a,b,foot))
  if len(posts)!=2:continue
  for i,(a,b,foot) in enumerate(posts):
   sid=f'gatepost:{ident}:{i}';wall_segments.append((sid,'gatepost',a,b,.20,1.25,foot))
   for k in y.ranges(*foot.bounds):walls_by_cell[k].append(foot)
   anchors.append([sid,ident,'open_gate_side_post',a.round(3).tolist(),b.round(3).tolist(),.20,1.25,'mapped gate centre and fence direction; post shape/width estimated, passage open'])
   stats['open_gate_posts_planned']+=1
 print('walls and open gate posts',len(wall_segments),'anchors',len(registry),flush=True)
 # Exact terrain support triangles. Ground layers are deliberately raised 3 cm for separation.
 def emit(tag,mat,tr):
  tr=np.asarray(tr,dtype='<f4').reshape(-1,3,3)
  normal=np.cross(tr[:,1]-tr[:,0],tr[:,2]-tr[:,0]);ok=(np.linalg.norm(normal,axis=1)>1.e-7)&np.isfinite(tr).all(axis=(1,2))
  if not ok.any():return
  tr=tr[ok];bins[tag][mat].append(tr);tri_count[mat]+=len(tr)
 for ident,mat,g in surfaces:
  count=0
  for sec in y.road_tiles(g):
   q,tr=c.terrain(sec);ii=tr.query(g,predicate='intersects')
   if not len(ii):continue
   for k,sh in zip(ii,S.intersection(tr.geometries[ii],g)):
    for t in p.polylist(sh):
     if t.area<.0005:continue
     xy=[np.asarray(z.exterior.coords)[:3] for z in S.constrained_delaunay_triangles(t).geoms if z.area>.00005]
     if not xy:continue
     xy=np.stack(xy);hh=w.y_at(np.repeat(q[k][None,:,:],len(xy),axis=0),xy)+.031
     trr=np.stack([xy[:,:,0],hh,xy[:,:,1]],axis=2).astype('<f4');areas=S.area(S.polygons(trr[:,:,[0,2]].astype(float)));ok=areas>1.e-8
     if not ok.any():continue
     pp=xy[0].mean(axis=0);tag=f'{math.floor(pp[0]/256)}:{math.floor(pp[1]/256)}';emit(tag,mat,trr[ok]);count+=int(ok.sum());surface_stats[mat]+=float(areas[ok].sum())
  if not count:stats['source_without_support']+=1
 # Mesh walls as individual sloping rectangular prisms; preserve source alignment, no doorway geometry.
 wall_good=[]
 for sid,mat,a,b,width,h,foot in wall_segments:
  corners=np.asarray(foot.exterior.coords)[:4];hh=c.height(corners)
  if not np.isfinite(hh).all() or np.ptp(hh)>1.2:continue
  low=np.stack([corners[:,0],hh+.015,corners[:,1]],axis=1);high=low.copy();high[:,1]+=h;v=np.concatenate([low,high])
  tri=[]
  for i in range(4):
   j=(i+1)%4;tri.extend([[v[i],v[j],v[i+4]],[v[i+4],v[j],v[j+4]]])
  tri.extend([[v[4],v[5],v[6]],[v[4],v[6],v[7]]])
  pp=(a+b)*.5;key=f'{math.floor(pp[0]/256)}:{math.floor(pp[1]/256)}';emit(key,mat,tri);wall_good.append(sid)
 wall_good=set(wall_good);anchors=[r for r in anchors if r[0] in wall_good]
 print('encoding',len(bins),'cells',sum(tri_count.values()),'triangles',flush=True)
 idx={};pack=O/'TomskT18Yards.pack'
 with pack.open('wb') as out:
  for tag,group in sorted(bins.items()):
   idx[tag]={}
   for mat,v in sorted(group.items()):
    q=np.concatenate(v);raw=q.tobytes();buf=gzip.compress(raw,compresslevel=5,mtime=0);idx[tag][mat]=[out.tell(),len(buf),len(raw),len(q)];out.write(buf)
 digest=hashlib.sha256(pack.read_bytes()).hexdigest();(O/'TomskT18Yards.index.json').write_text(json.dumps({'schema':1,'cell_m':256,'cells':idx,'sha256':digest},sort_keys=True,separators=(',',':')),encoding='utf8')
 # Evidence has precise points, polygons and source/estimated distinction. No gameplay spawn list is emitted.
 y.gzwrite(O/'yard-evidence.odbl.json.gz',{'schema':1,'surface_sources':evidence,'wall_segments':anchors,'objects_and_proposals':registry,'surface_footprints':[{'id':i,'material':m,'wkb_hex':g.wkb_hex} for i,m,g in surfaces]})
 stats['wall_segments_rendered']=sum(k.startswith('wall:') for k in wall_good);stats['gate_posts_rendered']=sum(k.startswith('gatepost:') for k in wall_good)
 report={'stats':dict(stats),'surface_m2':{k:round(v,1) for k,v in surface_stats.items()},'triangles':dict(tri_count),'cells':len(idx),'pack_bytes':pack.stat().st_size,'sha256':digest,'source_sha256':y.w.sha(SRC),'current_roads_sha256':y.w.sha(RT/'TomskT7RoadsDistrictOpt.t5r'),'constraints':'mapped geometry only, T7/T10/T15 exact polygons excluded; unknown courtyard material and private-yard proposals in registry only','fixture_cells':sorted(idx,key=lambda k:-sum(x[3] for x in idx[k].values()))[:10]}
 (O/'report.json').write_text(json.dumps(report,indent=2),encoding='utf8');print(json.dumps(report),flush=True)
if __name__=='__main__':main()
