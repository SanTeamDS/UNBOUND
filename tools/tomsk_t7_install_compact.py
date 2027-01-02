"""Install compact T7 only in the isolated World, preserving all prior modes."""
from pathlib import Path
import shutil
ROOT=Path(__file__).resolve().parents[1];stage=ROOT/'build/tomsk_t7_patch_world';res=stage/'project/game/world/tomsk';variant=stage/'patch-compact'
assert (res/'TomskT7TerrainExpanded.json').is_file()
for stem,ext in [('TomskT7Terrain','.json'),('TomskT7Roads','.t5r')]:
 p=res/(stem+'Compact'+ext);assert not p.exists();shutil.copyfile(variant/(stem+ext),p)
for file,stem,ext in [('TomskT7PatchRuntime.gd','TomskT7Terrain','.json'),('TomskRoads.gd','TomskT7Roads','.t5r')]:
 p=res/file;t=p.read_text('utf-8-sig');old=f'"res://game/world/tomsk/{stem}Expanded{ext}" if OS.get_cmdline_user_args().has("--tomsk-t7-expanded") else ("res://game/world/tomsk/{stem}Local{ext}" if OS.get_cmdline_user_args().has("--tomsk-t7-local") else ("res://game/world/tomsk/{stem}Half{ext}" if OS.get_cmdline_user_args().has("--tomsk-t7-half") else "res://game/world/tomsk/{stem}{ext}"))'
 new=f'"res://game/world/tomsk/{stem}Compact{ext}" if OS.get_cmdline_user_args().has("--tomsk-t7-compact") else ({old})'
 assert t.count(old)==1;p.write_text(t.replace(old,new),encoding='utf8')
print('Compact mode installed; all previous modes intact')
