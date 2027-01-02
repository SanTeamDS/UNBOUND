"""Independently unpack every cell, assert source geometry/directions/semantics and build actual World fixtures."""
from pathlib import Path
from collections import defaultdict,Counter
import json,gzip,math,hashlib
import tomsk_t23_walk_framework as t
from tomsk_t23_walk_framework import S,np,w,Point,LineString,OUT,G,WALK,DOC,RT,js,gz,save
def main():
    report=js(OUT/'framework-report.json');idx=js(OUT/'TomskT23Walk.index.json');raw=(OUT/'TomskT23Walk.pack').read_bytes()
    assert raw[:8]==b'T23W\x01\x00\x00\x00' and w.sha(OUT/'TomskT23Walk.pack')==report['pack_hash'] and w.sha(OUT/'TomskT23Walk.index.json')==report['index_hash']
    graph={e['id']:e for e in gz(G/'edges.json.gz')};rpt={r['edge']:r for r in gz(WALK/'city-walk-edge-report.json.gz')};arcs=defaultdict(set)
    for i,u,v in gz(G/'foot-arcs.json.gz'):arcs[int(i[:-1])].add(i[-1])
    packrows={};features={};proposals={};stats=Counter();end=8;refs=defaultdict(set)
    F=np.load(WALK/'city-walk-probes.npz');eid=F['edge_ids'];eidx={int(j):i for i,j in enumerate(eid)};off=F['edge_offsets'];xz=F['xz'];y=F['t7_ground'];lat=F['lateral']
    tt=t.read_layer('TomskT10Streets',2);ss=t.read_layer('TomskT15Geometry',1)
    sidewalk=S.union_all(np.concatenate([S.polygons(v[:,:,[0,2]]) for data in (tt,ss) for v in data.values()]))
    for k,data in idx['sectors'].items():
        k=int(k);o,n,r,ne,nf,np0=data
        assert o==end;end=o+n;buf=gzip.decompress(raw[o:end]);assert len(buf)==r
        c=json.loads(buf);assert c['sector']==k and len(c['edges'])==ne and len(c['features'])==nf and len(c['proposals'])==np0
        for e in c['edges']:
            id=e['id'];assert id not in packrows and e['owner']==k
            assert e['state'] in idx['states'] and len(e['coords'])>=2 and e['length_m']>0
            assert all(len(q)==3 and math.isfinite(q[0]) and math.isfinite(q[2]) for q in e['coords'])
            if e['state'] in t.CONNECTED:
                assert not e['reasons'] and not e['barriers'] and len(e['dirs'])>0 and all(q[1] is not None and math.isfinite(q[1]) for q in e['coords'])
                assert e['structure']=='at_grade'
            if 'source_edge' in e:
                j=e['source_edge'];g=graph[j];assert id==f'e:{j}' and e['way']==g['way_id'] and e['source_u']==g['u'] and e['source_v']==g['v']
                assert set(e['dirs'])==arcs[j]
                assert e['u']==g['u'] or e['u']==f'closed:{g["u"]}:{j}';assert e['v']==g['v'] or e['v']==f'closed:{g["v"]}:{j}'
                k0=eidx[j];a,b=off[k0:k0+2];m=lat[a:b]==0;q=np.array(e['coords'],dtype=float);assert len(q)==m.sum()
                assert np.max(abs(q[:,[0,2]]-xz[a:b][m]))<=.00006
                hy=y[a:b][m];ok=np.isfinite(hy);assert np.array_equal(ok,np.isfinite(q[:,1])) and (not ok.any() or np.max(abs(q[ok,1]-hy[ok]))<.000051)
                if e['state'] in t.CONNECTED:
                    assert rpt[j]['offline_route_candidate'] and rpt[j]['physical_probe_pass'] and rpt[j]['policy_strict']
                    if e['state']=='conditional_shared_local':assert g['classification']['kind']=='motor' and g['classification']['highway'] in ('residential','service','unclassified','living_street')
                    else:assert g['classification']['kind']=='walk'
                    assert e['access'] not in ('private','no','customers') and e['foot'] not in ('private','no')
            else:
                assert e['kind']=='sidewalk' and e['id'].startswith('sw:') and all(graph[j]['classification']['sidewalk'] in (e['tags']['side'],'both') for j in e['source_edges'])
                assert e['state'] in ('review','supported_sidewalk')
                if e['state']=='supported_sidewalk':
                    q=np.array(e['coords'],float)[:,[0,2]];assert S.intersects_xy(sidewalk.buffer(.002),q[:,0],q[:,1]).all()
                    # Independent lateral clearance on every interior sample.
                    tangent=np.gradient(q,axis=0);n=np.linalg.norm(tangent,axis=1);n[n<1e-8]=1;tangent/=n[:,None]
                    norm=np.c_[-tangent[:,1],tangent[:,0]];p=np.r_[q+norm*.30,q-norm*.30]
                    assert S.intersects_xy(sidewalk.buffer(.006),p[:,0],p[:,1]).reshape(2,-1)[:,1:-1].all()
            for s in e['tiles']:refs[s].add(e['owner'])
            packrows[id]=e;stats[e['state']]+=1
        for f in c['features']:
            assert f['id'] not in features and f['owner']==k
            assert f.get('source_review_only')
            features[f['id']]=f
        for p in c['proposals']:
            assert not p['authorized'] and p['state']=='calculated_review_only' and p['id'] not in proposals and p['id'] not in packrows
            proposals[p['id']]=p
    assert end==len(raw) and len(packrows)==report['rows'] and dict(stats)==report['states']
    assert {str(k):sorted(v) for k,v in refs.items()}==idx['refs']
    assert set(packrows).isdisjoint(proposals)
    for f in features.values():
        for id in f['adjacent_source_edges']:assert id in packrows and packrows[id]['state'] in t.CONNECTED and f['id'] in (packrows[id]['u'],packrows[id]['v'])
        if f.get('graph_connection')=='two_supported_source_walk_arms_opposite_road_sides':
            assert set(f['opposite_side_evidence'])=={-1,1} and len(f['adjacent_walk_edges'])>=2
        if f.get('graph_connection')=='source_gate_explicit_access_with_two_support_arms':assert f['access_state']=='explicit_passage' and len(f['adjacent_source_edges'])>=2
    # Recompute union independently by exact node ID, not coordinates.
    for states,key in [(t.VERIFIED,'strict_topology'),(t.CONNECTED,'conditional_topology')]:
        adj=defaultdict(list);edges=0
        for e in packrows.values():
            if e['state'] in states:adj[e['u']].append(e['v']);adj[e['v']].append(e['u']);edges+=1
        seen=set();sizes=[]
        for n in adj:
            if n in seen:continue
            seen.add(n);stack=[n];ss=1
            while stack:
                a=stack.pop()
                for b in adj[a]:
                    if b not in seen:seen.add(b);ss+=1;stack.append(b)
            sizes.append(ss)
        assert len(sizes)==report[key]['components'] and len(adj)==report[key]['nodes'] and edges==report[key]['edges']
    # Select real supported route fixtures with known dry height. No new gameplay movement.
    sites=[];seen=set()
    for state,cap in [('supported_walk',8),('supported_crossing',4),('supported_sidewalk',4),('conditional_shared_local',4)]:
        candidates=sorted([r for r in packrows.values() if r['state']==state and 6<r['length_m']<100 and (r['grade_max_deg'] is not None and r['grade_max_deg']<12)],key=lambda r:-r['length_m'])
        added=0
        for r in candidates:
            pts=r['coords'];mid=pts[len(pts)//2];sec=t.tile((mid[0],mid[2]))
            if (state,sec) in seen:continue
            # test interior supported points to avoid ambiguous terminal node contact.
            chosen=[pts[len(pts)//4],mid,pts[(len(pts)*3)//4]];seen.add((state,sec))
            sites.append(dict(id=r['id'],owner=r['owner'],sector=sec,state=state,points=chosen));added+=1
            if added==cap:break
    assert len(sites)>=12
    examples={}
    for state in idx['states']:
        e=next((x for x in packrows.values() if x['state']==state and x['tiles']),None)
        if e:examples[state]={'id':e['id'],'sector':e['tiles'][0]}
    save(OUT/'runtime-fixture.json',{'sites':sites,'state_examples':examples,'counts':dict(stats),'feature_count':len(features),'proposal_count':len(proposals)})
    checks={'unique_edge_ids':len(packrows),'unique_tiled_features':len(features),'unique_proposals':len(proposals),'owner_tiles':len(idx['sectors']),'reference_tiles':len(idx['refs']),'source_edges_exact':sum('source_edge' in r for r in packrows.values()),'sidewalk_edges_checked':sum(r['kind']=='sidewalk' for r in packrows.values()),'source_graph_topology_matches':True,'supported_state_policy_geometry_matches':True,'no_proposal_edges_in_graph':True,'runtime_sites':len(sites),'source_probe_coords_match':True}
    save(OUT/'independent-qa.json',checks);print(checks,flush=True)
if __name__=='__main__':main()

