"""Run with Python, NumPy, SciPy and Pillow. Dimensions in metres, +Z forward."""
from asset import Outfit
from textiles import seam
import numpy as np
from numpy import sin,cos,pi,linspace as line

import anatomy
from asset import here
import sys
if '--outfit' not in sys.argv:
    Outfit(dressed=False).save(here/'Foundation.glb')
if '--foundation' in sys.argv:
    sys.exit(0)
o = Outfit(source=here/'Foundation.glb')
for item in [('Coal',[55,54,58]),('Indigo',[88,107,128]),('Check',[153,64,47]),
             ('Navy',[28,37,55]),('Hide',[91,62,47],.53),('Stud',[192,176,154],.38),
             ('Hair',[107,80,61]),('Trim',[143,107,73]),('Edge',[102,99,98]),('Rubber',[36,32,28])]:
    o.material(*item)

def ring(part,mat,rows,start=0,end=2*pi,tint=1,scale=.24):
    a = line(start,end,49)
    points = [[(rx*sin(t),y,z+rz*cos(t)) for t in a] for y,rx,rz,z in rows]
    o.grid(part,mat,points,scale,tint=tint)

def cord(part,mat,path,r):
    p = np.array(path)
    if len(p)>32: p = p[np.r_[0:len(p)-1:2,len(p)-1]]
    d = np.gradient(p,axis=0)
    from asset import unit
    u = unit(np.cross(d,[.01,.021,1]))
    v = unit(np.cross(unit(d),u))
    o.grid(part,mat,[[x+r*(cos(t)*u[i]+sin(t)*v[i]) for t in line(0,2*pi,5)] for i,x in enumerate(p)])

def stud(x,y,z):
    o.grid('Trucker','Stud',[[(x+.007*cos(b)*sin(a),y+.007*sin(b),z+.004*cos(b)*cos(a))
        for a in line(0,2*pi,11)] for b in line(-1.52,1.52,6)])

# Open jacket, lapels and independent shirt fronts
rows = np.array([[.985,.184,.146,-.004],[1.031,.187,.144,-.003],
    [1.068,.183,.134,.003],[1.145,.176,.129,.007],[1.22,.18,.132,.007],
    [1.302,.201,.137,.002],[1.372,.212,.14,.001],[1.426,.217,.132,-.002],
    [1.469,.217,.115,-.004],[1.50,.19,.102,-.007],[1.535,.10,.085,-.006]])
def shell(y,a,extra=0):
    rx,rz,z = [np.interp(y,rows[:,0],col) for col in rows.T[1:]]
    # Tension lines from the pocket corners, underarm and tight waistband.
    waist = np.exp(-((y-1.071)/.059)**2)
    pit = np.exp(-((y-1.302)/.083)**2)*sin(a)**4
    fold = .0024*sin(15*a+1.6*sin(y*13+a))+.0015*cos(24*a-8*y)
    fold += waist*(.004*sin(99*y+5*cos(3*a))+.0025*sin(25*a+24*y))
    fold += .005*pit*sin(105*y+9*cos(a))
    fold *= np.clip((y-.996)/.049,0,1)*np.clip((1.49-y)/.08,0,1)
    depth = rz+extra+fold
    return ((rx+extra+fold)*sin(a),y,z+depth*cos(a)*(1+.13*sin(a)**2))

# Ribbed crew neckline and curved plaid shirttail.
o.grid('Tee','Navy',[[((rx-.021)*sin(a),y-.033*max(0,cos(a))**4*(y-1)/.54,c+(rz-.021)*cos(a))
    for a in line(0,2*pi,49)] for y,rx,rz,c in rows])
shirt = [(.933,.183,.141,-.003),(.99,.18,.139,-.004)]+[(y,x-.011,z-.011,c) for y,x,z,c in rows[1:]]
o.grid('Flannel','Check',[[ (rx*sin(a),y+.021*sin(a)**2*np.clip((1-y)/.07,0,1),c+rz*cos(a))
    for a in line(.139,2*pi-.139,81)] for y,rx,rz,c in shirt[:3]],scale=.05)
