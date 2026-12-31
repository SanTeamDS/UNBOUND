import collections,csv,gzip,hashlib,json,math,sys,pathlib,re,time
import numpy as np
from scipy import ndimage,sparse
from scipy.sparse.csgraph import connected_components
import shapely
from shapely.geometry import LineString,Polygon,Point,box
from shapely.ops import unary_union
import rasterio
HERE=pathlib.Path(__file__).resolve().parent
REPO=HERE.parents[1]
sys.path.insert(0,str(REPO/'tools'))
import tomsk_water as tw
from tomsk_elevation import proj,CENTER,ORIGIN_Y
OUT=HERE/'graph';OUT.mkdir(exist_ok=True)
def write(p,d):
 p.parent.mkdir(parents=True,exist_ok=True)
 p.write_text(json.dumps(d,ensure_ascii=False,indent=2),'utf8')
def zipj(p,d):
 p.parent.mkdir(parents=True,exist_ok=True)
 p.write_bytes(gzip.compress(json.dumps(d,ensure_ascii=False,separators=(',',':'),allow_nan=False).encode(),mtime=0,compresslevel=5))
def hashf(p):return hashlib.sha256(p.read_bytes()).hexdigest()
DRIVE={'motorway','motorway_link','trunk','trunk_link','primary','primary_link','secondary','secondary_link','tertiary','tertiary_link','unclassified','residential','living_street','service','track','road','raceway','busway','escape'}
WALK={'footway','path','pedestrian','steps','bridleway','cycleway','corridor','elevator'}
CONTROL_NODE={'barrier','crossing','highway','traffic_signals','ford','railway','public_transport','junction'}
NO={'no','private','agricultural','forestry','permit'}
RESTRICT={'destination','delivery','customers','permit','private','agricultural','forestry','emergency'}
YES={'yes','true','1','designated','permissive'}
SNAPSHOT_SOURCE=HERE/'sources/roads.osm.json.gz'
T=tw.Terrain()
_,FEATURES,_,_,WET=tw.ingest(T)
CITY=T.city;shapely.prepare(CITY)
wet_shapes=[f['geometry'] for f in FEATURES];wet_tree=shapely.STRtree(wet_shapes)
BLD=[];blid=[]
building_dir=REPO/'build/tomsk_t4_prep/city/tiles'
for f in building_dir.glob('*.json.gz'):
 for r in json.load(gzip.open(f,'rt',encoding='utf8')):
  for low,top,rings in r[12]:
   try:
    p=Polygon(rings[0],rings[1:]);p=shapely.make_valid(p)
    if p.area>0:BLD.append(p);blid.append(r[0])
   except: pass
BLD=np.array(BLD,dtype=object);bt=shapely.STRtree(BLD)
ref=REPO/'build/tomsk_relief_research/gedtm.tif'
with rasterio.open(ref) as ds:
 G=ds.read(1);GI=~ds.transform
def gedtm(xz):
 lon,lat=proj(xz[:,0]+CENTER[0],CENTER[1]-xz[:,1],inverse=True)
 c,r=GI*(lon,lat)
 v=ndimage.map_coordinates(G,[r-.5,c-.5],order=1,prefilter=False,mode='constant',cval=np.nan)
 return v-ORIGIN_Y
outlier_x,outlier_N=proj(85.0416,56.5430);OUTLIER=np.array([outlier_x-CENTER[0],CENTER[1]-outlier_N])
def coords(w):return tw.projected(w['geometry'])
def fmt_tag(t,k):
 v=t.get(k)
 return v if v not in (None,'','no','0','false') else None
def parse_num(s,unit=True):
 if s is None:return None
 s=str(s).strip().lower().replace(',','.')
 m=re.fullmatch(r'(\d+(?:\.\d+)?)\s*(m|meter|metre)?',s)
 if m:return float(m[1])
 m=re.fullmatch(r"(\d+(?:\.\d+)?)\s*(?:ft|')\s*(?:(\d+(?:\.\d+)?)\s*\"?)?",s)
 if m:return float(m[1])*.3048+float(m[2] or 0)*.0254
 return None
def direction(v):
 if v=='-1':return -1
 if v in ('yes','true','1'):return 1
 if v=='no':return 0
 return None
