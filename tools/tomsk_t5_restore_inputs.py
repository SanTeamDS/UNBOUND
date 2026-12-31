"""Restore accepted offline T5 owner chunks from the exported source graph pack.
No network, no gameplay edits. Reproduces original graph/road bake inputs from tracked sources.
"""
from pathlib import Path
import struct,gzip,json,hashlib,argparse
ROOT=Path(__file__).resolve().parents[1]
def sha(a):return hashlib.sha256(a).hexdigest()
def encode(obj):return gzip.compress(json.dumps(obj,ensure_ascii=False,separators=(',',':'),allow_nan=False).encode(),compresslevel=5,mtime=0)
def write_safe(p,b):
 p.parent.mkdir(parents=True,exist_ok=True)
 if p.exists() and p.read_bytes()!=b:raise RuntimeError('Refusing to overwrite differing input '+str(p))
 p.write_bytes(b)
def main():
 ap=argparse.ArgumentParser();ap.add_argument('--target',type=Path,default=ROOT/'build/tomsk_t5_prep');ap.add_argument('--bridge-target',type=Path,default=ROOT/'build/tomsk_t5_bridge_research');ap.parse_args()
 a=ap.parse_args();d=ROOT/'docs/tomsk-t5';g=ROOT/'godot/game/world/tomsk/TomskRoadGraph.t5g'
 data=g.read_bytes();magic,version,x,z,n,ne,nr,payload=struct.unpack_from('<4s7I',data)
 assert magic==b'T5G1' and version==1 and x==40 and z==43 and n==1720
 original=(d/'sector-manifest.json').read_bytes();m=json.loads(original)
 write_safe(a.target/'handoff/sector-manifest.json',original)
 tags={};ct=0
 for key,info in m['owner_chunks'].items():
  xx,zz=map(int,key.split(','));id=zz*40+xx
  off,size,rawsize,count,_=struct.unpack_from('<Q4I',data,32+24*id)
  raw=gzip.decompress(data[off:off+size]);assert len(raw)==rawsize
  obj=json.loads(raw);tags.update(obj.pop('source_way_tags'));v=encode(obj)
  assert len(obj['edge_records'])==count and sha(v)==info['sha256'],('owner chunk reproducibility',key)
  write_safe(a.target/'handoff'/info['file'],v);ct+=count
 assert ct==ne
 off,size,rawsize=struct.unpack_from('<QII',data,len(data)-16);raw=gzip.decompress(data[off:off+size]);assert len(raw)==rawsize
 meta=json.loads(raw)
 write_safe(a.target/'graph/source-way-tags.json.gz',encode(tags))
 write_safe(a.target/'graph/turn-restrictions.json.gz',encode(meta['turn_restrictions']))
 write_safe(a.target/'handoff/ordinary-motorcar-turn-candidates.json.gz',encode(meta['motorcar_turn_candidates']))
 write_safe(a.target/'handoff/mapped-highway-areas.json.gz',encode(meta['highway_areas']))
 write_safe(a.bridge_target/'aptekar-sector-776.json.gz',(d/'aptekar-sector-776.json.gz').read_bytes())
 print('restored',ct,'exact accepted owner edges',len(m['owner_chunks']),'chunks')
if __name__=='__main__':main()
