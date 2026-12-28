"""Unbound courier: author ORIGINAL clothing marks on the actual 3D surface.
Run character_visual_probe.gd to create the private static CC0 mesh/UV handoff.
Original CC0 albedos come from the project's pre-update checkpoint, never
the supplied reference image. No runtime mesh/rig/animation data are generated.
Usage: python tools/character_reference_pass.py --bake [--render]
"""
import argparse, io, math, struct, subprocess
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / 'godot' / 'native_assets' / 'slice_human'
PROBE = ROOT / 'review' / 'character-cc0-static-mesh.bin'
POSED = ROOT / 'review' / 'character-cc0-posed-mesh.bin'
BASE = 'b6dc1d181a48973ad6d3d4fd5eeb3b0bd3de3680'
OUT = ROOT / 'review' / 'character-turnaround'
TAU = np.pi*2


def mesh_data(file=PROBE):
    with open(file, 'rb') as f:
        def u(): return struct.unpack('<I', f.read(4))[0]
        def blob(): return f.read(u())
        result = []
        for _ in range(u()):
            name = Path(blob().decode()).name.split('.')[0]
            vals = [np.frombuffer(blob(), dtype='<i4' if j==3 else '<f4').reshape(-1,[3,3,2,3][j]) for j in range(4)]
            result.append((name,*vals))
        assert not f.read(1)
    return result


def texture(name, baseline=False):
    if baseline:
        p = 'godot/native_assets/slice_human/'+name+'.webp'
        raw = subprocess.check_output(['git','-C',str(ROOT),'show',BASE+':'+p])
        return Image.open(io.BytesIO(raw)).convert('RGBA')
    return Image.open(ASSETS/(name+'.webp')).convert('RGBA')


def raster(xy, tri, W,H, batch=150):
    """Yield unique triangle barycentric candidates before depth testing; vectorized."""
    for off in range(0,len(tri),batch):
        pp=xy[tri[off:off+batch]]
        mn=np.maximum(np.floor(pp.min(1)).astype(int),[0,0]); mx=np.minimum(np.ceil(pp.max(1)).astype(int),[W-1,H-1])
        dims=(mx-mn+1).clip(0); counts=dims[:,0]*dims[:,1]; stop=counts.cumsum()
        if not len(stop) or not stop[-1]: continue
        ii=np.repeat(np.arange(len(counts)),counts)
        j=np.arange(stop[-1])-(stop-counts)[ii]
        gx=j%dims[ii,0]+mn[ii,0]; gy=j//dims[ii,0]+mn[ii,1]
        e1=pp[:,1]-pp[:,0]; e2=pp[:,2]-pp[:,0]
        vx=gx+.5-pp[ii,0,0];vy=gy+.5-pp[ii,0,1]
        det=e1[:,0]*e2[:,1]-e1[:,1]*e2[:,0]
        a=(vx*e2[ii,1]-vy*e2[ii,0])/np.where(abs(det[ii])>1.e-8,det[ii],1)
        b=(vy*e1[ii,0]-vx*e1[ii,1])/np.where(abs(det[ii])>1.e-8,det[ii],1)
        ok=(a>=-1.e-6)&(b>=-1.e-6)&(a+b<=1.000001)&(abs(det[ii])>1.e-8)
        if ok.any(): yield (gy[ok],gx[ok],ii[ok]+off,np.column_stack((1-a[ok]-b[ok],a[ok],b[ok])).astype('f4'))


def component(v,tri):
    _,inv=np.unique((v*10000).round().astype(int),axis=0,return_inverse=True)
    p=inv[tri]; pairs=np.concatenate((p[:,[0,1]],p[:,[1,2]],p[:,[2,0]]))
    n,l=connected_components(coo_matrix((np.ones(len(pairs)),(pairs[:,0],pairs[:,1])),shape=(inv.max()+1,)*2).tocsr(),directed=False)
    cid=l[inv][tri[:,0]]
    # Classify by extent, independent of vertex/index ordering.
    categories={}
    for i in range(n):
        pos=v[l[inv]==i]; lo=pos.min(0);hi=pos.max(0)
        if hi[0]-lo[0]>.7: name='jacket'
        elif lo[1]<.3: name='jeans'
        elif lo[1]>1.30: name='collar'
        else:name='shirt'
        categories[i]=name
    return np.array([categories[i] for i in cid])


def ss(lo,hi,x):
    t=np.clip((x-lo)/(hi-lo),0,1);return t*t*(3-2*t)


def band(dist,half,feather=.0018): return 1-ss(half,half+feather,abs(dist))
def tint(c, color, m):return c*(1-m[:,None])+np.asarray(color)*m[:,None]
def interval(x,a,b,f=.002):return ss(a-f,a+f,x)*(1-ss(b-f,b+f,x))


