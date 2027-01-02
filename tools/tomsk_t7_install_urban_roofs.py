from pathlib import Path
import shutil
R=Path(__file__).resolve().parents[1];O=R/'build/tomsk_t7_urban';res=R/'build/tomsk_t7_patch_world/project/game/world/tomsk'
for name in ['TomskT7BuildingsUrbanRoof.t4b','TomskT7FacadesRoof.json']:shutil.copyfile(O/name,res/name)
f=res/'TomskBuildings.gd';t=f.read_text('utf8')
if 'var _urban_roofs:=' not in t:
 o='var _urban:=OS.get_cmdline_user_args().has("--tomsk-t7-urban-height")';assert t.count(o)==1;t=t.replace(o,o+'\nvar _urban_roofs:=OS.get_cmdline_user_args().has("--tomsk-t7-urban-height") and OS.get_cmdline_user_args().has("--tomsk-t7-urban-roofs")')
 o='"res://game/world/tomsk/TomskT7Facades.json"';assert t.count(o)==1;t=t.replace(o,'"res://game/world/tomsk/TomskT7FacadesRoof.json" if _urban_roofs else '+o)
 o='"res://game/world/tomsk/TomskT7BuildingsUrban.t4b" if _urban else';assert t.count(o)==1;t=t.replace(o,'"res://game/world/tomsk/TomskT7BuildingsUrbanRoof.t4b" if _urban_roofs else '+o)
 f.write_text(t,encoding='utf8')
print('Roof opt-in installed')