for side in [-1,1]:
    o.grid('Flannel','Check',[[ (side*rx*sin(a),y,c+rz*cos(a))
        for a in line(.139+.15*np.clip((y-1.42)/.10,0,1),.68,15)]
        for y,rx,rz,c in shirt[2:-1]],flip=side<0,scale=.05)
ys = line(.985,1.536,54)
def gap(y):
    return .166+.018*cos(11*y)+.38*np.clip((y-1.395)/.139,0,1)**1.45
o.grid('Trucker','Coal',[[shell(y,a) for a in line(gap(y),2*pi-gap(y),81)] for y in ys],
       tint=.83+.045*cos(line(0,12*pi,81)))
for lo,hi in [(.982,1.028),(1.367,1.377)]:
    o.grid('Trucker','Coal',[[shell(y,a,.005) for a in line(gap(y),2*pi-gap(y),81)] for y in line(lo,hi,4)])
# A folded stand follows the back neckline and narrows at the throat.
ring('Trucker','Coal',[(1.506,.121,.113,-.006),(1.517,.122,.114,-.006),
     (1.554,.094,.093,-.005),(1.56,.088,.087,-.005),(1.556,.07,.073,-.005)],.68,2*pi-.68)
ring('Flannel','Check',[(1.493,.092,.10,0),(1.534,.084,.085,0),(1.55,.073,.077,0)],.395,2*pi-.395,scale=.05)
for height in (.989,1.022,1.371):
    seam(o,'Trucker',[shell(height,a,.0056) for a in line(gap(height),2*pi-gap(height),81)],.0037)