def classify(t):
 h=t.get('highway',''); kind='motor' if h in DRIVE else 'walk' if h in WALK else 'inactive'
 if h=='pedestrian' and any(t.get(k) in YES for k in ('motorcar','motor_vehicle','vehicle')):kind='motor'
 access=t.get('motorcar',t.get('motor_vehicle',t.get('vehicle',t.get('access',''))))
 if h in ('busway','escape','raceway') and not access:access='restricted_special'
 route_motor=kind=='motor' and access not in NO|RESTRICT|{'restricted_special'} and h!='construction'
 if kind=='motor' and access in NO:route_motor=False
 foot=t.get('foot',t.get('access',''))
 walk=(kind in ('motor','walk') and foot not in NO and foot not in RESTRICT and h not in ('motorway','motorway_link','trunk','trunk_link','escape','raceway','busway') and t.get('sidewalk') not in ('separate',))
 if t.get('foot') in YES and kind!='inactive':walk=True
 bicycle=t.get('bicycle',t.get('vehicle',t.get('access','')))
 bicycle_ok=kind in ('motor','walk') and h not in ('motorway','motorway_link','steps','elevator','bridleway','footway') and bicycle not in NO|RESTRICT
 if t.get('bicycle') in YES and kind!='inactive':bicycle_ok=True
 d=direction(t.get('oneway'))
 if d is None:d=1 if t.get('junction')=='roundabout' or h in ('motorway','motorway_link') else 0
 dfoot=direction(t.get('oneway:foot'));dfoot=0 if dfoot is None else dfoot
 db=direction(t.get('oneway:bicycle'));db=d if db is None and kind=='motor' else (db or 0)
 bridge=fmt_tag(t,'bridge');tunnel=fmt_tag(t,'tunnel');covered=fmt_tag(t,'covered');layer_raw=t.get('layer','0')
 try:layer=float(layer_raw)
 except:layer=None
 vertical='bridge_unknown' if bridge else 'building_passage_unknown' if tunnel=='building_passage' else 'tunnel_unknown' if tunnel else 'explicit_layer_unknown' if layer!=0 else 'at_grade'
 if fmt_tag(t,'ford'):vertical='ford_unknown'
 if h=='elevator':vertical='elevator_unknown'
 if t.get('area')=='yes':
  vertical='area_not_line';route_motor=False;walk=False;bicycle_ok=False
 if covered and vertical=='at_grade':vertical='covered_unknown'
 width=parse_num(t.get('width:carriageway'));ws='width:carriageway'
 if width is None:width=parse_num(t.get('width'));ws='width'
 lanes=parse_num(t.get('lanes'),False)
 if lanes is None:
  f=parse_num(t.get('lanes:forward'),False);b=parse_num(t.get('lanes:backward'),False)
  if f is not None and b is not None:lanes=f+b
 if lanes is not None and (lanes<1 or lanes>18 or lanes%1):lanes=None
 if width is not None and not(0.5<=width<=60):width=None
 if width is None:
  if kind=='motor':
   if lanes is not None:width=lanes*(3.25 if h in ('trunk','primary','secondary','motorway') else 3.00);ws='estimated_from_osm_lanes'
   elif h in ('motorway','trunk','primary','secondary','tertiary'):width=3.5 if d!=0 else 7.0;ws='estimated_from_class'
   elif h.endswith('_link'):width=3.6 if d else 6.0;ws='estimated_from_class'
   elif h in ('residential','unclassified','living_street'):width=3.8 if d else 5.5;ws='estimated_from_class'
   elif h=='service':width=3.0 if t.get('service') in ('driveway','parking_aisle') else 4.;ws='estimated_from_class'
   elif h=='track':width=3.4;ws='estimated_from_class'
   else:width=4.0;ws='estimated_from_class'
  else:width={'steps':1.5,'path':1.5,'footway':1.8,'cycleway':2.5,'pedestrian':3.0}.get(h,1.8);ws='estimated_from_class'
 return {'kind':kind,'highway':h,'motor_access_tag':access or None,'motor_candidate_public':route_motor,'foot_candidate_public':walk,'bicycle_candidate_public':bicycle_ok,
         'oneway_motor':d,'oneway_foot':dfoot,'oneway_bicycle':db,'width_candidate_m':width,'width_source':ws,'lanes_osm':lanes,'structure':vertical,'layer':layer,
         'sidewalk':t.get('sidewalk'),'bridge':bridge,'tunnel':tunnel,'covered':covered}
