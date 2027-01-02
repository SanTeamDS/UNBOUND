"""T11. Rebuild evidence-led, visual-only Tomsk street infrastructure. No vehicles."""
from pathlib import Path
import collections as C, gzip, json, math, sys, hashlib
import tomsk_t7_world_patch as w
import tomsk_t7_verify_district as vd
import numpy as np
import shapely as S
from shapely.geometry import LineString,Polygon,Point
R=w.ROOT; O=R/'docs/tomsk-t11-infrastructure'; T8=R/'docs/tomsk-t8-city-foundation'; T9=R/'docs/tomsk-t9-urban-fill'; G=R/'build/tomsk_t5_prep/graph'; stage=w.OUT.parent/'patch-district-opt'
gz=lambda p:json.load(gzip.open(p,'rt',encoding='utf8'))
def digest(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def rnd(a):return np.round(a,4).tolist()
def main():
 O.mkdir(exist_ok=True);surf=w.Surfaces(use_t5_bridge=True); patches={int(k):w.MeshHeightIndex(vd.decode(v)) for k,v in json.loads((stage/'TomskT7Terrain.json').read_text('utf8')).items()};pack=w.RoadPack(stage/'TomskT7Roads.t5r')
 a=gz(T8/'TomskT8ModelAnchors.json.gz');anchors=sorted([r for rr in a['sectors'].values() for r in rr if r['kind'] in ('bus_stop','crossing','traffic_signals') and r['placement_status']=='anchor_only'],key=lambda x:x['id']);ns=gz(G/'nodes.json.gz')
 for i,v in ns.items():
  if v['tags'].get('highway') in ('give_way','stop'):anchors.append({'id':'osm:'+i,'source_id':i,'kind':v['tags']['highway'],'xz':v['xz'],'tags':v['tags']})
 E=[e for e in gz(G/'edges.json.gz') if e['classification']['kind']=='motor' and e['classification'].get('structure')=='at_grade' and e['classification'].get('layer') in (0,0.,None) and e['classification'].get('width_candidate_m') and len(e['geometry_xz'])>=2 and e['length_m']>=.15];L=[LineString(e['geometry_xz']) for e in E];tree=S.STRtree(L);linked=C.defaultdict(list);road=S.STRtree([g.buffer(e['classification']['width_candidate_m']*.5,quad_segs=3) for g,e in zip(L,E)])
 for i,e in enumerate(E):
  linked[e['u']].append(i);linked[e['v']].append(i)
 roofs=[]
 for block in gz(R/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz')['tiles'].values():
  for rec in block:
   for sl in rec[-1]:
    g=S.make_valid(Polygon(sl[2][0],sl[2][1:]));roofs.append(g)
 buildings=S.STRtree(roofs)
 def roof_or_wet(g):
  return len(buildings.query(g,predicate='intersects')) or g.intersects(surf.wet) or not surf.city.covers(g)
 def vertex(q):return int(w.cell_ids(w.cell_coords(np.array([q])))[0])
 def height(q):
  c=vertex(q);y=np.nan if c not in patches else patches[c].query([q],tolerance=1e-5)[0]
  if not np.isfinite(y):y=surf.sample(np.array([q]))['solid_y'][0]
  return float(y)
 tiles={}
 def tile(c):
  if c not in tiles:
   if not 0<=c<pack.nt or not pack.desc[c][0]:tiles[c]=None;return None
   v,ix=pack.mesh(c)[0];t=v[ix];xy=t[:,:,[0,2]]
   polys=S.polygons(xy);tiles[c]=(t,polys,S.STRtree(polys))
  return tiles[c]
 def cross_mark(center,t,n,width,bicolor):
  # Each painted stripe is intersected with ACTUAL T7 group-0 triangles, using the original triangle plane and a small render offset.
  # No paint on bridges, unresolved crossings, pedestrian-only paths or beyond asphalt edges.
  count=max(1,int((width-.6)/.84));data=[];valid=set();xcenter,ycenter=center
  for i in range(count):
   off=(i-(count-1)*.5)*.84;u=center+off*n
   for color,lo,hi in ((0,-.205,.205),(1,.215,.625)) if bicolor and i<count-1 else ((0,-.205,.205),):
    band=np.array([u+n*lo-t*1.35,u+n*hi-t*1.35,u+n*hi+t*1.35,u+n*lo+t*1.35]);poly=Polygon(band)
    for c in set(w.cell_ids(w.cell_coords(band)).tolist()):
     obj=tile(c)
     if obj is None:continue
     T,P,st=obj
     for j in st.query(poly,predicate='intersects'):
      sh=P[j].intersection(poly)
      if sh.geom_type!='Polygon' or sh.area<.001:continue
      xy=np.array(sh.exterior.coords)[:-1];xyz=T[j];p0=xyz[0,[0,2]];ax=xyz[1,[0,2]]-p0;az=xyz[2,[0,2]]-p0;v=xy-p0;d=w.cross(ax,az)
      if abs(d)<1e-8:continue
      h=xyz[0,1]+w.cross(v,az)/d*(xyz[1,1]-xyz[0,1])+w.cross(ax,v)/d*(xyz[2,1]-xyz[0,1])+.027
      data.append([color]+[rnd([x-xcenter,y,z-ycenter]) for (x,z),y in zip(xy,h)]);valid.add(i)
  return data if len(valid)>=max(2,math.ceil(count*.70)) else []
 stats=C.Counter();why=C.Counter();ev=[];cells=C.defaultdict(list);used=C.defaultdict(list)
 def emit(rec):
  cells[f'{math.floor(rec[2]/256)}:{math.floor(rec[4]/256)}'].append(rec);stats[rec[1]]+=1
 def deny(rec,reason):why[reason]+=1;rec['status']='anchor_only';rec['reason']=reason
 print('road & building indexes ready',len(E),len(roofs),flush=True)
 for a in sorted(anchors,key=lambda a:a['id']):
  k=a['kind'];src=a['id'];tags=a['tags'];p=np.array(a['xz']);pt=Point(p);idxs=linked.get(a['source_id'],[]);islink=bool(idxs)
  proof={z:tags[z] for z in ('highway','crossing','crossing:markings','traffic_signals','traffic_signals:direction','direction','shelter','public_transport','name','traffic_sign') if z in tags}
  rec={'id':src,'kind':k,'source_xz':rnd(p),'evidence':proof};ev.append(rec)
  if roof_or_wet(pt) and k!='bus_stop':deny(rec,'wet, outside city or building');continue
  if k=='traffic_signals' and tags.get('traffic_signals') in ('crossing','pedestrian_crossing'):deny(rec,'crossing signal arrangement unspecified');continue
  if k=='crossing' and tags.get('crossing:markings') not in ('zebra','zebra:bicolour') and tags.get('crossing')!='zebra':deny(rec,'stripe style not attested');continue
  if not idxs:
   dist=30 if k=='bus_stop' else (1.15 if k=='crossing' else 3.25);idxs=tree.query(pt,predicate='dwithin',distance=dist)
  if not len(idxs):deny(rec,'no nearby at-grade road');continue
  ed=min(idxs,key=lambda i:(round(L[i].distance(pt),2),-E[i]['length_m'],E[i]['id']));e=E[ed];g=L[ed];d=g.project(pt);mid=np.array(g.interpolate(d).coords[0]);da=np.array(g.interpolate(max(0,d-.8)).coords[0]);db=np.array(g.interpolate(min(g.length,d+.8)).coords[0]);t=db-da
  if np.linalg.norm(t)<.08:deny(rec,'no tangent');continue
  t=t/np.linalg.norm(t);n=np.array([-t[1],t[0]]);width=float(e['classification']['width_candidate_m']);rec.update({'way_id':e['way_id'],'edge_id':e['id'],'width_m':width,'width_source':e['classification']['width_source']})
  dirs=[g2 for g2 in (E[i]['way_id'] for i in idxs)];arg=tags.get('direction',tags.get('traffic_signals:direction'))
  if k in ('crossing','traffic_signals','give_way','stop') and len(set(dirs))>1:
   # Different way IDs on straight road are fine; ambiguous intersections are not.
   amb=False
   for ii in idxs:
    gg=L[ii];dd=gg.project(pt);u=np.array(gg.interpolate(min(gg.length,dd+.9)).coords[0])-np.array(gg.interpolate(max(0,dd-.9)).coords[0])
    if np.linalg.norm(u)>.05 and abs(np.dot(t,u)/np.linalg.norm(u))<.80:amb=True
   if amb:deny(rec,'ambiguous approach axes');continue
  geom=[]; typ=k; q=p;note='';facing=n
  if k=='crossing':
   q=mid
   if any(np.linalg.norm(q-z)<2.2 for z in used['crossing']):deny(rec,'overlapping paint anchor');continue
   geom=cross_mark(q,t,n,width,tags.get('crossing:markings')=='zebra:bicolour')
   if not geom:deny(rec,'insufficient draped road coverage');continue
   typ='zebra_bicolour' if tags.get('crossing:markings')=='zebra:bicolour' else 'zebra';used['crossing'].append(q);note='mapped zebra; road width, perpendicular paint layout and stripe dimensions estimated; triangle-clipped actual T7 at-grade skin'
  elif k in ('give_way','stop','traffic_signals'):
   direction=1 if arg=='forward' else -1 if arg=='backward' else e['classification'].get('oneway_motor',0)
   if not direction and arg in ('N','S','E','W'):
    vv={'N':[0,-1],'S':[0,1],'E':[1,0],'W':[-1,0]}[arg];dot=float(np.dot(t,vv));direction=(1 if dot>0 else -1) if abs(dot)>.75 else 0
   if k!='traffic_signals' and not direction:deny(rec,'direction unknown: no signed approach invented');continue
   # Two-way point signals with no approach direction: representative (unlit), not an asserted phase/controlled approach.
   if not direction and k=='traffic_signals':direction=1
   facing=-t*direction;q=mid+n*direction*(.5*width+.78)
   if roof_or_wet(Point(q).buffer(.25)) or len(road.query(Point(q).buffer(.18),predicate='intersects')):deny(rec,'pole footprint not clear');continue
   if any(np.linalg.norm(q-z)<1.8 for z in used[k]):deny(rec,'coincident model');continue
   used[k].append(q);note='mapped control point; off-road support, model and orientation illustrative; does not operate or regulate traffic';typ='signal' if k=='traffic_signals' else k
  else:
   if np.linalg.norm(p-mid)<1.:deny(rec,'platform side unknown');continue
   sign=1 if np.dot(p-mid,n)>0 else -1; facing=-n*sign
   q=p.copy()
   if len(road.query(Point(q).buffer(.16),predicate='intersects')):q=mid+n*sign*(width*.5+.80)
   if roof_or_wet(Point(q).buffer(.20)) or len(road.query(Point(q).buffer(.16),predicate='intersects')):deny(rec,'stop point not clear');continue
   if any(np.linalg.norm(q-z)<2. for z in used[k]):deny(rec,'coincident stop');continue
   used[k].append(q);typ='stop_marker';note='mapped stop; marker geometry illustrative'
   if tags.get('shelter')=='yes':
    # Width parallel to road, depth away from road, including clearance.
    cen=q-facing*.86;box=Polygon([cen+t*i+facing*j for i,j in [(-1.83,-.82),(1.83,-.82),(1.83,.82),(-1.83,.82)]])
    if not roof_or_wet(box) and not len(road.query(box,predicate='intersects')):typ='bus_shelter';note+='; shelter=yes, estimated footprint; no vehicles'
  yaw=math.atan2(facing[0],facing[1]);hy=height(q)
  if not np.isfinite(hy):deny(rec,'no support');continue
  rec.update({'status':'render','type':typ,'placement':note,'offset_m':round(float(np.linalg.norm(p-q)),3)})
  emit([src,typ,*rnd([q[0],hy,q[1],yaw]),geom]); 
 print('road facilities',stats,flush=True)
 idx=json.loads((T9/'TomskT9Cells.index.json').read_text('utf8'))
 with (T9/'TomskT9Cells.pack').open('rb') as f:
  for key,(off,size,num) in idx['cells'].items():
   f.seek(off);rows=json.loads(gzip.decompress(f.read(size)))
   for i,typ,x,y,z,h,yaw,tone,rank,source in rows:
    if typ!='street_lamp':continue
    # T9 uses unscaled bne_lamp_eu_steel, local +X arm. Never instantiate another pole.
    yaw=math.pi*.5-yaw;xx=x+2.16*math.cos(yaw);zz=z-2.16*math.sin(yaw)
    emit([i,'t9_light_socket',*rnd([xx,y+8.760,zz,0]),[]])
 payload={'version':1,'cell_m':256,'cells':dict(sorted((k,sorted(v,key=lambda a:a[0])) for k,v in cells.items()))};seen=set()
 for rows in payload['cells'].values():
  for r in rows:assert r[0] not in seen;seen.add(r[0])
 f=O/'TomskT11Data.json.gz';f.write_bytes(gzip.compress(json.dumps(payload,separators=(',',':'),ensure_ascii=False,allow_nan=False).encode(),mtime=0));(O/'T11-evidence.json.gz').write_bytes(gzip.compress(json.dumps(ev,separators=(',',':'),ensure_ascii=False).encode(),mtime=0))
 report={'source':'© OpenStreetMap contributors, ODbL 1.0; T5/T8 evidence, T9 lamp anchors (including proposals)', 'reference':'BeamNG.Earth MIT 8c09ea1d64a49fd1f9ee9e0eda95ba7edce76d9b; independent meshes','rules':'No vehicle entities, controllers, colliders, phases, graph edits or duplicate lamps. Unattested controls remain data only. Painted stripe palette and pole offsets are estimated.','stats':dict(sorted(stats.items())),'anchor_only_reasons':dict(sorted(why.items())),'examined_anchors':len(ev),'cells':len(cells),'data_sha256':digest(f),'inputs':{k.name:digest(k) for k in [T8/'TomskT8ModelAnchors.json.gz',G/'nodes.json.gz',G/'edges.json.gz',T9/'TomskT9Cells.pack',stage/'TomskT7Roads.t5r',stage/'TomskT7Terrain.json']}}
 (O/'T11-report.json').write_text(json.dumps(report,indent=2,ensure_ascii=False),encoding='utf8');print(json.dumps(report['stats']),len(cells),flush=True)
if __name__=='__main__':main()
