"""Independent offline audit of supplemental buildings. No runtime or mesh output.
Qualify only source footprints with independently corroborated geometry and an
explicit height/floor source, while retaining all clearance and foundation gates.
Historical modeled GloBFP height and duplicated Microsoft footprint are not proof."""
import gzip,json,collections,sys,math
from pathlib import Path
import numpy as np
import tomsk_t7_world_patch as w
import shapely as S
from shapely import STRtree
from shapely.geometry import Polygon
from tomsk_t7_extra_building_audit import local_geometry,proj,E,N
import tomsk_t7_world_patch as w
import tomsk_t7_road_profiles as p
import tomsk_t7_verify_district as vd
ROOT=w.ROOT;SRC=ROOT/'build/tomsk_t7_pedestrian';O=ROOT/'build/tomsk_t7_extra_next';O.mkdir(exist_ok=True)
AOI={933,934,935,936,973,974,975,976,1013,1014,1015,1016,1053,1054,1055,1056}
def gz(f):return json.load(gzip.open(f,'rt',encoding='utf8'))
def js(f):return json.loads(Path(f).read_text('utf8'))
def round0(v):return round(float(v),6) if np.isfinite(v) else None
def revxy(a):
 lon,lat=proj(a[0]+E,N-a[1],inverse=True);return dict(lon=float(lon),lat=float(lat))
def nearest(g,t,geoms,rows,radius=30):
 out=[]
 for k in t.query(g,predicate='dwithin',distance=radius):
  h=geoms[k];a=g.intersection(h).area;d=g.distance(h);dist=g.centroid.distance(h.centroid);r=rows[k]
  out.append(dict(id=r['id'],iou=round0(a/(g.area+h.area-a)),candidate_coverage=round0(a/g.area),source_coverage=round0(a/h.area),edge_distance_m=round0(d),centroid_distance_m=round0(dist),floors=r.get('floors'),year=r.get('year'),credit=r.get('credit'),height_m=r.get('height_m'),address=r.get('address')))
 out.sort(key=lambda x:(-x['iou'],x['centroid_distance_m']))
 return out[:5]
def strong(a):
 return a and a[0]['iou']>=.60 and min(a[0]['candidate_coverage'],a[0]['source_coverage'])>=.70 and a[0]['centroid_distance_m']<5 and (len(a)==1 or a[0]['iou']-a[1]['iou']>=.16)
