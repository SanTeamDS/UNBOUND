"""UNBOUND R4: original, procedural, hand-designed anatomical base mesh.
No donor model/texture/topology/skin input. The optional JSON contains ONLY names,
parents and centres of the existing animation driver's joints for compatibility.
Axes: metres, +Y up, +Z face, +X character left. Neutral active adult proportions.
"""
from pathlib import Path
import math, json, struct, itertools, collections
import numpy as np
from scipy.interpolate import PchipInterpolator
from scipy.spatial.transform import Rotation
from scipy.special import expit
from scipy import sparse
from scipy.sparse.csgraph import connected_components
ROOT=Path(__file__).resolve().parents[2]
HERE=Path(__file__).resolve().parent
CAL=HERE/'driver-joint-anchors.json'
if not CAL.exists():CAL=ROOT/'review/character-original-R4/native-joint-anchors.json'
TAU=math.tau
PI=math.pi
def vec(x):return np.array(x,dtype='f8')
def ss(a,b,v):
 t=np.clip((v-a)/(b-a),0,1);return t*t*(3-2*t)
def ga(v,s):return np.exp(-.5*(v/s)**2)
def unit(v):
 n=np.linalg.norm(v);return v/max(n,1e-12)
def mix(a,b,t):return np.asarray(a)*(1-t)+np.asarray(b)*t
def blend(d,e,t):
 q=collections.defaultdict(float)
 for k,v in d.items():q[k]+=v*(1-t)
 for k,v in e.items():q[k]+=v*t
 return dict(q)
def single(name):return {name:1.}
def packedw(d):
 w=sorted([(k,v) for k,v in d.items() if v>1.e-6], key=lambda x:-x[1])[:4]
 den=sum(v for _,v in w)
 return {k:v/den for k,v in w}
dr=json.loads(CAL.read_text())
joints={k:vec(v['p']) for k,v in dr.items()};joints['Jaw']=vec([0.,1.659,-.024])
parents={k:v['parent'] for k,v in dr.items()}
# Never use the source's unusually long wrist-to-tip span as a geometric template.
# Original proportion calibration; gameplay driver remains untouched.
for side,sign in [('Left',1.),('Right',-1.)]:
 old=joints[side+'Hand'].copy();new=vec([sign*.704,1.421,-.009])
 joints[side+'LowerArm']=vec([sign*.469,1.436,-.016])
 joints[side+'Hand']=new
 for name in list(joints):
  if name.startswith(side) and any(t in name for t in ('Thumb','Index','Middle','Ring','Little')):
   joints[name]=new+(joints[name]-old)*.755
 joints['B-handProp.'+('L' if sign>0 else 'R')]=new+vec([sign*.077,-.018,.006])
# No pelvis, head or hand geometry is taken from the driver. Binary contains
# this character's independently generated surface and original display-rest.
class Mesh:
 def __init__(self):
  self.v=[];self.w=[];self.col=[];self.f=[];self.chart=[];self.uv=[];self.mat=[]
 def vert(self,p,w,c=(1.,1.,1.,1.)):
  i=len(self.v);self.v.append(vec(p));self.w.append(packedw(w));self.col.append(tuple(c));return i
 def tri(self,a,b,c,mat,chart,tex):
  if len({a,b,c})!=3:return
  self.f.append((a,b,c)); self.mat.append(mat);self.chart.append(chart);self.uv.append(tex)
 def bands(self,a,b,mat,chart,v0,v1,skip=()):
  n=len(a);m=len(b); i=j=0
  while i<n or j<m:
   ua=i/n;ub=j/m;aa=a[i%n];bb=b[j%m]
   ni=(i+1)/n if i<n else 3;nj=(j+1)/m if j<m else 3
   if abs(ni-nj)<1.e-8:
    if i not in skip:
     self.tri(aa,a[(i+1)%n],b[(j+1)%m],mat,chart,[(ua,v0),(ni,v0),(nj,v1)])
     self.tri(aa,b[(j+1)%m],bb,mat,chart,[(ua,v0),(nj,v1),(ub,v1)])
    i+=1;j+=1
   elif ni<nj:
    self.tri(aa,a[(i+1)%n],bb,mat,chart,[(ua,v0),(ni,v0),(ub,v1)]);i+=1
   else:
    self.tri(aa,b[(j+1)%m],bb,mat,chart,[(ua,v0),(nj,v1),(ub,v1)]);j+=1
 def cap(self,ring,p,w,mat,chart,at=1.):
  idx=self.vert(p,w,np.mean([self.col[i] for i in ring],axis=0))
  for i in range(len(ring)):
   a=i/len(ring);b=(i+1)/len(ring)
   self.tri(ring[i],ring[(i+1)%len(ring)],idx,mat,chart,[(a,.99 if at else .01),(b,.99 if at else .01),((a+b)*.5,at)])
 def patch(self,rings,mat,chart):
  for i in range(len(rings)-1):self.bands(rings[i],rings[i+1],mat,chart,i/(len(rings)-1),(i+1)/(len(rings)-1))

m=Mesh()
# Original silhouette measurements from concept proportions. Front and back
# body depth are independent curves, so no spherical chest or jutting abdomen.
# Rows: height, half-width, +Z surface, -Z surface.
profile=np.array([
 [.865,.168,.104,-.120],[.900,.170,.109,-.123],[.935,.166,.111,-.122],
 [.975,.162,.109,-.112],[1.015,.147,.105,-.095],[1.060,.137,.103,-.083],
 [1.100,.139,.105,-.082],[1.155,.145,.106,-.086],[1.205,.151,.108,-.093],
 [1.265,.162,.116,-.101],[1.320,.169,.125,-.108],[1.365,.179,.127,-.112],
 [1.407,.191,.117,-.114],[1.443,.201,.100,-.105],[1.467,.194,.083,-.093],
 [1.490,.160,.071,-.081],[1.507,.122,.067,-.072],[1.527,.085,.064,-.064],
 [1.547,.065,.060,-.052],[1.563,.058,.068,-.047],[1.579,.052,.098,-.047],
 [1.590,.056,.112,-.050],[1.606,.062,.121,-.055],[1.622,.067,.121,-.060],
 [1.642,.070,.116,-.065],[1.661,.074,.111,-.071],[1.682,.077,.110,-.074],
 [1.704,.077,.112,-.074],[1.727,.0775,.116,-.073],[1.750,.076,.111,-.069],
 [1.769,.070,.103,-.063],[1.792,.054,.084,-.046],[1.808,.031,.062,-.023],
 [1.815,.019,.049,-.003]])
shape=PchipInterpolator(profile[:,0],profile[:,1:],axis=0)
N=112
ys=sorted(set([.865,.885,.905,.925,.945,.965,.985,1.005,1.025,1.055,1.085,1.115,1.145,1.175,1.205,1.235,1.265,1.294,1.314,1.331,1.350,1.370,1.390,1.409,1.429,1.448,1.466,1.482,1.498,1.510,1.522,1.536,1.549,1.559,1.569,1.579,1.587,*[round(x,4) for x in np.arange(1.592,1.754,.004)],1.761,1.769,1.777,1.784,1.791,1.798,1.804,1.809,1.813,1.815]))
def pelvisw(x,y,z):
 # Hip flexion is distributed over the whole hip envelope including its medial saddle.
 q=float((1-ss(.773,1.039,y))*(.67+.31*ss(.0,.112,abs(x)))*(.99-.12*ss(.025,.12,-z)));left=float(ss(-.106,.106,x))
 return blend(single('Hips'),blend(single('RightUpperLeg'),single('LeftUpperLeg'),left),q)
