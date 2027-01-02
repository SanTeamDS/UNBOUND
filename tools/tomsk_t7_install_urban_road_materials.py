"""Opt-in visual road finish; existing T7 flags remain unchanged."""
from pathlib import Path
import shutil
R=Path(__file__).resolve().parents[1];O=R/'build/tomsk_t7_urban_road_next';res=R/'build/tomsk_t7_patch_world/project/game/world/tomsk'
shutil.copyfile(O/'TomskT7UrbanRoadMasks.json',res/'TomskT7UrbanRoadMasks.json')
(res/'TomskT7UrbanRoadSurface.gdshader').write_text((R/'tools/tomsk_t7_urban_road_surface.gdshader').read_text('utf-8-sig'),encoding='utf8')
f=res/'TomskRoads.gd';t=f.read_text('utf8')
if 'var _urban_road_materials:=' not in t:
 o='var _walk_surface:=OS.get_cmdline_user_args().has("--tomsk-t7-walk-materials")';assert t.count(o)==1;t=t.replace(o,o+'\nvar _urban_road_materials:=OS.get_cmdline_user_args().has("--tomsk-t7-urban-road-materials") and OS.get_cmdline_user_args().has("--tomsk-t7-walk-materials") and OS.get_cmdline_user_args().has("--tomsk-t7-district-opt")\nvar _urban_road_mats:Array[ShaderMaterial]=[]\nconst URBAN_ROAD_SECTORS:Array[int]=[933,934,935,936,973,974,975,976,1013,1014,1015,1016,1053,1054,1055,1056]')
 o='"res://game/world/tomsk/TomskT7WalkMaterials.json" if _walk_surface else';assert t.count(o)==1;t=t.replace(o,'"res://game/world/tomsk/TomskT7UrbanRoadMasks.json" if _urban_road_materials else '+o)
 o='\t\t\t_surface_mats.append(m)';assert t.count(o)==1
 add='''\t\t\t_surface_mats.append(m)
\t\t\tif _urban_road_materials:
\t\t\t\tvar um:=ShaderMaterial.new();um.shader=preload("res://game/world/tomsk/TomskT7UrbanRoadSurface.gdshader")
\t\t\t\tfor param:String in ["base_color","asphalt_tex","paving_tex","gravel_tex","earth_tex","concrete_tex","grass_tex"]:
\t\t\t\t\tum.set_shader_parameter(param,m.get_shader_parameter(param))
\t\t\t\tum.set_shader_parameter("road_group",i);_urban_road_mats.append(um)'''
 t=t.replace(o,add)
 o='mesh.surface_set_material(mesh.get_surface_count()-1,_surface_mats[i] if not mask_group.is_empty() else _mats[i])';assert t.count(o)==1
 t=t.replace(o,'mesh.surface_set_material(mesh.get_surface_count()-1,_urban_road_mats[i] if _urban_road_materials and id in URBAN_ROAD_SECTORS and i<2 and not mask_group.is_empty() else _surface_mats[i] if not mask_group.is_empty() else _mats[i])')
 f.write_text(t,encoding='utf8')
print('Opt-in urban road material installed only in isolated stage')