src=json.load(gzip.open(SNAPSHOT_SOURCE,'rt',encoding='utf8'))['elements']
source_nodes={e['id']:e for e in src if e['type']=='node'}
ways={e['id']:e for e in src if e['type']=='way'}
restrictions=[e for e in src if e['type']=='relation']
node_counts=collections.Counter()
for w in ways.values():node_counts.update(w['nodes'])
clip_notes=[];nmap={};edges=[];way_to_edges=collections.defaultdict(list);arc_map={}
skipped=collections.Counter();quality=collections.Counter();tags_by_way={}
def node_key(w,ni,xy,suffix):
 # Only actual OSM nodes can connect separate source ways. Clipping points are terminal to a source segment.
 k='n'+str(ni) if ni is not None else 'clip-'+str(w)+'-'+suffix
 if k in nmap:
  if np.linalg.norm(np.array(nmap[k]['xz'])-xy)>.015:raise RuntimeError(('Node coordinate discrepancy',k,nmap[k]['xz'],xy))
  return k
 props=source_nodes.get(ni,{}).get('tags',{}) if ni is not None else {}
 nmap[k]={'xz':[round(float(xy[0]),5),round(float(xy[1]),5)],'osm_node':ni,'tags':props,'kind':'source' if ni is not None else 'boundary_clip'}
 return k
def parts(g):
 if g.geom_type=='LineString' and g.length>1e-5:yield g
 elif g.geom_type in ('MultiLineString','GeometryCollection'):
  for part in shapely.get_parts(g):yield from parts(part)
def exact_area(foot,arr,tree):
 hit=tree.query(foot,predicate='intersects')
 if not len(hit):return 0.,[]
 vals=shapely.area(shapely.intersection(np.asarray(arr,dtype=object)[hit],foot))
 hit=hit[vals>0.01];vals=vals[vals>0.01]
 return float(vals.sum()),list(map(int,hit)) # water disjoint; building masks expected mostly disjoint, sum conservative
def grade_limit(h):
 return {'motorway':.06,'motorway_link':.08,'trunk':.08,'trunk_link':.10,'primary':.10,'primary_link':.12,'secondary':.11,'secondary_link':.12,'tertiary':.12,'tertiary_link':.13,'residential':.15,'unclassified':.15,'living_street':.17,'service':.18,'track':.22}.get(h,.20)
