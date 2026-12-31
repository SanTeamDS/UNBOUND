"""T3 structural quality pass. No changes to textures/shaders or measured dry T2.
Rebuilds only inland water and exposed wet-bank faces from globally noded OSM
boundaries, matches heights on true connected seams, and creates a fine AABB index.
Run after tomsk_water.py. The previous T3 archive is retained in build QA.
"""
import base64, json, re, zlib, hashlib
from pathlib import Path
import numpy as np
from scipy.spatial import cKDTree
import shapely
from shapely.geometry import Polygon, LineString
from shapely.ops import polygonize
from shapely.strtree import STRtree
import tomsk_water as tw

ROOT=tw.ROOT; DATA=tw.DATA; ASSET=DATA/"TomskIsland.tres"
REPORT=ROOT/"docs/tomsk-t3-quality.json"
FINE=62.5; FCOLS=tw.ECOLS*8; FROWS=tw.EROWS*8
FORIGIN=tw.ORIGIN-np.array([tw.TILE,tw.TILE])

def unpack(text,name):
    return np.frombuffer(zlib.decompress(base64.b64decode(re.search(rf'{name}_compressed = PackedByteArray\("(.*?)"\)',text)[1])),dtype="<f4").reshape(-1,3,3).copy()
def stats_vertex(tris,rounding=.01):
    points=tris.reshape(-1,3).astype(float);xy=np.round(points[:,[0,2]]/rounding)*rounding
    u,inv=np.unique(xy,axis=0,return_inverse=True)
    lo=np.full(len(u),np.inf);hi=np.full(len(u),-np.inf)
    np.minimum.at(lo,inv,points[:,1]);np.maximum.at(hi,inv,points[:,1]);d=hi-lo
    i=int(d.argmax())
    return {"unique_xz":len(u),"over_0_05m":int((d>.05).sum()),"over_0_25m":int((d>.25).sum()),
            "over_2m":int((d>2).sum()),"max_m":float(d[i]),"max_xz_m":u[i].tolist(),
            "min_max_world_y_at_max":[float(lo[i]),float(hi[i])]}

def source_edges(dry,coast,wet):
    # Every old dry clipping sample on the wet union's outer boundary is
    # projected into the existing line network, not snapped to a new outline.
    xy=np.unique(np.concatenate([dry[:,:, [0,2]].reshape(-1,2),coast[:,:, [0,2]].reshape(-1,2)]),axis=0).astype(float)
    pts=shapely.points(xy)
    boundary=wet.boundary
    near=shapely.dwithin(pts,boundary,.0025)
    return xy[near]

def global_network(features,dry_edges=None,step=14.0):
    geoms=[f["geometry"] for f in features]
    network=shapely.segmentize(shapely.union_all([g.boundary for g in geoms]),step)
    lines=[g for g in shapely.get_parts(network) if g.geom_type=="LineString"]
    pairs=[]
    for line in lines:
        c=np.asarray(line.coords)
        if len(c)>1:pairs.append(np.stack((c[:-1],c[1:]),axis=1))
    edges=np.concatenate(pairs)
    segments=shapely.linestrings(edges)
    inserted=0;max_d=0.
    if dry_edges is not None and len(dry_edges):
        tree=STRtree(segments);pts=shapely.points(dry_edges)
        matches=tree.query(pts,predicate="dwithin",distance=.003)
        by={}
        for pi,si in zip(*matches):
            a,b=edges[si];ab=b-a;den=np.dot(ab,ab)
            if den<1e-12:continue
            u=float(np.clip(np.dot(dry_edges[pi]-a,ab)/den,0,1))
            if u<1e-5 or u>1.-1e-5:continue
            proj=a+u*ab;d=np.linalg.norm(proj-dry_edges[pi])
            if d>.003:continue
            by.setdefault(int(si),[]).append(u);max_d=max(max_d,float(d))
        for si,values in by.items():
            a,b=edges[si];ls=np.unique(np.r_[0.,values,1.])
            # Skip nearly identical nodes, exactly on the same geographic edge.
            dist=np.linalg.norm(b-a);ls=ls[np.r_[True,np.diff(ls)*dist>1e-5]]
            if ls[-1]!=1.:ls=np.r_[ls,1.]
            inserted+=max(0,len(ls)-2)
            coords=a+ls[:,None]*(b-a)
            coords[0]=a;coords[-1]=b # preserve exact noded endpoints
            segments[si]=LineString(coords)
    # Polygonize shared topology once. Each retained polygon is an original
    # feature subdivision; both sides of a real common edge get identical nodes.
    owner_tree=STRtree(geoms);out=[[] for _ in features];skipped=0.
    for p in polygonize(segments):
        test=p.representative_point()
        ids=owner_tree.query(test,predicate="within")
        if not len(ids):skipped+=p.area;continue # real island/hole
        j=int(np.min(ids))
        out[j].append(p)
    area=sum(p.area for pp in out for p in pp)
    expected=sum(g.area for g in geoms)
    if abs(area-expected)>max(.1,expected*1e-8):
        raise RuntimeError(f"Network changed OSM wet coverage: {area} vs {expected}")
    triangles=[]
    for pp in out:
        chunks=[tw.triangulate(p) for p in pp if p.area>1e-8]
        triangles.append(np.concatenate(chunks) if chunks else np.empty((0,3,2)))
    return triangles,{"expected_area_m2":expected,"noded_area_m2":area,
                      "noded_edges":len(edges),"dry_edge_samples":0 if dry_edges is None else len(dry_edges),
                      "inserted_dry_edge_nodes":inserted,"max_projection_m":max_d,
                      "discarded_hole_area_m2":skipped}

