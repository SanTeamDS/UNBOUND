from PIL import Image,ImageDraw,ImageFont,ImageOps
from pathlib import Path
D=Path(__file__).resolve().parents[1]/'docs/tomsk-t14-buildings'
items=[('qa-building-w118791748.png','Панельный фасад','Жилой тип; 10 этажей в OSM.'),('qa-building-w110910046.png','Деревянная отделка','Материал wood, 1 этаж в OSM.'),('qa-building-w174246219.png','Промышленная отделка','Industrial — тег объекта в OSM.')]
im=Image.new('RGB',(1536,513),'#172021');d=ImageDraw.Draw(im);w=Path('C:/Windows/Fonts')
def font(s,b=False):return ImageFont.truetype(str(w/('segoeuib.ttf' if b else 'segoeui.ttf')),s)
d.text((24,14),'Томск T14  /  архитектурные материалы',font=font(31,True),fill='#faf6eb')
d.text((24,59),'Игровые фасады • три исходных здания города • изолированный рендер Godot 4.8',font=font(17),fill='#c0d0d0')
for i,(fp,name,note) in enumerate(items):
 x=24+i*500;pic=Image.open(D/fp).convert('RGB');tile=ImageOps.fit(pic,(488,298),method=Image.Resampling.LANCZOS)
 im.paste(tile,(x,101));d.text((x,407),name,font=font(22,True),fill='#f5f2e7');d.text((x,439),note,font=font(17),fill='#c0d0d0')
d.text((24,478),'Входы, рельеф балконов и рисунок отдельных окон декоративные. Геометрия и коллизии сохранены.',font=font(16),fill='#a8b8b8')
im.save(D/'T14-live-materials.jpg',quality=91,optimize=True)
items=[('qa-roof-candidate-w109091903.png','Тег hipped, roof:height=3'),('qa-roof-candidate-w1016236011.png','Тег gabled, roof:height=1.5')]
im=Image.new('RGB',(1120,465),'#332821');d=ImageDraw.Draw(im)
d.text((22,12),'Крыши  /  кандидаты для диагностики',font=font(28,True),fill='#faf6eb')
d.text((22,54),'НЕ ВКЛЮЧЕНЫ В ИГРОВУЮ ГЕОМЕТРИЮ ИЛИ КОЛЛИЗИЮ',font=font(17,True),fill='#f0c6a5')
for i,(fp,label) in enumerate(items):
 x=22+i*550;tile=ImageOps.fit(Image.open(D/fp).convert('RGB'),(526,315),method=Image.Resampling.LANCZOS)
 im.paste(tile,(x,91));d.text((x,416),label,font=font(20,True),fill='#faf6eb')
im.save(D/'T14-preview-roofs-not-live.jpg',quality=91,optimize=True)