def denim(c,x,y,z,n,base):
    ax=abs(x); front=ss(.045,.100,z); back=1-ss(-.06,.02,z)
    # Near-black denim, shaded by the native cloth's folds; it is not flat black.
    old=.2126*base[:,0]+.7152*base[:,1]+.0722*base[:,2]
    weave=np.sin(TAU*(x*183+y*147))*.9 + np.sin(TAU*(x*109-y*91))*.6
    m=np.clip(.53+old*.012,.47,1.52)
    c=np.array([39,41,44])[None,:]*m[:,None] + weave[:,None]
    # Seams in metres, not atlas coordinates: line follows fabric over island borders.
    def seam(dist, mask,along, emph=1.):
        nonlocal c
        trough=band(dist,.0023,.0021)*mask
        c=tint(c,[15,17,20],trough*.60)
        dash=.42+.58*ss(-.65,.45,np.sin(along*TAU/.006))
        stitch=(band(dist-.0042,.0007,.0010)+band(dist+.0042,.0007,.0010))*mask*dash
        c=tint(c,[81,81,79],np.minimum(1,stitch)*.54*emph)
    # Back yoke dips gently in the middle; two vertical panels continue from it.
    seam(y-(1.371+.075*ax),back*interval(ax,0,.205),x,.95)
    seam(ax-(.118+.060*np.clip((y-.90)/.47,0,1)),back*interval(y,.883,1.37),y,.75)
    # Front yokes and patch pocket/flap per side.
    seam(y-(1.370+.035*ax),front*interval(ax,.032,.205),x)
    cx=.094;half=.048
    pocket=interval(ax,cx-half,cx+half)*interval(y,1.228,1.351)*front
    c=tint(c,c*np.array([1.13,1.12,1.10]),pocket)
    seam(ax-(cx-half),interval(y,1.237,1.351)*front,y)
    seam(ax-(cx+half),interval(y,1.237,1.351)*front,y)
    pocket_low=1.225+np.abs(ax-cx)*.26
    seam(y-pocket_low,interval(ax,cx-half,cx+half)*front,x)
    flap=1.312+np.abs(ax-cx)*.29
    seam(y-flap,interval(ax,cx-half,cx+half)*front,x)
    seam(y-1.348,interval(ax,cx-half,cx+half)*front,x,.7)
    # Arm seams/cuff bands on the real T-pose forearm, deform with the parent mesh.
    seam(z+.026,interval(ax,.235,.625)*ss(1.11,1.29,y),ax,.62)
    seam(ax-.619,interval(y,1.23,1.50),y,.86)
    # Bottom waistband follows its actual low belly/profile; not repeated on sleeves.
    seam(y-.915,interval(ax,0,.205)*interval(y,.84,.99),x,.82)
    # Framing the unbuttoned placket. Central tee/plaid are painted separately below.
    opening=.021+.046*np.clip((y-.92)/.49,0,1)**1.85
    seam(ax-opening,interval(y,.906,1.478)*front,y,.95)
    def stud(dist,mask):
        nonlocal c
        c=tint(c,[13,15,16],band(dist,.0056,.0012)*mask)
        c=tint(c,[140,140,130],band(dist,.0042,.0009)*mask)
        c=tint(c,[83,83,80],band(dist,.0020,.0007)*mask)
    stud(np.hypot(ax-cx,y-1.328),front)
    near=np.abs((y-.951+.043)%.086-.043)
    stud(np.hypot(x-opening-.010,near),front*interval(y,.934,1.44))
    return c, opening,front


def flannel(x,y):
    # Desaturated madder/navy plaid, an actual woven repeat rather than red stripes.
    def tile(t,period): return np.abs(((t+period*.5)%period)-period*.5)
    h=1-ss(.0032,.0055,tile(y,.026))
    v=1-ss(.0038,.0058,tile(x,.024))
    narrow=(1-ss(.0006,.0017,tile(x+.007,.024)))*.48+(1-ss(.0005,.0015,tile(y+.008,.026)))*.35
    c=np.tile([115.,66.,57.],(len(x),1));c=tint(c,[49,54,60],.55*h+.22*v)
    return tint(c,[167.,150.,128.],np.minimum(.75,narrow))