for s in [-1,1]:
    o.grid('Trucker','Coal',[[shell(y,s*(gap(y)+t),.004) for t in [0,.16]] for y in ys],flip=s<0)
    for start,end in [(.37,.45),(.74,.97),(2.39,2.24)]:
        path = [shell(y,s*np.interp(y,[1.026,1.37],[start,end]),.002) for y in line(1.026,1.368,34)]
        seam(o,'Trucker',path,.0047)
    for t in [.018,.149]:
        seam(o,'Trucker',[shell(y,s*(gap(y)+t),.0048) for y in ys if y<1.486],.0025)
    seam(o,'Trucker',[shell(y,s*(1.025+.075*sin((y-1.37)*18)),.003) for y in line(1.376,1.493,15)],.0032)
    for y in line(1.003,1.415,5):
        x,_,z = shell(y,s*(gap(y)+.07),.007)
        if s<0: stud(x,y,z)
        else: cord('Trucker','Navy',[(x-.005,y,z),(x+.005,y,z)],.0018)
    for bottom,top,off,shade in [(1.25,1.366,.006,.76),(1.328,1.367,.01,.95)]:
        panel = [[shell(y-.019*(1-abs(t))*(top-y)/(top-bottom),s*(.68+.28*t),off)
                  for t in line(-1,1,9)] for y in line(bottom,top,6)]
        o.grid('Trucker','Coal',panel,flip=s<0,tint=shade)
        cord('Trucker','Edge',panel[0],.0015)
        for i in [0,-1]:
            cord('Trucker','Edge',[row[i] for row in panel],.001)
    stud(*shell(1.326,s*.68,.0125))
    # Turn-down collar, inner check facing and topstitching.
    # Separate rolled edge and pointed leaf. The tips lie against the chest.
    guides = np.array([[[.047,1.488,.126],[.124,1.454,.106]],
                       [[.046,1.505,.114],[.124,1.49,.089]],
                       [[.048,1.532,.096],[.119,1.515,.056]],
                       [[.049,1.556,.082],[.092,1.55,.04]]])
    collar = []
    for row in guides:
        collar.append([((1-t)*row[0]+t*row[1]+[0,.003*sin(pi*t),.009*sin(pi*t)])*[s,1,1] for t in line(0,1,12)])
    o.grid('Trucker','Coal',collar,flip=s<0,tint=.91)
    o.grid('Trucker','Coal',[[row[0],row[0]+[s*.004,0,-.01]] for row in collar],flip=s>0,tint=.62)
    seam(o,'Trucker',np.array(collar[0])+[0,0,.001],.0027)
    for col in [0,-1]:
        cord('Trucker','Coal',[row[col] for row in collar],.0027)
    o.grid('Flannel','Check',[[(s*.041,1.448,.135),(s*.064,1.467,.131)],
        [(s*.032,1.49,.12),(s*.075,1.495,.102)],
        [(s*.035,1.551,.085),(s*.073,1.55,.068)]],scale=.05,flip=s<0)
    # Reinforced slanted hand warmer pocket.
    path = [shell(h,s*(.62+1.97*(h-1.071)),.006) for h in line(1.067,1.207,17)]
    seam(o,'Trucker',path,.0065)
    cord('Trucker','Navy',[shell(h,s*(.62+1.97*(h-1.071)),.009) for h in line(1.073,1.201,15)],.00175)
    # Waist adjusters on the rear band.
    tab = [[shell(y,s*a,.009) for a in line(1.81,2.24,10)] for y in [.989,1.014]]
    o.grid('Trucker','Coal',tab,flip=s<0,tint=.77)
    stud(*shell(1.002,s*2.17,.012))
    # T-pose sleeves, with a folded cuff
    for lo,hi,bias,n in [(.134,.691,0,66),(.642,.697,.004,7)]:
        sleeve=[]
        shade=[]
        for x in line(lo,hi,n):
            r = np.interp(x,[.134,.197,.26,.33,.417,.46,.514,.573,.63,.694],
                            [.064,.077,.072,.065,.058,.056,.059,.055,.046,.041])
            yc = 1.448-.057*(x-.2)
            band = []
            tones = []
            for a in line(0,2*pi,33):
                # Signed folded ridges with a tighter shadow on the inside elbow.
                tuck = 0.
                for k,at in enumerate([.301,.365,.408,.448,.481,.517,.578,.624]):
                    d = x-at-.018*sin(a*2+k*1.73+s)-.009*sin(a+8*k)
                    intensity = [.003,.004,.005,.006,.007,.006,.004,.0045][k]
                    tuck += intensity*(np.exp(-(d/.009)**2)-.76*np.exp(-((d+.011)/.007)**2))
                radius = r+bias+(0 if bias else tuck+.0014*cos(7*a+x*14))
                band.append((s*x,yc+radius*cos(a),-.013+radius*sin(a)))
                tones.append(.91 if bias else .82+np.clip(tuck*22,-.16,.145))
            sleeve.append(band)
            shade.append(tones)
        o.grid('Trucker','Coal',sleeve,flip=s<0,tint=np.array(shade))
        if bias:
            for row in [sleeve[1],sleeve[-2]]:
                cord('Trucker','Edge',row,.0012)
            stud(*sleeve[3][8])
        else:
            for index in (3,19):
                path = np.array([row[index] for row in sleeve[9:]])
                radial = np.array([0,cos(index*pi/16),sin(index*pi/16)])
                path += .001*radial
                o.grid('Trucker','Coal',[[p+radial*.0015+[0,-sin(index*pi/16)*t,cos(index*pi/16)*t]
                       for t in [-.003,.003]] for p in path],tint=.94)
                o.grid('Trucker','Edge',[[p+radial*.002+[0,-sin(index*pi/16)*t,cos(index*pi/16)*t]
                       for t in [-.00052,.00052]] for p in path],scale=.034)

    def denim(y,a):
        cx = np.interp(y,[.1,.52,.86,.98],[.118,.118,.089,.083])
        z = np.interp(y,[.1,.52,.86,.98],[-.014,.011,.029,.004])
        r = np.interp(y,[.105,.18,.32,.49,.59,.78,.93,1],[.061,.054,.062,.064,.071,.089,.092,.084])
        folds = sum(np.exp(-((y-b)/c)**2) for b,c in [(.186,.081),(.493,.072)])
        r += folds*(.0046*sin(133*y+2.6*sin(2*a)+s+sin(43*y))+.0028*cos(91*y+3*a+sin(27*y)))
        r += .002*sin(y*65+cos(a*3))+.003*np.exp(-((y-.58)/.06)**2)
        for k,pos in enumerate((.159,.206,.456,.501,.547,.802,.842)):
            d = y-pos-.026*cos(a+k*2.7)-.007*sin(3*a+s)
            r += .0038*(np.exp(-(d/.01)**2)-np.exp(-((d-.014)/.008)**2))
        # Each leg opens into one half of the seat. Both halves share fly and centre back.
        blend = np.clip((y-.802)/.108,0,1)
        blend = blend*blend*(3-2*blend)
        angle = (a+pi/2)*.5
        width = np.interp(y,[.8,.89,.95,1],[.164,.176,.177,.167])
        depth = np.interp(y,[.8,.86,.93,1],[.102,.128,.139,.118])
        dx = max(0,cx+r*sin(a))*(1-blend)+width*sin(angle)*blend
        dz = (z+(r+.027*np.clip((y-.61)/.25,0,1))*cos(a))*(1-blend)+depth*cos(angle)*blend
        # The ankle wraps around the boot shaft, with a higher break over the laces.
        cuff = np.clip((.165-y)/.055,0,1)
        lift = cuff*max(0,cos(a))**2
        dx = dx*(1-cuff)+(.118+.066*sin(a))*cuff
        dz = dz*(1-cuff)+(-.007+.074*cos(a))*cuff
        return s*dx,y+.033*lift,dz+.014*lift
    legs = line(.088,.996,101)
    angles = line(-pi/2,1.5*pi,33)
    faded = .72+.065*sin(legs*138)*np.exp(-((legs-.51)/.1)**2)
    wear = (.24*np.exp(-((legs-.692)/.153)**2)+.155*np.exp(-((legs-.487)/.068)**2))[:,None]*np.maximum(0,cos(angles))**2
    o.grid('Jeans','Indigo',[[denim(y,a) for a in angles] for y in legs],flip=s<0,
           tint=faded[:,None]+wear-.115*sin(angles)**6+.038*cos(angles*4))
    for angle in [pi/2,pi/2+.065]:
        cord('Jeans','Indigo',[denim(y,angle) for y in legs],.0018)
    for y in [.091,.102]:
        cord('Jeans','Indigo',[denim(y,a) for a in angles],.002)
    # Follow the back panel at fixed horizontal offsets through the hip blend.
    def back_panel(y,t):
        y -= .018*(1-abs(t))*(.92-y)/.095
        u = .089-.046*t
        lo,hi = pi/2,1.5*pi
        for _ in range(10):
            mid = (lo+hi)*.5
            if abs(denim(y,mid)[0])>u: lo=mid
            else: hi=mid
        return [s*u,y,denim(y,mid)[2]-.004]
    pocket = [[back_panel(y,t) for t in line(-1,1,11)] for y in line(.825,.92,9)]
    o.grid('Jeans','Indigo',pocket,flip=s<0,tint=.75)
    for row in (pocket[0],pocket[-2],pocket[-1]):
        cord('Jeans','Trim',row,.0011)
    for i in [0,-1]:
        cord('Jeans','Trim',[row[i] for row in pocket],.0011)
    from footwear import boot
    boot(o,s,cord)
for back in [0,pi]:
    cord('Jeans','Indigo',[np.array(denim(y,back*2-pi/2))+[0,0,.001*cos(back)]
                           for y in line(.81,.985,20)],.0025)
from groom import groom
groom(o,anatomy.body)
o.save()
