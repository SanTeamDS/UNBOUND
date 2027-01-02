"""Source-preserving citywide walk framework, T23. Data only, no gameplay edits."""
from pathlib import Path
from collections import defaultdict,Counter
from functools import lru_cache
import sys,math,json,gzip,zlib,hashlib,struct
import tomsk_t10_streets as a
from tomsk_t10_streets import w,vd,S,STRtree,Point,Polygon,LineString,box,np,js,gz,save
from shapely.ops import linemerge
from scipy.spatial import cKDTree
R=w.ROOT;DOC=R/'docs';OUT=R/'build/tomsk_t23_walk_framework';D=DOC/'tomsk-t23-walk-framework'
RT=R/'build/tomsk_t17_t20_integrated/project/game/world/tomsk';G=R/'build/tomsk_t5_prep/graph';WALK=R/'build/tomsk_t7_city_walk'
ROAD=RT/'TomskT7RoadsDistrictOpt.t5r';TERRAIN=RT/'TomskT7TerrainDistrictOpt.json'
VERIFIED={'supported_walk','supported_crossing','supported_sidewalk'}
CONNECTED=VERIFIED|{'conditional_shared_local'}
FEATURE_TAGS=('highway','footway','crossing','crossing:markings','crossing:signals','crossing:island','barrier','entrance','access','foot','locked','wheelchair','kerb','kerb:height','ramp','ramp:wheelchair','ramp:bicycle','incline','step_count','surface','smoothness','width','service','layer','bridge','tunnel','lit','handrail','tactile_paving','sidewalk','name')
def features(t):return {k:t[k] for k in FEATURE_TAGS if k in t}
def scalar(v):return round(float(v),5) if np.isfinite(v) else None
def flattened(g,typ):
    if g.geom_type==typ:return [g] if not g.is_empty else []
    if g.geom_type in ('MultiLineString','MultiPoint','GeometryCollection','MultiPolygon'):
        return [r for p in g.geoms for r in flattened(p,typ)]
    return []
def coords3(q,h):return [[round(float(x),4),scalar(y),round(float(z),4)] for (x,z),y in zip(q,h)]
def tile(q):
    c=w.cell_coords([q])[0]
    return int(c[1]*40+c[0]) if 0<=c[0]<40 and 0<=c[1]<43 else -1
def touched(ln):
    return [s for s in a.inds(ln) if ln.intersects(a.cellbounds(s))]
def gate_state(t):
    if t.get('foot') in ('no','private') or t.get('access') in ('no','private','customers') or t.get('locked')=='yes':return 'restricted'
    b=t.get('barrier')
    if not b or b in ('kerb','bollard','bus_trap','sump_buster'):return 'no_barrier_or_vehicle_only'
    if t.get('foot') in ('yes','designated','permissive') or t.get('access') in ('yes','designated','permissive'):return 'explicit_passage'
    return 'unknown_passage'
def state_node(n,e,nodes):
    # A mapped gate with unknown/forbidden pedestrian access is represented
    # as a terminal per edge, never a shared graph weld through the barrier.
    tag=nodes[n].get('tags',{})
    return n if gate_state(tag) in ('no_barrier_or_vehicle_only','explicit_passage') else f'closed:{n}:{e}'
def feature_kind(t):
    if t.get('highway')=='crossing' or 'crossing' in t:return 'mapped_crossing'
    if t.get('barrier')=='kerb' or 'kerb' in t:return 'kerb'
    if t.get('barrier'):return 'barrier_gate'
    if t.get('entrance'):return 'entrance'
    if 'ramp' in t or 'ramp:wheelchair' in t:return 'ramp_anchor'
    return None
class UF:
    def __init__(self):self.parents={};self.size={}
    def find(self,a):
        if a not in self.parents:self.parents[a]=a;self.size[a]=1
        while self.parents[a]!=a:self.parents[a]=self.parents[self.parents[a]];a=self.parents[a]
        return a
    def add(self,a,b):
        x,y=self.find(a),self.find(b)
        if x==y:return
        if self.size[x]<self.size[y]:x,y=y,x
        self.parents[y]=x;self.size[x]+=self.size[y]
