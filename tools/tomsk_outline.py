"""Clip BOTH visual and collision geometry to the archived OSM relation. Requires Shapely 2.1+.
Run after tomsk_elevation.py; same dependencies/projection. No simplification or polygon buffering.
Output is independent of GEOS at runtime. Third-party source licences: docs/TOMSK-DATA-NOTICE.md.
"""
import base64, hashlib, json, re, zlib
import numpy as np
import shapely
from shapely.geometry import Polygon, Point, box
from shapely.affinity import affine_transform
from shapely.ops import transform
import tomsk_elevation as dem

def b64(a):
    return base64.b64encode(a).decode("ascii")

def main():
    source = dem.ROOT/"docs/tomsk-7261645.geojson"
    geom = json.loads(source.read_text("utf-8"))["geometry"]
    if geom["type"]!="Polygon" or len(geom["coordinates"])!=1:
        raise ValueError("Topology changed; explicitly review new parts or holes before re-baking.")
    poly = affine_transform(transform(dem.proj, Polygon(geom["coordinates"][0])),
                            [1,0,0,-1,-dem.CENTER[0],dem.CENTER[1]])
    if not poly.is_valid or poly.interiors:
        raise ValueError(shapely.is_valid_reason(poly))
    # No automatic repair: a non-simple ring or hole would invalidate containment at runtime.
    shapely.prepare(poly)
    ring = np.asarray(poly.exterior.coords)[:-1]
    src = (dem.DATA/"TomskElevation.tres").read_text("utf-8")
    samples = np.frombuffer(zlib.decompress(base64.b64decode(re.search(r'compressed = PackedByteArray\("(.*?)"\)',src)[1])),dtype="<f4").reshape(689,641)
    xs,zs=(dem.axis(s)[dem.PAD:-dem.PAD] for s in dem.SIZE)
    flags=np.zeros((43,40),np.uint8)
    pieces=[]
    offsets=[0]; area=0.; extrema=[float("inf"),-float("inf")]
    def keep(points):
        if len(points):
            pieces.append(np.asarray(points,dtype="<f4").reshape(-1,3))
            extrema[0]=min(extrema[0], float(points[...,1].min()))
            extrema[1]=max(extrema[1], float(points[...,1].max()))
    for cz in range(43):
        for cx in range(40):
            ix,iz=cx*16,cz*16
            tile=box(xs[ix],zs[iz],xs[ix+16],zs[iz+16])
            if poly.covers(tile):
                flags[cz,cx]=1; area+=tile.area
                sub=samples[iz:iz+17,ix:ix+17]-dem.ORIGIN_Y
                extrema=[min(extrema[0],float(sub.min())),max(extrema[1],float(sub.max()))]
                offsets.append(offsets[-1]); continue
            if not poly.intersects(tile) or poly.intersection(tile).area<1e-8:
                offsets.append(offsets[-1]); continue
            flags[cz,cx]=2
            x,z=np.meshgrid(xs[ix:ix+17],zs[iz:iz+17])
            verts=np.stack((x,samples[iz:iz+17,ix:ix+17]-dem.ORIGIN_Y,z),axis=-1).reshape(-1,3)
            ll=(np.arange(16)[:,None]*17+np.arange(16)[None,:]).ravel()
            ids=np.concatenate([np.stack((ll,ll+1,ll+17),axis=-1),np.stack((ll+1,ll+18,ll+17),axis=-1)])
            tris=verts[ids]; tris2=tris[:,:,[0,2]]
            ps=shapely.polygons(tris2)
            inside=shapely.covers(poly,ps)
            keep(tris[inside]); area+=float(shapely.area(ps[inside]).sum())
            count=int(inside.sum())*3
            # Clip and triangulate only rim triangles; new vertices lie on the source
            # triangle plane, not a second interpolator. Edges shared with interior stay exact.
            for k in np.flatnonzero(~inside & shapely.intersects(poly,ps)):
                hit=shapely.intersection(ps[k],poly)
                if hit.area<1e-9: continue
                floor=tris[k]
                coeff=np.linalg.solve(np.column_stack((tris2[k],np.ones(3))),floor[:,1])
                for face in shapely.get_parts(shapely.constrained_delaunay_triangles(hit)):
                    q=np.array(face.exterior.coords)[:3]
                    d=q[1:]-q[0]
                    if np.linalg.det(d)<0:q=q[[0,2,1]]
                    xyz=np.column_stack((q[:,0],q@coeff[:2]+coeff[2],q[:,1]))
                    keep(xyz); area+=face.area; count+=3
            offsets.append(offsets[-1]+count)
    v=np.concatenate(pieces).astype("<f4")
    assert len(v)==offsets[-1] and abs(poly.area-area)<0.2,(poly.area,area)
    probes=[]
    for f in np.linspace(.035,.965,13):
        d=poly.length*f
        a=np.array(poly.boundary.interpolate(d-0.6).coords[0]); b=np.array(poly.boundary.interpolate(d+0.6).coords[0]); mid=np.array(poly.boundary.interpolate(d).coords[0])
        delta=b-a; normal=2.2*np.array([-delta[1],delta[0]])/np.linalg.norm(delta)
        p,q=mid+normal,mid-normal
        if poly.contains(Point(q)):p,q=q,p
        if poly.contains(Point(p)) and not poly.covers(Point(q)):probes.extend([p,q])
    assert len(probes)>=20
    vec=lambda a: ", ".join(f"{n:.5f}" for n in np.asarray(a).ravel())
    s='[gd_resource type="Resource" load_steps=2 format=3]\n\n[ext_resource type="Script" path="res://game/world/tomsk/BoundaryData.gd" id="1"]\n\n[resource]\nscript = ExtResource("1")\n'
    s+=f'ring = PackedVector2Array({vec(ring)})\nprobes = PackedVector2Array({vec(probes)})\n'
    s+=f'flags = PackedByteArray("{b64(flags.tobytes())}")\n'
    s+='offsets = PackedInt32Array('+', '.join(map(str,offsets))+')\n'
    s+=f'compressed = PackedByteArray("{b64(zlib.compress(v.tobytes(),9))}")\n'
    (dem.DATA/'TomskBoundary.tres').write_text(s,'utf-8')
    info={"source":str(source.name),"source_sha256":hashlib.sha256(source.read_bytes()).hexdigest(),
          "osm_relation":7261645,"geometry":"valid single Polygon; no holes; unmodified outline",
          "source_ring_entries":len(ring)+1,"unique_ring_vertices":len(np.unique(ring,axis=0)),
          "outline_area_m2":poly.area,"meshed_area_m2":area,"perimeter_m":poly.length,
          "terrain_min_max_egm2008_m":[round(h+dem.ORIGIN_Y,2) for h in extrema],
          "sectors":{"outside":int((flags==0).sum()),"interior":int((flags==1).sum()),"clipped":int((flags==2).sum())},
          "rim_triangle_count":len(v)//3,"inside_outside_probe_pairs":len(probes)//2}
    (dem.ROOT/"docs/tomsk-t2-outline.json").write_text(json.dumps(info,indent=2)+"\n","utf-8")
    print(json.dumps(info,indent=2))

if __name__=="__main__":main()
