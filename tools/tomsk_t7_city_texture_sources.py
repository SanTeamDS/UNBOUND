from pathlib import Path
import urllib.request, json,hashlib
from PIL import Image
O=Path('build/tomsk_t7_city_materials');O.mkdir(exist_ok=True)
assets={'asphalt_01':('Charlotte Baglioni / Dario Barresi',2.1),'leafy_grass':('Charlotte Baglioni',2.0),'sparse_grass':('Amal Kumar',2.0)}
records=[]
for a,(author,scale) in assets.items():
 for k in ('diff','nor_gl','arm'):
  url=f'https://dl.polyhaven.org/file/ph-assets/Textures/jpg/4k/{a}/{a}_{k}_4k.jpg';f=O/f'{a}_{k}_4k.jpg'
  try:
   if not f.exists():
    req=urllib.request.Request(url,headers={'User-Agent':'Mozilla/5.0 (Windows NT 10.0; Win64; x64) UNBOUND asset preparation','Accept':'image/jpeg,*/*'})
    with urllib.request.urlopen(req,timeout=45) as r: data=r.read()
    f.write_bytes(data)
   im=Image.open(f).convert('RGB');assert im.width>=1024 and im.height>=1024
   im.thumbnail((1024,1024),Image.Resampling.LANCZOS)
   dst=O/f'{a}_{k}.png';im.save(dst)
   records.append(dict(asset=a,map=k,author=author,license='CC0',source_page='https://polyhaven.com/a/'+a,download_url=url,meters=scale,source_sha256=hashlib.sha256(f.read_bytes()).hexdigest(),runtime_sha256=hashlib.sha256(dst.read_bytes()).hexdigest(),runtime_size=im.size))
   print('OK',a,k,flush=True)
  except Exception as exc:print('FAILED',a,k,str(exc),flush=True)
(O/'texture-sources.json').write_text(json.dumps(records,indent=2),encoding='utf8')