def profile(line,tag,klass,wet_len,water_area,building_area,structure):
 orig=shapely.get_coordinates(line);sd=np.r_[0,np.cumsum(np.linalg.norm(np.diff(orig,axis=0),axis=1))]
 # Specific vertices retained; no XY corner shortcuts.
 regular=np.linspace(0,sd[-1],max(2,int(math.ceil(sd[-1]/8))+1))
 ds=np.unique(np.r_[sd,regular]);ds=ds[np.r_[True,np.diff(ds)>1e-6]]
 xxz=shapely.get_coordinates(shapely.line_interpolate_point(line,ds));base=T.height(xxz)
 gap=np.asarray(shapely.distance(shapely.points(xxz),shapely.Point(*OUTLIER)))
 near=bool(gap.min()<200)
 dtm=gedtm(xxz)
 flags=[]
 if near:flags.append('independent_altimetry_discrepancy_zone')
 if np.any(np.isfinite(dtm)) and np.nanmax(abs(dtm-base))>8:flags.append('model_delta_gt8m')
 if structure!='at_grade':flags.append(structure)
 if wet_len>.05 or water_area>.5:flags.append('water_overlap_review')
 if building_area>.5:flags.append('building_footprint_overlap_review')
 h=klass['highway'];candidate=None
 eligible=structure=='at_grade' and kind_active(klass) and wet_len<.05 and water_area<.5 and building_area<.5 and not near
 if structure=='at_grade' and kind_active(klass):
  hz=T.height(shapely.get_coordinates(shapely.line_interpolate_point(line,regular)))
  slope=grade_limit(h);L=sd[-1]
  # Endpoints shared through T2 coordinates. Feasibility cap is candidate design threshold, not a road standard/survey.
  feasible=abs(hz[-1]-hz[0])<=slope*L+1e-8
  if feasible and eligible:
   step=regular[1]-regular[0]
   sm=ndimage.gaussian_filter1d(hz,min(20/step,3.),mode='nearest');sm[0]=hz[0];sm[-1]=hz[-1]
   # Constrain a Lipschitz profile to fixed endpoint heights. Two clipping passes plus exact endpoint envelopes.
   lo=np.maximum(hz[0]-slope*regular,hz[-1]-slope*(L-regular));hi=np.minimum(hz[0]+slope*regular,hz[-1]+slope*(L-regular))
   sm=np.clip(sm,lo,hi)
   for i in range(1,len(sm)):sm[i]=np.clip(sm[i],sm[i-1]-slope*step,sm[i-1]+slope*step)
   for i in range(len(sm)-2,-1,-1):sm[i]=np.clip(sm[i],sm[i+1]-slope*step,sm[i+1]+slope*step)
   sm[0]=hz[0];sm[-1]=hz[-1]
   if np.max(abs(np.diff(sm)/step))>slope+1e-7:raise RuntimeError('constraint failed')
   candidate=np.interp(ds,regular,sm)
   dif=candidate-base
   if np.max(abs(dif))>1.5:flags.append('cut_fill_gt1p5m')
  elif not feasible:flags.append('endpoint_grade_infeasible')
 else:slope=None; feasible=False
 if klass['kind']=='inactive':flags.append('inactive_or_osm_area')
 # Candidate samples valid but NOT final driving support. Terrain values do not claim road elevation.
 stats={'base_grade_abs_max':round(float(np.max(abs(np.diff(base)/np.diff(ds)))),4),'candidate_grade_cap':slope,'terrain_endpoint_grade':round(float(abs(base[-1]-base[0])/sd[-1]),4),
        'candidate_grade_abs_max':None if candidate is None else round(float(np.max(abs(np.diff(candidate)/np.diff(ds)))),4),
        'cut_fill_candidate_max_abs_m':None if candidate is None else round(float(np.max(abs(candidate-base))),3),
        'terrain_minus_DTM_abs_max_m':round(float(np.nanmax(abs(dtm-base))),3) if np.isfinite(dtm).any() else None}
 sample=[[round(xx,4),round(zz,4),round(float(y),3),None if candidate is None else round(float(candidate[i]),3),None if not np.isfinite(dtm[i]) else round(float(dtm[i]),3)] for i,(xx,zz,y) in enumerate(np.c_[xxz,base])]
 return sample,stats,flags
