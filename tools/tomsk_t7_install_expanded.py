"""Install extended patch and a controlled-long-route measurement script in isolated World."""
from pathlib import Path
import shutil
ROOT=Path(__file__).resolve().parents[1];stage=ROOT/'build/tomsk_t7_patch_world';res=stage/'project/game/world/tomsk';variant=stage/'patch-expanded'
assert (res/'TomskT7TerrainLocal.json').is_file()
for stem,ext in [('TomskT7Terrain','.json'),('TomskT7Roads','.t5r')]:
 p=res/(stem+'Expanded'+ext);assert not p.exists();shutil.copyfile(variant/(stem+ext),p)
for file,stem,ext in [('TomskT7PatchRuntime.gd','TomskT7Terrain','.json'),('TomskRoads.gd','TomskT7Roads','.t5r')]:
 p=res/file;t=p.read_text('utf-8-sig');old=f'"res://game/world/tomsk/{stem}Local{ext}" if OS.get_cmdline_user_args().has("--tomsk-t7-local") else ("res://game/world/tomsk/{stem}Half{ext}" if OS.get_cmdline_user_args().has("--tomsk-t7-half") else "res://game/world/tomsk/{stem}{ext}")'
 new=f'"res://game/world/tomsk/{stem}Expanded{ext}" if OS.get_cmdline_user_args().has("--tomsk-t7-expanded") else ({old})'
 assert t.count(old)==1;p.write_text(t.replace(old,new),encoding='utf8')
# Test uses normal driver input and only one initial rolling velocity, like previous bench.
src=(ROOT/'tools/tomsk_t7_ride_bench.gd').read_text('utf-8-sig')
src=src.replace('var targets:Array[float]=[30.0,50.0]','var targets:Array[float]=[30.0,40.0,50.0]').replace('var routes:Array[int]=[0,1,2,3]','var routes:Array[int]=[0,1]').replace('for tick in 900:', 'for tick in 2400:')
old='commands_ok=commands_ok and adapter.submit_drive_command(w,0.0,gas,brake,0.0,false)'
new='var side_now:float=(p-start).dot(lateral)\n\t\tvar wanted:Vector3=(dir-lateral*side_now/8.0).normalized()\n\t\tvar forward:Vector3=-car.global_basis.z\n\t\tforward.y=0.0\n\t\tforward=forward.normalized()\n\t\tvar steer:float=clampf(-2.2*forward.cross(wanted).y,-.25,.25)\n\t\tcommands_ok=commands_ok and adapter.submit_drive_command(w,steer,gas,brake,0.0,false)'
assert src.count(old)==1;src=src.replace(old,new)
(ROOT/'tools/tomsk_t7_long_ride_bench.gd').write_text(src,encoding='utf8');(stage/'project/tests/integration/TomskT7LongRideBench.gd').write_text(src,encoding='utf8')
print('Expanded diagnostic installed; original World and previous variants preserved')
