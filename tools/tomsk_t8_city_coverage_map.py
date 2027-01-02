"""Overview map of T8 city foundation from frozen source; a QA diagram, not a game screenshot."""
from pathlib import Path
import gzip,json,sys
import numpy as np
import tomsk_t7_world_patch as w
import shapely as S
from PIL import Image,ImageDraw,ImageFont
sys.path.insert(0,str(w.ROOT/'build/tomsk_t4_prep'));import pipeline as p
O=w.ROOT/'docs/tomsk-t8-city-foundation'; W,H=1800,1933
mask=Image.open(O/'TomskT7CityLandcover.png').resize((W,H),Image.Resampling.NEAREST); m=np.asarray(mask);a=np.zeros((H,W,3),np.uint8);a[:]=[211,214,209]
for j,col in enumerate(((156,185,126),(94,140,111),(102,174,122))):a[m[:,:,j]>0]=col
sm=np.asarray(Image.open(O/'TomskT8CitySurfaces.png').resize((W,H),Image.Resampling.NEAREST));a[np.any(sm>0,axis=2)]=[183,166,141]
im=Image.fromarray(a);d=ImageDraw.Draw(im)
def xy(q):return (float((q[0]/p.W+.5)*W),float((q[1]/p.D+.5)*H))
def line(q,fill,width=1):
 if len(q)>1:d.line([xy(x) for x in q],fill=fill,width=width)
# The background is explicitly clipped by the actual game city contour.
water=json.load(open(w.ROOT/'docs/tomsk-t3-water.osm.json',encoding='utf8'));import collections
for e in water['elements']:
 t=e.get('tags',{});
 if e['type']=='node' or not(t.get('natural')=='water' or 'water' in t or t.get('waterway')=='riverbank' or t.get('landuse')=='reservoir'):continue
 g=p.source_geom(e,collections.Counter())
 for poly in p.polylist(g):
  d.polygon([xy(x) for x in poly.exterior.coords],fill=(116,174,199))
  for ring in poly.interiors:d.polygon([xy(x) for x in ring.coords],fill=(211,214,209))
road=json.load(gzip.open(w.ROOT/'build/tomsk_t5_prep/graph/edges.json.gz','rt',encoding='utf8'))
for e in road:
 if e['classification']['kind']=='motor':line(e['geometry_xz'],(104,109,117))
for e in road:
 if e['classification']['kind']=='walk':line(e['geometry_xz'],(193,150,78))
b=json.load(gzip.open(w.ROOT/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz','rt',encoding='utf8'))
for rows in b['tiles'].values():
 for r in rows:
  for slab in r[-1]:
   rings=slab[2];d.polygon([xy(x) for x in rings[0]],fill=(79,84,86))
   for ring in rings[1:]:d.polygon([xy(x) for x in ring],fill=(211,214,209))
line(list(p.bound.exterior.coords), (20,66,79),3)
# Mapped furniture is not rendered as geometry in game; show its locations only here.
reg=json.load(gzip.open(O/'TomskT8ModelAnchors.json.gz','rt',encoding='utf8'))
for rows in reg['sectors'].values():
 for r in rows:
  if r['confidence']=='procedural_candidate':continue
  q=xy(r['xz']); d.ellipse((q[0]-1.2,q[1]-1.2,q[0]+1.2,q[1]+1.2),fill=(150,54,102))
fontpath=Path('C:/Windows/Fonts/arial.ttf');font=ImageFont.truetype(str(fontpath),27);title=ImageFont.truetype(str(fontpath),38)
canvas=Image.new('RGB',(W,H+160),(248,248,244));canvas.paste(im,(0,0));d=ImageDraw.Draw(canvas);d.text((20,H+8),'TOMSK 1:1 • CITY FOUNDATION T8',fill=(24,44,55),font=title)
for i,(c,t) in enumerate([((79,84,86),'Buildings'),((104,109,117),'Roads'),((193,150,78),'Footways'),((94,140,111),'Green areas'),((183,166,141),'Parking/plazas'),((150,54,102),'Model anchors')]):
 x=25+i*294;d.rectangle((x,H+69,x+30,H+99),fill=c);d.text((x+38,H+66),t,font=font,fill=(44,51,55))
d.text((22,H+120),'Source: OpenStreetMap contributors (ODbL). Coverage diagram, not a game screenshot.',font=font,fill=(60,69,73))
canvas.save(O/'T8-city-coverage.png',optimize=True)
print('saved T8-city-coverage.png')

