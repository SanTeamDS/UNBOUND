"""Install isolated T8 source-surface material; previous T7 modes stay identical."""
from pathlib import Path
import shutil,json,sys
import numpy as np
import cv2
from PIL import Image
R=Path(__file__).resolve().parents[1];O=R/'docs/tomsk-t8-city-foundation';B=R/'build/tomsk_t7_patch_world/project';res=B/'game/world/tomsk'
for n in ('TomskT8CitySurfaces.png','TomskT8CitySurfacesMobile.png'):shutil.copyfile(O/n,res/n)
s=(R/'build/tomsk_t7_city_materials/TomskT7CityRelief.gdshader').read_text('utf8')
key='uniform sampler2D city_landcover : filter_linear, repeat_disable;';assert s.count(key)==1
s=s.replace(key,key+'''\nuniform sampler2D city_surface_mask : filter_linear, repeat_disable;
uniform sampler2D city_surface_hard : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D city_surface_loose : source_color, filter_linear_mipmap_anisotropic, repeat_enable;''')
end='\t\t}\n\t}\n}';assert s.rstrip().endswith(end)
s=s.rstrip()[:-len(end)]+'''            // Confirmed source area material only; no duplicate support polygon.
            vec3 sm=texture(city_surface_mask,city_uv).rgb;
            float hard=clamp(sm.r,0.,1.);float loose=clamp(sm.g,0.,1.)*(1.-hard);float unknown=clamp(sm.b,0.,1.)*(1.-hard-loose);
            float surf_amount=clamp(hard+loose+unknown,0.,1.)*(1.-damp);
            if(surf_amount>.002){
                vec3 paving=city_sample(city_surface_hard,world_xz,3.8,12.,city_dx,city_dy);
                vec3 aggregate=city_sample(city_surface_loose,world_xz,2.4,8.,city_dx,city_dy);
                vec3 neutral=mix(paving,aggregate,.55);
                vec3 surface_rgb=(paving*hard+aggregate*loose+neutral*unknown)/max(.001,hard+loose+unknown);
                ALBEDO=mix(ALBEDO,surface_rgb,surf_amount);
                ROUGHNESS=mix(ROUGHNESS,.91,surf_amount);
                AO=mix(AO,1.,surf_amount);
            }
'''+end+'\n'
def specialize(shader):
    # Godot 4.8 forbids one sampler parameter from being called with uniforms
    # whose filter/repeat/source-color hints differ. Keep the same math but
    # compile separately for colour, normal and scalar material data.
    start=shader.index('vec3 city_sample(sampler2D');stop=shader.index('\n}',start)+2;fn=shader[start:stop]
    shader=shader[:stop]+'\n'+fn.replace('city_sample(','city_sample_normal(')+'\n'+fn.replace('city_sample(','city_sample_arm(')+shader[stop:]
    for tex in ('city_grass_normal','city_sparse_normal','asphalt_normal'):shader=shader.replace('city_sample('+tex+',','city_sample_normal('+tex+',')
    for tex in ('city_grass_arm','city_sparse_arm','asphalt_arm'):shader=shader.replace('city_sample('+tex+',','city_sample_arm('+tex+',')
    return shader
s=specialize(s)
road=specialize((R/'tools/tomsk_t7_city_road.gdshader').read_text('utf8'))
(O/'TomskT8CityRoad.gdshader').write_text(road,encoding='utf8');(res/'TomskT8CityRoad.gdshader').write_text(road,encoding='utf8')
roadscript=res/'TomskRoads.gd';rt=roadscript.read_text('utf8');old='load("res://game/world/tomsk/TomskT7CityRoad.gdshader")'
if 'TomskT8CityRoad.gdshader' not in rt:
    assert rt.count(old)==1
    rt=rt.replace(old,'load("res://game/world/tomsk/TomskT8CityRoad.gdshader" if OS.get_cmdline_user_args().has("--tomsk-t8-city-surfaces") else "res://game/world/tomsk/TomskT7CityRoad.gdshader")');roadscript.write_text(rt,encoding='utf8')
