"""Independent read-only verification of the isolated T7 World experiment."""
import base64,json,pathlib,sys,zlib
import numpy as np
ROOT=pathlib.Path(__file__).resolve().parents[1]
for entry in ("build/tomsk_t2/py","build/tomsk_py","build/tomsk_relief_research/py","tools/tomsk_t6_qa"):
    sys.path.append(str(ROOT/entry))
from geometry_core import Surfaces,MeshHeightIndex,DATA,sha
from audit_road_pack import RoadPack
p=ROOT/"build/tomsk_t7_patch_world"
stage=p/"patch"
a=RoadPack();b=RoadPack(stage/"TomskT7Roads.t5r")
changed=[]
for i in range(a.nt):
    x,y=a.desc[i],b.desc[i]
    pa=a.blob[x[0]:x[0]+x[1]] if x[0] else b""
    pb=b.blob[y[0]:y[0]+y[1]] if y[0] else b""
    if pa!=pb:changed.append(i)
assert changed==[872,1459]
s=Surfaces(use_t5_bridge=True)
patch=json.loads((stage/"TomskT7Terrain.json").read_text("utf-8"))
seams=[]
for k,v in patch.items():
    i=int(k);raw=np.frombuffer(zlib.decompress(base64.b64decode(v["blob"])),dtype="<f4").reshape(-1,3,3)
    ix=MeshHeightIndex(raw);x,z=i%40,i//40
    gx=s.gx[x*32:x*32+33];gz=s.gz[z*32:z*32+33];N=301
    xb=np.linspace(gx[0],gx[-1],N);zb=np.linspace(gz[0],gz[-1],N)
    pts=np.r_[np.c_[xb,np.full(N,gz[0])],np.c_[xb,np.full(N,gz[-1])],np.c_[np.full(N,gx[0]),zb],np.c_[np.full(N,gx[-1]),zb]].astype("float32").astype(float)
    h=ix.query(pts,tolerance=1e-4);err=abs(h-s.grid(pts))
    assert np.all(np.isfinite(h)) and np.nanmax(err)<.003
    seams.append({"sector":i,"canonical_boundary_queries":len(pts),"misses":0,"max_abs_error_m":float(np.nanmax(err))})
source=json.loads((stage/"report.json").read_text("utf-8"))["source_sha256"]
assert all(sha(DATA/name)==expected for name,expected in source.items())
base=json.loads((p/"baseline-test.json").read_text("utf-8-sig"))
trial=json.loads((p/"patch-test.json").read_text("utf-8-sig"))
assert base["failures"]==trial["failures"]==0 and base["checks"]==trial["checks"]==7
assert len(base["rays"]["records"])==len(trial["rays"]["records"])==54
assert all(a["xz"]==b["xz"] for a,b in zip(base["rays"]["records"],trial["rays"]["records"]))
dy=[b["actual_y"]-a["actual_y"] for a,b in zip(base["rays"]["records"],trial["rays"]["records"])]
print(json.dumps({"changed_road_owners":changed,"unchanged_owner_payloads":a.nt-len(changed),"seams":seams,"baseline_checks":base["checks"],"patch_checks":trial["checks"],"measured_patch_y_delta_range_m":[min(dy),max(dy)],"source_hashes_unchanged":True},indent=2))

