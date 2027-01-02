"""Independent compact-stage checks against dense T7 and original T6."""
import base64,zlib,json,sys
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t7_adaptive_mesh as a
hybrid='--hybrid' in sys.argv
compact=w.OUT.parent/'patch-compact';p=w.OUT.parent/'patch-core-compact' if hybrid else compact;dense=a.DENSE
base=w.RoadPack();full=w.RoadPack(dense/'TomskT7Roads.t5r');new=w.RoadPack(compact/'TomskT7Roads.t5r')
def payload(r,i):
 off,n,*_=r.desc[i];return r.blob[off:off+n] if off else b''
assert [i for i in range(base.nt) if payload(base,i)!=payload(new,i)]==[872,1459]
assert [i for i in range(base.nt) if payload(full,i)!=payload(new,i)]==[872,1459]
s=w.Surfaces(use_t5_bridge=True);d0=json.loads((dense/'TomskT7Terrain.json').read_text('utf8'));d1=json.loads((p/'TomskT7Terrain.json').read_text('utf8'));assert d0.keys()==d1.keys()
mesh=lambda v:np.frombuffer(zlib.decompress(base64.b64decode(v['blob'])),dtype='<f4').reshape(-1,3,3)
idx={};roads={};stats=[];qa=json.loads((dense/'qa-fixture.json').read_text('utf8'))
for k,v in d1.items():
 i=int(k);before=mesh(d0[k]);after=mesh(v);b=w.MeshHeightIndex(before);c=w.MeshHeightIndex(after);idx[i]=c
 r=new.mesh(i);roads[i]=w.MeshHeightIndex(np.concatenate([v[ix] for v,ix in r[:3] if len(ix)]))
 # Independent dense mesh centroids and vertices in changed polygons, plus all
 # original sector-boundary samples, avoid any hidden gap/missing support.
 pts=np.concatenate([before.mean(axis=1)[:,[0,2]],before[::3].reshape(-1,3)[:,[0,2]]]);pts=np.unique(pts,axis=0);h=b.query(pts,tolerance=1e-5);g=c.query(pts,tolerance=1e-5);assert np.isfinite(h).all() and np.isfinite(g).all();e=abs(h-g);assert np.max(e)<.0022,(i,np.max(e))
 x,z=i%40,i//40;gx=s.gx[x*32:x*32+33];gz=s.gz[z*32:z*32+33];N=301;xb=np.linspace(gx[0],gx[-1],N);zb=np.linspace(gz[0],gz[-1],N);q=np.r_[np.c_[xb,np.full(N,gz[0])],np.c_[xb,np.full(N,gz[-1])],np.c_[np.full(N,gx[0]),zb],np.c_[np.full(N,gx[-1]),zb]].astype('float32').astype(float)
 hh=c.query(q,tolerance=1e-4);err=abs(hh-s.grid(q));assert np.isfinite(hh).all() and np.max(err)<.003
 # Test every rendered road centroid in changed sector against the actual hybrid or compact collider.
 rt=np.concatenate([v[ix] for v,ix in r[:3] if len(ix)]);centers=rt.mean(axis=1);ground=c.query(centers[:,[0,2]],tolerance=1e-5);skinerr=abs(centers[:,1]-ground-.018);assert np.isfinite(ground).all() and np.max(skinerr)<.0023,(i,np.max(skinerr))
 stats.append(dict(skin_samples=len(centers),max_skin_error_m=float(np.max(skinerr)),sector=i,dense_triangles=len(before),compact_triangles=len(after),dense_comparison_samples=len(pts),max_dense_height_error_m=float(np.max(e)),p95_dense_height_error_m=float(np.quantile(e,.95)),seam_samples=len(q),max_seam_error_m=float(np.max(err)),dense_road_triangles=full.desc[i][3],compact_road_triangles=new.desc[i][3],dense_road_payload_bytes=full.desc[i][1],compact_road_payload_bytes=new.desc[i][1]));print('COMPACT CHECK',stats[-1],flush=True)
for v in qa['probes']:
 i=int(v['sector']);q=[v['xz']];v['solid_y']=float(idx[i].query(q)[0]);v['skin_y']=float(roads[i].query(q)[0]);assert np.isfinite(v['solid_y']) and abs(v['skin_y']-v['solid_y']-.018)<.035
(p/'qa-fixture.json').write_text(json.dumps(qa,indent=2),encoding='utf8')
source=json.loads((p/'report.json').read_text('utf8'))['source_sha256'];assert all(w.sha(w.DATA/k)==v for k,v in source.items())
report=dict(hybrid=hybrid,runtime_road_pack=str((compact/'TomskT7Roads.t5r').relative_to(w.ROOT)),sectors=stats,unchanged_owner_payloads=base.nt-2,qa_probes=len(qa['probes']),source_hashes_unchanged=True)
(p/'independent-geometry.json').write_text(json.dumps(report,indent=2),encoding='utf8');print(json.dumps(report,indent=2))
