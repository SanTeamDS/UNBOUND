"""T10 mapped street detail. All writes below isolated build/tomsk_t10_streets.
Reference: BeamNG.Earth MIT pin 8c09ea1d64a49fd1f9ee9e0eda95ba7edce76d9b.
Original implementation. OSM-derived geometry, not an assertion of surveyed width.
"""
from pathlib import Path
from collections import defaultdict, Counter
import base64,zlib,sys,json,gzip,math,struct,hashlib
import tomsk_t7_world_patch as w
import tomsk_t7_verify_district as vd
import numpy as np
import shapely as S
from shapely.geometry import LineString,Polygon,Point,box
from shapely.ops import substring
from shapely.strtree import STRtree
ROOT=w.ROOT; OUT=ROOT/'build/tomsk_t10_streets'; R=ROOT/'build/tomsk_t5_prep/graph'
ST=w.OUT.parent/'patch-district-opt'; RT=w.OUT.parent/'project/game/world/tomsk'
WALK=ROOT/'build/tomsk_t7_city_walk'
LABELS=['path_earth','path_paving','sidewalk','curb']
LIFT=[.018,.018,.026,.045]
def js(p):return json.loads(Path(p).read_text('utf-8-sig'))
def gz(p):return json.load(gzip.open(p,'rt',encoding='utf8'))
def save(p,obj):p.write_text(json.dumps(obj,ensure_ascii=False,indent=2,allow_nan=False),'utf8')
def query_union(tree,shape,buff=0,skip=None):
    ii=tree.query(shape.buffer(buff) if buff else shape,predicate='intersects')
    if skip is not None:ii=ii[ii!=skip]
    if not len(ii):return Polygon()
    g=S.union_all(tree.geometries[ii]);return g.buffer(buff,quad_segs=2) if buff else g
def interval(line,ss,rad):
    ranges=[]
    for s in np.unique(ss):
        lo=max(0.,s-rad);hi=min(line.length,s+rad)
        if ranges and lo<=ranges[-1][1]:ranges[-1][1]=max(hi,ranges[-1][1])
        elif hi>lo:ranges.append([lo,hi])
    return [substring(line,a,b) for a,b in ranges if b-a>.001]
def band(line,s,lo,hi):
    # right relative to original OSM way is +math-left in XY=(east,south).
    sign=1 if s=='right' else -1
    return line.buffer(sign*hi,single_sided=True,join_style='mitre',mitre_limit=2).difference(line.buffer(sign*lo,single_sided=True,join_style='mitre',mitre_limit=2))
def orient_check(e,way,nodes):
    i,j=e['source_indices'];src=way.get('nodes',[])
    if not(0<=i<len(src) and 0<=j<len(src)) or i==j:return False
    return i<j and nodes.get(e['u'],{}).get('osm_node')==src[i] and nodes.get(e['v'],{}).get('osm_node')==src[j]
def polys(tri):
    xy=tri[:,:,[0,2]]
    return S.polygons(xy[np.abs(w.cross(xy[:,1]-xy[:,0],xy[:,2]-xy[:,0]))>1e-8])
