"""Read-only pack map, two scales. No GIS extrapolation or new line generation."""
import tomsk_t23_walk_framework as t
from tomsk_t23_walk_framework import w,S,np,OUT,js,box
import gzip
from PIL import Image,ImageDraw,ImageFont
d=js(OUT/'TomskT23Walk.index.json');raw=(OUT/'TomskT23Walk.pack').read_bytes()
chunks=[__import__('json').loads(gzip.decompress(raw[o:o+n])) for o,n,*_ in d['sectors'].values()]
rows=[r for c in chunks for r in c['edges']];props=[r for c in chunks for r in c['proposals']];surf=w.Surfaces(use_t5_bridge=True)
PALETTE={'conditional_shared_local':'#abb9c5','review':'#c3978c','review_vertical':'#d48a63','supported_walk':'#278467','supported_crossing':'#2856a3','supported_sidewalk':'#214eaa'}
def render(name,bounds,wide,high,zoom=False):
    x0,z0,x1,z1=bounds;scale=min((wide-100)/(x1-x0),(high-230)/(z1-z0));xpad=max(40,(wide-(x1-x0)*scale)/2)
    def at(p):return (xpad+(p[0]-x0)*scale,70+(p[1]-z0)*scale)
    im=Image.new('RGB',(wide,high),'#f4f3ef');g=ImageDraw.Draw(im);focus=box(x0,z0,x1,z1)
    for poly in t.flattened(surf.city.intersection(focus),'Polygon'):
        g.polygon([at(q) for q in poly.exterior.coords],fill='#dce2db',outline='#80938a')
        for q in poly.interiors:g.polygon([at(p) for p in q.coords],fill='#f4f3ef')
    for s,col in PALETTE.items():
        for r in rows:
            if r['state']!=s:continue
            co=[(p[0],p[2]) for p in r['coords']]
            if zoom:
                # Clip actual lines, no connecting absent segments.
                if max(q[0] for q in co)<x0 or min(q[0] for q in co)>x1 or max(q[1] for q in co)<z0 or min(q[1] for q in co)>z1:continue
                ln=t.LineString(co);ll=t.flattened(ln.intersection(focus),'LineString')
            else:ll=[t.LineString(co)]
            for ln in ll:g.line([at(q) for q in ln.coords],fill=col,width=2 if zoom or s in ('supported_crossing','supported_sidewalk','review_vertical') else 1)
    for p in props:
        x,z=p['coords'][0][0],p['coords'][0][2]
        if x0<=x<=x1 and z0<=z<=z1:
            a,b=at((x,z));g.ellipse((a-2,b-2,a+2,b+2),fill='#d88e37')
    big=ImageFont.truetype('arial.ttf',30);small=ImageFont.truetype('arial.ttf',20)
    g.text((50,17),'T23   Томск / '+('центр · детализация' if zoom else 'пешеходный каркас'),font=big,fill='#263c42')
    g.text((wide-96,14),'С ↑',font=small,fill='#263c42')
    labels=[('Источник + выборка опоры','#278467'),('Переход / выделенный тротуар','#2856a3'),('Условно по локальной дороге','#abb9c5'),('Требуется проверка / лестницы','#c3978c'),('Предложение разрыва (не проход)','#d88e37')]
    for j,(label,col) in enumerate(labels):
        x=60+(j%2)*(wide//2);y=high-115+(j//2)*32;g.line((x,y+10,x+30,y+10),fill=col,width=5);g.text((x+38,y),label,font=small,fill='#263c42')
    bar=500 if zoom else 2000;x=wide-240;y=high-157
    g.line((x,y,x+bar*scale,y),fill='#263c42',width=3);g.line((x,y-4,x,y+4),fill='#263c42',width=2);g.line((x+bar*scale,y-4,x+bar*scale,y+4),fill='#263c42',width=2)
    g.text((x,y-28),f'{bar} м',font=small,fill='#263c42')
    im.save(OUT/name)
render('walk-coverage.png',(-9913.5687275,-10646.9655605,9913.5687275,10646.9655605),1800,1900)
render('walk-central-detail.png',(-4200,-3000,1000,2200),1480,1480,True)