class Harmonizer:
    def __init__(self,t,features,levels,triangles):
        self.t=t;self.features=features;self.levels=levels
        self.corrections={};self.width_corrections={};self.adj={}
        geoms=[f["geometry"] for f in features]
        tree=STRtree(geoms)
        pairs=tree.query(geoms,predicate="intersects")
        self.shared_lines=0
        for a,b in zip(*pairs):
            a=int(a);b=int(b)
            if a>=b:continue
            if geoms[a].boundary.intersection(geoms[b].boundary).length>.05:
                self.adj.setdefault(a,set()).add(b);self.adj.setdefault(b,set()).add(a)
                self.shared_lines+=1
        # Truly contiguous still subdivisions use one horizontal approximation
        # (area-weighted median of their previous estimates), not sloped seams.
        visited=set();still_groups=[]
        for i,f in enumerate(features):
            if f["kind"]!="still" or i in visited:continue
            group=[i];visited.add(i)
            for a in group:
                for b in self.adj.get(a,()):
                    if b not in visited and features[b]["kind"]=="still":group.append(b);visited.add(b)
            if len(group)<2:continue
            z=np.array([features[j]["level"] for j in group]);area=np.array([geoms[j].area for j in group]);order=np.argsort(z)
            common=float(z[order[np.searchsorted(np.cumsum(area[order]),area.sum()/2)]])
            for j in group:features[j]["level"]=common
            still_groups.append({"objects":[features[j]["id"] for j in group],"previous_world_y":z.tolist(),"common_world_y":common})
        coords=[];base=[];own=[]
        self.locals=[]
        for i,tri in enumerate(triangles):
            u,inv=np.unique(tri.reshape(-1,2),axis=0,return_inverse=True)
            h=levels.level(u,features[i]) if len(u) else np.empty(0)
            self.locals.append((u,inv,h))
            coords.append(u);base.append(h);own.append(np.full(len(u),i))
        allxy=np.concatenate(coords);ally=np.concatenate(base);owners=np.concatenate(own)
        node,inv,counts=np.unique(allxy,axis=0,return_inverse=True,return_counts=True)
        shared=np.flatnonzero(counts[inv]>1)
        order=shared[np.argsort(inv[shared],kind="stable")]
        groups=np.split(order,np.flatnonzero(np.diff(inv[order]))+1) if len(order) else []
        self.before_conflicts=[];self.point_only=[];seam_by={}
        priority={"tom":0,"ushaika":1,"still":2,"river":3}
        for indices in groups:
            ids=[int(owners[j]) for j in indices]
            remain=set(ids)
            # Do not weld two genuinely separate objects merely touching at a
            # point: only an actual shared open perimeter segment connects them.
            while remain:
                group=[remain.pop()]
                for i in group:
                    ext=self.adj.get(i,set())&remain
                    group.extend(ext);remain.difference_update(ext)
                hits=[j for j in indices if int(owners[j]) in group]
                p=allxy[hits[0]]
                if len(hits)<2:
                    if len(indices)>1:self.point_only.append((p.tolist(),ids))
                    continue
                rank=min(priority[features[int(owners[j])]["kind"]] for j in hits)
                top=[ally[j] for j in hits if priority[features[int(owners[j])]["kind"]]==rank]
                target=float(np.median(top))
                before=float(np.ptp(ally[hits]));self.before_conflicts.append(before)
                width=min(self._base_width(int(owners[j])) for j in hits)
                for j in hits:
                    i=int(owners[j]);seam_by.setdefault(i,[]).append((p.copy(),target-ally[j],target,width-self._base_width(i)))
        for i,seq in seam_by.items():
            xy=np.array([p[0] for p in seq]);delta=np.array([p[1] for p in seq]);target=np.array([p[2] for p in seq]);wd=np.array([p[3] for p in seq])
            radius=float(np.clip(80.+35.*np.max(abs(delta)),80,220))
            self.corrections[i]=(cKDTree(xy),delta,target,radius)
            self.width_corrections[i]=(cKDTree(xy),wd)
        self.still_groups=still_groups
        self.seam_node_count=len(self.before_conflicts)
        self.max_correction=max((float(np.max(abs(v[1]))) for v in self.corrections.values()),default=0.)
    def _base_width(self,i):return .7 if self.features[i]["kind"]=="ushaika" else 2.
    @staticmethod
    def _blend(tree,values,xy,radius):
        if not len(xy):return np.empty(0),np.empty(0,dtype=int),np.empty(0,dtype=bool)
        k=min(4,len(values));dist,idx=tree.query(xy,k=k)
        if k==1:dist=dist[:,None];idx=idx[:,None]
        weight=1/np.maximum(dist,.15)**2
        value=np.sum(values[idx]*weight,axis=1)/np.sum(weight,axis=1)
        t=np.clip(dist[:,0]/radius,0,1);value*=1-t*t*(3-2*t)
        exact=dist[:,0]<1e-6
        value[exact]=values[idx[exact,0]]
        return value,idx[:,0],exact
    def level(self,xy,i):
        base=self.levels.level(xy,self.features[i])
        if i not in self.corrections:return base
        tree,d,target,r=self.corrections[i]
        value,idx,exact=self._blend(tree,d,xy,r)
        pts=shapely.points(xy);outside=~shapely.covers(self.t.city,pts)
        if outside.any():value[outside]*=1-self.t.coast_fraction(pts[outside])
        result=base+value
        result[exact]=target[idx[exact]]
        return result
    def width(self,xy,i):
        base=self._base_width(i)
        if i not in self.width_corrections:return np.full(len(xy),base)
        tree,d=self.width_corrections[i]
        value,_,_ = self._blend(tree,d,xy,20.)
        return np.maximum(.7,base+value)
    def mesh(self,triangles):
        chunks=[];ownership=[];max_delta=0.
        for i,(u,inv,base) in enumerate(self.locals):
            if not len(u):continue
            h=self.level(u,i);max_delta=max(max_delta,float(np.max(abs(h-base))))
            xyz=tw.xyz(triangles[i].reshape(-1,2),h[inv])
            chunks.append(xyz);ownership.append(np.full(len(xyz),i,dtype=np.int32))
        return np.concatenate(chunks),np.concatenate(ownership),max_delta

