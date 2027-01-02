"""Conservative additional-building candidates from Overture ML footprints,
corroborated with cached HOITH or GloBFP geometry; T6/OSM/roads/water excluded.
Original data attribution and uncertain height are explicit.
"""
from pathlib import Path
import sys,json,gzip,collections,base64,zlib,math
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t7_road_profiles as p
import tomsk_t7_verify_district as vd
from shapely.ops import transform
from pyproj import Proj
import shapely as S
from shapely.geometry import Polygon,box
O=w.ROOT/'build/tomsk_t7_pedestrian';R=w.ROOT/'build/tomsk_t4_prep/height_refinement'
proj=Proj('+proj=tmerc +lat_0=56.475 +lon_0=85 +k=1 +ellps=WGS84');E,N=-695.647442169,.156517623

def gz(f):return json.load(gzip.open(f,'rt',encoding='utf8'))
def local_geometry(hex0):
 g=S.from_wkb(bytes.fromhex(hex0));return transform(lambda x,y,z=None:(np.asarray(proj(x,y)[0])-E,N-np.asarray(proj(x,y)[1])),g)
def poly(row):return Polygon(row[0],row[1:])
def rings(g):return [[[round(float(x),6),round(float(z),6)] for x,z in list(r.coords)[:-1]] for r in [g.exterior,*g.interiors]]
def main():
 source=gz(O/'overture-district-raw.json.gz');manifest=json.loads((O/'overture-district-manifest.json').read_text('utf8'));aoi=manifest['sectors'];base=gz(w.ROOT/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz');source_rows=[];bg=[]
 for own,rows in base['tiles'].items():
  for row in rows:
   for slab in row[-1]:
    g=poly(slab[2]);
    if not g.is_empty and g.is_valid:source_rows.append(row);bg.append(g)
 btree=S.STRtree(bg);edges,rt,ri,_=p.read_sources();s=w.Surfaces(use_t5_bridge=True);stage=w.OUT.parent/'patch-district-opt';data=json.loads((stage/'TomskT7Terrain.json').read_text('utf8'));idx={int(k):w.MeshHeightIndex(vd.decode(v)) for k,v in data.items()}
 # Source OSM footprint database, including non-emitted/consumed/quarantined outlines.
 sys.path.insert(0,str(w.ROOT/'build/tomsk_t4_prep'));import pipeline as pipeline
 osm=gz(w.ROOT/'docs/tomsk-t4/city.osm.json.gz')['elements'];B=manifest['bbox'];osmg=[];osmid=[];stats=collections.Counter();
 for el in osm:
  # Bounding-filter before projection; include relations spanning the envelope.
  coords=el.get('geometry',[]) if el['type']=='way' else [point for m in el.get('members',[]) for point in m.get('geometry',[])]
  if not coords:continue
  lon=[q['lon'] for q in coords];lat=[q['lat'] for q in coords];
  if max(lon)<B[0]-.001 or min(lon)>B[2]+.001 or max(lat)<B[1]-.001 or min(lat)>B[3]+.001:continue
  g=pipeline.source_geom(el,stats)
  if g is not None and not g.is_empty:osmg.append(g);osmid.append(el['type'][0]+str(el['id']))
 ot=S.STRtree(osmg)
 # Both cached historical datasets are kept as corroboration, not imported
 # source footprints. Their timestamps and height uncertainty remain explicit.
 ho=gz(w.ROOT/'docs/tomsk-t4/kontiki-tomsk-floor-candidates.json.gz');gg=gz(R/'globfp_tomsk_height_candidates.json.gz');hp=[];hr=[];gp=[];gr=[]
 for src,p0,rows in [(ho,hp,hr),(gg,gp,gr)]:
  for row in src:
   g=S.from_wkb(bytes.fromhex(row['geometry_wkb']))
   if g.is_valid and not g.is_empty and g.area>1:
    p0.append(g);rows.append(row)
 ht=S.STRtree(hp);gt=S.STRtree(gp);accepted=[];reports=[];counts=collections.Counter();accepted_shapes=[]
 def match(g,tree,pp,rr):
  out=[]
  for i in tree.query(g,predicate='intersects'):
   h=pp[i];a=g.intersection(h).area;iou=a/(g.area+h.area-a)
   if iou>=.60 and min(a/g.area,a/h.area)>=.70 and g.centroid.distance(h.centroid)<5:out.append((iou,i,a/g.area,a/h.area))
  out.sort(reverse=True)
  if not out or len(out)>1 and out[0][0]-out[1][0]<.16:return None
  iou,i,co,cs=out[0];row=rr[i];return dict(id=row['id'],iou=float(iou),candidate_coverage=float(co),source_coverage=float(cs),floors=row.get('floors'),height_m=row.get('height_m'),address=row.get('address'))
 for rec in source:
  g=local_geometry(rec['geometry']);providers=sorted(set(x.get('provider','unknown') for x in rec['sources']));record=dict(id=rec['id'],providers=providers,area_m2=float(g.area),centroid_xz=list(g.centroid.coords[0]),sources=rec['sources']);point=np.array([g.centroid.coords[0]]);owner=int(w.cell_ids(w.cell_coords(point))[0]);record['sector']=owner;reason=None
  if 'osm' in providers:reason='osm_already_represented_or_reviewed'
  elif owner not in aoi or not s.city.covers(g):reason='outside_pilot_or_city'
  elif g.geom_type!='Polygon' or not g.is_valid or len(g.interiors) or rec.get('is_underground') or rec.get('has_parts'):reason='complex_or_underground'
  elif not 15<=g.area<=1200 or g.area/g.minimum_rotated_rectangle.area<.55:reason='small_or_complex_detection'
  else:
   # Reject any overlap/near contact with current and original OSM buildings,
   # including source rows intentionally quarantined or represented by parts.
   bh=btree.query(g,predicate='dwithin',distance=.5);oh=ot.query(g,predicate='dwithin',distance=.5);road=rt.query(g,predicate='dwithin',distance=.5)
   if len(bh):reason='existing_t6_building_overlap_or_near'
   elif len(oh):reason='original_osm_outline_overlap_or_near'
   elif len(road):reason='mapped_road_or_path_clearance'
   elif any(g.distance(z)<.5 for z in accepted_shapes):reason='duplicate_candidate'
   else:
    h=match(g,ht,hp,hr);m=match(g,gt,gp,gr);record.update(hoith_match=h,globfp_match=m)
    if not h and not m:reason='single_ml_detection_no_corroboration'
    else:
     # Require modest and plausible height estimates; HOITH floors take
     # priority, do not claim a measured height. Check GloBFP disagreement.
     floors=h.get('floors') if h else None;height=3.0*int(floors) if floors and 1<=int(floors)<=5 else m.get('height_m') if m else None
     if height is None or not 2.4<=height<=15:reason='height_missing_or_implausible'
     elif h and m and m.get('height_m') and abs(height-m['height_m'])>max(3.,.5*height):reason='height_sources_disagree'
     else:
      # Foundation exact source vertices, densely sampled boundary plus interior.
      a0,b0,c0,d0=g.bounds;xx,zz=np.meshgrid(np.arange(a0,c0+.4,.5),np.arange(b0,d0+.4,.5));q=np.c_[xx.ravel(),zz.ravel()];q=q[S.intersects_xy(g,q[:,0],q[:,1])];q=np.r_[q,np.array(S.segmentize(g,.5).exterior.coords),point];ids=w.cell_ids(w.cell_coords(q));val=s.sample(q);ground=val['solid_y'].copy();
      for i in np.unique(ids):
       if int(i) in idx:
        sel=ids==i;ground[sel]=idx[int(i)].query(q[sel],tolerance=1e-5)
      if not np.isfinite(ground).all() or np.isfinite(val['water_y']).any() or np.max(ground)-np.min(ground)>1.5:reason='foundation_water_or_relief'
      else:
       bottom=float(np.min(ground)-.05);top=float(np.median(ground)+height);record.update(height_estimate_m=float(height),height_source='HOITH floor count x 3m (estimate)' if floors else 'GloBFP modeled relative height (estimate)',ground_min_m=float(np.min(ground)),ground_max_m=float(np.max(ground)),foundation_probes=len(q),bottom_m=bottom,top_m=top,rings_xz=rings(g));reason='corroborated_candidate';accepted.append(record);accepted_shapes.append(g)
  record['status']=reason;counts[reason]+=1;reports.append(record)
 output=dict(source_records=len(source),source_nonosm=sum('osm' not in x['providers'] for x in reports),counts=dict(counts),accepted=len(accepted),accepted_records=accepted,reports=reports,limits='ML Overture roofprints are not surveyed. HOITH/GloBFP can share historic sources so matching is corroboration, not independent present-day proof. Extra heights are estimates, not measured elevations. Footprints do not replace original OSM. No game files edited.')
 (O/'extra-building-audit.json').write_text(json.dumps(output,ensure_ascii=False,indent=2),encoding='utf8');print('RESULT',dict(counts),flush=True)
 for x in accepted:print('EXTRA',x['id'],x['sector'],round(x['area_m2'],1),x['height_estimate_m'],x['height_source'],x['centroid_xz'],flush=True)
if __name__=='__main__':main()
