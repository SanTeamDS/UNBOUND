"""T3 Tomsk island bake. Requires the T1/T2 refinement outputs, numpy/scipy/Shapely 2.1.
Measured inland dry heights are immutable. OSM wet geometry is cut from both the render
and support meshes; the artificial shore collar is outside the refined city polygon.
No bathymetry or submerged vehicle support is generated.
"""
import base64, hashlib, json, re, zlib
from pathlib import Path
import numpy as np
from scipy import ndimage
from scipy.spatial import cKDTree
from PIL import Image
import shapely
from shapely.geometry import Polygon, Point, LineString, box
from shapely.ops import polygonize, unary_union, linemerge
import tomsk_refine as rev

ROOT=rev.dem.ROOT; DATA=rev.DATA
SOURCE=ROOT/"docs/tomsk-t3-water.osm.json"
SEA=5.0 # synthetic surrounding water; EGM2008 65m. Not a real sea or river stage.
SHORE=112.0 # minimum exterior width; high edges widen to limit artificial grade.
SHORE_MAX=300.0
TILE=500.0; SIDE=32; COLS=40; ROWS=43
# Outer tiles are one sector beyond the fixed original frame. Last T1 sector can
# be partial, so use full 500m exterior indexing and no clipping to frame.
ECOLS=42; EROWS=45; ORIGIN=np.array(rev.dem.SIZE)*-.5
b64=lambda a:base64.b64encode(a).decode("ascii")

def polygon_parts(g):
    if g.geom_type=="Polygon":
        if g.area>1e-8: yield g
    elif g.geom_type in ("MultiPolygon","GeometryCollection"):
        for p in shapely.get_parts(g):yield from polygon_parts(p)

def clean(g):
    if not g.is_valid:g=shapely.make_valid(g)
    return unary_union(list(polygon_parts(g)))

def projected(coords):
    lon,lat=np.array([(p["lon"],p["lat"]) for p in coords]).T
    e,n=rev.dem.proj(lon,lat)
    return np.column_stack((e-rev.dem.CENTER[0],rev.dem.CENTER[1]-n))