def banks_from_water(t,wet,water,owners,matcher):
    """Bank faces subdivided by water triangles. Every exposed bank vertex
    uses the *same actual water plane*, so clipping cannot leave underwater
    collision between sampled points. The underlying T2 dry boundary samples
    were inserted before water triangulation.
    """
    strip=tw.clean(wet.difference(wet.buffer(-2.0)))
    p=water[:,:,[0,2]].astype(float);ps=shapely.polygons(p)
    hits=shapely.intersects(strip,ps);chunks=[];levels=[];own=[]
    for i in np.flatnonzero(hits):
        if ps[i].area<1e-8:continue
        g=ps[i].intersection(strip)
        tri=tw.triangulate(g)
        if not len(tri):continue
        xy=tri.reshape(-1,2)
        coef=np.linalg.solve(np.column_stack((p[i],np.ones(3))),water[i,:,1].astype(float))
        h=xy@coef[:2]+coef[2]
        chunks.append(tri);levels.append(h.reshape(-1,3));own.append(np.full(len(tri),owners[i],dtype=np.int32))
    alltri=np.concatenate(chunks);h=np.concatenate(levels);ids=np.concatenate(own)
    flat=alltri.reshape(-1,2);u,inv=np.unique(flat,axis=0,return_inverse=True)
    land=t.coast_height(u);dist=shapely.distance(shapely.points(u),wet.boundary)
    out=[]
    for i in np.unique(ids):
        mask=ids==i;local=alltri[mask].reshape(-1,2);indices=inv.reshape(-1,3)[mask].reshape(-1)
        width=matcher.width(local,int(i));mix=np.clip(dist[indices]/width,0,1)
        level=h[mask].reshape(-1)
        y=land[indices]*(1-mix)+(level-.16)*mix
        exposed=tw.above_water(tw.xyz(local,y),y-level-.03)
        if len(exposed):out.append(exposed)
    return np.concatenate(out) if out else np.empty((0,3,3),dtype="<f4")

