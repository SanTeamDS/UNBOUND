"""Install the half-amplitude Basanday diagnostic into existing isolated T7 copy."""
from pathlib import Path
import shutil
ROOT=Path(__file__).resolve().parents[1]
stage=ROOT/"build/tomsk_t7_patch_world"
project=stage/"project"
resource=project/"game/world/tomsk"
if not (resource/"TomskT7Terrain.json").is_file():raise RuntimeError("Not the isolated T7 project")
variant=stage/"patch-basanda-0.5"
for src,dst in (("TomskT7Terrain.json","TomskT7TerrainHalf.json"),("TomskT7Roads.t5r","TomskT7RoadsHalf.t5r")):
    p=resource/dst
    if p.exists():raise RuntimeError("Half variant already exists")
    shutil.copyfile(variant/src,p)
helper=resource/"TomskT7PatchRuntime.gd"
road=resource/"TomskRoads.gd"
t=helper.read_text("utf-8-sig")
old='FileAccess.get_file_as_string("res://game/world/tomsk/TomskT7Terrain.json")'
new='FileAccess.get_file_as_string("res://game/world/tomsk/TomskT7TerrainHalf.json" if OS.get_cmdline_user_args().has("--tomsk-t7-half") else "res://game/world/tomsk/TomskT7Terrain.json")'
assert t.count(old)==1
helper.write_text(t.replace(old,new),encoding="utf-8")
t=road.read_text("utf-8-sig")
old='_source=FileAccess.open("res://game/world/tomsk/TomskT7Roads.t5r" if OS.get_cmdline_user_args().has("--tomsk-t7-patch") else PACK,FileAccess.READ)'
new='var path:=PACK\n\tif OS.get_cmdline_user_args().has("--tomsk-t7-patch"):\n\t\tpath="res://game/world/tomsk/TomskT7RoadsHalf.t5r" if OS.get_cmdline_user_args().has("--tomsk-t7-half") else "res://game/world/tomsk/TomskT7Roads.t5r"\n\t_source=FileAccess.open(path,FileAccess.READ)'
assert t.count(old)==1
road.write_text(t.replace(old,new),encoding="utf-8")
print("Half-amplitude patch installed only in isolated World")

