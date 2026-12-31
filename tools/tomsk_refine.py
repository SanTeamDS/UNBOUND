"""T1/T2 quality pass: bounded shape smoothing and dense, monotone DEM interpolation.
Original data and the first T2 bake remain untouched. Reproduce in this order:
 python tools/tomsk_elevation.py
 python tools/tomsk_outline.py
 python tools/tomsk_refine.py
Requires numpy, scipy, pyproj, Pillow, Shapely 2.1 / GEOS 3.10+.
"""
import base64, hashlib, json, re, zlib
import numpy as np
from scipy import ndimage
from PIL import Image
import shapely
from shapely.geometry import Polygon, Point, LineString, box
from shapely.affinity import affine_transform
from shapely.ops import transform
import tomsk_elevation as dem

SIDE=32; COLS=40; ROWS=43
SOURCE_STEP=31.25
SOURCE=dem.ROOT/"docs/tomsk-7261645.geojson"
REPORT=dem.ROOT/"docs/tomsk-refinement.json"
DATA=dem.DATA
b64=lambda a:base64.b64encode(a).decode("ascii")

def axis(length):
    return dem.axis(length)[dem.PAD:-dem.PAD]

def dense_axis(a):
    s=np.empty(len(a)*2-1)
    s[::2]=a; s[1::2]=(a[:-1]+a[1:])*0.5
    return s

def outline():
    geom=json.loads(SOURCE.read_text("utf-8"))["geometry"]
    if geom["type"]!="Polygon" or len(geom["coordinates"])!=1:
        raise ValueError("Unexpected topology change: review source explicitly.")
    p=affine_transform(transform(dem.proj,Polygon(geom["coordinates"][0])),
                      [1,0,0,-1,-dem.CENTER[0],dem.CENTER[1]])
    assert p.is_valid and not p.interiors
    # Close periodically and filter in physical arc-length, not OSM vertex index.
    s=np.linspace(0,p.length,int(np.ceil(p.length/8.0)),endpoint=False)
    r=shapely.get_coordinates(shapely.line_interpolate_point(p.exterior,s))
    q=Polygon(ndimage.gaussian_filter1d(r,5.0,axis=0,mode="wrap")).simplify(0.2,preserve_topology=True)
    assert q.geom_type=="Polygon" and not q.interiors and q.is_valid
    d=p.hausdorff_distance(q); delta=p.symmetric_difference(q).area
    assert d<35.0 and delta/p.area<0.0012 and abs(q.area-p.area)/p.area<0.0001
    # Verify the southern extremity keeps a connected narrow arm; cross-sections
    # make a disappearing inlet/neck obvious in the reproducibility report.
    slices=[]
    for z in np.arange(5600,10600,200):
        a,b=[g.intersection(LineString([(-15000,z),(15000,z)])) for g in (p,q)]
        if a.length and b.length:
            slices.append({"world_z":float(z),"source_width_total_m":round(a.length,2),
                           "smoothed_width_total_m":round(b.length,2)})
    return p,q,{"source":SOURCE.name,"source_sha256":hashlib.sha256(SOURCE.read_bytes()).hexdigest(),
                "source_area_m2":p.area,"smoothed_area_m2":q.area,
                "symmetric_difference_m2":delta,"symmetric_difference_fraction":delta/p.area,
                "hausdorff_m":d,"smoothing_sigma_m":5*p.length/len(r),"simplify_tolerance_m":.2,
                "source_ring_length_m":p.length,"smoothed_ring_length_m":q.length,
                "source_bounds_m":p.bounds,"smoothed_bounds_m":q.bounds,
                "ring_vertices":len(q.exterior.coords)-1,"topology":"1 valid Polygon, 0 holes",
                "southern_cross_sections":slices}

