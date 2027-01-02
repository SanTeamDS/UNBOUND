"""Install data and query only in an independent T23 staging duplicate."""
from pathlib import Path
import shutil
R=Path(__file__).resolve().parents[1]
src=R/'build/tomsk_t17_t20_integrated/project';D=R/'build/tomsk_t23_walk_framework';dst=D/'project'
assert dst.resolve()==(D/'project').resolve() and not dst.is_symlink()
if not (dst/'project.godot').exists():
    shutil.copytree(src,dst,dirs_exist_ok=True,ignore=shutil.ignore_patterns('.godot'))
    (dst/'.godot').mkdir(exist_ok=True)
    if (src/'.godot/imported').is_dir():shutil.copytree(src/'.godot/imported',dst/'.godot/imported',dirs_exist_ok=True)
    for n in ('uid_cache.bin','global_script_class_cache.cfg','extension_list.cfg'):
        if (src/'.godot'/n).is_file():shutil.copyfile(src/'.godot'/n,dst/'.godot'/n)
T=dst/'game/world/tomsk/t23';T.mkdir(exist_ok=True)
for n in ('TomskT23Walk.pack','TomskT23Walk.index.json'):shutil.copyfile(D/n,T/n)
shutil.copyfile(D/'runtime-fixture.json',T/'TomskT23WalkFixture.json')
doc=R/'docs/tomsk-t23-walk-framework'
for name,file,target in [('TomskT23WalkFramework.gd','tomsk_t23_walk_framework.gd',T),('TomskT23WalkTest.gd','tomsk_t23_walk_framework_test.gd',dst/'tests/integration')]:
    p=R/'tools'/file;shutil.copyfile(p if p.is_file() else doc/name,target/name)
print(dst)