def weld_runtime_shared(water,owners,adj):
    # Different double nodes may collapse to one float32 XZ at runtime.
    # Weld only genuinely connected OSM features; use the lower candidate
    # to never create a new submerged collider after the bank clipping.
    verts=water.reshape(-1,3)
    who=np.repeat(owners,3)
    node,inv,counts=np.unique(verts[:,[0,2]],axis=0,return_inverse=True,return_counts=True)
    lo=np.full(len(node),np.inf);hi=np.full(len(node),-np.inf)
    np.minimum.at(lo,inv,verts[:,1]);np.maximum.at(hi,inv,verts[:,1])
    changes=[];pairs=np.flatnonzero((counts>1)&(hi-lo>.001))
    for k in pairs:
        ids=np.flatnonzero(inv==k);left=set(int(who[j]) for j in ids)
        while left:
            group=[left.pop()]
            for a in group:
                more=adj.get(a,set())&left;group.extend(more);left.difference_update(more)
            # Same source or connected perimeter only, never point-contact ponds.
            rows=[j for j in ids if int(who[j]) in group]
            if len(rows)<2:continue
            y=verts[rows,1];delta=float(np.ptp(y))
            if delta<=.001:continue
            verts[rows,1]=float(y.min())
            changes.append({"xz_m":node[k].tolist(),"delta_m":delta})
    return changes

def replace_mesh(text,name,triangles):
    offsets,verts=tw.bucketize(triangles)
    blob=base64.b64encode(zlib.compress(verts.astype("<f4").tobytes(),9)).decode("ascii")
    text=re.sub(rf'{name}_offsets = PackedInt32Array\(.*?\)',f'{name}_offsets = PackedInt32Array('+', '.join(map(str,offsets))+')',text,count=1)
    text=re.sub(rf'{name}_compressed = PackedByteArray\(".*?"\)',f'{name}_compressed = PackedByteArray("{blob}")',text,count=1)
    return text,verts.reshape(-1,3,3)

def make_index(tris):
    # Every face is listed in every overlapped 62.5m AABB cell, not just its
    # centroid sector. The 10cm guard covers float32+barycentric edge tolerance.
    xy=tris[:,:,[0,2]].astype(float)
    lo=np.floor((xy.min(axis=1)-FORIGIN-.10)/FINE).astype(int)
    hi=np.floor((xy.max(axis=1)-FORIGIN+.10)/FINE).astype(int)
    lo=np.maximum(lo,0);hi=np.minimum(hi,[FCOLS-1,FROWS-1])
    ids=[];refs=[]
    for i,(a,b) in enumerate(zip(lo,hi)):
        for y in range(a[1],b[1]+1):
            xs=np.arange(a[0],b[0]+1,dtype=np.int32)
            if len(xs):ids.extend((y*FCOLS+xs).tolist());refs.extend([3*i]*len(xs))
    ids=np.asarray(ids,dtype=np.int32);refs=np.asarray(refs,dtype=np.int32)
    order=np.argsort(ids,kind="stable");counts=np.bincount(ids,minlength=FCOLS*FROWS)
    offsets=np.r_[0,np.cumsum(counts)].astype("<i4")
    return offsets,refs[order].astype("<i4")