def kind_active(k):return k['kind'] in ('motor','walk') and k['structure']!='area_not_line'
def process():
 for j,(wid,w) in enumerate(ways.items()):
  if j%3000==0:print('processing',j,len(edges),flush=True)
  ids=w['nodes'];xy=coords(w);tags=w.get('tags',{});k=classify(tags)
  if len(xy)!=len(ids) or len(ids)<2:skipped['missing_geometry']+=1;continue
  # Split at actual junction/control nodes; preserve intermediate source vertices as shape.
  cuts=[0]+[i for i in range(1,len(ids)-1) if node_counts[ids[i]]>1 or CONTROL_NODE.intersection(source_nodes.get(ids[i],{}).get('tags',{}))]+[len(ids)-1]
  tags_by_way[str(wid)]=tags
  for a,b in zip(cuts[:-1],cuts[1:]):
   p=xy[a:b+1]
   if len(p)<2:continue
   line=LineString(p)
   if line.length<.01:skipped['zero_length']+=1;continue
   if not CITY.intersects(line):continue
   # For non-simple closed loops with no other junction, preserve source order by splitting at an OSM vertex.
   segments=[(line,a,b)]
   if line.is_ring and not CITY.covers(line) and b-a>=2:
    mid=(a+b)//2;segments=[(LineString(xy[a:mid+1]),a,mid),(LineString(xy[mid:b+1]),mid,b)]
   for sl,ai,bi in segments:
    if CITY.covers(sl):ps=[sl]
    else:ps=list(parts(sl.intersection(CITY)))
    for c,pl in enumerate(ps):
     if pl.length<.01:continue
     first,last=Point(pl.coords[0]),Point(pl.coords[-1])
     if not CITY.covers(sl) and sl.project(first)>sl.project(last):pl=LineString(list(pl.coords)[::-1]);first,last=last,first
     # Do not snap road ends between distinct OSM nodes.
     st=ids[ai] if first.distance(Point(xy[ai]))<.001 else ids[bi] if first.distance(Point(xy[bi]))<.001 else None
     en=ids[bi] if last.distance(Point(xy[bi]))<.001 else ids[ai] if last.distance(Point(xy[ai]))<.001 else None
     suf=f'{ai}-{bi}-{c}'
     ku=node_key(wid,st,np.array(pl.coords[0]),suf+'-a');kv=node_key(wid,en,np.array(pl.coords[-1]),suf+'-b')
     eid=len(edges);way_to_edges[wid].append(eid)
     foot=pl.buffer(k['width_candidate_m']/2,cap_style='flat',join_style='round')
     wa,whit=exact_area(foot,wet_shapes,wet_tree)
     wet_l=float(pl.intersection(WET).length) if whit else 0.
     ba,bhit=exact_area(foot,BLD,bt)
     pvals,stt,flags=profile(pl,tags,k,wet_l,wa,ba,k['structure'])
     edge={'id':eid,'way_id':wid,'u':ku,'v':kv,'source_indices':[ai,bi],'geometry_xz':[[round(x,4),round(z,4)] for x,z in pl.coords],
           'length_m':round(pl.length,4),'classification':k,'profile':pvals,'profile_stats':stt,'flags':flags,
           'conflicts':{'centerline_wet_m':round(wet_l,3),'footprint_wet_m2_sum':round(wa,3),'water_ids':[FEATURES[i]['id'] for i in whit],
           'footprint_building_m2_sum':round(ba,3),'building_ids':sorted(set(blid[i] for i in bhit))}}
     edges.append(edge)
     quality.update(flags)
     if st is None or en is None:clip_notes.append(eid)
 if not edges:raise RuntimeError('no roads')
 print('edges',len(edges),'nodes',len(nmap),'buildings',len(BLD),flush=True)

def arcs_for(e,mode):
 k=e['classification']
 if not k.get(f'{mode}_candidate_public'):return []
 d=k['oneway_'+('motor' if mode=='motor' else mode)]
 # OSM explicit barriers to motor traffic. Disabling movement through the node done in routing stage; don't claim it passable now.
 a=[]
 if d>=0:a.append((f'{e["id"]}+',e['u'],e['v']))
 if d<=0:a.append((f'{e["id"]}-',e['v'],e['u']))
 return a

def connectivity():
 ns=sorted(nmap);num={k:i for i,k in enumerate(ns)};report={}
 for mode in ('motor','foot','bicycle'):
  aa=[(id,num[u],num[v]) for e in edges for id,u,v in arcs_for(e,mode)]
  active=sorted({x for _,u,v in aa for x in [u,v]});A={k:i for i,k in enumerate(active)}
  ij=np.asarray([(A[u],A[v]) for _,u,v in aa],dtype=np.int32)
  m=sparse.csr_matrix((np.ones(len(ij),dtype=np.int8),(ij[:,0],ij[:,1])),shape=(len(active),len(active)))
  c,labels=connected_components(m,directed=True,connection='weak')
  cc=np.bincount(labels);cnt=np.bincount(labels,minlength=c)
  sc,_=connected_components(m,directed=True,connection='strong')
  report[mode]={'arcs':len(aa),'active_nodes':len(active),'weak_components':int(c),'strong_components':int(sc),'largest_weak_component_nodes':int(cnt.max()),
                'largest_weak_fraction_nodes':float(cnt.max()/len(active)),'component_sizes_top10':sorted(map(int,cc),reverse=True)[:10]}
  if mode=='motor':
   motor_edges=[e for e in edges if e['classification']['motor_candidate_public']]
   degree=collections.Counter()
   for e in motor_edges:degree.update([e['u'],e['v']])
   report[mode]['mapped_dead_end_or_clip_nodes']=sum(v==1 for v in degree.values())
   report[mode]['mapped_junction_nodes_degree3plus']=sum(v>=3 for v in degree.values())
  # Geometric graph only: conditional restrictions separate; no implicit crossing or route engine.
  zipj(OUT/f'{mode}-arcs.json.gz',[list(a) for e in edges for a in arcs_for(e,mode)])
 return report