class Context:
    def __init__(self):
        # The source support audit is reused ONLY when the actual T21 physical inputs match.
        self.manifest=js(WALK/'city-walk-probe-manifest.json');m=self.manifest['source_sha256']
        hashes={'stage_road':ROAD,'stage_terrain':TERRAIN,'base_road':RT/'TomskRoads.t5r','base_elevation':RT/'TomskElevationSmooth.tres','base_boundary':RT/'TomskBoundarySmooth.tres','base_island':RT/'TomskIsland.tres','base_bridge':RT/'TomskBridgeData.tres','base_building':RT/'TomskBuildings.t4b','overlay':RT/'TomskT6GraphOverlay.json','graph_pack':RT/'TomskRoadGraph.t5g','integrated_building_rows':DOC/'tomsk-t6/buildings-t6-integrated.odbl.json.gz','extra_audit':R/'build/tomsk_t7_pedestrian/extra-building-audit.json','graph_edges':G/'edges.json.gz','foot_arcs':G/'foot-arcs.json.gz','policy':WALK/'city-walk-policy.json'}
        self.source_hashes={}
        for k,p in hashes.items():
            hv=w.sha(p);assert hv==m[k],(k,hv,m[k]);self.source_hashes[k]=hv
        self.source_hashes['probe_npz']=w.sha(WALK/'city-walk-probes.npz');assert self.source_hashes['probe_npz']==self.manifest['probe_npz_sha256']
        self.s=w.Surfaces(use_t5_bridge=True);self.rp=w.RoadPack(ROAD);self.patches={int(k):w.MeshHeightIndex(vd.decode(v)) for k,v in js(TERRAIN).items()}
        self.edges={e['id']:e for e in gz(G/'edges.json.gz')};self.nodes=gz(G/'nodes.json.gz');self.tags=gz(G/'source-way-tags.json.gz');self.arcs=gz(G/'foot-arcs.json.gz');self.arc_dir=defaultdict(set)
        for arc,u,v in self.arcs:self.arc_dir[int(arc[:-1])].add(arc[-1])
        self.rr={r['edge']:r for r in gz(WALK/'city-walk-edge-report.json.gz')}
        self.policy={int(k):v for k,v in gz(WALK/'city-walk-policy-edges.json.gz').items()}
        src=gz(DOC/'tomsk-t18-yards/yard-observations.osm.json.gz')
        for path in [DOC/'tomsk-t18-yards/yard-observations.osm.json.gz',DOC/'tomsk-t18-yards/yard-evidence.odbl.json.gz',RT/'TomskT10Streets.pack',RT/'TomskT15Geometry.pack',RT/'TomskT18Yards.pack',DOC/'tomsk-t15-visual/T15-paint-evidence.json.gz']:
            self.source_hashes[path.name]=w.sha(path)
        sys.path.insert(0,str(R/'build/tomsk_t4_prep'));import pipeline as proj
        self.proj=proj
        bars=[];refs=[];gate={};self.features={}
        for id,n in self.nodes.items():
            t=n.get('tags',{});k=feature_kind(t)
            if k:self.features[id]={'id':id,'source':'OSM graph node','kind':k,'xz':n['xz'],'tags':features(t),'access_state':gate_state(t)}
        for e in src['elements']:
            t=e.get('tags',{});kind=feature_kind(t)
            if e['type']=='node' and kind and (t.get('barrier') or t.get('entrance')):
                id='n'+str(e['id']);xz=proj.loc(e['lon'],e['lat']);xy=[float(xz[0]),float(xz[1])]
                if id in self.features:
                    existing=self.features[id]
                    if math.dist(xy,existing['xz'])>.1:existing['source_position_mismatch']=True
                    existing['additional_source']='T18 OSM observation';existing['t18_tags']=features(t)
                else:self.features[id]={'id':id,'source':'T18 OSM observation node','kind':kind,'xz':xy,'tags':features(t),'access_state':gate_state(t)}
            if e['type']!='way' or t.get('barrier') not in ('wall','fence','hedge','retaining_wall') or len(e.get('geometry',[]))<2:continue
            ln=LineString(proj.coords(e['geometry']))
            if not ln.is_empty and ln.length>.01:
                bars.append(ln);refs.append((e['id'],set(e.get('nodes',[])),t.get('barrier')))
        # T11's rendered zebra/anchor provenance is independent of route permission.
        self.t11={r['id'].removeprefix('osm:'):r for r in gz(DOC/'tomsk-t11-infrastructure/T11-evidence.json.gz') if r['kind']=='crossing'}
        self.source_hashes['T11-evidence.json.gz']=w.sha(DOC/'tomsk-t11-infrastructure/T11-evidence.json.gz')
        for n,r in self.t11.items():
            f=self.features.setdefault(n,{'id':n,'source':'T11 OSM crossing','kind':'mapped_crossing','xz':r['source_xz'],'tags':r['evidence'],'access_state':'not_applicable'})
            f['t11_crossing']={k:r[k] for k in ('status','edge_id','way_id','width_m','width_source','type','placement') if k in r}
        # Reconcile a T18 gate only when the OSM node ID and coordinates match.
        # Contradictory access tags stay review; no upgrade of archived support gate automatically.
        for n,f in self.features.items():
            if 't18_tags' not in f or f.get('source_position_mismatch'):continue
            if gate_state(f['t18_tags'])=='restricted' or gate_state(f['tags'])=='restricted':f['access_state']='restricted'
            elif gate_state(f['t18_tags'])=='explicit_passage' or gate_state(f['tags'])=='explicit_passage':f['access_state']='explicit_passage'
        self.bars=STRtree(bars);self.bar_refs=refs
        # Protected major road centerlines for repair candidates. Proximity never implies crossing permission.
        ml=[];mref=[]
        for e in self.edges.values():
            c=e['classification']
            if c['kind']=='motor' and c['structure']=='at_grade' and (c['highway'] in ('motorway','motorway_link','trunk','trunk_link','primary','primary_link','secondary','secondary_link','tertiary','tertiary_link') or int(c.get('lanes_osm') or 0)>=3):
                ml.append(LineString(e['geometry_xz']));mref.append(e['id'])
        self.major=STRtree(ml);self.major_refs=mref
        B=[]
        for rr in gz(DOC/'tomsk-t6/buildings-t6-integrated.odbl.json.gz')['tiles'].values():
            for r in rr:
                for sl in r[-1]:
                    g=S.make_valid(Polygon(sl[2][0],sl[2][1:]));B.append(g)
        self.buildings=STRtree(B)
    def ground(self,q):
        q=np.array(q,float).reshape(-1,2);v=self.s.sample(q);g=v['solid_y'].copy();ids=w.cell_ids(w.cell_coords(q))
        for s in np.unique(ids):
            if s in self.patches:g[ids==s]=self.patches[s].query(q[ids==s],tolerance=1e-5)
        return g,v['wet']|v['ocean']|np.isfinite(v['water_y'])
    def barriers(self,ln,e=None):
        # No side matching from approximate coordinates. Opening allowed only
        # when source ways share the exact OSM gate node and access is explicit.
        results=[]
        for i in self.bars.query(ln,predicate='intersects'):
            bar=self.bars.geometries[i];eid,nodes,kind=self.bar_refs[i];inter=ln.intersection(bar)
            if inter.is_empty:continue
            # Endpoint touch of an enclosure is a terminal review rather than
            # automatic blockage of the entire edge. Preserve approach segment.
            points=flattened(inter,'Point')
            overlap=inter.length>.05
            for hit in points:
                if not overlap and min(hit.distance(Point(ln.coords[0])),hit.distance(Point(ln.coords[-1])))<.035:
                    if e:
                        near=[n for n in (e['u'],e['v']) if Point(self.nodes[n]['xz']).distance(hit)<.035]
                        if any(self.nodes[n].get('osm_node') in nodes and gate_state(self.nodes[n]['tags'])=='explicit_passage' for n in near):continue
                        if any(self.nodes[n]['tags'].get('barrier') and gate_state(self.nodes[n]['tags'])!='explicit_passage' for n in near):continue
                    results.append((eid,kind,'terminal_unverified'));continue
                results.append((eid,kind,'unshared_crossing'))
            if overlap:results.append((eid,kind,'collinear_overlap'))
        return sorted(set(results))
    def sample_line(self,ln,step=1.):
        n=max(1,int(math.ceil(ln.length/step)));q=np.array([ln.interpolate(x).coords[0] for x in np.linspace(0,ln.length,n+1)])
        h,wet=self.ground(q)
        valid=bool(np.isfinite(h).all() and not wet.any() and not len(self.buildings.query(ln,predicate='intersects')))
        grade=math.degrees(math.atan(float(np.max(abs(np.diff(h))/np.maximum(np.linalg.norm(np.diff(q,axis=0),axis=1),1e-6))))) if np.isfinite(h).all() else None
        return q,h,valid,grade
