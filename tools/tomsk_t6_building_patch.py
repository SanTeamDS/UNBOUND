"""T6 evidence-backed localized building mesh correction. Stages only.

Reads the frozen T4 integrated ODbL database and independently reviewed,
source-ID-specific T6 corrections. Only affected owner meshes are rebuilt;
unaffected gzip payloads are byte-identical. No guessed supports, raised
heights, ground cuts or bridge decks. The original source rows remain in
docs/tomsk-t4 and in the correction manifest.
"""
from pathlib import Path
import argparse,base64,gzip,hashlib,json,math,struct,collections,sys
import numpy as np
ROOT=Path(__file__).resolve().parents[1]
for p in ('build/tomsk_py','build/tomsk_t2/py'):sys.path.insert(0,str(ROOT/p))
import shapely as S
from shapely.geometry import Polygon
from shapely.geometry.polygon import orient
from shapely.ops import unary_union
NX,NZ=40,43;NT=NX*NZ;W,H=19827.137455,21293.931121
G=ROOT/'godot/game/world/tomsk';D=ROOT/'docs/tomsk-t6';STAGE=ROOT/'build/tomsk_t6_integration'
BASE_SHA='30031022a51e2f35b807cd8592b12452f97f6b2fe53acce10c25f0c3aed242c9'
def sha(p):return hashlib.sha256(Path(p).read_bytes()).hexdigest()
def js(p):return json.loads(Path(p).read_text('utf8'))
def gzj(p):return json.loads(gzip.decompress(Path(p).read_bytes()))
def jwrite(p,o):Path(p).write_text(json.dumps(o,ensure_ascii=False,indent=2,allow_nan=False)+'\n','utf8')
def zipj(p,o):Path(p).write_bytes(gzip.compress(json.dumps(o,ensure_ascii=False,separators=(',',':'),allow_nan=False).encode(),compresslevel=5,mtime=0))
def cell(x,z):return int(np.clip(math.floor((x+W/2)/500),0,NX-1)),int(np.clip(math.floor((z+H/2)/500),0,NZ-1))
def idof(key):x,z=map(int,key.split('-'));return z*NX+x
def key(i):return f'{i%NX:02}-{i//NX:02}'
def poly(rr):return Polygon(rr[0],rr[1:])
def union_rings(rr):return unary_union([poly(x) for x in rr])
def area_delta(a,b):return float(a.symmetric_difference(b).area)
def slab_mode(s):return s[4] if len(s)>4 else 'solid'
def baked_slab(b,t,r,cap,mode='solid'):return [b,t,r,cap,mode]