def resolve_turns():
 out=[];counts=collections.Counter()
 for r in restrictions:
  members=r.get('members',[]);twids=[m['ref'] for m in members if m['role']=='to' and m['type']=='way'];fwids=[m['ref'] for m in members if m['role']=='from' and m['type']=='way']
  via=[m for m in members if m['role']=='via'];status='outside_or_clipped'
  incoming=[];outgoing=[]
  if len(via)==1 and via[0]['type']=='node':
   vkey='n'+str(via[0]['ref'])
   if vkey in nmap:
    incoming=[a[0] for w in fwids for i in way_to_edges[w] for a in arcs_for(edges[i],'motor') if a[2]==vkey]
    outgoing=[a[0] for w in twids for i in way_to_edges[w] for a in arcs_for(edges[i],'motor') if a[1]==vkey]
    status='resolved_node_candidates' if incoming and outgoing else 'node_no_motor_arc_or_clipped'
  elif via and all(v['type']=='way' for v in via):
   statuses=[bool(way_to_edges[w]) for w in fwids+[v['ref'] for v in via]+twids]
   if all(statuses):status='via_way_present_requires_sequence_solver'
  elif via:status='mixed_or_invalid_via'
  counts[status]+=1
  out.append({'osm_relation':r['id'],'tags':r.get('tags',{}),'members':[{k:m[k] for k in ('type','ref','role')} for m in members],
              'incoming_motor_candidates':incoming,'outgoing_motor_candidates':outgoing,'status':status})
 zipj(OUT/'turn-restrictions.json.gz',out);return dict(counts)

def unshared_crossings():
 es=[e for e in edges if e['classification']['kind']=='motor'];ll=np.array([LineString(e['geometry_xz']) for e in es],dtype=object)
 tree=shapely.STRtree(ll);pair=tree.query(ll,predicate='crosses');out=[];counts=collections.Counter()
 for a,b in zip(*pair):
  if a>=b:continue
  p,q=es[a],es[b];k,l=p['classification'],q['classification'];inter=ll[a].intersection(ll[b])
  if k['structure']!='at_grade' or l['structure']!='at_grade' or k['layer']!=l['layer']:cat='separated_or_unknown_vertical'
  else:cat='same_layer_unshared_crossing_review'
  counts[cat]+=1;out.append({'edge_a':p['id'],'edge_b':q['id'],'kind':cat,'geometry':shapely.to_geojson(inter)})
 zipj(OUT/'unshared-crossings.json.gz',out);return dict(counts)

def sectors():
 sec=collections.defaultdict(list)
 x0,z0=-np.array(tw.rev.dem.SIZE)/2
 for e in edges:
  ln=LineString(e['geometry_xz']);w=e['classification']['width_candidate_m']/2
  a,b,c,d=ln.bounds
  cx0,cx1=math.floor((a-w-x0)/500),math.floor((c+w-x0)/500)
  cz0,cz1=math.floor((b-w-z0)/500),math.floor((d+w-z0)/500)
  for z in range(cz0,cz1+1):
   for x in range(cx0,cx1+1):
    if ln.intersects(box(x0+x*500-w,z0+z*500-w,x0+(x+1)*500+w,z0+(z+1)*500+w)):
     sec[f'{x},{z}'].append(e['id'])
  midpoint=ln.interpolate(.5,normalized=True);e['owner_sector']=[math.floor((midpoint.x-x0)/500),math.floor((midpoint.y-z0)/500)]
 zipj(OUT/'sectors.json.gz',{'size_m':500,'origin_xz':[x0,z0],'overlap_edge_refs':len([a for x in sec.values() for a in x]),'index':sec})
 return len(sec)

