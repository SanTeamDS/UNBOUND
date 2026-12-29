"""Bake continuous 3D colour fields through the authored hm08 UV charts."""
import sys
from pathlib import Path
import numpy as np
from scipy.ndimage import distance_transform_edt
from form import bell, ramp

def paint(p):
    x,y,z = p.T*1000
    u = abs(x)
    rng = np.random.default_rng(413)
    def patch(cx,cy,w,h):
        return bell(u-cx,w)*bell(y-cy,h)
    color = np.tile([206.,148.,117.],(len(x),1))
    def mix(t,rgb):
        color[:] += (np.asarray(rgb)-color)*np.clip(t,0,1)[:,None]
    front = ramp(z,42,90)
    mix(.24*patch(48,1680,20,16)*front,[194,86,71])
    mix(.32*patch(0,1667,13,9)*front,[189,95,78])
    mix(.47*patch(10,1664,4,2.1)*front,[66,29,25])
    mix(.17*patch(32,1712,21,12)*front,[114,68,60])
    mix(.08*patch(31,1702,16,2.8)*front,[145,84,66])
    mix(.27*patch(84,1688,10,25),[188,95,76])
    # Low contrast transitions at the tear trough, alar fold and upper lip.
    mix(.09*bell(u-17+.38*(y-1668),1.9)*bell(y-1659,12)*front,[123,66,47])
    mix(.06*bell(y-1702+.016*(u-31)**2,1.6)*patch(31,1702,15,8)*front,[127,75,60])
    mix(.22*patch(12,1651,8,4)*front,[83,66,56])
    mix(.12*patch(0,1625,15,3)*front,[101,64,55])
    # Stubble density follows the jaw rather than a horizontal band.
    edge = 1637+.22*u+.009*(u-21)**2+8*bell(u,18)
    beard = ramp(y,1584,1600)*ramp(y,edge+8,edge-13)*ramp(z,19,66)*ramp(u,77,64)
    beard *= 1-.84*patch(0,1635,21,8)
    beard *= 1-.73*patch(0,1657,10,7)
    mix(beard*(.216+rng.normal(0,.055,len(x))),[65,59,57])
    seam = 1639.5+1.25*bell(u-16,7)
    lip = ramp(u,28,21)*ramp(z,110,121)
    mix(lip*bell(y-seam,5.2)*.73,[173,99,83])
    mix(lip*bell(y-seam,1.14)*.66,[79,37,35])
    # Inner mouth should not show through the parted lip line as bright skin.
    mix(ramp(z,100,115)*ramp(z,128-.019*u*u,125-.019*u*u)*patch(0,1640,22,3),[49,23,19])
    mix(.43*patch(101,1335,7.2,6)*ramp(z,65,90),[129,69,57])
    mix(.22*patch(101,1335,2,2)*front,[102,53,43])
    # Dense inner brow, finer tapered tail and a soft crease over the lid.
    t = np.clip((u-10)/48,0,1)
    arch = 1722.6+5.4*np.sin(2.55*t)-1.9*t+.31*np.sin(x*.31)
    width = 3.8-2.05*t
    hair = .55*np.sin(x*3.1-y*(.34+t)*np.sign(x)) + rng.normal(0,.38,len(x))
    brow = ramp(u,8,15)*ramp(u,61,53)*ramp(abs(y-arch)+hair,width+1,width-1.6)*front
    mix(.81*brow,[48,31,24])
    mix(.34*bell(y-1717+((u-31)/8)**2,1.1)*bell(u-31,13)*front,[105,52,43])
    # Lash line and fine interrupted folds at the brow.
    lid = 1716.6-3.6*((u-31)/12)**2
    mix(.63*bell(y-lid,1.05)*bell(u-31,10)*front,[56,35,29])
    mix(.26*patch(31,1707,12,1.2)*front,[125,70,51])
    mix(.21*patch(8,1734,2,7)*front,[126,75,58])
    # Avoid the fabric weave of the previous material on skin.
    color += (1.4*np.sin(x*.18+z*.13)*np.sin(y*.21)+rng.normal(0,2.25,len(x)))[:,None]
    return np.clip(color,0,255).astype('u1')

def atlas(m,n=2048):
    sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'original-human-R4'))
    from mesh_projection import raster
    xyz = np.zeros((n,n,3),'f4')
    valid = np.zeros((n,n),bool)
    for y,x,i,b in raster(m.tex*n,np.array(m.uvs),n,n):
        xyz[y,x] = np.einsum('ij,ijk->ik',b,m.body[m.faces[i]])
        valid[y,x] = True
    out = np.empty((n,n,3),'u1')
    out[:] = [206,148,117]
    for k in range(0,n,128):
        mask = valid[k:k+128]
        out[k:k+128][mask] = paint(xyz[k:k+128][mask])
    dist,indices = distance_transform_edt(~valid,return_indices=True)
    margin = (~valid)&(dist<10)
    out[margin] = out[tuple(indices[:,margin])]
    return out

def eye():
    y,x = np.indices((512,512))/511
    u = np.sin((x-.5)*np.pi)*np.cos((y-.5)*np.pi)
    v = np.sin((y-.5)*np.pi)
    v = v+.158
    r = np.hypot(u,v)
    a = np.arctan2(v,u)
    rng = np.random.default_rng(411)
    fibres = rng.normal(0,1,160)
    strand = np.interp((a*25+.9*np.sin(r*23+a*3))%160,np.arange(160),fibres,period=160)
    iris = 72+strand*13+12*np.cos(r*23)+5*np.sin(78*a+4*r)
    color = np.stack((iris*1.1,iris,iris*.79),-1)
    color *= (1-.52*ramp(r,.33,.41))[:,:,None]
    color[r<.162] = [24,19,17]
    sclera = np.array([202,188,171])*(1-.41*r**2)[:,:,None]
    color += (sclera-color)*ramp(r,.39,.42)[:,:,None]
    color *= (1-.36*ramp(v,.07,.29))[:,:,None]
    return np.clip(color,0,255).astype('u1')
