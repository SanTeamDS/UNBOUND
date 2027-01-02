"""All-city DEM reference comparison. Retained local source rasters only.
GLO-30 DSM and GEDTM30 model are different types, ATL08 ~100m along-track estimates.
A disagreement is NOT a surveyed correction; no new height asset is written."""
import csv,json,collections,math
from pathlib import Path
import numpy as np
import tomsk_t7_city_terrain_audit as ta
import tomsk_t7_world_patch as w
import tomsk_elevation as dem
from geometry_core import Surfaces,MeshHeightIndex
from scipy.ndimage import map_coordinates
import shapely as S
import rasterio
O=ta.O;R=w.ROOT/'build/tomsk_relief_research'
def errors(v):
 v=np.asarray(v,float);v=v[np.isfinite(v)]
 return {'n':len(v),'bias_median_m':float(np.median(v)) if len(v) else None,'MAE_m':float(np.mean(abs(v))) if len(v) else None,'RMSE_m':float(np.sqrt(np.mean(v*v))) if len(v) else None,'abs_p50_m':float(np.percentile(abs(v),50)) if len(v) else None,'abs_p95_m':float(np.percentile(abs(v),95)) if len(v) else None,'abs_max_m':float(abs(v).max()) if len(v) else None}
def main():
 s=Surfaces(use_t5_bridge=True);x=np.arange(math.floor(s.city.bounds[0]/60)*60,s.city.bounds[2],60.);z=np.arange(math.floor(s.city.bounds[1]/60)*60,s.city.bounds[3],60.)
 xx,zz=np.meshgrid(x,z);q=np.c_[xx.ravel(),zz.ravel()]
 q=q[S.contains_xy(s.city,q[:,0],q[:,1])&~S.intersects_xy(s.wet,q[:,0],q[:,1])]
 lon,lat=dem.proj(q[:,0]+dem.CENTER[0],dem.CENTER[1]-q[:,1],inverse=True)
 tiles=[dem.tile(e) for e in dem.HASHES];mosaic=np.concatenate([t[0] for t in tiles],axis=1)
 raw=map_coordinates(mosaic,[(57-lat)*3600,(lon-84)*2400],order=1,prefilter=False,mode='constant',cval=np.nan)
 with rasterio.open(R/'gedtm.tif') as ds:
  gg=ds.read(1);crs=str(ds.crs);nodata=ds.nodata;trans=ds.transform
  cols,rows=(~trans)*(lon,lat);dtm=map_coordinates(gg, [rows-.5,cols-.5],order=1,prefilter=False,mode='constant',cval=np.nan)
  if nodata is not None:dtm[dtm==nodata]=np.nan
 v=s.sample(q);t6=v['solid_y']+60
 plist={int(k):MeshHeightIndex(ta.vd.decode(v)) for k,v in ta.read(w.OUT.parent/'patch-district-opt/TomskT7Terrain.json').items()}
 ids=w.cell_ids(w.cell_coords(q));t7=t6.copy()
 for id,idx in plist.items():
  m=ids==id;t7[m]=idx.query(q[m],tolerance=1e-5)+60
 reports=[]
 for id in sorted(set(ids.tolist())):
  m=ids==id
  reports.append({'sector':id,'samples':int(m.sum()),'T6_vs_GLO30':errors(t6[m]-raw[m]),'T6_vs_GEDTM30':errors(t6[m]-dtm[m]),'T7_vs_GEDTM30':errors(t7[m]-dtm[m]),'GL0_vs_GEDTM30':errors(raw[m]-dtm[m]),'T6_above_GEDTM8m':int(((t6[m]-dtm[m])>8).sum()),'T6_below_GEDTM8m':int(((t6[m]-dtm[m])<-8).sum()),'source_disagreement_gt8m':int((abs(raw[m]-dtm[m])>8).sum())})
 # Existing independently filtered ATL08 checkpoints, not point survey truth.
 rows=list(csv.DictReader((R/'checkpoints.csv').open('r',encoding='utf8')));ll=np.array([[float(r['longitude']),float(r['latitude'])] for r in rows]);ex,n=dem.proj(ll[:,0],ll[:,1]);xy=np.c_[ex-dem.CENTER[0],dem.CENTER[1]-n];ref=np.array([float(r['H_egm2008']) for r in rows]);gv=s.sample(xy);actual=gv['solid_y']+60
 j=w.cell_ids(w.cell_coords(xy));final=actual.copy()
 for id,idx in plist.items():
  m=j==id
  if m.any():final[m]=idx.query(xy[m],tolerance=1e-5)+60
 tt=np.array([float(r['T2']) for r in rows]);g=np.array([float(r['GLO30_raw']) for r in rows]);d=np.array([float(r['GEDTM30']) for r in rows])
 out=[]
 for k,r in enumerate(rows):
  out.append({'sector':int(j[k]),'xz':xy[k].tolist(),'lonlat':ll[k].tolist(),'reference_atl08_H_egm2008':float(ref[k]),'reported_sigma_m':float(r['sigma']),'source_granule':r['file'],'beam':r['beam'],'segment':r['segment'],'dist_water_m':float(r['distance_water']),'dist_building_m':float(r['distance_building']),'T2_existing_m':float(tt[k]),'T6_actual_m':float(actual[k]) if np.isfinite(actual[k]) else None,'T7_actual_m':float(final[k]) if np.isfinite(final[k]) else None,'GEDTM30_m':float(d[k]),'GLO30_m':float(g[k]),'T6_error_m':float(actual[k]-ref[k]) if np.isfinite(actual[k]) else None,'T7_error_m':float(final[k]-ref[k]) if np.isfinite(final[k]) else None})
 top=sorted(reports,key=lambda a:(a['T6_above_GEDTM8m']+a['T6_below_GEDTM8m'],a['T6_vs_GEDTM30']['abs_max_m'] or 0),reverse=True)[:30]
 ta.save(O/'dem-sector-diagnostics.json',reports);ta.save(O/'dem-atl08-fixtures.json',out);ta.save(O/'dem-priority-sectors.json',top)
 # Save raw array for independent visual diagnostic maps, not an asset.
 np.savez_compressed(O/'raw_dem_diagnostic.npz',xz=q,sector=ids,raw_glo30_y=raw-60,gedtm30_y=dtm-60,t6_physical_y=t6-60,t7_physical_y=t7-60)
 rep={'policy':'All-city 60m diagnostic sample grid in dry city resource domain; raw GLO30 DSM, modeled GEDTM30 DTM and filtered ATL08 along-track evidence. No survey-authorized local correction, no auto replacing terrain heights.','grid_samples':len(q),'sectors_with_grid_samples':len(reports),'grid_missing_T6_physical':int((~np.isfinite(t6)).sum()),'grid_missing_T7_physical':int((~np.isfinite(t7)).sum()),'raw_GLO30_missing':int((~np.isfinite(raw)).sum()),'GEDTM30_missing':int((~np.isfinite(dtm)).sum()),'T6_vs_GLO30':errors(t6-raw),'T6_vs_GEDTM30':errors(t6-dtm),'T7_vs_GEDTM30':errors(t7-dtm),'GLO30_vs_GEDTM30':errors(raw-dtm),'T6_above_GEDTM8m':int(((t6-dtm)>8).sum()),'T6_below_GEDTM8m':int(((t6-dtm)<-8).sum()),'source_tiles':[t[1] for t in tiles],'GEDTM30_sha256':w.sha(R/'gedtm.tif'),'GEDTM30_crs':crs,'ATL08_pre_filtered_csv_sha256':w.sha(R/'checkpoints.csv'),'ATL08':{'source_points':len(rows),'T2_existing':errors(tt-ref),'GLO30':errors(g-ref),'GEDTM30':errors(d-ref),'actual_T6':errors(actual-ref),'actual_T7':errors(final-ref),'affected_points_in_T7_sectors':int(np.isin(j,list(plist)).sum()),'actually_changed_points_gt1mm':int((abs(actual-final)>.001).sum()),'max_delta_T7_m':float(np.nanmax(abs(actual-final)))},'recommended_action':'Source discrepancies prioritize future high-resolution DTM and local surveyed road/shore/bridge profiles, but do not alone license a map height patch.'}
 ta.save(O/'dem-summary.json',rep);print(json.dumps(rep,indent=2),flush=True)
if __name__=='__main__':main()

