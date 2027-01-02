"""Produce a labeled, evidence-only QA plate, not a purported in-game screenshot."""
from pathlib import Path
from PIL import Image,ImageDraw,ImageFont
import json,gzip,collections,numpy as np

import tomsk_t10_yards as y
from shapely.geometry import Polygon,box
O=y.O;T8=y.T8;R=y.R
FONT=Path(r'C:\Windows\Fonts')
def font(s,b=False):return ImageFont.truetype(str(FONT/('segoeuib.ttf' if b else 'segoeui.ttf')),s)
def main():
 H,W=650,1200;im=Image.new('RGB',(W,H),'#e9e9df');draw=ImageDraw.Draw(im);extra=y.loadgz(O/'yard-evidence.odbl.json.gz');meta=json.loads((O/'TomskT10Yards.index.json').read_text('utf8'));raw=(O/'TomskT10Yards.pack').read_bytes()
 polys=collections.defaultdict(list)
 for v in meta['cells'].values():
  for m,d in v.items():
   o,n,*_=d;t=np.frombuffer(gzip.decompress(raw[o:o+n]),dtype='<f4').reshape(-1,3,3);polys[m].extend(y.S.polygons(t[:,:,[0,2]]))
 lots={y.key(e):y.p.source_geom(e,collections.Counter()) for e in y.loadgz(T8/'city-surface-source.osm.json.gz')['elements'] if e.get('tags',{}).get('amenity')=='parking' and e['type']!='node'}
 edges,rt,ids,bt=y.roads.read_sources()
 draw.text((34,20),'ТОМСК  /  ДВОРЫ И ПАРКОВКИ',font=font(30,True),fill='#243942')
 draw.text((35,66),'Геометрия игрового слоя сверху (не скриншот движка). Слева — привязка рядов к реальным проездам.',font=font(17),fill='#4c6066')
 panels=[(-299.17,-2412.69,133,'Пустая парковка','Белые линии — вариант расстановки, не полевые замеры.'),(-1437.34,-910.24,110,'Площадка проезда','Голубой — подтверждённый асфальт вне дороги и зданий.')]
 for i,(cx,cz,span,title,note) in enumerate(panels):
  xoff=32+i*587;top=110;ww,hh=550,402;scale=ww/span;west=cx-span*.5;north=cz-hh/(2*scale);g=box(west,north,west+ww/scale,north+hh/scale)
  panel=Image.new('RGB',(ww,hh),'#c4c6b5');d=ImageDraw.Draw(panel)
  def render(poly,col):
   geom=poly.intersection(g)
   for sh in y.p.polylist(geom):
    if sh.area<.0005:continue
    xy=lambda c:[((a-west)*scale,(b-north)*scale) for a,b in c]
    if not len(sh.interiors):d.polygon(xy(sh.exterior.coords),fill=col);continue
    mask=Image.new('L',(ww,hh));md=ImageDraw.Draw(mask);md.polygon(xy(sh.exterior.coords),fill=255)
    for h in sh.interiors:md.polygon(xy(h.coords),fill=0)
    panel.paste(col,(0,0,ww,hh),mask)
  for q in lots.values():
   if q is not None and q.intersects(g):render(q,'#949991')
  for ix in rt.query(g,predicate='intersects'):render(rt.geometries[ix],'#777f7b')
  for ix in bt.query(g,predicate='intersects'):render(bt.geometries[ix],'#5f6b6b')
  for m,col in [('lot_asphalt','#7f8988'),('lot_pavers','#baa98b'),('lot_paved','#949991'),('lot_concrete','#aca595'),('pavers','#c2ac82'),('rubber','#c89584'),('asphalt','#5c93ad'),('chalk','#fff7db')]:
   for poly in polys[m]:
    if poly.intersects(g):render(poly,col)
  d.rectangle((15,hh-30,15+20*scale,hh-26),fill='#233236');d.text((16,hh-53),'20 м',font=font(15,True),fill='#25383c',stroke_width=1,stroke_fill='#e4e6d9')
  im.paste(panel,(xoff,top));draw.text((xoff,top+hh+11),title,font=font(22,True),fill='#223337');draw.text((xoff,top+hh+48),note,font=font(15),fill='#40595e')
 draw.text((34,H-43),'Данные © OpenStreetMap contributors (ODbL)   ·   Томск / T10   ·   Без машин, спавна и дополнительной физики.',font=font(15),fill='#40595e')
 im.save(O/'yard-layout-preview.png',optimize=True)
if __name__=='__main__':main()

