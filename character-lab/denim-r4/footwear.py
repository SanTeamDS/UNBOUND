"""Laced work boots. Profiles in metres from the sole up."""
import numpy as np
from numpy import sin, cos, pi, linspace

def boot(o,s,cord):
    axis = s*.118
    angles = linspace(-pi,pi,41)
    def outline(a,y,rx,rz,z):
        x = rx*sin(a)*(1+.18*cos(a)+.11*cos(2*a)**2)
        return np.array([axis+x,y,z+rz*cos(a)])
    def layer(mat,rows,tint=1):
        o.grid('Boots',mat,[[outline(a,*row) for a in angles] for row in rows],tint=tint)
    # Thick forefoot, arched welt and broad heel with an inset waist.
    layer('Rubber',[(.004,.0002,.0002,.118),(.004,.054,.083,.118),(.017,.059,.084,.118)])
    layer('Rubber',[(.004,.0002,.0002,-.048),(.004,.05,.054,-.048),(.023,.055,.057,-.048)])
    layer('Rubber',[(.015,.0003,.0003,.05),(.015,.061,.151,.05),(.025,.061,.151,.05)])
    layer('Trim',[(.025,.062,.152,.05),(.029,.062,.152,.05),(.033,.061,.151,.05)],.78)
    layer('Rubber',[(.032,.062,.151,.05),(.035,.062,.151,.05)])
    profile = np.array([(.034,.061,.151,.05),(.045,.061,.149,.05),(.061,.059,.143,.05),
                        (.072,.058,.135,.049),(.082,.055,.107,.041),(.093,.054,.088,.023),
                        (.108,.049,.069,.009),(.131,.045,.05,-.005),(.151,.042,.044,-.008)])
    layer('Hide',profile,np.array([.63,.8,.93,.97,.9,.83,.76,.8,.67])[:,None])
    def leather(a,y,offset=.0):
        rx,rz,z = [np.interp(y,profile[:,0],p) for p in profile.T[1:]]
        return outline(a,y,rx+offset,rz+offset,z)
    for side in (-1,1):
        # Quarter panel and curved toe stitching.
        rows = [[leather(side*a,h,.0018) for a in linspace(.38,2.88,16)]
                for h in linspace(.039,.147,8)]
        o.grid('Boots','Hide',rows,flip=side<0,tint=.75)
        cord('Boots','Hide',[leather(side*.39,h,.0025) for h in linspace(.043,.13,16)],.0016)
        cord('Boots','Trim',[leather(side*a,.041+.037*sin(a)**2,.0025)
                             for a in linspace(.39,pi,32)],.00085)
    cord('Boots','Hide',[leather(a,.071+.004*cos(2*a),.0014) for a in linspace(-1.28,1.28,22)],.0016)
    for i in range(5):
        h = .078+i*.009
        for side in (-1,1):
            # Eyelet rings sit on the same curved last as the leather.
            cord('Boots','Trim',[leather(side*.44+.074*cos(a),h+.002*sin(a),.003)
                                 for a in linspace(0,2*pi,9)],.00085)
            if i<4:
                cord('Boots','Trim',[leather(side*.44*t,h+.0045*(t+1),
                    .004+(.002 if side>0 else .0003)*(1-t*t)) for t in linspace(-1,1,11)],.0016)

