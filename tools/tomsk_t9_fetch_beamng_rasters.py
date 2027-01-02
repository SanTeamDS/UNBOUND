"""T9: the same open land-cover + canopy data as BeamNG.Earth, cropped to Tomsk.
Do not download full global source tiles; only read bounding windows using GDAL HTTP Range.
CC BY 4.0: ESA WorldCover 2021 v200 and Meta/WRI CHMv2 v2-ml3, reprojected.
"""
from pathlib import Path
import sys,math,json,hashlib,time
R=Path(__file__).resolve().parents[1];sys.path[:0]=[str(R/'build/tomsk_relief_research/py'),str(R/'build/tomsk_t2/py'),str(R/'build/tomsk_py'),str(R/'build/tomsk_t4_prep')]
import rasterio, numpy as np
from rasterio.windows import from_bounds,Window
from rasterio.warp import reproject,Resampling,transform_bounds
from rasterio.transform import from_bounds as affine_bounds
from affine import Affine
from pyproj import Transformer
import pipeline as p
O=R/'docs/tomsk-t9-urban-fill';O.mkdir(exist_ok=True)
B=R/'build/tomsk_t9_urban_fill';B.mkdir(exist_ok=True)
WC='https://esa-worldcover.s3.eu-central-1.amazonaws.com/v200/2021/map/ESA_WorldCover_10m_2021_v200_{}_Map.tif'
CH='https://dataforgood-fb-data.s3.amazonaws.com/forests/v2/global/dinov3_global_chm_v2_ml3/chm/{}.tif'
CRS=p.tm.srs
BOUNDS=(p.E-p.W/2,p.N-p.D/2,p.E+p.W/2,p.N+p.D/2)
LONLAT=transform_bounds(CRS,'EPSG:4326',*BOUNDS,densify_pts=21)

def qk(x,y,z=10):return ''.join(str(((x>>i)&1)+2*((y>>i)&1)) for i in range(z-1,-1,-1))
def slippy(lon,lat,z=10):
 n=1<<z; return int((lon+180)/360*n),int((1-math.asinh(math.tan(math.radians(lat)))/math.pi)/2*n)
def urltiles():
 l,b,r,t=LONLAT;xs,ys=slippy(l,t);xe,ye=slippy(r,b)
 return [CH.format(qk(x,y)) for y in range(ys,ye+1) for x in range(xs,xe+1)]
def crop(urls,meters,kind):
 h=int(math.ceil(p.D/meters));w=int(math.ceil(p.W/meters));tf=affine_bounds(*BOUNDS,w,h);nodata=255 if kind=='canopy' else 0;dest=np.full((h,w),nodata,np.uint8);sources=[]
 for uri in urls:
  print('open',kind,uri,flush=True)
  with rasterio.open(uri) as ds:
   want=transform_bounds(CRS,ds.crs,*BOUNDS,densify_pts=31);bb=ds.bounds
   overlap=(max(bb.left,want[0]),max(bb.bottom,want[1]),min(bb.right,want[2]),min(bb.top,want[3]));
   if overlap[0]>=overlap[2] or overlap[1]>=overlap[3]:continue
   win=from_bounds(*overlap,ds.transform);c0=max(0,math.floor(win.col_off)-4);r0=max(0,math.floor(win.row_off)-4);c1=min(ds.width,math.ceil(win.col_off+win.width)+4);r1=min(ds.height,math.ceil(win.row_off+win.height)+4);win=Window(c0,r0,c1-c0,r1-r0)
   # Web Mercator ground resolution at Tomsk is ~0.66 m, so a ~2 m output uses ~3x reduced source. Keep crown peaks (max resampling) where possible.
   ratio=2 if kind=='canopy' else 1
   ow=math.ceil(win.width/ratio);oh=math.ceil(win.height/ratio)
   print('read',win,'reduced shape',oh,ow,flush=True)
   arr=ds.read(1,window=win,out_shape=(oh,ow),resampling=Resampling.nearest)
   dtf=ds.window_transform(win)*Affine.scale(win.width/ow,win.height/oh)
   out=np.full((h,w),nodata,np.uint8)
   reproject(arr,out,src_transform=dtf,src_crs=ds.crs,src_nodata=nodata,dst_transform=tf,dst_crs=CRS,dst_nodata=nodata,resampling=Resampling.nearest if kind=='landcover' else Resampling.max,num_threads=2)
   ok=out!=nodata;dest[ok]=out[ok];sources.append({'url':uri,'source_window':[c0,r0,c1,r1],'source_resolution':list(ds.res),'window_sha256':hashlib.sha256(arr.tobytes()).hexdigest(),'target_valid_pixels':int(ok.sum())});print('valid',int(ok.sum()),flush=True)
   del out,arr
 return dest,{'kind':kind,'sources':sources,'width':w,'height':h,'meters_per_pixel':[p.W/w,p.D/h],'crs':CRS,'bounds':BOUNDS,'valid_pixels':int(np.count_nonzero(dest!=nodata)),'classes':{str(int(k)):int(v) for k,v in zip(*np.unique(dest,return_counts=True))}}

if __name__=='__main__':
 with rasterio.Env(GDAL_DISABLE_READDIR_ON_OPEN='EMPTY_DIR',CPL_VSIL_CURL_ALLOWED_EXTENSIONS='.tif',GDAL_HTTP_TIMEOUT='40',GDAL_HTTP_MAX_RETRY='2',GDAL_HTTP_RETRY_DELAY='1',GDAL_CACHEMAX=64*1024*1024):
  metadata=[]
  for name,urls,meters in [('landcover',[WC.format('N54E084')],5),('canopy',urltiles(),2)]:
   file=B/(name+'.npz');mf=B/(name+'.json')
   if file.exists() and mf.exists(): metadata.append(json.loads(mf.read_text('utf8')));print('already saved',name,flush=True);continue
   arr,meta=crop(urls,meters,name);np.savez_compressed(file,data=arr);meta['archive_sha256']=hashlib.sha256(file.read_bytes()).hexdigest();mf.write_text(json.dumps(meta,indent=2),encoding='utf8');metadata.append(meta);print(name,'saved',file.stat().st_size,flush=True)
  (O/'raster-source-manifest.json').write_text(json.dumps({'beamng_earth_commit':'8c09ea1d64a49fd1f9ee9e0eda95ba7edce76d9b','worldcover':'ESA WorldCover project 2021 v200, CC BY 4.0, processed/reprojected','canopy':'Meta and World Resources Institute CHMv2 v2-ml3, CC BY 4.0, processed/reprojected','licence':'https://creativecommons.org/licenses/by/4.0/','raster':metadata},indent=2),encoding='utf8')

