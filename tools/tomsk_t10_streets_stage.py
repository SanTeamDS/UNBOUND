"""Build a test-only duplicate. Never modifies the shared T7 working project."""
from pathlib import Path
import shutil
R=Path(__file__).resolve().parents[1];old=R/'build/tomsk_t7_patch_world/project';o=R/'build/tomsk_t10_streets';new=o/'project'
assert new.resolve()==(R/'build/tomsk_t10_streets/project').resolve() and not new.is_symlink()
if not (new/'project.godot').exists():shutil.copytree(old,new,dirs_exist_ok=True)
target=new/'game/world/tomsk'
for name,file in [('TomskT10Streets.gd','tomsk_t10_streets.gd'),('TomskT10Streets.gdshader','tomsk_t10_streets.gdshader')]:
    src=R/'tools'/file
    shutil.copyfile(src if src.is_file() else R/'docs/tomsk-t10-streets'/name,target/name)
for name in ['TomskT10Streets.pack','TomskT10Streets.index.json']:shutil.copyfile(o/name,target/name)
test=R/'tools/tomsk_t10_streets_test.gd'
shutil.copyfile(test if test.is_file() else R/'docs/tomsk-t10-streets/TomskT10StreetsTest.gd',new/'tests/integration/TomskT10StreetsTest.gd')
p=new/'game/world/TomskRoaded.gd';s=p.read_text('utf-8-sig')
if 'var t10_streets:Node3D' not in s:
    changes=[('var roads:Roads','var t10_streets:Node3D\nvar roads:Roads'),('add_child(urban_details)','add_child(urban_details)\n\tif OS.get_cmdline_user_args().has("--tomsk-t10-streets"):\n\t\tt10_streets=load("res://game/world/tomsk/TomskT10Streets.gd").new()\n\t\tadd_child(t10_streets)'),('func prepare_focus(foot:Vector3,vehicle:Vector3)->void:','func prepare_focus(foot:Vector3,vehicle:Vector3)->void:\n\tif is_instance_valid(t10_streets) and t10_streets.is_inside_tree():t10_streets.prepare_focus(foot,vehicle)')]
    for a,b in changes:
        assert s.count(a)==1,(a,s.count(a));s=s.replace(a,b)
    p.write_text(s,'utf8')
print(new)

