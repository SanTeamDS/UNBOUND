"""Install opt-in T9 on isolated T7/T8 project, preserve earlier modes."""
from pathlib import Path
import shutil,json
R=Path(__file__).resolve().parents[1];O=R/'docs/tomsk-t9-urban-fill';T8=R/'docs/tomsk-t8-city-foundation';P=R/'build/tomsk_t7_patch_world/project';res=P/'game/world/tomsk'
for n in ('TomskT9Green.png','TomskT9GreenMobile.png','TomskT9VergeTint.png','TomskT9VergeTintMobile.png','TomskT9Cells.pack','TomskT9Cells.index.json','TomskT9UrbanFill.gd'):shutil.copyfile(O/n,res/n)
a=res/'t9assets';a.mkdir(exist_ok=True)
for f in (O/'assets/glb').glob('*.glb'):shutil.copyfile(f,a/f.name)
s=(T8/'TomskT8CityRelief.gdshader').read_text('utf8');key='uniform sampler2D city_landcover : filter_linear, repeat_disable;';assert s.count(key)==1;s=s.replace(key,key+'\nuniform sampler2D city_t9_green : filter_linear, repeat_disable;\nuniform sampler2D city_t9_verge : filter_linear, repeat_disable;')
key='            // Confirmed source area material only; no duplicate support polygon.';assert s.count(key)==1;s=s.replace(key,'''            // T9 additional cover (ESA WorldCover, Meta/WRI canopy, proposed verges), never collidable.
            float g9=max(texture(city_t9_green,city_uv).r,texture(city_t9_verge,city_uv).r)*(1.-damp);
            if(g9>.002){
                vec3 grass9=city_sample(city_grass,world_xz,2.,8.,city_dx,city_dy);
                grass9=mix(grass9,grass9*vec3(.62,1.08,.54),.84);
                ALBEDO=mix(ALBEDO,grass9,clamp(g9,0.,1.));
                ROUGHNESS=mix(ROUGHNESS,.92,g9);
            }
'''+key);(O/'TomskT9CityRelief.gdshader').write_text(s,encoding='utf8');(res/'TomskT9CityRelief.gdshader').write_text(s,encoding='utf8')
f=res.parent/'TomskFlat.gd';t=f.read_text('utf8');old='load("res://game/world/tomsk/TomskT8CityRelief.gdshader" if OS.get_cmdline_user_args().has("--tomsk-t8-city-surfaces") else "res://game/world/tomsk/TomskT7CityRelief.gdshader")'
if 'TomskT9CityRelief.gdshader' not in t:
 assert t.count(old)==1;t=t.replace(old,'load("res://game/world/tomsk/TomskT9CityRelief.gdshader" if OS.get_cmdline_user_args().has("--tomsk-t9-urban-fill") else ("res://game/world/tomsk/TomskT8CityRelief.gdshader" if OS.get_cmdline_user_args().has("--tomsk-t8-city-surfaces") else "res://game/world/tomsk/TomskT7CityRelief.gdshader"))')
 key='\t\t\t_material.set_shader_parameter("city_surface_loose",load("res://game/world/tomsk/TomskT7CityGravel.png"))';assert t.count(key)==1
 t=t.replace(key,key+'\n\t\t\tif OS.get_cmdline_user_args().has("--tomsk-t9-urban-fill"):\n\t\t\t\t_material.set_shader_parameter("city_t9_green",ImageTexture.create_from_image(Image.load_from_file("res://game/world/tomsk/TomskT9GreenMobile.png" if city_mobile else "res://game/world/tomsk/TomskT9Green.png")))');f.write_text(t,encoding='utf8')
f=res.parent/'TomskFlat.gd';t=f.read_text('utf8');key='\t\t\t\t_material.set_shader_parameter("city_t9_green",ImageTexture.create_from_image(Image.load_from_file("res://game/world/tomsk/TomskT9GreenMobile.png" if city_mobile else "res://game/world/tomsk/TomskT9Green.png")))'
if 'city_t9_verge' not in t:
 assert t.count(key)==1;t=t.replace(key,key+'\n\t\t\t\t_material.set_shader_parameter("city_t9_verge",ImageTexture.create_from_image(Image.load_from_file("res://game/world/tomsk/TomskT9VergeTintMobile.png" if city_mobile else "res://game/world/tomsk/TomskT9VergeTint.png")))');f.write_text(t,encoding='utf8')
f=res.parent/'TomskRoaded.gd';t=f.read_text('utf8');
if 'var urban_fill:Node3D' not in t:
 key='var roads:Roads';assert t.count(key)==1;t=t.replace(key,key+'\nvar urban_fill:Node3D')
 key='\tadd_child(urban_details)\n\tsuper()';assert t.count(key)==1;t=t.replace(key,'\tadd_child(urban_details)\n\tif OS.get_cmdline_user_args().has("--tomsk-t9-urban-fill"):\n\t\turban_fill=load("res://game/world/tomsk/TomskT9UrbanFill.gd").new()\n\t\tadd_child(urban_fill)\n\tsuper()')
 key='\tif is_instance_valid(urban_details) and urban_details.is_inside_tree():urban_details.prepare_focus(tile_at(foot),tile_at(vehicle))';assert t.count(key)==1;t=t.replace(key,key+'\n\tif is_instance_valid(urban_fill) and urban_fill.is_inside_tree():urban_fill.prepare_focus(foot,vehicle)');f.write_text(t,encoding='utf8')
print('T9 installed: independent mode, data, shader, vegetation and licensed assets')

