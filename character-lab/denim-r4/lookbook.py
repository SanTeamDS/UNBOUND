"""Supersampled offline views from the skinned outfit GLB."""
from PIL import Image
import review as r
from asset import here

def view(angle,w,h,span,center,pose='idle'):
    return r.render(pose,angle,2*h,2*w,span,center).resize((w,h),Image.Resampling.LANCZOS)

if __name__=='__main__':
    r.sheet('Turn.png',[view(a,418,1030,1.966,[0,.926,.018]) for a in (0,38,90,180)])
    r.sheet('Hair.png',[view(a,406,460,.361,[0,1.7,.075]) for a in (0,38,90,180)])
    r.sheet('Motion.png',[view(a,500,630,2.14,None,k)
                          for k,a in [('walk',33),('brace',65),('seat',75)]])
    r.sheet('Details.png',[view(a,460,470,span,focus) for a,span,focus in [
        (14,.654,[0,1.298,.02]),(174,.65,[0,1.26,.01]),(60,.415,[.121,.132,.096])]])


    previous = here.parents[1]/'build/denim-r4/first-dressed.glb'
    if previous.exists():
        r.select(previous)
        old = [view(a,418,1030,1.966,[0,.926,.018]) for a in (0,38)]
        r.select(here/'Denim.glb')
        with Image.open(here/'Turn.png') as current:
            r.sheet('Outfit-compare.png',old+[current.crop((0,0,836,1030))])
