from tomsk_t22_framework import *
oj=js(ROOT/'docs/tomsk-7261645.geojson');original=shape(oj['geometry']) if oj.get('type')=='Feature' else shape(oj['features'][0]['geometry']) if oj.get('type')=='FeatureCollection' else shape(oj)
src=transform(p.loc,original);runtime=p.bound
only_osm=src.difference(runtime);only_runtime=runtime.difference(src)
rows=[]
for label,g,confidence in [('source_only',only_osm,'source boundary fringe; outside current runtime query, do not manufacture a land material'),('runtime_only',only_runtime,'current smoothed runtime-only fringe; not original surveyed OSM outline')]:
 if g.is_empty:continue
 rows.append(dict(type='Feature',properties=dict(zone_id='boundary:osm:r7261645:'+label,category='unknown_boundary_difference',confidence=confidence,area_m2=g.area),geometry=mapping(transform(inv,g))))
jwrite(D/'boundary-reconciliation.geojson',dict(type='FeatureCollection',name='T22 original versus current game city boundary',features=rows))
jwrite(D/'boundary-reconciliation.json',dict(original_osm_area_m2=src.area,current_unsnapped_runtime_area_m2=runtime.area,source_only_m2=only_osm.area,runtime_only_m2=only_runtime.area,symmetric_difference_m2=only_osm.area+only_runtime.area,ratio_pct=(only_osm.area+only_runtime.area)/src.area*100,policy='No runtime boundary changes. T22 query follows current runtime city; original outline and both discrepancy bands preserved separately as source QA, not silently assigned land use. Polygon net-area difference is not equivalent to symmetric difference.'))
print('Boundary QA',only_osm.area,only_runtime.area)
