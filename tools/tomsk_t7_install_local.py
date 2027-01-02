"""Install track-wise local diagnostic only into the isolated World project."""
from pathlib import Path
import shutil
ROOT=Path(__file__).resolve().parents[1]
stage=ROOT/'build/tomsk_t7_patch_world';res=stage/'project/game/world/tomsk';variant=stage/'patch-basanda-local'
assert (res/'TomskT7TerrainHalf.json').is_file()
for stem,ext in [('TomskT7Terrain','.json'),('TomskT7Roads','.t5r')]:
    p=res/(stem+'Local'+ext);assert not p.exists();shutil.copyfile(variant/(stem+ext),p)
for file,stem,ext in [('TomskT7PatchRuntime.gd','TomskT7Terrain','.json'),('TomskRoads.gd','TomskT7Roads','.t5r')]:
    p=res/file;t=p.read_text('utf-8-sig');old=f'"res://game/world/tomsk/{stem}Half{ext}" if OS.get_cmdline_user_args().has("--tomsk-t7-half") else "res://game/world/tomsk/{stem}{ext}"'
    new=f'"res://game/world/tomsk/{stem}Local{ext}" if OS.get_cmdline_user_args().has("--tomsk-t7-local") else ({old})'
    assert t.count(old)==1;p.write_text(t.replace(old,new),encoding='utf-8')
print('Local smoothing variant installed')
