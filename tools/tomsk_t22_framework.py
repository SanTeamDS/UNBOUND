"""T22 whole-city non-overlapping semantic partition; data-only, no geometry or rendering edits."""
from pathlib import Path
import sys,math,struct,gzip,json,hashlib,zlib,collections,re,io,os,shutil,argparse,subprocess
import numpy as np
ROOT=Path(__file__).resolve().parents[1]
for q in ('build/tomsk_t2/py','build/tomsk_t4_prep','tools/tomsk_t6_qa'):sys.path.insert(0,str(ROOT/q))
import shapely as S
from shapely.geometry import Polygon,box,Point,mapping,shape
from shapely.strtree import STRtree
from shapely.ops import transform
import pipeline as p
from audit_road_pack import RoadPack
D=ROOT/'docs/tomsk-t22-world-framework';T=ROOT/'tools';B=ROOT/'build/tomsk_t22_world_framework'
BASE=ROOT/'build/tomsk_t17_t20_integrated/project';RES=Path('game/world/tomsk');R=BASE/RES
PACK='TomskT22Zones.t22z';NX=40;NZ=43;NT=NX*NZ;W=19827.137455;H=21293.931121;ORIGIN=np.array([-W/2,-H/2]);CELL=500.;PREC=.001
HDR=64;DS=24;CD=16
def js(path):return json.loads(Path(path).read_text('utf-8-sig'))
def gzj(path):return json.loads(gzip.decompress(Path(path).read_bytes()))
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def save(p,raw):
 p=Path(p);p.parent.mkdir(parents=True,exist_ok=True);raw=raw.encode('utf8') if isinstance(raw,str) else raw
 if p.is_file() and p.read_bytes()==raw:return
 q=p.with_suffix(p.suffix+'.tmp');q.write_bytes(raw);q.replace(p)
def jwrite(p,a):save(p,json.dumps(a,ensure_ascii=False,indent=2,allow_nan=False)+'\n')
def poly(g):
 if g is None or g.is_empty:return Polygon()
 if not g.is_valid:g=S.make_valid(g)
 ps=p.polylist(g)
 if not ps:return Polygon()
 g=ps[0] if len(ps)==1 else S.union_all(ps,grid_size=PREC)
 return S.set_precision(g,PREC)
def inter(a,b):return poly(S.intersection(a,b,grid_size=PREC))
def diff(a,b):return poly(S.difference(a,b,grid_size=PREC))
def union(a):
 return poly(S.union_all(a,grid_size=PREC)) if len(a) else Polygon()
