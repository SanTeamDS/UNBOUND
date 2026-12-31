"""T4: reproducible build of streamed building buffers from the accepted offline whitebox layer.
Default reads accepted T4 source from build/, or docs/tomsk-t4/buildings-attributes.json.gz
after initial package. The generated game pack uses only FileAccess and gzip. No runtime network.
"""
from pathlib import Path
import sys,json,gzip,hashlib,struct,math,re,zlib,base64,collections as C,shutil
import numpy as np
ROOT=Path(__file__).resolve().parents[1]
for p in ('build/tomsk_py','build/tomsk_t2/py'):sys.path.insert(0,str(ROOT/p))
import shapely as S
from shapely.geometry import Polygon,Point,LineString,box
from shapely.geometry.polygon import orient
from shapely.ops import unary_union
from shapely.strtree import STRtree
from pyproj import Proj
D=ROOT/'docs/tomsk-t4';G=ROOT/'godot/game/world/tomsk'
PREP=ROOT/'build/tomsk_t4_prep';REV=PREP/'height_refinement';QA=ROOT/'build/tomsk_t4_integration';QA.mkdir(parents=True,exist_ok=True)
W,H=19827.137455,21293.931121;NX,NZ=40,43;NT=NX*NZ
tm=Proj('+proj=tmerc +lat_0=56.475 +lon_0=85 +k=1 +ellps=WGS84')
E,N=-695.647442169,.156517623
def loc(lon,lat):
    x,y=tm(lon,lat);return np.asarray(x)-E,N-np.asarray(y)
def coords(geom):
    x,z=loc([v['lon'] for v in geom],[v['lat'] for v in geom]);return np.stack([x,z],axis=-1)
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def load(p):return json.loads(p.read_text('utf-8-sig'))
def readzip(p):return json.loads(gzip.decompress(p.read_bytes()))
def jwrite(p,o):p.write_text(json.dumps(o,ensure_ascii=False,indent=2,allow_nan=False),'utf8')
def zipj(p,o):p.write_bytes(gzip.compress(json.dumps(o,ensure_ascii=False,separators=(',',':'),allow_nan=False).encode(),compresslevel=5,mtime=0))
def cell(x,z):return int(np.clip(math.floor((x+W/2)/500),0,NX-1)),int(np.clip(math.floor((z+H/2)/500),0,NZ-1))
def idof(key):
    x,z=map(int,key.split('-'));return z*NX+x
def key(i):return f'{i%NX:02}-{i//NX:02}'
def pl(g):
    if g is None or g.is_empty:return []
    if g.geom_type=='Polygon':return [g]
    return [p for a in getattr(g,'geoms',[]) for p in pl(a)]
def clean(g):
    g=S.make_valid(g) if not g.is_valid else g
    g=unary_union(pl(g));return S.set_precision(g,1e-5,mode='valid_output')
def rings(p):
    return [[[round(float(x),7),round(float(z),7)] for x,z in list(r.coords)[:-1]] for r in [p.exterior,*p.interiors]]
def property_(txt,k):
    obj=re.search(r'^'+k+r' = Packed(?:Byte|Vector2|Int32)Array\((.*?)\)$',txt,re.M)[1]
    return base64.b64decode(obj.strip('"')) if obj.startswith('"') else np.fromstring(obj,sep=',')
