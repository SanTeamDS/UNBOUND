"""Layered swept crop. All locks follow the same R4 Head transform."""
import numpy as np
from scipy.spatial import ConvexHull
from scipy.ndimage import map_coordinates
from numpy import pi, sin, cos, linspace
from asset import unit

def groom(outfit,body):
    rng = np.random.default_rng(763)
    center = np.array([0,1.722,.024])
    x,y,z = body.T
    scalp = body[(y>1.635)&(abs(x)<.078)&((z<.089)|(y>1.722))]
    planes = ConvexHull(scalp[::5]-center).equations
    normals = planes[:,:3]/-planes[:,3,None]
    az = linspace(-pi,pi,129)
    alt = linspace(-.93,pi/2,75)
    a,b = np.meshgrid(az,alt)
    sphere = np.stack((sin(a)*cos(b),sin(b),cos(a)*cos(b)),-1)*[.077,.103,.108]
    distance = np.concatenate([1/(chunk@normals.T).max(1)
                               for chunk in np.array_split(sphere.reshape(-1,3),40)]).reshape(a.shape)
    def surface(a,b):
        a,b = np.broadcast_arrays(a,b)
        direction = np.stack((sin(a)*cos(b),sin(b),cos(a)*cos(b)),-1)*[.077,.103,.108]
        coords = np.array([np.clip((b+.93)/(pi/2+.93)*74,0,74),((a+pi)%(2*pi))*64/pi])
        r = map_coordinates(distance,coords,order=1,mode='nearest')
        return center+direction*r[...,None],unit(direction)
    def hairline(a):
        return np.interp(abs(a),[0,.34,.68,.85,1.08,1.19,1.44,1.73,2,2.42,pi],
                         [.36,.39,.295,.215,-.176,-.04,.035,.01,-.29,-.65,-.697])+.017*sin(17*a)+.006*sin(43*a)
    def cap(a,t):
        b = hairline(a)*(1-t)+1.566*t
        p,n = surface(a,b)
        top = np.clip((b-.14)/.98,0,1)
        front = np.maximum(0,cos(a))
        part = np.exp(-((p[...,0]-.041)/.008)**2)*front
        lift = .0027+.001*np.sin(29*a+5*b)*sin(pi*t)**2+.006*top
        lift += .006*front*sin(pi*t)**1.5-.006*part*sin(pi*t)
        p += n*lift[...,None]
        p[...,0] -= .012*t*t
        return p,n
    a,t = np.meshgrid(az,linspace(0,1,20))
    p,n = cap(a,t)
    outfit.grid('Crop','Hair',p,scale=.12,tint=.50+.20*t+.11*sin(a*37+t*4))
    # A lock has a convex cross-section and a tapered tip. Its UV runs root to tip.
    def lock(path,norm,width,height,shade,reverse=False):
        tangent = unit(np.gradient(path,axis=0))
        side = unit(np.cross(tangent,norm))
        u = linspace(-1,1,4)
        v = linspace(0,1,len(path))
        arc = sin(pi*v)
        taper = (.22+.78*np.sqrt(arc))*(1-.82*v**5)
        band = path[:,None]+side[:,None]*(width*taper[:,None]*u)[...,None]
        band += norm[:,None]*((height*(1-u*u)*arc[:,None])-.0012*u*u)[...,None]
        tint = shade*(.56+.42*arc[:,None])*(1-.17*u**2)
        outfit.grid('Crop','Hair',band,scale=.068,tint=tint,flip=reverse)
    # Short temple and nape groups flow up and back, breaking up the hairline.
    v = linspace(0,1,8)
    for a0 in linspace(-pi,pi,100,endpoint=False):
        a0 += rng.uniform(-.015,.015)
        rear = abs(a0)>.91
        t = v*rng.uniform(.25,.51) if rear else v*rng.uniform(.39,.61)
        a = a0+(.19*np.sign(a0) if rear else -.41)*t
        p,n = cap(a,t)
        p += n*(.002*sin(pi*v)-.001*cos(pi*v)**6)[:,None]
        lock(p,n,.006 if rear else .008,.002 if rear else .004,rng.uniform(.64,.94))
    # Offset side part, longer swept fringe and several overlapping crown rows.
    v = linspace(0,1,10)
    for row in range(4):
        for a0 in linspace(-1.07,1.08,29):
            a0 += rng.uniform(-.05,.05)
            direction = -1 if a0<.56 else 1
            start = row*.142+rng.uniform(-.042,.044)
            t = start+v*rng.uniform(.28,.45)
            # Compensate for the steep temple hairline when combing sideways.
            sweep = .88 if direction<0 else .32
            a = a0+direction*sweep*v+.026*np.sin(2*pi*v+a0*7)
            t += (hairline(a0)-hairline(a))*(1-t)/np.maximum(.9,1.566-hairline(a))
            p,n = cap(a,np.clip(t,0,.987))
            volume = (.004+.007*max(0,cos(1.38*a0)))*rng.uniform(.72,1.12)
            p[:,1] += volume*sin(pi*v)**1.1
            p[:,0] += direction*v*(.019 if direction<0 else .006)
            p[:,2] += (.005 if row==0 else .003)*sin(2*pi*v)
            p += n*(.003-.005*cos(pi*v)**6)[:,None]
            lock(p,n,rng.uniform(.006,.011),rng.uniform(.0013,.0033),rng.uniform(.68,1.04))


    # Fine swept tips across the wider side of the part.
    for a0 in linspace(-.77,.52,22):
        t = .015+v*rng.uniform(.31,.53)
        p,n = cap(a0-v*.82,t)
        p[:,1] += .017*sin(pi*v)+.002
        p[:,0] -= .017*v
        p[:,2] += .007*sin(2*pi*v)
        lock(p,n,.0018,.001,rng.uniform(.68,1.02))
