# Private verification/build utility; never modifies project's tracked sources.
import os,sys,hashlib,time,datetime,re,pathlib,subprocess,shutil,psutil
from pathlib import Path
from PIL import Image,ImageStat,ImageChops
root=Path(__file__).resolve().parents[1]
phase=datetime.datetime.now().strftime('%Y%m%d-%H%M%S')
stage=root/'review'/('character-texture-check-'+phase)
project=stage/'project'; native='native_assets/slice_human'; source=root/'godot'/native; temp=project/native
cache=root/'godot'/'.godot'/'imported'; backup=stage/'original-cache'
temp.mkdir(parents=True);backup.mkdir()
names=('skin','outfit','boot')
for n in names:
 for ext in ('.webp','.webp.import'):
  shutil.copy2(source/(n+ext),temp/(n+ext))
(project/'project.godot').write_text('config_version=5\n[application]\nconfig/name="Unbound isolated textile proof"\nconfig/features=PackedStringArray("4.8", "Forward Plus")\n[rendering]\nrenderer/rendering_method="forward_plus"\nrenderer/rendering_method.mobile="mobile"\ntextures/vram_compression/import_etc2_astc=true\ntextures/vram_compression/import_s3tc_bptc=true\n[threading]\nworker_pool/max_threads=2\n')
def md5(b):return hashlib.md5(b).hexdigest()
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def gate():
 free=psutil.virtual_memory().available/2**30
 busy=[p.info['name'] for p in psutil.process_iter(['name']) if p.info['name'] and any(x in p.info['name'].lower() for x in ('godot','blender','ffmpeg'))]
 if free<=3.0 or busy:raise SystemExit(('DEFER',free,busy))
 return free
def engine(cwd,args,log):
 free=gate();exe=next((root/'build'/'engine48').glob('*win64.exe'))
 start=time.perf_counter();peak=0
 with (stage/log).open('wb') as f:
  p=subprocess.Popen([str(exe),'--headless','--path',str(cwd),'--log-file',str(stage/(log+'.engine.log')),*args],stdout=f,stderr=subprocess.STDOUT,creationflags=subprocess.CREATE_NO_WINDOW);ps=psutil.Process(p.pid)
  while p.poll() is None:
   try:peak=max(peak,ps.memory_info().peak_wset)
   except psutil.NoSuchProcess:pass
   if time.perf_counter()-start>75 or psutil.virtual_memory().available<2.5*2**30 or peak>800*2**20:p.kill()
   time.sleep(.025)
 print(log, 'startGiB',round(free,2),'seconds',round(time.perf_counter()-start,2),'peakMiB',round(peak/2**20,2),'exit',p.returncode,flush=True)
 lines=(stage/log).read_text('utf-8',errors='replace')
 if p.returncode or 'ERROR:' in lines:raise SystemExit(lines[-2000:])
 return lines
def maps(base,n):
 text=(base/(n+'.webp.import')).read_text(encoding='utf-8-sig')
 return re.findall(r'path\.(?:s3tc|etc2)="res://\.godot/imported/([^"]+)"',text),text.replace('\r','').strip()
engine(project,['--editor','--import','--single-threaded-scene'],'import.txt')
plan=[]
for n in names:
 dest,old=maps(source,n);make,new=maps(temp,n)
 if old!=new or dest!=make or len(dest)!=2: raise SystemExit(('IMPORT SETTING MISMATCH',n,old==new,dest,make))
 if sha(temp/(n+'.webp'))!=sha(source/(n+'.webp')):raise SystemExit(('source changed',n))
 gen=project/'.godot'/'imported'; meta=dest[0].split('.s3tc.ctex')[0]+'.md5'; line=(gen/meta).read_text()
 assert 'source_md5="'+md5((source/(n+'.webp')).read_bytes())+'"' in line
 assert 'dest_md5="'+md5(b''.join((gen/f).read_bytes() for f in dest))+'"' in line
 for f in dest:
  buf=(gen/f).read_bytes()
  assert buf[:4]==b'GST2' and len(buf)==(cache/f).stat().st_size
  print(f,'sha256',sha(gen/f))
 for f in [*dest,meta]:plan.append((gen/f,cache/f))
for src,dst in plan:shutil.copy2(dst,backup/dst.name)
# Fail closed: verify old copies and source settings, stage each swap, and roll back
# only the generated cache entries if any post-copy validation fails.
for src,dst in plan:assert sha(dst)==sha(backup/dst.name)
try:
 gate()
 for src,dst in plan:
  tmp=dst.with_name(dst.name+'.unbound-swap-'+phase)
  shutil.copyfile(src,tmp);os.replace(tmp,dst)
 for src,dst in plan:assert sha(src)==sha(dst)
 # Load exact resource cache through runtime parser; also open both platform archives.
 gd=['extends SceneTree','func _initialize():','\tvar errors=0']
 for n in names:
  dest,_=maps(source,n); w,h=Image.open(source/(n+'.webp')).size
  gd+=['\tvar t_'+n+'=ResourceLoader.load("res://'+native+'/'+n+'.webp")','\tif not t_'+n+' or t_'+n+'.get_width()!='+str(w)+' or t_'+n+'.get_height()!='+str(h)+': errors+=1','\tprint("SOURCE '+n+' ",t_'+n+'.get_width(),"x",t_'+n+'.get_height())']
  for i,s in enumerate(dest):
   var='ct_'+n+str(i)
   gd+=['\tvar '+var+'=CompressedTexture2D.new()','\tif '+var+'.load("res://.godot/imported/'+s+'")!=OK or '+var+'.get_width()!='+str(w)+': errors+=1','\tprint("CACHE '+n+' '+str(i)+' ", '+var+'.get_width(),"x",'+var+'.get_height())']
 gd+=['\tquit(0 if errors==0 else 1)']
 check=stage/'load.gd';check.write_text('\n'.join(gd)+'\n')
 print(engine(root/'godot',['--script',str(check)],'loaded.txt'))
except BaseException:
 for s,d in plan:shutil.copy2(backup/d.name,d)
 raise
print('VERIFIED',len(plan),'generated cache files; original backups:',backup)