# Initial import copies a compact ODbL database snapshot, not arbitrary local project files.
D.mkdir(exist_ok=True)
if not (D/'buildings-attributes.json.gz').exists():
    ind=load(REV/'city/index.json');rows={}
    for k,(_,_,dig) in ind['tiles'].items():
        p=REV/'city/tiles'/(k+'.json.gz');assert sha(p)==dig;rows[k]=readzip(p)
    zipj(D/'buildings-attributes.json.gz',{'schema':ind['format'],'source_index_sha256':sha(REV/'city/index.json'),'tiles':rows})
    for k in ('city.osm.json.gz','city.manifest.json','city.overpassql','districts.manifest.json','passages.osm.json.gz','passages.manifest.json','passages.overpassql','pilot_roads.osm.json.gz','pilot_roads.manifest.json'):
        (D/k).write_bytes((PREP/'sources'/k).read_bytes())
    for name in ('matches_report.json','final_height_review.json','height_quarantine_postmatch.json','kontiki_range_replay.json','kontiki_extract_manifest.json','globfp_extract_manifest.json','overture_extract_manifest.json','audit_sample_100_final.json'):
        (D/name).write_bytes((REV/name).read_bytes())
    # Exact extraction allows redistribution of a compact, relevant ODbL source and offline matching checks.
    (D/'kontiki-tomsk-floor-candidates.json.gz').write_bytes((REV/'kontiki_tomsk_floor_candidates.json.gz').read_bytes())
    for name in ('summary.json','validation.json','foundation-check.json','height_diff_qa.json','integration-review.json'):
        (D/('accepted-'+name)).write_bytes((REV/'city'/name).read_bytes())
    # Preserve separate metadata and provenance; no nationwide partial archive or unrelated source data in repository.
    (D/'kontiki_yandex_meta.json').write_bytes((REV/'sources/kontiki_yandex_meta.json').read_bytes())
database=readzip(D/'buildings-attributes.json.gz');rows=database['tiles'];base=load(D/'accepted-summary.json')
assert sum(map(len,rows.values()))==36600
assert sha(G/'TomskBoundarySmooth.tres')==base['outline_tres_sha256']
assert sha(G/'TomskElevationSmooth.tres')==base['dem_tres_sha256']
e_txt=(G/'TomskElevationSmooth.tres').read_text('utf8')
dem=np.frombuffer(zlib.decompress(property_(e_txt,'compressed')),dtype='<f4').reshape((1377,1281))
def y_at(x,z):
    x=np.asarray(x)+W/2;z=np.asarray(z)+H/2
    i=np.clip(np.floor(x/500).astype(int),0,39);j=np.clip(np.floor(z/500).astype(int),0,42)
    u=np.clip((x-i*500)/np.minimum(500,W-i*500)*32,0,32);v=np.clip((z-j*500)/np.minimum(500,H-j*500)*32,0,32)
    a=np.minimum(u.astype(int),31);b=np.minimum(v.astype(int),31);f=u-a;g=v-b;a=a+i*32;b=b+j*32
    p=dem[b,a];q=dem[b,a+1];r=dem[b+1,a];s=dem[b+1,a+1]
    return np.where(f+g<=1,p+(q-p)*f+(r-p)*g,s+(r-s)*(1-f)+(q-s)*(1-g))-60
island=G/'TomskIsland.tres';ts=island.read_text('utf8')
wp=property_(ts,'wet_points').reshape(-1,2);wr=property_(ts,'wet_ring_offsets').astype(int);wt=property_(ts,'wet_tile_offsets').astype(int);roles=property_(ts,'wet_roles')
wet=[]
for start,end in zip(wt,wt[1:]):
    if start==end:continue
    a=[];b=[]
    for j in range(start,end):
        r=wp[wr[j]:wr[j+1]]
        if len(r)>=3:(a if roles[j]==0 else b).append(clean(Polygon(r)))
    p=unary_union(a).difference(unary_union(b))
    if not p.is_empty:wet.append(p)
wet_tree=STRtree(wet)
bank=np.frombuffer(zlib.decompress(property_(ts,'bank_compressed')),dtype='<f4').reshape(-1,3)
boff=property_(ts,'bank_offsets').astype(int)
def intersect_bank(p):
    # Only cells touching an affected footprint; bank mesh is already exposed and physical.
    minx,minz,maxx,maxz=p.bounds;a,b=cell(minx,minz);c,d=cell(maxx,maxz);inter=[];yl=[]
    for x in range(max(0,a-1),min(NX,c+2)):
        for z in range(max(0,b-1),min(NZ,d+2)):
            i=(z+1)*42+x+1
            tri=bank[boff[i]:boff[i+1]].reshape(-1,3,3)
            if not len(tri):continue
            mm=tri[:,:,[0,2]]
            mask=(mm[:,:,0].max(axis=1)>=minx)&(mm[:,:,0].min(axis=1)<=maxx)&(mm[:,:,1].max(axis=1)>=minz)&(mm[:,:,1].min(axis=1)<=maxz)
            for xz,v in zip(mm[mask],tri[mask]):
                pp=Polygon(xz)
                if pp.is_valid and pp.area>1e-7 and pp.intersects(p):
                    q=pp.intersection(p)
                    if q.area>.00001:inter.append(q);yl.extend(v[:,1].tolist())
    return unary_union(inter),yl
