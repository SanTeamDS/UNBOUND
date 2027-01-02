from pathlib import Path
from PIL import Image,ImageDraw,ImageFont
s=Path('build/tomsk_t7_urban_next');D=Path('docs/tomsk-t7-urban-next')
font=ImageFont.truetype('C:/Windows/Fonts/arial.ttf',28);small=ImageFont.truetype('C:/Windows/Fonts/arial.ttf',20)
for name,title in [('apartment','Окна и дороги: устранено растяжение фасадов'),('park','Городская зелень: процедурные деревья в OSM-зонах'),('wood','Лесной участок: покрытие и деревья по исходным полигонам')]:
 a,b=[Image.open(s/f'{x}_{name}.png').convert('RGB') for x in ('next-before','next-floor-forward_plus')]
 for im in (a,b): im.thumbnail((960,565))
 w,h=a.size;out=Image.new('RGB',(2*w,h+88),(20,25,32));d=ImageDraw.Draw(out)
 d.text((20,8),title,font=font,fill='white');d.text((20,49),'ПРЕДЫДУЩИЙ T7 URBAN',font=small,fill='white');d.text((w+20,49),'T7 URBAN NEXT',font=small,fill='white')
 out.paste(a,(0,78));out.paste(b,(w,78));out.save(s/f'next-{name}-comparison.jpg',quality=92);out.save(D/f'next-{name}-comparison.jpg',quality=92)

