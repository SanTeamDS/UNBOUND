from pathlib import Path
import json,gzip,sys,collections,math
from PIL import Image,ImageDraw,ImageFont
import numpy as np
import tomsk_t7_world_patch as w
import tomsk_t7_road_profiles as p
import shapely as S
from shapely.geometry import Polygon
sys.path.insert(0,str(w.ROOT/'build/tomsk_t4_prep'));import pipeline
O=w.ROOT/'build/tomsk_t7_greenery_next';URB=w.ROOT/'build/tomsk_t7_urban'
r=json.loads((O/'greenery-report.json').read_text('utf8'));db=json.load(gzip.open(URB/'urban-osm.json.gz','rt',encoding='utf8'));e,rt,_,bt=p.read_sources()
areas=[]
for x in db['elements']:
 if x['type']=='node':continue
 k=x.get('tags',{});c='wood' if k.get('natural')=='wood' else 'scrub' if k.get('natural')=='scrub' else 'park' if k.get('leisure')=='park' else None
 if c:
  g=pipeline.source_geom(x,collections.Counter())
  if g is not None and not g.is_empty:areas.append((c,g))
s=w.Surfaces(use_t5_bridge=True)
# intersection of view region with road/building/polygon source; each is top-down offline layout.
views=[(1014,(-2960,2180,-2650,2430),(-2821,2290),(100,70,-70)),(1016,(-1775,2150,-1470,2350),(-1646,2247),(65,40,-65)),(974,(-2940,1300,-2630,1620),(-2800,1458),(70,35,-55))]
font=ImageFont.truetype('C:/Windows/Fonts/arial.ttf',18)
big=ImageFont.truetype('C:/Windows/Fonts/arial.ttf',24)
im=Image.new('RGB',(1400,625),(22,28,33));d=ImageDraw.Draw(im)
d.text((20,8),'OFFLINE SITE PLAN — procedural plants, not mapped tree positions',font=big,fill='white')
for j,(sec,b,target,offset) in enumerate(views):
 x0,z0,x1,z1=b;W=440;H=500;c0=15+j*465;c1=64
 sx=W/(x1-x0);sz=H/(z1-z0);sc=min(sx,sz)
 def xy(q):return (c0+(q[0]-x0)*sc,c1+(q[1]-z0)*sc)
 bound=S.box(*b)
 def fill(g,color,outline=None):
  if g.is_empty:return
  if g.geom_type=='Polygon':
   d.polygon([xy(q) for q in g.exterior.coords],fill=color,outline=outline)
   for ring in g.interiors:d.polygon([xy(q) for q in ring.coords],fill=(52,61,65))
  elif hasattr(g,'geoms'):
   for x in g.geoms:fill(x,color,outline)
 d.rectangle([xy([x0,z0]),xy([x1,z1])],fill=(52,61,65))
 for kind,g in areas:
  if g.intersects(bound):fill(g.intersection(bound),{'wood':(47,91,57),'scrub':(88,97,46),'park':(77,106,65)}[kind])
 for k in rt.query(bound,predicate='intersects'):fill(rt.geometries[k].intersection(bound),(111,114,116))
 for k in bt.query(bound,predicate='intersects'):fill(bt.geometries[k].intersection(bound),(183,176,160))
 for a in r['records']:
  if not(bound.contains(S.Point(a['xz']))):continue
  x,y=xy(a['xz']);rr=a['radius']*sc;d.ellipse((x-rr,y-rr,x+rr,y+rr),fill=(43,180,92) if a['type']=='tree' else (42,133,117),outline=(175,242,179) if a['mobile'] else None)
 camera=[target[0]+offset[0],target[1]+offset[2]]
 d.line([xy(camera),xy(target)],fill=(250,145,35),width=2);tx,ty=xy(target);cx,cy=xy(camera);d.ellipse((tx-5,ty-5,tx+5,ty+5),fill='#f19a23');d.rectangle((cx-5,cy-5,cx+5,cy+5),fill='#f19a23')
 d.text((c0,c1-24),f'Sector {sec} | orange: camera → target',font=font,fill='white')
 ground_y=s.sample(np.array([target,camera]))['solid_y'];print(sec,target,offset,'ground target,cam',ground_y)
 # Count plants within a 60-degree plan-view horizontal cone, baseline source.
 t=np.asarray(target,dtype=float);cam=np.asarray(camera,dtype=float);v=t-cam;v/=np.linalg.norm(v)
 n=0
 for a in r['records']:
  q=np.asarray(a['xz'])-cam;dist=np.linalg.norm(q)
  if dist>1 and dist<300 and np.dot(v,q/dist)>math.cos(math.radians(35)):n+=1
 print('within 35 deg / 300m:',n)
d.text((20,594),'Green: woodland/park extents   Light green: procedural broadleaf   Teal: conifers   Outline: mobile subset   Beige: source buildings',font=font,fill='white')
im.save(O/'greenery-offline-site-plan.jpg',quality=92)

