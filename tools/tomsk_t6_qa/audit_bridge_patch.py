"""Independent T6 preflight of the final T5 provisional Aptekarsky patch.
Verify exact dry cut, no duplicate dry support, actual deck/water/bank
separation, road skin vs physical deck, and source lower-route clearance.
The bridge is an explicitly designed game deck, not measured elevations.
"""
from geometry_core import *
from audit_road_pack import RoadPack
from shapely.geometry import Polygon,LineString,Point
from shapely.strtree import STRtree
import math,time

def union_tri(tri):
    xy=tri[:,:,[0,2]]
    p=S.polygons(xy);return S.union_all(p[S.area(p)>1e-10])
def key(t):
    return tuple(sorted(tuple(v) for v in np.rint(t*100000).astype(np.int64)))
def face_y(t,xy):
    a=t[0,[0,2]];u=t[1,[0,2]]-a;v=t[2,[0,2]]-a;w=np.asarray(xy)-a;den=u[0]*v[1]-u[1]*v[0]
    x=(w[...,0]*v[1]-w[...,1]*v[0])/den;z=(u[0]*w[...,1]-u[1]*w[...,0])/den
    return t[0,1]+x*(t[1,1]-t[0,1])+z*(t[2,1]-t[0,1])
def polygons(g):
    if g.geom_type=='Polygon' and g.area>1e-12:yield g
    elif hasattr(g,'geoms'):
        for p in g.geoms:yield from polygons(p)
def vertical_intersection(a,b):
    # For piecewise planar faces the extrema of vertical separation over a
    # convex projected intersection occur at its exact polygon vertices.
    ax=S.polygons(a[:,:,[0,2]]);bx=S.polygons(b[:,:,[0,2]])
    ta=STRtree(bx);i,j=ta.query(ax,predicate='intersects')
    minv=math.inf;maxv=-math.inf;area=0.;n=0;worst=None
    for ia,ib in zip(i,j):
        g=ax[ia].intersection(bx[ib])
        for p in polygons(g):
            q=np.asarray(p.exterior.coords)[:-1]
            z=face_y(a[ia],q)-face_y(b[ib],q)
            if np.min(z)<minv:minv=float(np.min(z));worst=q[int(np.argmin(z))].tolist()
            maxv=max(maxv,float(np.max(z)));area+=p.area;n+=len(q)
    return dict(intersection_area_m2=area,intersection_vertices=n,min_upper_minus_lower_m=scalar(minv) if n else None,max_upper_minus_lower_m=scalar(maxv) if n else None,worst_xz=worst)

def baseline_sector(id,s):
    t=read_text('TomskIsland.tres');b=read_text('TomskBoundarySmooth.tres')
    mod=np.frombuffer(bytes_prop(t,'modified_tiles'),dtype=np.uint8)
    flags=np.frombuffer(bytes_prop(t,'flags'),dtype=np.uint8)
    if flags[id]==0:return np.empty((0,3,3))
    if mod[id]:
        v=tris(t,'dry_compressed');off=ints(t,'dry_offsets')//3;return v[off[id]:off[id+1]]
    if flags[id]==2:
        v=tris(b,'compressed');off=ints(b,'offsets')//3;return v[off[id]:off[id+1]]
    x,z=id%COLS,id//COLS
    X,Z=np.meshgrid(s.gx[x*SIDE:x*SIDE+SIDE+1],s.gz[z*SIDE:z*SIDE+SIDE+1])
    v=np.stack([X,s.elev[z*SIDE:z*SIDE+SIDE+1,x*SIDE:x*SIDE+SIDE+1],Z],axis=2)
    a,b,c,d=v[:-1,:-1],v[:-1,1:],v[1:,:-1],v[1:,1:]
    return np.concatenate([np.stack([a,b,c],axis=2).reshape(-1,3,3),np.stack([b,d,c],axis=2).reshape(-1,3,3)])

