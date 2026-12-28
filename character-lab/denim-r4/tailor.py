"""Run with Python, NumPy, SciPy and Pillow. Dimensions in metres, +Z forward."""
from asset import Outfit
import numpy as np
from numpy import sin,cos,pi,linspace as line

import anatomy
from asset import here
base = Outfit(dressed=False)
base.save(here/'Foundation.glb')
import sys
if '--foundation' in sys.argv:
    sys.exit(0)
o = Outfit()
for item in [('Coal',[62,61,66]),('Indigo',[74,94,117]),('Check',[153,64,47]),
             ('Navy',[28,37,55]),('Hide',[99,66,47],.53),('Stud',[192,176,154],.38),
             ('Hair',[67,49,39]),('Trim',[167,128,87])]:
    o.material(*item)

def ring(part,mat,rows,start=0,end=2*pi,tint=1,scale=.24):
    a = line(start,end,49)
    points = [[(rx*sin(t),y,z+rz*cos(t)) for t in a] for y,rx,rz,z in rows]
    o.grid(part,mat,points,scale,tint=tint)

def cord(part,mat,path,r):
    p = np.array(path)
    d = np.gradient(p,axis=0)
    from asset import unit
    u = unit(np.cross(d,[.01,.021,1]))
    v = unit(np.cross(unit(d),u))
    o.grid(part,mat,[[x+r*(cos(t)*u[i]+sin(t)*v[i]) for t in line(0,2*pi,7)] for i,x in enumerate(p)])

def stud(x,y,z):
    o.grid('Trucker','Stud',[[(x+.007*cos(b)*sin(a),y+.007*sin(b),z+.004*cos(b)*cos(a))
        for a in line(0,2*pi,11)] for b in line(-1.52,1.52,6)])

# Open jacket, lapels and independent shirt fronts
rows = np.array([[.982,.198,.157,0],[1.025,.196,.152,0],[1.08,.185,.135,.009],
    [1.18,.19,.143,.01],[1.29,.205,.152,.008],[1.36,.218,.16,.01],
    [1.425,.224,.141,.009],[1.47,.22,.115,0],[1.512,.166,.113,-.007],[1.544,.097,.097,-.008]])
def shell(y,a,extra=0):
    rx,rz,z = [np.interp(y,rows[:,0],col) for col in rows.T[1:]]
    fold = .002*sin(y*76+sin(5*a)*2)+.002*cos(13*a+y*9)
    return ((rx+extra+fold)*sin(a),y,z+(rz+extra+fold)*cos(a))

ring('Tee','Navy',[(y,x-.022,z-.021,c) for y,x,z,c in rows])
ring('Flannel','Check',[(.931,.193,.151,0),(.99,.19,.15,0)]+
     [(y,x-.012,z-.012,c) for y,x,z,c in rows[1:]],.137,2*pi-.137,scale=.057)
ys = line(.982,1.544,43)
def gap(y):
    return .205+.23*np.clip((y-1.37)/.157,0,1)
o.grid('Trucker','Coal',[[shell(y,a) for a in line(gap(y),2*pi-gap(y),65)] for y in ys],
       tint=.82+.08*cos(line(0,12*pi,65)))
for lo,hi in [(.98,1.024),(1.355,1.365)]:
    o.grid('Trucker','Coal',[[shell(y,a,.005) for a in line(gap(y),2*pi-gap(y),65)] for y in line(lo,hi,4)])
