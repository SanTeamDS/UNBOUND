"""Build two pilot T7 road/terrain replacements for an isolated Godot World.

Never changes current Godot resources. Outputs only build/tomsk_t7_patch_world/patch.
Uses actual T6 faces and the previously validated candidate strip; intersections
split both support and skin so each point has a single continuous support.
"""
from pathlib import Path
import argparse,base64,gzip,hashlib,json,math,struct,sys,zlib
import numpy as np
ROOT=Path(__file__).resolve().parents[1]
for entry in ("build/tomsk_t2/py","build/tomsk_py","build/tomsk_relief_research/py","tools/tomsk_t6_qa"):
    sys.path.append(str(ROOT/entry))
import shapely as S
from shapely.geometry import box
from shapely.strtree import STRtree
from geometry_core import Surfaces,MeshHeightIndex,DATA,ORIGIN,TILE,COLS,ROWS,cell_coords,cell_ids
from audit_road_pack import RoadPack
SOURCE=ROOT/"build/tomsk_t7_road_profiles"
OUT=ROOT/"build/tomsk_t7_patch_world/patch"

def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def cross(a,b):return a[...,0]*b[...,1]-a[...,1]*b[...,0]
def orient(t):
    x=t[:,:,[0,2]]
    c=cross(x[:,1]-x[:,0],x[:,2]-x[:,0])
    t=t.copy();t[c<0]=t[c<0][:,[0,2,1]]
    return t
def y_at(t,xz):
    a=t[:,0][:,[0,2]];u=t[:,1][:,[0,2]]-a;v=t[:,2][:,[0,2]]-a
    w=xz-a[:,None,:];den=cross(u,v)
    u0=cross(w,v[:,None,:])/den[:,None];v0=cross(u[:,None,:],w)/den[:,None]
    return t[:,0,1][:,None]+u0*(t[:,1,1]-t[:,0,1])[:,None]+v0*(t[:,2,1]-t[:,0,1])[:,None]
def parts(g,ids):
    for _ in range(4):
        types=S.get_type_id(g);good=(types==3)&(S.area(g)>1e-10);etc=(types==6)|(types==7)
        if not etc.any():return g[good],ids[good]
        part,owner=S.get_parts(g[etc],return_index=True)
        g=np.r_[g[good],part];ids=np.r_[ids[good],ids[etc][owner]]
    raise ValueError("unexpected nested geometry")
def tess(g,ids):
    g,map0=parts(g,ids)
    if not len(g):return np.empty((0,3,2)),np.empty(0,dtype=int)
    raw,at=S.get_parts(S.constrained_delaunay_triangles(g),return_index=True)
    good=(S.get_type_id(raw)==3)&(S.area(raw)>1e-10);raw=raw[good];at=at[good]
    xy,ix=S.get_coordinates(raw,return_index=True)
    assert len(xy)==4*len(raw) and np.all(np.bincount(ix,minlength=len(raw))==4)
    return xy.reshape(-1,4,2)[:,:3],map0[at]
def split(tris,patch,tree,patchpolys,union):
    if not len(tris):return tris,0
    xy=tris[:,:,[0,2]];polys=S.polygons(xy)
    bi,pi=tree.query(polys,predicate="intersects")
    if len(bi)==0:return tris,0
    inte=S.intersection(polys[bi],patchpolys[pi]);ok=S.area(inte)>1e-10
    bi,pi,inte=bi[ok],pi[ok],inte[ok]
    if not len(bi):return tris,0
    affected=np.unique(bi);untouched=tris[~np.isin(np.arange(len(tris)),affected)]
    # Exterior pieces retain exact original triangle plane.
    outside=S.difference(polys[affected],union);q,own=tess(outside,affected)
    outer=np.stack([q[:,:,0],y_at(tris[own],q),q[:,:,1]],axis=2) if len(q) else np.empty((0,3,3))
    # Every intersection is split on the original plane AND patch plane.
    q,pair=tess(inte,np.arange(len(inte)))
    inner=np.stack([q[:,:,0],y_at(tris[bi[pair]],q)+y_at(patch[pi[pair]],q),q[:,:,1]],axis=2)
    result=orient(np.concatenate([untouched,outer,inner]))
    assert np.isfinite(result).all()
    return result,int(len(affected))
