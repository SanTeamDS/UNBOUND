from pathlib import Path
from PIL import Image,ImageDraw,ImageFont
R=Path.cwd();s=R/'build/tomsk_t7_pedestrian'
font=ImageFont.truetype('C:/Windows/Fonts/arial.ttf',28)
small=ImageFont.truetype('C:/Windows/Fonts/arial.ttf',18)
def pair(a,b,out,title):
 a=Image.open(a).convert('RGB');b=Image.open(b).convert('RGB')
 a.thumbnail((960,565));b.thumbnail((960,565));w=a.width;h=a.height
 o=Image.new('RGB',(2*w, h+82),(20,25,32));d=ImageDraw.Draw(o);d.text((20,8),title,font=font,fill='white');d.text((20,45),'ДО',font=small,fill='white');d.text((w+20,45),'ПОСЛЕ',font=small,fill='white');o.paste(a,(0,70));o.paste(b,(w,70));o.save(out,quality=91)
pair(s/'path-before_35633.png',s/'path-after_35633.png',s/'trail-before-after.jpg','Тропа: грунтовое покрытие по данным OSM')
pair(s/'path-before_19190.png',s/'path-after_19190.png',s/'sidewalk-before-after.jpg','Тротуар Нахимова: брусчатка по данным OSM')
b=s/'extra-buildings-stage'
for id in [933,973,974]:
 pair(b/f'render-base_{id}.png',b/f'render-extra_{id}.png',s/f'buildings-{id}-before-after.jpg',f'Дополнительные контуры: сектор {id} (сине-серый — предварительные)')
