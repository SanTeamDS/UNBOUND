"""Read the actual emitted stream (not in-memory generator state), replay source provenance,
endpoint, pairwise clearance, count/index, T7 probe, grade, and T11 crossing invariants.
"""
from tomsk_t13_pedestrians import *
import tomsk_t13_pedestrians_t11 as t11
def main():
    idx=read(DOC/'TomskT13People.index.json');bb=(DOC/'TomskT13People.pack').read_bytes()
    assert hashlib.sha256(bb).hexdigest()==idx['pack_sha256']
    support=read(QA/'city-walk-support-report.json')
    good=set(support['strict_walk_ids']); motor=set(support['strict_shared_local_ids'])
    edges={e['id']:e for e in read(G/'edges.json.gz')};arc={a for a,*_ in read(G/'foot-arcs.json.gz')}
    probe=np.load(QA/'city-walk-probes.npz');eid={int(i):n for n,i in enumerate(probe['edge_ids'])}
    off=probe['edge_offsets'];xz=probe['xz'];y=probe['t7_skin'];sd=probe['s_m'];offctr=probe['lateral'];bad=probe['body']|probe['wet']
    routes=[];seen=set();count=0;worst=0.;last=0;tree,mask,_=t11.features();sorted_cells=sorted(idx['cells'].items(),key=lambda x:x[1][0])
    for key0,(offset,sz,nr) in sorted_cells:
        assert offset==last and sz>0;last=offset+sz
        rows=json.loads(bb[offset:last]);assert 0<len(rows)==nr<=3
        for row in rows:
            i=row['id'];assert i not in seen;seen.add(i);e=edges[i];c=e['classification']
            assert i in good and i not in motor and c['kind']=='walk' and c['structure']=='at_grade' and row['way']==e['way_id']
            assert all(str(i)+z in arc for z in '+-') and row['movement']=='synthetic patrol'
            p=np.array(row['p']);line=S.LineString(p[:,[0,2]]);src=S.LineString(e['geometry_xz']);assert key(cell(p[len(p)//2,[0,2]]))==key0
            assert np.isfinite(p).all() and 12.99<=line.length<=48.01 and line.is_simple
            assert line.covered_by(src.buffer(.004))
            assert not t11.conflicts(row,tree,mask)
            a,b=off[eid[i]:eid[i]+2];assert not np.any(bad[a:b])
            probe_pts=np.c_[xz[a:b,0],y[a:b],xz[a:b,1]][offctr[a:b]==0]
            vals=sd[a:b][offctr[a:b]==0];assert vals[-1]>0
            ids=np.argmin(np.sum((p[:,None,:]-probe_pts[None,:,:])**2,axis=2),axis=1)
            assert np.all(np.diff(ids)>0) and vals[ids[0]]>=2.999 and vals[-1]-vals[ids[-1]]>=2.999
            err=float(np.amax(np.abs(p-probe_pts[ids])));assert err<=.00051;worst=max(worst,err)
            dx=np.linalg.norm(np.diff(p[:,[0,2]],axis=0),axis=1);assert dx.max()<=2.005
            # Generator grade tested before quantization; tolerate 1 mm vertical rounding at short fragments.
            assert np.all(np.abs(np.diff(p[:,1]))<=.221*dx+.0012)
            routes.append(line);count+=len(p)
    assert last==len(bb) and len(routes)==idx['count']
    all_lines=S.STRtree(routes);pairs=all_lines.query(routes,predicate='dwithin',distance=4.)
    assert np.all(pairs[0]==pairs[1]),'walkers share space'
    print(json.dumps({'pass':True,'routes':len(routes),'owner_cells':len(sorted_cells),'verified_vertices':count,'max_axis_quantization_error_m':round(worst,6),'pairs_under_4m':0,'t11_intersections':0}))
if __name__=='__main__':main()