def trunk_w(x,y,z):
 s='Left' if x>=0 else 'Right';ax=abs(x)
 if y<1.53:
  base=blend(pelvisw(x,y,z),single('Spine'),float(ss(.990,1.15,y)))
  base=blend(base,single('Chest'),float(ss(1.16,1.34,y)))
  shoulder=ss(.080,.158,ax)*ss(1.32,1.465,y)
  base=blend(base,single(s+'Shoulder'),float(shoulder*.78))
  base=blend(base,single(s+'UpperArm'),float(ss(.146,.209,ax)*ss(1.32,1.42,y)*.67))
  return blend(base,single('Neck'),float(ss(1.491,1.53,y))*(1-ss(.060,.126,ax)))
 base=blend(single('Neck'),single('Head'),float(ss(1.568,1.602,y)))
 jaw=float(ss(1.565,1.589,y)*(1-ss(1.625,1.641,y))*ss(-.008,.076,z))
 return blend(base,single('Jaw'),jaw*.77)
def torso_point(y,theta):
 orig_y=y
 a,front,back=shape(y);si,co=np.sin(theta),np.cos(theta);ax=abs(si)
 exp=.89+.11*ss(1.49,1.58,y)
 x=a*np.sign(si)*ax**exp
 # Moderate adult trunk, not an exaggerated athletic V: volume comes from
 # both the transverse waist and the lower abdominal/lumbar depth.
 x+=np.sign(si)*ax**.9*(.015*ga(y-1.100,.083)+.0065*ga(y-1.223,.092));X=abs(x)
 z=(front+back)*.5+(front-back)*.5*np.sign(co)*abs(co)**exp
 z+=max(co,0)*(.0105*ga(y-1.094,.088)+.004*ga(y-1.182,.096))-.0095*max(-co,0)*ga(y-1.111,.102)
 # Anthropometric contours: lower thorax, lateral lats and iliac crest, independent of front depth.
 x+=np.sign(x)*( .008*ga(X-.149,.030)*ga(y-1.304,.063)-.003*ga(X-.142,.022)*ga(y-1.184,.057)+.005*ga(X-.145,.031)*ga(y-.990,.024) )
 # Chest, costal arch, abdominal wall and back masses are low-relief; the
 # silhouette is already carried by the profile. More density is not more bulk.
 fr=ss(.04,.78,co);rear=ss(.04,.78,-co)
 z+=fr*(.009*ga(X-.081,.050)*ga(y-1.355,.040)-.006*ga(x,.014)*ga(y-1.355,.059)
        +.004*ga(y-(1.468-.12*X),.008)*ga(X-.078,.045)
        -.003*ga(y-(1.255+.36*X),.011)*ga(X-.062,.06)
        +.003*ga(X-.036,.018)*ga(y-1.170,.073)-.002*ga(x,.005)*ga(y-1.108,.008))
 z-=rear*(.010*ga(X-.067,.039)*ga(y-1.339,.057)-.006*ga(x,.013)*ga(y-1.224,.134)
        +.010*ga(X-.083,.051)*ga(y-.946,.047)-.009*ga(x,.010)*ga(y-.927,.037))
 # Pectoral lower border, outer deltoid groove, sternum-to-clavicle, latissimus and spinal groove.
 z+=fr*( .013*ga(X-.091,.056)*ga(y-1.383,.053)-.006*ga(y-(1.331-.09*X),.011)*ga(X-.083,.055)
          +.006*ga(y-(1.446+.103*X),.0064)*ga(X-.078,.057)-.0038*ga(X-.011,.009)*ga(y-1.460,.022)
          +.005*ga(X-.042,.025)*ga(y-1.220,.076)-.004*ga(x,.008)*ga(y-1.193,.079)
          +.003*ga(abs(y-1.158)-.043,.009)*ga(X-.040,.029)-.0035*ga(x,.005)*ga(y-1.096,.006))
 z-=rear*( .008*ga(X-.061,.036)*ga(y-1.395,.044)+.008*ga(X-.031,.021)*ga(y-1.239,.085)
          -.005*ga(x,.010)*ga(y-1.325,.109)+.0065*ga(X-.109,.046)*ga(y-1.294,.066))
 # Natural iliac crest, flank and gluteal envelopes. The pelvis remains load-
 # bearing in profile rather than interpolating directly from thigh to a tube.
 if .866<y<1.24:
  x+=np.sign(si)*abs(si)**1.5*(.0065*ga(y-.973,.051)+.0023*ga(y-1.024,.048))
  z+=fr*(.0049*ga(x,.085)*ga(y-1.118,.064)-.0021*ga(y-(1.024+.22*X),.011)*ga(X-.081,.057)
        -.0027*ga(x,.007)*ga(y-1.097,.009))
  z-=rear*(.0046*ga(X-.075,.047)*ga(y-.948,.043)-.0028*ga(X-.046,.013)*ga(y-1.026,.018))
 # Sternocleidomastoid relief follows the head, not a hollow cylinder.
 z+=fr*.0037*ga(X-(.022+.45*(y-1.53)),.007)*ga(y-1.555,.034)
 if y>1.565:
  # Preserve forehead vault while moving the orbit to halfway up the whole head.
  y=y-.010*ss(1.669,1.693,y)*(1-ss(1.713,1.753,y))
  # Mouth, chin, cheeks, supraorbital ridge, bridge, tip and nostril wings.
  z+=fr*(.008*ga(x,.024)*ga(y-1.594,.012)
      +.008*ga(X-.047,.018)*ga(y-1.667,.019)
      -.005*ga(X-.052,.017)*ga(y-1.632,.020)
      -.0075*ga(X-.030,.017)*ga(y-1.688,.0105)
      +.0063*ga(X-.029,.020)*ga(y-(1.703+.05*X-.12*abs(X-.026)),.008)
      +.0048*ga(X-.041,.015)*ga(y-1.676,.012)-.0025*ga(X-.031,.017)*ga(y-1.681,.005)
      -.0037*ga(X-.028,.017)*ga(y-1.689,.007)+.0036*ga(x,.008)*ga(y-1.694,.010)
      +.015*ga(x,.0085)*ga(y-1.678,.021)+.023*ga(x,.0095)*ga(y-1.659,.0075)
      +.007*ga(X-.011,.005)*ga(y-1.656,.005)
      -.0033*ga(X-.010,.0035)*ga(y-1.651,.0030)
      +.0026*ga(x,.025)*ga(y-1.638,.006)
      +.0031*ga(x,.021)*ga(y-1.626,.005)-.0012*ga(x,.022)*ga(y-1.632,.003)
      -.002*ga(x,.021)*ga(y-1.613,.0065)
      +.004*ga(X-.007,.0037)*ga(y-1.644,.007)-.0034*ga(x,.0032)*ga(y-1.644,.007)
      +.0048*ga(X-.012,.0045)*ga(y-1.654,.004)-.004*ga(X-.014,.0038)*ga(y-1.6508,.0027)
      -.0035*ga(X-.024,.004)*ga(y-1.6315,.004)+.005*ga(X-.041,.020)*ga(y-1.669,.016)
      -.0049*ga(X-.060,.013)*ga(y-1.693,.020)+.004*ga(X-.041,.015)*ga(y-1.614,.014))
 if 1.27<orig_y<1.46:
  x-=np.sign(x)*.017*ga(abs(x)-.180,.036)*ga(orig_y-1.350,.050)
 if 1.27<orig_y<1.47:
  # Front pectoral fold and rear latissimus fold precede the real axillary hollow.
  z+=.013*ss(.015,.074,z)*ga(abs(x)-.162,.040)*ga(orig_y-(1.375+.18*(abs(x)-.153)),.031)
  z-=.010*ss(.009,.058,-z)*ga(abs(x)-.160,.040)*ga(orig_y-(1.374+.14*(abs(x)-.150)),.042)
 # Clavicle rises and tapers toward the acromion; costal edge and obliques
 # are shallow directional ridges rather than a uniform smooth cylinder.
 if 1.030<orig_y<1.515:
  z+=fr*(.0065*ga(y-(1.468+.046*X-.30*X*X),.0085)*ga(X-.088,.058)
         -.0038*ga(y-(1.450+.065*X),.012)*ga(X-.092,.051)
         +.0033*ga(X-.097,.046)*ga(y-1.350,.034)
         -.0034*ga(y-(1.291-.26*X),.017)*ga(X-.111,.053)
         +.0029*ga(X-(.094+.19*(y-1.17)),.016)*ga(y-1.15,.079))
  z-=rear*(.0040*ga(X-(.081+.21*(y-1.37)),.026)*ga(y-1.385,.053)
           -.0031*ga(y-(1.385-.39*X),.011)*ga(X-.089,.047))
 if 1.565<orig_y<1.702:
  # Mandibular ramus widens near the jaw angle while the submandibular plane tucks back near the neck.
  x+=np.sign(x)*ss(.45,.94,abs(si))*(.0034*ga(orig_y-(1.614-.011*co),.018)-.0028*ga(orig_y-(1.579-.007*co),.014))
  z+=fr*(.0038*ga(X-.017,.009)*ga(y-1.649,.009)-.0025*ga(X-.023,.004)*ga(y-1.639,.011))
 if orig_y>1.564:
  # Narrow the chin symphysis, keep the posterior gonial angle behind it, and
  # support the cheek below the orbit. A small jawline break separates neck and head.
  x-=np.sign(x)*(.0048*ga(orig_y-1.594,.020)*ss(.18,.95,co)*abs(si)**.65)
  z+=fr*(.0028*ga(x,.020)*ga(orig_y-1.603,.012)
         -.0055*ga(x,.034)*ga(orig_y-1.578,.009)
         +.0042*ga(X-.046,.017)*ga(orig_y-1.670,.018)
         -.0028*ga(X-.027,.0046)*ga(orig_y-(1.634+.73*(.029-X)),.012))
 return vec([x,orig_y,z])
