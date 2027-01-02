"""Independent archive QA, reads each compressed cell and checks ID, assignment, provenance and surface mask."""
from pathlib import Path
import collections, gzip, hashlib, json, math
import numpy as np
from PIL import Image
R=Path(__file__).resolve().parents[1];O=R/'docs/tomsk-t9-urban-fill'
i=json.loads((O/'TomskT9Cells.index.json').read_text('utf8'));p=O/'TomskT9Cells.pack';mask=np.asarray(Image.open(O/'TomskT9Green.png'));verge=np.asarray(Image.open(O/'TomskT9VergeTint.png'));ids=set();bad=[];n=collections.Counter();src=collections.Counter();prev=0;dims=np.array([19827.137455,21293.931121]);marked=np.array([-2727.759419755149,2208.9455960783685]);local=collections.Counter()
with p.open('rb') as f:
 for key,ref in sorted(i['cells'].items(),key=lambda kv:kv[1][0]):
  off,size,count=ref
  if off!=prev:bad.append([key,'non-contiguous block']);prev=off+size
  else:prev=off+size
  f.seek(off);rows=json.loads(gzip.decompress(f.read(size)))
  if len(rows)!=count:bad.append([key,'row count'])
  for ident,kind,x,y,z,h,yaw,tone,rank,source in rows:
   if ident in ids or key!=f'{math.floor(x/256)}:{math.floor(z/256)}' or not all(math.isfinite(v) for v in (x,y,z,h,yaw,tone,rank)) or not 0<=rank<=1 or not source:bad.append([ident,'invalid identity/position/value'])
   ids.add(ident);n[kind]+=1;src[source]+=1
   if np.linalg.norm(np.array([x,z])-marked)<70:local[kind]+=1
   if kind in ('tree','pine','shrub','verge_grass'):
    px=np.clip(np.floor((np.array([x,z])/dims+.5)*np.array([mask.shape[1],mask.shape[0]])).astype(int),0,np.array([mask.shape[1]-1,mask.shape[0]-1]));
    if (verge if kind=='verge_grass' else mask)[px[1],px[0]]==0:bad.append([ident,'green mask mismatch'])
if p.stat().st_size!=prev or hashlib.sha256(p.read_bytes()).hexdigest()!=i['pack_sha256']:bad.append(['pack','hash/length'])
if dict(n)!=i['counts']:bad.append(['pack','count summary'])
a={'cells':len(i['cells']),'rows':len(ids),'counts':dict(n),'source_counts':dict(src),'marked_zone_within_70m':dict(local),'failures':len(bad),'details':bad[:30]};(O/'qa-t9'/'pack-independent.json').write_text(json.dumps(a,indent=2),encoding='utf8');print(json.dumps(a));raise SystemExit(1 if bad else 0)

