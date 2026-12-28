"""Preserve immutable original source+mesh for each internally reviewed checkpoint."""
from pathlib import Path
import zipfile,hashlib,json,sys
r=Path(__file__).resolve().parent;q=r.parents[1]/'review/character-original-R4';tag=sys.argv[1]
if tag not in ('R4D','R4E','R4F'):raise ValueError(tag)
dst=q/f'Unbound-origin-anatomy-{tag}-source.zip'
files=['OriginHuman.glb','README.ru.md','geometry-report.json','contacts-display-rest.json','driver-joint-anchors.json','build_original.py','epidermis.py','sculpt_refinement.py','mesh_projection.py','review_original.py','review_compare.py','check_pose.py','verify_cabin.py','calibrate.gd','original_body_retarget.gd','original-skin-pigment.png']
if dst.exists(): raise FileExistsError(dst)
with zipfile.ZipFile(dst,'x',zipfile.ZIP_DEFLATED,compresslevel=5) as z:
 for name in files:z.write(r/name,name)
 z.writestr('MANIFEST-SHA256.json',json.dumps({name:hashlib.sha256((r/name).read_bytes()).hexdigest() for name in files},indent=2))
for name in ['Origin-turnaround.jpg','Origin-detail.jpg','Origin-native-actions.jpg','pose-report.json','original-cabin-v1.json']:
 p=q/name
 if p.exists():(q/(tag+'-'+name)).write_bytes(p.read_bytes())
print(dst,dst.stat().st_size,hashlib.sha256(dst.read_bytes()).hexdigest())

