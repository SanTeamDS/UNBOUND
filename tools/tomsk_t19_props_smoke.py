"""Copy minimal isolated scripts, test all 32 model meshes, T11 stream off/on, installer compile."""
from pathlib import Path
import shutil,subprocess,sys,os
R=Path(__file__).resolve().parents[1];work=R/'build/tomsk_t19_props';d=work/'test';t=d/'game/world/tomsk';(t/'t11').mkdir(parents=True,exist_ok=True)
(d/'project.godot').write_text('config_version=5\n[application]\nconfig/name="T19 prop fixture"\n[rendering]\nrenderer/rendering_method="gl_compatibility"\n',encoding='utf8')
for fn in ('TomskRuntimeFlags.gd','TomskT9UrbanFill.gd','t11/TomskT11Infrastructure.gd','t11/TomskT11Data.json.gz'):
 shutil.copyfile(R/'godot/game/world/tomsk'/fn,t/fn)
O=R/'docs/tomsk-t19-props'
for f in ('TomskT19MeshTest.gd','TomskT19BaselineT11.gd','TomskT19StreamTest.gd','TomskT19Showcase.gd'):
 if (O/f).is_file():shutil.copyfile(O/f,d/f)
subprocess.run([sys.executable,'-B',str(R/'tools/tomsk_t19_props_install.py'),'--project',str(d)],check=True)
e=R/'build/engine48/Godot_v4.8-stable_win64_console.exe';env={**os.environ,'APPDATA':str(work),'LOCALAPPDATA':str(work)}
for f in ('res://game/world/tomsk/TomskT9UrbanFill.gd','res://game/world/tomsk/t11/TomskT11Infrastructure.gd'):
 subprocess.run([str(e),'--headless','--path',str(d),'--script',f,'--check-only'],check=True,env=env,timeout=45)
for f in ('TomskT19MeshTest.gd','TomskT19BaselineT11.gd'):
 subprocess.run([str(e),'--headless','--path',str(d),'--script','res://'+f],check=True,env=env,timeout=45)
for flag in ([],['--tomsk-t19-props']):
 subprocess.run([str(e),'--headless','--path',str(d),'--script','res://TomskT19StreamTest.gd','--','--tomsk-t11-infrastructure',*flag],check=True,env=env,timeout=45)
for f in ('mesh-report.json','baseline-t11.json','stream-on.json','stream-off.json'):shutil.copyfile(d/f,O/f)
if '--gpu' in sys.argv:
 subprocess.run([str(e),'--path',str(d),'--rendering-method','gl_compatibility','--resolution','1280x720','--position','-32000,-32000','--script','res://TomskT19Showcase.gd'],check=True,env=env,timeout=60)
 for f in d.glob('showcase-*.png'):shutil.copyfile(f,O/f.name)
 shutil.copyfile(d/'showcase-perf.json',O/'showcase-perf.json')
