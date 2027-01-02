"""Install only into independent T15 test duplicate (not the integrated T10/T13 base)."""
from pathlib import Path
import shutil
R=Path(__file__).resolve().parents[1]
src=R/'build/tomsk_t10_t13_integrated/project';D=R/'build/tomsk_t15_geometry';p=D/'project'
assert not p.is_symlink() and p.resolve()==(D/'project').resolve()
if not (p/'project.godot').exists():shutil.copytree(src,p,dirs_exist_ok=True)
target=p/'game/world/tomsk'
for name,file in [('TomskT15Geometry.gd','tomsk_t15_geometry.gd'),('TomskT15GeometryTest.gd','tomsk_t15_geometry_test.gd')]:
    source=R/'tools'/file
    shutil.copyfile(source if source.exists() else R/'docs/tomsk-t15-geometry'/name,target/name if name.endswith('Geometry.gd') else p/'tests/integration'/name)
for name in ['TomskT15Geometry.pack','TomskT15Geometry.index.json','runtime-fixture.json']:shutil.copyfile(D/name,target/name if not name.startswith('runtime') else target/'TomskT15GeometryRuntimeFixture.json')
f=target/'TomskT10T13Layers.gd';s=f.read_text('utf8')
if '"geometry":' not in s:
    a=' "yards":';assert s.count(a)==1
    s=s.replace(a,' "geometry":["--tomsk-t15-geometry",ROOT+"TomskT15Geometry.gd"],\n'+a)
    f.write_text(s,'utf8')
print(p)