class Terrain:
    def __init__(self):
        _,self.city,_=rev.outline()
        self.ring=self.city.exterior
        self.x,self.z=(rev.dense_axis(rev.axis(a)) for a in rev.dem.SIZE)
        s=(DATA/"TomskElevationSmooth.tres").read_text("utf8")
        self.grid=np.frombuffer(zlib.decompress(base64.b64decode(re.search(r'compressed = PackedByteArray\("(.*?)"\)',s)[1])),dtype="<f4").reshape(1377,1281)-rev.dem.ORIGIN_Y
        ds=np.linspace(0,self.ring.length,int(np.ceil(self.ring.length/16)),endpoint=False)
        self.width_points=shapely.line_interpolate_point(self.ring,ds)
        base_h=self.height(shapely.get_coordinates(self.width_points))
        requested=np.clip((base_h-SEA)*2.25,SHORE,SHORE_MAX)
        self.widths=ndimage.gaussian_filter1d(requested,5.0,mode="wrap")
        self.shore=self.offset(1.0)
        assert self.shore.geom_type=="Polygon" and not self.shore.interiors and self.shore.is_valid

        s=(DATA/"TomskBoundarySmooth.tres").read_text("utf8")
        self.rim=np.frombuffer(zlib.decompress(base64.b64decode(re.search(r'compressed = PackedByteArray\("(.*?)"\)',s)[1])),dtype="<f4").reshape(-1,3)
        self.flags=np.frombuffer(base64.b64decode(re.search(r'flags = PackedByteArray\("(.*?)"\)',s)[1]),dtype=np.uint8).copy()
        self.offsets=np.array([int(n) for n in re.search(r'offsets = PackedInt32Array\((.*?)\)',s)[1].split(", ")])
        shapely.prepare(self.city)
        # Exact seam coordinates: every baked T2 boundary vertex, plus original
        # ring vertices; sort by boundary arclength then use the source curve.
        xy=np.unique(self.rim[:,[0,2]],axis=0).astype(float)
        points=shapely.points(xy)
        near=shapely.dwithin(points,self.ring,.002)
        d=shapely.line_locate_point(self.ring,points[near])
        dd=shapely.line_locate_point(self.ring,shapely.points(np.asarray(self.ring.coords)[:-1]))
        all_d=np.sort(np.r_[d,dd,0.0])
        all_d=all_d[np.r_[True,np.diff(all_d)>0.001]]
        dense=shapely.get_coordinates(shapely.line_interpolate_point(self.ring,all_d))
        self.inner=Polygon(dense)
        assert self.inner.is_valid and self.inner.hausdorff_distance(self.city)<.01
        self.coast_bounds=self.shore.bounds
        print("coast seam vertices",len(dense), "offset area",self.shore.area-self.city.area,flush=True)
    def offset(self,fraction):
        # Sections with a low edge retain 112 m. High administrative edges use
        # a broader smoothly graded band rather than a uniform near-cliff.
        base=self.city.buffer(SHORE*fraction,quad_segs=8)
        wide=self.widths>SHORE+.25
        if not wide.any():return base
        disks=shapely.buffer(self.width_points[wide],self.widths[wide]*fraction,quad_segs=8)
        joined=shapely.union_all(np.r_[np.array([base],dtype=object),disks])
        assert joined.geom_type=="Polygon" and joined.is_valid and not joined.interiors
        # A dense disk envelope can have sub-metre circular scallops. The
        # small opening smooths those; the original inner city is untouched.
        rounded=joined.buffer(1.0,quad_segs=4).buffer(-1.0,quad_segs=4)
        assert rounded.geom_type=="Polygon" and not rounded.interiors and rounded.is_valid
        return rounded
    def coast_fraction(self,pts):
        d=shapely.distance(pts,self.ring)
        outer=shapely.distance(pts,self.shore.exterior)
        return np.clip(d/np.maximum(d+outer,.001),0,1)

    def height(self,xy):
        p=np.asarray(xy).reshape(-1,2)
        ix=np.searchsorted(self.x,p[:,0],side="right")-1; iz=np.searchsorted(self.z,p[:,1],side="right")-1
        ix=np.clip(ix,0,len(self.x)-2);iz=np.clip(iz,0,len(self.z)-2)
        u=np.clip((p[:,0]-self.x[ix])/(self.x[ix+1]-self.x[ix]),0,1)
        v=np.clip((p[:,1]-self.z[iz])/(self.z[iz+1]-self.z[iz]),0,1)
        a,b,c,d=self.grid[iz,ix],self.grid[iz,ix+1],self.grid[iz+1,ix],self.grid[iz+1,ix+1]
        return np.where(u+v<=1,a+(b-a)*u+(c-a)*v,d+(c-d)*(1-u)+(b-d)*(1-v))
    def coast_height(self,xy):
        xy=np.asarray(xy).reshape(-1,2)
        pts=shapely.points(xy)
        inside=shapely.covers(self.city,pts)
        h=np.empty(len(xy));h[inside]=self.height(xy[inside])
        if (~inside).any():
            p=pts[~inside]
            d=shapely.distance(p,self.ring)
            ar=shapely.line_locate_point(self.ring,p)
            near=shapely.get_coordinates(shapely.line_interpolate_point(self.ring,ar))
            top=self.height(near);t=self.coast_fraction(p)
            h[~inside]=SEA+(top-SEA)*(1-t)**2*(1+2*t)
        return h
    def faces(self,id):
        if self.flags[id]==2:return self.rim[self.offsets[id]:self.offsets[id+1]].reshape(-1,3,3).astype(float)
        if self.flags[id]==0:return np.empty((0,3,3))
        cx=id%COLS;cz=id//COLS;ix=cx*SIDE;iz=cz*SIDE
        x,z=np.meshgrid(self.x[ix:ix+SIDE+1],self.z[iz:iz+SIDE+1])
        verts=np.stack((x,self.grid[iz:iz+SIDE+1,ix:ix+SIDE+1],z),axis=-1).reshape(-1,3)
        ll=(np.arange(SIDE)[:,None]*(SIDE+1)+np.arange(SIDE)[None,:]).ravel()
        ids=np.concatenate([np.stack((ll,ll+1,ll+SIDE+1),axis=-1),np.stack((ll+1,ll+SIDE+2,ll+SIDE+1),axis=-1)])
        return verts[ids]

