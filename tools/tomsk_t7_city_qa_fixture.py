"""Citywide headless QA fixture. Reuses proven source roads/fixtures, exact T6 packed skin.
No new route, no terrain edit. Coordinates XZ are in existing metric world frame."""
from pathlib import Path
import math,json,gzip,hashlib,sys
ROOT=Path(__file__).resolve().parents[1]
for entry in ('build/tomsk_t2/py','build/tomsk_py','build/tomsk_relief_research/py','tools/tomsk_t6_qa'):
    sys.path.append(str(ROOT/entry))
import numpy as np
from geometry_core import MeshHeightIndex
from audit_road_pack import RoadPack
O=ROOT/'build/tomsk_t7_city_qa'
D=ROOT/'docs/tomsk-t6'
G=ROOT/'build/tomsk_t5_prep/graph/edges.json.gz'
P=ROOT/'godot/game/world/tomsk/TomskRoads.t5r'
GR=ROOT/'build/tomsk_t7_pedestrian/walk-fixture-connected.json'
RS=ROOT/'docs/tomsk-t5/physics-fixtures.json'
PF=D/'road-grade-major-chain-local-qa.json'
BF=ROOT/'build/tomsk_t7_patch_world/project/tests/integration/TomskProvisionalBridgeTest.gd'
SF=ROOT/'build/tomsk_t7_patch_world/project/tests/integration/TomskT6GeometryTest.gd'
WF=ROOT/'build/tomsk_t7_patch_world/project/tests/integration/TomskStructuralQualityTest.gd'
RF=ROOT/'build/tomsk_t7_patch_world/project/tests/integration/TomskBuildingsTest.gd'
J=D/'junction-drive-fixture.json'
def load(p):return json.loads(Path(p).read_text('utf8'))
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def sector(q):return math.floor((q[1]+21293.931121/2)/500)*40+math.floor((q[0]+19827.137455/2)/500)
def polyline(p):
    p=np.asarray(p,dtype=float);s=np.r_[0,np.cumsum(np.linalg.norm(np.diff(p,axis=0),axis=1))]
    return p,s
def ip(p,s,z):
    return [float(np.interp(z,s,p[:,j])) for j in (0,1)]
def heading(a,b):return math.atan2(-(b[0]-a[0]),-(b[1]-a[1]))
def nearest_edge(q,ids,edges):
    q=np.asarray(q);r=[]
    for ei in ids:
        p=np.asarray(edges[ei]['geometry_xz']);a=p[:-1];v=p[1:]-a;den=np.sum(v*v,axis=1)
        u=np.sum((q-a)*v,axis=1)/np.maximum(den,1e-12);dist=np.linalg.norm(q-a-np.clip(u,0,1)[:,None]*v,axis=1)
        r.append((float(min(dist)),ei))
    return min(r)
