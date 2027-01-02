"""Source-connected, visual-only Tomsk T15 junction fillets and sidewalk seams.
MIT BeamNG.Earth pin 8c09ea1d64a49fd1f9ee9e0eda95ba7edce76d9b reference.
No edits to graph, terrain, roads, earlier layers. No speculative joins.
"""
from pathlib import Path
from collections import Counter,defaultdict
from functools import lru_cache
import sys,json,math,gzip,zlib,hashlib,struct
import tomsk_t10_streets as a
from tomsk_t10_streets import w,vd,S,STRtree,Point,Polygon,LineString,box,np,js,gz,save
from shapely.ops import substring
ROOT=w.ROOT;OUT=ROOT/'build/tomsk_t15_geometry';PRE=ROOT/'build/tomsk_t5_prep';R=PRE/'graph'; DOC=ROOT/'docs'
PROJECT=ROOT/'build/tomsk_t10_t13_integrated/project';RT=PROJECT/'game/world/tomsk'
ROAD=RT/'TomskT7RoadsDistrictOpt.t5r';TERRAIN=RT/'TomskT7TerrainDistrictOpt.json'
LABELS=['road_fillet','sidewalk','curb'];LIFT=[.018,.026,.045]
def robust(shape):
    return shape if shape.is_valid else S.make_valid(shape)
def parts(g):
    return [v for v in S.get_parts(g) if v.geom_type=='Polygon' and v.area>.00001]
def qtree(geos):
    return STRtree([v for v in geos if not v.is_empty and v.area>1e-10])
def near(tree,p,rad=0):
    return tree.query(p,predicate='dwithin',distance=rad) if rad else tree.query(p,predicate='intersects')
def clip(tree,g,rad=0):
    if g.is_empty:return g
    ii=near(tree,g,rad)
    if not len(ii):return g
    ob=S.union_all(tree.geometries[ii]);return robust(g.difference(ob.buffer(rad,quad_segs=3) if rad else ob))
def polys(t):
    return a.polys(np.asarray(t))