def write_index(text):
    out='[gd_resource type="Resource" load_steps=2 format=3]\n\n[ext_resource type="Script" path="res://game/world/tomsk/SurfaceIndexData.gd" id="1"]\n\n[resource]\nscript = ExtResource("1")\n'
    info={}
    for name in ("coast","water","bank"):
        a=unpack(text,name);offsets,refs=make_index(a)
        for label,arr in (("offsets",offsets),("refs",refs)):
            blob=base64.b64encode(zlib.compress(arr.tobytes(),9)).decode("ascii")
            out+=f'{name}_{label} = PackedByteArray("{blob}")\n'
        info[name]={"triangles":len(a),"references":len(refs),"grid_offsets":len(offsets),
                    "max_candidates":int(np.diff(offsets).max()),"index_bytes":int(offsets.nbytes+refs.nbytes)}
    (DATA/"TomskSurfaceIndex.tres").write_bytes(out.encode("utf8"))
    return info

if __name__=="__main__":
    text=ASSET.read_text("utf8")
    initial_water=unpack(text,"water");initial_bank=unpack(text,"bank")
    before={n:{str(r):stats_vertex(a,r) for r in (.001,.01)} for n,a in (("water",initial_water),("bank",initial_bank))}
    t=tw.Terrain();snapshot,features,lines,warnings,wet=tw.ingest(t)
    levels=tw.WaterLevels(t,features,lines)
    dry_edges=source_edges(unpack(text,"dry"),unpack(text,"coast"),wet)
    print("dry-edge samples",len(dry_edges),flush=True)
    triangles,network=global_network(features,dry_edges)
    print("network",network,flush=True)
    matcher=Harmonizer(t,features,levels,triangles)
    water,ownership,max_delta=matcher.mesh(triangles)
    print("shared seams",matcher.shared_lines,matcher.seam_node_count,"max correction",max_delta,flush=True)
    # Use exact runtime float32 water planes and discard any collapsed faces;
    # preserve owner ids in the same order as the faces.
    xy=water[:,:,[0,2]].astype(float)
    det=(xy[:,1,0]-xy[:,0,0])*(xy[:,2,1]-xy[:,0,1])-(xy[:,1,1]-xy[:,0,1])*(xy[:,2,0]-xy[:,0,0])
    keep=abs(det)>1e-7
    water=water[keep];ownership=ownership[keep]
    flip=det[keep]<0;water[flip]=water[flip][:,[0,2,1]]
    bank=banks_from_water(t,wet,water,ownership,matcher)
    runtime_welds=weld_runtime_shared(water,ownership,matcher.adj)
    text,water=replace_mesh(text,"water",water);text,bank=replace_mesh(text,"bank",bank)
    after={n:{str(r):stats_vertex(a,r) for r in (.001,.01)} for n,a in (("water",water),("bank",bank))}
    ASSET.write_bytes(text.encode("utf8"))
    index=write_index(text)
    result={"purpose":"T3 quality, geometry/physics only","source_water_sha256":hashlib.sha256(tw.SOURCE.read_bytes()).hexdigest(),
            "before":before,"after":after,"network":network,"connected_interface_pairs":matcher.shared_lines,
            "connected_seam_nodes":matcher.seam_node_count,"point_only_contacts":len(matcher.point_only),
            "connected_initial_max_gap_m":max(matcher.before_conflicts,default=0.),
            "max_vertex_correction_m":max_delta,"runtime_connected_welds":runtime_welds,"still_components_unified":matcher.still_groups,
            "index_cell_m":FINE,"index_grid":[FCOLS,FROWS],"index":index,
            "water_triangles":len(water),"bank_triangles":len(bank)}
    REPORT.write_bytes((json.dumps(result,ensure_ascii=False,indent=2,default=lambda o:o.item() if isinstance(o,np.generic) else str(o))+"\n").encode())
    print(json.dumps({k:v for k,v in result.items() if k!="still_components_unified"},ensure_ascii=False,indent=2),flush=True)

