"""T15. Evidence-led longitudinal lane visualization, never regulatory graph/physics.
Existing T11 zebra marks preserved, with blank space around all mapped crossings.
Only same-direction internal dividers on explicit paved asphalt+lane counts;
lane_markings=yes => evidence tier, unknown => opt-in proposal tier.
"""
from pathlib import Path
import collections as C, gzip,json,hashlib,math,struct,sys,base64,zlib
import tomsk_t7_world_patch as w
import numpy as np
import shapely as S
from shapely.geometry import Point,LineString,Polygon
from shapely.ops import substring
R=w.ROOT; O=R/'docs/tomsk-t15-visual'; G=R/'build/tomsk_t5_prep/graph'; T11=R/'docs/tomsk-t11-infrastructure'; stage=w.OUT.parent/'patch-district-opt'
MAIN={'primary','secondary','tertiary','trunk','unclassified','residential'}
READ=lambda q:json.load(gzip.open(q,'rt',encoding='utf8'))
SHA=lambda q:hashlib.sha256(q.read_bytes()).hexdigest()
def valid_offsets(t,c):
 # Lane count is necessary, width can be documented or existing T5 estimate.
 # No centreline opposing traffic, no arrows/solid boundary rules.
 if t.get('surface')!='asphalt' or t.get('highway') not in MAIN or t.get('lane_markings') not in (None,'yes') or c.get('structure')!='at_grade' or c.get('layer') not in (0,0.,None) or not c.get('motor_candidate_public') or not c.get('width_candidate_m'):return None
 if t.get('access') in ('no','private','customers') or t.get('junction') in ('roundabout','circular') or t.get('lanes:both_ways') not in (None,'0') or t.get('reversible')=='yes':return None
 if not str(t.get('lanes','')).isdigit():return None
 n=int(t['lanes']);width=float(c['width_candidate_m']);lane=width/n if n>0 else 0
 if n<2 or n>8 or not 2.6<=lane<=4.05:return None
 one=c.get('oneway_motor',0)
 offs=[]
 if one:offs=[(i-n*.5)*lane for i in range(1,n)]
 else:
  f=t.get('lanes:forward');b=t.get('lanes:backward')
  if f and b and f.isdigit() and b.isdigit() and int(f)+int(b)==n:forward=int(f);backward=int(b);split='mapped directional lanes'
  elif not f and not b and n%2==0:forward=backward=n//2;split='symmetric road cross-section proposal'
  else:return None
  # x-east,z-south => local left is -n, right is +n relative to source way.
  offs=[(i-n*.5)*lane for i in range(1,n) if i!=backward]
 if not offs:return None
 tier=0 if t.get('lane_markings')=='yes' else 1
 return tier,offs,'oneway' if one else split
