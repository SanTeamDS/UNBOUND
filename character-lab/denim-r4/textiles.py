"""Tileable cotton twill, oiled leather and folded seam trims in glTF conventions."""
import numpy as np
from scipy.ndimage import gaussian_filter
from numpy import pi

def fabric(name,base):
    n = 768
    y,x = np.indices((n,n),dtype='f4')/n
    rng = np.random.default_rng({'Coal':27,'Indigo':38,'Hide':52,'Edge':23,'Trim':42}[name])
    def grain(size):
        a = gaussian_filter(rng.normal(size=x.shape),size,mode='wrap')
        return a/a.std()
    def wave(t):
        return np.cos(2*pi*t)
    fibres = grain(.45)
    low = grain(22)
    mid = grain(3)
    if name in ('Edge','Trim'):
        # Wrapped thread has periodically recessed needle entry points.
        stitch = np.clip((wave(y*8)+.82)*4,0,1)
        height = stitch*.42+.06*wave(x*6+y*23)
        albedo = .41+.59*stitch+.055*fibres
        rough = .77
    elif name=='Hide':
        height = .064*fibres+.163*grain(1.7)+.18*mid
        albedo = .97+.044*low+.042*mid+.039*fibres
        rough = .6+.048*mid+.035*low
    else:
        warp = wave(216*x+.035*mid)
        weft = wave(206*y+.03*mid)
        diagonal = wave(108*x+103*y+.055*mid)
        yarn = rng.normal(size=n)
        nap = gaussian_filter(yarn,1.15,mode='wrap')[None,:]
        height = .061*warp+.054*weft+.075*diagonal+.038*fibres+.024*mid
        albedo = .98+.043*low+.032*mid+.052*diagonal+.045*fibres+.048*nap
        rough = .78+.034*mid+.018*low-.016*diagonal
    dx,dy = [(np.roll(height,-1,k)-np.roll(height,1,k))*.5 for k in (1,0)]
    normal = np.stack((-dx,dy,np.ones_like(dx)),axis=-1)
    normal /= np.linalg.norm(normal,axis=-1,keepdims=True)
    orm = np.empty((*x.shape,3))
    orm[:,:,0],orm[:,:,1],orm[:,:,2] = 1,rough,0
    return tuple(np.clip(t,0,255).astype('u1') for t in
                 (albedo[...,None]*np.array(base),(normal+1)*127.5,orm*255))

def seam(o,part,points,width=.003,thread='Edge'):
    """Folded ridge with narrow parallel thread channels and faded shoulders."""
    p = np.asarray(points)
    along = np.gradient(p,axis=0)
    from asset import unit
    normal = unit(np.column_stack((p[:,0],np.zeros(len(p)),p[:,2])))
    across = unit(np.cross(along,normal))
    normal = unit(np.cross(across,along))
    def ribbon(mat,offsets,lift,tint):
        pts = p[:,None]+across[:,None]*np.array(offsets)[None,:,None]+normal[:,None]*np.array(lift)[None,:,None]
        o.grid(part,mat,pts,scale=.033 if mat==thread else .18,tint=np.array(tint))
    ribbon('Coal',width*np.array([-1.5,-1,-.72,.72,1,1.5]),
           [0,.0013,.002,.002,.0013,0],[.45,.75,.98,.98,.74,.46])
    for s in (-1,1):
        ribbon(thread,[s*width*.66-.00052,s*width*.66+.00052],[.00245,.00245],[.93,.93])