def main():
 audit=js(SRC/'extra-building-audit.json');raw=gz(SRC/'overture-district-raw.json.gz');raws={x['id']:x for x in raw};rawgs={x['id']:local_geometry(x['geometry']) for x in raw};ml={x['id'] for x in raw if x['sources'][0]['provider']=='microsoft'}
 stage=ROOT/'build/tomsk_t4_prep/height_refinement';hf=ROOT/'docs/tomsk-t4/kontiki-tomsk-floor-candidates.json.gz';gf=stage/'globfp_tomsk_height_candidates.json.gz'
 hh=gz(hf);gg=gz(gf)
 def index(rows):
  rs=[];gs=[]
  for r in rows:
   g=S.from_wkb(bytes.fromhex(r['geometry_wkb']))
   if g.is_valid and not g.is_empty and g.area>1:rs.append(r);gs.append(g)
  return rs,gs,S.STRtree(gs)
 ho,hg,ht=index(hh);gl,gp,gt=index(gg)
 t6=gz(ROOT/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz');bg=[];br=[]
 for rows in t6['tiles'].values():
  for r in rows:
   for s in r[-1]:
    g=Polygon(s[2][0],s[2][1:])
    if g.is_valid and not g.is_empty:bg.append(g);br.append(r[0])
 # Include the single already prototyped occupied site.
 existing=[x for x in audit['accepted_records'] if x.get('hoith_match') and x['hoith_match']['iou']<.98];assert len(existing)==1
 for x in existing:bg.append(rawgs[x['id']]);br.append('ovt:'+x['id'])
 bt=STRtree(bg)
 edges,rt,ri,_=p.read_sources()
 surf=w.Surfaces(use_t5_bridge=True);dep=js(w.OUT.parent/'patch-district-opt/TomskT7Terrain.json');idx={int(k):w.MeshHeightIndex(vd.decode(v)) for k,v in dep.items()}
 # Original OSM footprint database including intentionally quarantined or consumed rows.
 sys.path.insert(0,str(ROOT/'build/tomsk_t4_prep'));import pipeline as pipeline
 osmfile=ROOT/'docs/tomsk-t4/city.osm.json.gz';osm=gz(osmfile)['elements'];B=js(SRC/'overture-district-manifest.json')['bbox'];osmg=[];osmid=[];stats=collections.Counter()
 for el in osm:
  coords=el.get('geometry',[]) if el['type']=='way' else [point for m in el.get('members',[]) for point in m.get('geometry',[])]
  if not coords:continue
  lon=[q['lon'] for q in coords];lat=[q['lat'] for q in coords]
  if max(lon)<B[0]-.001 or min(lon)>B[2]+.001 or max(lat)<B[1]-.001 or min(lat)>B[3]+.001:continue
  g=pipeline.source_geom(el,stats)
  if g is not None and not g.is_empty:osmg.append(g);osmid.append(el['type'][0]+str(el['id']))
 ot=STRtree(osmg)
 routes=js(SRC/'walk-fixture-connected.json')['routes'];route_lines=[S.LineString(q['path_xz']) for q in routes]
 def distances(g,t,gs,rr):
  n=int(t.nearest(g));return round0(g.distance(gs[n])),str(rr[n])
 def ground(g):
  a,b,c,d=g.bounds;xx,zz=np.meshgrid(np.arange(a,c+.4,1.),np.arange(b,d+.4,1.));q=np.c_[xx.ravel(),zz.ravel()];q=q[S.intersects_xy(g,q[:,0],q[:,1])];q=np.r_[q,np.array(S.segmentize(g,1.).exterior.coords),np.array([g.centroid.coords[0]])];ids=w.cell_ids(w.cell_coords(q));v=surf.sample(q);h=v['solid_y'].copy()
  for i in np.unique(ids):
   if int(i) in idx:
    sel=ids==i;h[sel]=idx[int(i)].query(q[sel],tolerance=1e-5)
  return dict(probes=len(q),water=bool(np.isfinite(v['water_y']).any()),foundation_range_m=round0(max(h)-min(h)) if np.isfinite(h).all() else None,ground_min=round0(min(h)) if np.isfinite(h).all() else None,all_in_aoi=all(int(i) in AOI for i in ids))
 reports=[];eligible=[]
 for a in audit['reports']:
  id=a['id']
  if a['status'] not in ('corroborated_candidate','single_ml_detection_no_corroboration','foundation_water_or_relief'):continue
  g=rawgs[id];r=raws[id];h=nearest(g,ht,hg,ho);m=nearest(g,gt,gp,gl)
  blockers=[]
  is_existing=id==existing[0]['id'];base_hit,base_id=distances(g,bt,bg,br);osm_hit,osm_id=distances(g,ot,osmg,osmid);rdist,rid=distances(g,rt,rt.geometries,ri);terrain=ground(g)
  if not (is_existing or base_hit>=.5):blockers.append('current_or_extra_building_clearance')
  if osm_hit<.5:blockers.append('original_OSM_outline_clearance')
  if rdist<.5:blockers.append('road_or_path_clearance')
  if terrain['water'] or terrain['foundation_range_m'] is None or terrain['foundation_range_m']>1.5: blockers.append('water_or_relief')
  if not terrain['all_in_aoi']:blockers.append('crosses_pilot_boundary')
  # Nearly identical GloBFP footprints are shared source evidence, not an independent source.
  same=strong(m) and m[0]['iou']>.98
  hstrong=strong(h)
  if not hstrong:blockers.append('no_unique_HOITH_outline_match')
  if hstrong and not h[0]['floors']:blockers.append('no_documented_floor_count')
  if not hstrong and r.get('height') is None and r.get('num_floors') is None:blockers.append('no_explicit_height_or_floor_source')
  if same:blockers.append('shared_Microsoft_footprint_with_GloBFP')
  if is_existing:blockers.append('already_existing_solid_prototype')
  # No measured height exists in Microsoft sources; even HOITH floors don't verify current actual height.
  if r.get('height') is None and not (hstrong and h[0]['floors']):blockers.append('no_verified_vertical_dimension')
  if hstrong and h[0]['credit'] is None:blockers.append('HOITH_geometry_lineage_unknown')
  if not blockers:eligible.append(id)
  rows=dict(id=id,status=a['status'],sector=a['sector'],area_m2=a['area_m2'],centroid_wgs84=revxy(g.centroid.coords[0]),overture_height=r.get('height'),overture_floors=r.get('num_floors'),overture_sources=r['sources'],route_distance_m=round0(min(g.distance(l) for l in route_lines)),nearest_t6_or_extra_m=base_hit,nearest_t6_or_extra_id=base_id,nearest_osm_outline_m=osm_hit,nearest_osm_id=osm_id,nearest_road_or_path_m=rdist,nearest_road_or_path_edge=rid,terrain=terrain,hoith_candidates=h,globfp_candidates=m,hoith_unambiguous_match=bool(hstrong),globfp_shared_footprint=bool(same),blockers=blockers,geometry_authorized=False)
  reports.append(rows)
 ml_only=[x for x in reports if x['status']=='corroborated_candidate' and x['id']!=existing[0]['id']]
 # prioritize source proximity and larger missing buildings, avoid near overlaps and poor foundation.
 def priority(x):
  h=x['hoith_candidates'][0] if x['hoith_candidates'] else {}
  near=1-min(1,float(h.get('edge_distance_m',30))/30)
  return (float(h.get('iou',0))*6+near*.5+min(2,x['area_m2']/100)+max(0.,2-x['route_distance_m']/350)+min(x['nearest_t6_or_extra_m'],5)/5+min(x['nearest_road_or_path_m'],5)/5-(x['terrain']['foundation_range_m'] or 0)*.5)
 ranking=sorted(ml_only,key=priority,reverse=True)
 # HOITH vs GloBFP historical-only cross-check, in pilot only. Any source absent
 # from the newer Microsoft/Overture catalogue needs present-day confirmation.
 allov=[rawgs[k] for k in raws];allids=list(raws);ovt=STRtree(allov)
 hist=[]
 for i,g in enumerate(hg):
  owner=int(w.cell_ids(w.cell_coords([g.centroid.coords[0]]))[0])
  if owner not in AOI or not surf.city.covers(g) or g.geom_type!='Polygon' or len(g.interiors) or not 15<=g.area<=1200:continue
  if len(bt.query(g,predicate='dwithin',distance=.5)) or len(ot.query(g,predicate='dwithin',distance=.5)) or len(rt.query(g,predicate='dwithin',distance=.5)):continue
  m=nearest(g,gt,gp,gl)
  if not strong(m):continue
  o=distances(g,ovt,allov,allids);terrain=ground(g)
  hist.append(dict(hoith_id=ho[i]['id'],floors=ho[i]['floors'],address=ho[i]['address'],credit=ho[i]['credit'],centroid_wgs84=revxy(g.centroid.coords[0]),owner=owner,area_m2=g.area,globfp_match=m[0],nearest_overture_m=o[0],nearest_overture_id=o[1],terrain=terrain,geometry_authorized=False,policy='2023 historical floor source plus 2020 modeled height; verify current outline and height, historical geometry lineage unknown.'))
 out=dict(source_sha256={'overture_pilot':w.sha(SRC/'overture-district-raw.json.gz'),'extra_audit':w.sha(SRC/'extra-building-audit.json'),'hoith':w.sha(hf),'globfp':w.sha(gf),'osm_original':w.sha(osmfile)},source_total=len(raw),microsoft_only_source_count=len(ml),microsoft_with_explicit_height_or_floors=sum(raws[k].get('height') is not None or raws[k].get('num_floors') is not None for k in ml),audited=len(reports),prior_ml_only=len(ml_only),ml_only_globfp_near_duplicate=sum(x['globfp_shared_footprint'] for x in ml_only),ml_only_strong_hoith=sum(x['hoith_unambiguous_match'] for x in ml_only),historical_hoith_globfp_only=hist,existing_solid=existing[0]['id'],new_geometry_eligible=eligible,priority_review=[dict(score=round(priority(x),3),**x) for x in ranking[:5]],reports=reports,policy='No runtime changes. GloBFP 2020 modeled heights/near-identical Microsoft outlines are not independent geometry evidence. HOITH historical floor count does not prove a present-day real height; unknown source credit precludes claims of independent lineage. A new measured footprint, current survey/official real floors or height and ground/road clearance are required.')
 (O/'extra-evidence-audit.json').write_text(json.dumps(out,ensure_ascii=False,indent=2),encoding='utf8');print({k:v for k,v in out.items() if isinstance(v,int)});print('new',eligible,'historical-only',len(hist));print('priority',[(x['id'],x['area_m2'],x['centroid_wgs84'],x['route_distance_m'],x['hoith_candidates'][0] if x['hoith_candidates'] else None,x['nearest_road_or_path_m']) for x in ranking[:5]])
if __name__=='__main__':main()