def base_rows(c):
    F=np.load(WALK/'city-walk-probes.npz');ids=F['edge_ids'];offs=F['edge_offsets'];xz=F['xz'];y=F['t7_ground'];lat=F['lateral'];skin=F['t7_skin'];wet=F['wet'];body=F['body']
    # Preserve source graph IDs, directions and exact archived probe paths.
    out=[];counts=Counter();review=Counter()
    for k,i in enumerate(ids):
        i=int(i);e=c.edges[i];r=c.rr[i];tag=c.tags.get(str(e['way_id']),{});cla=e['classification'];aa,bb=offs[k:k+2];m=lat[aa:bb]==0;q=xz[aa:bb][m];h=y[aa:bb][m]
        if len(q)<2:continue
        ln=LineString(q);u=e['u'];v=e['v']
        kind='shared_local' if cla['kind']=='motor' else 'stairs' if cla['highway']=='steps' else 'crossing' if tag.get('footway')=='crossing' or tag.get('highway')=='crossing' else 'path'
        if kind=='shared_local' and tag.get('service')=='driveway':kind='driveway'
        reasons=list(r['policy_reasons']);bar=[]
        if kind=='stairs':reasons.append('vertical_rise_unsurveyed')
        if not r['physical_probe_pass']:reasons.append('terrain_or_body_probe_conflict')
        if not r['offline_route_candidate'] and r['physical_probe_pass'] and r['policy_strict']:reasons.append('visual_skin_or_width_review')
        # Preserve positive sampled ground evidence; do not promote unknown T7 gaps.
        # T18 mapped fences/hedges/walls are semantic review even if physical terrain is unchanged.
        if r['offline_route_candidate']:
            bar=c.barriers(ln,e)
            if bar:reasons.append('T18_mapped_enclosure_contact_review')
        if kind=='stairs' or cla['structure']!='at_grade':state='review_vertical'
        elif reasons:state='review'
        elif kind in ('shared_local','driveway'):state='conditional_shared_local'
        elif kind=='crossing':state='supported_crossing'
        else:state='supported_walk'
        def endpoint(n):
            x=c.features.get(n)
            if x and x.get('kind')=='barrier_gate' and (x.get('access_state') in ('unknown_passage','restricted') or x.get('source_position_mismatch')):return f'closed:{n}:{i}'
            if x and x.get('access_state')=='explicit_passage':return n
            return state_node(n,i,c.nodes)
        u1=endpoint(u);v1=endpoint(v)
        row={'id':f'e:{i}','source_edge':i,'way':e['way_id'],'kind':kind,'state':state,'u':u1,'v':v1,'source_u':u,'source_v':v,
             'dirs':''.join(sorted(c.arc_dir[i])),'width_m':cla['width_candidate_m'],'width_basis':cla['width_source'],'surface':tag.get('surface','unknown'),'access':tag.get('access','not_tagged'),'foot':tag.get('foot','not_tagged'),'structure':cla['structure'],'tags':features(tag),'coords':coords3(q,h),'length_m':r['length_m'],'grade_max_deg':r['longitudinal_max_deg'],'cross_grade_max_deg':r['lateral_max_deg'],'elevation_basis':'T7 actual triangle-plane center probes; proxy only for withheld structures','confidence':'mapped source + T7 sampled support and skin' if state in CONNECTED else 'mapped geometry; not validated for through routing','reasons':sorted(set(reasons)),'barriers':[list(z) for z in bar],'owner':r['owner'],'tiles':touched(ln)}
        if not row['tiles']:row['tiles']=[r['owner']]
        counts[state]+=1;review.update(row['reasons']);out.append(row)
        if k%12000==0:print('mapped source',k,'/',len(ids),flush=True)
    return out,counts,review
