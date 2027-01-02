from pathlib import Path
import shutil
R=Path(__file__).resolve().parents[1];G=R/'build/tomsk_t7_greenery_next';res=R/'build/tomsk_t7_patch_world/project/game/world/tomsk'
for n in ('TomskT7ForestFloor.json','TomskT7ForestFloor.png'):shutil.copyfile(G/n,res/n)
f=res/'TomskT7UrbanDetails.gd';t=f.read_text('utf8')
if 'TomskT7ForestFloor.json' not in t:
 o='\tfor k:String in a:surfaces[int(k)]=a[k]';assert t.count(o)==1;t=t.replace(o,o+'''
\tif OS.get_cmdline_user_args().has("--tomsk-t7-forest-floor") and OS.get_cmdline_user_args().has("--tomsk-t7-greenery"):
\t\tvar floor_raw:Variant=JSON.parse_string(FileAccess.get_file_as_string("res://game/world/tomsk/TomskT7ForestFloor.json"));assert(floor_raw is Dictionary)
\t\tfor k:String in floor_raw:
\t\t\tvar id:=int(k)
\t\t\tif not surfaces.has(id):surfaces[id]={}
\t\t\tassert(not surfaces[id].has("forest_floor"));surfaces[id]["forest_floor"]=floor_raw[k]["forest_floor"]
\t\tmats.forest_floor=material("#ffffff",preload("res://game/world/tomsk/TomskT7ForestFloor.png"))''')
 f.write_text(t,encoding='utf8')
print('Forest floor opt-in installed')