def quantize(tris,origin=None):
    v=tris.copy()
    if origin is not None:v[:,:,[0,2]]-=origin
    f=v.astype("<f4")
    x=f[:,:,[0,2]].astype(float);c=cross(x[:,1]-x[:,0],x[:,2]-x[:,0]);good=abs(c)>1e-10
    f=f[good];c=c[good];f[c<0]=f[c<0][:,[0,2,1]]
    return f,int((~good).sum())
def grid_faces(s,id):
    x,z=id%COLS,id//COLS
    X,Z=np.meshgrid(s.gx[x*32:x*32+33],s.gz[z*32:z*32+33])
    v=np.stack([X,s.elev[z*32:z*32+33,x*32:x*32+33],Z],axis=2)
    a,b,c,d=v[:-1,:-1],v[:-1,1:],v[1:,:-1],v[1:,1:]
    return np.concatenate([np.stack([a,b,c],axis=2).reshape(-1,3,3),np.stack([b,d,c],axis=2).reshape(-1,3,3)]).astype("<f4").astype(float)
def patch_from_strip(file,s,basanda_scale=1.0):
    data=dict(np.load(file));q=data["xz"];d=data["delta"].copy()
    # The southern strip grazes a T3 clipped cell (1419). This first trial
    # retains only full tile 1459, with explicit taper before its north edge.
    if file.name.startswith("basandayskaya"):
        edge=s.gz[(1459//40)*32]
        t=np.clip((q[:,:,1]-edge-3.0)/8.0,0,1);d*=t*t*(3-2*t)*basanda_scale
    before=data["delta"]
    v=np.stack([q[:,:,0],d,q[:,:,1]],axis=2)
    a,b,c,e=v[:-1,:-1],v[:-1,1:],v[1:,:-1],v[1:,1:]
    t=np.concatenate([np.stack([a,b,c],axis=2).reshape(-1,3,3),np.stack([b,e,c],axis=2).reshape(-1,3,3)])
    t=t[np.any(abs(t[:,:,1])>1e-8,axis=1)]
    # Cast patch plan XZ once to exact canonical values, same everywhere.
    t[:,:,[0,2]]=t[:,:,[0,2]].astype("<f4").astype(float)
    t=orient(t)
    ids=np.unique(cell_ids(cell_coords(t[:,:,[0,2]].reshape(-1,2))))
    assert len(ids)==1 and s.flags[ids[0]]==1 and s.modified[ids[0]]==0, (file.name,ids)
    data["delta"]=d
    return int(ids[0]),t,data,{"file":file.name,"patch_triangles":len(t),"max_delta_m":float(abs(d).max()),"taper_reduction_m":float(np.max(abs(before-d)))}
def encode_group(tris,origin):
    f,removed=quantize(tris,origin);flat=f.reshape(-1,3)
    v,rev=np.unique(flat,axis=0,return_inverse=True)
    ix=rev.reshape(-1,3).astype("<i4")
    return struct.pack("<II",len(v),ix.size)+v.astype("<f4").tobytes()+ix.tobytes(),len(ix),len(v),removed
def raw_group_bytes(raw):
    pos=16;out=[]
    for _ in range(5):
        a=pos;nv,ni=struct.unpack_from("<II",raw,pos);pos+=8+nv*12+ni*4
        out.append((raw[a:pos],ni//3,nv))
    assert pos==len(raw)
    return out
def mesh_stats(tris,original):
    orig=S.union_all(S.polygons(original[:,:,[0,2]]))
    p=S.polygons(tris[:,:,[0,2]].astype(float));union=S.union_all(p)
    return {"triangles_before":len(original),"triangles_after":len(tris),"uncovered_m2":float(orig.difference(union).area),"outside_m2":float(union.difference(orig).area),"projected_overlap_m2":max(0.,float(S.area(p).sum()-union.area))}
def select_drive(data,id,index,road_index):
    xy=data["center_xz"];d=data["delta"][:,32];ss=data["s"]
    k=int(np.argmax(abs(d)));best=None
    for a in range(max(0,k-20),k+1):
        for b in range(k,min(len(xy),k+25)):
            if b<=a:continue
            u=xy[b]-xy[a];L=float(np.linalg.norm(u))
            if L<22 or L>46:continue
            v=xy[a:b+1]-xy[a];lat=float(np.max(abs(cross(v,u)/L)))
            if lat>.25:continue
            # Verify traversed chord road skin at 3 lateral offsets.
            n=np.array([-u[1],u[0]])/L; path=xy[a]+np.linspace(0,1,25)[:,None]*u
            pts=(path[:,None,:]+n[None,None,:]*np.array([-1.,0,1.])[None,:,None]).reshape(-1,2)
            gg=index.query(pts);rr=road_index.query(pts)
            if not np.isfinite(gg).all() or not np.isfinite(rr).all() or np.max(abs(rr-gg-.018))>.035:continue
            if best is None or L>best[0]:best=(L,a,b,lat)
    probes=[]
    for i in np.linspace(2,len(xy)-3,9).astype(int):
        for j in (29,32,35):
            q=data["xz"][i,j];h=float(index.query([q])[0]);r=float(road_index.query([q])[0])
            if np.isfinite(h) and np.isfinite(r):probes.append({"xz":q.tolist(),"solid_y":h,"skin_y":r,"delta_m":float(data["delta"][i,j])})
    if best is None:return probes,[]
    L,a,b,lat=best;start=xy[a];end=xy[b]
    runs=[]
    for aa,bb in ((start,end),(end,start)):
        u=bb-aa
        runs.append({"start_xz":aa.tolist(),"end_xz":bb.tolist(),"yaw_rad":math.atan2(-u[0],-u[1]),"distance_m":L,"chord_error_m":lat,"sector":id})
    return probes,runs
def main():
    global OUT
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--basanda-scale',type=float,default=1.0)
    args=parser.parse_args()
    if not 0.0<args.basanda_scale<=1.0:raise ValueError('Scale must be in (0,1]')
    if args.basanda_scale!=1.0:OUT=OUT.parent/('patch-basanda-'+str(args.basanda_scale))
    if OUT.exists():raise RuntimeError("Stage exists; choose a fresh stage, do not overwrite")
    OUT.mkdir(parents=True)
    s=Surfaces(use_t5_bridge=True);rp=RoadPack()
    originals={p.name:sha(p) for p in (DATA/"TomskElevationSmooth.tres",DATA/"TomskIsland.tres",DATA/"TomskBuildings.t4b",DATA/"TomskRoads.t5r",DATA/"TomskRoadGraph.t5g")}
    tile_json={};payloads={};reports=[];fixture={"probes":[],"runs":[]}
    for path in sorted(SOURCE.glob("*corridor-diagnostic.npz")):
        id,patch,strip,info=patch_from_strip(path,s,args.basanda_scale)
        pp=S.polygons(patch[:,:,[0,2]]);assert np.all(S.area(pp)>1e-10)
        tree=STRtree(pp);pu=S.union_all(pp)
        base=grid_faces(s,id);t,n=split(base,patch,tree,pp,pu)
        faces,dropped=quantize(t);info.update(mesh_stats(faces,base))
        info.update({"sector":id,"original_triangles_affected":n,"quantized_degenerate_dropped":dropped})
        assert info["uncovered_m2"]<.03 and info["outside_m2"]<.03 and info["projected_overlap_m2"]<.03,info
        flat=faces.reshape(-1,3)
        tile_json[str(id)]={"count":len(flat),"blob":base64.b64encode(zlib.compress(flat.tobytes(),9)).decode("ascii")}
        origin=ORIGIN+TILE*np.array([id%COLS,id//COLS])
        off,size,_,_,_=rp.desc[id];raw=gzip.decompress(rp.blob[off:off+size]);groups=raw_group_bytes(raw);decoded=rp.mesh(id)
        new_groups=[];newtris=[];group_reports=[]
        for group,(pts,ix) in enumerate(decoded):
            if group>=3:
                new_groups.append(groups[group]);continue
            original=pts[ix]
            if not len(original):new_groups.append(groups[group]);continue
            f,affected=split(original,patch,tree,pp,pu)
            if not affected:
                new_groups.append(groups[group]);newtris.append(original);continue
            enc,nt,nv,removed=encode_group(f,origin)
            q,_=quantize(f,origin);q=q.astype(float);q[:,:,[0,2]]+=origin
            newtris.append(q)
            group_reports.append({"group":group,"affected":affected,"removed":removed,**mesh_stats(q,original)})
            new_groups.append((enc,nt,nv))
        raw2=struct.pack("<4s3I",b"T5M1",1,5,0)+b"".join(x[0] for x in new_groups)
        packed=gzip.compress(raw2,compresslevel=6,mtime=0);payloads[id]=(packed,len(raw2),sum(x[1] for x in new_groups),sum(x[2] for x in new_groups))
        ground_idx=MeshHeightIndex(faces);road_idx=MeshHeightIndex(np.concatenate(newtris))
        # Sample the actual skin centroids in modified patch only.
        centers=np.concatenate(newtris).mean(axis=1);inside=S.intersects_xy(pu,centers[:,0],centers[:,2])
        real=ground_idx.query(centers[inside][:,[0,2]])
        err=np.abs(centers[inside,1]-real-.018)
        info["road_groups"]=group_reports;info["road_patch_centroids"]=int(inside.sum());info["max_road_support_error_m"]=float(np.nanmax(err));info["missing_road_support"]=int(np.sum(~np.isfinite(real)))
        assert info["max_road_support_error_m"]<.035 and info["missing_road_support"]==0,info
        p,r=select_drive(strip,id,ground_idx,road_idx)
        fixture["probes"].extend({"sector":id,**q} for q in p);fixture["runs"].extend(r)
        info["drive_runs"]=len(r);reports.append(info);print("T7 STAGE",info,flush=True)
    # Copy unchanged compressed owner chunks verbatim and rebuild descriptors.
    payload=rp.payload;header=rp.blob[:32];descs=[];chunks=[]
    for id,desc in enumerate(rp.desc):
        if id in payloads:b,rawsz,nt,nv=payloads[id]
        elif desc[0]:b=rp.blob[desc[0]:desc[0]+desc[1]];rawsz,nt,nv=desc[2:]
        else:descs.append(struct.pack("<Q4I",0,0,0,0,0));continue
        descs.append(struct.pack("<Q4I",payload,len(b),rawsz,nt,nv));chunks.append(b);payload+=len(b)
    pack=OUT/"TomskT7Roads.t5r";pack.write_bytes(header+b"".join(descs)+b"".join(chunks))
    (OUT/"TomskT7Terrain.json").write_text(json.dumps(tile_json,separators=(",",":")),encoding="utf-8")
    (OUT/"fixture.json").write_text(json.dumps(fixture,indent=2),encoding="utf-8")
    reports={"status":"staged_experiment_only","basanda_scale":args.basanda_scale,"source_sha256":originals,"sectors":reports,"probes":len(fixture["probes"]),"drive_runs":len(fixture["runs"]),"road_pack_sha256":sha(pack)}
    assert all(sha(DATA/k)==v for k,v in originals.items())
    (OUT/"report.json").write_text(json.dumps(reports,indent=2),encoding="utf-8")
    print(json.dumps(reports,indent=2))

if __name__=="__main__":main()