def paint_clothes(base,part,p,n):
    x,y,z=p.T;ax=abs(x); new=base.copy()
    if part=='jeans':
        # Keep whiskers, pockets and folds from the CC0 base; slightly washed indigo.
        lum=.2126*base[:,0]+.7152*base[:,1]+.0722*base[:,2]
        new=tint(base,lum[:,None]+[-13.,0.,13.],np.full(len(x),.31))
        back=1-ss(-.07,-.025,z)
        pocket_width=.041; cx=.103
        shape=interval(ax,cx-pocket_width,cx+pocket_width)
        bottom=.763+.27*np.abs(ax-cx)
        stitch=(band(y-.860,.0013)+band(y-bottom,.0018))*shape
        stitch+=band(abs(ax-cx)-pocket_width,.0013)*interval(y,.77,.864)
        dash=.55+.45*ss(-.5,.5,np.sin((x+y)*TAU/.006))
        new=tint(new,[153,119,78],np.clip(stitch*back*dash,0,.86))
    elif part=='jacket':
        new,opening,front=denim(new,x,y,z,n,base)
        chest=front*interval(y,.884,1.479)
        central=(1-ss(opening-.002,opening+.002,ax))*chest
        under=flannel(x,y)
        tline=np.maximum(.003,opening-.018)
        tee=(1-ss(tline-.001,tline+.001,ax))*interval(y,.911,1.459)
        under=tint(under,[30,38,53],tee)
        new=tint(new,under,central)
        # Shirt bottom showing below belt: a narrow natural plaid reveal.
        hem=interval(y,.827,.883)*interval(ax,0,.196)
        new=tint(new,flannel(x,y),hem*.88)
    elif part=='shirt':
        new=flannel(x,y)
        tee=(1-ss(.026,.037,ax))*ss(.04,.1,z)*interval(y,.903,1.459)
        new=tint(new,[30,38,53],tee)
    else:
        lum=.2126*base[:,0]+.7152*base[:,1]+.0722*base[:,2]
        new=np.array([34,36,39])[None,:]*np.clip(.56+lum*.011,.48,1.42)[:,None]
    return np.clip(new,0,255)


def bake(surfaces):
    from author_character_fit import deform
    for name,v,n,uv,tri in surfaces:
        if name not in ('skin','outfit','boot'):continue
        original=texture(name,True).convert('RGB'); rgb=np.asarray(original,dtype=np.float32)
        h,w=rgb.shape[:2]; out=rgb.copy(); covered=np.zeros((h,w),bool)
        groups=component(v,tri) if name=='outfit' else np.full(len(tri),name)
        for iy,ix,ii,bar in raster(uv*[w,h],tri,w,h):
            p=np.einsum('ijk,ij->ik',v[tri[ii]],bar)
            norm=np.einsum('ijk,ij->ik',n[tri[ii]],bar)
            for part in np.unique(groups[ii]):
                sel=groups[ii]==part
                xx=ix[sel];yy=iy[sel];src=rgb[yy,xx]
                if name=='skin':
                    # Original face, retained vertex positions. Young adult short stubble
                    # follows jaw/upper lip, not ears or lip vermilion.
                    x,y,z=p[sel].T;ax=np.abs(x);nz=norm[sel,2]
                    boundary=1.605+.052*ss(.016,.073,ax)
                    line=1-ss(boundary-.006,boundary+.010,y)
                    face=ss(1.562,1.584,y)*(1-ss(.069,.085,ax))*ss(.023,.078,z)
                    face*=ss(-.28,.32,nz)
                    jaw=face*line
                    upper=np.exp(-((y-1.638)/.0048)**2-(ax/.025)**4)*ss(.10,.12,z)
                    lips=np.exp(-((y-1.626)/.0075)**2-(ax/.025)**4)
                    beard=np.clip(jaw+.67*upper,0,1)*(1-lips)
                    # Stable texel noise: the atlas is baked once and filtered by mips.
                    hsh=np.mod(np.sin(xx*12.9898+yy*78.233)*43758.5453,1)
                    amount=beard*(.072+.18*ss(.64,.97,hsh))
                    col=tint(src,[69,62,55],amount)
                    # Slight natural blue-red change under the eye, not baked lighting.
                    under=np.exp(-((y-1.679)/.006)**2-((ax-.034)/.016)**2)*ss(.080,.10,z)
                    col=tint(col,[125,97,89],under*.075)
                elif name=='boot':
                    # Preserve original stitching/laces/texture; mute orange saturation
                    # and lighten toe scuffs and real raised welt on the toes.
                    lum=src@np.array([.2126,.7152,.0722]); col=tint(src,lum[:,None]+[14,1,-10],np.full(len(src),.47))*.83
                    x,y,z=p[sel].T
                    wear=(.19*ss(.12,.22,z)+.12*(1-ss(.005,.028,y)))*ss(10,95,lum)
                    col=tint(col,[135,110,85],wear)
                else: col=paint_clothes(src,part,deform(p[sel],part),norm[sel])
                out[yy,xx]=col;covered[yy,xx]=True
        # Original map has islands abutting black space; extend 5 texels for mip borders.
        d,idx=ndimage.distance_transform_edt(~covered,return_indices=True)
        edge=(~covered)&(d<=5)
        out[edge]=out[idx[0][edge],idx[1][edge]]
        Image.fromarray(np.uint8(np.clip(out,0,255))).save(ASSETS/(name+'.webp'),method=6,quality=95)
        print(name, 'painted', int(covered.sum()),'of',w*h,'texels; geometry unchanged')


