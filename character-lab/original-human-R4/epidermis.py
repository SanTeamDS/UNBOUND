"""Original procedural pigment, not projected photography or sculpted-on clothes.
Face coordinates use the actual authored +Y/+Z human model. Sparse pores, brows,
follicles and mild site-dependent coloration only; no fake cast shadows."""
from pathlib import Path
import numpy as np
from PIL import Image,ImageDraw,ImageFilter
from io import BytesIO
def portrait_uv(x,y):
 return .012+.48*(x+.090)/.180,.028+.94*(1.824-y)/.28
def original_atlas(out):
 N=1024;Y,X=np.mgrid[0:N,0:N//2];u=(X+.5)/N;v=(Y+.5)/N
 x=(u-.012)*.180/.48-.09;y=1.824-(v-.028)*.28/.94;ax=abs(x)
 rng=np.random.default_rng(74661);color=np.full((N,N//2,3),255.,dtype='f4')
 def ga(x,s):return np.exp(-.5*(x/s)**2)
 def tint(target,a):
  nonlocal color
  color=color*(1-a[...,None])+np.asarray(target)*a[...,None]
 cheek=ga(ax-.047,.020)*ga(y-1.668,.017)
 tint([253,216,206],.18*cheek);tint([248,221,210],.14*ga(x,.015)*ga(y-1.658,.014))
 # Very mild, semantically confined pigment. Shape can still be judged without map.
 freckle=np.maximum(0,(rng.random((N,N//2))-.977)/.023)*(.11*cheek+.07*ga(x,.019)*ga(y-1.673,.014))
 tint([160,123,110],freckle)
 for s in (-1,1):
  t=(s*x-.0115)/.041;ty=np.clip(t,0,1)
  path=1.710+.0045*np.sin(np.pi*ty)+.00085*(1-ty)-.0018*ty**3
  thickness=.0032*(.64+.50*np.sin(np.pi*ty))*(1-.64*ty**4)
  browhat=np.maximum(0,1-((y-path)/thickness)**2)**1.5
  ends=np.minimum(np.clip((t+.03)*10,0,1),np.clip((1.04-t)*8,0,1))
  tint([125,106,94],.35*browhat*ends)
 solid=Image.new('RGB',(N,N),'white');solid.paste(Image.fromarray(np.uint8(color.clip(0,255))),(0,0))
 hair=Image.new('RGBA',(N*2,N*2));pen=ImageDraw.Draw(hair)
 def xy(x,y):u,v=portrait_uv(x,y);return (round(2*N*u),round(2*N*v))
 for s in (-1,1):
  for i in range(158):
   t=rng.uniform(0,1);cx=.0115+.041*t
   cy=1.710+.0045*np.sin(np.pi*t)+.00085*(1-t)-.0018*t**3
   th=.0032*(.64+.50*np.sin(np.pi*t))*(1-.64*t**4)
   dx=(.00065+.0023*t)*rng.uniform(.68,1.1);dy=(.0011+.0018*(1-t))*rng.uniform(.7,1.28)
   y0=cy+th*rng.uniform(-.90,.26);x0=s*(cx+rng.normal(0,.00045));lum=int(rng.uniform(60,125))
   pen.line([xy(x0,y0),xy(x0+s*dx*.4,y0+dy*.70),xy(x0+s*dx,y0+dy)],fill=(lum+9,lum,lum-12,int(rng.uniform(50,130))),width=int(rng.choice([1,1,1,2])))
  for i in range(4600):
   x0=s*rng.uniform(.005,.072);y0=rng.uniform(1.574,1.651)
   line=1.596+.53*abs(x0);strength=np.clip((line-y0)/.018,0,1)*np.clip((y0-1.572)/.010,0,1)
   if strength<.03:continue
   pen.line([xy(x0,y0),xy(x0+s*.00012,y0-.0005*rng.uniform(.4,1.2))],fill=(139,128,119,int(strength*rng.uniform(11,38))),width=1)
 hair=hair.resize((N,N),Image.Resampling.LANCZOS);solid=Image.alpha_composite(solid.convert('RGBA'),hair).convert('RGB')
 bio=BytesIO();solid.save(bio,format='PNG',optimize=True);raw=bio.getvalue();(out/'original-skin-pigment.png').write_bytes(raw);return raw