def facecolor(p,theta):
 x,y,z=p;X=abs(x);f=float(ss(.4,.8,np.cos(theta)))
 c=np.array([.85,.68,.57])
 if y>1.57:
  # Neutral tone variation is authored from feature positions, not photos.
  lips=f*ga(x,.023)*ga(y-1.632,.0049)
  brow=f*ga(X-.033,.019)*ga(y-(1.7125+.046*X-.5*(X-.03)**2),.0032)
  stubble=f*ss(1.570,1.595,y)*(1-ss(1.611+.5*X,1.635+.5*X,y))*.12
  c=mix(c,[.65,.37,.31],lips*.81);c=mix(c,[.26,.19,.16],brow*.23)
  c=mix(c,[.29,.19,.16],f*.62*ga(X-.0108,.0032)*ga(y-1.652,.0021));c=mix(c,[.39,.24,.21],f*.7*ga(x,.019)*ga(y-1.6312,.0018))
  c=mix(c,[.49,.43,.38],stubble)
  c=mix(c,[.69,.49,.40],f*.22*ga(X-.042,.023)*ga(y-1.662,.014))
 if 1.26<y<1.46:
  ar=f*ga(X-.098,.0080)*ga(y-1.353,.0058);c=mix(c,[.66,.47,.40],.45*ar)
 return (*c,1.)
tr=[]
for y in ys:
 ring=[]
 for i in range(N):
  th=TAU*i/N;p=torso_point(y,th)
  ring.append(m.vert(p,trunk_w(*p),facecolor(p,th)))
 tr.append(ring)
