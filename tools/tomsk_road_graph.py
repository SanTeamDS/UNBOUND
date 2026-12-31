"""Pack T5 road graph for streamed reads. Exact OSM provenance stored in owner JSON records; no navigation claim."""
from pathlib import Path
import struct,gzip,json,hashlib
import numpy as np
ROOT=Path(__file__).resolve().parents[1]
P=ROOT/'build/tomsk_t5_prep/handoff';OUT=ROOT/'build/tomsk_t5_integration'
M=json.loads((P/'sector-manifest.json').read_text('utf-8'));NX,NZ=40,43;N=NX*NZ
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def sid(k):
 x,z=map(int,k.split(','));assert 0<=x<NX and 0<=z<NZ,(x,z);return z*NX+x
owner={sid(k):e for k,e in M['owner_chunks'].items()}
tags=json.loads(gzip.decompress((P.parent/'graph/source-way-tags.json.gz').read_bytes()))
edges=sum(v['edges'] for v in owner.values());edge_owner=np.full(edges,-1,dtype='<i4');off=np.zeros(N+1,dtype='<i4');refs=[]
for n in range(N):
 k=f'{n%NX},{n//NX}'
 es=M['sector_dependencies'].get(k,{}).get('edge_ids',[])
 assert len(es)==len(set(es));assert all(0<=i<edges for i in es);refs+=es;off[n+1]=len(refs)
refs=np.asarray(refs,dtype='<i4')
payload=32+24*N+4*(edges+N+1+len(refs))
pos=payload;chunks=[];desc=[]
for n in range(N):
 if n not in owner:desc.append(struct.pack('<Q4I',0,0,0,0,0));continue
 v=owner[n];p=P/v['file'];assert sha(p)==v['sha256'];b=p.read_bytes();raw=gzip.decompress(b);d=json.loads(raw)
 edgeids=[q['id'] for q in d['edge_records']]
 d['source_way_tags']={str(q['way_id']):tags[str(q['way_id'])] for q in d['edge_records']}
 raw=json.dumps(d,ensure_ascii=False,separators=(',',':'),allow_nan=False).encode();b=gzip.compress(raw,compresslevel=5,mtime=0)
 assert len(edgeids)==v['edges'] and all(edge_owner[i]<0 for i in edgeids) and len(edgeids)==len(set(edgeids))
 edge_owner[edgeids]=n
 desc.append(struct.pack('<Q4I',pos,len(b),len(raw),len(edgeids),0));pos+=len(b);chunks.append(b)
assert np.all(edge_owner>=0)
header=struct.pack('<4s7I',b'T5G1',1,NX,NZ,N,edges,len(refs),payload)
metadata={k:json.loads(gzip.decompress(p.read_bytes())) for k,p in [('turn_restrictions',P.parent/'graph/turn-restrictions.json.gz'),('motorcar_turn_candidates',P/'ordinary-motorcar-turn-candidates.json.gz'),('highway_areas',P/'mapped-highway-areas.json.gz')]}
meta_raw=json.dumps(metadata,ensure_ascii=False,separators=(',',':')).encode();meta=gzip.compress(meta_raw,compresslevel=5,mtime=0)
p=OUT/'TomskRoadGraph.t5g';p.write_bytes(header+b''.join(desc)+edge_owner.tobytes()+off.tobytes()+refs.tobytes()+b''.join(chunks)+meta+struct.pack('<QII',pos,len(meta),len(meta_raw)))
print('graph pack',p.stat().st_size,edges,len(refs),sha(p),flush=True)
(OUT/'graph-pack-validation.json').write_text(json.dumps({'edge_count':edges,'references':len(refs),'owner_sectors':len(owner),'sha256':sha(p),'bytes':p.stat().st_size,'input_sha256':sha(P/'sector-manifest.json')},indent=2))
