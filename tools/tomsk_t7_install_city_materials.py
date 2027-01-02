"""Install whole-city texture system only in isolated T7; existing mode preserved."""
from pathlib import Path
import shutil
R=Path(__file__).resolve().parents[1];O=R/'build/tomsk_t7_city_materials';res=R/'build/tomsk_t7_patch_world/project/game/world/tomsk'
for name,file in [('Asphalt','asphalt_01'),('Grass','leafy_grass'),('Sparse','sparse_grass')]:
 for suff,n in [('Diffuse','diff'),('Normal','nor_gl'),('ARM','arm')]:
  shutil.copyfile(O/f'{file}_{n}.png',res/f'TomskT7City{name}{suff}.png')
for name in ('Paving','Gravel','Earth','Concrete'):
 shutil.copyfile(res/f'TomskT7{name}.png',res/f'TomskT7City{name}.png')
shutil.copyfile(res/'GroundNoise.png',res/'TomskT7CityMacro.png')
for name in ('TomskT7CityLandcover.png','TomskT7CityLandcoverMobile.png','TomskT7CityRoadMasks.json','TomskT7CityRelief.gdshader'):
 shutil.copyfile(O/name,res/name)
(res/'TomskT7CityRoad.gdshader').write_text((R/'tools/tomsk_t7_city_road.gdshader').read_text('utf-8-sig'),encoding='utf8')
f=res.parent/'TomskFlat.gd';t=f.read_text('utf8')
if 'TomskT7CityRelief.gdshader' not in t:
 o='\t_material.shader = SHADER';assert t.count(o)==1
 add='''\t_material.shader = SHADER
\tif OS.get_cmdline_user_args().has("--tomsk-t7-city-materials"):
\t\t_material.shader=load("res://game/world/tomsk/TomskT7CityRelief.gdshader")
\t\tvar city_mobile:=OS.has_feature("mobile") or RenderingServer.get_current_rendering_method()=="mobile" or OS.get_cmdline_user_args().has("--tomsk-t7-mobile-budget")
\t\t_material.set_shader_parameter("city_landcover",load("res://game/world/tomsk/TomskT7CityLandcoverMobile.png" if city_mobile else "res://game/world/tomsk/TomskT7CityLandcover.png"))
\t\tfor pair:Array in [["city_grass","GrassDiffuse"],["city_grass_normal","GrassNormal"],["city_grass_arm","GrassARM"],["city_sparse","SparseDiffuse"],["city_sparse_normal","SparseNormal"],["city_sparse_arm","SparseARM"]]:
\t\t\t_material.set_shader_parameter(pair[0],load("res://game/world/tomsk/TomskT7City"+str(pair[1])+".png"))'''
 t=t.replace(o,add);f.write_text(t,encoding='utf8')
f=res/'TomskRoads.gd';t=f.read_text('utf8')
if 'var _city_road_materials:=' not in t:
 o='var _urban_road_mats:Array[ShaderMaterial]=[]';assert t.count(o)==1
 t=t.replace(o,o+'\nvar _city_road_materials:=OS.get_cmdline_user_args().has("--tomsk-t7-city-materials") and OS.get_cmdline_user_args().has("--tomsk-t7-walk-materials") and OS.get_cmdline_user_args().has("--tomsk-t7-district-opt")\nvar _city_road_mats:Array[ShaderMaterial]=[]\nvar _city_generic_mats:Array[ShaderMaterial]=[]')
 o='"res://game/world/tomsk/TomskT7UrbanRoadMasks.json" if _urban_road_materials else';assert t.count(o)==1;t=t.replace(o,'"res://game/world/tomsk/TomskT7CityRoadMasks.json" if _city_road_materials else '+o)
 o='\t\t\t_surface_mats.append(m)';assert t.count(o)==1
 add='''\t\t\t_surface_mats.append(m)
\t\t\tif _city_road_materials and _draw:
\t\t\t\tvar cm:=ShaderMaterial.new();cm.shader=load("res://game/world/tomsk/TomskT7CityRoad.gdshader")
\t\t\t\tfor pair:Array in [["asphalt_tex","AsphaltDiffuse"],["asphalt_normal","AsphaltNormal"],["asphalt_arm","AsphaltARM"],["paving_tex","Paving"],["gravel_tex","Gravel"],["earth_tex","Earth"],["concrete_tex","Concrete"],["grass_tex","GrassDiffuse"],["macro_noise","Macro"]]:
\t\t\t\t\tcm.set_shader_parameter(pair[0],load("res://game/world/tomsk/TomskT7City"+str(pair[1])+".png"))
\t\t\t\tcm.set_shader_parameter("road_group",i);cm.set_shader_parameter("use_source_mask",true);_city_road_mats.append(cm)
\t\t\t\tvar gm:=cm.duplicate() as ShaderMaterial;gm.set_shader_parameter("use_source_mask",false);_city_generic_mats.append(gm)'''
 t=t.replace(o,add)
 o='mesh.surface_set_material(mesh.get_surface_count()-1,_urban_road_mats[i] if';assert t.count(o)==1;t=t.replace(o,'mesh.surface_set_material(mesh.get_surface_count()-1,(_city_generic_mats[i] if mask_group.is_empty() else _city_road_mats[i]) if _city_road_materials and i<2 else _urban_road_mats[i] if')
 f.write_text(t,encoding='utf8')
print('City materials optional install complete. Import, enable texture mips, reimport.')