holes={}
for side,center in [(1,N//4),(-1,3*N//4)]:
 low=ys.index(1.331);hi=ys.index(1.482);a=center-10;b=center+10
 holes[('arm',side)]=(low,hi,a,b)
 # ear is integrated into the skull via an actual perimeter, not floating spheres.
 holes[('ear',side)]=(ys.index(1.652),ys.index(1.700),center-3,center+3)
 # The two nostrils are actual small recesses welded to independent openings in the face.
 nas0=(1 if side>0 else N-5)
 holes[('nostril',side)]=(ys.index(1.648),ys.index(1.664),nas0,nas0+4)
 eye_center=(8 if side>0 else N-8)
 holes[('eye',side)]=(ys.index(1.684),ys.index(1.712),eye_center-5,eye_center+5)
holes[('mouth',0)]=(ys.index(1.616),ys.index(1.648),-8,8)
for j,(lo,hi) in enumerate(zip(ys[:-1],ys[1:])):
 skip=set()
 for jl,jh,a,b in holes.values():
  if jl<=j<jh:skip.update(i%N for i in range(a,b))
 mat='shorts' if hi<=.985 else 'skin'
 m.bands(tr[j],tr[j+1],mat,'axial', (lo-.865)/.955,(hi-.865)/.955,skip)
m.cap(tr[-1],(0,1.819,.024),single('Head'),'skin','axial')
def boundary(h):
 jl,jh,a,b=h
 return ([tr[jl][i] for i in range(a,b)]+[tr[j][b] for j in range(jl,jh)]
      +[tr[jh][i] for i in range(b,a,-1)]+[tr[j][a] for j in range(jh,jl,-1)])
# There are two topological leg openings, joined by a shared curved saddle; no
# hidden cone between the thighs. Welded centreline never duplicates skin weights.
bridge=[]
for j in range(1,17):
 t=j/17;p=vec([0,.865-.044*np.sin(PI*t)**1.25, mix(torso_point(.865,PI)[2],torso_point(.865,0)[2],t)])
 bridge.append(m.vert(p,pelvisw(*p),(.85,.68,.57,1.)))
def smoothring(p,th,y,r_x,front,back,cx,s):
 si=np.sin(th);co=np.cos(th);ex=.92
 xx=cx+np.sign(si)*abs(si)**ex*r_x
 zz=(front+back)*.5+(front-back)*.5*np.sign(co)*abs(co)**ex
 # Medial/lateral gastrocnemius heads, patella and tibial ridge.
 zz+=ss(-.1,.8,co)*(.012*ga(y-.515,.027)*ga(xx-cx,.028)+.003*ga(y-.365,.08)*ga(xx-cx,.009))
 zz-=ss(-.1,.6,-co)*(.009*ga(y-(.351+.027*s*si),.043)-.004*ga(y-.252,.044))
 xx+=s*(.005*max(0,s*si)*ga(y-.348,.041)-.006*max(0,-s*si)*ga(y-.319,.036))
 zz-=.0045*max(0,-co)**3*ga(y-.185,.046)
 xx+=s*(.004*max(0,s*si)*ga(y-.151,.015)-.005*max(0,-s*si)*ga(y-.163,.019))
 return vec([xx,y,zz])
def legw(y,s):
 n='Left' if s>0 else 'Right'
 w=blend(single('Hips'),single(n+'UpperLeg'),1-ss(.824,.99,y))
 w=blend(w,single(n+'LowerLeg'),1-ss(.462,.574,y))
 return blend(w,single(n+'Foot'),1-ss(.090,.161,y))
legprof=np.array([[.129,.032,.019,-.046],[.155,.033,.024,-.047],[.205,.037,.031,-.052],
 [.270,.047,.046,-.057],[.331,.055,.054,-.057],[.383,.053,.061,-.045],[.445,.042,.065,-.028],
 [.485,.042,.069,-.018],[.515,.045,.067,-.015],[.549,.046,.069,-.023],[.602,.053,.070,-.039],
 [.660,.061,.079,-.055],[.715,.070,.088,-.077],[.763,.077,.095,-.089],[.801,.079,.096,-.090],[.822,.080,.100,-.091]])
legshape=PchipInterpolator(legprof[:,0],legprof[:,1:],axis=0)
for s in (1,-1):
 label='Left' if s>0 else 'Right'; chart='leg'+label; ring0=tr[0]
 loop=(ring0[:N//2+1]+bridge if s>0 else ring0[N//2:]+[ring0[0]]+list(reversed(bridge)))
 p0=np.array([m.v[i] for i in loop]);cx=s*.090;cz=.006
 phi=np.arctan2((p0[:,0]-cx)/.085,(p0[:,2]-cz)/.103)
 prev=loop; py=.853
 for y in [.822,.808,.791,.768,.742,.715,.680,.645,.609,.575,.550,.531,.516,.501,.483,.462,.442,.412,.379,.345,.305,.270,.228,.201,.177,.152,.138,.129]:
  rx,fr,ba=legshape(y);cx=s*(.088+.030*(1-ss(.46,.93,y)));r=[]
  for th in phi:
   p=smoothring(None,th,y,rx,fr,ba,cx,s)
   # Lateral/medial quadriceps, condyles and tibial crest preserve a shaped knee in profile.
   p[0]+=s*(.006*ga(y-.615,.068)*max(0,s*np.sin(th))-.004*ga(y-.559,.031)*max(0,-s*np.sin(th)))
   p[2]+=ss(.05,.70,np.cos(th))*(.005*ga(y-.521,.021)*ga(p[0]-cx,.022)+.006*ga(y-.669,.072)*ga(p[0]-cx,.027))
   r.append(m.vert(p,blend(legw(y,s),pelvisw(*p),float(ss(.678,.822,y))*(1-.28*ss(.045,.100,abs(p[0])))),(.85,.68,.57,1.)))
  m.bands(prev,r,'shorts' if y>=.715 else 'skin',chart,1-py/.87,1-y/.87);prev=r;py=y
 # Continuous ankle-to-heel, instep, toe box and an actual raised medial arch.
 footsec=[(.117,.032,.032,-.050),(.103,.034,.045,-.055),(.090,.036,.058,-.064),
 (.077,.037,.076,-.073),(.064,.039,.096,-.077),(.053,.042,.123,-.079),
 (.043,.045,.151,-.080),(.034,.046,.177,-.081),(.024,.046,.186,-.079),
 (.014,.044,.184,-.075),(.007,.042,.175,-.068)]
 for yi,(y,rx,fr,ba) in enumerate(footsec):
  r=[]
  for th in phi:
   si=np.sin(th);co=np.cos(th);rel=np.sign(si)*abs(si)**.78
   cx=s*.118;z=.5*(fr+ba)+.5*(fr-ba)*np.sign(co)*abs(co)**.71
   width=rx*(.79+.24*ss(.015,.095,z));x=cx+rel*width
   medial=-s*rel
   z+=ss(.105,.17,z)*(.006*medial+.0022*np.cos(PI*(rel*.5+.5)*8))
   sole=(1-ss(.014,.053,y))*.013*ss(.1,.85,medial)*ga(z-.033,.033)
   p=vec([x,y+sole,z]);w=blend(single(label+'Foot'),single(label+'Toes'),float(ss(.104,.163,z)))
   if yi==0:w=blend(legw(.129,s),w,.55)
   r.append(m.vert(p,w,(.85,.68,.57,1.)))
  m.bands(prev,r,'skin',chart,1-py/.87,1-y/.87);prev=r;py=y
 m.cap(prev,(s*.118,.004,.046),single(label+'Foot'),'skin',chart)


# Upper limbs: custom angular envelopes and continuous palm/digit branching.
SK=(.85,.68,.57,1.); hd=single('Head')
def armw(label,x):
 w=blend(single(label+'Shoulder'),single(label+'UpperArm'),float(ss(.166,.247,x)))
 w=blend(w,single(label+'LowerArm'),float(ss(.428,.509,x)))
 return blend(w,single(label+'Hand'),float(ss(.679,.732,x)))
def rotate_near(r0,r1,plane):
 # Select the actual matching start/winding so nonuniform boundary tessellation
 # can't helical-twist the first ring. Vertex indices on the ring are preserved.
 a=np.asarray([plane(m.v[k]) for k in r0]);b=np.asarray([plane(m.v[k]) for k in r1])
 a=(a-a.mean(axis=0))/np.maximum(np.ptp(a,axis=0),.001)
 b=(b-b.mean(axis=0))/np.maximum(np.ptp(b,axis=0),.001)
 tar=np.array([a[int(i*len(a)/len(b))] for i in range(len(b))])
 opts=[((np.roll(b[::direction],-offset,axis=0)-tar)**2).mean() for direction in (1,-1) for offset in range(len(b))]
 which=int(np.argmin(opts));drn=1 if which<len(b) else -1; off=which%len(b);q=list(r1[::drn]);return q[off:]+q[:off]
def cylangle(ids,axis_u,axis_v):
 arr=np.asarray([m.v[i] for i in ids]);db=arr-arr.mean(axis=0);u=db@axis_u;v=db@axis_v
 return np.arctan2(v/ max(np.ptp(v),.001),u/max(np.ptp(u),.001))
def finger(s,label,kind,start):
 if kind=='Thumb':names=[label+kind+k for k in ('Metacarpal','Proximal','Distal')]
 else:names=[label+kind+k for k in ('Proximal','Intermediate','Distal')]
 p=[joints[k] for k in names];end=p[2]+unit(p[2]-p[1])*({'Little':.013,'Thumb':.017}.get(kind,.016))
 axis=unit(end-p[0]);up=unit(vec([0,1,0])-axis*axis[1]);across=unit(np.cross(up,axis));phi=cylangle(start,up,across)
 prev=start;chart=label+kind;clear={'Little':.0086,'Ring':.0096,'Middle':.0104,'Index':.0099,'Thumb':.0114}[kind]
 if kind=='Thumb':
  startcenter=np.mean([m.v[i] for i in start],axis=0)
  first=mix(startcenter,p[1],.45);first[2]=max(first[2],startcenter[2]+.0115);seq=[(first,.001,.1,.76), (mix(first,p[1],.58),.015,.45,1.02), (p[1],.030,.7,1.04)]
 else:
  first=mix(p[0],p[1],.24);seq=[(first,.008,.18,1.),(mix(p[0],p[1],.69),.022,.31,.89),(p[1],.036,.55,1.)]
 seq +=[(mix(p[1],p[2],.37),.047,.72,.88),(mix(p[1],p[2],.73),.055,1.12,.84),
        (p[2],.063,1.5,.9),(mix(p[2],end,.49),.071,1.90,.83),(mix(p[2],end,.85),.078,2.,.62)]
 for j,(center,_,blendp,rad) in enumerate(seq):
  w=blend(single(names[0]),single(names[1]),min(1,blendp)) if blendp<=1 else blend(single(names[1]),single(names[2]),blendp-1)
  ring=[]
  for th in phi:
   co,si=np.cos(th),np.sin(th)
   radial=clear*rad;dorsal=.85*co
   if j>=len(seq)-3 and co>0:dorsal=min(dorsal,.68+.13*ss(.37,.88,abs(si)))
   # Knuckle on the dorsal joint, rounded pad on ventral side, slender shaft between.
   kn=(.0013 if j in (2,5) else 0)*max(0,co);pad=(.0012 if j in (6,7) else .0003)*max(0,-co)
   v=center+up*(radial*dorsal+kn-pad)+across*radial*np.sign(si)*abs(si)**.86
   nail=ss(.45,.88,co)*float(j>=len(seq)-2)*(1-.18*ss(.60,.88,abs(si)));color=tuple(mix(np.array(SK),vec([.95,.76,.71,1]),nail*.82))
   ring.append(m.vert(v,w,color))
  m.bands(prev,ring,'skin',chart,j/len(seq),(j+1)/len(seq));prev=ring
 m.cap(prev,end,single(names[-1]),'skin',chart)
armprof=np.array([[.203,.063,.071,1.424,-.012],[.220,.070,.075,1.428,-.012],
 [.250,.065,.067,1.431,-.009],[.288,.057,.058,1.431,-.011],[.326,.054,.053,1.431,-.010],
 [.365,.051,.049,1.430,-.010],[.404,.042,.044,1.431,-.013],[.436,.036,.039,1.433,-.015],
 [.469,.034,.038,1.436,-.017],[.499,.035,.041,1.433,-.013],[.535,.039,.043,1.430,-.010],
 [.572,.036,.039,1.428,-.008],[.610,.030,.035,1.426,-.008],[.657,.023,.030,1.423,-.009],
 [.688,.020,.028,1.422,-.010],[.703,.020,.028,1.421,-.009]])
armshape=PchipInterpolator(armprof[:,0],armprof[:,1:],axis=0)
for s in (1,-1):
 label='Left' if s>0 else 'Right'; chart=label+'Arm';prev=boundary(holes['arm',s])
 phi=cylangle(prev,vec([0,1,0]),vec([0,0,1]));lastx=.183
 for x in [.203,.214,.226,.241,.258,.278,.303,.329,.354,.379,.402,.426,.445,.459,.469,.480,.494,.509,.527,.549,.574,.600,.625,.651,.674,.69,.703]:
  ry,rz,cy,cz=armshape(x);ring=[]
  # The humeral envelope follows the corrected shoulder centre, not 30 mm below it.
  cy+=.0255*(1-ss(.222,.473,x));ry*=1-.115*ga(x-.321,.084)
  rz+=.0075*ga(x-.266,.059);ry-=.0038*ga(x-.547,.039);rz-=.0023*ga(x-.536,.035)
  for th in phi:
   yy=np.cos(th);zz=np.sin(th);y=cy+ry*yy;z=cz+rz*zz
   z+=ss(.04,.8,zz)*(.009*ga(x-.353,.049)+.011*ga(x-.223,.044)*ga(yy+.46,.47))-ss(.04,.8,-zz)*(.006*ga(x-.338,.052)+.008*ga(x-.219,.041)*ga(yy+.43,.5))
   y+=.005*max(yy,0)*ga(x-.229,.033)-.004*max(-yy,0)*ga(x-.37,.05)
   y+=.0215*max(-yy,0)*ga(x-.242,.048)-.0047*max(yy,0)*ga(x-.224,.039)
   ring.append(m.vert((s*x,y,z),armw(label,x),SK))
  m.bands(prev,ring,'skin',chart,(lastx-.182)/.522,(x-.182)/.522);prev=ring;lastx=x
 # At the palm tip, two skin sheets are sewn to four separate digit contours.
 # Only the outer borders are rounded off. Finger webs share their actual edge.
 fingers=['Little','Ring','Middle','Index']
 base=np.array([joints[label+k+'Proximal'] for k in fingers])
 alongs=np.array([base[0,2]-.0105,*[(a+b)/2 for a,b in zip(base[:-1,2],base[1:,2])],base[-1,2]+.0105])
 zs=np.interp(np.arange(17),[0,4,8,12,16],alongs);tip_y=np.interp(zs,base[:,2],base[:,1]);tip_x=np.interp(zs,base[:,2],s*base[:,0])
 palms=[];parts=[]
 for j,t in enumerate([.035,.18,.38,.58,.77,.91,1.]):
  top=[];bot=[];mids={};ax=.703*(1-t)+tip_x*t
  z=mix(np.linspace(-.036,.018,17),zs,t);cy=mix(1.421,tip_y,t)
  for i in range(17):
   n=(i-8)/8.;fac=(1-.43*abs(n)**3);u=np.interp(t,[0,.28,.59,1],[.019,.021,.017,.0105])
   arch=.0032*(1-n*n)*np.sin(PI*t);x=ax[i];w=armw(label,x)
   kn=(.0015+.0014*np.sin(np.pi*i/4)**2)*ga(t-.88,.12);tendon=.00135*np.sin(np.pi*i/4)**2*ga(t-.65,.24)
   vpad=.0027*ga(n-.53,.32)*ga(t-.46,.27)+.0018*ga(n+.63,.24)*ga(t-.50,.25)
   if t>.77:
    k=fingers[min(3,i//4)];w=blend(w,single(label+k+'Proximal'),.35*ss(.77,1,t))
   top.append(m.vert((s*x,cy[i]+u*fac+arch+kn+tendon,z[i]),w,SK));bot.append(m.vert((s*x,cy[i]-u*fac+arch-vpad,z[i]),w,SK))
   if i in (0,16) or (j==6 and i%4==0):
    mids[i]=m.vert((s*x,cy[i]+arch,z[i]),w,SK)
  ring=top+[mids[16]]+list(reversed(bot))+[mids[0]]
  if j==0:
   p=rotate_near(prev,ring,lambda x:(x[1],x[2]));m.bands(prev,p,'skin',label+'Wrist',0,1.)
  else:
   skip=range(16,18) if j in (2,3) else ()
   m.bands(palms[-1],ring,'skin',label+'Palm',(j-1)/6,j/6,skip)
  palms.append(ring);parts.append((top,bot,mids))
 # Side aperture for the thumb metacarpal; never a separate sphere/imitated thumb.
 low,high=1,3;a,b=16,18
 thumb=([palms[low][i] for i in range(a,b)]+[palms[j][b] for j in range(low,high)]+
       [palms[high][i] for i in range(b,a,-1)]+[palms[j][a] for j in range(high,low,-1)])
 finger(s,label,'Thumb',thumb)
 top,bot,mids=parts[-1]
 for k,kind in enumerate(fingers):
  a=k*4;b=(k+1)*4;loop=top[a:b+1]+[mids[b]]+list(reversed(bot[a:b+1]))+[mids[a]];finger(s,label,kind,loop)
# Integrated helix, antihelix, recessed concha and fleshy lobule. The actual
# cranium hole and ear rim share edges; silhouette shows a cartilage shape.
for s in (1,-1):
 prev=boundary(holes['ear',s]);phi=cylangle(prev,vec([0,1,0]),vec([0,0,1]));chart='Ear'+str(s)
 for j,(lat,ry,rz) in enumerate([(.077,.024,.0145),(.080,.0280,.0145),(.085,.0278,.0138),(.086,.0247,.012),(.082,.021,.010),(.079,.015,.008),(.082,.011,.006),(.079,.006,.003)]):
  ring=[]
  for th in phi:
   co,si=np.cos(th),np.sin(th)
   p=vec([s*(lat+.0027*si-.0044*max(0,-co)+.002*max(0,-si)*max(0,co)),1.678+ry*co,.016+rz*si-.004*co-.002*co*co])
   p[0]=s*max(s*p[0],float(shape(p[1])[0])+.001+.0015*(1 if j in (1,2,3) else 0))
   c=tuple(mix(vec(SK),vec([.72,.47,.40,1]),.32 if j in (4,5,7) else .08));ring.append(m.vert(p,hd,c))
  m.bands(prev,ring,'skin',chart,j/8,(j+1)/8);prev=ring
 m.cap(prev,(s*.078,1.675,.019),hd,'skin',chart)
def facial_z(x,y):
 a=shape(y)[0];exp=.89+.11*ss(1.49,1.58,y);return torso_point(y,float(np.arcsin(np.sign(x)*np.clip(abs(x/a),0,.999)**(1/exp))))[2]
def anatomical_ray(ring_xy,xc,yc,slant=0):
 # One fixed projected meridian per cut-boundary vertex. Every later ring sees
 # the same ray and is strictly inside its predecessor. In particular a lid or
 # nostril cannot fold back through its surrounding facial surface when sculpted.
 dx=ring_xy[:,0]-xc;dy=ring_xy[:,1]-yc-slant*dx;rr=np.hypot(dx,dy)
 return dx/rr,dy/rr,rr
def nest_radius(i,u,v,prior,rx,rt,rb=None,clipdisk=False):
 ry=rt if rb is None or v>=0 else rb
 if clipdisk:
  r=min(rx,ry/max(abs(v),1e-8))
 else:r=1./max(1e-8,np.hypot(u/rx,v/ry))
 r=min(r,prior[i]*.92);prior[i]=r
 return r
# Original nostril sill, lateral ala, columella edge and shaded internal mucosa.
for s in (1,-1):
 prev=boundary(holes['nostril',s]);rp=np.array([m.v[i] for i in prev]);ct=rp.mean(0)
 ang=np.arctan2((rp[:,1]-ct[1])/np.ptp(rp[:,1]),s*(rp[:,0]-ct[0])/np.ptp(rp[:,0]))
 xc=s*.0107;yc=1.6536;nx,ny,prev_rad=anatomical_ray(rp,xc,yc,.12*s)
 for j,(rx,ry,offset) in enumerate([(.0060,.0041,.00012),(.00515,.0030,.00050),(.00405,.00186,.00034),(.00328,.0015,-.00095),(.00247,.00113,-.0020),(.00145,.00074,-.00250)]):
  ring=[]
  for ri,t in enumerate(ang):
   u,v=nx[ri],ny[ri];rr=nest_radius(ri,u,v,prev_rad,rx,ry)
   x=xc+u*rr;y=yc+v*rr+.12*s*u*rr
   z=facial_z(x,y)+offset+.0007*max(0.,v)*(1 if j<3 else .22)+.00060*max(0,u)*(1 if j<2 else .26)
   color=mix(vec(SK),[.48,.29,.26,1],(0,.04,.16,.55,.72,.74)[j]);ring.append(m.vert((x,y,z),hd,color))
  m.bands(prev,ring,'skin','Alar'+str(s),j/7,(j+1)/7);prev=ring
 m.cap(prev,(xc,yc,facial_z(xc,yc)-.00252),hd,'skin','Alar'+str(s))
# Two sewn orbital apertures, eye lids and iris. Eye radius is human-scale and
# the white of an eye is an almond between the lids, not a featureless sphere.
for s in (1,-1):
 prev=boundary(holes['eye',s]);chart='Eye'+str(s)
 ori=np.asarray([m.v[i] for i in prev]);ctr=np.mean(ori,axis=0)
 th=np.arctan2((ori[:,1]-ctr[1])/np.ptp(ori[:,1]),(ori[:,0]-ctr[0])/np.ptp(ori[:,0]))
 xc=s*.0315;yc=1.6970;nx,ny,prev_rad=anatomical_ray(ori,xc,yc,.037*s)
 for j,(a,b,off,mat,col) in enumerate([(.0180,.0081,.0000,'skin',SK),(.0162,.00640,.00115,'skin',(.78,.61,.52,1)),(.0154,.00525,.0025,'skin',(.76,.55,.47,1)),(.01415,.0039,.00265,'skin',(.48,.36,.33,1)),(.01355,.00345,.0023,'eye',(.76,.72,.67,1)),(.0080,.00334,.0028,'eye',(.79,.76,.70,1)),(.0057,.00331,.0032,'eye',(.22,.23,.18,1)),(.0049,.00313,.00355,'eye',(.40,.37,.25,1)),(.00235,.00220,.0040,'eye',(.14,.14,.12,1))]):
  ring=[]
  for ri,angle in enumerate(th):
   co,si=nx[ri],ny[ri]
   if j>=6:
    lo={6:.00285,7:.00269,8:.00194}[j];hi={6:.00312,7:.00293,8:.00209}[j]
    rr=nest_radius(ri,co,si,prev_rad,a,hi,lo,True)
   else:rr=nest_radius(ri,co,si,prev_rad,a,b,b*.90)
   x=xc+co*rr;y=yc+(si+.037*s*co)*rr
   dz_eye=.0028-.0015*(x-xc)**2/.00013-.0018*(y-yc)**2/.00004-.0020*s*(x-xc)/.016
   eyez=facial_z(xc,yc)+dz_eye
   globe_mix=(.02,.16,.23,.41,.69,.94,1.,1.,1.)[j]
   z=(1-globe_mix)*(facial_z(x,y)+off)+globe_mix*(eyez+.00004*j)
   # Tear ducts sit medial and low; outer canthus angles very slightly upward.
   pigment=np.array(col)
   if j in (3,4,5):pigment=mix(pigment,[.62,.42,.39,1],.43*max(0,-s*co)**7)
   if j in (6,7):pigment=mix(pigment,[.28,.27,.20,1],.24*max(0,si)+.08*(.5+.5*np.cos(18*angle)))
   if j in (1,2) and si>0:pigment=mix(pigment,[.36,.27,.25,1.],.34*si)
   ring.append(m.vert((x,y,z),hd,pigment))
  m.bands(prev,ring,mat,chart,j/9,(j+1)/9);prev=ring
 m.cap(prev,(xc,yc,facial_z(xc,yc)+.00313),hd,'pupil',chart)

# Vermilion border and central contacting lip seam share the actual surrounding
# cheek surface. Each side narrows into a commissure instead of a printed stripe.
mouth=boundary(holes['mouth',0]);orig=np.array([m.v[i] for i in mouth]);c=orig.mean(0)
atheta=np.arctan2((orig[:,1]-c[1])/np.ptp(orig[:,1]),(orig[:,0]-c[0])/np.ptp(orig[:,0]));prev=mouth
for j,(hw,up,dn,off) in enumerate([(.0268,.0085,.0094,.0005),(.0252,.0060,.0073,.0012),(.0240,.0048,.0059,.0037),(.0233,.0022,.0027,.0034),(.0231,.00072,.00072,.0016)]):
 ring=[]
 for theta in atheta:
  co,si=np.cos(theta),np.sin(theta);x=hw*co;X=abs(x);cen=1.632-.0010*co*co+.0006*ga(X-.008,.005)
  if si>0:yy=up*(.76+.30*ga(X-.0075,.004)-.17*ga(x,.0032))*si
  else:yy=dn*si
  y=cen+yy
  # The lower lip runs shorter than the upper at the corners; the drops at
  # either side of the philtrum remain outside the upper vermilion.
  z=facial_z(x,y)+off*(1-co**4)
  col=(SK if j==0 else tuple(mix(vec(SK),vec([.64,.40,.34,1]),(.55 if j==1 else .82)*(1-.20*co**2))))
  if j==4:col=(.47,.30,.28,1.)
  ring.append(m.vert((x,y,z),blend(hd,single('Jaw'),float(.72*max(0.,-si))),col))
 m.bands(prev,ring,'skin','Lip',(j)/6,(j+1)/6);prev=ring
m.cap(prev,(0,1.6323,facial_z(0,1.6323)+.0001),hd,'skin','Lip')
# Orient each edge-consistent manifold, then compute angle-weighted normals from
# the welded geometry, not from GLTF UV/material seam splits.
def finish():
 out=HERE;out.mkdir(exist_ok=True,parents=True)
 V=np.array(m.v);F=np.array(m.f,dtype=int);E=collections.defaultdict(list)
 for ti,face in enumerate(F):
  for a,b in zip(face,np.roll(face,-1)):
   key=(min(a,b),max(a,b));E[key].append((ti,1 if a<b else -1))
 bad=[k for k,v in E.items() if len(v)!=2]
 if bad:raise ValueError(('non-manifold/open',len(bad),[(k,V[list(k)].round(3).tolist(),E[k]) for k in bad[:8]]))
 adj=collections.defaultdict(list)
 for pair in E.values():
  (a,wa),(b,wb)=pair;flip=1 if wa==wb else 0;adj[a].append((b,flip));adj[b].append((a,flip))
 marks=np.full(len(F),-1,dtype='i1');comps=[]
 for a in range(len(F)):
  if marks[a]>=0:continue
  marks[a]=0;q=[a];c=[]
  while q:
   t=q.pop();c.append(t)
   for n,flip in adj[t]:
    tar=marks[t]^flip
    if marks[n]==-1:marks[n]=tar;q.append(n)
    elif marks[n]!=tar:raise ValueError('not orientable')
  comps.append(np.array(c))
 for ids in comps:
  fi=F[ids].copy();w=marks[ids]>0;fi[w]=fi[w,::-1]
  volume=np.sum(np.einsum('ij,ij->i',V[fi[:,0]],np.cross(V[fi[:,1]],V[fi[:,2]])))/6
  if volume<0:marks[ids]^=1
 uv=np.asarray(m.uv,dtype='f8');flip=marks>0;F[flip]=F[flip,::-1];uv[flip]=uv[flip,::-1]
 used,I=np.unique(F,return_inverse=True);F=I.reshape(-1,3);V=V[used]
 color=np.asarray(m.col)[used];weights=[m.w[i] for i in used]
 e1=V[F[:,1]]-V[F[:,0]];e2=V[F[:,2]]-V[F[:,0]];ar=np.cross(e1,e2);areas=np.linalg.norm(ar,axis=1)
 if np.min(areas)<1.e-12:raise ValueError(('degenerate triangles',np.min(areas),np.argmin(areas)))
 normals=np.zeros_like(V);fn=ar/areas[:,None]
 for k in range(3):
  a=V[F[:,(k+1)%3]]-V[F[:,k]];b=V[F[:,(k+2)%3]]-V[F[:,k]]
  c=np.arctan2(np.linalg.norm(np.cross(a,b),axis=1),np.sum(a*b,axis=1))
  np.add.at(normals,F[:,k],c[:,None]*fn)
 normals/=np.maximum(np.linalg.norm(normals,axis=1)[:,None],1.e-10)
 chart_list=sorted(set(m.chart));chidx={str(v):i for i,v in enumerate(chart_list)};grid=int(np.ceil(len(chart_list)**.5))
 chart=np.asarray([chidx[t] for t in m.chart]);uv=(uv*.96+.02+np.stack([chart%grid,chart//grid],axis=1)[:,None,:])/grid
 from epidermis import original_atlas,portrait_uv
 atlas=original_atlas(out)
 uv[:,:,0]=.505+.491*uv[:,:,0];tc=V[F].mean(1);pc=(tc[:,1]>1.561)&(tc[:,2]>.049)&(np.abs(tc[:,0])<.075)
 if pc.any():
  a,b=portrait_uv(V[F[pc],0],V[F[pc],1]);uv[pc]=np.stack((a,b),axis=-1)
 # Semantically independent digits/soles for a future *measured* world adapter;
 # never transfer the old skin's hardcoded floor/ledge support table.
 names=list(joints);bi={n:i for i,n in enumerate(names)};weights4=np.zeros((len(V),4),'f4');ids4=np.zeros((len(V),4),'u1')
 for i,w in enumerate(weights):
  for j,(k,v) in enumerate(w.items()):ids4[i,j]=bi[k];weights4[i,j]=v
 jointpos=np.array([joints[n] for n in names])
 materials={'skin':('Origin / neutral matte skin',[1.,1.,1.,1.],.69),'shorts':('Origin / matte modest base shorts',[.092,.116,.135,1.],.94),'eye':('Origin / eye',[1.,1.,1.,1.],.34),'pupil':('Origin / pupil',[.016,.013,.012,1.],.31)}
 mats=list(materials)
 meta={'asset':{'version':'2.0','generator':'UNBOUND original anatomical surface authoring 1.0'},'scene':0,'scenes':[{'nodes':[0,1]}],'nodes':[],
       'meshes':[{'name':'Origin | continuous anatomical body','primitives':[]}],'skins':[],'materials':[],'buffers':[],'bufferViews':[],'accessors':[]}
 boneNode={n:i+2 for i,n in enumerate(names)};root_names=[n for n in names if not parents[n]]
 meta['nodes']=[{'name':'Origin display rig','children':[boneNode[n] for n in root_names]}, {'name':'Origin body','mesh':0,'skin':0}]
 for n in names:
  par=parents[n];p=joints[n]-(joints[par] if par else np.zeros(3));node={'name':n,'translation':p.tolist()}
  kids=[boneNode[k] for k in names if parents[k]==n]
  if kids:node['children']=kids
  meta['nodes'].append(node)
 bin=bytearray()
 def acc(a,typ,component,target=None,limit=False):
  while len(bin)%4:bin.append(0)
  a=np.ascontiguousarray(a);k=len(meta['bufferViews']);vw={'buffer':0,'byteOffset':len(bin),'byteLength':a.nbytes}
  if target:vw['target']=target
  meta['bufferViews'].append(vw);bin.extend(a.tobytes());v={'bufferView':k,'componentType':component,'count':len(a),'type':typ}
  if limit:v.update(min=a.min(axis=0).tolist(),max=a.max(axis=0).tolist())
  i=len(meta['accessors']);meta['accessors'].append(v);return i
 ibm=[]
 for p in jointpos:
  x=np.eye(4);x[:3,3]=-p;ibm.append(x.T.flatten())
 meta['skins'].append({'name':'Origin display / own bind centres','inverseBindMatrices':acc(np.array(ibm,'<f4'),'MAT4',5126),'joints':[boneNode[n] for n in names],'skeleton':boneNode[root_names[0]]})
 rawm=np.array(m.mat)
 for mi,(mat,components) in enumerate([('skin',['skin','shorts']),('eye',['eye','pupil'])]):
  name,base,rough=materials[mat];meta['materials'].append({'name':name,'pbrMetallicRoughness':{'baseColorFactor':base,'metallicFactor':0,'roughnessFactor':rough},'doubleSided':False})
  # Reuse source vertices except when the (position,UV) pair genuinely differs.
  take=np.flatnonzero(np.isin(rawm,components));face=F[take].ravel();uvs=uv[take].reshape(-1,2);smat=np.repeat(rawm[take],3)
  key=np.c_[face,np.round(uvs*1.e7).astype(int),np.repeat([mats.index(q) for q in rawm[take]],3)]
  _,first,inds=np.unique(key,axis=0,return_index=True,return_inverse=True);sidx=face[first];t=uvs[first]
  linear=color[sidx].copy();linear[:,:3]=np.power(linear[:,:3],2.2)
  for sub in components:linear[smat[first]==sub,:3]*=np.asarray(materials[sub][1])[:3]
  attrs={k:acc(v,ty,ct,34962,k=='POSITION') for k,v,ty,ct in [
       ('POSITION',V[sidx].astype('<f4'),'VEC3',5126),('NORMAL',normals[sidx].astype('<f4'),'VEC3',5126),
       ('TEXCOORD_0',t.astype('<f4'),'VEC2',5126),('JOINTS_0',ids4[sidx],'VEC4',5121),
       ('WEIGHTS_0',weights4[sidx].astype('<f4'),'VEC4',5126),('COLOR_0',linear.astype('<f4'),'VEC4',5126)]}
  meta['meshes'][0]['primitives'].append({'attributes':attrs,'indices':acc(inds.reshape(-1).astype('<u2' if len(first)<65536 else '<u4'),'SCALAR',5123 if len(first)<65536 else 5125,34963),'material':mi,'mode':4})
 while len(bin)%4:bin.append(0)
 av=len(meta['bufferViews']);meta['bufferViews'].append({'buffer':0,'byteOffset':len(bin),'byteLength':len(atlas)});bin.extend(atlas)
 meta['images']=[{'name':'Origin / pigment only','mimeType':'image/png','bufferView':av}];meta['textures']=[{'source':0}];meta['materials'][0]['pbrMetallicRoughness']['baseColorTexture']={'index':0}
 meta['buffers']=[{'byteLength':len(bin)}];js=json.dumps(meta,separators=(',',':'),ensure_ascii=True).encode();js+=b' '*(-len(js)%4);bin+=b'\0'*(-len(bin)%4)
 raw=struct.pack('<4sII',b'glTF',2,28+len(js)+len(bin))+struct.pack('<II',len(js),0x4e4f534a)+js+struct.pack('<II',len(bin),0x004e4942)+bin
 (out/'OriginHuman.glb').write_bytes(raw)
 qa=ROOT/'review/character-original-R4';qa.mkdir(exist_ok=True,parents=True)
 np.savez_compressed(qa/'origin-surface.npz',v=V,f=F,normal=normals,color=color,uv=uv,mi=np.asarray([mats.index(q) for q in m.mat]),joint=ids4,w=weights4,names=np.array(names),parents=np.array([bi[parents[n]] if parents[n] else -1 for n in names]),rest=jointpos)
 def ext(n,axis,side,count):
  relevant=np.sum((ids4==bi[n])*weights4,axis=1);idx=np.flatnonzero(relevant>.5)
  return V[idx[np.argsort(side*V[idx,axis])[-count:]]].round(6).tolist()
 contacts={}
 for label,s in [('Left',1),('Right',-1)]:
  contacts[label]={'fingertips_global_rest':{k:ext(label+k+'Distal',0,s,4) for k in ('Thumb','Index','Middle','Ring','Little')},
                   'sole_global_rest':ext(label+'Foot',1,-1,12),'toes_global_rest':ext(label+'Toes',1,-1,8)}
 (out/'contacts-display-rest.json').write_text(json.dumps(contacts,indent=2))
 metrics={'source':'original geometry, new topology, UV, bind and weights; input names/parent/rest anchors only',
  'primitive_draws':len(meta['meshes'][0]['primitives']),'joints':len(names),'weighted':int(len(set(ids4[weights4>.002]))),'vertices_welded':len(V),'triangles':len(F),'sewn_components':len(comps),
  'edge_valence_minmax':[min(map(len,E.values())),max(map(len,E.values()))],'max_weights':max(map(len,weights)),'max_weight_error':float(np.max(abs(weights4.sum(axis=1)-1))),
  'surface_area_m2':float(areas.sum()/2),'volume_m3':float(np.sum(np.einsum('ij,ij->i',V[F[:,0]],np.cross(V[F[:,1]],V[F[:,2]])))/6),
  'bounds_min_m':V.min(axis=0).round(5).tolist(),'bounds_max_m':V.max(axis=0).round(5).tolist(),'size_bytes':len(raw),'UV_charts':len(chart_list)}
 (out/'geometry-report.json').write_text(json.dumps(metrics,indent=2));print(json.dumps(metrics),flush=True)
if __name__=='__main__':
 from sculpt_refinement import add_toes,soften,anatomical_relaxed_shoulder
 for s in (1,-1):add_toes(m,s,unit,vec,ss,ga,blend,single,rotate_near,SK)
 soften(m);anatomical_relaxed_shoulder(m,joints,parents);finish()
