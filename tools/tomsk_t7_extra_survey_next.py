from pathlib import Path
import json,gzip
import tomsk_t7_world_patch as w
import shapely as S
from shapely.geometry import mapping
O=w.ROOT/'build/tomsk_t7_extra_next';src=w.ROOT/'build/tomsk_t7_pedestrian'
report=json.loads((O/'extra-evidence-audit.json').read_text('utf8'));raw={r['id']:r for r in json.load(gzip.open(src/'overture-district-raw.json.gz','rt',encoding='utf8'))};features=[]
for idx,x in enumerate(report['priority_review'],1):
 p=x['centroid_wgs84'];h=x['hoith_candidates'][0] if x['hoith_candidates'] else {}
 needs=['Verify current existence using dated independent ground photograph or orthophoto; confirm exact independent footprint/extent, not just a neighboring address or roof outline.','Verify exact floor count or actual measured height in official record/site survey; document source date and attribution.','Check ground building type, entrance/ramp and footprint offset; only then repeat road/building/water clearance and collision review.']
 if idx<=2:needs.insert(0,'Check whether the HOITH candidate actually refers to the same building or a wider/multipart historic footprint. Candidate/source coverage differs substantially; do not copy floors until identity established.')
 else:needs.insert(0,'No overlapping HOITH outline; independently confirm both outline and height. Nearby HOITH addresses are NOT assigned to this target.')
 properties=dict(rank=idx,id=x['id'],sector=x['sector'],centroid_wgs84=p,area_m2=x['area_m2'],nearest_road_or_path_m=x['nearest_road_or_path_m'],nearest_current_building_m=x['nearest_t6_or_extra_m'],nearest_tested_route_m=x['route_distance_m'],foundation_range_m=x['terrain']['foundation_range_m'],historical_hoith_candidate=h,globfp_height_proxy_m=x['globfp_candidates'][0]['height_m'],globfp_height_evidence='modeled proxy, not verified',requires=needs,status='survey_only_no_mesh')
 geometry=mapping(S.from_wkb(bytes.fromhex(raw[x['id']]['geometry'])))
 features.append(dict(type='Feature',geometry=geometry,properties=properties))
(O/'priority-survey.geojson').write_text(json.dumps({'type':'FeatureCollection','name':'T7 extra building verification targets; Overture Microsoft ML Buildings ODbL 1.0; not surveyed','features':features},ensure_ascii=False,indent=2),encoding='utf8')
print('PRIORITY GEOJSON',len(features))