def validate():
 failures=[];min_margin=1e9;prof=0;endpoint_err=0
 for e in edges:
  ln=LineString(e['geometry_xz'])
  if ln.length<.001:failures.append((e['id'],'degenerate'))
  if ln.difference(CITY.buffer(.0002)).length>.001:failures.append((e['id'],'outside_city'))
  p=np.array([v[:3] for v in e['profile']]);q=e['profile']
  endpoint_err=max(endpoint_err,float(np.linalg.norm(p[0,:2]-np.array(nmap[e['u']]['xz']))),float(np.linalg.norm(p[-1,:2]-np.array(nmap[e['v']]['xz']))))
  if q[0][3] is not None:
   a=np.array([r[3] for r in q]);prof+=1;s=e['profile_stats']['candidate_grade_cap'];grades=e['profile_stats']['candidate_grade_abs_max']
   min_margin=min(min_margin,s-grades)
   if grades>s+.0002:failures.append((e['id'],'constraint'))
   if abs(q[0][3]-q[0][2])>.002 or abs(q[-1][3]-q[-1][2])>.002:failures.append((e['id'],'endpoint_y'))
  if e['classification']['structure']!='at_grade' and q[0][3] is not None:failures.append((e['id'],'invented_vertical'))
  if (e['conflicts']['centerline_wet_m']>.05 or e['conflicts']['footprint_building_m2_sum']>.5 or e['conflicts']['footprint_wet_m2_sum']>.5) and q[0][3] is not None:failures.append((e['id'],'unreviewed_conflict_profile'))
 return {'failures':failures,'profile_candidates':prof,'max_endpoint_xy_rounding_m':endpoint_err,'minimum_grade_cap_margin_fraction':min_margin}

def main():
 process()
 con=connectivity();turn=resolve_turns();cross=unshared_crossings();s=sectors()
 print('connectivity/restrictions checked',flush=True)
 qa=validate()
 zipj(OUT/'nodes.json.gz',nmap); zipj(OUT/'edges.json.gz',edges);zipj(OUT/'source-way-tags.json.gz',tags_by_way)
 bymode=collections.Counter();lengths=collections.Counter();structures=collections.Counter();widths=collections.Counter()
 for e in edges:
  k=e['classification'];bymode[k['kind']]+=1;lengths[k['kind']]+=e['length_m'];structures[k['structure']]+=1;widths[k['width_source']]+=1
 report={'source':json.load(open(HERE/'sources/roads.manifest.json',encoding='utf8')),'terrain_sha256':hashf(tw.DATA/'TomskElevationSmooth.tres'),'water_source_sha256':hashf(tw.SOURCE),'boundary_sha256':hashf(tw.DATA/'TomskBoundarySmooth.tres'),
         'building_mask_index_sha256':hashf(building_dir.parent/'index.json'),'gedtm_source_sha256':hashf(ref),'edge_count':len(edges),'node_count':len(nmap),
         'ways_with_clipped_edges':sum(bool(a) for a in way_to_edges.values()),'clip_terminal_nodes':sum(x['kind']=='boundary_clip' for x in nmap.values()),'clipped_edge_count':len(clip_notes),
         'kinds':dict(bymode),'length_m':dict(lengths),'structure_counts':dict(structures),'width_sources':dict(widths),'flags':dict(quality),'sectors':s,'source_skips':dict(skipped),
         'connected_components':con,'turn_status':turn,'crossings':cross,'qa':qa,'tagged_node_controls':dict(collections.Counter(k for n in nmap.values() for k in CONTROL_NODE.intersection(n['tags']))),
         'note':'Preparation only. No geometry support enabled. Motor, foot, bicycle candidate graphs are OSM semantics candidates, not a routing/survey guarantee. Restrictions and barriers preserved for routing; via-way and directional conditional tags not solved here. Candidate profiles absent on unresolved vertical/footprint conflicts. Y values world Y = EGM2008 - 60m.'}
 write(OUT/'validation.json',report); print(json.dumps({k:report[k] for k in ('edge_count','node_count','kinds','length_m','flags','sectors','connected_components','turn_status','crossings','qa')},ensure_ascii=False,indent=2)[:9000],flush=True)
 if qa['failures']:raise RuntimeError(f"geometry QA {len(qa['failures'])}")
if __name__=='__main__':main()