def ingest(terrain):
    snapshot=json.loads(SOURCE.read_text("utf8"))
    polys=[]; lines=[]; warnings=[]
    for o in snapshot["elements"]:
        tags=o["tags"]; ident=f'{o["type"]}/{o["id"]}'; g=None; estimate=False
        if tags.get("natural")=="water" or tags.get("waterway")=="riverbank":
            if tags.get("water")=="fountain" or tags.get("amenity")=="fountain":continue
            if o["type"]=="way":
                coords=projected(o["geometry"])
                if len(coords)>=4 and np.allclose(coords[0],coords[-1],rtol=0,atol=.001):g=clean(Polygon(coords))
                else:warnings.append(f"{ident} not a closed area")
            elif o["type"]=="relation" and tags.get("type")=="multipolygon":
                rings={}
                for role in ("outer","inner"):
                    members=[LineString(projected(m["geometry"])) for m in o["members"]
                             if m.get("geometry") and m["role"]==role and len(m["geometry"])>1]
                    rings[role]=unary_union(list(polygonize(members)))
                if rings["outer"].is_empty:warnings.append(f"{ident} no polygonized outer")
                else:g=clean(rings["outer"].difference(rings["inner"]))
        elif o["type"]=="way" and tags.get("waterway") in ("river","stream","canal"):
            if tags.get("tunnel") in ("yes","culvert","building_passage") or tags.get("covered")=="yes":continue
            coords=projected(o["geometry"])
            if len(coords)<2:continue
            line=LineString(coords)
            if not line.intersects(terrain.shore):continue
            if tags.get("name")=="Ушайка":
                lines.extend(p for p in shapely.get_parts(line.intersection(terrain.shore)) if p.geom_type=="LineString")
            try:width=float(tags.get("width",""))
            except ValueError:
                # One actual tagged local width (8 m, way/70369736) for the same
                # named watercourse. Extend only to its other open segments, as a
                # documented width estimate (not a surveyed bank).
                width=8.0 if tags.get("name")=="Ушайка" else 0
                estimate=width>0
            if width>0:g=line.buffer(width/2,cap_style="flat",join_style="round")
            else:continue # no fabricated widths on unrelated centerlines
        if g is None or g.is_empty or not g.intersects(terrain.shore):continue
        g=clean(g.intersection(terrain.shore))
        if g.is_empty or g.area<.7:continue
        river=tags.get("water")=="river" or tags.get("waterway") in ("riverbank","river","stream","canal")
        kind="river" if river else "still";name=tags.get("name","")
        if name=="Томь":kind="tom"
        if name=="Ушайка":kind="ushaika"
        polys.append({"id":ident,"name":name,"kind":kind,"width_estimate":estimate,"geometry":g})
    polys.sort(key=lambda i:(i["kind"]!="tom",i["kind"]!="ushaika",i["width_estimate"],i["id"]))
    # Area geometry takes precedence over inferred-width corridors; no overlapping
    # triangles or ambiguous surface in a shared lake/stream reach.
    occupied=Polygon();features=[]
    for f in polys:
        g=clean(f["geometry"].difference(occupied))
        if g.is_empty or g.area<.7:continue
        f["geometry"]=g;features.append(f)
        occupied=unary_union([occupied,g])
    print("water features",len(features),"wet area m2",occupied.area,"warnings",warnings,flush=True)
    for k in ("tom","ushaika","river","still"):
        print(k,sum(f["kind"]==k for f in features),sum(f["geometry"].area for f in features if f["kind"]==k),flush=True)
    return snapshot,features,lines,warnings,occupied