def cellbounds(sec):
    o=w.ORIGIN+500*np.array([sec%40,sec//40]);return box(*o,*(o+500))
def inds(shape):
    a,b,c,d=shape.bounds; lo,hi=w.cell_coords([[a,b],[c,d]])
    return [ix+40*iz for iz in range(max(0,lo[1]),min(42,hi[1])+1) for ix in range(max(0,lo[0]),min(39,hi[0])+1)]
def cached_obstacles(sec,pack,curbs,extras,yards):
    obs=[]
    if pack.desc[sec][0]:
        for pts,ix in pack.mesh(sec):obs.extend(polys(pts[ix]))
    k=str(sec)
    # Exact pre-existing optional kerb, courtyard hardscape and roof footprints.
    if k in curbs:obs.extend(polys(vd.decode(curbs[k])))
    if k in extras:
        rec=extras[k];raw=zlib.decompress(base64.b64decode(rec['blob']))
        _,_,nv,ni,x,z=struct.unpack_from('<4sIIIdd',raw)
        pts=np.frombuffer(raw,'<f4',nv*3,32).reshape(-1,3).astype(float);pts[:,[0,2]]+=[x,z]
        ix=np.frombuffer(raw,'<u4',ni,32+nv*24).reshape(-1,3);obs.extend(polys(pts[ix]))
    for rec in yards.get(k,{}).values():
        nv=rec['vertices'];ni=rec['indices'];raw=zlib.decompress(base64.b64decode(rec['blob']))
        pts=np.frombuffer(raw,'<f4',nv*3).reshape(-1,3).astype(float);pts[:,[0,2]]+=w.ORIGIN+500*np.array([sec%40,sec//40])
        ix=np.frombuffer(raw,'<i4',ni,nv*12).reshape(-1,3);obs.extend(polys(pts[ix]))
    return STRtree(obs)
def build():
    OUT.mkdir(exist_ok=True,parents=True)
    pack=w.RoadPack(ST/'TomskT7Roads.t5r');surf=w.Surfaces(use_t5_bridge=True)
    patches=js(ST/'TomskT7Terrain.json');curbs=js(RT/'TomskT7Curbs.json');extras=js(RT/'TomskT7ExtraBuildingsVisual.json');yards=js(RT/'TomskT7Courtyards.json')
    edges={e['id']:e for e in gz(R/'edges.json.gz')}; tags=gz(R/'source-way-tags.json.gz');nodes=gz(R/'nodes.json.gz')
    ways={a['id']:a for a in gz(ROOT/'docs/tomsk-t5/roads.osm.json.gz')['elements'] if a['type']=='way'}
    buildings=STRtree([S.make_valid(Polygon(sl[2][0],sl[2][1:])) for tile in gz(ROOT/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz')['tiles'].values() for rec in tile for sl in rec[-1]])
    roads=[]; roadidx={}
    for eid,e in edges.items():
        ls=LineString(e['geometry_xz']);width=e['classification'].get('width_candidate_m') or 1
        roadidx[eid]=len(roads);roads.append(ls.buffer(max(.25,width/2),quad_segs=3))
    rt=STRtree(roads);wet=STRtree([*S.get_parts(surf.wet),*polys(surf.water.tri)])
    protected=[]
    for n in nodes.values():
        t=n.get('tags',{})
        if t.get('barrier') or t.get('entrance') or t.get('highway') in ('crossing','traffic_signals','elevator','steps'):protected.append(Point(n['xz']).buffer(.8 if not t.get('highway') else 1.5))
    pt=STRtree(protected);parts_by_sec=defaultdict(list); rows={};witness={}
    def submit(row,layer,shape):
        if shape.is_empty:return
        eid=row['edge'];shape=shape.intersection(surf.city).intersection(surf.shore)
        if shape.is_empty:return
        for tree,clear,skip in [(rt,.18,roadidx[eid]),(buildings,.25,None),(wet,.20,None),(pt,0,None)]:
            if shape.is_empty:break
            obstacle=query_union(tree,shape,clear,skip)
            if not obstacle.is_empty:shape=shape.difference(obstacle)
        if shape.is_empty:return
        for sec in inds(shape):
            piece=shape.intersection(cellbounds(sec))
            if piece.area>.002:parts_by_sec[sec].append((row['id'],layer,piece))
    backlog=js(WALK/'city-walk-repair-backlog.json');bad=[r for r in backlog['rows'] if r['category']=='visual_skin_only']
    with np.load(WALK/'city-walk-probes.npz') as pr:
        ids={int(i):k for k,i in enumerate(pr['edge_ids'])};offs=pr['edge_offsets'];xz=pr['xz'];sm=pr['s_m'];skin=pr['t7_skin'];ground=pr['t7_ground'];lateral=pr['lateral']
    for r in bad:
        eid=r['edge'];e=edges[eid];line=LineString(e['geometry_xz']);width=e['classification']['width_candidate_m'];k=ids[eid];a,b=offs[k:k+2]
        ix=np.flatnonzero(~np.isfinite(skin[a:b]) | (abs(skin[a:b]-ground[a:b]-.018)>=.035))+a
        assert len(ix)==r['skin_probes']
        half=width/2;rid='gap:'+str(eid)
        row=rows[rid]=dict(id=rid,edge=eid,way=e['way_id'],width_m=width,original_bad=len(ix),width_source=e['classification']['width_source'],triangles=0,area_m2=0.)
        # +/- .30 m support samples cannot authorize widening a 50 cm trail.
        inwidth=np.array([p.distance(line)<=half+.0001 for p in S.points(xz[ix])]);row['outside_mapped_width']=int((~inwidth).sum())
        witness[rid]=(xz[ix].copy(),inwidth); tags_e=tags.get(str(e['way_id']),{})
        kind=0 if tags_e.get('surface') in ('ground','dirt','earth','gravel','grass','unpaved','sand','fine_gravel') or (not tags_e.get('surface') and e['classification']['highway']=='path') else 1
        # Probe failures shrink scope; underlying true road skin later decides if geometry needed.
        for seg in interval(line,sm[ix[inwidth]],1.15):
            submit(row,kind,seg.buffer(half,cap_style='flat',join_style='round',quad_segs=3))
    for eid,e in edges.items():
        c=e['classification'];st=c.get('sidewalk')
        if st not in ('left','right','both') or c['kind']!='motor':continue
        t=tags.get(str(e['way_id']),{});way=ways.get(e['way_id'],{});line=LineString(e['geometry_xz'])
        for side in (['left','right'] if st=='both' else [st]):
            rid=f'walk:{eid}:{side}';row=rows[rid]=dict(id=rid,edge=eid,way=e['way_id'],side=side,triangles=0,area_m2=0.,source_tag='sidewalk='+st)
            if c.get('structure')!='at_grade' or c.get('layer') not in (0,None) or c.get('bridge') or c.get('tunnel') or t.get('covered')=='yes':row['skip']='grade/structure';continue
            if (t.get('access') in ('private','no','customers') or t.get('foot') in ('private','no') or not c.get('foot_candidate_public')):row['skip']='access';continue
            if not orient_check(e,way,nodes) or way.get('tags',{}).get('sidewalk')!=st:row['skip']='source_direction_or_tag';continue
            if line.length<3:row['skip']='short';continue
            # 1.0 m endpoint setback at every junction; no invented crossing.
            lane=substring(line,1.,line.length-1.); inner=c['width_candidate_m']/2+.08
            try:width=float(str(t.get('sidewalk:'+side+':width',1.65)).removesuffix(' m'))
            except ValueError:width=1.65
            width=min(3.,max(.85,width));row['visual_width_m']=width;row['visual_width_is_estimated']='sidewalk:'+side+':width' not in t
            submit(row,3,band(lane,side,inner,inner+.14))
            submit(row,2,band(lane,side,inner+.14,inner+.14+width))
    print('candidates',len(rows),'sectors',len(parts_by_sec),flush=True)
    partial=STRtree(S.polygons(surf.partial.xy)); baked={}; witnesses=defaultdict(list); metric=Counter()
    for sec,pieces in sorted(parts_by_sec.items()):
        bounds=cellbounds(sec);groundtris=(vd.decode(patches[str(sec)]) if str(sec) in patches else w.grid_faces(surf,sec) if surf.flags[sec]==1 else surf.partial.tri[partial.query(bounds,predicate='intersects')] if surf.flags[sec]==2 else np.empty((0,3,3)))
        if not len(groundtris):continue
        xy=groundtris[:,:,[0,2]];n=np.cross(groundtris[:,1]-groundtris[:,0],groundtris[:,2]-groundtris[:,0]);good=(abs(n[:,1])/np.maximum(1e-9,np.linalg.norm(n,axis=1))>=math.cos(math.radians(38)))
        groundtris=groundtris[good];gp=S.polygons(groundtris[:,:,[0,2]]);gt=STRtree(gp); road=cached_obstacles(sec,pack,curbs,extras,yards)
        completed=Polygon();bylayer=defaultdict(list)
        for rid,layer,geo in pieces:
            # +3 cm separation from existing pavement (no duplicate or z-fighting).
            obstacles=query_union(road,geo,.03); geo=geo.difference(obstacles).difference(completed)
            if geo.area<.012:continue
            ids=gt.query(geo,predicate='intersects');inte=S.intersection(gp[ids],geo)
            tri,ti=w.tess(inte,ids)
            if not len(tri):continue
            area=abs(w.cross(tri[:,1]-tri[:,0],tri[:,2]-tri[:,0]))/2
            keep=area>.000025;tri,ti,area=tri[keep],ti[keep],area[keep]
            if not len(tri):continue
            # Do not publish unexplained duplicate terrain planes at tile overlaps.
            shapes=S.polygons(tri);union=S.union_all(shapes);assert area.sum()-union.area<.002,(sec,rid,area.sum()-union.area)
            y=w.y_at(groundtris[ti],tri)+LIFT[layer];tt=w.orient(np.stack([tri[:,:,0],y,tri[:,:,1]],axis=2))
            if rid.startswith('gap:'):witnesses[rid].extend(shapes)
            completed=completed.union(union); row=rows[rid];row['triangles']+=len(tt);row['area_m2']+=float(area.sum())
            row.setdefault('sector_mesh_ranges',[]).append([sec,layer,sum(map(len,bylayer[layer])),len(tt)])
            bylayer[layer].append(tt);metric[LABELS[layer]]+=len(tt)
        if bylayer:baked[sec]=bylayer
    index=dict(schema=1,origin=w.ORIGIN.tolist(),cell_m=500,labels=LABELS,sectors={})
    with (OUT/'TomskT10Streets.pack').open('wb') as fp:
        fp.write(b'T10S\x01\x00\x00\x00')
        for sec,b in baked.items():
            d={};origin=w.ORIGIN+500*np.array([sec%40,sec//40])
            for layer,parts in sorted(b.items()):
                tt=np.concatenate(parts);tt[:,:,[0,2]]-=origin
                raw=tt.astype('<f4').tobytes();compressed=zlib.compress(raw,9)
                d[str(layer)]=[fp.tell(),len(compressed),len(tt)];fp.write(compressed)
            index['sectors'][str(sec)]=d
    total=Counter()
    for rid,row in rows.items():
        row['area_m2']=round(row['area_m2'],4)
        if rid in witness:
            xz,inside=witness[rid];g=S.union_all(witnesses[rid]);covered=S.intersects_xy(g.buffer(.001),xz[:,0],xz[:,1])
            row['original_bad_now_skinned']=int(covered.sum());row['remaining_in_width']=int((inside&~covered).sum())
            total.update({'original_bad':row['original_bad'],'now_skinned':row['original_bad_now_skinned'],'outside_width':row['outside_mapped_width'],'remaining_in_width':row['remaining_in_width']})
        if row['triangles']==0 and 'skip' not in row:
            row['skip']='outside_width_or_no_eligible_clear_area' if rid in witness else 'no_eligible_clear_area'
    save(OUT/'TomskT10Streets.index.json',index)
    src=[ST/'TomskT7Roads.t5r',ST/'TomskT7Terrain.json',RT/'TomskT7Curbs.json',RT/'TomskT7ExtraBuildingsVisual.json',RT/'TomskT7Courtyards.json',ROOT/'docs/tomsk-t5/roads.osm.json.gz',ROOT/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz',R/'edges.json.gz',WALK/'city-walk-probes.npz']
    report=dict(source_hashes={p.name:w.sha(p) for p in src},beamng_earth_pin='8c09ea1d64a49fd1f9ee9e0eda95ba7edce76d9b',attribution='© OpenStreetMap contributors; ODbL 1.0. No BeamNG game assets.',probes=dict(total),sectors=len(baked),triangles=dict(metric),backlog_considered=len(bad),skin_edges_changed=sum(rows[r]['triangles']>0 for r in witness),side_edge_count=len({r['edge'] for r in rows.values() if 'side' in r}),side_edges_rendered=len({r['edge'] for r in rows.values() if 'side' in r and r['triangles']}),side_instances_rendered=sum(r['triangles']>0 for r in rows.values() if 'side' in r),area_m2=round(sum(r['area_m2'] for r in rows.values()),3),pack_bytes=(OUT/'TomskT10Streets.pack').stat().st_size,rows=list(rows.values()))
    save(OUT/'streets-audit.json',report);print({k:v for k,v in report.items() if k not in ('source_hashes','rows')})
if __name__=='__main__':build()