def earlier_tris():
    st=RT/'TomskT10Streets.index.json';d=js(st);b=(RT/'TomskT10Streets.pack').read_bytes();tt=[]
    for sec,dd in d['sectors'].items():
        o=w.ORIGIN+500*np.array([int(sec)%40,int(sec)//40])
        for off,n,nt in dd.values():
            v=np.frombuffer(zlib.decompress(b[off:off+n]),'<f4').reshape(nt,3,3).astype(float);v[:,:,[0,2]]+=o;tt.extend(polys(v))
    y=js(RT/'TomskT10Yards.index.json');bb=(RT/'TomskT10Yards.pack').read_bytes()
    for dd in y['cells'].values():
        for off,n,raw,nt in dd.values():tt.extend(polys(np.frombuffer(gzip.decompress(bb[off:off+n]),'<f4').reshape(nt,3,3)))
    return qtree(tt)
def trim_line(e,node,d=16):
    q=LineString(e['geometry_xz'])
    if e['v']==node:q=LineString(list(q.coords)[::-1])
    return substring(q,0,min(d,q.length))
def strict(e,t):
    c=e['classification']
    return c['kind']=='motor' and c['structure']=='at_grade' and c.get('motor_candidate_public',False) and c.get('layer') in (0,None) and not c.get('bridge') and not c.get('tunnel') and c['highway'] not in ('motorway','motorway_link','trunk','trunk_link','track') and not e['flags'] and not e['conflicts'].get('centerline_wet_m',0) and e['conflicts'].get('footprint_wet_m2_sum',0)<.001 and e['conflicts'].get('footprint_building_m2_sum',0)<.001 and t.get('access') not in ('private','no','customers') and t.get('motor_vehicle') not in ('private','no','customers') and t.get('service') not in ('parking_aisle','drive-through') and t.get('surface') in (None,'asphalt','paved')
class Context:
    def __init__(self):
        self.p=w.RoadPack(ROAD);self.s=w.Surfaces(use_t5_bridge=True);self.patches=js(TERRAIN)
        self.edges={e['id']:e for e in gz(R/'edges.json.gz')};self.nodes=gz(R/'nodes.json.gz');self.tags=gz(R/'source-way-tags.json.gz')
        self.ways={e['id']:e for e in gz(DOC/'tomsk-t5/roads.osm.json.gz')['elements'] if e['type']=='way'}
        self.ov=js(RT/'TomskT6GraphOverlay.json');self.blocked={r['source_edge_id'] for r in self.ov['road_semantic_overrides']}.union({r['source_edge_id'] for r in self.ov['derived_parts']})
        self.buildings=qtree([S.make_valid(Polygon(sl[2][0],sl[2][1:])) for tile in gz(DOC/'tomsk-t6/buildings-t6-integrated.odbl.json.gz')['tiles'].values() for rec in tile for sl in rec[-1]])
        self.wet=qtree([*S.get_parts(self.s.wet),*polys(self.s.water.tri)])
        self.prior=earlier_tris();self.curbs=js(RT/'TomskT7Curbs.json');self.extras=js(RT/'TomskT7ExtraBuildingsVisual.json');self.yards=js(RT/'TomskT7Courtyards.json')
        self.road_geos=[];self.road_ids=[];self.by_node=defaultdict(list)
        for e in self.edges.values():
            c=e['classification']
            self.by_node[e['u']].append(e);self.by_node[e['v']].append(e)
            if c['kind']=='inactive':continue
            self.road_ids.append(e['id']);self.road_geos.append(LineString(e['geometry_xz']).buffer(max(.25,c.get('width_candidate_m')/2),quad_segs=4))
        self.road_src=qtree(self.road_geos);assert len(self.road_src.geometries)==len(self.road_ids)
        self.protected=qtree([Point(n['xz']).buffer(1.0 if n['tags'].get('entrance') or n['tags'].get('barrier') else 2.) for n in self.nodes.values() if n['tags'].get('barrier') or n['tags'].get('entrance') or n['tags'].get('highway') in ('crossing','traffic_signals','elevator','steps')])
        infra=gz(DOC/'tomsk-t11-infrastructure/TomskT11Data.json.gz')
        self.fixtures=qtree([Point(r[2],r[4]).buffer(1.25) for cells in infra['cells'].values() for r in cells])
        self.partial=STRtree(S.polygons(self.s.partial.xy))
    @lru_cache(maxsize=42)
    def groups(self,sec):
        return [qtree(polys(v[ix])) for v,ix in self.p.mesh(sec)] if self.p.desc[sec][0] else [qtree([]) for _ in range(5)]
    @lru_cache(maxsize=38)
    def old(self,sec):
        return a.cached_obstacles(sec,self.p,self.curbs,self.extras,self.yards)
    @lru_cache(maxsize=16)
    def terrain(self,sec):
        t=vd.decode(self.patches[str(sec)]) if str(sec) in self.patches else w.grid_faces(self.s,sec) if self.s.flags[sec]==1 else self.s.partial.tri[self.partial.query(a.cellbounds(sec),predicate='intersects')] if self.s.flags[sec]==2 else np.empty((0,3,3))
        n=np.cross(t[:,1]-t[:,0],t[:,2]-t[:,0]);t=t[abs(n[:,1])/np.maximum(1e-8,np.linalg.norm(n,axis=1))>=math.cos(math.radians(30))]
        pp=S.polygons(t[:,:,[0,2]]);ok=S.area(pp)>1e-10;return t[ok],STRtree(pp[ok])
    def motor_at(self,p):
        sec=int(w.cell_ids(w.cell_coords([[p.x,p.y]]))[0]);return 0<=sec<self.p.nt and len(near(self.groups(sec)[0],p,.002))!=0
    def validate(self,shape,sec,sourceids,layer):
        if shape.is_empty:return shape
        shape=robust(shape.intersection(a.cellbounds(sec)).intersection(self.s.city).intersection(self.s.shore))
        if shape.is_empty:return shape
        for tree,rad in [(self.buildings,.35),(self.wet,.35),(self.protected,0),(self.fixtures,0),(self.prior,.002),(self.old(sec),.001)]:
            shape=clip(tree,shape,rad)
            if shape.is_empty:return shape
        # Reject contact with ANY other mapped centerline corridor, including bridges/stairs.
        ii=self.road_src.query(shape,predicate='dwithin',distance=.15);other=[j for j in ii if self.road_ids[j] not in sourceids]
        if len(other):shape=robust(shape.difference(S.union_all(self.road_src.geometries[other]).buffer(.15,quad_segs=3)))
        return shape
def audit_probes(c):
    F=np.load(ROOT/'build/tomsk_t7_city_roads/coverage-probes.npz');q=F['xz'];ei=F['edge'];ki=F['kind'];co=F['skin_code'];g=F['solid_y'];wet=F['wet'];inside=F['inside_city'];arc=F['arc_m'];sec=F['sector']
    mask=(co==0)&inside&~wet
    idx=np.flatnonzero(mask);assert sum(ki[idx]!=0)==687 and sum(ki[idx]==0)==3
    rows=[];stats=Counter()
    for i in sorted(idx,key=lambda j:int(sec[j])):
        eid=int(ei[i]);e=c.edges[eid];p=Point(q[i]);s=int(sec[i]);d=math.inf
        for tree in c.groups(s)[:3]:
            if len(tree.geometries):d=min(d,p.distance(tree.geometries[tree.nearest(p)]))
        if len(near(c.buildings,p,.05)):reason='building_or_clearance'
        elif len(near(c.wet,p,.3)) or not np.isfinite(g[i]):reason='water_or_ground'
        elif eid in c.blocked:reason='overlay_review'
        elif c.s.city.boundary.distance(p)<.12:reason='city_edge'
        elif d<.025:reason='mesh_edge_within_25mm'
        elif e['conflicts']['footprint_building_m2_sum']>.001:reason='edge_building_review'
        elif e['conflicts']['footprint_wet_m2_sum']>.001:reason='edge_water_review'
        elif not strict(e,c.tags.get(str(e['way_id']),{})):reason='edge_source_review'
        else:reason='candidate_dry_unexplained'
        stats[reason]+=1;rows.append(dict(edge=eid,way=e['way_id'],kind='center' if not ki[i] else 'lateral',xz=q[i].tolist(),sector=s,arc_m=float(arc[i]),distance_to_skin_m=None if not np.isfinite(d) else round(float(d),6),reason=reason))
    return rows,stats
def main():
    OUT.mkdir(parents=True,exist_ok=True);c=Context();ct=Counter();audit,audit_stats=audit_probes(c);save(OUT/'probe-audit.json',{'counts':dict(audit_stats),'rows':audit})
    print('690 probe classification:',dict(audit_stats),flush=True)
    bysec=defaultdict(list);records={};curb0=js(DOC/'tomsk-t10-streets/streets-audit.json');old_sides={r['id']:r for r in curb0['rows'] if 'side' in r and r['triangles']>0}
    def add(key,layer,shape,row):
        if shape.area<.006:return
        records.setdefault(key,row)
        for sec in a.inds(shape):
            if a.cellbounds(sec).intersection(shape).area>.005:bysec[sec].append((key,layer,shape))
    for node,incident in sorted(c.by_node.items(),key=lambda item: tuple(w.cell_coords([c.nodes[item[0]]['xz']])[0])):
        n=c.nodes[node];p=Point(n['xz']);nt=n.get('tags',{})
        motors=[e for e in incident if e['classification']['kind']=='motor']
        if len(motors)<2:continue
        ct['motor_nodes']+=1
        if n.get('kind')!='source' or len(motors)>5 or any(e['id'] in c.blocked or not strict(e,c.tags.get(str(e['way_id']),{})) for e in motors):ct['source_or_grade_review']+=1;continue
        if any(nt.get(t) for t in ('barrier','entrance','crossing')) or nt.get('highway') in ('crossing','traffic_signals','steps','elevator'):ct['protected_node']+=1;continue
        measured=max(e['classification']['width_candidate_m']/2 for e in motors)
        drive=any(c.tags.get(str(e['way_id']),{}).get('service')=='driveway' or e['classification']['highway']=='service' for e in motors)
        # One gentle 0.65m corner treatment, larger easing on mapped service mouths.
        r=.75 if drive else .55;r0=min(12.,measured+3.5);lines=[trim_line(e,node,16) for e in motors]
        if any(ln.length<2.8 for ln in lines):ct['too_short']+=1;continue
        if not c.s.city.covers(p) or not c.s.shore.covers(p) or len(near(c.wet,p,3.)):ct['near_boundary_or_water']+=1;continue
        geo=S.union_all([ln.buffer(e['classification']['width_candidate_m']/2,quad_segs=4) for e,ln in zip(motors,lines)])
        # Closing preserves existing source polygon and eases only concave inner corner.
        target=geo.buffer(r,quad_segs=6).buffer(-r,quad_segs=6).difference(geo).intersection(p.buffer(r0,quad_segs=12))
        target=S.union_all([q for q in parts(target) if q.area>.016])
        if target.is_empty:ct['no_concave_corner']+=1;continue
        # Require actual ordinary motor skin at every arm and node. Review/bridge skin is never promoted.
        if not c.motor_at(p) or not all(c.motor_at(ln.interpolate(min(3.,ln.length*.75))) for ln in lines):ct['actual_motor_skin_absent']+=1;continue
        key='motor:'+node;row=dict(id=key,node=node,xz=n['xz'],edge_ids=[e['id'] for e in motors],ways=[e['way_id'] for e in motors],kind='driveway_mouth' if drive else 'junction_fillet',radius_m=r,area_m2=0.,triangles=0)
        ct['fillet_candidates']+=1;add(key,0,target,row)
    # Continuous sidewalk on exactly the same source OSM way across an internal graph split, never across a side road.
    for node,incident in c.by_node.items():
        motor=[e for e in incident if e['classification']['kind']=='motor']
        if len(motor)!=2 or len(incident)!=2:continue
        e,f=motor
        if e['way_id']!=f['way_id'] or e['v']!=node and f['v']!=node:continue
        if f['v']==node:e,f=f,e
        if f['u']!=node or e['source_indices'][1]!=f['source_indices'][0]:continue
        oc=e['classification'];fc=f['classification'];st=oc.get('sidewalk')
        if st not in ('both','left','right') or fc.get('sidewalk')!=st or oc.get('width_candidate_m')!=fc.get('width_candidate_m') or oc.get('structure')!='at_grade' or fc.get('structure')!='at_grade':continue
        p=Point(c.nodes[node]['xz']);ways=c.ways.get(e['way_id'])
        if not ways or not a.orient_check(e,ways,c.nodes) or not a.orient_check(f,ways,c.nodes):continue
        ln=LineString(e['geometry_xz']+f['geometry_xz'][1:]);s0=LineString(e['geometry_xz']).length
        if min(s0,ln.length-s0)<3:continue
        lane=substring(ln,s0-2.6,s0+2.6);inner=oc['width_candidate_m']/2+.08
        for side in ['left','right'] if st=='both' else [st]:
            old=[old_sides.get(f'walk:{x["id"]}:{side}') for x in (e,f)]
            if None in old:continue
            width=old[0]['visual_width_m'];assert width==old[1]['visual_width_m']
            k='sidewalk:'+node+':'+side;row=dict(id=k,kind='same_way_sidewalk_join',node=node,xz=[p.x,p.y],edge_ids=[x['id'] for x in (e,f)],ways=[e['way_id']],side=side,area_m2=0.,triangles=0)
            for layer,lo,hi in [(2,inner,inner+.14),(1,inner+.14,inner+.14+width)]:add(k,layer,a.band(lane,side,lo,hi),row)
            ct['sidewalk_candidates']+=1
    print('junction candidates:',dict(ct),'sectors',len(bysec),flush=True)
    outmesh={};stats=Counter();tri_records=[]
    for si,(sec,entries) in enumerate(sorted(bysec.items())):
        taken=Polygon();bd=defaultdict(list);terrain,gt=c.terrain(sec)
        for key,layer,target in entries:
            row=records[key];sourceids=set(row['edge_ids'])
            shape=c.validate(target,sec,sourceids,layer).difference(taken)
            if layer==0 and shape.area>.005:
                # A fillet must actually merge into existing ordinary road, not an isolated triangle.
                # 1.5mm allowance acknowledges packed f32 seam.
                gr=c.groups(sec)[0];actual=S.union_all(gr.geometries[near(gr,shape,.08)]);shape=S.union_all([p for p in parts(shape) if p.distance(actual)<.045 and p.area>.007])
            if shape.area<.005:continue
            ids=gt.query(shape,predicate='intersects');tri,ti=w.tess(S.intersection(gt.geometries[ids],shape),ids)
            if not len(tri):continue
            ar=abs(w.cross(tri[:,1]-tri[:,0],tri[:,2]-tri[:,0]))/2;ok=ar>.000005
            if not ok.any():continue
            tri,ti,ar=tri[ok],ti[ok],ar[ok]
            # Quantize before assigning the provenance ranges. Sub-millimetre GEOS slivers can collapse at f32.
            y=w.y_at(terrain[ti],tri)+LIFT[layer];tt=w.orient(np.stack([tri[:,:,0],y,tri[:,:,1]],axis=2))
            o=w.ORIGIN+500*np.array([sec%40,sec//40]);tt[:,:,[0,2]]-=o;tt=tt.astype('<f4').astype(float);tt[:,:,[0,2]]+=o
            xy=tt[:,:,[0,2]];ar=abs(w.cross(xy[:,1]-xy[:,0],xy[:,2]-xy[:,0]))/2;okay=ar>1e-7
            tt,ar=tt[okay],ar[okay]
            if not len(tt):continue
            tt=w.orient(tt);new=S.union_all(S.polygons(tt[:,:,[0,2]]));assert ar.sum()-new.area<.001
            taken=robust(taken.union(new));row['triangles']+=len(tt);row['area_m2']+=float(ar.sum())
            row.setdefault('ranges',[]).append([sec,layer,sum(map(len,bd[layer])),len(tt)])
            bd[layer].append(tt);stats[LABELS[layer]]+=len(tt)
        if bd:outmesh[sec]=bd
        if si%100==0:print('mapped',si,'/',len(bysec),flush=True)
    index={'schema':1,'origin':w.ORIGIN.tolist(),'cell_m':500,'labels':LABELS,'sectors':{}}
    with (OUT/'TomskT15Geometry.pack').open('wb') as fp:
        fp.write(b'T15G\x01\x00\x00\x00')
        for s,b in outmesh.items():
            ds={};o=w.ORIGIN+500*np.array([s%40,s//40])
            for layer,fr in sorted(b.items()):
                tt=np.concatenate(fr);tt[:,:,[0,2]]-=o;bts=zlib.compress(tt.astype('<f4').tobytes(),9);ds[str(layer)]=[fp.tell(),len(bts),len(tt)];fp.write(bts)
            index['sectors'][str(s)]=ds
    for row in records.values():row['area_m2']=round(row['area_m2'],5)
    save(OUT/'TomskT15Geometry.index.json',index)
    rep={'source_hashes':{p.name:w.sha(p) for p in [ROAD,TERRAIN,RT/'TomskT6GraphOverlay.json',RT/'TomskT10Streets.pack',RT/'TomskT10Yards.pack',ROOT/'build/tomsk_t7_city_roads/coverage-probes.npz']},'candidates':dict(ct),'audit':dict(audit_stats),'sectors':len(outmesh),'triangles':dict(stats),'rows':list(records.values()),'counts':dict(Counter(r['kind'] for r in records.values() if r['triangles'])),'areas':{k:round(sum(r['area_m2'] for r in records.values() if r['kind']==k),3) for k in ('junction_fillet','driveway_mouth','same_way_sidewalk_join')},'pack_sha':w.sha(OUT/'TomskT15Geometry.pack'),'pack_bytes':(OUT/'TomskT15Geometry.pack').stat().st_size}
    save(OUT/'geometry-report.json',rep);print({k:v for k,v in rep.items() if k not in ('rows','source_hashes')},flush=True)
if __name__=='__main__':main()