class WaterLevels:
    def __init__(self,terrain,features,lines):
        self.t=terrain
        # Wide Tom: estimate a gentle longitudinal plane from robust DSM medians
        # within the mapped channel (avoid mixed shore pixels).
        tom=unary_union([f["geometry"] for f in features if f["kind"]=="tom"])
        xx,zz=np.meshgrid(terrain.x[::3],terrain.z[::3]);xy=np.column_stack((xx.ravel(),zz.ravel()))
        middle=tom.buffer(-35)
        if middle.is_empty:middle=tom
        p=xy[shapely.contains_xy(middle,xy[:,0],xy[:,1])]
        hp=terrain.height(p)
        bands=[]
        for z in np.arange(-11000,11000,1000):
            h=hp[(p[:,1]>=z)&(p[:,1]<z+1000)]
            if len(h)>5:bands.append((z+500,float(np.median(h))))
        if len(bands)>=2:
            arr=np.array(bands);slope,intercept=np.polyfit(arr[:,0],arr[:,1],1)
            slope=np.clip(slope,-.0012,.0012);intercept=np.median(arr[:,1]-slope*arr[:,0])
        else:slope=0.;intercept=float(np.median(hp)) if len(hp) else 9.0
        self.tom_slope=float(slope);self.tom_intercept=float(intercept)
        # Ushaika: smooth source DSM along the actual named line, not arbitrary
        # level across a slope. Centerline widths may be estimated as documented.
        samples=[];vals=[]
        for line in shapely.get_parts(linemerge(unary_union(lines))):
            if line.geom_type!="LineString" or line.length<1:continue
            d=np.linspace(0,line.length,max(2,int(np.ceil(line.length/10))+1))
            p=shapely.get_coordinates(shapely.line_interpolate_point(line,d))
            h=terrain.height(p)
            h=ndimage.gaussian_filter1d(ndimage.median_filter(h,5,mode="nearest"),3.0,mode="nearest")
            # Open channel surface approximation, not surveyed depth.
            samples.append(p);vals.append(h-.12)
        self.u_tree=cKDTree(np.concatenate(samples));self.u_vals=np.concatenate(vals)
        self.meta={"tom_fit_world_y_intercept":self.tom_intercept,"tom_fit_slope_m_per_m_z":self.tom_slope,
                   "tom_sample_band_medians_world_y":bands,"ushaika_centerline_samples":len(self.u_vals)}
        for f in features:
            g=f["geometry"];kind=f["kind"]
            if kind=="still":
                # Mapped lakes/ponds horizontal; estimate one level from DSM in
                # the body. Tiny ponds without a grid node use its representative point.
                x0,z0,x1,z1=g.bounds
                x=terrain.x[(terrain.x>=x0)&(terrain.x<=x1)]
                z=terrain.z[(terrain.z>=z0)&(terrain.z<=z1)]
                X,Z=np.meshgrid(x,z);q=np.column_stack((X.ravel(),Z.ravel()))
                q=q[shapely.contains_xy(g,q[:,0],q[:,1])]
                if len(q)==0:q=np.array(g.representative_point().coords)
                f["level"]=float(np.percentile(terrain.height(q),35))
            if kind=="river":
                # Other mapped channels use a mildly smoothed local surface field,
                # not a measured gauge or a claimed riverbed survey.
                pass
    def level(self,xy,f):
        xy=np.asarray(xy).reshape(-1,2)
        if f["kind"]=="tom":h=self.tom_intercept+self.tom_slope*xy[:,1]
        elif f["kind"]=="ushaika":
            ds,ii=self.u_tree.query(xy,k=4);weight=1/np.maximum(ds,1.0)**2
            h=np.sum(self.u_vals[ii]*weight,axis=1)/np.sum(weight,axis=1)
        elif f["kind"]=="still":h=np.full(len(xy),f["level"])
        else:h=self.t.height(xy)-.15
        h=np.maximum(h,SEA+.2)
        pts=shapely.points(xy);outside=~shapely.covers(self.t.city,pts)
        u=np.zeros(len(xy));u[outside]=self.t.coast_fraction(pts[outside]);u=u*u*(3-2*u)
        h=h*(1-u)+SEA*u
        return h

def orient(p):
    p=np.asarray(p,dtype=float).reshape(-1,3,2)
    cross=(p[:,1,0]-p[:,0,0])*(p[:,2,1]-p[:,0,1])-(p[:,1,1]-p[:,0,1])*(p[:,2,0]-p[:,0,0])
    flip=cross<0;p[flip]=p[flip][:,[0,2,1]]
    return p[abs(cross)>1e-8]

def triangulate(g):
    if g.is_empty:return np.empty((0,3,2))
    ts=shapely.constrained_delaunay_triangles(g)
    polys=list(polygon_parts(ts))
    if not polys:return np.empty((0,3,2))
    coords=shapely.get_coordinates(shapely.get_exterior_ring(polys)).reshape(-1,4,2)[:,:3]
    return orient(coords)

def xyz(p,h):
    return np.column_stack((p[:,0],h,p[:,1])).astype("<f4").reshape(-1,3,3)

def tileid(p):
    q=np.floor((np.asarray(p)-ORIGIN)/TILE).astype(int)+1
    assert (q[:,0]>=0).all() and (q[:,0]<ECOLS).all() and (q[:,1]>=0).all() and (q[:,1]<EROWS).all()
    return q[:,1]*ECOLS+q[:,0]

