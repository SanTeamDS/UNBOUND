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
    mix(.56*patch(10,1661,4,2.4)*front,[66,29,25])
    mix(.23*patch(32,1712,21,12)*front,[114,68,60])
    mix(.18*patch(31,1702,16,2.8)*front,[145,84,66])
    mix(.27*patch(84,1688,10,25),[188,95,76])
    # Stubble density follows the jaw rather than a horizontal band.
    edge = 1637+.22*u+.009*(u-21)**2+8*bell(u,18)
    beard = ramp(y,1584,1600)*ramp(y,edge+8,edge-13)*ramp(z,19,66)*ramp(u,77,64)
    beard *= 1-.84*patch(0,1635,21,8)
    beard *= 1-.73*patch(0,1657,10,7)
    mix(beard*(.245+rng.normal(0,.067,len(x))),[65,59,57])
    seam = 1636.2+1.3*bell(u-8,5)-.9*bell(u-22,6)
    lip = ramp(u,28,21)*ramp(z,110,121)
    mix(lip*bell(y-seam,5.1)*.86,[173,99,83])
    mix(lip*bell(y-seam,1.35)*.86,[79,37,35])
    # Inner mouth should not show through the parted lip line as bright skin.
    mix(ramp(z,100,115)*ramp(z,131-.019*u*u,127-.019*u*u)*patch(0,1637,23,5),[49,23,19])
    mix(.43*patch(101,1335,7.2,6)*ramp(z,65,90),[129,69,57])
    mix(.22*patch(101,1335,2,2)*front,[102,53,43])
    # Dense inner brow, finer tapered tail and a soft crease over the lid.
    t = np.clip((u-10)/48,0,1)
    arch = 1723+6.2*np.sin(2.85*t)-2.7*t+.45*np.sin(x*.31)
    width = 4.1-2.2*t
    hair = .55*np.sin(x*3.1-y*(.34+t)*np.sign(x)) + rng.normal(0,.38,len(x))
    brow = ramp(u,8,15)*ramp(u,61,53)*ramp(abs(y-arch)+hair,width+1,width-1.6)*front
    mix( .84*brow,[48,31,24])
    mix(.34*bell(y-1717+((u-31)/8)**2,1.1)*bell(u-31,13)*front,[105,52,43])
    # Lash line and fine interrupted folds at the brow.
    lid = 1715.1-4.1*((u-31)/12)**2
    mix(.63*bell(y-lid,1.05)*bell(u-31,10)*front,[56,35,29])
    mix(.26*patch(31,1707,12,1.2)*front,[125,70,51])
    for h in (1744,1752):
        line = h+1.4*np.sin(x*.078)+.44*np.sin(x*.26)
        mix(.095*bell(y-line,.58)*bell(x,32)*front,[95,53,43])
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
    v = v+.079
    r = np.hypot(u,v)
    a = np.arctan2(v,u)
    iris = 90+13*np.sin(56*a+4*r)+8*np.cos(97*a-6*r)+17*np.sin(14*r)
    color = np.stack((iris*1.04,iris*.98,iris*.73),-1)
    color *= (1-.58*ramp(r,.328,.405))[:,:,None]
    color[r<.175] = [23,18,17]
    sclera = np.array([185,165,148])*(1-.28*r**2)[:,:,None]
    color = np.where((r>.398)[:,:,None],sclera,color)
    return color.astype('u1')