def read_layer(stem,layer):
    d=js(RT/(stem+'.index.json'));b=(RT/(stem+'.pack')).read_bytes();out={}
    for s,dd in d['sectors'].items():
        if str(layer) not in dd:continue
        off,n,nt=dd[str(layer)];v=np.frombuffer(zlib.decompress(b[off:off+n]),'<f4').reshape(nt,3,3).astype(float);v[:,:,[0,2]]+=w.ORIGIN+500*np.array([int(s)%40,int(s)//40]);out[int(s)]=v
    return out
def by_ranges(ranges,data,layer):
    return [S.polygons(data[sec][start:start+count][:,:,[0,2]]) for sec,g,start,count in ranges if g==layer and sec in data]
def sidewalks(c):
    old=js(DOC/'tomsk-t10-streets/streets-audit.json');new=js(DOC/'tomsk-t15-geometry/geometry-report.json')
    oldtri=read_layer('TomskT10Streets',2);newtri=read_layer('TomskT15Geometry',1)
    groups=defaultdict(list);add=defaultdict(list)
    for r in old['rows']:
        if r.get('side') and r.get('triangles',0)>0:
            e=c.edges[r['edge']];groups[(r['way'],r['side'])].append((e,r))
    for r in new['rows']:
        if r.get('kind')=='same_way_sidewalk_join' and r.get('triangles',0)>0:
            add[(r['ways'][0],r['side'])].extend(by_ranges(r['ranges'],newtri,1))
    out=[];stats=Counter()
    for (way,side),rr in groups.items():
        rr.sort(key=lambda x:x[0]['source_indices'][0]);chains=[]
        for e,r in rr:
            if chains and chains[-1][-1][0]['v']==e['u'] and chains[-1][-1][0]['source_indices'][1]==e['source_indices'][0] and chains[-1][-1][0]['classification']['width_candidate_m']==e['classification']['width_candidate_m'] and chains[-1][-1][1]['visual_width_m']==r['visual_width_m']:chains[-1].append((e,r))
            else:chains.append([(e,r)])
        for chain in chains:
            pp=[];line=[];eids=[]
            for e,r in chain:
                line.extend(e['geometry_xz'] if not line else e['geometry_xz'][1:]);eids.append(e['id']);pp.extend(by_ranges(r.get('sector_mesh_ranges',[]),oldtri,2))
            pp.extend(add.get((way,side),[]))
            if not pp:continue
            poly=S.union_all(np.concatenate(pp))
            base=LineString(line);width=chain[0][1]['visual_width_m'];off=chain[0][0]['classification']['width_candidate_m']/2+.08+.14+width/2
            offset=base.offset_curve(off if side=='right' else -off,quad_segs=5,join_style='mitre',mitre_limit=2)
            # Tiny 1.5mm tolerance only for packed f32 seam. No distance-based welding.
            center=offset.intersection(poly.buffer(.0015))
            safe=center.intersection(poly.buffer(-.30+.0015,quad_segs=5))
            # Split at actual width pinch points instead of rejecting an entire long sidewalk.
            narrow=center.difference(safe.buffer(.0015))
            segments=[]
            for geom,wide in [(safe,True),(narrow,False)]:
                pieces=flattened(geom,'LineString')
                pieces=flattened(linemerge(pieces),'LineString') if len(pieces)>1 else pieces
                segments.extend((v,wide) for v in pieces)
            segments.sort(key=lambda v:base.project(v[0].interpolate(.5,normalized=True)))
            for pn,(ln,wide) in enumerate(segments):
                if ln.length<.6:stats['short_fragment']+=1;continue
                q,h,valid,grade=c.sample_line(ln)
                bar=c.barriers(ln);reason=[]
                if not valid or grade is None or grade>40:reason.append('physical_clearance_or_grade_review')
                if bar:reason.append('T18_mapped_enclosure_contact_review')
                # Pedestrian center width estimate: require both shoulders .30m
                # inside actual sidewalk skin, not merely a line of sight toward ground.
                tang=np.gradient(q,axis=0);n=np.linalg.norm(tang,axis=1);n[n<1e-7]=1;tang/=n[:,None]
                normals=np.c_[-tang[:,1],tang[:,0]]
                shoulders=np.r_[q+normals*.30,q-normals*.30]
                # Check interiors (exact clipped end could be oblique cap).
                center_ok=bool(S.intersects_xy(poly.buffer(.0015),q[:,0],q[:,1]).all())
                side_ok=bool(S.intersects_xy(poly.buffer(.005),shoulders[:,0],shoulders[:,1]).reshape(2,-1)[:,1:-1].all())
                if not wide or not center_ok or not side_ok:reason.append('sidewalk_skin_width_review')
                state='supported_sidewalk' if not reason else 'review';first=chain[0][0]['id'];key=f'sw:{way}:{side}:{first}:{pn}'
                # Endpoints are not welded to motor centerline or other way.
                tiles=touched(ln);own=tile(ln.interpolate(.5,normalized=True).coords[0])
                t=c.tags.get(str(way),{})
                row={'id':key,'source_edges':eids,'way':way,'kind':'sidewalk','state':state,'u':key+':a','v':key+':b','dirs':'+-','width_m':width,'width_basis':'T10 mapped-side estimated' if chain[0][1].get('visual_width_is_estimated') else 'T10 source width tag','surface':t.get('sidewalk:surface','unknown'),'access':t.get('access','not_tagged'),'foot':t.get('foot','not_tagged'),'structure':'at_grade','tags':features(t)|{'side':side},'coords':coords3(q,h),'length_m':round(ln.length,5),'grade_max_deg':round(grade,5) if grade is not None else None,'cross_grade_max_deg':None,'elevation_basis':'current physical T7 triangle support under actual T10/T15 skin','confidence':'source side + actual rendered sidewalk and ground' if not reason else 'mapped sidewalk fragment; routing held','reasons':reason,'barriers':[list(z) for z in bar],'owner':own,'tiles':tiles,'t15_same_way_geometry_considered':True}
                out.append(row);stats[state]+=1
    return out,stats
def topology(rows):
    a=UF();b=UF();nodepos={};incident=defaultdict(list)
    for r in rows:
        if r['state'] not in CONNECTED:continue
        assert r['coords'][0][1] is not None and r['coords'][-1][1] is not None
        if r['state'] in VERIFIED:a.add(r['u'],r['v'])
        b.add(r['u'],r['v'])
        for n,q in [(r['u'],r['coords'][0]),(r['v'],r['coords'][-1])]:
            if n in nodepos:assert math.hypot(q[0]-nodepos[n][0],q[2]-nodepos[n][2])<.025,(n,q,nodepos[n])
            else:nodepos[n]=q
            incident[n].append(r)
    def info(uf,allowed,label):
        gs=defaultdict(list)
        for r in rows:
            if r['state'] in allowed:gs[uf.find(r['u'])].append(r)
        # Component identifiers use stable lexicographic min original endpoint.
        records=[]
        for v in gs.values():
            ids=sorted({n for r in v for n in (r['u'],r['v'])});name=ids[0];L=sum(r['length_m'] for r in v)
            for r in v:r['component_'+label]=name
            records.append(dict(id=name,nodes=len(ids),edges=len(v),length_m=round(L,3),tiles=len({s for r in v for s in r['tiles']})))
        records.sort(key=lambda x:-x['length_m']);return dict(components=len(records),nodes=sum(r['nodes'] for r in records),edges=sum(r['edges'] for r in records),length_m=round(sum(r['length_m'] for r in records),3),largest=records[:25],components_lt100m=sum(r['length_m']<100 for r in records),components_gt1km=sum(r['length_m']>=1000 for r in records))
    return a,b,nodepos,incident,info(a,VERIFIED,'walk'),info(b,CONNECTED,'conditional')
def proposals(c,a,b,nodepos,incident):
    # Distinct exact source nodes or separate sidewalk components within 1.5m.
    # These are explicit review proposals: no graph arc added here.
    nodes=sorted(nodepos);arr=np.array([[nodepos[n][0],nodepos[n][2]] for n in nodes]);tree=cKDTree(arr);pairs=tree.query_pairs(1.5,output_type='ndarray')
    rows=[];stats=Counter()
    for i,j in pairs:
        u,v=nodes[i],nodes[j]
        conditional_alternative=b.find(u)==b.find(v)
        both_strict=u in a.parents and v in a.parents
        if conditional_alternative and (not both_strict or a.find(u)==a.find(v)):continue
        if u.startswith('closed:') or v.startswith('closed:'):stats['gate_terminal_not_joined']+=1;continue
        if not any(r['state'] in VERIFIED for r in incident[u]+incident[v]):continue
        p,q=arr[i],arr[j];d=float(np.linalg.norm(p-q));ln=LineString([p,q])
        reasons=[]
        if any(n in c.features and c.features[n]['access_state'] not in ('explicit_passage','no_barrier_or_vehicle_only') for n in (u,v)):reasons.append('unknown_gate_access')
        h0,h1=nodepos[u][1],nodepos[v][1]
        if abs(h0-h1)>.25:reasons.append('vertical_difference_gt25cm')
        if d<.015:reasons.append('distinct_source_ids_with_coincident_xy')
        if d>.001:
            bar=c.barriers(ln)
            if bar:reasons.append('mapped_barrier_intersection')
            if len(c.major.query(ln,predicate='intersects')):reasons.append('major_road_crossing_without_source_node')
            qq,yy,valid,grade=c.sample_line(ln,.25)
            if not valid:reasons.append('ground_water_building_review')
            if grade is None or grade>15:reasons.append('grade_review')
        else:qq=np.array([p,q]);yy=np.array([h0,h1])
        if not reasons:reasons.append('source_connection_not_explicit')
        stats.update(set(reasons));k='gap:'+hashlib.sha256((u+'|'+v).encode()).hexdigest()[:16]
        rows.append(dict(id=k,u=u,v=v,coords=coords3(qq,yy),gap_m=round(d,5),height_delta_m=round(abs(h0-h1),5),state='calculated_review_only',reasons=reasons,authorized=False,conditional_alternative=conditional_alternative,owner=tile((p+q)/2),endpoint_edges=[[r['id'] for r in incident[u]],[r['id'] for r in incident[v]]],confidence='proximity + sampled floor only, not a graph relation'))
    rows.sort(key=lambda r:(r.get('conditional_alternative',False),len(r['reasons'])>1,r['gap_m'],r['id']))
    return rows,stats
def explicit_connection_reviews(c,rows,feats):
    # T11 rendered crossing marking and T18 explicitly open mapped gate are
    # source anchors, but a marking/gate alone is not a validated route.
    # Record feasible nearby sidewalk/footway endpoints as review-only layouts.
    verified=[r for r in rows if r['state'] in VERIFIED]
    geos=[LineString([(p[0],p[2]) for p in r['coords']]) for r in verified];tree=STRtree(geos)
    out=[];counts=Counter()
    for f in feats:
        mark=f.get('t11_crossing',{})
        if mark.get('status')=='render' and f.get('graph_connection')!='two_supported_source_walk_arms_opposite_road_sides':
            e=c.edges.get(mark.get('edge_id'))
            if not e:continue
            p=Point(f['xz']);ln=LineString(e['geometry_xz']);d=ln.project(p);a1=np.array(ln.interpolate(max(0.,d-1.)).coords[0]);b1=np.array(ln.interpolate(min(ln.length,d+1.)).coords[0]);tan=b1-a1;norm=np.linalg.norm(tan)
            if norm<1e-6:continue
            tan/=norm;rad=min(15.,float(mark.get('width_m',6))/2+5.);sides={}
            for i in tree.query(p,predicate='dwithin',distance=rad):
                line=geos[i];q=line.interpolate(line.project(p));direction=np.array(q.coords[0])-np.array(f['xz']);side=float(w.cross(tan,direction));dist=np.linalg.norm(direction)
                if abs(side)<.5 or dist<.5:continue
                k=1 if side>0 else -1
                val=(float(dist),verified[i]['id'],q.coords[0])
                if k not in sides or val[0]<sides[k][0]:sides[k]=val
            if len(sides)!=2 or sides[-1][1]==sides[1][1]:
                counts['crossing_no_two_side_walk_candidates']+=1;continue
            points=[sides[-1][2],f['xz'],sides[1][2]];candidate=LineString(points);qq,yy,valid,grade=c.sample_line(candidate,.4)
            bar=c.barriers(candidate);reasons=['exact_pedestrian_join_and_road_access_unverified']
            if bar:reasons.append('mapped_barrier_intersection')
            if not valid:reasons.append('ground_water_building_review')
            if grade is None or grade>15:reasons.append('grade_review')
            f['crossing_layout_review']=f"cross-review:{f['id']}"
            out.append({'id':f["crossing_layout_review"],'u':sides[-1][1],'v':sides[1][1],'coords':coords3(qq,yy),'gap_m':round(candidate.length,5),'state':'calculated_review_only','reasons':reasons,'authorized':False,'owner':f['owner'],'confidence':'T11 mapped zebra; candidate path endpoints, not graph arc','source_anchor':f['id'],'kind':'crossing_layout_review'})
            counts['crossing_two_side_candidates']+=1
        if f['kind']=='barrier_gate' and f['access_state']=='explicit_passage' and f.get('graph_connection')!='source_gate_explicit_access_with_two_support_arms':
            p=Point(f['xz']);ii=tree.query(p,predicate='dwithin',distance=2.5)
            if not len(ii):counts['explicit_gate_no_near_supported_path']+=1;continue
            i=min(ii,key=lambda k:p.distance(geos[k]));v=verified[i];q=geos[i].interpolate(geos[i].project(p));d=p.distance(q)
            if d<.015:counts['explicit_gate_on_existing_path_no_new_arc']+=1;continue
            candidate=LineString([p,q]);qq,yy,valid,grade=c.sample_line(candidate,.25)
            reasons=['exact_pedestrian_join_to_gate_unverified']
            if c.barriers(candidate):reasons.append('mapped_enclosure_contact_review')
            if not valid:reasons.append('ground_water_building_review')
            if grade is None or grade>15:reasons.append('grade_review')
            f['gate_layout_review']=f'gate-review:{f["id"]}'
            out.append({'id':f['gate_layout_review'],'u':f['id'],'v':v['id'],'coords':coords3(qq,yy),'gap_m':round(candidate.length,5),'state':'calculated_review_only','reasons':reasons,'authorized':False,'owner':f['owner'],'confidence':'explicit source gate; nearby mapped walk access candidate only','source_anchor':f['id'],'kind':'gate_layout_review'})
            counts['gate_approach_candidates']+=1
    return out,counts
def pack(rows,feat,props):
    sectors=defaultdict(lambda:{'edges':[],'features':[],'proposals':[]});refs=defaultdict(set)
    for r in rows:
        s=r['owner']
        if not 0<=s<1720:s=next(iter(r['tiles']))
        r['owner']=s;sectors[s]['edges'].append(r)
        for t in r['tiles']:refs[t].add(s)
    for f in feat:
        if 0<=f['owner']<1720:sectors[f['owner']]['features'].append(f)
    for p in props:
        if 0<=p['owner']<1720:sectors[p['owner']]['proposals'].append(p)
    index={'schema':1,'coordinates':'world X east,Y relative EGM2008 minus 60,Z south; m','origin':w.ORIGIN.tolist(),'sector_m':500,'sectors':{},'refs':{str(k):sorted(v) for k,v in refs.items()},'states':sorted({r['state'] for r in rows}),'verified_states':sorted(VERIFIED),'conditional_states':['conditional_shared_local'],'source_license':'© OpenStreetMap contributors ODbL 1.0; generated game data; no route authorization'}
    with (OUT/'TomskT23Walk.pack').open('wb') as f:
        f.write(b'T23W\x01\x00\x00\x00')
        for sec,v in sorted(sectors.items()):
            v['sector']=sec
            raw=json.dumps(v,ensure_ascii=False,separators=(',',':'),allow_nan=False).encode();buf=gzip.compress(raw,compresslevel=7,mtime=0)
            index['sectors'][str(sec)]=[f.tell(),len(buf),len(raw),len(v['edges']),len(v['features']),len(v['proposals'])]
            f.write(buf)
    save(OUT/'TomskT23Walk.index.json',index)
    return index
def main():
    OUT.mkdir(exist_ok=True,parents=True);c=Context();rows,counts,review=base_rows(c);ss,side_stats=sidewalks(c);rows+=ss
    print('states',dict(counts),'sidewalk',dict(side_stats),flush=True)
    a0,b0,nodepos,incident,verified,conditional=topology(rows)
    print('components',verified['components'],conditional['components'],flush=True)
    props,pc=proposals(c,a0,b0,nodepos,incident)
    print('gap proposals',len(props),dict(pc),flush=True)
    feats=[]
    for f in c.features.values():
        f['owner']=tile(f['xz']);feats.append(f)
    # Batch elevations for source anchors; height remains terrain proxy,
    # never stairs/ramp riser or verified gate opening.
    q=np.array([f['xz'] for f in feats]);g,wet=c.ground(q)
    for f,h,ww in zip(feats,g,wet):
        f['xyz']=[round(f['xz'][0],5),scalar(h),round(f['xz'][1],5)];f['wet_or_floor_missing']=bool(ww or not np.isfinite(h));f['access_state']=f['access_state'];f['source_review_only']=True
        f['adjacent_source_edges']=[r['id'] for r in incident.get(f['id'],[])]
        adjacent=incident.get(f['id'],[])
        walks=[r for r in adjacent if r['state'] in VERIFIED]
        if f['kind']=='barrier_gate':
            f['graph_connection']='source_gate_explicit_access_with_two_support_arms' if f['access_state']=='explicit_passage' and len(adjacent)>=2 else 'source_gate_approach_only_or_unknown'
        if 't11_crossing' in f:
            src=c.t11[f['id']];r0=c.edges.get(src.get('edge_id'));side_signs=[]
            if r0:
                ln=LineString(r0['geometry_xz']);p=Point(f['xz']);dist=ln.project(p);a1=np.array(ln.interpolate(max(0.,dist-1.)).coords[0]);b1=np.array(ln.interpolate(min(ln.length,dist+1.)).coords[0]);tangent=b1-a1;tangent/=max(1e-8,np.linalg.norm(tangent))
                for rr in walks:
                    pts=rr['coords'] if rr['u']==f['id'] else rr['coords'][::-1]
                    other=np.array([pts[min(2,len(pts)-1)][0],pts[min(2,len(pts)-1)][2]])-np.array(f['xz'])
                    cross=float(w.cross(tangent,other))/max(np.linalg.norm(other),1e-8)
                    if abs(cross)>.2:side_signs.append(1 if cross>0 else -1)
            f['graph_connection']='two_supported_source_walk_arms_opposite_road_sides' if set(side_signs)=={-1,1} else 'mapped_crossing_anchor_without_two_verified_arms'
            f['adjacent_walk_edges']=[r['id'] for r in walks]
            f['opposite_side_evidence']=side_signs
    extra_props,layout_stats=explicit_connection_reviews(c,rows,feats)
    props+=extra_props
    print('T11/T18 layout proposals',dict(layout_stats),flush=True)
    index=pack(rows,feats,props)
    verified_tiles={s for r in rows if r['state'] in VERIFIED for s in r['tiles']}
    cond_tiles={s for r in rows if r['state'] in CONNECTED for s in r['tiles']}
    city_km2=c.s.city.area/1e6
    cov=lambda x:round(sum(c.s.city.intersection(a.cellbounds(s)).area for s in x)/1e6,3)
    nominal=sum(r['width_m']*r['length_m'] for r in rows if r['state'] in VERIFIED and r['kind']!='crossing')
    report={'source_hashes':c.source_hashes,'pack_hash':w.sha(OUT/'TomskT23Walk.pack'),'index_hash':w.sha(OUT/'TomskT23Walk.index.json'),'pack_bytes':(OUT/'TomskT23Walk.pack').stat().st_size,
      'rows':len(rows),'states':dict(Counter(r['state'] for r in rows)),'kind_state':{'|'.join(k):int(v) for k,v in Counter((r['kind'],r['state']) for r in rows).items()},'feature_counts':dict(Counter(f['kind'] for f in feats)),'feature_access':dict(Counter(f['access_state'] for f in feats)),'feature_graph_connection':dict(Counter(f.get('graph_connection') for f in feats if 'graph_connection' in f)),'T11_rendered_crossings':sum(f.get('t11_crossing',{}).get('status')=='render' for f in feats),'T11_anchor_only_crossings':sum(f.get('t11_crossing',{}).get('status')=='anchor_only' for f in feats),
      'review_reasons':dict(review),'sidewalk_counts':dict(side_stats),'strict_topology':verified,'conditional_topology':conditional,'city_area_km2':round(city_km2,3),'verified_covered_cells':len(verified_tiles),'verified_cell_area_km2':cov(verified_tiles),'conditional_covered_cells':len(cond_tiles),'conditional_cell_area_km2':cov(cond_tiles),'nominal_verified_walk_width_times_length_km2':round(nominal/1e6,4),'area_qualifier':'city area lying in sectors intersected by routes, not pavement area; nominal width*length double counts overlaps and uses source estimates',
      'gap_proposals':len(props),'endpoint_gap_proposals':len(props)-len(extra_props),'explicit_layout_proposals':len(extra_props),'layout_counts':dict(layout_stats),'gap_reasons':dict(pc),'gap_examples':props[:30],'geometry_additions':0,'routes_authorized':False,'confidence':'verified source connectivity plus sampled floor/skin on immutable T21 inputs; conditional shared local separate; no claim surveyed/current access or continuous Jolt navigation certification'}
    save(OUT/'framework-report.json',report)
    save(OUT/'feature-review.json',feats)
    save(OUT/'repair-proposals.json',props)
    # Coverage SVG/PNG generated from exact source coords; no invented paths.
    from PIL import Image,ImageDraw,ImageFont
    W,H=1800,1900;scale=min((W-100)/19827.137455,(H-160)/21293.931121);o=w.ORIGIN
    def pixel(q):return (50+(q[0]-o[0])*scale,70+(q[1]-o[1])*scale)
    im=Image.new('RGB',(W,H),'#f4f3ef');draw=ImageDraw.Draw(im)
    ring=[pixel(q) for q in c.s.city.exterior.coords];draw.polygon(ring,fill='#dce2db',outline='#80938a')
    # Draw conditional under verified; held source in red; computed gaps as tiny amber point.
    for state,color,ww in [('conditional_shared_local','#acbac1',1),('review','#c49890',1),('review_vertical','#d48a63',2),('supported_walk','#30866c',1),('supported_crossing','#1d4c73',2),('supported_sidewalk','#2357a2',2)]:
        for r in rows:
            if r['state']==state:draw.line([pixel((p[0],p[2])) for p in r['coords']],fill=color,width=ww)
    for p in props:
        q=p['coords'][0];x,y=pixel((q[0],q[2]));draw.ellipse((x-1,y-1,x+1,y+1),fill='#d88e37')
    font=ImageFont.truetype('arial.ttf',30);small=ImageFont.truetype('arial.ttf',21)
    draw.text((50,17),'T23   Томск / пешеходный каркас',font=font,fill='#263c42')
    texts=[('Источник + проверенная выборка опоры','#30866c'),('Тротуар / подтверждённый переход','#2357a2'),('Условно по локальной дороге','#acbac1'),('Требуется проверка / лестницы','#c49890'),('Предложение разрыва (не проход)','#d88e37')]
    for j,(label,col) in enumerate(texts):
        x=60+(j%2)*850;y=H-105+(j//2)*32;draw.line((x,y+10,x+35,y+10),fill=col,width=5);draw.text((x+44,y),label,font=small,fill='#263c42')
    im.save(OUT/'walk-coverage.png')
    print({k:v for k,v in report.items() if k not in ('source_hashes','strict_topology','conditional_topology','gap_examples','kind_state')},flush=True)
if __name__=='__main__':main()