passdata=readzip(D/'passages.osm.json.gz')['elements'];passages=[]
for e in passdata:
    t=e['tags'];l=LineString(coords(e['geometry']));r=np.asarray(l.coords)
    if len(r)<2:continue
    d1=(r[0]-r[1]);d2=(r[-1]-r[-2]);d1/=np.linalg.norm(d1);d2/=np.linalg.norm(d2)
    extended=LineString(np.vstack([r[0]+2*d1,r,r[-1]+2*d2]))
    drive=t.get('highway')=='service' and t.get('motor_vehicle')!='no'
    width=3.8 if drive else 2.2;clearance=3.4 if drive else 2.55
    corridor=extended.buffer(width/2,cap_style=2,join_style=2)
    a=np.asarray(S.segmentize(corridor,1.0).exterior.coords);ceil=float(np.max(y_at(a[:,0],a[:,1])))+clearance+.12
    passages.append(dict(id='w'+str(e['id']),line=l,corridor=corridor,drive=drive,width=width,clearance=clearance,ceiling=ceil,tags=t,affected=[],capless=0))
pq=STRtree([p['corridor'] for p in passages])
water_review=[];steep=[];world_rows={};total_before=0;total_after=0;owner_refs=C.defaultdict(set)
# Each actual source record owns one sector, no clipping duplicates.
for k,rr in rows.items():
    out=[]
    for row in rr:
        sid=row[0]
        if row[8]>3:
            g=Polygon(row[-1][0][2][0],row[-1][0][2][1:]);pt=g.representative_point()
            steep.append({'osm_id':sid,'owner':k,'x':round(pt.x,2),'z':round(pt.y,2),'relief_m':row[8],'note':'T2 height variation; foundation extended down, horizontal top; local architectural/civil check after T5'})
        slabs=[]
        for bot,top,rrings in row[-1]:
            total_before+=1
            g=Polygon(rrings[0],rrings[1:]);original=g
            wetq=[wet[i] for i in wet_tree.query(g,predicate='intersects')]
            if wetq:
                wi=g.intersection(unary_union(wetq))
                if wi.area>.00001:
                    ba,yl=intersect_bank(wi);unsupported=wi.difference(ba)
                    if yl and row[6]<=0:bot=min(bot,min(yl)-.30)
                    if yl and top<max(yl)+.05:
                        unsupported=unsupported.union(wi.intersection(ba))
                    if unsupported.area>.0001:g=clean(g.difference(unsupported))
                    pt=wi.representative_point();water_review.append(dict(osm_id=sid,owner=k,x=pt.x,z=pt.y,wet_overlap_m2=round(wi.area,4),supported_bank_m2=round(wi.intersection(ba).area,4),clipped_unsupported_m2=round(unsupported.area,4),decision='unsupported wet sliver removed consistently from visual + collision; source footprint unchanged and recorded'))
            sl=[(bot,top,p,row[6]>0) for p in pl(g) if p.area>.02]
            for i in pq.query(g,predicate='intersects') if not g.is_empty else []:
                p=passages[int(i)];inter=p['line'].intersection(original).length
                if inter<.5:continue # adjacent buffered path must not punch a hole in unrelated buildings
                next_sl=[]
                for b,t,poly,cap in sl:
                    overlap=poly.intersection(p['corridor'])
                    if overlap.area<.01 or b>=p['ceiling']-.001:next_sl.append((b,t,poly,cap));continue
                    remain=clean(poly.difference(p['corridor']))
                    next_sl.extend((b,t,q,cap) for q in pl(remain) if q.area>.02)
                    # Preserve a horizontal upper volume only if surrounding walls actually remain.
                    upper=max(b,p['ceiling'])
                    if t-upper>.35 and remain.area>max(.25,poly.area*.04):
                        next_sl.extend((upper,t,q,True) for q in pl(clean(overlap)) if q.area>.02)
                    else:p['capless']+=1
                    p['affected'].append({'osm_id':sid,'plan_m2':round(overlap.area,4),'mapped_length_m':round(inter,3),'ceiling_y':round(upper,3)})
                sl=next_sl
            for b,t,p,cap in sl:
                if t-b>.005:
                    assert p.is_valid
                    slabs.append([round(b,3),round(t,3),rings(p),cap]);total_after+=1
        if not slabs:
            raise RuntimeError('Integration clipping removed entire source record; investigate '+sid)
        out.append(row[:-1]+[slabs])
        for _,_,rs,_ in slabs:
            p=Polygon(rs[0],rs[1:]);a,b,c,d=p.bounds;x0,z0=cell(a-.002,b-.002);x1,z1=cell(c+.002,d+.002)
            for x in range(x0,x1+1):
                for z in range(z0,z1+1):owner_refs[z*NX+x].add(idof(k))
    world_rows[k]=out