def elevation():
    old_src=(DATA/"TomskElevation.tres").read_text("utf-8")
    old=np.frombuffer(zlib.decompress(base64.b64decode(re.search(r'compressed = PackedByteArray\("(.*?)"\)',old_src)[1])),dtype="<f4").reshape(689,641)
    # First T2 already uses a DSM-spike filter. This second *small* smooth is bounded,
    # quantified below, and reduces abrupt curvature without flattening large relief.
    s=ndimage.gaussian_filter(old,0.6,mode="nearest")
    iz,ix=np.indices((old.shape[0]*2-1,old.shape[1]*2-1),dtype=np.float32)*.5
    cubic=ndimage.map_coordinates(s,[iz,ix],order=3,mode="nearest")
    xi=ix.astype(np.int32); zi=iz.astype(np.int32)
    xx=np.minimum(xi+1,old.shape[1]-1); zz=np.minimum(zi+1,old.shape[0]-1)
    lo=np.minimum.reduce([s[zi,xi],s[zz,xi],s[zi,xx],s[zz,xx]])
    hi=np.maximum.reduce([s[zi,xi],s[zz,xi],s[zi,xx],s[zz,xx]])
    # No interpolation over-/undershoot between adjacent source samples.
    fine=np.round(np.clip(cubic,lo,hi)*100)/100
    fine=fine.astype("<f4")
    assert fine.shape==(ROWS*SIDE+1,COLS*SIDE+1)
    # Compare against original GLO-30 measurements sampled onto T1's source grid.
    x,z=map(axis,dem.SIZE); X,Z=np.meshgrid(x,z)
    lon,lat=dem.proj(X+dem.CENTER[0],dem.CENTER[1]-Z,inverse=True)
    mosaic=np.concatenate([dem.tile(e)[0] for e in dem.HASHES],axis=1)
    raw=ndimage.map_coordinates(mosaic,[(57-lat)*3600,(lon-84)*2400],order=1,prefilter=False)
    d=np.abs(fine[::2,::2]-old); dr=np.abs(fine[::2,::2]-raw)
    def stats(x):return dict(zip(("p50","p95","p99","max"),map(float,np.percentile(x,[50,95,99,100]))))
    def curvature(x):return stats(abs(ndimage.laplace(x)))
    info={"old_data_sha256":hashlib.sha256(old.tobytes()).hexdigest(),
          "data_sha256":hashlib.sha256(fine.tobytes()).hexdigest(),
          "old_grid":list(old.shape[::-1]),"refined_grid":list(fine.shape[::-1]),
          "source_step_m":SOURCE_STEP,"interpolated_step_m":SOURCE_STEP/2,
          "extra_gaussian_sigma_source_samples":.6,"cubic":"local four-node range-clamped, quantized 0.01 m storage only",
          "departure_from_initial_T2_m":stats(d),"departure_from_raw_GLO30_m":stats(dr),
          "old_range_m":[float(old.min()),float(old.max())],"refined_range_m":[float(fine.min()),float(fine.max())],
          "abs_laplacian_at_source_nodes_before":curvature(old),"abs_laplacian_at_source_nodes_after":curvature(fine[::2,::2])}
    assert info["departure_from_initial_T2_m"]["p95"]<0.60 and info["departure_from_initial_T2_m"]["max"]<2.5
    lines='[gd_resource type="Resource" load_steps=2 format=3]\n\n[ext_resource type="Script" path="res://game/world/tomsk/ElevationData.gd" id="1"]\n\n[resource]\nscript = ExtResource("1")\n'
    lines+=f'width = {fine.shape[1]}\nheight = {fine.shape[0]}\ncompressed = PackedByteArray("{b64(zlib.compress(fine.tobytes(),9))}")\n'
    (DATA/"TomskElevationSmooth.tres").write_bytes(lines.encode("utf8"))
    return fine,info

