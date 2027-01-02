"""Compile original clipped OSM edges from installed T5 graph, not approximate lon/lat lines."""
from pathlib import Path
import collections,struct,json,gzip,sys,hashlib,math
from PIL import Image,ImageDraw
import numpy as np
O=Path(__file__).resolve().parent;ROOT=O.parents[1];S=ROOT/'godot/game/world/tomsk';OUT=O/'module';OUT.mkdir(exist_ok=True)
sys.path.insert(0,str(ROOT/'build/tomsk_t4_prep'));import pipeline as p
W,D=p.W,p.D; iw,ih=2304,2475
def xy(v):return (round((v[0]/W+.5)*(iw-1)),round((v[1]/D+.5)*(ih-1)))
def ll(g):return [xy(x) for x in g]
def gj(f):return json.load(gzip.open(f,'rt',encoding='utf8'))
cells=[[] for _ in range(1720)];names=[''];ni={'':0};by_name={};hist=collections.Counter(); examples={};rows=[]
def idx(s):
 if s not in ni:ni[s]=len(names);names.append(s)
 return ni[s]
G=S/'TomskRoadGraph.t5g'
with G.open('rb') as f:
 h=struct.unpack('<4s7I',f.read(32)); table=[struct.unpack('<Q4I',f.read(24)) for i in range(h[4])]
 for off,size,*_ in table:
  if not size:continue
  f.seek(off);a=json.loads(gzip.decompress(f.read(size)))
  for e in a['edge_records']:
   c=e['classification'];k=c['highway'];t=a['source_way_tags'][str(e['way_id'])];pts=e['geometry_xz']
   if len(pts)<2 or c['kind']=='inactive' or k in ('proposed','construction'):continue
   name=t.get('name:ru') or t.get('name') or '';nid=idx(name); eid=e['id']
   rank=(4 if k in ('motorway','trunk','primary','motorway_link','trunk_link','primary_link') else 3 if k in ('secondary','tertiary','secondary_link','tertiary_link') else 2 if k in ('residential','unclassified','living_street','road') else 1 if c['kind']=='motor' else 0)
   hist[rank]+=1; rows.append((rank,pts));prof=e.get('profile') or []; ys=[];pj=0
   for x,z in pts:
    while pj+1<len(prof) and (prof[pj+1][0]-x)**2+(prof[pj+1][1]-z)**2 <= (prof[pj][0]-x)**2+(prof[pj][1]-z)**2:pj+=1
    item=prof[pj] if prof else []
    y=next((float(v) for v in (item[3:4]+item[2:3]) if isinstance(v,(int,float))),-3276.8);ys.append(max(-32768,min(32767,round(y*10))))
   buf=struct.pack('<IHBH',eid,nid,rank,len(pts))+b''.join(struct.pack('<ffh',x,z,y) for (x,z),y in zip(pts,ys))
   tiles=set()
   for q,r in zip(pts,pts[1:]):
    lo=p.cell(min(q[0],r[0]),min(q[1],r[1]));hi=p.cell(max(q[0],r[0]),max(q[1],r[1]))
    for j in range(lo[1],hi[1]+1):tiles.update(j*40+i for i in range(lo[0],hi[0]+1))
   for n in tiles:cells[n].append(buf)
   if nid:
    x,z=pts[len(pts)//2];score=(rank,float(e['length_m']));candidate=(score,round(x,2),round(z,2),rank,nid); key=(nid,math.floor(x/1300),math.floor(z/1300))
    if key not in by_name or score>by_name[key][0]:by_name[key]=candidate
    if score>examples.get(name,((-1,0),))[0]:examples[name]=(score,pts[len(pts)//2],eid)
print('graph read',len(rows),len(names),flush=True)
label_rows=sorted(by_name.values(),reverse=True)
meta=json.dumps({'names':names,'labels':[[r[1],r[2],r[3],r[4]] for r in label_rows if r[3]>=2]},ensure_ascii=False,separators=(',',':')).encode()
with (OUT/'Streets.t21').open('wb') as f:
 f.write(b'T21M'+struct.pack('<II',1,len(meta))+meta);off=f.tell()+4*(len(cells)+1);offsets=[];chunks=[]
 for rows0 in cells:
  offsets.append(off);chunk=struct.pack('<H',len(rows0))+b''.join(rows0);chunks.append(chunk);off+=len(chunk)
 offsets.append(off);f.write(struct.pack('<%dI'%len(offsets),*offsets));f.writelines(chunks)
m=np.asarray(Image.open(S/'TomskT7CityLandcover.png').resize((iw,ih),Image.Resampling.NEAREST));a=np.full((ih,iw,3),[48,47,44],dtype=np.uint8)
for j,col in enumerate(((47,65,56),(45,64,53),(58,67,53))):a[m[:,:,j]>0]=col
im=Image.fromarray(a);pen=ImageDraw.Draw(im);water=json.loads((ROOT/'docs/tomsk-t3-water.osm.json').read_text('utf8'))
for el in water['elements']:
 t=el.get('tags',{})
 if el['type']=='node' or not(t.get('natural')=='water' or 'water' in t or t.get('waterway')=='riverbank' or t.get('landuse')=='reservoir'): continue
 for poly in p.polylist(p.source_geom(el,collections.Counter())):
  pen.polygon(ll(poly.exterior.coords),fill='#293e48')
  for ring in poly.interiors:pen.polygon(ll(ring.coords),fill='#302f2c')
mask=Image.new('L',(iw,ih));ImageDraw.Draw(mask).polygon(ll(p.bound.exterior.coords),fill=255)
for rows0 in gj(ROOT/'docs/tomsk-t6/buildings-t6-integrated.odbl.json.gz')['tiles'].values():
 for r in rows0:
  for slab in r[-1]:
   rings=slab[2];pen.polygon(ll(rings[0]),fill='#534f49')
   for ring in rings[1:]:pen.polygon(ll(ring),fill='#302f2c')
im=Image.composite(im,Image.new('RGB',(iw,ih),'#202120'),mask);pen=ImageDraw.Draw(im);pen.line(ll(p.bound.exterior.coords),fill='#74736a',width=2)
im.save(OUT/'Ground.png',optimize=True);im.resize((1152,1238),Image.Resampling.LANCZOS).save(OUT/'GroundMobile.png',optimize=True)
for rank,pts in sorted(rows,key=lambda a:a[0]):
 if rank>0:pen.line(ll(pts),fill=['','#625f56','#8a8172','#b6a48e','#e1b382'][rank],width=1 if rank<3 else 2)
im.save(OUT/'Overview.png',optimize=True);im.resize((1152,1238),Image.Resampling.LANCZOS).save(OUT/'OverviewMobile.png',optimize=True)
sample={n:v for n,v in examples.items() if n in ('проспект Ленина','улица Нахимова','Иркутский тракт','улица Карла Маркса','проспект Фрунзе','Комсомольский проспект')}
(O/'data-qa.json').write_text(json.dumps({'graph_sha256':hashlib.sha256(G.read_bytes()).hexdigest(),'input_graph_edges':h[5],'rendered_edges':len(rows),'unique_named':len(names)-1,'occupied_tiles':sum(bool(x) for x in cells),'classes':hist,'samples':sample,'cell_max_edges':max(map(len,cells)),'size':{f.name:f.stat().st_size for f in OUT.iterdir() if f.suffix in ('.png','.t21')},'bounds':[W,D]},ensure_ascii=False,indent=2),'utf8');print('done',len(sample),flush=True)