(O/'TomskT8CityRelief.gdshader').write_text(s,encoding='utf8');(res/'TomskT8CityRelief.gdshader').write_text(s,encoding='utf8')
f=res.parent/'TomskFlat.gd';s=f.read_text('utf8');key='\t\t\t_material.set_shader_parameter(pair[0],load("res://game/world/tomsk/TomskT7City"+str(pair[1])+".png"))'
if 'TomskT8CityRelief.gdshader' not in s:
    assert s.count(key)==1
    block='''
        if OS.get_cmdline_user_args().has("--tomsk-t8-city-surfaces"):
            _material.shader=load("res://game/world/tomsk/TomskT8CityRelief.gdshader")
            _material.set_shader_parameter("city_landcover",load("res://game/world/tomsk/TomskT7CityLandcoverMobile.png" if city_mobile else "res://game/world/tomsk/TomskT7CityLandcover.png"))
            for pair:Array in [["city_grass","GrassDiffuse"],["city_grass_normal","GrassNormal"],["city_grass_arm","GrassARM"],["city_sparse","SparseDiffuse"],["city_sparse_normal","SparseNormal"],["city_sparse_arm","SparseARM"]]:
                _material.set_shader_parameter(pair[0],load("res://game/world/tomsk/TomskT7City"+str(pair[1])+".png"))
            _material.set_shader_parameter("city_surface_mask",ImageTexture.create_from_image(Image.load_from_file("res://game/world/tomsk/TomskT8CitySurfacesMobile.png" if city_mobile else "res://game/world/tomsk/TomskT8CitySurfaces.png")))
            _material.set_shader_parameter("city_surface_hard",load("res://game/world/tomsk/TomskT7CityAsphaltDiffuse.png"))
            _material.set_shader_parameter("city_surface_loose",load("res://game/world/tomsk/TomskT7CityGravel.png"))'''
    block='\n'.join('\t'*((len(line)-len(line.lstrip(' ')))//4)+line.lstrip(' ') for line in block.split('\n'))
    s=s.replace(key,key+block);f.write_text(s,encoding='utf8')
# Do not even compile the inherited T7 shader on T8 startup. Road selection is
# already conditional; choose the terrain shader before constructing the material.
s=f.read_text('utf8');old='load("res://game/world/tomsk/TomskT7CityRelief.gdshader")'
if old in s:
    s=s.replace(old,'load("res://game/world/tomsk/TomskT8CityRelief.gdshader" if OS.get_cmdline_user_args().has("--tomsk-t8-city-surfaces") else "res://game/world/tomsk/Tomsk7CityRelief.gdshader")'.replace('Tomsk7City','TomskT7City'))
    s=s.replace('\t\t\t_material.shader=load("res://game/world/tomsk/TomskT8CityRelief.gdshader")\n','');f.write_text(s,encoding='utf8')
# Visual QA script and candidate locations from maximum-inscribed raster samples.
f0=R/'tools/tomsk_t7_city_material_test.gd';t=f0.read_text('utf-8-sig');key='terrain_shader.ends_with("TomskT7CityRelief.gdshader")';assert t.count(key)==1;t=t.replace(key,'terrain_shader.ends_with("TomskT8CityRelief.gdshader")');t=t.replace('TomskT7CityRoad.gdshader','TomskT8CityRoad.gdshader');t=t.replace('  if city:check(terrain_shader.ends_with', '  if city:check(t._material.get_shader_parameter("city_surface_mask") is Texture2D,"T8 surface mask loaded")\n  if city:check(terrain_shader.ends_with')
(O/'TomskT8CityMaterialTest.gd').write_text(t,encoding='utf8');(B/'tests/integration/TomskT8CityMaterialTest.gd').write_text(t,encoding='utf8')
fixture=json.loads((R/'build/tomsk_t7_city_materials/material-render-fixture.json').read_text('utf8'));m=np.asarray(Image.open(O/'TomskT8CitySurfaces.png'));dim=np.array([19827.137455,21293.931121]);n=m.shape[0]
for i in range(3):
 d=cv2.distanceTransform((m[:,:,i]>0).astype(np.uint8),cv2.DIST_L2,3);z,x=np.unravel_index(np.argmax(d),d.shape)
 if d[z,x]<1:continue
 q=((np.array([x+.5,z+.5])/n-.5)*dim).tolist();fixture.append({'name':['mapped_hard','mapped_loose','neutral_parking'][i],'kind':'source_surface','xz':q,'yaw':0.3,'camera_height':3.2,'interior_pixels':float(d[z,x])})
(O/'surface-material-fixture.json').write_text(json.dumps(fixture,indent=2),encoding='utf8');print('Installed T8 shader and',len(fixture),'visual fixtures')



