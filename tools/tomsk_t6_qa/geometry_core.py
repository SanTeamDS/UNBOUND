"""Independent T6 preflight geometry, not a game asset or terrain generator.

Read-only packed resource decoder, precise physical surface query and T4B1
mesh iterator. Points are XZ world metres; Y = EGM2008 - 60. No web/network.
Use the project-local Python dependencies, do not import the generating code.
"""
from pathlib import Path
import base64,zlib,re,struct,gzip,json,hashlib,sys
import numpy as np
import shapely as S
from shapely.geometry import Polygon

ROOT=Path(__file__).resolve().parents[2]
DATA=ROOT/"godot/game/world/tomsk"
OUT=ROOT/"build/tomsk_t6_preflight"; OUT.mkdir(parents=True,exist_ok=True)
W=19827.137455; D=21293.931121; TILE=500.; SIDE=32
COLS=40; ROWS=43; DATUM=60.; SEA=5.
ORIGIN=np.array([-W/2,-D/2]); FINE_ORIGIN=ORIGIN-TILE
FINE=62.5; FC=336; FR=360

def sha(path):return hashlib.sha256(Path(path).read_bytes()).hexdigest()
def read_text(name):return (DATA/name).read_text('utf-8-sig')
def prop(text,key):
    return re.search(r'^'+re.escape(key)+r' = Packed(?:Byte|Vector2|Int32)Array\((.*?)\)$',text,re.M)[1]
def bytes_prop(text,key):return base64.b64decode(prop(text,key).strip('"'))
def ints(text,key):return np.fromstring(prop(text,key),sep=',',dtype=np.int64)
def coords(text,key):return np.fromstring(prop(text,key),sep=',',dtype=np.float64).reshape(-1,2)
def tris(text,key):return np.frombuffer(zlib.decompress(bytes_prop(text,key)),dtype='<f4').reshape(-1,3,3).astype(np.float64)
def read_json(path):return json.loads(Path(path).read_text('utf8'))
def read_zip(path):return json.loads(gzip.decompress(Path(path).read_bytes()))
def write_json(path,o):
    Path(path).write_text(json.dumps(o,ensure_ascii=False,indent=2,allow_nan=False,default=lambda v:v.item() if isinstance(v,np.generic) else str(v))+'\n','utf8')
def cell_coords(points):
    v=np.asarray(points,dtype=np.float64).reshape(-1,2)
    return np.floor((v-ORIGIN)/TILE).astype(np.int32)
def valid_cells(c):return (c[:,0]>=0)&(c[:,0]<COLS)&(c[:,1]>=0)&(c[:,1]<ROWS)
def cell_ids(c):return c[:,1]*COLS+c[:,0]
def as_geom(x):
    p=Polygon(x)
    return S.make_valid(p) if not p.is_valid else p
def scalar(v):
    return float(v) if np.isfinite(v) else None