print('topology modifications',len(water_review),'wet touches,',len([p for p in passages if p['affected']]),'passages,',total_before,total_after,flush=True)
# ODbL machine-readable derivative, after the exact same wet/contact and portal operations
# used by the game. Unlike the pre-integration attributes, slabs now carry the actual
# lower/upper Y and cap flag used at runtime; original source IDs/tags remain intact.
# This export is deterministic and can be requested without rewriting gameplay meshes.
derivative_db = {
    "schema_version": 1,
    "license": "ODbL-1.0; https://opendatacommons.org/licenses/odbl/1-0/",
    "attribution": ["© OpenStreetMap contributors", "© how-old-is-this.house, 2024"],
    "source_notices": ["city.manifest.json", "passages.manifest.json", "kontiki_extract_manifest.json", "final_height_review.json"],
    "source_database_sha256": sha(D/'buildings-attributes.json.gz'),
    "t2_dem_sha256": sha(G/'TomskElevationSmooth.tres'),
    "t2_boundary_sha256": sha(G/'TomskBoundarySmooth.tres'),
    "t3_island_sha256": sha(island),
    "projection": {"definition": "+proj=tmerc +lat_0=56.475 +lon_0=85 +k=1 +ellps=WGS84", "center_east_north_m": [E,N], "world_axes": "X=east-center_east; Z=center_north-north; Y=EGM2008-60m", "sector_size_m": 500, "grid_columns_rows": [NX,NZ], "extent_xz_m": [W,H]},
    "row_fields": ["osm_id","parent_osm_id","type","is_part","height_source","above_ground_height_m","source_min_height_m","datum_anchor_y_m","footprint_relief_m","source_tags_and_height_provenance","district","estimate_support_count","slabs"],
    "slab_fields": ["bottom_abs_y_m","top_abs_y_m","rings_xz_m_outer_then_holes_implicit_close","emit_lower_face"],
    "geometry_note": "Post-T3 wet/contact clipping and twelve mapped T4 provisional passages exactly as used for triangulation; wall/roof elevations not survey. The lower-face flag records raised/portal slabs; ordinary foundations extend into terrain without a lower shell. No external roof imagery. Geometry is world metres before GPU float32 pack encoding.",
    "records": sum(map(len,world_rows.values())),
    "prisms": total_after,
    "tiles": world_rows,
}
zipj(D/'buildings-integrated.odbl.json.gz',derivative_db)
if '--export-derivative-db-only' in sys.argv:
    print('ODbL derivative export',derivative_db['records'],derivative_db['prisms'],sha(D/'buildings-integrated.odbl.json.gz'),flush=True)
    sys.exit(0)

# Validate relevant passages and capture deterministic centerline fixture from valid land.
ps=[]
all_poly=[];row_lookup=[]
for k,rr in world_rows.items():
    for row in rr:
        for bot,top,rg,cap in row[-1]:
            pp=Polygon(rg[0],rg[1:]);all_poly.append(pp);row_lookup.append((row[0],bot,top,k,cap))
