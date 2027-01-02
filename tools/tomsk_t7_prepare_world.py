"""Prepare an isolated Godot source copy. Original project remains unchanged.
Run after tomsk_t7_world_patch.py; experimental flags only exist in the copy.
"""
from pathlib import Path
import shutil
ROOT=Path(__file__).resolve().parents[1]
STAGE=ROOT/"build/tomsk_t7_patch_world"
PROJECT=STAGE/"project"
if PROJECT.exists():raise RuntimeError("Isolated project already exists; refuse overwrite")
shutil.copytree(ROOT/"godot",PROJECT,ignore=shutil.ignore_patterns(".godot"))
world=PROJECT/"game/world"
resource=world/"tomsk"
for name in ("TomskT7Terrain.json","TomskT7Roads.t5r"):
    shutil.copyfile(STAGE/"patch"/name,resource/name)
shutil.copyfile(ROOT/"tools/tomsk_t7_patch_runtime.gd",resource/"TomskT7PatchRuntime.gd")
shutil.copyfile(ROOT/"tools/tomsk_t7_world_test.gd",PROJECT/"tests/integration/TomskT7PatchWorldTest.gd")
shutil.copyfile(ROOT/"tools/tomsk_t7_ride_bench.gd",PROJECT/"tests/integration/TomskT7RideBench.gd")
def replace(p,old,new):
    t=p.read_text("utf-8-sig")
    if t.count(old)!=1:raise RuntimeError(f"Expected one isolated hook in {p}: {old[:40]}")
    p.write_text(t.replace(old,new,1),encoding="utf-8")
roaded=world/"TomskRoaded.gd"
replace(roaded,"var roads:Roads","var roads:Roads\nvar _t7_patch=preload(\"res://game/world/tomsk/TomskT7PatchRuntime.gd\").new()")
replace(roaded,"\tsuper()\n\t_patch=BRIDGE.unpack","\tsuper()\n\t_t7_patch.load_patch()\n\t_patch=BRIDGE.unpack")
replace(roaded,"func _kind(id:int)->int:\n\tif _bridge_sector.has(id)","func _kind(id:int)->int:\n\tif _t7_patch.faces.has(id):return 2\n\tif _bridge_sector.has(id)")
replace(roaded,"func _sector_faces(id:int)->PackedVector3Array:\n\tif _bridge_sector.has(id)","func _sector_faces(id:int)->PackedVector3Array:\n\tif _t7_patch.faces.has(id):return _t7_patch.faces[id]\n\tif _bridge_sector.has(id)")
replace(roaded,"func solid_height_at(point:Vector3)->float:\n\tvar h:=bridge_height_at(point)","func solid_height_at(point:Vector3)->float:\n\tvar c:=tile_at(point)\n\tvar id:=c.y*COLS+c.x\n\tif _t7_patch.faces.has(id):return _t7_patch.height_at(id,point)\n\tvar h:=bridge_height_at(point)")
replace(resource/"TomskRoads.gd","_source=FileAccess.open(PACK,FileAccess.READ)","_source=FileAccess.open(\"res://game/world/tomsk/TomskT7Roads.t5r\" if OS.get_cmdline_user_args().has(\"--tomsk-t7-patch\") else PACK,FileAccess.READ)")
print("ISOLATED PROJECT",PROJECT)

