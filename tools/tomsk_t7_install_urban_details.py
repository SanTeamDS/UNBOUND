from pathlib import Path
import shutil
R=Path(__file__).resolve().parents[1];O=R/'build/tomsk_t7_urban';world=R/'build/tomsk_t7_patch_world/project/game/world';res=world/'tomsk'
for name in ['TomskT7Courtyards.json','TomskT7UrbanProps.json']:shutil.copyfile(O/name,res/name)
for src,dst in [('tomsk_t7_urban_details.gd','TomskT7UrbanDetails.gd'),('tomsk_t7_urban_fence.gdshader','TomskT7UrbanFence.gdshader')]:
 (res/dst).write_text((R/'tools'/src).read_text('utf-8-sig'),encoding='utf8')
f=world/'TomskRoaded.gd';t=f.read_text('utf8')
old='var ml_buildings=preload';assert t.count(old)==1;t=t.replace(old,'var urban_details=preload("res://game/world/tomsk/TomskT7UrbanDetails.gd").new()\n'+old)
old='add_child(ml_buildings)\n\tsuper()';assert t.count(old)==1;t=t.replace(old,'add_child(ml_buildings)\n\tadd_child(urban_details)\n\tsuper()')
old='if is_instance_valid(ml_buildings) and ml_buildings.is_inside_tree():ml_buildings.prepare_focus(tile_at(foot),tile_at(vehicle))';assert t.count(old)==1;t=t.replace(old,old+'\n\tif is_instance_valid(urban_details) and urban_details.is_inside_tree():urban_details.prepare_focus(tile_at(foot),tile_at(vehicle))')
f.write_text(t,encoding='utf8');print('Visual-only urban layers installed')