def main():
    O.mkdir(parents=True,exist_ok=True)
    pack=RoadPack(P);edges0=json.load(gzip.open(G,'rt',encoding='utf8'));edges={e['id']:e for e in edges0}
    assert len(edges)==62897
    cache={}
    def skin(q,groups):
        id=sector(q)
        if id<0 or id>=pack.nt or not pack.desc[id][0]:return None
        if id not in cache:cache[id]=pack.mesh(id)
        for group in groups:
            key=(id,group)
            if key not in cache:
                v,ix=cache[id][group];cache[key]=MeshHeightIndex(v[ix])
            h=cache[key].query([q])[0]
            if np.isfinite(h):return group,float(h)
        return None
    def probe(q,groups=None,edge=None):
        d={'xz':list(map(float,q)),'sector':sector(q)}
        if groups:
            v=skin(q,groups)
            if v is None:return None
            d.update({'groups':list(groups),'t6_skin_group':v[0],'t6_skin_y':v[1]})
        if edge is not None:d.update({'edge':int(edge),'osm_way':int(edges[edge]['way_id'])})
        return d
    sites=[]
    quad=[('nw_outskirts',-7500,-7500),('ne_outskirts',7500,-7500),('sw_outskirts',-7500,7500),('se_outskirts',7500,7500)]
    candidates=[]
    for e in edges0:
        c=e['classification'];f=e['conflicts']
        if not (c['motor_candidate_public'] and c['structure']=='at_grade' and c['highway'] in ('primary','secondary','tertiary','unclassified','residential') and e['length_m']>=40):continue
        if max(f['centerline_wet_m'],f['footprint_wet_m2_sum'],f['footprint_building_m2_sum'])>1e-8:continue
        if (e.get('profile_stats') or {}).get('base_grade_abs_max',1)>.09:continue
        p,s=polyline(e['geometry_xz']);m=s[-1]*.5;q=ip(p,s,m)
        candidates.append((e,p,s,m,q))
    for label,x,z in quad:
        cand=sorted((r for r in candidates if r[-1][0]*x>0 and r[-1][1]*z>0),key=lambda r:((r[-1][0]-x)**2+(r[-1][1]-z)**2,r[0]['id']))
        for e,p,s,m,q in cand:
            pts=[probe(ip(p,s,m+k),[0,1,2],e['id']) for k in (-6,0,6)]
            if None in pts:continue
            if len({c['sector'] for c in pts})>1:continue
            yaw=heading(pts[0]['xz'],pts[-1]['xz'])
            sites.append(dict(id=label,category='outskirts_public_road',focus_xz=q,source=str(G.relative_to(ROOT)),source_edge=e['id'],source_way=e['way_id'],source_highway=e['classification']['highway'],source_grade_abs_max=e['profile_stats']['base_grade_abs_max'],source_quadrant_target=[x,z],yaw=yaw,actor='car',probes=pts))
            break
        else:raise RuntimeError('No verified road mesh point for '+label)
    pf=load(PF)
    for chain,fraction in [('turgenev_steep_185m',.45),('basandayskaya_bridge_dry_approach',.5),('irkutsk_main_approach',.45),('arkady_ivanov',.45),('nakhimov_chain',.48),('botanichesky_lane',.5)]:
        row=pf[chain];profile=row['profile'];s=np.asarray(profile['s_m']);p=profile['xz']
        n=len(s);keys=list(range(4,n-4));keys.sort(key=lambda i:abs(s[i]-s[-1]*fraction))
        for i in keys:
            k=next((x for x in row['edge_records'] if x['s0']+3<s[i]<x['s1']-3),None)
            if k is None:continue
            hits=[probe(p[j],[0,1,2],k['edge']) for j in (i-2,i,i+2)]
            if None in hits:continue
            if len({x['sector'] for x in hits})!=1:continue
            for hit,j in zip(hits,(i-2,i,i+2)):hit['source_t6_physics_y']=profile['actual_physics_y'][j]
            sites.append(dict(id=chain,category='slope_or_pilot_mapped_road',focus_xz=p[i],source=str(PF.relative_to(ROOT)),source_edge=k['edge'],source_way=k['source_way'],source_name=k['tags'].get('name'),source_grade_pct=row['endpoint_T2_grade_pct'],yaw=heading(p[i-2],p[i+2]),probes=hits))
            break
        else:raise RuntimeError('No road profile candidate '+chain)
    for route in load(GR)['routes']:
        p=np.asarray(route['path_xz']);s=np.asarray(route['s_m']);target=s[-1]*.55;found=False
        for i in sorted(range(8,len(p)-8),key=lambda i:abs(s[i]-target)):
            d,e=nearest_edge(p[i],route['edges'],edges)
            if d>.015:continue
            hits=[probe(p[j],[1,2,0],e) for j in (i-3,i,i+3)]
            if None in hits or len({x['sector'] for x in hits})!=1:continue
            if any(nearest_edge(x['xz'],[e],edges)[0]>.015 for x in hits):continue
            sites.append(dict(id='verified_walk_'+str(route['trail_edge']),category='player_verified_connected_path',source=str(GR.relative_to(ROOT)),focus_xz=p[i].tolist(),source_edge=e,source_way=edges[e]['way_id'],verified_route_label=route['label'],actor='player',yaw=heading(p[i-3],p[i+3]),probes=hits))
            found=True;break
        assert found,route['label']
    seam=load(RS)['seam'];a=np.asarray(seam['start']);b=np.asarray(seam['end']);q=np.asarray(seam['mid']);v=(b-a)/np.linalg.norm(b-a)
    hits=[probe(q+v*k,[0],seam['edge']) for k in (-12,-2,-.05,.05,2,12)]
    assert None not in hits and len({x['sector'] for x in hits})==2
    sites.append(dict(id='t5_road_sector_seam',category='mapped_road_two_sector_boundary',source=str(RS.relative_to(ROOT)),focus_xz=hits[1]['xz'],source_edge=seam['edge'],source_way=seam['osm_way'],yaw=heading(a,b),probes=hits,transition_pair=[hits[1]['xz'],hits[-2]['xz']]))
    j=load(J)['junction'];q=j.get('xz') or j.get('world_xz')
    if not q:q=load(ROOT/'godot/game/world/tomsk/TomskT6GraphOverlay.json')['derived_node']['xz']
    hits=[probe(q)]
    for row in load(J)['source_edge_rows']:
        for r in row['source_probe']:
            if r['cross_offset_m']==0.0 and abs(r['offset_m']) in (10,15):
                h=probe(r['xz'],[0,1,2],row['edge'])
                if h:hits.append(h)
    assert len(hits)>=3
    sites.append(dict(id='derived_junction_35899',category='source_evidence_junction',source=str(J.relative_to(ROOT)),focus_xz=q,probes=hits))
    # Explicit reviewed micro-seam, not a road source.
    q=np.array([-816.864238260431,7853.0344395])
    sites.append(dict(id='t6_terrain_micro_seam',category='exact_terrain_boundary_microgrid',source=str(SF.relative_to(ROOT)),focus_xz=q.tolist(),probes=[probe(q+[i,j]) for i in (-.0015,0,.0015) for j in (-.0015,0,.0015)]))
    a=np.array([-1825.5279,-1135.9464]);b=np.array([-1865.3486,-1121.0493]);L=np.linalg.norm(b-a);v=(b-a)/L;side=np.array([-v[1],v[0]])
    hits=[]
    for d in (.12,12.,21.,32.,L-.12):
        for off in (-2.7,0.,2.7):
            h=probe(a+v*d+side*off,[4],2095)
            assert h,'Bridge source pack missing prior cross section'
            h['bridge']=True;hits.append(h)
    sites.append(dict(id='aptekar_provisional_bridge',category='documented_provisional_single_terrain_deck',source=str(BF.relative_to(ROOT)),focus_xz=((a+b)/2).tolist(),source_edge=2095,source_way=28527500,yaw=heading(a,b),probes=hits))
    q=[525.3664,444.04575]
    sites.append(dict(id='building_cross_owner_seam',category='exact_cross_sector_roof_and_ground',source=str(RF.relative_to(ROOT)),focus_xz=q,probes=[dict(probe(q),roof_expected_y=88.09,roof_owner=860)]))
    for label,q in [('wet_tom_control',[-3280,-2533]),('wet_ushaika_control',[1931,956])]:
        sites.append(dict(id=label,category='validated_water_no_fake_support',source=str(WF.relative_to(ROOT)),focus_xz=q,probes=[dict(probe(q),wet=True)]))
    ids=[x['id'] for x in sites];assert len(ids)==len(set(ids)) and 12<=len(ids)<=20
    # Deliberately disjoint dual-foot/vehicle stream focus (not simulated driving between points).
    transitions=[{'label':'dual_NW_SE','foot_xz':sites[0]['focus_xz'],'vehicle_xz':sites[3]['focus_xz']},{'label':'dual_NE_SW','foot_xz':sites[1]['focus_xz'],'vehicle_xz':sites[2]['focus_xz']}]
    pairs=[s['transition_pair'] for s in sites if 'transition_pair' in s];assert len(pairs)==1
    fixture=dict(schema=1,scope='Actual source-derived focus and ray probes, not new routes or a survey. Outskirts selected nearest target inside each quadrant with dry, building-clear public at-grade source edge; every road probe checked against existing serialized T6 pack. T7 patch height may differ; runtime Jolt and skin must share the same actual plane. Road labels from source if carried; headless cannot certify GPU visuals.',source_hashes={str(p.relative_to(ROOT)):sha(p) for p in (G,P,GR,RS,PF,BF,SF,WF,RF,J)},site_count=len(sites),probe_count=sum(len(s['probes']) for s in sites),sites=sites,dual_focus=transitions,adjacent_transition_pair=pairs[0],source_grid={'origin_xz':[-19827.137455/2,-21293.931121/2],'tile_m':500,'columns':40,'rows':43})
    (O/'fixture.json').write_text(json.dumps(fixture,ensure_ascii=False,indent=2,allow_nan=False),encoding='utf8')
    print('site_count',fixture['site_count'],'probes',fixture['probe_count'])
    for s in sites:print(s['id'],sector(s['focus_xz']),[round(x,3) for x in s['focus_xz']],s.get('source_edge'),len(s['probes']))
if __name__=='__main__':main()


