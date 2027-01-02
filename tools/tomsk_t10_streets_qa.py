"""Independently unpack every generated triangle and classify original probe misses."""
from pathlib import Path
import collections, json, gzip, struct, zlib, os, numpy as np
import tomsk_t10_streets as gen
from tomsk_t10_streets import S,w,STRtree,Polygon,Point,LineString,OUT,ST,RT,R,WALK
from tomsk_t6_qa.geometry_core import valid_cells
def run():
    report=gen.js(OUT/'streets-audit.json');index=gen.js(OUT/'TomskT10Streets.index.json');raw=(OUT/'TomskT10Streets.pack').read_bytes()
    assert raw[:8]==b'T10S\x01\x00\x00\x00'
    pack=w.RoadPack(ST/'TomskT7Roads.t5r');surf=w.Surfaces(use_t5_bridge=True);patches=gen.js(ST/'TomskT7Terrain.json')
    curbs=gen.js(RT/'TomskT7Curbs.json');extras=gen.js(RT/'TomskT7ExtraBuildingsVisual.json');yards=gen.js(RT/'TomskT7Courtyards.json')
    # Source building and wet exclusion (shared data, distinct QA projection).
    roof=STRtree([S.make_valid(Polygon(sl[2][0],sl[2][1:])) for tile in gen.gz(gen.ROOT/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz')['tiles'].values() for rec in tile for sl in rec[-1]])
    E={e['id']:e for e in gen.gz(R/'edges.json.gz')};z=collections.Counter(); end=8;area=0.;vert=0.;geomax=0.;examples=[]
    emitted=[]
    for sec,d in index['sectors'].items():
        sec=int(sec);o=w.ORIGIN+500*np.array([sec%40,sec//40]);ctx=gen.cached_obstacles(sec,pack,curbs,extras,yards)
        terrain=w.MeshHeightIndex(gen.vd.decode(patches[str(sec)])) if str(sec) in patches else None
        sec_polys=[]
        for layer,(off,size,nt) in d.items():
            assert off==end;end+=size;layer=int(layer);tri=np.frombuffer(zlib.decompress(raw[off:end]),'<f4').reshape(nt,3,3).astype(float);assert np.isfinite(tri).all()
            assert np.min(tri[:,:,[0,2]])>=-.004 and np.max(tri[:,:,[0,2]])<=500.004
            tri[:,:,[0,2]]+=o;proj=tri[:,:,[0,2]];areas=w.cross(proj[:,1]-proj[:,0],proj[:,2]-proj[:,0])*.5
            assert np.min(areas)>=-1e-8,(sec,min(areas));g=S.polygons(proj);poly=S.union_all(g);sec_polys.extend(g)
            for name,tree in [('existing_pavement',ctx),('building',roof)]:
                h=tree.query(poly,predicate='intersects')
                if len(h):
                    overlap=poly.intersection(S.union_all(tree.geometries[h])).area
                    assert overlap<.002,(sec,layer,name,overlap);z[name+'_below_2mm2']+=int(overlap!=0)
            assert poly.intersection(surf.wet).area<.002
            cen=tri.mean(axis=1);sx=surf.sample(cen[:,[0,2]]);assert not np.any(sx['wet']|sx['ocean']|np.isfinite(sx['water_y']))
            sy=terrain.query(cen[:,[0,2]],tolerance=1e-5) if terrain else sx['solid_y']
            err=abs(sy+gen.LIFT[layer]-cen[:,1]);assert np.isfinite(err).all() and err.max()<.002,(sec,layer,np.nanmax(err));geomax=max(geomax,float(err.max()))
            z[gen.LABELS[layer]]+=nt;area+=float(areas.sum());vert+=3*nt
            if layer==2:examples.append((round(areas.sum(),1),sec,cen[int(areas.argmax())].tolist()))
            emitted.extend(g)
        sa=S.area(sec_polys).sum();over=sa-S.union_all(sec_polys).area;assert over<.004,(sec,over)
    assert end==len(raw) and vert//3==sum(report['triangles'].values())
    # Check XZ of *every* original witness against true T7 road triangle footprints.
    # This proves whether a report describes erased pavement, an edge coordinate or external sample.
    with np.load(WALK/'city-walk-probes.npz') as f:
        ids={int(i):k for k,i in enumerate(f['edge_ids'])};offs=f['edge_offsets'];xz=f['xz'];gr=f['t7_ground'];sk=f['t7_skin'];sectors=f['sector'];sm=f['s_m']
    witnesses=[]; actual={}; qs=[]; stats=collections.Counter()
    for r in report['rows']:
        if not r['id'].startswith('gap:'):continue
        e=E[r['edge']];ls=LineString(e['geometry_xz']);k=ids[r['edge']];a,b=offs[k:k+2];ix=np.flatnonzero(~np.isfinite(sk[a:b]) | (abs(sk[a:b]-gr[a:b]-.018)>=.035))+a
        for i in ix:
            sec=int(sectors[i]);q=Point(xz[i]);horizontal=float(q.distance(ls));width=e['classification']['width_candidate_m']/2.
            if sec not in actual:
                # Include adjacent owners so a seam doesn't appear to be a hole.
                pp=[]
                for nz in range(max(0,sec//40-1),min(42,sec//40+1)+1):
                    for nx in range(max(0,sec%40-1),min(39,sec%40+1)+1):
                        nb=nx+nz*40
                        if pack.desc[nb][0]:
                            for points,it in pack.mesh(nb)[:3]:
                                if len(it):pp.extend(gen.polys(points[it]))
                actual[sec]=STRtree(pp)
            tree=actual[sec];dist=float(q.distance(tree.geometries[tree.nearest(q)]));terminal=min(float(sm[i]),max(0.,ls.length-float(sm[i])))<.005
            reason=('outside_source_width' if horizontal>width+.0001 else 'outside_city_boundary' if not surf.city.covers(q) else 'existing_skin_within_2mm' if dist<.002 else 'existing_skin_within_3cm' if dist<.03 else 'source_terminal_review' if terminal else 'clearance_or_geometry_review')
            stats[reason]+=1;witnesses.append([r['edge'],int(i),xz[i].tolist(),round(dist,5),terminal,reason])
    assert len(witnesses)==680
    assert stats['clearance_or_geometry_review']==0 and stats['source_terminal_review']==0
    in_city_max=max(q[3] for q in witnesses if q[-1].startswith('existing_skin'))
    # Orientation regression: eastbound left=north (-Z), right=south (+Z).
    line=LineString([(0,0),(10,0)])
    assert gen.band(line,'left',1,2).covers(Point(5,-1.5)) and gen.band(line,'right',1,2).covers(Point(5,1.5))
    checks=0
    for r in report['rows']:
        if r.get('source_tag')=='sidewalk=both':
            ls=LineString(E[r['edge']]['geometry_xz'])
            assert r.get('skip')!='short' or ls.length<3.,(r['id'],ls.length)
            checks+=1
    summary=dict(both_sides_endpoint_regression=checks,verified_triangles=int(vert//3),verified_sectors=len(index['sectors']),covered_area_m2=round(area,3),max_height_error_m=round(geomax,6),witnesses=len(witnesses),reason_counts=dict(stats),max_in_scope_distance_to_existing_skin_m=in_city_max,largest_sector_examples=sorted(examples,reverse=True)[:5],source_side_orientation_test='passed')
    gen.save(OUT/'streets-independent-qa.json',summary);gen.save(OUT/'skin-witnesses.json',witnesses);print(summary)
if __name__=='__main__':run()