def runtime_faces(tris):
    # Reject triangles that collapse only when rounded to Godot's float32
    # Vector3. Such sub-mm slivers have zero projected support and would create
    # spurious vertical normals in the collider.
    a=np.asarray(tris,dtype="<f4").reshape(-1,3,3)
    v=a[:,:,[0,2]].astype(float)
    cross=(v[:,1,0]-v[:,0,0])*(v[:,2,1]-v[:,0,1])-(v[:,1,1]-v[:,0,1])*(v[:,2,0]-v[:,0,0])
    flip=cross<0;a[flip]=a[flip][:,[0,2,1]]
    return a[abs(cross)>1e-7]

def coast_metrics(t,cv):
    a=cv.reshape(-1,3,3).astype(float)
    n=np.cross(a[:,1]-a[:,0],a[:,2]-a[:,0])
    area=abs(n[:,1])/2;slope=np.hypot(n[:,0],n[:,2])/np.maximum(abs(n[:,1]),1e-10)
    ids=np.argsort(slope);cum=np.cumsum(area[ids])
    coords=np.asarray(t.shore.exterior.coords)
    return {"horizontal_area_m2":float(area.sum()),
            "area_grade_p50_p90_p95_p99":[float(slope[ids[np.searchsorted(cum,cum[-1]*q)]]) for q in (.5,.9,.95,.99)],
            "area_fraction_grade_over_1":float(area[slope>1].sum()/area.sum()),
            "max_outward_displacement_m":float(shapely.distance(shapely.points(coords),t.city).max()),
            "max_reverse_boundary_distance_m":float(shapely.distance(shapely.points(np.asarray(t.city.exterior.coords)),t.shore.exterior).max())}

def bucketize(tris):
    # Triangles in the short collar can cross one sector edge. They are stored by
    # centroid; runtime checks neighboring buckets and streams a 2-sector radius.
    tris=runtime_faces(tris)
    if not len(tris):return np.zeros(ECOLS*EROWS+1,dtype=np.int32),np.empty((0,3),dtype="<f4")
    ids=tileid(tris[:,:,[0,2]].mean(axis=1));order=np.argsort(ids,kind="stable")
    counts=np.bincount(ids,minlength=ECOLS*EROWS)
    offsets=np.r_[0,np.cumsum(counts)*3].astype(np.int32)
    return offsets,tris[order].reshape(-1,3).astype("<f4")

def dry_overrides(t,wet):
    flags=t.flags.copy();changed=np.zeros(COLS*ROWS,dtype=np.uint8);pieces=[];offsets=[0];removed=0.
    shapely.prepare(wet)
    for id in range(COLS*ROWS):
        cx=id%COLS;cz=id//COLS
        if flags[id]==0 or not wet.intersects(box(t.x[cx*SIDE],t.z[cz*SIDE],t.x[(cx+1)*SIDE],t.z[(cz+1)*SIDE])):
            offsets.append(offsets[-1]);continue
        tris=t.faces(id);p=tris[:,:,[0,2]]
        ps=shapely.polygons(p)
        hit=shapely.intersects(wet,ps)
        if not hit.any():offsets.append(offsets[-1]);continue
        changed[id]=1
        part=[tris[~hit].astype("<f4")];count=int((~hit).sum())*3
        for k in np.flatnonzero(hit):
            if ps[k].area<1e-7:continue
            diff=ps[k].difference(wet)
            removed+=ps[k].area-diff.area
            if diff.area<1e-8:continue
            q=triangulate(diff)
            if not len(q):continue
            # The retained dry vertices lie on the exact original T2 triangle.
            flat=q.reshape(-1,2)
            coef=np.linalg.solve(np.column_stack((p[k],np.ones(3))),tris[k,:,1])
            v=xyz(flat,flat@coef[:2]+coef[2]);part.append(v);count+=v.shape[0]*3
        if count:
            vv=runtime_faces(np.concatenate(part)).reshape(-1,3);count=len(vv)
            if count:pieces.append(vv)
        flags[id]=2 if count else 0
        offsets.append(offsets[-1]+count)
        if id%100==0:print("dry tile",id,flush=True)
    result=np.concatenate(pieces).astype("<f4")
    assert len(result)==offsets[-1]
    return flags,changed,np.array(offsets,dtype=np.int32),result,removed