ring('Trucker','Coal',[(1.498,.138,.128,-.005),(1.561,.095,.092,-.008)],.49,2*pi-.49)
for s in [-1,1]:
    o.grid('Trucker','Coal',[[shell(y,s*(gap(y)+t),.004) for t in [0,.16]] for y in ys],flip=s<0)
    for a in [.414,.97,2.4]:
        cord('Trucker','Coal',[shell(y,s*a,.003) for y in ys if y<1.356],.0023)
    for y in line(1,1.405,6):
        x,_,z = shell(y,s*(gap(y)+.07),.01)
        if s<0: stud(x,y,z)
    for bottom,top,off,shade in [(1.241,1.349,.006,.78),(1.31,1.351,.012,1)]:
        panel = [[shell(y-.019*(1-abs(t))*(top-y)/(top-bottom),s*(.68+.245*t),off)
                  for t in line(-1,1,9)] for y in line(bottom,top,6)]
        o.grid('Trucker','Coal',panel,flip=s<0,tint=shade)
        cord('Trucker','Coal',panel[0],.002)
    stud(*shell(1.314,s*.68,.017))
    o.grid('Trucker','Coal',[[(s*.05,1.414,.164),(s*.124,1.435,.133)],
         [(s*.041,1.498,.114),(s*.09,1.526,.078)],[(s*.04,1.56,.092),(s*.079,1.559,.064)]],flip=s<0)
    # T-pose sleeves, with a folded cuff
    for lo,hi,bias,n in [(.136,.69,0,49),(.635,.694,.004,6)]:
        sleeve=[]
        for x in line(lo,hi,n):
            r = np.interp(x,[.144,.212,.31,.456,.51,.63,.694],[.091,.099,.074,.061,.066,.049,.043])
            yc = 1.454-.058*(x-.2)-.009*max(0,(.224-x)/.08)
            def arm(a):
                radius = r+bias+.004*sin(138*x+2*sin(3*a)+s)*np.exp(-((x-.49)/.156)**2)
                return (s*x,yc+radius*cos(a),-.01+radius*sin(a))
            sleeve.append([arm(a) for a in line(0,2*pi,25)])
        o.grid('Trucker','Coal',sleeve,flip=s<0,tint=.82 if not bias else 1)

    def denim(y,a):
        cx = np.interp(y,[.1,.52,.86,.98],[.118,.118,.089,.083])
        z = np.interp(y,[.1,.52,.86,.98],[-.009,.028,0,0])
        r = np.interp(y,[.105,.18,.32,.49,.59,.78,.93,1],[.067,.058,.065,.067,.072,.089,.092,.084])
        folds = sum(np.exp(-((y-b)/c)**2) for b,c in [(.19,.084),(.514,.073)])
        r += folds*(.004*sin(150*y+2*sin(2*a)+s)+.002*cos(93*y+3*a))
        return (s*(cx+r*sin(a)),y,z+(r+.039*np.clip((y-.61)/.3,0,1))*cos(a))
    legs = line(.112,.926,85)
    o.grid('Jeans','Indigo',[[denim(y,a) for a in line(0,2*pi,33)] for y in legs],flip=s<0,
           tint=(.83+.16*np.exp(-((legs-.715)/.13)**2)+.09*sin(legs*147)*np.exp(-((legs-.51)/.1)**2))[:,None])
    cord('Jeans','Indigo',[denim(y,pi/2) for y in legs],.002)
    pocket = [[np.array(denim(y-.021*(1-abs(t))*(.92-y)/.095,pi+.61*t))+[0,0,-.004]
               for t in line(-1,1,11)] for y in line(.825,.92,9)]
    o.grid('Jeans','Indigo',pocket,flip=s<0,tint=.76)
    cord('Jeans','Trim',pocket[0],.0013)
    # Rounded boot last with heel, welt and crossed laces
    for mat,profile in [('Navy',[(.004,.054,.14,.052),(.029,.061,.148,.052)]),
        ('Trim',[(.029,.062,.149,.052),(.036,.062,.148,.052)]),
        ('Hide',[(.036,.061,.147,.052),(.062,.06,.142,.052),(.079,.058,.133,.045),
                 (.091,.055,.107,.023),(.117,.049,.067,0),(.157,.044,.046,-.009)])]:
        o.grid('Boots',mat,[[ (s*.118+rx*sin(a),y,z+rz*cos(a)) for a in line(0,2*pi,33)]
                             for y,rx,rz,z in profile])
    o.grid('Boots','Navy',[[ (s*.118+rx*sin(a),.004,.052+rz*cos(a)) for a in line(0,2*pi,33)]
                             for rx,rz in [(.054,.14),(.0001,.0001)]])
    for i in range(4):
        for side in (-1,1):
            cord('Boots','Trim',[(s*.118+side*.022*t,.083+.009*i+.004*t,.153-.022*i-.011*t-.009*t*t)
                                  for t in line(-1,1,9)],.002)
ring('Jeans','Indigo',[(.866,.163,.126,0),(.925,.177,.135,0),(1.008,.162,.113,0)])
# Clip the hair shell to a convex envelope of the actual cranium.
from scipy.spatial import ConvexHull
center = np.array([0,1.721,.024])
x,y,z = anatomy.body.T
scalp = anatomy.body[(y>1.64)&(abs(x)<.079)&((z<.088)|(y>1.722))]
planes = ConvexHull(scalp-center).equations
def crop(a,t):
    b = np.interp(abs(a),[0,.38,.76,1,1.22,1.53,1.91,2.4,pi],
                  [.39,.42,.29,-.21,.009,.012,-.29,-.61,-.77])+.012*sin(33*a)
    b += (1.568-b)*t
    a += .43*t+.08*sin(pi*t)
    d = np.array([.078*sin(a)*cos(b),.105*sin(b),.11*cos(a)*cos(b)])
    radius = 1/np.max((planes[:,:3]@d)/-planes[:,3])
    wave = .009+.024*max(0,cos(a))*sin(pi*t)**.65+.014*t
    wave += .017*(.5+.5*cos(23*a-19*t+sin(11*a)))*sin(pi*t)**.7
    return center+d*(radius+wave*6)+[-.023*t,.011*t,0]
o.grid('Crop','Hair',[[crop(a,t) for a in line(-pi,pi,161)] for t in line(0,1,27)],scale=.115)
# Brows now live on the skin atlas.
o.save()
