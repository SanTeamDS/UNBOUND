"""Exercise T11 on an isolated Godot 4.8 project, switches OFF and ON, streamed geometry included."""
from pathlib import Path
import shutil,subprocess,sys,os
R=Path(__file__).resolve().parents[1];work=R/'build/tomsk_t11_infrastructure';d=work/'project';d.mkdir(parents=True,exist_ok=True)
(d/'project.godot').write_text('config_version=5\n[application]\nconfig/name="T11 isolated headless fixture"\n[rendering]\nrenderer/rendering_method="gl_compatibility"\n',encoding='utf8')
subprocess.run([sys.executable,'-B',str(R/'tools/tomsk_t11_infrastructure_install.py'),'--project',str(d)],check=True)
shutil.copyfile(R/'docs/tomsk-t11-infrastructure/TomskT11Smoke.gd',d/'TomskT11Smoke.gd')
engine=R/'build/engine48/Godot_v4.8-stable_win64_console.exe'
for flags in [[],['--','--tomsk-t11-infrastructure','--tomsk-t9-urban-fill','--tomsk-t11-night']]:
 subprocess.run([str(engine),'--headless','--path',str(d),'--script','res://TomskT11Smoke.gd',*flags],timeout=45,check=True,env={**os.environ,'APPDATA':str(work),'LOCALAPPDATA':str(work)})