def coast_faces(t,wet):
    # Intermediate round offset contours are explicit geometric edges. The
    # inner ring has the exact T2 boundary edge samples, eliminating gaps.
    bands=[t.inner]+[shapely.segmentize(t.offset(f),14.0) for f in (.18,.36,.57,.79,1.0)]
    triangles=[]
    for i in range(len(bands)-1):
        collar=clean(bands[i+1].difference(bands[i]).difference(wet))
        p=triangulate(collar)
        if not len(p):continue
        q=p.reshape(-1,2)
        u,inv=np.unique(q,axis=0,return_inverse=True)
        h=t.coast_height(u)
        # Exact dry land at the seaward edge reaches the same ocean plane.
        triangles.append(xyz(q,h[inv]))
        print("coast band",i,"triangles",len(p),flush=True)
    return np.concatenate(triangles)

def above_water(tris,signed):
    faces=[]
    for tri,d in zip(tris,signed.reshape(-1,3)):
        if (d>=0).all():faces.append(tri);continue
        if (d<0).all():continue
        q=[]
        for i in range(3):
            a=tri[i];b=tri[(i+1)%3];da=d[i];db=d[(i+1)%3]
            if da>=0:q.append(a)
            if (da>=0)!=(db>=0):q.append(a+(b-a)*da/(da-db))
        for i in range(1,len(q)-1):
            f=np.array([q[0],q[i],q[i+1]],dtype="<f4")
            if np.linalg.norm(np.cross(f[1]-f[0],f[2]-f[0]))>1e-6:faces.append(f)
    return np.asarray(faces,dtype="<f4").reshape(-1,3,3)

def inner_mesh(t,features,levels,wet):
    waters=[];banks=[]
    strips={w:clean(wet.difference(wet.buffer(-w))) for w in (0.7,2.0)}
    for i,f in enumerate(features):
        g=f["geometry"]
        # Pure source area shape; segmentize allows a smooth, geographically
        # varying water profile without long channel triangles crossing bends.
        p=triangulate(shapely.segmentize(g,14.0))
        q=p.reshape(-1,2)
        u,inv=np.unique(q,axis=0,return_inverse=True)
        h=levels.level(u,f)
        if len(p):waters.append(xyz(q,h[inv]))
        # Approximate short wet-side bank transition, never alters dry T2.
        width=0.7 if f["kind"]=="ushaika" else 2.0
        strip=clean(g.intersection(strips[width]))
        if strip.is_empty:continue
        pp=triangulate(shapely.segmentize(strip,12.0));qq=pp.reshape(-1,2)
        if not len(qq):continue
        v,ind=np.unique(qq,axis=0,return_inverse=True)
        d=shapely.distance(shapely.points(v),wet.boundary)
        mix=np.clip(d/width,0,1)
        land=t.coast_height(v)
        level=levels.level(v,f)
        yy=land*(1-mix)+(level-.16)*mix
        exposed=above_water(xyz(qq,yy[ind]),(yy-level-.03)[ind])
        if len(exposed):banks.append(exposed)
        if i%50==0:print("water feature",i,flush=True)
    return np.concatenate(waters),np.concatenate(banks) if banks else np.empty((0,3,3),dtype="<f4")

def rings_for_tiles(wet):
    offsets=[0];ring_offsets=[0];roles=[];verts=[]
    # Tile coordinates match the runtime lookup. Clip exact union (including holes).
    shapely.prepare(wet)
    probes=[]
    for iz in range(EROWS):
        for ix in range(ECOLS):
            lo=ORIGIN+np.array((ix-1,iz-1))*TILE
            tile=box(*lo,*(lo+TILE))
            if wet.intersects(tile):
                g=wet.intersection(tile)
                for p in polygon_parts(g):
                    for role,r in [(0,p.exterior)]+[(1,h) for h in p.interiors]:
                        pts=np.array(r.coords)[:-1].astype("<f4")
                        verts.extend(pts);roles.append(role);ring_offsets.append(len(verts))
                    if p.area>200:
                        q=np.asarray(p.representative_point().coords)[0]
                        if len(probes)<150:probes.append(q)
            offsets.append(len(roles))
    return np.array(offsets),np.array(ring_offsets),np.array(roles,dtype=np.uint8),np.array(verts),probes

