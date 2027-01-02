"""Read the pinned Overture building release for the urban T7 walking pilot.
No external geometry enters gameplay here; archive exact rows and source licenses.
"""
from pathlib import Path
import sys,json,gzip,hashlib,datetime
import numpy as np
import tomsk_t7_world_patch as w
import pyarrow.parquet as pq,pyarrow.fs as fs,pyarrow.compute as pc
from pyproj import Proj
ROOT=w.ROOT;OUT=ROOT/'build/tomsk_t7_pedestrian';OUT.mkdir(exist_ok=True)
manifest=json.loads((ROOT/'docs/tomsk-t4/overture_extract_manifest.json').read_text('utf8'))
# 3 x 4 sectors including the connected Nakhimova–Arkady district.
SECTORS=[z*40+x for z in range(23,27) for x in range(13,17)]
proj=Proj('+proj=tmerc +lat_0=56.475 +lon_0=85 +k=1 +ellps=WGS84');offset=np.array([-695.647442169,.156517623]);low=w.ORIGIN+500*np.array([13,23]);high=w.ORIGIN+500*np.array([17,27]);corners=np.array([[a,b] for a in [low[0],high[0]] for b in [low[1],high[1]]]);lon,lat=proj(corners[:,0]+offset[0],offset[1]-corners[:,1],inverse=True);B=(float(min(lon))-.0001,float(min(lat))-.0001,float(max(lon))+.0001,float(max(lat))+.0001);print('BBOX',B,flush=True)
aws=fs.S3FileSystem(anonymous=True,region='us-west-2',request_timeout=25,connect_timeout=12);out=[]
from urllib.parse import urlparse
for url in manifest['source_files']:
 u=urlparse(url);path=u.netloc.split('.')[0]+u.path;print('FILE',path,flush=True);pf=pq.ParquetFile(aws.open_input_file(path));md=pf.metadata;groups=[]
 for i in range(md.num_row_groups):
  m=md.row_group(i);sd={}
  for j in range(m.num_columns):
   c=m.column(j);k=c.path_in_schema
   if 'bbox.' in k and c.statistics and c.statistics.has_min_max:sd[k]=[float(c.statistics.min),float(c.statistics.max)]
  if len(sd)==4 and (sd['bbox.xmin'][0]>B[2] or sd['bbox.xmax'][1]<B[0] or sd['bbox.ymin'][0]>B[3] or sd['bbox.ymax'][1]<B[1]):continue
  groups.append(i)
 print('row groups',groups,flush=True)
 for i in groups:
  b=pf.read_row_group(i,columns=['bbox']);bb=b['bbox'].combine_chunks();mask=pc.and_(pc.and_(pc.less_equal(bb.field('xmin'),B[2]),pc.greater_equal(bb.field('xmax'),B[0])),pc.and_(pc.less_equal(bb.field('ymin'),B[3]),pc.greater_equal(bb.field('ymax'),B[1])));n=pc.sum(pc.cast(mask,'int32')).as_py();
  if not n:continue
  cols=['id','bbox','geometry','height','num_floors','sources','has_parts','min_height','min_floor','is_underground','class','subtype'];t=pf.read_row_group(i,columns=cols).filter(mask)
  for row in t.to_pylist():row['geometry']=row['geometry'].hex();out.append(row)
  print('GROUP',i,n,flush=True)
path=OUT/'overture-district-raw.json.gz';assert not path.exists();raw=json.dumps(out,ensure_ascii=False,separators=(',',':')).encode('utf8');path.write_bytes(gzip.compress(raw,mtime=0));report=dict(release=manifest['release'],source_files=manifest['source_files'],bbox=B,sectors=SECTORS,records=len(out),sha256=hashlib.sha256(path.read_bytes()).hexdigest(),retrieved_utc=datetime.datetime.now(datetime.timezone.utc).isoformat(),license='ODbL 1.0; Overture Maps Foundation and per-feature source attribution',license_url='https://docs.overturemaps.org/attribution/');(OUT/'overture-district-manifest.json').write_text(json.dumps(report,indent=2),encoding='utf8');print('DONE',report,flush=True)