def main():
 O.mkdir(exist_ok=True);p=w.RoadPack(stage/'TomskT7Roads.t5r');es=READ(G/'edges.json.gz');tags=READ(G/'source-way-tags.json.gz');nd=READ(G/'nodes.json.gz');ev=READ(T11/'T11-evidence.json.gz')
 denied=[];by_node=C.defaultdict(list);ways=C.defaultdict(list);edges={e['id']:e for e in es}
 for e in es:
  if e['classification']['kind']=='motor':
   for k in ('u','v'):by_node[e[k]].append(e)
   ways[str(e['way_id'])].append(e)
 # Crossings and control points: no marks around even when T11 omitted ambiguous type.
 exclusion=[Point(x['source_xz']).buffer(6.2) for x in ev if x['kind'] in ('crossing','traffic_signals','stop','give_way')]
 for nid,rs in by_node.items():
  if nid not in nd:continue
  if len(rs)>2 or len({e['way_id'] for e in rs})>1:
   angs=[]
   for e in rs:
    g=np.array(e['geometry_xz']);d=(g[1]-g[0]) if e['u']==nid else (g[-2]-g[-1])
    if np.linalg.norm(d)>.0001:angs.append(d/np.linalg.norm(d))
   if len(rs)>2 or any(abs(np.dot(a,b))<.86 for a in angs for b in angs):
    radius=max(4.0,max((e['classification'].get('width_candidate_m') or 4.)*.5 for e in rs)+2.5)
    exclusion.append(Point(nd[nid]['xz']).buffer(radius))
 # Strictly avoid any mapped unpaved road geometry if footprint overlaps.
 for e in es:
  t=tags.get(str(e['way_id']),{});c=e['classification']
  if c['kind']!='motor' or c.get('structure')!='at_grade' or t.get('surface') not in ('gravel','ground','unpaved','compacted','dirt','pebblestone','grass','fine_gravel','sand','crushed_limestone','unhewn_cobblestone','wood'):continue
  if len(e['geometry_xz'])>=2:exclusion.append(LineString(e['geometry_xz']).buffer((c.get('width_candidate_m') or 3)*.5+.25,quad_segs=2))
 ex=S.STRtree(exclusion)
 # Candidate paint remains entirely in actual T7 motor triangles, and keeps selected source provenance.
 cache={}
 def tile(c):
  if c not in cache:
   if not 0<=c<p.nt or not p.desc[c][0]:cache[c]=None
   else:
    m,i=p.mesh(c)[0];tr=m[i];xy=tr[:,:,[0,2]];poly=S.polygons(xy);cache[c]=(tr,xy,poly,S.STRtree(poly))
  return cache[c]
 result=C.defaultdict(lambda:[[],[]]);owners=C.defaultdict(lambda:[[],[]]);summary=C.Counter();evidence=[];rendered=set();confirmed=set();edge_counts=C.Counter();edge_lengths=C.Counter()
 cnt=C.Counter();accepted=C.defaultdict(list)
 for way,ee in sorted(ways.items(),key=lambda z:(tags.get(z[0],{}).get('lane_markings')!='yes',int(z[0]))):
  t=tags.get(way,{});phase=0.
  for e in sorted(ee,key=lambda e:(e['source_indices'][0],e['source_indices'][1],e['id'])):
   g=LineString(e['geometry_xz']);eligible=valid_offsets(t,e['classification']);base=phase;phase+=g.length
   if eligible is None or g.length<2.8:continue
   tier,offs,directions=eligible;edge_counts[tier]+=1;edge_lengths[tier]+=g.length;before=0.;tri_out=0;good=0;lost=C.Counter()
   # Deterministic phase tracks entire base OSM way; gaps at graph boundaries are intentional.
   for i in range(max(0,math.ceil((base+.4)/8.)),math.floor((base+g.length-2.0-.4)/8.)+1):
    start=i*8.-base;finish=start+2.0
    seg=substring(g,start,finish)
    if seg.geom_type!='LineString':continue
    for ofs in offs:
     candidate=seg.offset_curve(ofs,quad_segs=2,join_style='round')
     if candidate.is_empty or candidate.geom_type!='LineString' or not 1.4<=candidate.length<=2.75:lost['tight curvature']+=1;continue
     poly=candidate.buffer(.058,cap_style='flat',join_style='round')
     if not poly.is_valid or poly.geom_type!='Polygon':lost['invalid ribbon']+=1;continue
     if len(ex.query(poly,predicate='intersects')):lost['crossing junction or unpaved exclusion']+=1;continue
     pb=poly.bounds;keys=[(xx,zz) for xx in range(math.floor(pb[0]/4),math.floor(pb[2]/4)+1) for zz in range(math.floor(pb[1]/4),math.floor(pb[3]/4)+1)]
     if any(poly.intersection(old).area>1e-7 for key in keys for old in accepted[key] if old.intersects(poly)):lost['duplicate lane ribbon']+=1;continue
     coords=np.asarray(poly.exterior.coords);aabb=poly.bounds;low=w.cell_coords([[aabb[0],aabb[1]]])[0];high=w.cell_coords([[aabb[2],aabb[3]]])[0];local=[];covered=0.
     for z in range(low[1],high[1]+1):
      for x in range(low[0],high[0]+1):
       c=int(z*w.COLS+x);tp=tile(c)
       if tp is None:continue
       T,XY,P,st=tp
       for j in st.query(poly,predicate='intersects'):
        hit=P[j].intersection(poly)
        if hit.is_empty:continue
        for h in S.get_parts(hit):
         if h.geom_type!='Polygon' or h.area<.00003:continue
         vs=np.array(h.exterior.coords)[:-1]
         # Intersection may retain a bend in original candidate polygon. Triangulate via constrained Delaunay rather than fan.
         for tri in S.get_parts(S.constrained_delaunay_triangles(h)):
          if tri.geom_type!='Polygon' or tri.area<.000001:continue
          q=np.asarray(tri.exterior.coords)[:3];r=T[j];aa=XY[j,1]-XY[j,0];bb=XY[j,2]-XY[j,0];v=q-XY[j,0];d=w.cross(aa,bb)
          if abs(d)<1e-10:continue
          y=r[0,1]+w.cross(v,bb)/d*(r[1,1]-r[0,1])+w.cross(aa,v)/d*(r[2,1]-r[0,1])+.027
          # Front face up for Godot clockwise (+XZ's orientation).
          xyz=np.c_[q[:,0],y,q[:,1]]
          if w.cross(q[1]-q[0],q[2]-q[0])<0:xyz=xyz[[0,2,1]]
          local.append((c,xyz));covered+=tri.area
     # Drop disconnected/partially missing segments rather than painting awkward scraps.
     if covered<poly.area*.95 or covered>poly.area*1.005:lost['incomplete actual motor skin']+=1;continue
     good+=1;tri_out+=len(local);before+=covered
     for key in keys:accepted[key].append(poly)
     for c,xyz in local:
      origin=np.array([w.ORIGIN[0]+(c%w.COLS)*w.TILE,0,w.ORIGIN[1]+(c//w.COLS)*w.TILE]);result[c][tier].append((xyz-origin).astype('<f4'));owners[c][tier].append(e['id'])
   cnt.update(lost);summary['accepted_dashes:'+str(tier)]+=good;summary['triangles:'+str(tier)]+=tri_out
   if tri_out:
    rendered.add(way);confirmed.add(way) if tier==0 else None
    evidence.append({'edge_id':e['id'],'way_id':int(way),'tier':tier,'dashes':good,'triangle_count':tri_out,'paint_area_m2':round(before,4),'direction_basis':directions,'highway':t['highway'],'lane_markings':t.get('lane_markings'),'surface':t['surface'],'lanes':t.get('lanes'),'lanes:forward':t.get('lanes:forward'),'lanes:backward':t.get('lanes:backward'),'width_m':e['classification']['width_candidate_m'],'width_source':e['classification']['width_source'],'offsets_m':offs,'name':t.get('name')})
  if len(rendered)%100==0 and rendered and ways[way][0]['id']%5==1:print('rendered ways',len(rendered),'paint triangles',summary['triangles:1'],flush=True)
 f=O/'TomskT15Paint.pack';idx={}
 with f.open('wb') as out:
  for c,v in sorted(result.items()):
   arrays=[np.concatenate(a,axis=0).astype('<f4') if a else np.empty((0,3),'<f4') for a in v];r=struct.pack('<4s2I',b'T15P',len(arrays[0]),len(arrays[1]))+b''.join(a.tobytes() for a in arrays);payload=gzip.compress(r,mtime=0);idx[str(c)]=[out.tell(),len(payload),len(arrays[0]),len(arrays[1])];out.write(payload)
 meta={'version':1,'origin':w.ORIGIN.tolist(),'tile_m':w.TILE,'cols':w.COLS,'rows':w.ROWS,'sectors':idx,'sha256':SHA(f),'counts':dict(summary)}
 (O/'TomskT15Paint.index.json').write_text(json.dumps(meta,indent=2),encoding='utf8')
 (O/'T15-paint-evidence.json.gz').write_bytes(gzip.compress(json.dumps({'edges':evidence,'owners':owners},ensure_ascii=False,separators=(',',':')).encode(),mtime=0))
 rep={'schema':1,'reference':'BeamNG.Earth MIT pin 8c09ea1d64a49fd1f9ee9e0eda95ba7edce76d9b; independent T15 shade and evidence-led geometry','license':'© OpenStreetMap contributors ODbL 1.0; T11 kept unchanged','policy':'Same-direction divider only; lane_markings=yes means verified presence, paint shape/width/layout estimated. No direction centreline, edge line, arrows or solid restrictions inferred. Tier1 proposals opt-in. Actual asphalt explicit and T7 skin clipped. Blank around crossings and intersections.','material_policy':'T8 masks retained; generic fallback unknown not asserted as asphalt.','sectors':len(idx),'rendered_ways':len(rendered),'confirmed_presence_ways':len(confirmed),'proposed_only_ways':len(rendered-confirmed),'candidate_edges':dict(edge_counts),'candidate_length_m':dict(edge_lengths),'excluded_dash_candidates':dict(cnt),'counts':summary,'inputs':{str(k.relative_to(R)):SHA(k) for k in [G/'edges.json.gz',G/'source-way-tags.json.gz',G/'nodes.json.gz',stage/'TomskT7Roads.t5r',T11/'T11-evidence.json.gz',T11/'TomskT11Data.json.gz']},'paint_pack_sha256':SHA(f)}
 (O/'T15-report.json').write_text(json.dumps(rep,indent=2,ensure_ascii=False),encoding='utf8');print(json.dumps(rep,ensure_ascii=False),flush=True)
if __name__=='__main__':main()
