"""Install the independently verified next-stage assets only in isolated T7.
Preserve existing flags/launcher and pair facade files with the matching pack."""
from pathlib import Path
import shutil,runpy
R=Path(__file__).resolve().parents[1]
res=R/'build/tomsk_t7_patch_world/project/game/world/tomsk'
F=R/'build/tomsk_t7_urban_facade_next';G=R/'build/tomsk_t7_greenery_next'
for n in ('TomskT7FacadesRoofNextUV.json','TomskT7FacadesNextUV.json','TomskT7UrbanFacadeNext.gdshader'):
 shutil.copyfile(F/n,res/n)
shutil.copyfile(G/'TomskT7ProceduralGreenery.json',res/'TomskT7ProceduralGreenery.json')
(res/'TomskT7ProceduralGreenery.gd').write_text((R/'tools/tomsk_t7_greenery_next.gd').read_text('utf-8-sig'),encoding='utf8')
f=res/'TomskBuildings.gd';t=f.read_text('utf8')
if 'var _urban_facade_next:=' not in t:
 o='var _urban_roofs:=OS.get_cmdline_user_args().has("--tomsk-t7-urban-height") and OS.get_cmdline_user_args().has("--tomsk-t7-urban-roofs")';assert t.count(o)==1
 t=t.replace(o,o+'\nvar _urban_facade_next:=OS.get_cmdline_user_args().has("--tomsk-t7-urban-facade-next")')
 o='"res://game/world/tomsk/TomskT7FacadesRoof.json" if _urban_roofs else "res://game/world/tomsk/TomskT7Facades.json"';assert t.count(o)==1
 t=t.replace(o,'("res://game/world/tomsk/TomskT7FacadesRoofNextUV.json" if _urban_roofs else "res://game/world/tomsk/TomskT7FacadesNextUV.json") if _urban_facade_next else '+o)
 o='preload("res://game/world/tomsk/TomskT7UrbanFacade.gdshader")';assert t.count(o)==1;t=t.replace(o,'preload("res://game/world/tomsk/TomskT7UrbanFacadeNext.gdshader") if _urban_facade_next else '+o)
 f.write_text(t,encoding='utf8')
f=res/'TomskT7UrbanDetails.gd';t=f.read_text('utf8')
if 'var _greenery:Node3D' not in t:
 o='var enabled:=false';assert t.count(o)==1;t=t.replace(o,o+'\nvar _greenery:Node3D')
 o='\tif not enabled:return\n';assert t.count(o)==1;t=t.replace(o,o+'\tif OS.get_cmdline_user_args().has("--tomsk-t7-greenery"):\n\t\t_greenery=preload("res://game/world/tomsk/TomskT7ProceduralGreenery.gd").new();add_child(_greenery)\n')
 o='\tif not enabled or DisplayServer.get_name()=="headless":return\n';assert t.count(o)==1;t=t.replace(o,o+'\tif _greenery!=null:_greenery.call("prepare_focus",foot,vehicle)\n')
 f.write_text(t,encoding='utf8')
runpy.run_path(str(R/'tools/tomsk_t7_install_urban_road_materials.py'),run_name='__main__')
print('Next-stage assets installed, optional flags only')

