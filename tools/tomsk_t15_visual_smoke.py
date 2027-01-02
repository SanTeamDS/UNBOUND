"""Exercise T15 flags and shader resources in isolated Godot 4.8 project."""
from pathlib import Path
import shutil,subprocess,sys,os
R=Path(__file__).resolve().parents[1];work=R/'build/tomsk_t15_visual';d=work/'project';d.mkdir(parents=True,exist_ok=True)
(d/'project.godot').write_text('config_version=5\n[application]\nconfig/name="T15 isolated visual fixture"\n[rendering]\nrenderer/rendering_method="gl_compatibility"\n',encoding='utf8')
t=d/'game/world/tomsk';t.mkdir(parents=True,exist_ok=True)
base=R/'build/tomsk_t10_t13_integrated/project/game/world/tomsk'
for n in ('AsphaltDiffuse','AsphaltNormal','AsphaltARM','Paving','Gravel','Earth','Concrete','GrassDiffuse','Macro'):
 shutil.copyfile(base/('TomskT7City'+n+'.png'),t/('TomskT7City'+n+'.png'))
shutil.copyfile(R/'docs/tomsk-t8-city-foundation/TomskT8CityRoad.gdshader',t/'TomskT8CityRoad.gdshader')
subprocess.run([sys.executable,'-B',str(R/'tools/tomsk_t15_visual_install.py'),'--project',str(d)],check=True)
shutil.copyfile(R/'docs/tomsk-t15-visual/TomskT15VisualTest.gd',d/'TomskT15VisualTest.gd')
engine=R/'build/engine48/Godot_v4.8-stable_win64_console.exe'
env={**os.environ,'APPDATA':str(work),'LOCALAPPDATA':str(work)}
for flags in [[],['--','--tomsk-t7-district-opt','--tomsk-t15-visual'],['--','--tomsk-t7-district-opt','--tomsk-t15-visual','--tomsk-t15-lane-proposals']]:
 subprocess.run([str(engine),'--headless','--path',str(d),'--script','res://TomskT15VisualTest.gd',*flags],timeout=45,check=True,env=env)
if '--gpu' in sys.argv:
 subprocess.run([str(engine),'--path',str(d),'--rendering-method','gl_compatibility','--resolution','1280x720','--position','-32000,-32000','--script','res://TomskT15VisualTest.gd','--','--tomsk-t7-district-opt','--tomsk-t15-visual','--tomsk-t15-lane-proposals','--t15-gpu'],timeout=45,check=True,env=env)