tree=STRtree(all_poly)
# Independent serialized polygon/prism gate after gameplay water and portal cuts.
# Contact tolerances match the accepted T4 preparation; preserve sub-threshold data for later T5 quality review.
contacts=[];bad=[];max_area=0.;max_volume=0.
for i,g in enumerate(all_poly):
    assert g.is_valid and g.area>.019
    a,lo,hi,k,_=row_lookup[i]
    for j in tree.query(g,predicate='intersects'):
        if j<=i:continue
        b,l,u,kk,_=row_lookup[j];dep=min(hi,u)-max(lo,l)
        if dep<=.002:continue
        intr=g.intersection(all_poly[j]);area=intr.area
        if area<=.000001:continue
        pt=intr.representative_point();max_area=max(max_area,area);max_volume=max(max_volume,area*dep)
        r={'osm_ids':[a,b],'owners':[k,kk],'x':round(pt.x,4),'z':round(pt.y,4),'plan_overlap_m2':area,'vertical_overlap_m':dep}
        contacts.append(r)
        if area>.003:bad.append(r)
postqa=dict(current_t3_sha256=sha(island),source_database_sha256=sha(D/'buildings-attributes.json.gz'),sampled_prisms=len(all_poly),all_rings_valid=True,volume_overlap_gate_m2=.003,vertical_gate_m=.002,failures=bad,residual_contacts=contacts,max_plan_overlap_m2=max_area,max_overlap_volume_m3=max_volume)
jwrite(D/'post-geometry-audit.json',postqa)
assert not bad,('Post-T4 overlaps over tolerance',bad[:4])
def open_at(x,z,clearance):
    y=float(y_at(x,z));pt=Point(x,z)
    for i in tree.query(pt,predicate='intersects'):
        sid,b,t,k,cap=row_lookup[i]
        if b<y+clearance-.02 and t>y+.05:return False
    return True
for p in passages:
    l=p['line'];a=np.asarray(l.coords);head=a[0];tail=a[-1];delta=tail-head;direct=float(np.linalg.norm(delta));cu=delta/max(direct,.00001)
    straight=l.length/max(direct,.00001);start=head-cu*3.5;end=tail+cu*3.5
    samples=np.linspace(start,end, max(5,int(np.linalg.norm(end-start))));grades=(float(y_at(*end))-float(y_at(*start)))/float(np.linalg.norm(end-start))
    free=all(open_at(x,z,2.1 if p['drive'] else 1.8) for x,z in samples)
    ps.append({'osm_way':p['id'],'source_tags':p['tags'],'width_m_provisional':p['width'],'clearance_m_provisional':p['clearance'],'ceiling_y':round(p['ceiling'],3),'straightness_ratio':straight,'center_route_start':start.tolist(),'center_route_end':end.tolist(),'grade_approx':round(grades,4),'center_route_unblocked':free,'drive_candidate':p['drive'],'affected':p['affected'],'uncapped_passage_slabs':p['capless'],'review':'No documented width or maxheight; provisional whitebox only. Access restrictions preserved in source metadata; T5 roads/QA must check.'})
jwrite(D/'integration-review.json',dict(steep_footprints=steep,water_contacts=water_review,passes=ps,accepted_base_index_sha256=database['source_index_sha256'],current_t3_sha256=sha(island),current_dem_sha256=sha(G/'TomskElevationSmooth.tres'),current_outline_sha256=sha(G/'TomskBoundarySmooth.tres')))
# Additional independent queue of raw source IDs/coordinates; T5 roads have not yet been profiled.
remainder=[];large=[];raised=[];centers={}
for k,rr in world_rows.items():
    for row in rr:
        poly=Polygon(row[-1][0][2][0],row[-1][0][2][1:]);pt=poly.representative_point();loc={'osm_id':row[0],'owner':k,'x':round(pt.x,3),'z':round(pt.y,3),'height_m':row[5],'height_source':row[4]};centers[row[0]]=loc
        if row[4].startswith('estimate'):remainder.append(loc)
        p=row[9].get('t4_height_refinement')
        if p and abs(row[5]-p['old_height_m'])>12:large.append(dict(loc,old_height_m=p['old_height_m'],new_height_m=row[5],external_id=p['reference_id']))
        if row[6]>0:raised.append(dict(loc,min_height_m=row[6]))