if __name__=='__main__':
    bt=read_text('TomskBridgeData.tres');ids=ints(bt,'tile_ids')
    s=Surfaces();final=Surfaces(use_t5_bridge=True);rp=RoadPack();bp=BuildingPack()
    deck=tris(bt,'deck_compressed');patch=tris(bt,'patch_compressed')
    assert len(deck)==final.bridge_deck.count
    dk={key(t) for t in deck};pk={key(t) for t in patch}
    in_patch=sum(key(t) in pk for t in deck)
    remainder=np.asarray([t for t in patch if key(t) not in dk])
    xy=remainder[:,:,[0,2]];u=xy[:,1]-xy[:,0];v=xy[:,2]-xy[:,0];good=abs(u[:,0]*v[:,1]-u[:,1]*v[:,0])>1e-10
    other=remainder[good];sidefaces=int((~good).sum())
    df=union_tri(deck);rf=union_tri(other);old=np.concatenate([baseline_sector(int(i),s) for i in ids]);of=union_tri(old)
    expected=of.difference(df).union(df);actual=rf.union(df)
    exact_patch={'patch_sectors':ids.tolist(),'deck_triangles':len(deck),'patch_triangles':len(patch),'deck_faces_found_exact_in_patch':in_patch,'retaining_or_vertical_triangles':sidefaces,'deck_area_m2':df.area,'old_dry_removed_area_m2':of.intersection(df).area,'remaining_dry_area_m2':rf.area,'residual_same_layer_dry_under_deck_m2':rf.intersection(df).area,'actual_vs_expected_patch_union_symdiff_m2':actual.symmetric_difference(expected).area}
    # Restrict lower candidate surfaces by deck bounds before exact intersections.
    bb=df.bounds
    def near(tri):
        q=tri[:,:,[0,2]];lo=q.min(axis=1);hi=q.max(axis=1)
        return tri[(lo[:,0]<=bb[2])&(lo[:,1]<=bb[3])&(hi[:,0]>=bb[0])&(hi[:,1]>=bb[1])]
    wa=vertical_intersection(deck,near(s.water.tri))
    bank=vertical_intersection(deck,near(s.bank.tri))
    dry=vertical_intersection(deck,near(old))
    # Actual packed road visual deck vs physical top and geometry.
    skin=[];lower=[]
    for owner in ids:
        for i,(p,ix) in enumerate(rp.mesh(int(owner))):
            if i==4:skin.append(p[ix])
            elif i in (0,1,2):lower.append(p[ix])
    skin=np.concatenate(skin);sf=union_tri(skin);pt=np.concatenate([skin.reshape(-1,3),skin.mean(axis=1)])
    dy=final.bridge_deck.query(pt[:,[0,2]]);g=final.sample(pt[:,[0,2]],include_water=False)['solid_y']
    residual=pt[:,1]-dy-.018;support=pt[:,1]-g-.018;finite=np.isfinite(residual)
    lower=union_tri(np.concatenate(lower))
    vi=len(skin)*3
    bad=pt[~finite][:,[0,2]]
    edge_distance=S.distance(df.boundary,S.points(bad)) if len(bad) else np.array([0.])
    skin_report={'visual_deck_triangles':len(skin),'visual_vs_physical_xy_symdiff_area_m2':sf.symmetric_difference(df).area,'max_exact_skin_deck_residual_m':float(np.max(abs(residual[finite]))),'skin_vertex_no_exact_deck':int((~finite[:vi]).sum()),'skin_centroid_no_exact_deck':int((~finite[vi:]).sum()),'max_missing_deck_probe_distance_to_boundary_m':float(np.max(edge_distance)),'max_matching_deck_physical_support_residual_m':float(np.nanmax(abs(support[finite]))),'max_support_residual_including_boundary_lower_bank_m':float(np.nanmax(abs(support))),'lower_skin_overlap_area_m2':lower.intersection(df).area}
    br=read_json(ROOT/'build/tomsk_t5_bridge_research/aptekarsky-summary.json')
    z=[]
    for owner in bp.owners():
        t,n,_,_=bp.mesh(owner);up=near(t[n[:,1]>.99])
        if len(up):z.append(union_tri(up))
    zfp=S.union_all(z)
    building_overlap=zfp.intersection(df)
    edges=read_zip(ROOT/'build/tomsk_t5_prep/graph/edges.json.gz')
    roads=[]
    connected={int(x['connected_edge_id']) for x in br['approaches']}
    for e in edges:
        p=LineString(e['geometry_xz'])
        if not df.intersects(p):continue
        X=df.intersection(p)
        if X.length>.02:
            roads.append({'edge':e['id'],'osm_way':e['way_id'],'kind':e['classification']['kind'],'structure':e['classification']['structure'],'intersection_length_m':X.length,'relation':('bridge_axis' if e['id']==br['edge_id'] else ('connected_approach' if e['id'] in connected else 'nonconnected_source_route_review'))})
    # Each endpoint's entire cross-section signed step ±3cm along the OSM
    # station direction; exact physical query in the bridge-aware baseline.
    centers=np.asarray([x['center_world_xyz'] for x in br['approaches']])
    vec=centers[1,[0,2]]-centers[0,[0,2]];vec=vec/np.linalg.norm(vec)
    endpoints=[]
    for i,a in enumerate(br['approaches']):
        xy=np.asarray(a['cross_section_world_xyz'])[:,[0,2]];d=vec if i==0 else -vec
        inward=final.sample(xy+d*.03,include_water=False)['solid_y'];outward=final.sample(xy-d*.03,include_water=False)['solid_y'];step=np.abs(inward-outward)
        endpoints.append({'side':a['side'],'samples':len(step),'missing':int(np.isnan(step).sum()),'max_step_3cm_m':scalar(np.nanmax(step))})
    report={'hashes':final.hashes|{'TomskRoads.t5r':sha(rp.path),'TomskBuildings.t4b':sha(bp.path)},'status':'provisional_game_deck_independent_geometry_check_not_measured','patch':exact_patch,'deck_vs_water_top':wa,'deck_vs_exposed_bank':bank,'deck_vs_old_removed_dry':dry,'visual_deck':skin_report,'T4_building_projection_overlap_m2':building_overlap.area,'source_axis_crossings':roads,'endpoints':endpoints,'note':'No structural design/survey. Bank remains below deck intentionally, dry surface under deck replaced; lower/upper crossings in future require preservation and separate clearance test.'}
    write_json(OUT/'bridge-patch-preflight.json',report);print(json.dumps(report,ensure_ascii=False,indent=2))
