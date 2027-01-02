"""T13 offline pedestrian corridors. Never edits the game, stage, source graph or T9.
Usage: python -B tools/tomsk_t13_pedestrians.py [--check]
Derived coordinates: OpenStreetMap contributors, ODbL 1.0; see README.
"""
from pathlib import Path
import collections, gzip, hashlib, io, json, math, sys
R=Path(__file__).resolve().parents[1]
for v in ('build/tomsk_py','build/tomsk_t2/py','build/tomsk_t4_prep'):
    sys.path.append(str(R/v))
import numpy as np
import shapely as S
import pipeline as geo

DOC=R/'docs/tomsk-t13-pedestrians'; QA=R/'build/tomsk_t7_city_walk'
G=R/'build/tomsk_t5_prep/graph'; T9=R/'docs/tomsk-t9-urban-fill'
def read(p):return json.load(gzip.open(p,'rt',encoding='utf8') if p.suffix=='.gz' else p.open(encoding='utf8'))
def enc(x):return json.dumps(x,separators=(',',':'),sort_keys=True,allow_nan=False).encode()
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def seeded(i):return (i*1664525+1013904223)&0xffffffff
def cell(q):return math.floor(q[0]/256),math.floor(q[1]/256)
def key(k):return '%d:%d'%k
def obstacles(edges):
    hard=[];pc=collections.Counter()
    for e in edges.values():
        c=e['classification']
        if c['kind']!='walk' and len(e['geometry_xz'])>=2:
            hard.append(S.LineString(e['geometry_xz']).buffer(max(1.75,float(c.get('width_candidate_m') or 0)/2)+1.4));pc['roadway']+=1
    for group in read(R/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz')['tiles'].values():
        for r in group:
            for slab in r[-1]:
                rings=slab[2];p=S.make_valid(S.Polygon(rings[0],rings[1:]))
                if not p.is_empty:hard.append(p.buffer(.65));pc['building_slab']+=1
    for r in read(R/'build/tomsk_t7_pedestrian/extra-building-audit.json')['accepted_records']:
        rings=r.get('rings_xz') or []
        if rings:hard.append(S.make_valid(S.Polygon(rings[0],rings[1:])).buffer(.65));pc['supplement']+=1
    counts=collections.Counter()
    for src,kind in [(R/'docs/tomsk-t3-water.osm.json','water'),(R/'docs/tomsk-t8-city-foundation/city-surface-source.osm.json.gz','parking')]:
        for e in read(src)['elements']:
            t=e.get('tags',{})
            if e['type']=='node':continue
            if kind=='water' and not(t.get('natural')=='water' or 'water' in t or t.get('waterway')=='riverbank' or t.get('landuse')=='reservoir'):continue
            if kind=='parking' and t.get('amenity')!='parking':continue
            g=geo.source_geom(e,counts)
            if g is not None and not g.is_empty:hard.append(S.make_valid(g).buffer(1.5));pc[kind]+=1
    idx=read(T9/'TomskT9Cells.index.json');pp=T9/'TomskT9Cells.pack';assert sha(pp)==idx['pack_sha256']
    xy=[];radius=[]
    with pp.open('rb') as f:
        for k,(o,n,c) in idx['cells'].items():
            f.seek(o);rows=json.loads(gzip.decompress(f.read(n)));assert len(rows)==c
            for r in rows:
                kind=r[1];h=float(r[5])
                if kind=='verge_grass':continue
                rad=(h*.5+.65 if kind.startswith('fence') else max(.6,.32*h)+.6 if kind in ('tree','pine','shrub') else 2.0 if kind=='bench' else 1.2)
                xy.append([r[2],r[4]]);radius.append(rad)
    return S.STRtree(hard),S.STRtree(S.points(np.asarray(xy))),np.asarray(radius),pc

def build():
    edges={e['id']:e for e in read(G/'edges.json.gz')};tags=read(G/'source-way-tags.json.gz');arc={a for a,_,_ in read(G/'foot-arcs.json.gz')}
    npz=QA/'city-walk-probes.npz';man=read(QA/'city-walk-probe-manifest.json');assert sha(npz)==man['probe_npz_sha256']
    for k,p in [('graph_edges',G/'edges.json.gz'),('foot_arcs',G/'foot-arcs.json.gz'),('integrated_building_rows',R/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz')]:
        assert sha(p)==man['source_sha256'][k],k
    support=read(QA/'city-walk-support-report.json')
    assert support['stage']==man['stage']=='patch-district-opt'
    allowed=set(support['strict_walk_ids']);hard,deco,rad,oc=obstacles(edges);maxr=float(rad.max())+.01
    with np.load(npz) as ar:
        ids={int(i):n for n,i in enumerate(ar['edge_ids'])};offs=ar['edge_offsets'];xz=ar['xz'];sd=ar['s_m'];height=ar['t7_skin'];lat=ar['lateral'];bad=ar['wet']|ar['body']|~np.isfinite(height)|~np.isfinite(ar['t7_ground'])
    by=collections.defaultdict(list);placed=collections.defaultdict(list);drops=collections.Counter()
    for i in sorted(allowed,key=lambda i:(seeded(i),i)):
        e=edges[i];c=e['classification'];t=tags.get(str(e['way_id']),{})
        if c['kind']!='walk' or c['highway'] not in ('path','footway','pedestrian') or c['structure']!='at_grade' or {str(i)+'+',str(i)+'-'}-arc or t.get('footway')=='crossing' or 'crossing' in t or t.get('area')=='yes' or t.get('bicycle') in ('designated','official') or t.get('access') in ('permit','destination','delivery','members') or t.get('motor_vehicle') in ('yes','designated') or t.get('vehicle')=='yes':
            drops['source']+=1;continue
        L=e['length_m']
        if L<22: drops['length']+=1;continue
        ii=ids[i];a,b=offs[ii:ii+2]
        if bad[a:b].any():raise ValueError(('invalid strict probe',i))
        ix=np.arange(a,b,3)
        if not (np.all(lat[ix]==0) and len(ix)>=4):raise ValueError(('probe schema',i))
        ok=False
        for frac in (.5,.25,.75):
            mid=float(L)*frac;half=min(24.,L*.35)
            mask=ix[(sd[ix]>=max(3.,mid-half))&(sd[ix]<=min(L-3.,mid+half))]
            if len(mask)<4 or float(sd[mask[-1]]-sd[mask[0]])<13.:continue
            p=xz[mask];y=height[mask];loc=cell(p[len(p)//2])
            if len(by[loc])>=3:continue
            ds=np.linalg.norm(np.diff(p,axis=0),axis=1)
            if (np.max(np.abs(np.diff(y))/np.maximum(ds,1.e-6))>.22 or (ds>2.005).any()):continue
            line=S.LineString(p)
            if line.length<13 or not line.is_simple or np.linalg.norm(p[-1]-p[0])/line.length<.90:continue
            # 3 mm guard in addition to original buffers covers coordinate rounding.
            if len(hard.query(line,predicate='dwithin',distance=.003)):continue
            hits=deco.query(line,predicate='dwithin',distance=maxr)
            if len(hits) and (S.distance(deco.geometries.take(hits),line)<=rad[hits]+.003).any():continue
            if any(line.distance(other)<4.01 for dx in (-1,0,1) for dz in (-1,0,1) for other in placed[(loc[0]+dx,loc[1]+dz)]):continue
            q=np.round(np.c_[p[:,0],y,p[:,1]].astype(float),3)
            # Original sample sampler keeps all way vertices. Remove only sub-mm repeats.
            keep=np.r_[True,np.linalg.norm(np.diff(q[:,[0,2]],axis=0),axis=1)>.001];q=q[keep]
            if len(q)<3:continue
            row={'id':i,'way':e['way_id'],'p':q.tolist(),'source':'T7 strict two-way mapped walk corridor','movement':'synthetic patrol'}
            by[loc].append(row);placed[loc].append(line);ok=True;break
        if not ok:drops['geometry_or_density']+=1
    # Integration review: trim exactly the existing T9 corridors which intersect T11 object safety zones.
    # Do NOT reselect any other candidates; unchanged patrols retain ids and phases.
    import tomsk_t13_pedestrians_t11 as infra
    ft,fi,fc=infra.features();removed={};before=0
    for loc,rows in by.items():
        before+=len(rows);clean=[]
        for row in rows:
            hit=infra.conflicts(row,ft,fi)
            if hit:removed[str(row['id'])]=hit
            else:clean.append(row)
        by[loc]=clean
    ir={'checked_before':before,'removed_corridors':len(removed),'conflicts_after':0,'input_sha256':sha(infra.SRC),'feature_counts':dict(fc),'removed_ids_and_source_objects':removed,'rules':'full centerline dwithin .70 m of all painted crossing faces and conservative model envelopes: sign radius .52, shelter circumradius 2.44 m. T9 light sockets intentionally ignored (no second physical post).'}
    payload=io.BytesIO();directory={};nr=0;distance=0
    for k,rows in sorted(by.items()):
        if not rows:continue
        rows.sort(key=lambda r:r['id']);bb=enc(rows);directory[key(k)]=[payload.tell(),len(bb),len(rows)];payload.write(bb);nr+=len(rows)
        for r in rows:distance+=S.LineString([[x,z] for x,y,z in r['p']]).length
    binary=payload.getvalue();assert nr>100
    ind={'schema':1,'cell_m':256,'cells':directory,'count':nr,'cell_cap':3,'extent_from_owner_midpoint_m':48,'pack_sha256':hashlib.sha256(binary).hexdigest()}
    report={'source':'OSM contributors, ODbL 1.0; T7 district-opt strict support; T8 parking; T9 placements','accepted_corridors':nr,'coverage_cells':len(directory),'linear_m':round(distance,3),'source_edges_screened':len(allowed),'reject_counts':dict(drops),'hard_geometry_tested':dict(oc),'t9_obstacles_tested':len(rad),'samples_sha256':sha(npz),'inputs':support['source_hashes'],'synthetic_geometry':0,'motion_is_synthetic':True,'floor':'previously sampled T7 skin (<=2m), not live collision certification','t9_pack_sha256':sha(T9/'TomskT9Cells.pack')}
    out={'TomskT13People.pack':binary,'TomskT13People.index.json':enc(ind),'T13-report.json':json.dumps(report,indent=2,sort_keys=True).encode()+b'\n'}
    out['T13-T11-clearance.json']=json.dumps(ir,indent=2,sort_keys=True).encode()+b'\n'
    for n,bb in out.items():
        p=DOC/n
        if '--check' in sys.argv:assert p.read_bytes()==bb,n
        else:p.write_bytes(bb)
    print(json.dumps(report,indent=2))
if __name__=='__main__':build()
