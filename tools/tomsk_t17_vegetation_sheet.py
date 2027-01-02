from PIL import Image,ImageDraw,ImageFont,ImageOps
from pathlib import Path
D=Path(__file__).resolve().parents[1]/'docs/tomsk-t17-vegetation'
w=Path('C:/Windows/Fonts')
def font(s,b=False):return ImageFont.truetype(str(w/('segoeuib.ttf' if b else 'segoeui.ttf')),s)
im=Image.new('RGB',(1280,820),'#172021');d=ImageDraw.Draw(im)
d.text((20,14),'Томск T17  /  реальные игровые кадры до и после',font=font(29,True),fill='#faf6eb')
d.text((20,56),'Сохранены камера, позиции, освещение и существующее окружение; новые только модели растительности.',font=font(16),fill='#c0d0d0')
for j,(key,label) in enumerate([('park_mixed','Городское озеленение'),('pine_path','Хвойная зона')]):
 y=102+j*351
 for i,(mode,title) in enumerate([('before','T16 — до'),('after','T17 v2 — после')]):
  x=20+i*630
  d.text((x,y-22),f'{label}  /  {title}',font=font(15,True),fill='#f5f2e7')
  pic=Image.open(D/('ab-v2-'+mode+'_'+key+'.png')).convert('RGB')
  im.paste(ImageOps.contain(pic,(620,328),method=Image.Resampling.LANCZOS),(x,y))
d.text((20,793),'Кадры Godot 4.8 / RTX 4060 Laptop GPU. Позиции не изменены; деревья, кусты и трава визуальные, без коллизий.',font=font(14),fill='#b5c5c5')
im.save(D/'T17-v2-before-after.jpg',quality=92,optimize=True)
