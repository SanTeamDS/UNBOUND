"""T6 audit actual T5R1 road pack, not the source profile graph.

Current contract: at-grade groups 0/1/2 are visual skin at exact T3 support
+0.018m with no independent collider; group3 unresolved structure markers,
group4 reserved independent bridge. This checks true packed coordinates,
sector ownership, triangle topology/overlap, signed height residual, water
and T4 roof footprint, and two-sided border coverage + height continuity.
"""
from geometry_core import *
from shapely.geometry import Polygon,LineString,Point,box
from shapely.strtree import STRtree
from collections import Counter,defaultdict
import time,math

class RoadPack:
    def __init__(self,path=DATA/'TomskRoads.t5r'):
        self.path=Path(path);self.blob=self.path.read_bytes()
        m,v,self.nx,self.nz,self.nt,self.groups,dsize,payload=struct.unpack_from('<4s7I',self.blob)
        assert (m,v,dsize)==(b'T5R1',1,24) and self.nx*self.nz==self.nt and self.groups==5
        assert payload==32+24*self.nt
        self.desc=[struct.unpack_from('<Q4I',self.blob,32+i*24) for i in range(self.nt)]
        self.payload=payload
    def ids(self):return [i for i,x in enumerate(self.desc) if x[0]]
    def mesh(self,owner):
        off,pks,rawsz,nt,nv=self.desc[owner]
        raw=gzip.decompress(self.blob[off:off+pks]);m,v,ng,res=struct.unpack_from('<4s3I',raw)
        assert (m,v,ng,res)==(b'T5M1',1,5,0) and len(raw)==rawsz
        at=16;out=[];totaln=0;totalt=0
        origin=ORIGIN+TILE*np.array([owner%self.nx,owner//self.nx])
        for group in range(5):
            n,ni=struct.unpack_from('<2I',raw,at);at+=8
            assert ni%3==0 and at+n*12+ni*4<=len(raw)
            p=np.frombuffer(raw,'<f4',n*3,at).reshape(-1,3).astype(float);at+=n*12
            ix=np.frombuffer(raw,'<i4',ni,at).reshape(-1,3);at+=ni*4
            if len(ix):assert np.min(ix)>=0 and np.max(ix)<n
            p[:,[0,2]]+=origin
            out.append((p,ix))
            totaln+=n;totalt+=len(ix)
        assert at==len(raw) and totaln==nv and totalt==nt
        return out

def merge_intervals(v,tol=.0015):
    out=[]
    for a,b in sorted([(float(x[0]),float(x[1])) for x in v if x[1]-x[0]>.0001]):
        if not out or a>out[-1][1]+tol:out.append([a,b])
        else:out[-1][1]=max(out[-1][1],b)
    return out
def intersect_intervals(a,b):
    out=[];i=0;j=0
    while i<len(a) and j<len(b):
        l=max(a[i][0],b[j][0]);r=min(a[i][1],b[j][1])
        if r-l>.0001:out.append((l,r))
        if a[i][1]<b[j][1]:i+=1
        else:j+=1
    return out
def difference_intervals(a,b):
    out=[]
    for lo,hi in a:
        x=lo
        for c,d in b:
            if d<=x:continue
            if c>=hi:break
            if c>x:out.append((x,min(c,hi)))
            x=max(x,d)
            if x>=hi:break
        if x<hi:out.append((x,hi))
    return out
def length_intervals(a):return sum(max(0,b-a) for a,b in a)

def border_edges(tri,origin,span,group,tol=.003):
    aa=tri[:,[[0,1],[1,2],[2,0]],:].reshape(-1,2,3)
    d={}
    # n/s along world z boundary; w/e along x boundary
    for side,axis,line in [('w',0,origin[0]),('e',0,origin[0]+span[0]),('n',2,origin[1]),('s',2,origin[1]+span[1])]:
        v=aa[np.all(abs(aa[:,:,axis]-line)<tol,axis=1)]
        other=2 if axis==0 else 0
        if not len(v):d[side]=[];continue
        sort=np.argsort(v[:,:,other],axis=1);v=np.take_along_axis(v,sort[:,:,None],axis=1)
        vals=np.c_[v[:,0,other],v[:,1,other],v[:,0,1],v[:,1,1],np.full(len(v),group)]
        d[side]=vals[vals[:,1]-vals[:,0]>.0001].tolist()
    return d

def h_on_edge(v,s,tol=.003):
    values=[]
    for a,b,lo,hi,g in v:
        if a-tol<=s<=b+tol:
            q=np.clip((s-a)/(b-a),0,1)
            values.append((lo+(hi-lo)*q,int(g)))
    return values

def qstats_from_sample(x):
    a=np.concatenate(x) if x else np.array([]);a=a[np.isfinite(a)]
    return dict(n=len(a),p50=scalar(np.percentile(a,50)) if len(a) else None,p95=scalar(np.percentile(a,95)) if len(a) else None,p99=scalar(np.percentile(a,99)) if len(a) else None,max=scalar(np.max(a)) if len(a) else None)

if __name__=='__main__':
    t0=time.time();s=Surfaces(use_t5_bridge=True);rp=RoadPack();bp=BuildingPack()
    print('road pack',len(rp.blob),'sectors',len(rp.ids()),flush=True)
    # Actual packed T4 upper faces, not the original uncut footprints.
    bf=[]
    for owner in bp.owners():
        tri,n,_,_=bp.mesh(owner);up=tri[n[:,1]>.99]
        if len(up):bf.append(S.union_all(S.polygons(up[:,:,[0,2]])))
    ba=np.asarray(bf,dtype=object);bt=STRtree(ba)
    S.prepare(s.wet)
    totals=Counter();errors=[];height_cases=[];overlap_cases=[];seam_cases=[];seams=defaultdict(list);err_sample=[];centroid_err_sample=[];areas=Counter();gtris=Counter()
    max_height_vertex=0.;max_height_center=0.;max_overshoot=0.;max_build_overlap=0.;max_water_overlap=0.;max_area_overlap=0.;max_degenerate=0.;prev_end=rp.payload
    for q,owner in enumerate(rp.ids(),1):
        off,pks,rawsz,_,_=rp.desc[owner]
        if off!=prev_end:errors.append({'owner':owner,'error':'offset_gap','offset':off,'expected':prev_end})
        prev_end=off+pks
        x=owner%rp.nx;z=owner//rp.nx;org=ORIGIN+TILE*np.array([x,z]);span=np.minimum(TILE,[W,D]-np.array([x,z])*TILE)
        cell=box(*org,*(org+span))
        # T4/wet masks clipped only for spatial comparison, not shape generated.
        b_ids=bt.query(cell,predicate='intersects')
        cb=S.union_all(ba[b_ids]).intersection(cell.buffer(.004)) if len(b_ids) else S.GeometryCollection()
        cw=s.wet.intersection(cell.buffer(.004)) if s.wet.intersects(cell) else S.GeometryCollection()
        unionlist=[];groups_report=[]
        for group,(p,ix) in enumerate(rp.mesh(owner)):
            if not len(ix):continue
            gtris[group]+=len(ix);tri=p[ix];xy=tri[:,:,[0,2]]
            if not np.all(np.isfinite(p)):errors.append({'owner':owner,'group':group,'error':'nonfinite_vertices'});continue
            local=p[:,[0,2]]-org
            extent=max(0.,float(-local.min()),float(np.max(local-span)))
            max_overshoot=max(max_overshoot,extent)
            if extent>.005:errors.append({'owner':owner,'group':group,'error':'owner_xy_overshoot','m':extent})
            u=xy[:,1]-xy[:,0];v=xy[:,2]-xy[:,0];det=u[:,0]*v[:,1]-u[:,1]*v[:,0]
            good=abs(det)>1e-10
            totals['projected_degenerate_triangles']+=int((~good).sum())
            # clockwise Godot top winding corresponds positive geometric normal
            # after cross(c-a,b-a). In XZ that is positive det.
            totals['wrong_top_winding_triangles']+=int((det<-1e-9).sum())
            poly=S.polygons(xy[good]);area=float(np.sum(S.area(poly)));areas[group]+=area
            if group>=3:continue # unresolved markers/independent deck are different
            upoly=S.union_all(poly)
            unionlist.append(upoly)
            # Signed exact packed skin vs physical support. Centers prove interior;
            # vertices at clipped boundaries may be subject to float32 seam.
            for lab,pt in [('vertex',p),('centroid',tri.mean(axis=1))]:
                qxy=pt[:,[0,2]];g=s.sample(qxy,include_water=False)['solid_y'];res=pt[:,1]-g-.018;finite=np.isfinite(res)
                totals[lab+'_probes']+=len(pt)
                totals[lab+'_no_solid']+=int((~finite).sum());totals[lab+'_abs_residual_gt_5cm']+=int((abs(res)>.05).sum())
                if finite.any():
                    # Store deterministic quantile samples; counts/max exact.
                    a=np.abs(res[finite]);sample=a[::max(1,len(a)//500)]
                    (err_sample if lab=='vertex' else centroid_err_sample).append(sample)
                    if lab=='vertex':max_height_vertex=max(max_height_vertex,float(a.max()))
                    else:max_height_center=max(max_height_center,float(a.max()))
                bad=(~finite)|(np.abs(res)>.05)
                if bad.any():
                    ids=np.flatnonzero(bad)
                    if len(ids)>20:
                        # Keep top residual and a variety of NaN edge candidates.
                        score=np.nan_to_num(abs(res[ids]),nan=1e6);ids=ids[np.argsort(-score)[:20]]
                    for j in ids:
                        loc=qxy[j];rem=np.mod(loc-ORIGIN,TILE);seam_dist=float(np.min(np.minimum(rem,TILE-rem)))
                        near_distance=float(s.wet.boundary.distance(Point(loc))) if bool(S.intersects_xy(s.wet,loc[0],loc[1])) or not finite[j] else None
                        height_cases.append({'owner':owner,'group':group,'probe':lab,'xz':loc.tolist(),'skin_y':float(pt[j,1]),'solid_y':scalar(g[j]),'skin_offset_residual_m':scalar(res[j]),'distance_tile_edge_m':seam_dist,'distance_wet_edge_m':near_distance,'status':'exact_or_near_tile_boundary_probe' if seam_dist<.003 else 'actual_mesh_surface_candidate'})
            for side,vv in border_edges(tri,org,span,group).items():
                seams[(owner,side)].extend(vv)
            ao=area-upoly.area;max_area_overlap=max(max_area_overlap,ao)
            if ao>.02:overlap_cases.append({'owner':owner,'group':group,'reason':'within_group_projection_overlap','m2':ao})
            ib=upoly.intersection(cb) if not cb.is_empty else S.GeometryCollection()
            iw=upoly.intersection(cw) if not cw.is_empty else S.GeometryCollection()
            bb=float(ib.area);ww=float(iw.area)
            totals['building_xy_overlap_m2']+=bb;totals['wet_xy_overlap_m2']+=ww
            max_build_overlap=max(max_build_overlap,bb);max_water_overlap=max(max_water_overlap,ww)
            if bb>.005 or ww>.005:
                if bb>.005:
                    r=ib.representative_point();overlap_cases.append({'owner':owner,'group':group,'reason':'actual_T4_projected_footprint_overlap','m2':bb,'xz':[r.x,r.y]})
                if ww>.005:
                    r=iw.representative_point();overlap_cases.append({'owner':owner,'group':group,'reason':'actual_wet_polygon_overlap','m2':ww,'xz':[r.x,r.y]})
        if len(unionlist)>1:
            a=sum(g.area for g in unionlist)-S.union_all(unionlist).area
            totals['inter_group_projection_overlap_m2']+=a
            if a>.02:overlap_cases.append({'owner':owner,'reason':'multiple_at_grade_group_overlap','m2':float(a)})
        if q%100==0:print('audited sectors',q,'elapsed',round(time.time()-t0,1),'centers missing',totals['centroid_no_solid'],'centers >.05',totals['centroid_abs_residual_gt_5cm'],flush=True)
    if prev_end!=len(rp.blob):errors.append({'error':'trailer_or_truncated_pack','actual_end':prev_end,'bytes':len(rp.blob)})
    # Borders from both actual rendered sector surfaces, with union of motor/
    # walk/review; group changes are not a physical crack.
    max_seam_y=0.;max_unmatched=0.;matched=0.;coverage=0.;seam_count=0;group_disagreement=0
    for owner in range(rp.nt):
        x,z=owner%rp.nx,owner//rp.nx
        for side,other,adj,axis in [('e','w',owner+1,0),('s','n',owner+rp.nx,1)]:
            if (axis==0 and x+1>=rp.nx) or (axis==1 and z+1>=rp.nz):continue
            a=seams.get((owner,side),[]);b=seams.get((adj,other),[])
            if not a and not b:continue
            aa=merge_intervals(a);bb=merge_intervals(b);ints=intersect_intervals(aa,bb)
            m=length_intervals(ints);coverage+=m;seam_count+=1
            da=difference_intervals(aa,bb);db=difference_intervals(bb,aa);delta=length_intervals(da)+length_intervals(db);max_unmatched=max(max_unmatched,delta)
            totals['seam_unmatched_interval_total_m']+=delta
            if delta>.02:
                mismatch=da+db
                for l,r in mismatch:
                    if r-l<.02:continue
                    k=(l+r)/2
                    line=ORIGIN[axis]+TILE*(x+1 if axis==0 else z+1)
                    xy=[line,k] if axis==0 else [k,line]
                    point=Point(xy);ids=bt.query(point,predicate='dwithin',distance=.5)
                    dbld=float(min((ba[j].boundary.distance(point) for j in ids),default=100000.))
                    dw=float(s.wet.boundary.distance(point));dc=float(s.city.boundary.distance(point))
                    seam_cases.append({'owner':owner,'adjacent':adj,'side':side,'length_m':r-l,'at_grade_union_unmatched_xz':xy,'distance_building_edge_m':dbld,'distance_wet_edge_m':dw,'distance_city_edge_m':dc,'status':'candidate_clip_boundary' if min(dbld,dw,dc)<.10 else 'unmatched_visual_seam_candidate'})
            # Within matched seam lengths, evaluate midpoint AND segmentation
            # breakpoints from both sides so a step cannot hide between probes.
            for lo,hi in ints:
                ss=[(lo+hi)/2,lo+min(.01,(hi-lo)/4),hi-min(.01,(hi-lo)/4)]
                ss += [z for r in a+b for z in r[:2] if lo+.001<z<hi-.001]
                for pos in ss:
                    ha=h_on_edge(a,pos);hb=h_on_edge(b,pos)
                    if not ha or not hb:continue
                    matched+=1
                    step=min(abs(v[0]-w[0]) for v in ha for w in hb)
                    max_seam_y=max(max_seam_y,step)
                    if step>.005:
                        line=ORIGIN[axis]+TILE*(x+1 if axis==0 else z+1);xy=[line,pos] if axis==0 else [pos,line]
                        seam_cases.append({'owner':owner,'adjacent':adj,'side':side,'height_step_m':step,'xz':xy,'status':'height_discontinuity_candidate'})
                    if not set(v[1] for v in ha)&set(w[1] for w in hb):group_disagreement+=1
    report={'hashes':s.hashes|{'TomskBuildings.t4b':sha(bp.path),'TomskRoads.t5r':sha(rp.path)},'sectors':len(rp.ids()),'group_triangles':dict(gtris),'group_projected_triangle_area_m2':dict(areas),'counts':dict(totals),'vertex_residual_abs_sample_distribution_m':qstats_from_sample(err_sample),'centroid_residual_abs_sample_distribution_m':qstats_from_sample(centroid_err_sample),'max_exact_vertex_residual_m':max_height_vertex,'max_exact_centroid_residual_m':max_height_center,'max_owner_sector_overshoot_m':max_overshoot,'max_sector_group_building_overlap_m2':max_build_overlap,'max_sector_group_wet_overlap_m2':max_water_overlap,'max_within_group_projection_overlap_m2':max_area_overlap,'seams':{'adjacent_seams_checked':seam_count,'matched_length_m':coverage,'matched_height_samples':matched,'max_matched_height_step_m':max_seam_y,'max_one_seam_unmatched_length_m':max_unmatched,'matched_group_label_disagreements':group_disagreement},'errors':errors,'height_cases':height_cases,'overlap_cases':overlap_cases,'seam_cases':seam_cases,'elapsed_s':time.time()-t0,'limitations':'Road skin only, not a second road physical collider. Centroid/vertex checks plus exact owner and planar overlap, seam matched intervals. Group3 unresolved markers excluded, group4 bridge would require separate deck/support/clearance checks. Small float32 quantization and legitimate source termination/clipping are not automatically defects. Actual Jolt ray / vehicle tests separately.'}
    write_json(OUT/'road-pack-preflight.json',report)
    print(json.dumps({k:v for k,v in report.items() if not isinstance(v,list)},ensure_ascii=False,indent=2,default=lambda v:v.item() if isinstance(v,np.generic) else str(v)))