quarantine=[]
for q in load(D/'height_quarantine_postmatch.json'):
    if q['osm_id'] in centers:quarantine.append(dict(centers[q['osm_id']],reasons=q['reasons'],candidate_height_m=q['candidate']['height_m']))
zipj(D/'deferred-height-review.json.gz',dict(remainder_estimates=remainder,quarantined_external=quarantine,large_height_changes=large,explicitly_raised_parts=raised))
jwrite(D/'quality-backlog.json',dict(steep_footprints=steep,water_contacts=water_review,provisional_passages=ps,explicitly_raised_parts=raised,residual_volume_contacts=contacts,geometry_counts={'buildings':sum(map(len,world_rows.values())),'prisms':len(all_poly),'height_estimates':len(remainder),'large_height_changes':len(large),'quarantined_external':len(quarantine)},known_complex_example={'osm_id':'w126187987','x':3885.010069,'z':-5042.742066,'issue':'Whole outline uses declared max 19 floors; public info indicates 12/16/19 sections. T5+ geometric review must split only when source or independent measurements justify it.'},required_next='After T5 road support geometry: verify road/building clearance, bridges, banks, intersections, all visible joins, physical collision agreement and full map local outliers before facade or texture work. No global ground flattening.'))
if '--audit-only' in sys.argv:
    print('AUDIT-ONLY post geometry',len(all_poly),'prisms',len(bad),'overlap failures; game pack unchanged',flush=True)
    sys.exit(0)
# Pre-bake Godot-winding indexed faces in local 500m sector origin. Same geometry for visual and physics.
def mesh_for(k,rr):
    cx,cz=map(int,k.split('-'));x0=cx*500-W/2;z0=cz*500-H/2;arr=[];roof_err=0
    def add(v,up=0):
        v=np.array(v,dtype=np.float64,copy=True).reshape(-1,3,3)
        v[:,:,0]-=x0;v[:,:,2]-=z0;v=v.astype(np.float32).astype(np.float64)
        n=np.cross(v[:,1]-v[:,0],v[:,2]-v[:,0]);sz=np.linalg.norm(n,axis=1);ok=sz>1e-6;v=v[ok];n=n[ok]/sz[ok,None]
        if up:
            reverse=n[:,1]*up<0;v[reverse]=v[reverse][:,[2,1,0]];n[reverse]*=-1
        if len(v):arr.append(np.concatenate([v[:,[2,1,0],:],np.repeat(n[:,None,:],3,axis=1)],axis=2).reshape(-1,6).astype('<f4'))
    for row in rr:
        for bot,top,rg,cap in row[-1]:
            p=orient(Polygon(rg[0],rg[1:]),sign=1);t=S.constrained_delaunay_triangles(p);err=abs(S.area(t)-p.area);roof_err=max(err,roof_err);assert err<max(.005,p.area*1e-8),(row[0],err)
            tri=np.array([list(tr.exterior.coords)[:3] for tr in t.geoms]);v=np.empty(tri.shape[:2]+(3,));v[:,:,0]=tri[:,:,0];v[:,:,1]=top;v[:,:,2]=tri[:,:,1];add(v,1)
            if cap:
                u=v.copy();u[:,:,1]=bot;add(u,-1)
            for ring in [p.exterior,*p.interiors]:
                a=np.asarray(ring.coords)[:-1];b=np.roll(a,-1,axis=0);ab=np.c_[a[:,0],np.full(len(a),bot),a[:,1]];bb=np.c_[b[:,0],np.full(len(b),bot),b[:,1]];at=ab.copy();bt=bb.copy();at[:,1]=top;bt[:,1]=top
                add(np.stack([bb,ab,at],axis=1));add(np.stack([bb,at,bt],axis=1))
    flat=np.concatenate(arr);vert,ix=np.unique(flat,axis=0,return_inverse=True);ix=ix.reshape(-1).astype('<u4')
    tri=vert[ix,:3].astype(np.float64).reshape(-1,3,3);nn=vert[ix[::3],3:];n=np.cross(tri[:,2]-tri[:,0],tri[:,1]-tri[:,0]);sz=np.linalg.norm(n,axis=1);keep=sz>1e-7;assert np.min(np.sum(n[keep]*nn[keep],axis=1)/sz[keep])>.99
    ix=ix.reshape(-1,3)[keep].reshape(-1)
    raw=struct.pack('<4sIIIdd',b'T4M1',1,len(vert),len(ix),x0,z0)+vert[:,:3].astype('<f4').tobytes()+vert[:,3:].astype('<f4').tobytes()+ix.tobytes()
    return raw,gzip.compress(raw,compresslevel=5,mtime=0),len(ix)//3,len(vert),roof_err