def mask(t):
    # Outer water color is an artistic shore-distance cue, not depth or bathymetry.
    N=1536;span=np.array((24000.,24000.));x=np.linspace(-span[0]/2,span[0]/2,N,endpoint=False)+span[0]/(2*N)
    z=np.linspace(-span[1]/2,span[1]/2,N,endpoint=False)+span[1]/(2*N)
    X,Z=np.meshgrid(x,z)
    inside=shapely.contains_xy(t.shore,X,Z)
    dist=ndimage.distance_transform_edt(~inside,sampling=span[0]/N)
    px=np.round(np.clip(dist/220,0,1)*255).astype(np.uint8)
    Image.fromarray(px,"L").save(DATA/"ShoreDistance.png")
    return {"size":N,"span_m":span.tolist(),"distance_clamp_m":220}

def pack_write(t,features,snapshot,warnings,wet,levels):
    flags,changes,dry_offsets,dry,removed=dry_overrides(t,wet)
    print("dry override",int(changes.sum()),"removed m2",removed,flush=True)
    coast=coast_faces(t,wet)
    water,bank=inner_mesh(t,features,levels,wet)
    co,cv=bucketize(coast);wo,wv=bucketize(water);bo,bv=bucketize(bank)
    ti,ro,roles,pts,probes=rings_for_tiles(wet)
    m=mask(t)
    z=lambda a:b64(zlib.compress(np.asarray(a).tobytes(),9))
    vec=lambda a: ", ".join(f"{n:.5f}" for n in np.asarray(a).ravel())
    ints=lambda a:", ".join(str(int(n)) for n in a)
    out='[gd_resource type="Resource" load_steps=2 format=3]\n\n[ext_resource type="Script" path="res://game/world/tomsk/IslandData.gd" id="1"]\n\n[resource]\nscript = ExtResource("1")\n'
    out+=f'flags = PackedByteArray("{b64(flags.tobytes())}")\nmodified_tiles = PackedByteArray("{b64(changes.tobytes())}")\n'
    for name,offsets,v in (("dry",dry_offsets,dry),("coast",co,cv),("water",wo,wv),("bank",bo,bv)):
        out+=f'{name}_offsets = PackedInt32Array({ints(offsets)})\n{name}_compressed = PackedByteArray("{z(v.astype("<f4"))}")\n'
    out+=f'wet_tile_offsets = PackedInt32Array({ints(ti)})\nwet_ring_offsets = PackedInt32Array({ints(ro)})\nwet_roles = PackedByteArray("{b64(roles.tobytes())}")\n'
    out+=f'wet_points = PackedVector2Array({vec(pts)})\nwet_probes = PackedVector2Array({vec(probes[::max(1,len(probes)//16)])})\nshore_ring = PackedVector2Array({vec(np.asarray(t.shore.exterior.coords)[:-1])})\n'
    (DATA/"TomskIsland.tres").write_bytes(out.encode("utf8"))
    fs=[]
    for f in features:
        p=f["geometry"];rec={k:v for k,v in f.items() if k!="geometry"}
        rec["area_m2"]=p.area
        fs.append(rec)
    report={"osm_source":SOURCE.name,"osm_sha256":hashlib.sha256(SOURCE.read_bytes()).hexdigest(),
            "osm_timestamp":snapshot["osm3s"]["timestamp_osm_base"],"license":"ODbL 1.0",
            "source_city_area_m2":t.city.area,"coast_outer_area_m2":t.shore.area,
            "shore_minimum_width_m":SHORE,"shore_maximum_requested_width_m":float(t.widths.max()),"synthetic_sea_egm2008_m":SEA+rev.dem.ORIGIN_Y,
            "coast_geometry":"valid single variable-width smooth exterior envelope; measured dry T2 unchanged; no holes",
            "wet_area_m2":wet.area,"removed_original_support_m2":removed,
            "changed_tiles":int(changes.sum()),"coast_triangles":len(cv)//3,"water_triangles":len(wv)//3,
            "bank_triangles":len(bv)//3,"coast_metrics":coast_metrics(t,cv),"shore_mask":m,"profiles":levels.meta,
            "warnings":warnings,"features":fs}
    (ROOT/"docs/tomsk-t3-hydrology.json").write_bytes((json.dumps(report,ensure_ascii=False,indent=2,default=lambda o:o.item() if isinstance(o,np.generic) else str(o))+"\n").encode())
    print(json.dumps({k:v for k,v in report.items() if k!="features"},ensure_ascii=False,indent=2,default=lambda o:o.item() if isinstance(o,np.generic) else str(o)),flush=True)

if __name__=="__main__":
    t=Terrain()
    source,features,lines,warnings,wet=ingest(t)
    levels=WaterLevels(t,features,lines)
    pack_write(t,features,source,warnings,wet,levels)

