from pathlib import Path
import sys,json,gzip,collections,csv
sys.path.insert(0,'tools')
from tomsk_t7_city_buildings_audit import *
from shapely.geometry import box
src=read(OUT/'city-building-source-audit.json');pack=read(OUT/'T7-pack-audit.json');records=gz(OUT/'city-building-source-records.json.gz');old=read(w.ROOT/'docs/tomsk-t4/accepted-summary.json');s=w.Surfaces(use_t5_bridge=True)
per=collections.defaultdict(list)
for r in records:per[b.idof(r['owner'])].append(r)
payload={a['owner']:a for a in pack['cells']}
grid=[]
for i in range(1720):
 x=i%40*500-b.W/2;z=i//40*500-b.H/2;area=s.city.intersection(box(x,z,x+500,z+500)).area
 a=per.get(i,[]);f=collections.Counter(k for r in a for k in r['flags'])
 grid.append(dict(sector=i,owner_key=b.key(i),selected_city_area_m2=round(area,3),buildings=len(a),geometry_owner=i in payload,triangles=payload.get(i,{}).get('triangles',0),vertices=payload.get(i,{}).get('vertices',0),height_estimated=f['estimate_height'],height_outliers=f['floor_pitch_outlier'],height_globfp_disagreements=f['historic_globfp_disagreement'],high_rises=f['high_rise_gt40'],steep_foundations=f['foundation_range_gt3'],uncertain_construction=f['construction_state_unverified']))
with (OUT/'city-building-sector-coverage.csv').open('w',encoding='utf-8-sig',newline='') as f:
 writer=csv.DictWriter(f,fieldnames=grid[0]);writer.writeheader();writer.writerows(grid)
sumcity=sum(x['selected_city_area_m2'] for x in grid)
result=dict(grid_sectors=len(grid),selected_city_area_km2=round(sumcity/1e6,6),city_intersecting_cells=sum(x['selected_city_area_m2']>0 for x in grid),city_cells_with_owner_payload=sum(x['selected_city_area_m2']>0 and x['geometry_owner'] for x in grid),city_cells_without_owner_payload=sum(x['selected_city_area_m2']>0 and not x['geometry_owner'] for x in grid),building_owner_payloads=pack['counts']['owner_payloads'],actual_query_cells_with_references=pack['query_cells_nonempty'],footprint_union_km2=src['coverage']['active_footprint_union_m2']/1e6,mapped_land_footprint_coverage_pct=100*src['coverage']['active_footprint_union_m2']/sumcity,t4_selected_valid_features=old['selected_valid_features'],t4_emitted=old['emitted_features'],t6_runtime_osm_records=36574,t7_runtime_records=src['coverage']['runtime_records'],limitations='Grid owner counts are not true real-world building census; source selected area versus runtime and quarantined/consumed geometry differ. A city cell without owner payload may still have building CSR references due cross-owner geometry, or may simply be unbuilt.')
save('city-building-coverage.json',result)
print(json.dumps(result,indent=2))

