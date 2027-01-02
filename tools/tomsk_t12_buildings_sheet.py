from PIL import Image,ImageDraw,ImageFont,ImageOps
from pathlib import Path
D=Path(__file__).resolve().parents[1]/'docs/tomsk-t12-buildings'
items=[('w118791748','Жилой дом','10 этажей указаны в OSM.'),('w110910046','Деревянный дом','Дерево указано в OSM.'),('w174246219','Промышленное здание','Назначение указано в OSM.')]
im=Image.new('RGB',(1536,513),'#172021');d=ImageDraw.Draw(im)
w=Path('C:/Windows/Fonts')
def font(s,b=False):return ImageFont.truetype(str(w/('segoeuib.ttf' if b else 'segoeui.ttf')),s)
d.text((24,14),'Томск  /  фасады зданий',font=font(31,True),fill='#faf6eb')
d.text((24,59),'Три исходных здания города • диагностический рендер Godot 4.8 • без окружения',font=font(18),fill='#c0d0d0')
for i,(sid,name,note) in enumerate(items):
 x=24+i*500
 pic=Image.open(D/('qa-building-'+sid+'.png')).convert('RGB')
 tile=ImageOps.fit(pic,(488,298),method=Image.Resampling.LANCZOS)
 im.paste(tile,(x,101))
 d.text((x,407),name,font=font(22,True),fill='#f5f2e7')
 d.text((x,439),note,font=font(17),fill='#c0d0d0')
d.text((24,478),'Контуры сохранены. Отделка и расположение отдельных окон иллюстративны, а не восстановлены по фотографиям.',font=font(16),fill='#a8b8b8')
im.save(D/'T12-materials-contact.jpg',quality=91,optimize=True)