def draw(surfaces,deg,baseline,W=400,H=470,y0=0.,y1=1.94,x0=0.):
    ang=np.deg2rad(deg); right=np.array([np.cos(ang),0,-np.sin(ang)]); eye=np.array([np.sin(ang),0,np.cos(ang)])
    pix=(H-12)/(y1-y0); pixels=np.zeros((H,W,3),float)
    grad=np.linspace(.94,.77,H)[:,None,None]; pixels[:]=[62,68,76]*grad
    depth=np.full((H,W),-1.e8); light=np.array([-.44,.60,.66]); light/=np.linalg.norm(light)
    for name,v,n,uv,tri in surfaces:
        atlas=np.asarray(texture(name,baseline)).astype('f4'); ah,aw=atlas.shape[:2]
        if len(v)==0: continue
        screen=np.column_stack((((v@right)-x0)*pix+W*.5,H-8-(v[:,1]-y0)*pix)); z=v@eye
        for iy,ix,j,bar in raster(screen,tri,W,H):
            ids=tri[j];s=np.einsum('ij,ij->i',z[ids],bar)
            tex=np.einsum('ijk,ij->ik',uv[ids],bar)
            sample=atlas[np.clip((tex[:,1]*ah).astype(int),0,ah-1),np.clip((tex[:,0]*aw).astype(int),0,aw-1)]
            ok=(sample[:,3]>96)&(s>depth[iy,ix]); iy,ix,s,ids,bar,sample=iy[ok],ix[ok],s[ok],ids[ok],bar[ok],sample[ok]
            if not len(iy):continue
            np.maximum.at(depth,(iy,ix),s); keep=s>=depth[iy,ix]
            iy,ix,ids,bar,sample=iy[keep],ix[keep],ids[keep],bar[keep],sample[keep]
            nn=np.einsum('ijk,ij->ik',n[ids],bar);nn/=np.maximum(np.linalg.norm(nn,axis=1,keepdims=True),1.e-6)
            shade=(.73+.31*np.maximum(0,nn@light)+.05*np.maximum(0,nn@(-eye))+.03*np.maximum(0,nn[:,1]))
            pixels[iy,ix]=(sample[:,:3]*shade[:,None]).clip(0,255)
    return Image.fromarray(pixels.astype('uint8'))


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--bake',action='store_true'); parser.add_argument('--render',action='store_true')
    args=parser.parse_args()
    surfaces=mesh_data()
    if args.bake:bake(surfaces)
    if args.render:
        OUT.mkdir(exist_ok=True,parents=True)
        posed=POSED.is_file()
        w,h=(400,720) if posed else (460,490)
        for baseline in (True,False):
            if posed:
                source=POSED.with_name("character-cc0-posed-base.bin") if baseline else POSED
                surfaces=mesh_data(source)
            sheet=Image.new('RGB',(w*4,h+66),(37,42,49));d=ImageDraw.Draw(sheet)
            font=ImageFont.truetype('C:/Windows/Fonts/segoeui.ttf',16)
            d.text((12,8),('ORIGINAL' if baseline else 'REFERENCE PASS 01')+'   /   UNBOUND  •  '+('actual idle sample' if posed else 'native bind pose')+'   /   software texture review',font=font,fill='#dce2e7')
            for i,(angle,label) in enumerate([(0,'FRONT'),(36,'3/4'),(90,'PROFILE'),(180,'BACK')]):
                sheet.paste(draw(surfaces,angle,baseline,w,h),(i*w,34)); d.text((i*w+12,h+38),label,font=font,fill='#acbac6')
            dest=OUT/('before.jpg' if baseline else 'after.jpg');sheet.save(dest,quality=94)
        if posed:
            cw,ch=380,420
            sheet=Image.new("RGB",(4*cw,ch+68),(37,42,49));d=ImageDraw.Draw(sheet)
            d.text((12,8),"CLOSE INSPECTION   /   real skinned idle   /   software texture review",font=font,fill="#dce2e7")
            for j,(ang,y0,y1,x0,label) in enumerate([(7,1.44,1.86,0,"Face and collar"),(5,1.10,1.56,0,"Jacket stitching and flannel"),(168,.65,1.04,0,"Denim and pocket seams"),(42,-.01,.32,.018,"Worn leather and welt")]):
                sheet.paste(draw(surfaces,ang,False,cw,ch,y0,y1,x0),(j*cw,34))
                d.text((j*cw+10,ch+40),label,font=font,fill="#acbac6")
            sheet.save(OUT/"details.jpg",quality=95)
        print(OUT)

if __name__=='__main__':main()