def clip(poly,samples):
    shapely.prepare(poly)
    ring=np.asarray(poly.exterior.coords)[:-1]
    xs,zs=(dense_axis(axis(s)) for s in dem.SIZE)
    flags=np.zeros((ROWS,COLS),np.uint8)
    pieces=[]; offsets=[0]; area=0.; extrema=[float("inf"),-float("inf")]
    def keep(points):
        if len(points):
            pieces.append(np.asarray(points,dtype="<f4").reshape(-1,3))
            extrema[0]=min(extrema[0],float(points[...,1].min()))
            extrema[1]=max(extrema[1],float(points[...,1].max()))
    ll=(np.arange(SIDE)[:,None]*(SIDE+1)+np.arange(SIDE)[None,:]).ravel()
    ids=np.concatenate([np.stack((ll,ll+1,ll+SIDE+1),axis=-1),np.stack((ll+1,ll+SIDE+2,ll+SIDE+1),axis=-1)])
    for cz in range(ROWS):
        for cx in range(COLS):
            ix,iz=cx*SIDE,cz*SIDE
            tile=box(xs[ix],zs[iz],xs[ix+SIDE],zs[iz+SIDE])
            if poly.covers(tile):
                flags[cz,cx]=1;area+=tile.area
                sub=samples[iz:iz+SIDE+1,ix:ix+SIDE+1]-dem.ORIGIN_Y
                extrema=[min(extrema[0],float(sub.min())),max(extrema[1],float(sub.max()))]
                offsets.append(offsets[-1]); continue
            if not poly.intersects(tile) or poly.intersection(tile).area<1e-8:
                offsets.append(offsets[-1]);continue
            flags[cz,cx]=2
            x,z=np.meshgrid(xs[ix:ix+SIDE+1],zs[iz:iz+SIDE+1])
            verts=np.stack((x,samples[iz:iz+SIDE+1,ix:ix+SIDE+1]-dem.ORIGIN_Y,z),axis=-1).reshape(-1,3)
            tris=verts[ids]; tris2=tris[:,:,[0,2]]
            ps=shapely.polygons(tris2)
            inside=shapely.covers(poly,ps)
            keep(tris[inside]);area+=float(shapely.area(ps[inside]).sum())
            count=int(inside.sum())*3
            # Clip both render and Jolt triangles against the *same* smooth ring.
            for k in np.flatnonzero(~inside & shapely.intersects(poly,ps)):
                hit=shapely.intersection(ps[k],poly)
                if hit.area<1e-9:continue
                floor=tris[k]
                coeff=np.linalg.solve(np.column_stack((tris2[k],np.ones(3))),floor[:,1])
                for face in shapely.get_parts(shapely.constrained_delaunay_triangles(hit)):
                    q=np.array(face.exterior.coords)[:3]
                    d=q[1:]-q[0]
                    if np.linalg.det(d)<0:q=q[[0,2,1]]
                    xyz=np.column_stack((q[:,0],q@coeff[:2]+coeff[2],q[:,1]))
                    keep(xyz);area+=face.area;count+=3
            offsets.append(offsets[-1]+count)
        if cz%10==0:print("clip row",cz,flush=True)
    v=np.concatenate(pieces).astype("<f4")
    assert len(v)==offsets[-1] and abs(poly.area-area)<.2,(poly.area,area)
    probes=[]
    for f in np.linspace(.035,.965,17):
        d=poly.length*f
        a=np.array(poly.boundary.interpolate(d-.6).coords[0]); b=np.array(poly.boundary.interpolate(d+.6).coords[0]); mid=np.array(poly.boundary.interpolate(d).coords[0])
        delta=b-a; normal=2.2*np.array([-delta[1],delta[0]])/np.linalg.norm(delta)
        p,q=mid+normal,mid-normal
        if poly.contains(Point(q)):p,q=q,p
        if poly.contains(Point(p)) and not poly.covers(Point(q)):probes.extend([p,q])
    assert len(probes)>=28
    vec=lambda a:", ".join(f"{n:.5f}" for n in np.asarray(a).ravel())
    out='[gd_resource type="Resource" load_steps=2 format=3]\n\n[ext_resource type="Script" path="res://game/world/tomsk/BoundaryData.gd" id="1"]\n\n[resource]\nscript = ExtResource("1")\n'
    out+=f'ring = PackedVector2Array({vec(ring)})\nprobes = PackedVector2Array({vec(probes)})\n'
    out+=f'flags = PackedByteArray("{b64(flags.tobytes())}")\n'
    out+='offsets = PackedInt32Array('+', '.join(map(str,offsets))+')\n'
    out+=f'compressed = PackedByteArray("{b64(zlib.compress(v.tobytes(),9))}")\n'
    (DATA/"TomskBoundarySmooth.tres").write_bytes(out.encode("utf8"))
    return {"meshed_area_m2":area,"precision":"double clipping; float32 runtime","terrain_min_max_egm2008_m":[round(h+dem.ORIGIN_Y,2) for h in extrema],
            "sectors":{"outside":int((flags==0).sum()),"interior":int((flags==1).sum()),"clipped":int((flags==2).sum())},
            "rim_triangle_count":len(v)//3,"inside_outside_probe_pairs":len(probes)//2}

def ground_texture():
    # Project-owned seamless stratified silt/grain sample; no vegetation or other
    # inferred geography, no external textured image. Spatial scale chosen in shader.
    rng=np.random.default_rng(7261645); n=512
    a=rng.standard_normal((n,n)); b=rng.standard_normal((n,n)); c=rng.standard_normal((n,n))
    def smooth(a,sig):
        h=ndimage.gaussian_filter(a,sig,mode="wrap");return (h-h.mean())/max(h.std(),.001)
    broad=np.tanh(.57*smooth(a,24)+.36*smooth(b,10)+.14*smooth(c,3))
    fine=np.tanh(.62*smooth(b,2.4)+.30*smooth(a,.65)+.15*smooth(c,7.0))
    micro=np.tanh(.60*smooth(c,.45)+.42*smooth(a,1.1))
    image=np.round((np.stack((broad,fine,micro),axis=-1)*.5+.5)*255).astype(np.uint8)
    path=DATA/"GroundNoise.png"; Image.fromarray(image,"RGB").save(path,optimize=True)
    return {"seed":7261645,"size_px":n,"sha256":hashlib.sha256(path.read_bytes()).hexdigest(),"license":"Original project-generated numerical texture"}

if __name__=="__main__":
    original,smooth,outline_info=outline()
    data,elev_info=elevation()
    print("outline",json.dumps(outline_info,ensure_ascii=False),flush=True)
    print("elevation",json.dumps(elev_info),flush=True)
    clip_info=clip(smooth,data)
    result={"outline":outline_info,"elevation":elev_info,"mesh":clip_info,"ground_texture":ground_texture()}
    REPORT.write_bytes((json.dumps(result,ensure_ascii=False,indent=2)+"\n").encode("utf8"))
    print("mesh",json.dumps(clip_info),flush=True)

