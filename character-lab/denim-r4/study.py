"""CPU review from the exported meshes. Neutral dark shorts only in study views."""
from PIL import Image
import json
import review as r
from asset import here

qa = here.parents[1]/'build/denim-r4'
r.select(here/'Foundation.glb')

def shot(angle,w,h,span,center,key='rest'):
    return r.render(key,angle,2*h,2*w,span,center,study=True).resize((w,h),Image.Resampling.LANCZOS)

def portrait(angle):
    return shot(angle,464,520,.30,[0,1.695,.038])

if __name__=='__main__':
    r.sheet('Face.png',[portrait(a) for a in (0,38,90)])
    r.sheet('Anatomy.png',[shot(a,364,888,1.97,[0,.915,.015],'idle') for a in (0,40,90,180)])
    if (qa/'portrait-before.glb').exists():
        revised = Image.open(here/'Face.png').convert('RGB')
        r.select(qa/'portrait-before.glb')
        sheet = Image.new('RGB',(revised.width,2*revised.height+6),(188,181,173))
        for i,a in enumerate((0,38,90)):
            sheet.paste(portrait(a),(464*i,0))
        sheet.paste(revised,(0,526))
        sheet.save(here/'Face-compare.png')
        r.select(here/'Foundation.glb')
    if (qa/'foundation-walk.json').exists():
        frames = json.loads((qa/'foundation-walk.json').read_text())
        r.poses.update(frames)
        seq = [r.render(k,35,594,388,2.06,[0,.93,0],study=True) for k in sorted(frames,key=int)]
        seq[0].save(here/'Foundation-walk.gif',save_all=True,append_images=seq[1:],duration=50,loop=0)
        r.sheet('Foundation-stride.png',seq[::5])