class MeshHeightIndex:
    """Independent AABB spatial grid; every overlapping cell gets a triangle.
    Query returns exact planar interpolation at a requested XY (not nearest
    vertex or a fake floor). Degenerate vertical projection has no vertical
    support at positive-area XY; separate wall queries handle such surfaces.
    """
    def __init__(self,triangles,margin=.002):
        a=np.asarray(triangles,dtype=np.float64).reshape(-1,3,3)
        xy=a[:,:,[0,2]]
        u=xy[:,1]-xy[:,0]; v=xy[:,2]-xy[:,0]
        den=u[:,0]*v[:,1]-u[:,1]*v[:,0]
        ok=np.abs(den)>1e-10
        self.tri=a[ok];self.xy=xy[ok];self.u=u[ok];self.v=v[ok];self.den=den[ok]
        self.count=len(self.tri);self.degenerate=int((~ok).sum())
        if self.count==0:
            self.offsets=np.zeros(FC*FR+1,dtype=np.int64);self.refs=np.array([],np.int32)
            return
        lo=np.floor((self.xy.min(axis=1)-FINE_ORIGIN-margin)/FINE).astype(np.int32)
        hi=np.floor((self.xy.max(axis=1)-FINE_ORIGIN+margin)/FINE).astype(np.int32)
        lo=np.maximum(lo,0);hi=np.minimum(hi,[FC-1,FR-1])
        span=hi-lo
        ids=[];refs=[]
        for j in range(max(0,int(span[:,1].max()))+1):
            for i in range(max(0,int(span[:,0].max()))+1):
                k=np.flatnonzero((span[:,0]>=i)&(span[:,1]>=j))
                if len(k):
                    x=lo[k,0]+i;z=lo[k,1]+j
                    ids.append(z*FC+x);refs.append(k.astype(np.int32))
        if not ids:
            self.offsets=np.zeros(FC*FR+1,dtype=np.int64);self.refs=np.array([],np.int32);return
        idx=np.concatenate(ids);ref=np.concatenate(refs)
        counts=np.bincount(idx,minlength=FC*FR)
        self.offsets=np.r_[0,np.cumsum(counts)]
        self.refs=ref[np.argsort(idx,kind='stable')]
    def query(self,points,below=None,mode='max',tolerance=1e-8):
        """Return max/min of intersected projected triangles, or NaN. Optional
        per-point upper limit filters surfaces above an expected lower cap.
        """
        p=np.asarray(points,dtype=np.float64).reshape(-1,2)
        out=np.full(len(p),np.nan)
        if not len(p) or not self.count:return out
        if below is not None: cap=np.broadcast_to(np.asarray(below,dtype=float),len(p))
        c=np.floor((p-FINE_ORIGIN)/FINE).astype(np.int32)
        ok=(c[:,0]>=0)&(c[:,0]<FC)&(c[:,1]>=0)&(c[:,1]<FR)
        original=np.flatnonzero(ok)
        ids=c[ok,1]*FC+c[ok,0]
        order=np.argsort(ids,kind='stable');ids=ids[order];original=original[order]
        splits=np.r_[0,np.flatnonzero(np.diff(ids))+1,len(ids)]
        for s,e in zip(splits[:-1],splits[1:]):
            if s==e:continue
            k=ids[s];r=self.refs[self.offsets[k]:self.offsets[k+1]]
            if not len(r):continue
            a=self.xy[r,0];u=self.u[r];v=self.v[r];den=self.den[r]
            ty=self.tri[r,:,1]
            batch=max(1,min(512,600000//len(r)))
            for first in range(s,e,batch):
                ii=original[first:min(first+batch,e)];q=p[ii]
                w=q[:,None,:]-a[None,:,:]
                x=(w[:,:,0]*v[:,1]-w[:,:,1]*v[:,0])/den
                z=(u[:,0]*w[:,:,1]-u[:,1]*w[:,:,0])/den
                hit=(x>=-tolerance)&(z>=-tolerance)&(x+z<=1+tolerance)
                h=ty[:,0]+x*(ty[:,1]-ty[:,0])+z*(ty[:,2]-ty[:,0])
                if below is not None:hit&=h<=cap[ii,None]
                present=hit.any(axis=1)
                if mode=='max':best=np.max(np.where(hit,h,-np.inf),axis=1)
                elif mode=='min':best=np.min(np.where(hit,h,np.inf),axis=1)
                else:raise ValueError(mode)
                out[ii[present]]=best[present]
        return out

class Surfaces:
    """Read T2 and actual T3 mesh. Unlike runtime height_at(), physical()
    checks true emitted geometry on clipped cells, even when wet mask would
    hide an error. Supports are triangle surfaces; ocean/water are not solid.
    """
    def __init__(self,use_t5_bridge=False):
        de=read_text('TomskElevationSmooth.tres');bd=read_text('TomskBoundarySmooth.tres');isl=read_text('TomskIsland.tres')
        self.elev=np.frombuffer(zlib.decompress(bytes_prop(de,'compressed')),dtype='<f4').reshape(1377,1281).astype(float)-DATUM
        self.flags=np.frombuffer(bytes_prop(isl,'flags'),dtype=np.uint8).copy()
        self.modified=np.frombuffer(bytes_prop(isl,'modified_tiles'),dtype=np.uint8)
        self.city=as_geom(coords(bd,'ring'));self.shore=as_geom(coords(isl,'shore_ring'))
        self.city_probes=coords(bd,'probes')
        old=tris(bd,'compressed');old_off=ints(bd,'offsets')//3
        dry=tris(isl,'dry_compressed');dry_off=ints(isl,'dry_offsets')//3
        self.bridge_deck=None;self.bridge_sectors={};self.bridge_hash=None
        if use_t5_bridge and (DATA/'TomskBridgeData.tres').exists():
            bt=read_text('TomskBridgeData.tres');keys=ints(bt,'tile_ids')
            patch=tris(bt,'patch_compressed');off=ints(bt,'patch_offsets')//3
            deck=tris(bt,'deck_compressed')
            self.bridge_sectors={int(k):patch[off[i]:off[i+1]] for i,k in enumerate(keys)}
            self.bridge_deck=MeshHeightIndex(deck)
            self.bridge_hash=sha(DATA/'TomskBridgeData.tres')
            self.flags[keys]=2
        partial=[]
        for i in np.flatnonzero(self.flags==2):
            if i in self.bridge_sectors:
                partial.append(self.bridge_sectors[int(i)])
            else:
                a,off=(dry,dry_off) if self.modified[i]!=0 else (old,old_off)
                partial.append(a[off[i]:off[i+1]])
        self.partial=MeshHeightIndex(np.concatenate(partial) if partial else np.empty((0,3,3)))
        self.coast=MeshHeightIndex(tris(isl,'coast_compressed'));self.bank=MeshHeightIndex(tris(isl,'bank_compressed'));self.water=MeshHeightIndex(tris(isl,'water_compressed'))
        self.dry_mesh_stats={'partial_tris':self.partial.count,'coast_tris':self.coast.count,'bank_tris':self.bank.count,'water_tris':self.water.count,'full_cells':int((self.flags==1).sum()),'clipped_cells':int((self.flags==2).sum())}
        wp=coords(isl,'wet_points');wr=ints(isl,'wet_ring_offsets');wo=ints(isl,'wet_tile_offsets');roles=np.frombuffer(bytes_prop(isl,'wet_roles'),np.uint8)
        parts=[]
        for a,b in zip(wo[:-1],wo[1:]):
            if a==b:continue
            outer=[];inner=[]
            for j in range(a,b):
                xy=wp[wr[j]:wr[j+1]]
                if len(xy)>=3:(outer if roles[j]==0 else inner).append(as_geom(xy))
            g=S.union_all(outer).difference(S.union_all(inner))
            if not g.is_empty:parts.append(g)
        self.wet=S.union_all(parts)
        self.hashes={k:sha(DATA/k) for k in ('TomskElevationSmooth.tres','TomskBoundarySmooth.tres','TomskIsland.tres')}
        if self.bridge_hash is not None:self.hashes['TomskBridgeData.tres']=self.bridge_hash
        # Projected axes include the true shorter last tile.
        def axis(length):return np.r_[np.concatenate([np.linspace(c*TILE,min((c+1)*TILE,length),SIDE+1)[:-1] for c in range(int(np.ceil(length/TILE)))]),length]-length/2
        self.gx=axis(W);self.gz=axis(D)
    def grid(self,points):
        p=np.asarray(points,dtype=float).reshape(-1,2);v=p-ORIGIN
        c=np.floor(v/TILE).astype(int);c=np.clip(c,[0,0],[COLS-1,ROWS-1])
        span=np.minimum(TILE,[W,D]-c*TILE)
        uv=np.clip((v-c*TILE)/span*SIDE,0,SIDE);q=np.minimum(np.floor(uv).astype(np.int64),SIDE-1)
        f=uv-q;q=q+c*SIDE;i,j=q[:,0],q[:,1]
        a=self.elev[j,i];b=self.elev[j,i+1];c=self.elev[j+1,i];d=self.elev[j+1,i+1]
        x,z=f[:,0],f[:,1]
        return np.where(x+z<=1,a+(b-a)*x+(c-a)*z,d+(c-d)*(1-x)+(b-d)*(1-z))
    def sample(self,points,include_water=True):
        p=np.asarray(points,dtype=float).reshape(-1,2)
        # Full cells are exact regular T2 Jolt triangles. Partial cells
        # and coast/bank use actual baked faces; don't infer from source mask.
        c=cell_coords(p);valid=valid_cells(c)
        ids=cell_ids(c[valid]);full=np.zeros(len(p),bool);full[valid]=self.flags[ids]==1
        g=np.full(len(p),np.nan);g[full]=self.grid(p[full])
        part=self.partial.query(p)
        coast=self.coast.query(p)
        bank=self.bank.query(p)
        layers=np.stack([g,part,coast,bank],axis=1);ok=np.isfinite(layers).any(axis=1)
        vals=np.where(np.isfinite(layers),layers,-np.inf)
        ix=np.argmax(vals,axis=1);world=vals[np.arange(len(p)),ix];world[~ok]=np.nan
        result={'solid_y':world,'solid_kind':np.where(ok,ix,-1),'grid':g,'partial':part,'coast':coast,'bank':bank}
        if include_water:
            inland=np.asarray(S.intersects_xy(self.wet,p[:,0],p[:,1]),dtype=bool)
            water=self.water.query(p)
            ocean=~np.asarray(S.intersects_xy(self.shore,p[:,0],p[:,1]),dtype=bool)
            wy=water.copy();wy[ocean&~np.isfinite(wy)]=SEA
            result.update({'wet':inland,'ocean':ocean,'water_y':wy})
            # Runtime query is intentionally separate from true physics query.
            # T3 runtime does not re-query the partial triangle on nominal dry ground.
            city=np.asarray(S.intersects_xy(self.city,p[:,0],p[:,1]),dtype=bool)
            r=np.full(len(p),np.nan)
            use_grid=city&~inland&valid
            id2=cell_ids(c[use_grid]);full_or_clip=self.flags[id2]!=0
            idx=np.flatnonzero(use_grid)[full_or_clip];r[idx]=self.grid(p[idx])
            r[inland]=bank[inland]
            r[~city&~inland]=coast[~city&~inland]
            if self.bridge_deck is not None:
                deck=self.bridge_deck.query(p);has=np.isfinite(deck);r[has]=deck[has];result['bridge_deck_y']=deck
            result['runtime_solid_y']=r
        return result

class BuildingPack:
    """Read the actual streamed T4B1 payload, verifying pack and owner headers.
    Positions and normals as built, not original OSM polygon reconstruction."""
    def __init__(self,path=DATA/'TomskBuildings.t4b'):
        self.path=Path(path);self.blob=self.path.read_bytes()
        m,v,self.nx,self.nz,self.nt,nref,dsize,payload=struct.unpack_from('<4s7I',self.blob)
        assert (m,v,dsize)==(b'T4B1',1,24) and self.nx*self.nz==self.nt
        self.desc=[struct.unpack_from('<Q4I',self.blob,32+i*24) for i in range(self.nt)]
        self.csr=np.frombuffer(self.blob,'<u4',self.nt+1,32+self.nt*24)
        self.refs=np.frombuffer(self.blob,'<u4',nref,32+self.nt*24+4*(self.nt+1))
        assert payload==32+24*self.nt+4*(self.nt+1+nref) and self.csr[-1]==nref and self.csr[0]==0
        assert np.all(np.diff(self.csr.astype(np.int64))>=0) and np.max(self.refs)<self.nt
    def owner_key(self,owner):return f'{owner%self.nx:02d}-{owner//self.nx:02d}'
    def owners(self):
        for i,desc in enumerate(self.desc):
            if desc[0]:yield i
    def mesh(self,owner):
        off,pks,rawsz,nt,nv=self.desc[owner]
        raw=gzip.decompress(self.blob[off:off+pks]);m,v,n,nind,x,z=struct.unpack_from('<4sIIIdd',raw)
        assert (m,v,n,nind)==(b'T4M1',1,nv,nt*3) and len(raw)==rawsz==32+24*nv+4*nind
        p=np.frombuffer(raw,'<f4',nv*3,32).reshape(-1,3).astype(float)
        ns=np.frombuffer(raw,'<f4',nv*3,32+nv*12).reshape(-1,3).astype(float)
        ix=np.frombuffer(raw,'<u4',nind,32+nv*24).reshape(-1,3);assert np.max(ix)<nv
        expected=ORIGIN+TILE*np.array([owner%self.nx,owner//self.nx])
        assert np.max(np.abs(expected-[x,z]))<1e-5
        p[:,[0,2]] += [x,z]
        return p[ix],ns[ix[:,0]],p,ix
    def owner_references(self,tile):return self.refs[self.csr[tile]:self.csr[tile+1]]

if __name__=='__main__':
    s=Surfaces()
    p=np.asarray([[0,0],[-4.332,-10.427],[-3280,-2533],[1931,956],[-5357.2,39],[6908.023662,878.978264]])
    v=s.sample(p)
    print(s.dry_mesh_stats)
    for i,xy in enumerate(p):
        print(xy.tolist(),{k:scalar(a[i]) for k,a in v.items()})