def mesh_for(k,rr):
    cx,cz=map(int,k.split('-'));x0=cx*500-W/2;z0=cz*500-H/2;arr=[];roof_err=0
    def add(v,up=0):
        v=np.array(v,dtype=np.float64,copy=True).reshape(-1,3,3)
        v[:,:,0]-=x0;v[:,:,2]-=z0;v=v.astype(np.float32).astype(np.float64)
        n=np.cross(v[:,1]-v[:,0],v[:,2]-v[:,0]);sz=np.linalg.norm(n,axis=1);ok=sz>1e-6
        v=v[ok];n=n[ok]/sz[ok,None]
        if up:
            reverse=n[:,1]*up<0;v[reverse]=v[reverse][:,[2,1,0]];n[reverse]*=-1
        if len(v):arr.append(np.concatenate([v[:,[2,1,0],:],np.repeat(n[:,None,:],3,axis=1)],axis=2).reshape(-1,6).astype('<f4'))
    for row in rr:
        for s in row[-1]:
            bot,top,rg,cap=s[:4]
            p=orient(poly(rg),sign=1);t=S.constrained_delaunay_triangles(p);err=abs(S.area(t)-p.area)
            roof_err=max(err,roof_err);assert err<max(.005,p.area*1e-8),(row[0],err)
            tri=np.array([list(tr.exterior.coords)[:3] for tr in t.geoms])
            v=np.empty(tri.shape[:2]+(3,));v[:,:,0]=tri[:,:,0];v[:,:,1]=top;v[:,:,2]=tri[:,:,1];add(v,1)
            if slab_mode(s)=='roof_surface_only':continue # no invented walls/cap/post
            if cap:
                u=v.copy();u[:,:,1]=bot;add(u,-1)
            for ring in [p.exterior,*p.interiors]:
                a=np.asarray(ring.coords)[:-1];b=np.roll(a,-1,axis=0)
                ab=np.c_[a[:,0],np.full(len(a),bot),a[:,1]];bb=np.c_[b[:,0],np.full(len(a),bot),b[:,1]]
                at=ab.copy();bt=bb.copy();at[:,1]=top;bt[:,1]=top
                add(np.stack([bb,ab,at],axis=1));add(np.stack([bb,at,bt],axis=1))
    if not arr:return None
    flat=np.concatenate(arr);vert,ix=np.unique(flat,axis=0,return_inverse=True);ix=ix.reshape(-1).astype('<u4')
    tri=vert[ix,:3].astype(np.float64).reshape(-1,3,3);nn=vert[ix[::3],3:]
    n=np.cross(tri[:,2]-tri[:,0],tri[:,1]-tri[:,0]);sz=np.linalg.norm(n,axis=1);keep=sz>1e-7
    assert np.min(np.sum(n[keep]*nn[keep],axis=1)/sz[keep])>.99
    ix=ix.reshape(-1,3)[keep].reshape(-1)
    raw=struct.pack('<4sIIIdd',b'T4M1',1,len(vert),len(ix),x0,z0)+vert[:,:3].astype('<f4').tobytes()+vert[:,3:].astype('<f4').tobytes()+ix.tobytes()
    return raw,gzip.compress(raw,compresslevel=5,mtime=0),len(ix)//3,len(vert),roof_err

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--base-pack',type=Path,default=G/'TomskBuildings.t4b')
    parser.add_argument('--corrections',type=Path,default=D/'building-corrections.json')
    parser.add_argument('--out',type=Path,default=STAGE)
    a=parser.parse_args();a.out.mkdir(parents=True,exist_ok=True)
    assert sha(a.base_pack)==BASE_SHA,'Use the frozen c1ff1b8 baseline pack; never apply T6 twice'
    proposals=js(a.corrections);baseline=gzj(ROOT/'docs/tomsk-t4/buildings-integrated.odbl.json.gz')
    actions={r['osm_id']:r for r in proposals['corrections']};assert len(actions)==len(proposals['corrections'])
    changed=set();done=[];rows={};quarantined=[]
    for owner,rr in baseline['tiles'].items():
        out=[]
        for row in rr:
            sid=row[0]
            if sid not in actions:
                out.append(row);continue
            c=actions[sid];assert owner==c['owner'];changed.add(owner)
            old=row[-1];assert len(old)==len(c['source_geometry_original_prisms_for_reproducibility'])
            for s,p in zip(old,c['source_geometry_original_prisms_for_reproducibility']):
                assert abs(s[0]-p['bottom_abs_y_m'])<1e-7 and abs(s[1]-p['top_abs_y_m'])<1e-7
                assert area_delta(poly(s[2]),poly(p['rings_xz']))<1e-6
            mode=c['action'];new=[]
            if mode=='open_roof_surface_only':
                for p in c['roof_surfaces']:
                    if p['geometry_check']['penetrating_ground_gt_0_02m_samples']>0:
                        quarantined.append({'osm_id':sid,'reason':'source roof surface actually penetrates terrain; no guessed raise','top_abs_y_m':p['top_abs_y_m'],'rings_xz':p['rings_xz']});continue
                    y=float(p['top_abs_y_m']);new.append(baked_slab(y,y,p['rings_xz'],False,'roof_surface_only'))
                if new:out.append(row[:-1]+[new])
            elif mode=='quarantine_above_ground':
                quarantined.append({'osm_id':sid,'reason':'negative-layer explicit below-ground source; above-ground box unsupported; no excavation'})
            elif mode in ('split_spans_unresolved','remove_documented_demolished_span'):
                assert len(old)==1
                b,t,r,cap=old[0]
                span=union_rings(c['span_polygon_xz']);ends=union_rings(c['preserve_remnants_geometry_xz'])
                assert area_delta(poly(r),span.union(ends))<1e-6 and span.intersection(ends).area<1e-6
                new=[baked_slab(b,t,x,cap) for x in c['preserve_remnants_geometry_xz']]
                if new:out.append(row[:-1]+[new])
                quarantined.append({'osm_id':sid,'reason':('documented demolished span; retain side remnants' if mode=='remove_documented_demolished_span' else 'known elevated central span, unverified height/clearance; ground-solid false prism removed, no invented overhead deck'),'span_polygon_xz':c['span_polygon_xz'],'side_remnants_geometry_xz':c['preserve_remnants_geometry_xz']})
            else:raise ValueError(mode)
            done.append({'osm_id':sid,'owner':owner,'action':mode,'original_prisms':len(old),'new_surfaces_or_prisms':len(new),'original_plan_sum_m2':sum(poly(s[2]).area for s in old),'new_plan_sum_m2':sum(poly(s[2]).area for s in new)})
        if out:rows[owner]=out
    assert len(done)==len(actions)
    refs=collections.defaultdict(set)
    for k,rr in rows.items():
        for row in rr:
            for slab in row[-1]:
                p=poly(slab[2]);assert p.is_valid and p.area>1e-8
                a0,b0,c0,d0=p.bounds;x0,z0=cell(a0-.002,b0-.002);x1,z1=cell(c0+.002,d0+.002)
                for x in range(x0,x1+1):
                    for z in range(z0,z1+1):refs[z*NX+x].add(idof(k))
    offsets=[0];ref=[]
    for i in range(NT):ref+=sorted(refs[i]);offsets.append(len(ref))
    old=a.base_pack.read_bytes();m,v,nx,nz,nt,nr,ds,payload=struct.unpack_from('<4s7I',old)
    assert (m,v,nx,nz,nt,ds)==(b'T4B1',1,NX,NZ,NT,24)
    desc=[struct.unpack_from('<Q4I',old,32+24*i) for i in range(NT)]
    start=32+24*NT+(NT+1)*4+len(ref)*4;buf=bytearray();newdesc=[];owners={};changed_report=[]
    for i,d in enumerate(desc):
        k=key(i)
        if k not in changed:
            if d[0]:
                off,sz,rawsz,tris,nv=d;chunk=old[off:off+sz]
            else:chunk=None
        elif k in rows:
            result=mesh_for(k,rows[k]);chunk=None
            if result:raw,chunk,tris,nv,err=result;rawsz=len(raw)
            changed_report.append({'owner':k,'before_triangles':d[3],'after_triangles':0 if not chunk else tris})
        else:chunk=None;changed_report.append({'owner':k,'before_triangles':d[3],'after_triangles':0})
        if chunk:
            newdesc.append(struct.pack('<Q4I',start+len(buf),len(chunk),rawsz,tris,nv));buf.extend(chunk)
            owners[k]={'triangles':tris,'vertices':nv,'payload_sha256':hashlib.sha256(chunk).hexdigest(),'changed':k in changed}
        else:newdesc.append(struct.pack('<Q4I',0,0,0,0,0))
    header=struct.pack('<4s7I',b'T4B1',1,NX,NZ,NT,len(ref),24,start);p=a.out/'TomskBuildings.t4b'
    p.write_bytes(header+b''.join(newdesc)+np.asarray(offsets,dtype='<u4').tobytes()+np.asarray(ref,dtype='<u4').tobytes()+buf)
    derivative={'schema_version':2,'license':baseline['license'],'attribution':baseline['attribution'],'baseline_database_sha256':sha(ROOT/'docs/tomsk-t4/buildings-integrated.odbl.json.gz'),'correction_manifest_sha256':sha(a.corrections),'original_source_preserved':'docs/tomsk-t4/buildings-integrated.odbl.json.gz and building-corrections.json','slab_fields':['bottom_abs_y_m','top_abs_y_m','rings_xz','emit_lower_face','optional_surface_mode'],'projection':baseline['projection'],'tiles':rows,'quarantine_records':quarantined}
    zipj(a.out/'buildings-t6-integrated.odbl.json.gz',derivative)
    report={'baseline_pack_sha256':BASE_SHA,'new_pack_sha256':sha(p),'correction_manifest_sha256':sha(a.corrections),'actions':dict(collections.Counter(x['action'] for x in done)),'owner_sectors':len(owners),'affected_owner_count':len(changed),'unchanged_payload_count':sum(not x['changed'] for x in owners.values()),'triangles':sum(x['triangles'] for x in owners.values()),'vertices':sum(x['vertices'] for x in owners.values()),'refs':len(ref),'changed_owners':changed_report,'corrections':done,'quarantine_records':quarantined,'owners':owners,'policy':'Surface-only roofs do not invent grounded walls/undersides; known demolished spans removed and other unmeasured elevated central spans omitted as unresolved, side remnants preserved as baseline; no false excavation or height raise.'}
    jwrite(a.out/'building-patch-validation.json',report)
    print(json.dumps({k:v for k,v in report.items() if not isinstance(v,(list,dict))},indent=2))
if __name__=='__main__':main()
