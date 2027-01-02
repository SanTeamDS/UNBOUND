from pathlib import Path
from PIL import Image,ImageDraw,ImageFont
s=Path('build/tomsk_t7_urban')
font=ImageFont.truetype('C:/Windows/Fonts/arial.ttf',28)
small=ImageFont.truetype('C:/Windows/Fonts/arial.ttf',20)
for name,title in [('apartment','Дворы и процедурные фасады — пилотный район'),('tower','Московский тракт, 107В: высота 95 → 77,11 м')]:
 a,b=[Image.open(s/f'urban-{x}_{name}.png').convert('RGB') for x in ('before','after')]
 for im in (a,b): im.thumbnail((960,565))
 w,h=a.size; out=Image.new('RGB',(2*w,h+88),(20,25,32));d=ImageDraw.Draw(out)
 d.text((20,8),title,font=font,fill='white');d.text((20,49),'ДО',font=small,fill='white');d.text((w+20,49),'ПОСЛЕ',font=small,fill='white')
 out.paste(a,(0,78));out.paste(b,(w,78));out.save(s/f'urban-{name}-comparison.jpg',quality=92)

