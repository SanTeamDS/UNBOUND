"""Independently unpack every T15 triangle and verify physical projection and provenance."""
import tomsk_t15_geometry as t
from tomsk_t15_geometry import S,np,w,OUT,Point,LineString,js,save,Counter,ROOT,DOC
import zlib,math
def run():
    report=js(OUT/'geometry-report.json');ix=js(OUT/'TomskT15Geometry.index.json');raw=(OUT/'TomskT15Geometry.pack').read_bytes()
    assert raw[:8]==b'T15G\x01\x00\x00\x00' and report['pack_sha']==w.sha(OUT/'TomskT15Geometry.pack')
    c=t.Context();counter=Counter();area=0.;maximum=0.;end=8;geos={};tt={};points=[];examples=[]
    for sec,d in ix['sectors'].items():
        sec=int(sec);o=w.ORIGIN+500*np.array([sec%40,sec//40]);geo=[]
        for layer,(off,size,n) in d.items():
            layer=int(layer);assert end==off;end=off+size;v=np.frombuffer(zlib.decompress(raw[off:end]),'<f4').reshape(n,3,3).astype(float);assert np.isfinite(v).all()
            assert np.min(v[:,:,[0,2]])>=-.004 and np.max(v[:,:,[0,2]])<=500.004
            v[:,:,[0,2]]+=o;proj=v[:,:,[0,2]];p=S.polygons(proj);a=S.area(p);area+=float(a.sum());u=S.union_all(p);geo.extend(p);tt[(sec,layer)]=v
            assert np.all(a>1e-8) and a.sum()-u.area<.01
            for name,tree in [('base',c.old(sec)),('prior',c.prior),('building',c.buildings),('water',c.wet),('protected',c.protected),('fixture',c.fixtures)]:
                q=tree.query(u,predicate='intersects')
                if len(q):
                    ov=u.intersection(S.union_all(tree.geometries[q])).area
                    assert ov<.002,(sec,layer,name,ov)
            assert u.difference(c.s.city).area<.002 and u.difference(c.s.shore).area<.002
            cen=v.mean(axis=1);surf=c.s.sample(cen[:,[0,2]]);assert not np.any(surf['wet']|surf['ocean']|np.isfinite(surf['water_y']))
            y=w.MeshHeightIndex(t.vd.decode(c.patches[str(sec)])).query(cen[:,[0,2]],tolerance=1e-5) if str(sec) in c.patches else surf['solid_y']
            err=abs(y+t.LIFT[layer]-cen[:,1]);assert np.isfinite(err).all() and err.max()<.002,(sec,layer,err.max());maximum=max(maximum,err.max())
            counter[t.LABELS[layer]]+=n
        gv=S.union_all(geo);assert S.area(geo).sum()-gv.area<.012;geos[sec]=gv
    assert end==len(raw) and dict(counter)==report['triangles']
    # Audit source identity and quantized patch extent independently from generator.
    joins=[];routes=[]
    for row in report['rows']:
        if not row['triangles']:continue
        ee=[c.edges[eid] for eid in row['edge_ids']];n=row['node'];p=Point(row['xz'])
        assert all(n in (e['u'],e['v']) and e['classification']['structure']=='at_grade' for e in ee)
        if row['kind']=='same_way_sidewalk_join':
            assert len(ee)==2 and len(set(row['ways']))==1
            assert all(e['classification']['sidewalk'] in (row['side'],'both') for e in ee)
        for sec,layer,start,count in row['ranges']:
            v=tt[(sec,layer)][start:start+count];poly=S.union_all(S.polygons(v[:,:,[0,2]]))
            if layer==0:
                q=c.groups(sec)[0];near=q.query(poly,predicate='dwithin',distance=.8)
                assert len(near)
                existing=S.union_all(q.geometries[near])
                assert poly.difference(existing.buffer(row['radius_m']+.015)).area<.0005,(row['id'],poly.difference(existing.buffer(row['radius_m']+.015)).area)
            # Save a real physics witness on the added surface.
            xy=v.mean(axis=1)[int(np.argmax(S.area(S.polygons(v[:,:,[0,2]]))))]
            examples.append((row['area_m2'],sec,row['id'],layer,xy.tolist()))
        if row['kind']!='same_way_sidewalk_join':
            routes.append(row)
        counter['source_rows_verified']+=1
    # Representative distinct geographic road nodes; pairs of actual road arms.
    sites=[];seen=set()
    for r in sorted(routes,key=lambda q:-q['area_m2']):
        x,z=r['xz'];sec=int(w.cell_ids(w.cell_coords([[x,z]]))[0])
        if (sec,r['kind']) in seen:continue
        ee=[c.edges[eid] for eid in r['edge_ids']];n=r['node'];q=[(x,z)]+[t.trim_line(e,n).interpolate(d).coords[0] for e in ee for d in (.5,1.,1.5,2.,2.5,3.)]
        hh=c.s.sample(q)['solid_y'];sc=w.cell_ids(w.cell_coords(q))
        for s in np.unique(sc):
            if str(s) in c.patches:hh[sc==s]=w.MeshHeightIndex(t.vd.decode(c.patches[str(s)])).query(np.asarray(q)[sc==s],tolerance=1e-5)
        if not np.isfinite(hh).all():continue
        seen.add((sec,r['kind']));sites.append({'label':r['id'],'kind':r['kind'],'points':[[x,float(h),z] for (x,z),h in zip(q,hh)],'area_m2':r['area_m2']})
        if len(sites)>=12:break
    for area_s,sec,id,layer,p in sorted(examples,reverse=True):
        if any(s['label']==id for s in sites):continue
        if layer==1:
            sites.append({'label':id,'kind':'same_way_sidewalk_join','points':[[p[0],p[1]-t.LIFT[layer],p[2]]],'area_m2':area_s})
        if len(sites)>=16:break
    save(OUT/'runtime-fixture.json',{'sites':sites})
    save(OUT/'independent-qa.json',{'triangles':dict(counter),'coverage_m2':round(area,6),'max_height_error_m':round(float(maximum),7),'runtime_sites':len(sites),'best_renders':sorted(examples,reverse=True)[:12],'pack_sha':report['pack_sha']})
    print('independent verified',dict(counter),round(area,5),'max height error',maximum,'runtime sites',len(sites),flush=True)
if __name__=='__main__':run()

