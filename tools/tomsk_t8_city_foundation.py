"""T8 whole-city model-anchor inventory. No meshes, physics or navigation edits.
Mapped and procedural anchors are separate, with stable IDs and data provenance.
Uses existing frozen OSM, land-cover and T6/T7 terrain. Offline repeatable.
"""
from pathlib import Path
import collections, gzip, hashlib, json, math, sys
import numpy as np
import tomsk_t7_world_patch as w
import shapely as S
from shapely.geometry import Point, LineString, Polygon
from scipy.spatial import cKDTree
from PIL import Image
import tomsk_t7_road_profiles as rp
import tomsk_t7_verify_district as vd
sys.path.insert(0,str(w.ROOT/'build/tomsk_t4_prep')); import pipeline as p
ROOT=w.ROOT; OUT=ROOT/'docs/tomsk-t8-city-foundation'; MAT=ROOT/'build/tomsk_t7_city_materials'
RULES={1:('tree',18.),2:('park_tree',26.)}

def readgz(path): return json.load(gzip.open(path,'rt',encoding='utf8'))
def digest(path): return hashlib.sha256(path.read_bytes()).hexdigest()
def sid(el): return el['type'][0]+str(el['id'])
def fmt(v): return round(float(v),3)
def tile(q): x,z=p.cell(*q); return z*40+x

def category(t):
    n=t.get('natural'); a=t.get('amenity'); h=t.get('highway'); b=t.get('barrier'); pt=t.get('public_transport'); le=t.get('leisure')
    if n in ('tree','tree_row'): return n
    if a in ('bench','shelter','waste_basket','waste_disposal','bus_station','bicycle_parking','drinking_water','fountain'): return a
    if h in ('street_lamp','bus_stop','traffic_signals','traffic_sign','crossing'): return h
    if pt in ('platform','stop_position'): return 'transport_'+pt
    if b in ('bollard','fence','hedge','guard_rail','gate'): return b
    if le in ('playground','picnic_table'): return le
    return None

def direction(t):
    raw=t.get('direction',t.get('camera:direction'))
    try:
        v=float(raw);return fmt(v%360.) if math.isfinite(v) else None
    except (ValueError,TypeError):return {'N':0,'NE':45,'E':90,'SE':135,'S':180,'SW':225,'W':270,'NW':315}.get(raw)

def map_geometry(e):
    if e['type']=='node':return Point(p.coords([e])[0])
    if e['type']=='way':
        q=e.get('geometry',[])
        if len(q)<2:return None
        if q[0]==q[-1] and len(q)>=4 and category(e.get('tags',{})) not in ('fence','hedge','guard_rail','tree_row'):
            return p.fix(Polygon(p.coords(q)))
        return LineString(p.coords(q))
    return p.source_geom(e,collections.Counter())

def geometry_record(geom):
    if geom.geom_type=='Point': return {'type':'Point','coordinates':[fmt(geom.x),fmt(geom.y)]}
    # Preserve the line/polygon geometry itself; do not pretend its centroid is a measured object.
    from shapely.geometry import mapping
    def rnd(v):return [rnd(x) for x in v] if isinstance(v,(list,tuple)) else fmt(v)
    m=mapping(geom)
    if 'coordinates' in m:return {'type':m['type'],'coordinates':rnd(m['coordinates'])}
    return {'type':'GeometryCollection','geometries':[geometry_record(x) for x in geom.geoms]}