def sid(e):return e['type'][0]+str(e['id'])
def box_tile(id):
 x,z=ORIGIN+np.array([id%NX,id//NX])*CELL
 return box(x,z,x+CELL,z+CELL)
def inv(x,z,zz=None):
 lon,lat=p.tm(np.asarray(x)+p.E,p.N-np.asarray(z),inverse=True);return np.round(lon,8),np.round(lat,8)
def tri_projection(q):
 if len(q)==0:return Polygon()
 a=S.polygons(np.asarray(q)[:,:,[0,2]]);a=a[(S.area(a)>1e-8)&S.is_valid(a)]
 if not len(a):return Polygon()
 # Packed visual triangles typically form non-overlapping cover. Fast exact coverage
 # merge only when valid, then robust precision-grid union for malformed overlaps.
 try:
  merged=S.coverage_union_all(a)
  if merged.is_valid and not merged.is_empty:return poly(merged)
 except Exception:pass
 return union(a)
def land_category(t):
 # Categories of ground territory. Explicit tags only; width/indoor/vertical
 # features are deliberately not silently promoted to publicly usable land.
 natural=t.get('natural');land=t.get('landuse');leisure=t.get('leisure');am=t.get('amenity')
 if natural=='water' or land in ('reservoir','basin') or 'water' in t or t.get('waterway')=='riverbank':return 'water',1000
 if natural=='wetland':return 'wetland',730
 if am=='parking':
  if t.get('parking','surface') in ('surface','street_side','layby','lane','yes') and t.get('location') not in ('underground','rooftop','roof') and t.get('layer','0') in ('0','0.0') and t.get('building','no')=='no':return 'parking_mapped',865
  return None
 if leisure in ('pitch','track','sports_centre','stadium','fitness_centre','golf_course','miniature_golf','ice_rink'):return 'sports',850
 if leisure in ('playground','dog_park','fitness_station'):return 'playground',855
 if t.get('area:highway') or t.get('highway') and t.get('area')=='yes':
  h=t.get('area:highway',t.get('highway'))
  if t.get('layer','0') not in ('0','0.0') or t.get('location') in ('underground','rooftop','roof'):return None
  return ('pedestrian_area',870) if h in ('pedestrian','footway','path','steps','cycleway') else ('vehicle_area',870)
 if t.get('man_made')=='courtyard' or land=='courtyard' or t.get('place')=='courtyard':return 'courtyard_mapped',740
 if am in ('school','kindergarten','college','university'):return 'education',700
 if am in ('hospital','clinic','social_facility'):return 'health_social',700
 if am in ('fire_station','police','community_centre','prison','place_of_worship'):return 'civic_institution',700
 if am=='grave_yard' or land=='cemetery':return 'cemetery',710
 if am=='fuel':return 'fuel_service',810
 if am=='bus_station' or land=='railway' or t.get('railway')=='yard' or t.get('aeroway'):return 'transport_facility',690
 if am=='marketplace':return 'commercial',690
 if leisure in ('park','garden','nature_reserve') or land=='recreation_ground' or t.get('tourism') in ('zoo','theme_park','camp_site','picnic_site','caravan_site'):return 'park_recreation',620
 if land in ('grass','meadow','village_green') or natural in ('grassland','heath'):return 'mapped_grass',650
 if land=='forest' or natural=='wood':return 'mapped_woodland',640
 if natural=='scrub':return 'mapped_scrub',645
 if natural in ('bare_rock','scree','sand','beach','shingle','fell'):return 'natural_open',630
 if land in ('industrial','quarry','landfill','depot','brownfield') or t.get('man_made') in ('works','wastewater_plant','water_works'):return 'industrial',520
 if land in ('commercial','retail'):return 'commercial',520
 if land in ('allotments','orchard','vineyard','plant_nursery','farmland','farmyard','greenhouse_horticulture','animal_keeping','flowerbed'):return 'allotment_garden' if land=='allotments' else 'agriculture',515
 if land in ('garages','garage'):return 'garages',525
 if land=='residential':
  if t.get('residential') in ('rural','single_family','detached','individual','dacha','lowrise'):return 'residential_private_mapped',510
  if t.get('residential') in ('apartments','multi_family','apartment','highrise'):return 'residential_multi_mapped',510
  return 'residential_unspecified',510
 if land in ('construction','greenfield','military','institutional','education','religious','recreation_ground','government'):return 'other_mapped_landuse',490
 if t.get('landuse') or t.get('leisure') or t.get('natural'):return 'mapped_other_unspecified',400
 return None
def source_sets():
 stats=collections.Counter()
 # Use archived originals; supplement extends broad landuse. Most recent source wins
 # when duplicated by OSM ID; non-geometry tags merged only for identical source IDs.
 paths=[ROOT/'docs/tomsk-t7-urban/urban-osm.json.gz',ROOT/'docs/tomsk-t8-city-foundation/city-model-source.osm.json.gz',ROOT/'docs/tomsk-t8-city-foundation/city-landcover.osm.json.gz',ROOT/'docs/tomsk-t8-city-foundation/city-surface-source.osm.json.gz',ROOT/'docs/tomsk-t10-yards/yard-survey.osm.json.gz',ROOT/'docs/tomsk-t18-yards/yard-observations.osm.json.gz',D/'city-semantics-extra.osm.json.gz']
 els={}
 for path in paths:
  if not path.is_file():continue
  for e in gzj(path)['elements']:
   t=e.get('tags',{});c=land_category(t)
   if e['type'] not in ('way','relation') or c is None:continue
   els[sid(e)]=(e,str(path.relative_to(ROOT)))
 # The water source is already terrain-integrated, and has priority for riverbank.
 water=ROOT/'docs/tomsk-t3-water.osm.json'
 for e in js(water)['elements']:
  if e['type'] in ('way','relation') and (land_category(e.get('tags',{})) or ('',0))[0]=='water':
   els[sid(e)]=(e,str(water.relative_to(ROOT)))
 return els,paths+[water],stats
def bld_sources():
 db=gzj(ROOT/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz');out=[];types=[]
 for rr in db['tiles'].values():
  for r in rr:
   g=union([Polygon(sl[2][0],sl[2][1:]) for sl in r[-1]])
   if g.is_empty:continue
   out.append((r[0],g,'OSM/T6 integrated building footprint',True,r[2]));types.append(r[2])
 extra=js(ROOT/'build/tomsk_t7_pedestrian/extra-building-audit.json')['accepted_records']
 solid=next(x for x in extra if x.get('hoith_match') and x['hoith_match']['iou']<.98)
 for x in extra:
  g=poly(Polygon(x['rings_xz'][0],x['rings_xz'][1:]))
  if not g.is_empty:out.append(('ovt:'+x['id'],g,'T7 supplemental provisional volume, no claim of surveyed parcel',False,'yes'))
 return out
def runtime_surfaces():
 # Existing road geometry groups 0 motor, 1 paved walk, 2 rough walk; unresolved
 # structure markers 3 are excluded, bridge deck 4 secondary over mapped water.
 road=RoadPack(R/'TomskT7RoadsDistrictOpt.t5r')
 for id in road.ids():
  for group,(v,ix) in enumerate(road.mesh(id)):
   if group not in (0,1,2,4):continue
   g=tri_projection(v[ix]);cat={0:'road_surface',1:'pedestrian_surface',2:'rough_transport_surface',4:'bridge_surface'}[group]
   if not g.is_empty:yield f'runtime:T7Roads:{id}:{group}',cat,900-group,g,'T7 road mesh footprint; derived from packed geometry',{'sector':id,'group':group}
 for stem in ('TomskT10Streets','TomskT15Geometry','TomskT10Yards'):
  f=R/(stem+'.index.json');d=js(f);raw=(R/(stem+'.pack')).read_bytes()
  if 'sectors' in d:
   for sec,v in d['sectors'].items():
    origin=ORIGIN+CELL*np.array([int(sec)%NX,int(sec)//NX])
    for key,(off,size,count) in v.items():
     label=d['labels'][int(key)]
     if label=='curb':continue # a vertical edge is not a land parcel
     q=np.frombuffer(zlib.decompress(raw[off:off+size]),'<f4').reshape(count,3,3).astype(float);q[:,:,[0,2]]+=origin
     g=tri_projection(q);cat='road_surface' if label=='road_fillet' else 'pedestrian_surface' if label in ('sidewalk','path_paving') else 'rough_transport_surface'
     if not g.is_empty:yield f'runtime:{stem}:{sec}:{label}',cat,890,g,stem+' accepted visual surface',{'sector':int(sec),'label':label}
  else:
   for sec,v in d['cells'].items():
    for label,(off,size,_,count) in v.items():
     if label=='chalk':continue # markings only
     q=np.frombuffer(gzip.decompress(raw[off:off+size]),'<f4').reshape(count,3,3).astype(float);g=tri_projection(q)
     cat='parking_mapped_runtime' if label.startswith('lot_') else 'sport_or_yard_runtime_surface'
     if not g.is_empty:yield f'runtime:{stem}:{sec}:{label}',cat,875,g,stem+' accepted visual surface',{'cell':sec,'label':label}
 ya=gzj(ROOT/'docs/tomsk-t18-yards/yard-evidence.odbl.json.gz');meta={a['id']:a for a in ya['surface_sources']}
 for a in ya['surface_footprints']:
  g=poly(S.from_wkb(bytes.fromhex(a['wkb_hex'])));m=meta[a['id']];tag=m.get('tags',{});cat=(land_category(tag) or ('yard_runtime_surface',0))[0]
  if not g.is_empty:yield 'runtime:T18:'+a['id'],cat,874,g,'T18 obstacle-clipped mapped surface',{'source_id':m.get('source'),'tags':tag,'material':a['material']}
def build_sources(city):
 els,paths,stats=source_sets();buildings=bld_sources();geoms=[];catalog=[]
 def add(id,cat,priority,confidence,g,source,tags=None):
  if g is None or g.is_empty:return
  g=inter(poly(g),city)
  if g.is_empty or g.area<.0000005:return
  geoms.append(g);catalog.append(dict(id=id,category=cat,confidence=confidence,source=source,tags=tags or {},priority=priority,source_area_m2=round(g.area,4)))
 real=[(k,g,t) for k,g,s,c,t in buildings if c];bt=S.STRtree([g for k,g,t in real]);ba=np.array([g.area for k,g,t in real]);btypes=np.array([t for k,g,t in real])
 for id,g,src,confirmed,t in buildings:
  add(('building:' if confirmed else 'building_provisional:')+id,'building_exclusion' if confirmed else 'provisional_building_exclusion',965 if confirmed else 962,'source_footprint' if confirmed else 'derived_provisional',g,src,{'source_id':id,'building':t})
 print('T22 building exclusions',len(geoms),flush=True)
 for id,(e,src) in sorted(els.items()):
  t=e.get('tags',{});c=land_category(t)
  if c is None:continue
  if t.get('location') in ('underground','rooftop','roof','overground') or t.get('layer','0') not in ('0','0.0','') and c[0]!='water':stats['vertical_skipped']+=1;continue
  try:g=p.source_geom(e,stats)
  except Exception:stats['geometry_parser_error']+=1;continue
  if g is None or g.is_empty:continue
  cat,rank=c;confidence='mapped_osm';tags=dict(t)
  if cat=='residential_unspecified':
   sel=bt.query(g,predicate='contains')
   if len(sel)>=8:
    bt0=btypes[sel];area=ba[sel];hi=np.isin(bt0,['house','detached','semidetached_house','bungalow','cabin','hut','terrace','dacha']);multi=np.isin(bt0,['apartments','dormitory'])
    if float(hi.mean())>=.70 and area[hi].sum()/max(1.,area.sum())>=.57:
     cat='residential_private_inferred';confidence='mapped_boundary_derived_use';tags['t22_inference']='dominant low-rise known building footprints';tags['t22_footprints']=int(len(sel));tags['t22_house_fraction']=round(float(hi.mean()),3)
    elif int(multi.sum())>=4 and area[multi].sum()/max(1.,area.sum())>=.70:
     cat='residential_multi_inferred';confidence='mapped_boundary_derived_use';tags['t22_inference']='dominant apartment footprint area';tags['t22_footprints']=int(len(sel));tags['t22_apartment_area_fraction']=round(float(area[multi].sum()/area.sum()),3)
  add('osm:'+id,cat,rank,confidence,g,src,tags)
 print('T22 tagged polygons',len(geoms),flush=True)
 for id,cat,rank,g,src,t in runtime_surfaces():add(id,cat,rank,'runtime_geometry_derived',g,src,t)
 print('T22 projected runtime surfaces total',len(geoms),flush=True)
 order=sorted(range(len(geoms)),key=lambda i:(-catalog[i]['priority'],catalog[i]['source_area_m2'],catalog[i]['id']))
 geoms=[geoms[i] for i in order];catalog=[catalog[i] for i in order]
 unknown_id=len(catalog);catalog.append(dict(id='unknown:osm:r7261645',category='unknown_unspecified',confidence='unknown',source='City boundary residual after accepted sources',tags={},priority=0,source_area_m2=0))
 return geoms,catalog,unknown_id,paths,stats
def partition_tile(city,idx,geoms,catalog,unknown_id,tree):
 t=inter(city,box_tile(idx))
 if t.is_empty:return t,[]
 ids=sorted(tree.query(t,predicate='intersects').tolist());remain=t;out=[]
 for rank,grp in __import__('itertools').groupby(ids,key=lambda i:catalog[i]['priority']):
  if remain.is_empty:break
  q=list(grp);clips=[inter(geoms[i],remain) for i in q];valid=[j for j,c in enumerate(clips) if not c.is_empty and c.area>1e-9]
  if not valid:continue
  q=[q[j] for j in valid];clips=[clips[j] for j in valid];ct=S.STRtree(clips)
  for j,(i,c) in enumerate(zip(q,clips)):
   previous=ct.query(c,predicate='intersects');previous=previous[previous<j]
   piece=diff(c,union([clips[k] for k in previous])) if len(previous) else c
   if piece.area>1e-9:out.append((i,piece))
  remain=diff(remain,union(clips))
 if remain.area>1e-9:out.append((unknown_id,remain))
 u=union([g for _,g in out]);gap=diff(t,u)
 if gap.area>1e-9:out.append((unknown_id,gap))
 return t,out
def context(city):
 src=ROOT/'build/tomsk_t9_urban_fill/landcover.npz';wc=np.load(src)['data'];hh,ww=wc.shape
 cells=js(R/'TomskT9Cells.index.json')['cells'];raw=(R/'TomskT9Cells.pack').read_bytes();exclude=set(js(R/'TomskT10T13T9Excluded.json'));cnt=collections.defaultdict(collections.Counter)
 for v in cells.values():
  for r in json.loads(gzip.decompress(raw[v[0]:v[0]+v[1]])):
   if r[0] in exclude:continue
   a,b=np.floor((np.array([r[2],r[4]])-ORIGIN)/CELL).astype(int)
   if 0<=a<NX and 0<=b<NZ:cnt[int(b*NX+a)][r[1]]+=1
 def tile_context(id,t,unknown):
  lo=ORIGIN+np.array([id%NX,id//NX])*CELL;hi=lo+CELL;dims=np.array([W,H]);size=np.array([ww,hh]);start=np.maximum(0,np.floor((lo-ORIGIN)/dims*size).astype(int));end=np.minimum(size,np.ceil((hi-ORIGIN)/dims*size).astype(int))
  xx=np.arange(start[0],end[0],2);zz=np.arange(start[1],end[1],2);xx,zz=np.meshgrid(xx,zz);pos=ORIGIN+np.stack([xx+.5,zz+.5],axis=-1)*dims/size
  mask=S.contains_xy(t,pos[:,:,0],pos[:,:,1]);unk=S.contains_xy(unknown,pos[:,:,0],pos[:,:,1]) if not unknown.is_empty else np.zeros_like(mask)
  return dict(worldcover_samples=dict(collections.Counter(wc[zz[mask],xx[mask]].astype(int).tolist())),worldcover_unknown_samples=dict(collections.Counter(wc[zz[unk],xx[unk]].astype(int).tolist())),T9_placement_context=cnt[id])
 return tile_context,src
PALETTE={'water':'447da8','wetland':'75afaf','building_exclusion':'353940','provisional_building_exclusion':'696671','road_surface':'d4d5d5','bridge_surface':'b6b9bf','pedestrian_surface':'e6cc97','rough_transport_surface':'bba58d','pedestrian_area':'f6c87f','vehicle_area':'bca177','parking_mapped':'af8fac','parking_mapped_runtime':'bba5ce','sports':'e3a652','playground':'f3a5ab','sport_or_yard_runtime_surface':'ed9b55','yard_runtime_surface':'dbbc8f','courtyard_mapped':'d0c3a9','education':'cabb67','health_social':'d48fa0','civic_institution':'b497ba','cemetery':'a99983','fuel_service':'a76d63','transport_facility':'8e859d','commercial':'cc8a6f','park_recreation':'80b960','mapped_grass':'bfd88a','mapped_woodland':'427a4d','mapped_scrub':'6da465','natural_open':'c7b598','industrial':'926e64','allotment_garden':'98c18b','agriculture':'bdbd78','garages':'a79098','residential_private_mapped':'efb68a','residential_private_inferred':'dba278','residential_multi_mapped':'d9a5a9','residential_multi_inferred':'c78c93','residential_unspecified':'e0c3a0','other_mapped_landuse':'b6a996','mapped_other_unspecified':'b9b0a7','unknown_unspecified':'5d6472'}
def render_tile(im,g,col):
 import cv2
 for poly0 in p.polylist(g):
  coords=[]
  for ring in [poly0.exterior,*poly0.interiors]:
   a=np.array(ring.coords)[:-1];pts=np.rint((a-ORIGIN)/np.array([W,H])*im.shape[1::-1]*16).astype(np.int32)
   if len(pts)>=3:coords.append(pts)
  if coords:cv2.fillPoly(im,coords,col,shift=4)
def build():
 D.mkdir(parents=True,exist_ok=True)
 city=poly(p.bound)
 oj=js(ROOT/'docs/tomsk-7261645.geojson');original=shape(oj['geometry']) if oj.get('type')=='Feature' else shape(oj['features'][0]['geometry']) if oj.get('type')=='FeatureCollection' else shape(oj)
 src_world=transform(p.loc,original);source_boundary_delta=src_world.symmetric_difference(p.bound).area
 geoms,catalog,unknown_id,paths,source_stats=build_sources(city);tree=S.STRtree(geoms)
 ctx,ctx_path=context(city);buf=bytearray();des=[];cat_report=collections.defaultdict(lambda:collections.Counter());support=[];sector_stats=[];used=collections.Counter();qa=[];im=np.full((2048,2048,3),[26,31,34],np.uint8);conf=im.copy();geo=D/'primary-zones.geojson.gz';tmp=geo.with_suffix('.tmp')
 features=0;good=0;max_gap=0.;max_overlap=0.;max_tri=0;areas=0.;total_tri=0
 with gzip.GzipFile(filename=str(tmp),mode='wb',mtime=0,compresslevel=5) as f:
  f.write(b'{"type":"FeatureCollection","name":"Tomsk T22 primary non-overlapping zones (OSM ODbL)","features":[')
  for id in range(NT):
   t,parts=partition_tile(city,id,geoms,catalog,unknown_id,tree)
   if t.is_empty:des.append(bytes(DS));continue
   areas+=t.area;good+=1;shapes=[g for _,g in parts];u=union(shapes);gap=diff(t,u).area;out=diff(u,t).area;overlap=max(0.,sum(g.area for g in shapes)-u.area)
   max_gap=max(max_gap,gap,out);max_overlap=max(max_overlap,overlap);assert gap<.20 and out<.20 and overlap<.25,(id,gap,out,overlap)
   srcs=[];pgeo=[];origin=ORIGIN+np.array([id%NX,id//NX])*CELL
   for i,g in parts:
    cat=catalog[i]['category'];c=catalog[i]['confidence'];used[i]+=g.area;cat_report[cat]['area_m2']+=g.area;cat_report[cat]['pieces']+=len(p.polylist(g))
    for po in p.polylist(g):
     if po.area<1e-9:continue
     pgeo.append(po);srcs.append(i)
    render_tile(im,g,tuple(bytes.fromhex(PALETTE.get(cat,'a0a0a0'))))
    render_tile(conf,g,tuple(bytes.fromhex({'mapped_osm':'72b48d','mapped_boundary_derived_use':'ccad65','source_footprint':'525d67','derived_provisional':'a188b4','runtime_geometry_derived':'8ec2d6','unknown':'555962'}[c])))
    props={'id':catalog[i]['id'],'category':cat,'confidence':c,'source':catalog[i]['source'],'sector':id,'area_m2':round(g.area,4)}
    feat={'type':'Feature','properties':props,'geometry':mapping(transform(inv,g))}
    if features:f.write(b',')
    f.write(json.dumps(feat,separators=(',',':'),ensure_ascii=False,allow_nan=False).encode());features+=1
    if len(qa)<3000 and g.area>6:
     p0=g.representative_point();qa.append((cat,dict(xz=[p0.x,p0.y],id=catalog[i]['id'],category=cat,confidence=c,sector=id)))
   rawgeo,owner=S.get_parts(S.constrained_delaunay_triangles(np.array(pgeo,dtype=object)),return_index=True)
   mask=(S.get_type_id(rawgeo)==3)&(S.area(rawgeo)>1e-10);rawgeo=rawgeo[mask];owner=owner[mask]
   tri_area=float(S.area(rawgeo).sum());expected=sum(g.area for g in pgeo)
   assert abs(tri_area-expected)<max(.005,expected*1e-8),(id,tri_area,expected)
   coords=S.get_coordinates(S.get_exterior_ring(rawgeo)).reshape(-1,4,2)[:,:3]
   tr=np.empty(len(coords),dtype=np.dtype([('src','<u4'),('v','<f4',(6,))]));tr['src']=np.asarray(srcs,'<u4')[owner];tr['v']=(coords-origin).reshape(-1,6).astype('<f4')
   raw=tr.tobytes();bb=zlib.compress(raw,5);des.append((len(buf),len(bb),len(raw),len(tr),len(parts)));buf.extend(bb)
   total_tri+=len(tr);max_tri=max(max_tri,len(tr));unk=union([g for i,g in parts if i==unknown_id])
   sector_stats.append(dict(sector=id,city_area_m2=t.area,unknown_area_m2=unk.area,triangles=len(tr),pieces=len(parts),gap_m2=gap,outside_m2=out,overlap_m2=overlap,raw_bytes=len(raw)))
   support.append(dict(sector=id,**ctx(id,t,unk)))
   if good%100==0:print('T22 tiled',good,'city cells',features,'features',flush=True)
  f.write(b']}')
 tmp.replace(geo)
 tile_off=HDR;cat_off=HDR+NT*DS;payload_off=cat_off+len(catalog)*CD
 rows=[];catbuf=bytearray()
 for i,c in enumerate(catalog):
  c['effective_area_m2']=round(used[i],4)
  raw=json.dumps(c,separators=(',',':'),ensure_ascii=False).encode();rows.append(struct.pack('<Q2I',payload_off+len(buf)+len(catbuf),len(raw),zlib.crc32(raw)));catbuf+=raw
 ds=[struct.pack('<Q4I',payload_off+d[0],*d[1:]) if isinstance(d,tuple) else d for d in des]
 header=struct.pack('<4s7I4d',b'T22Z',1,NX,NZ,NT,len(catalog),tile_off,cat_off,ORIGIN[0],ORIGIN[1],W,H)
 assert len(header)==HDR
 pack=header+b''.join(ds)+b''.join(rows)+buf+catbuf;save(D/PACK,pack)
 from PIL import Image
 Image.fromarray(im).save(D/'T22-categories.png');Image.fromarray(conf).save(D/'T22-confidence.png')
 seen=set();fixture=[]
 for cat,pt in qa:
  if cat in seen or len(fixture)>=65:continue
  fixture.append(pt);seen.add(cat)
 jwrite(D/'query-fixtures.json',fixture)
 save(D/'source-catalog.odbl.json.gz',gzip.compress(json.dumps(catalog,separators=(',',':'),ensure_ascii=False).encode(),mtime=0))
 jwrite(D/'support-context.json',dict(worldcover='ESA 2021 original projected raster; sampled coarse 10m, not parcel boundary or factual present use',source_sha=sha(ctx_path),classes={'10':'tree cover','20':'shrubland','30':'grassland','40':'cropland','50':'built-up','60':'bare/sparse','70':'snow/ice','80':'permanent water','90':'herbaceous wetland','95':'mangrove','100':'moss/lichen'},sectors=support))
 report=dict(city_boundary_source='OSM relation 7261645',city_area_m2=city.area,source_outline_area_m2=src_world.area,source_boundary_symdiff_m2=source_boundary_delta,tiling_area_m2=areas,city_tiles=good,grid_tiles=NT,precision_m=PREC,sources=len(catalog),effective_sources=sum(1 for v in used.values() if v>0),features=features,triangles=total_tri,max_tile_triangles=max_tri,max_tile_raw_bytes=max(r['raw_bytes'] for r in sector_stats),pack_bytes=len(pack),sha256=sha(D/PACK),gap_m2_sum=sum(r['gap_m2'] for r in sector_stats),outside_m2_sum=sum(r['outside_m2'] for r in sector_stats),overlap_m2_sum=sum(r['overlap_m2'] for r in sector_stats),max_tile_gap_m2=max_gap,max_tile_overlap_m2=max_overlap,area_by_category=cat_report,input_archives={str(x.relative_to(ROOT)):sha(x) for x in paths if x.is_file()},source_parse_stats=source_stats,sectors=sector_stats)
 jwrite(D/'coverage.json',report);print({k:v for k,v in report.items() if k not in ('sectors','area_by_category','input_archives')},flush=True)
def unpack_head(data):
 m,v,nx,nz,nt,n,off,cat,*d=struct.unpack_from('<4s7I4d',data);assert m==b'T22Z' and v in (1,2) and (nx,nz,nt,off,cat)==(NX,NZ,NT,HDR,HDR+NT*DS)
 return n,off,cat
def material_hint(c):
 z=c['id'];t=c.get('tags',{});inner=t.get('tags',{}) if isinstance(t.get('tags'),dict) else {};surface=t.get('surface') or inner.get('surface')
 cat=c['category']; hint='none';material='unspecified';basis='no mapped surface'
 materials={'asphalt':'asphalt','concrete':'concrete','concrete:plates':'concrete','paved':'paved_unspecified','paving_stones':'paving_stones','sett':'paving_stones','cobblestone':'cobblestone','rubber':'rubber','tartan':'rubber','sand':'sand','gravel':'gravel','fine_gravel':'gravel','compacted':'compacted','ground':'earth','earth':'earth','dirt':'earth','unpaved':'unpaved_unspecified','grass':'grass','woodchips':'woodchips','wood':'wood','mud':'mud'}
 if cat in ('building_exclusion','provisional_building_exclusion','unknown_unspecified'):pass
 elif surface:
  hint=str(surface);material=materials.get(hint,'mapped_other_surface');basis='explicit OSM surface tag'
 elif cat=='water':hint='water';material='water';basis='mapped hydrology tag'
 elif c['confidence']=='runtime_geometry_derived' and (t.get('material') or t.get('label','').startswith('lot_')):
  hint=t.get('material') or t['label'].replace('lot_','');material=materials.get(hint,'runtime_surface_unspecified');basis='existing runtime surface type, not survey'
 elif cat in ('mapped_grass','mapped_woodland','mapped_scrub','park_recreation','wetland','agriculture','allotment_garden','natural_open'):
  hint={'mapped_grass':'grass_context','mapped_woodland':'woodland_context','mapped_scrub':'scrub_context','park_recreation':'mixed_park_context','wetland':'wetland_context','agriculture':'agricultural_context','allotment_garden':'garden_context','natural_open':'natural_open_context'}[cat];basis='landuse/natural context only; not a measured ground material'
 if z.startswith('osm:'):src=z[4:];sk='osm_feature'
 elif z.startswith('building:') or z.startswith('building_provisional:'):src=t.get('source_id') or z.split(':',1)[1];sk='footprint_source'
 elif z.startswith('runtime:') and t.get('source_id'):src=t['source_id'];sk='osm_feature_runtime_surface'
 else:src=z;sk='runtime_aggregate_or_city_residual'
 c.update(zone_id=z,source_id=src,source_id_kind=sk,surface_hint=hint,material_category=material,surface_hint_basis=basis)
 return c
def enrich():
 data=(D/PACK).read_bytes();n,_,cat=unpack_head(data);catalog=gzj(D/'source-catalog.odbl.json.gz');assert len(catalog)==n
 if catalog[0].get('zone_id') is not None:
  assert js(D/'coverage.json').get('sha256')==sha(D/PACK);return
 # Only source catalog serialized rows change; tile data is byte-for-byte unchanged.
 first=struct.unpack_from('<Q',data,cat)[0];payload=data[cat+n*CD:first];catalog=[material_hint(c) for c in catalog]
 catrows=[];catbuf=bytearray()
 for c in catalog:
  raw=json.dumps(c,separators=(',',':'),ensure_ascii=False).encode();bb=zlib.compress(raw,3);catrows.append(struct.pack('<Q2I',first+len(catbuf),len(bb),zlib.crc32(raw)));catbuf+=bb
 head=bytearray(data[:cat]);struct.pack_into('<I',head,4,2)
 new=bytes(head)+b''.join(catrows)+payload+catbuf;assert new[cat+n*CD:first]==payload
 oldsha=sha(D/PACK)
 # Preserve geometry; enrich GIS properties, without synthesizing additional materials.
 geo=D/'primary-zones.geojson.gz';by={c['id']:c for c in catalog};assert len(by)==len(catalog)
 tmp=geo.with_suffix('.enrich.tmp');marker=b'"properties":';pending=b'';seen=0
 pattern=re.compile(rb'"properties":(\{"id":.*?)\},"geometry":',re.DOTALL)
 def sub(m):
  nonlocal seen
  prop=json.loads(m.group(1)+b'}');c=by[prop['id']]
  for k in ('zone_id','source_id','source_id_kind','surface_hint','material_category','surface_hint_basis'):prop[k]=c[k]
  seen+=1
  return marker+json.dumps(prop,separators=(',',':'),ensure_ascii=False).encode()+b',"geometry":'
 with gzip.open(geo,'rb') as fin,gzip.GzipFile(filename=str(tmp),mode='wb',mtime=0,compresslevel=5) as fout:
  while True:
   block=fin.read(2*1024*1024)
   if not block:break
   pending+=block;cut=pending.rfind(marker)
   if cut>0:fout.write(pattern.sub(sub,pending[:cut]));pending=pending[cut:]
  fout.write(pattern.sub(sub,pending))
 assert seen==js(D/'coverage.json')['features'],(seen,js(D/'coverage.json')['features'])
 tmp.replace(geo)
 save(D/PACK,new);save(D/'source-catalog.odbl.json.gz',gzip.compress(json.dumps(catalog,separators=(',',':'),ensure_ascii=False).encode(),mtime=0))
 rep=js(D/'coverage.json');rep.update(sha256=sha(D/PACK),pack_bytes=len(new),geometry_pre_enrichment_sha256=oldsha,catalog_compression='per-source ZLIB (version 2); tile geometry payload unchanged',source_metadata_fields=['zone_id','source_id','source_id_kind','category','confidence','surface_hint','material_category','surface_hint_basis'],runtime_inputs={k:sha(R/k) for k in ('TomskT7RoadsDistrictOpt.t5r','TomskT10Streets.pack','TomskT15Geometry.pack','TomskT10Yards.pack','TomskT18Yards.pack','TomskT9Cells.pack','TomskT10T13T9Excluded.json','TomskBoundarySmooth.tres')},city_outline_sha256=sha(ROOT/'docs/tomsk-7261645.geojson'),geometry_input_sha256=sha(ROOT/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz'))
 jwrite(D/'coverage.json',rep);make_fixtures();print('T22 material metadata enriched; tile geometry identical',flush=True)
def query_py(data,xz):
 ns,_,cat=unpack_head(data);q=np.array(xz)-ORIGIN
 if np.any(q<0) or q[0]>W or q[1]>H:return None
 x,z=np.minimum(np.floor(q/CELL).astype(int),[NX-1,NZ-1]);id=int(z*NX+x);d=struct.unpack_from('<Q4I',data,HDR+id*DS)
 if not d[1]:return None
 raw=zlib.decompress(data[d[0]:d[0]+d[1]]);at=np.frombuffer(raw,dtype=np.dtype([('src','<u4'),('v','<f4',(6,))]));v=at['v'].reshape(-1,3,2).astype(float);local=q-[x*CELL,z*CELL]
 e=np.roll(v,-1,axis=1)-v;g=local-v;cross=e[:,:,0]*g[:,:,1]-e[:,:,1]*g[:,:,0];eps=np.linalg.norm(e,axis=2).max(1)*.0005
 mask=np.all(cross>=-eps[:,None],axis=1)|np.all(cross<=eps[:,None],axis=1)
 dv=v[:,1]-v[:,0];dw=v[:,2]-v[:,0];mask&=abs(dv[:,0]*dw[:,1]-dv[:,1]*dw[:,0])>1e-8
 if not mask.any():return None
 i=int(at['src'][mask].min());off,n,crc=struct.unpack_from('<Q2I',data,cat+i*CD);source=data[off:off+n];source=zlib.decompress(source) if struct.unpack_from('<I',data,4)[0]==2 else source;assert zlib.crc32(source)==crc;out=json.loads(source);out['sector']=id;return out
def make_fixtures():
 data=(D/PACK).read_bytes();catalog=gzj(D/'source-catalog.odbl.json.gz');seen=set();fixtures=[]
 for id in range(NT):
  off,size,n,tri,pieces=struct.unpack_from('<Q4I',data,HDR+id*DS)
  if not size:continue
  at=np.frombuffer(zlib.decompress(data[off:off+size]),dtype=np.dtype([('src','<u4'),('v','<f4',(6,))]))
  vv=at['v'].reshape(-1,3,2).astype(float);dv=vv[:,1]-vv[:,0];dw=vv[:,2]-vv[:,0];aa=np.abs(dv[:,0]*dw[:,1]-dv[:,1]*dw[:,0])*.5
  # Best triangle per source in this tile, not just the largest 100 triangles.
  sort=np.argsort(aa)[::-1];_,first=np.unique(at['src'][sort],return_index=True)
  for i in sort[first]:
   c=catalog[int(at['src'][i])];k=c['category']
   if k in seen or aa[i]<.003:continue
   q=vv[i].mean(0)+ORIGIN+np.array([id%NX,id//NX])*CELL
   got=query_py(data,q)
   if not got or got['id']!=c['id']:continue
   seen.add(k);fixtures.append(dict(xz=q.tolist(),id=c['id'],zone_id=c['zone_id'],source_id=c['source_id'],category=k,confidence=c['confidence'],surface_hint=c['surface_hint'],sector=id))
 jwrite(D/'query-fixtures.json',fixtures)
def verify():
 data=(D/PACK).read_bytes();rep=js(D/'coverage.json');ns,_,cat=unpack_head(data);assert rep['sha256']==sha(D/PACK) and len(data)==rep['pack_bytes']
 tc=0;cells=0;nextoff=cat+ns*CD;area_error=0.;area_total=0.;sample_count=0;sample_misses=0;sample_overlap=0;city=poly(p.bound);rng=np.random.default_rng(20270102);tile_stats={r['sector']:r for r in rep['sectors']}
 for id in range(NT):
  off,size,n,tri,pieces=struct.unpack_from('<Q4I',data,HDR+id*DS)
  if size==0:assert not any((off,n,tri,pieces));continue
  assert off==nextoff and n==tri*28 and off+size<=len(data);raw=zlib.decompress(data[off:off+size]);nextoff=off+size
  assert len(raw)==n;at=np.frombuffer(raw,dtype=np.dtype([('src','<u4'),('v','<f4',(6,))]));assert at['src'].max()<ns and np.isfinite(at['v']).all() and at['v'].min()>=-.005 and at['v'].max()<=CELL+.005
  v=at['v'].reshape(-1,3,2).astype(float);dv=v[:,1]-v[:,0];dw=v[:,2]-v[:,0];area=float(np.abs(dv[:,0]*dw[:,1]-dv[:,1]*dw[:,0]).sum()*.5);area_error+=abs(area-tile_stats[id]['city_area_m2']);area_total+=area
  origin=ORIGIN+np.array([id%NX,id//NX])*CELL;q=rng.uniform(.001,CELL-.001,(48,2));inside=S.contains_xy(city,q[:,0]+origin[0],q[:,1]+origin[1]);q=q[inside]
  if len(q):
   polygons=S.polygons(v);qt=S.STRtree(polygons);pairs=qt.query(S.points(q),predicate='intersects');counts=np.bincount(pairs[0],minlength=len(q));sample_count+=len(q);sample_misses+=int((counts==0).sum());sample_overlap+=int((counts>1).sum())
  tc+=tri;cells+=1
 for i in range(ns):
  off,size,crc=struct.unpack_from('<Q2I',data,cat+i*CD);assert off==nextoff and off+size<=len(data)
  raw=data[off:off+size];nextoff=off+size;raw=zlib.decompress(raw) if struct.unpack_from('<I',data,4)[0]==2 else raw;assert zlib.crc32(raw)==crc
  c=json.loads(raw);assert 'zone_id' in c and 'surface_hint' in c and 'source_id' in c
 assert nextoff==len(data) and tc==rep['triangles'] and cells==rep['city_tiles']
 fixtures=js(D/'query-fixtures.json')
 for r in fixtures:
  got=query_py(data,r['xz']);assert got is not None and got['id']==r['id'] and got['category']==r['category'],(r,got)
 assert query_py(data,[17000,17000]) is None
 jwrite(D/'pack-independent-verification.json',dict(city_tiles=cells,triangles=tc,decode_sample_points=sample_count,misses=sample_misses,overlaps=sample_overlap,decoded_total_area_m2=area_total,absolute_tile_area_error_m2=area_error,city_area_m2=rep['city_area_m2'],source_rows=ns,fixtures=len(fixtures),precision_note='float32 local tile coordinates, random interior samples; vector partition QA separately checks every exact polygon union'))
 assert sample_misses==0 and sample_overlap==0 and area_error<max(15.,rep['city_area_m2']*1e-6),(sample_misses,sample_overlap,area_error)
 print('T22 PACK PASS',cells,'city tiles;',tc,'triangles;',ns,'source records;',len(fixtures),'query fixtures')
def install(where):
 dest=Path(where).resolve();original=BASE.resolve();build=(ROOT/'build').resolve()
 if dest==original or dest.is_relative_to(original) or not dest.is_relative_to(build) or not (dest/'project.godot').is_file():raise ValueError('Refuse shared integration, use separate build project')
 stage=dest/RES;rep=js(D/'coverage.json')
 for k,h in rep['runtime_inputs'].items():
  if sha(stage/k)!=h:raise ValueError('T22 source geometry mismatch: '+k)
 p=dest/'game/world/TomskFlat.gd';txt=p.read_text('utf-8-sig')
 if 'var _t22_zones:' not in txt:
  anchor='func _ready() -> void:\n'
  assert txt.count(anchor)==1
  txt=txt.replace(anchor,'''var _t22_zones:RefCounted
func zone_at_xz(point:Vector2)->Dictionary:
	return _t22_zones.call("zone_at",point) if _t22_zones!=null else {"category":"unavailable","confidence":"none","surface_hint":"none"}

func _ready() -> void:
	if RuntimeFlags.args().has("--tomsk-t22-zones"):
		var zones=preload("res://game/world/tomsk/TomskT22Zones.gd").new()
		if zones.open_zones():_t22_zones=zones
		else:push_warning("T22 zone catalog unavailable; existing map unchanged")
''')
 save(stage/PACK,(D/PACK).read_bytes());save(stage/'TomskT22Zones.gd',(T/'tomsk_t22_framework_reader.gd').read_bytes());save(p,txt)
 save(dest/'tests/integration/TomskT22ZonesTest.gd',(T/'tomsk_t22_framework_qa.gd').read_bytes())
 exp=dest/'export_presets.cfg'
 if exp.exists():
  et=exp.read_text('utf8');entry='game/world/tomsk/'+PACK
  if entry not in et:save(exp,re.sub(r'(?m)^include_filter="([^"]*)"(\s*)$',lambda m:'include_filter="'+m.group(1).rstrip(',')+','+entry+'"'+m.group(2),et))
 print('T22 installed optional query in',dest,flush=True)
def stage_copy():
 project=B/'project'
 if not project.exists():
  print('Copy isolated T21 project with only runtime imported cache',flush=True)
  shutil.copytree(BASE,project,ignore=shutil.ignore_patterns('.godot'))
  (project/'.godot').mkdir(exist_ok=True)
  imported=BASE/'.godot/imported'
  if imported.exists():shutil.copytree(imported,project/'.godot/imported')
  for x in (BASE/'.godot').iterdir():
   if x.is_file():shutil.copy2(x,project/'.godot'/x.name)
 return project
def stage():
 project=stage_copy();install(project);return project
def qa():
 verify();project=stage();profile=B/'qa_profile';profile.mkdir(parents=True,exist_ok=True)
 env=os.environ.copy();env.update({k:str(profile) for k in ('APPDATA','LOCALAPPDATA','HOME','XDG_DATA_HOME','XDG_CONFIG_HOME')})
 flags=json.loads(re.search(r'CITY_DEFAULTS: Array\[String\] = (\[[^\n]*\])',(project/RES/'TomskRuntimeFlags.gd').read_text('utf8')).group(1))
 args=[str(ROOT/'build/engine48/Godot_v4.8-stable_win64_console.exe'),'--headless','--path',str(project),'--script','res://tests/integration/TomskT22ZonesTest.gd','--',*flags,'--tomsk-t22-zones','--fixture='+str(D/'query-fixtures.json')]
 p=subprocess.run(args,env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=140);log=p.stdout.decode('utf8','replace');save(D/'qa-headless.log',log);print(log)
 if p.returncode or 'T22 WORLD QUERY PASS' not in log or any(x in log for x in ('SCRIPT ERROR','SHADER ERROR','ERROR:')):raise RuntimeError('T22 actual World query QA failed')
if __name__=='__main__':
 cli=argparse.ArgumentParser(description=__doc__);cli.add_argument('action',choices=['build','enrich','verify','install','stage_copy','stage','qa']);cli.add_argument('project',nargs='?');a=cli.parse_args()
 if a.action=='install':
  if a.project is None:cli.error('install requires isolated project')
  install(a.project)
 elif a.action=='build':build();enrich();verify()
 else:globals()[a.action]()