offsets=[0];refs=[]
for i in range(NT):
    refs+=sorted(owner_refs[i]);offsets.append(len(refs))
HEADER=32;DESC=24;ds=HEADER+DESC*NT+(NT+1)*4+len(refs)*4;buf=bytearray();descs=[];per={};worst=0
for i in range(NT):
    k=key(i)
    if k not in world_rows:descs.append(struct.pack('<Q4I',0,0,0,0,0));continue
    raw,packed,tris,verts,err=mesh_for(k,world_rows[k]);worst=max(worst,err)
    descs.append(struct.pack('<Q4I',ds+len(buf),len(packed),len(raw),tris,verts));buf.extend(packed)
    per[k]=dict(compressed_bytes=len(packed),raw_bytes=len(raw),triangles=tris,vertices=verts,sha256=hashlib.sha256(packed).hexdigest())
head=struct.pack('<4s7I',b'T4B1',1,NX,NZ,NT,len(refs),DESC,ds)
file=G/'TomskBuildings.t4b'
file.write_bytes(head+b''.join(descs)+np.asarray(offsets,dtype='<u4').tobytes()+np.asarray(refs,dtype='<u4').tobytes()+buf)
summary=dict(source_database_sha256=sha(D/'buildings-attributes.json.gz'),accepted_source_index_sha256=database['source_index_sha256'],current_t3_sha256=sha(island),current_t2_sha256=sha(G/'TomskElevationSmooth.tres'),current_outline_sha256=sha(G/'TomskBoundarySmooth.tres'),pack_sha256=sha(file),pack_bytes=file.stat().st_size,format='T4B1 little endian: 32B magic/version/cols/rows/tile_count/ref_count/desc_size/payload_start; 24B per tile offset u64, gzip_size/raw_size/triangles/vertices u32; CSR u32 offsets, u32 owner IDs; gzip T4M1 payloads',records=sum(map(len,world_rows.values())),tiles=len(per),triangles=sum(p['triangles'] for p in per.values()),vertices=sum(p['vertices'] for p in per.values()),input_prisms=total_before,game_prisms=total_after,source_height_counts=base['height_sources'],actual_wet_contacts=len(water_review),actual_passages_with_whitebox_cut=len([p for p in passages if p['affected']]),steep_footprints=len(steep),roof_triangulation_max_m2_error=worst,owners=per)
jwrite(D/'pack-manifest.json',summary)
# Compact diagnostic fixtures (not runtime gameplay data) use exact projected roof/courtyard of accepted source.
p0=load(REV/'pilot/physics-probes.json') if (REV/'pilot/physics-probes.json').exists() else {'roof':['15-20','r9978203',-1941.6729359220158,49.039,-597.2262149999999,3187.1245834],'courtyard':['15-20','r9978203',-1971.0504661571263,49.039,-601.05599,712.9614585]}
driveable=sorted([p for p in ps if p['drive_candidate'] and p['center_route_unblocked'] and p['affected']],key=lambda p:(p['straightness_ratio'],abs(p['grade_approx'])))
jwrite(D/'test-fixtures.json',dict(roof=p0['roof'],courtyard=p0['courtyard'],provisional_drive_passages=driveable))
print('pack',len(per),'tiles',summary['triangles'],'triangles',file.stat().st_size,'bytes',flush=True)