def main():
    OUT.mkdir(parents=True,exist_ok=True)
    paths=[OUT/'city-model-source.osm.json.gz',ROOT/'docs/tomsk-t5/roads.osm.json.gz',ROOT/'build/tomsk_t7_urban/urban-osm.json.gz']
    data={}; counts=collections.Counter(); omitted=[]
    for path in paths:
        for el in readgz(path)['elements']:
            if not category(el.get('tags',{})):continue
            k=sid(el)
            if k not in data: data[k]=(el,path)
    surf=w.Surfaces(use_t5_bridge=True)
    stage=w.OUT.parent/'patch-district-opt'/'TomskT7Terrain.json'
    patches={int(k):w.MeshHeightIndex(vd.decode(v)) for k,v in json.loads(stage.read_text('utf8')).items()}
    def ground(q):
        q=np.asarray(q).reshape(-1,2); v=surf.sample(q); y=v['solid_y'].copy(); cells=w.cell_ids(w.cell_coords(q))
        for c,idx in patches.items():
            good=cells==c
            if good.any():
                h=idx.query(q[good],tolerance=1e-5);y[good]=np.where(np.isfinite(h),h,y[good])
        return y,v['wet']|v['ocean']|np.isfinite(v['water_y'])
    rows=[]; mapped_trees=[]; seen={}; kinds=collections.Counter()
    for k,(el,path) in sorted(data.items()):
        t=el['tags']; typ=category(t);g=map_geometry(el)
        if g is None or g.is_empty:omitted.append({'source':k,'type':typ,'reason':'geometry_missing_or_invalid'});continue
        clipped=g.intersection(surf.city)
        if clipped.is_empty:counts['outside_city']+=1;continue
        if clipped.geom_type=='Point':pt=clipped
        elif clipped.geom_type=='LineString':pt=clipped.interpolate(.5,normalized=True)
        else:pt=clipped.representative_point()
        q=(fmt(pt.x),fmt(pt.y)); rec={'id':'osm:'+k,'kind':typ,'source_id':k,'source':path.name,'confidence':'mapped_point' if g.geom_type=='Point' else 'mapped_geometry_anchor','xz':list(q),'sector':tile(q),'bearing_deg':direction(t),'tags':t,'geometry':geometry_record(clipped)}
        if typ=='tree':mapped_trees.append(q)
        rows.append(rec);kinds[typ]+=1
    # Source-constrained scenic vegetation ONLY. Candidate tree sites, not surveyed trees.
    db=readgz(OUT/'city-landcover.osm.json.gz'); land={1:[],2:[]}; stats=collections.Counter()
    for el in db['elements']:
        t=el.get('tags',{});n=t.get('natural');lu=t.get('landuse');le=t.get('leisure')
        c=1 if n in ('wood','scrub','heath') or lu=='forest' else 2 if le in ('park','garden') or lu=='recreation_ground' else None
        if c is None:continue
        g=p.source_geom(el,stats)
        if g is None or g.is_empty:continue
        g=g.intersection(surf.city)
        if g.area>3:land[c].append((sid(el),g,'shrub' if n in ('scrub','heath') else 'tree'))
    img=np.asarray(Image.open(OUT/'TomskT7CityLandcover.png').convert('RGB')); dim=np.array([p.W,p.D]); dims=np.array([img.shape[1],img.shape[0]])
    edges,roadtree,_,buildtree=rp.read_sources()
    # Exact exclusions supplement the deliberately conservative raster mask.
    bsrc=readgz(ROOT/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz'); buildings=[]
    for block in bsrc['tiles'].values():
        for r in block:
            for sl in r[-1]:
                g=S.make_valid(Polygon(sl[2][0],sl[2][1:]));
                if g.area>0: buildings.append(g)
    btree=S.STRtree(buildings);mtree=cKDTree(mapped_trees) if mapped_trees else None
    candidates=[]; existing=[]; propcounts=collections.Counter()
    for c,(label,spacing) in RULES.items():
        reg=sorted(land[c],key=lambda q:q[0]); tree=S.STRtree([x[1] for x in reg]);
        gx=np.arange(math.ceil(-p.W/2/spacing),math.floor(p.W/2/spacing)+1,dtype=np.int32);gz=np.arange(math.ceil(-p.D/2/spacing),math.floor(p.D/2/spacing)+1,dtype=np.int32)
        ix,iz=np.meshgrid(gx,gz);ij=np.c_[ix.ravel(),iz.ravel()];rng=np.random.default_rng(20270102+c);q=ij*spacing+rng.uniform(-.24,.24,(len(ij),2))*spacing
        px=np.floor((q/dim+.5)*dims).astype(int);valid=((px>=1)&(px<dims-1)).all(axis=1);q=q[valid];ij=ij[valid];px=px[valid]
        # Require full clearance in adjacent pixels, a conservative ~5m erosion.
        valid=np.ones(len(q),bool)
        for dx,dz in ((0,0),(-1,0),(1,0),(0,-1),(0,1)):
            valid &= img[px[:,1]+dz,px[:,0]+dx,c] > 0
        q=q[valid];ij=ij[valid];points=S.points(q);valid=np.ones(len(q),bool)
        for other,clearance in ((roadtree,1.8),(btree,2.0)):
            hit=other.query(points,predicate='dwithin',distance=clearance)
            if hit.size:valid[hit[0]]=False
        if mtree is not None: valid &= mtree.query(q)[0]>7.
        if existing:valid &= cKDTree(np.asarray(existing)).query(q)[0]>8.
        valid &= ~S.intersects_xy(surf.wet,q[:,0],q[:,1]);q=q[valid];ij=ij[valid];points=S.points(q)
        pair=tree.query(points,predicate='within'); source={}
        for i,j in zip(*pair):source[int(i)]=min(int(j),source.get(int(i),int(j)))
        for i,j in sorted(source.items()):
            pos=[fmt(v) for v in q[i]];source_id,_,kind=reg[j];kind=kind if c==1 else label
            candidates.append({'id':f'proposal:vegetation:v1:{c}:{ij[i,0]}:{ij[i,1]}','kind':kind,'source_id':source_id,'source':'city-landcover.osm.json.gz','confidence':'procedural_candidate','xz':pos,'sector':tile(pos),'bearing_deg':None,'tags':{},'geometry':{'type':'Point','coordinates':pos}});existing.append(pos);propcounts[kind]+=1
    # Future street furniture positions, deliberately distinct from surveyed OSM points.
    # For lights only use ways with explicit lit=yes; for benches only public mapped paths in parks.
    tags=readgz(ROOT/'build/tomsk_t5_prep/graph/source-way-tags.json.gz'); groups=collections.defaultdict(list)
    for e in edges.values():
        c=e['classification']; t=tags.get(str(e['way_id']),{})
        if c.get('structure')!='at_grade' or c.get('highway') in ('steps','elevator','motorway','motorway_link') or t.get('access') in ('private','no','customers'):continue
        if len(e['geometry_xz'])<2 or e['length_m']<.1:continue
        if t.get('lit')=='yes' and c['kind'] in ('motor','walk') and (c.get('motor_candidate_public') or c.get('foot_candidate_public')):groups[('street_lamp',e['way_id'])].append(e)
        if c['kind']=='walk' and c.get('foot_candidate_public') and c.get('highway') in ('footway','path','pedestrian'):groups[('bench',e['way_id'])].append(e)
    parks=S.STRtree([g for _,g,_ in land[2]]); allveg=cKDTree(existing) if existing else None
    known={kind:cKDTree([r['xz'] for r in rows if r['kind']==kind]) for kind in ('street_lamp','bench') if any(r['kind']==kind for r in rows)}
    fp=[]; meta=[]
    for (kind,way),pieces in sorted(groups.items()):
        spacing=34. if kind=='street_lamp' else 85.
        merged=S.line_merge(S.MultiLineString([e['geometry_xz'] for e in pieces])); lines=[merged] if merged.geom_type=='LineString' else list(merged.geoms)
        lines=sorted([S.normalize(g) for g in lines if g.length>=12.],key=lambda g:tuple(g.coords[0]))
        width=max(float(e['classification'].get('width_candidate_m') or 0.) for e in pieces)
        offset=max(1.,width*.5)+1.4
        for li,g in enumerate(lines):
            for k,dist in enumerate(np.arange(min(spacing*.5,g.length*.5),g.length-3.,spacing)):
                a=np.array(g.interpolate(max(0.,dist-1.)).coords[0]);b=np.array(g.interpolate(min(g.length,dist+1.)).coords[0]);v=b-a;n=np.linalg.norm(v)
                if n<.01:continue
                v/=n;pt=np.array(g.interpolate(float(dist)).coords[0]);normal=np.array([-v[1],v[0]])
                # Both sides considered; one anchor max per station after clearance.
                for side in (-1,1):
                    q=pt+side*normal*offset;fp.append(q); face=pt-q; bearing=math.degrees(math.atan2(face[0],-face[1]))%360.
                    meta.append((kind,way,li,k,side,bearing))
    if fp:
        q=np.array(fp); pts=S.points(q);valid=S.contains_xy(surf.city,q[:,0],q[:,1])&~S.intersects_xy(surf.wet,q[:,0],q[:,1])
        for tree,clearance in ((roadtree,.45),(btree,1.0)):
            hit=tree.query(pts,predicate='dwithin',distance=clearance)
            if hit.size:valid[hit[0]]=False
        if allveg is not None:valid &= allveg.query(q)[0]>2.0
        for kind,old in known.items():
            v=np.array([i for i,m in enumerate(meta) if m[0]==kind]);valid[v]&=old.query(q[v])[0]>(18. if kind=='street_lamp' else 28.)
        parkq=parks.query(pts,predicate='within');inpark=set(map(int,parkq[0]))
        # Enforce spacing across adjoining ways, not just within a single source way.
        occupied=collections.defaultdict(list);stations=set()
        for i in np.flatnonzero(valid):
            kind,way,li,k,side,bearing=meta[i];station=(kind,way,li,k)
            if station in stations or kind=='bench' and int(i) not in inpark:continue
            gap=15. if kind=='street_lamp' else 35.;cell=np.floor(q[i]/gap).astype(int);key=(kind,int(cell[0]),int(cell[1]));neighbors=[x for dx in (-1,0,1) for dz in (-1,0,1) for x in occupied[(kind,key[1]+dx,key[2]+dz)]]
            if any(np.linalg.norm(q[i]-x)<gap for x in neighbors):continue
            stations.add(station);occupied[key].append(q[i]);pos=[fmt(v) for v in q[i]]
            candidates.append({'id':f'proposal:furniture:v1:{kind}:{way}:{li}:{k}:{side}','kind':kind,'source_id':'w'+str(way),'source':'roads.osm.json.gz','confidence':'procedural_candidate','xz':pos,'sector':tile(pos),'bearing_deg':fmt(bearing),'tags':{'placement_basis':'lit=yes' if kind=='street_lamp' else 'public path within mapped park'},'geometry':{'type':'Point','coordinates':pos}})
    # The additional T8 mapped parking/plaza surface takes precedence over plants or furniture.
    extra=OUT/'TomskT8CitySurfaces.png'
    if extra.exists() and candidates:
        surfmask=np.asarray(Image.open(extra).convert('RGB')); q=np.array([r['xz'] for r in candidates]);pix=np.floor((q/dim+.5)*dims).astype(int);valid=((pix>=0)&(pix<dims)).all(axis=1)
        idx=np.flatnonzero(valid);valid[idx]&=~np.any(surfmask[pix[idx,1],pix[idx,0]]>0,axis=1)
        counts['rejected_proposal_on_mapped_surface']=int((~valid).sum());candidates=[r for r,keep in zip(candidates,valid) if keep]
    # Sample actual active dry support. Keep exact source anchors, including water/road-related furniture, in review rather than silently deleting them.
    allrows=rows+candidates; coords=np.array([r['xz'] for r in allrows]); heights,wet=ground(coords)
    outrows=[]; reviewed=collections.Counter()
    for r,y,iswet in zip(allrows,heights,wet):
        valid=np.isfinite(y) and not iswet
        if r['confidence']=='procedural_candidate' and not valid:counts['rejected_proposal_no_dry_ground']+=1;continue
        r['y_hint_m']=fmt(y) if np.isfinite(y) else None
        r['placement_status']='anchor_only' if valid else 'review_support_or_water'
        if not valid:reviewed[r['kind']]+=1
        outrows.append(r)
    bysector=collections.defaultdict(list)
    for r in sorted(outrows,key=lambda r:r['id']):bysector[str(r['sector'])].append(r)
    ids=[r['id'] for r in outrows];assert len(ids)==len(set(ids));assert all(r['sector']==tile(r['xz']) for r in outrows)
    result={'schema_version':1,'coordinate_frame':{'x':'east','z':'south','unit':'m','projection':'existing Tomsk WGS84 tmerc; sector 500m, 40 columns','y_hint':'sampled T6 dry support plus active T7 district-opt geometry; resolve against active terrain at spawn','bearing_deg':'clockwise from geographic north; null = unknown/model-specific'},'license':'Source data © OpenStreetMap contributors, ODbL 1.0; proposed placement is not surveyed data. No model assets generated.','sectors':dict(sorted(bysector.items(),key=lambda kv:int(kv[0])))}
    raw=json.dumps(result,ensure_ascii=False,separators=(',',':'),allow_nan=False).encode('utf8'); output=OUT/'TomskT8ModelAnchors.json.gz';output.write_bytes(gzip.compress(raw,mtime=0))
    # Save the coverage of current citywide foundation and keep gaps explicit.
    b=json.loads((ROOT/'build/tomsk_t7_city_buildings/city-building-coverage.json').read_text('utf8')); road=json.loads((ROOT/'build/tomsk_t7_city_roads/city-road-report.json').read_text('utf8')); walk=json.loads((ROOT/'build/tomsk_t7_city_walk/city-walk-policy.json').read_text('utf8')); lc=json.loads((MAT/'city-landcover-report.json').read_text('utf8'))
    report={'schema_version':1,'mapped_anchors':sum(r['confidence']!='procedural_candidate' for r in outrows),'mapped_by_kind':dict(kinds),'proposed_anchors':sum(r['confidence']=='procedural_candidate' for r in outrows),'proposed_by_kind':dict(collections.Counter(r['kind'] for r in outrows if r['confidence']=='procedural_candidate')),'sectors':len(bysector),'total_anchors':len(outrows),'mapped_need_support_review':dict(reviewed),'excluded':dict(counts),'unresolved_geometry':omitted,'input_sha256':{str(x.relative_to(ROOT)):digest(x) for x in paths+[OUT/'city-landcover.osm.json.gz',OUT/'TomskT7CityLandcover.png',stage,ROOT/'build/tomsk_t5_prep/graph/edges.json.gz',ROOT/'build/tomsk_t5_prep/graph/source-way-tags.json.gz',ROOT/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz',OUT/'TomskT8CitySurfaces.png']},'anchor_sha256':digest(output),'coverage_existing':{'buildings':b,'roads':road['motor_source'],'road_coverage':road['coverage_counts'],'walk':walk['counts']['walk'],'landcover_source_polygons':lc['source_counts'],'landcover_rendered_area_m2':lc['rendered_area_m2']},'policy':'Stable OSM type+id and deterministic grid proposal IDs; no models, no collisions, no automatic route approval. Explicit source provenance and proposed sites separated. No extrapolation onto unknown bare land; proposed tree anchors limited to green polygons; lamps only explicit lit=yes corridors; benches only public footways in mapped parks; clearance checks applied.'}
    (OUT/'city-foundation-report.json').write_text(json.dumps(report,ensure_ascii=False,indent=2,allow_nan=False),encoding='utf8')
    print(json.dumps({k:v for k,v in report.items() if k not in ('input_sha256','coverage_existing','policy','unresolved_geometry')},ensure_ascii=False),flush=True)
if __name__=='__main__':main()




