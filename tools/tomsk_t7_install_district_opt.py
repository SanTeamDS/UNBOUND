"""Install an additional district Nakhimova-optimized variant; keep r075.
Requires --tomsk-t7-district alongside the new flag (same seven sectors).
"""
from pathlib import Path
import shutil,sys,json
ROOT=Path(__file__).resolve().parents[1];stage=ROOT/'build/tomsk_t7_patch_world';res=stage/'project/game/world/tomsk';variant=stage/'patch-district-opt';assert (variant/'report.json').is_file()
for src,dst in [('TomskT7Terrain.json','TomskT7TerrainDistrictOpt.json'),('TomskT7TerrainVisual.json','TomskT7TerrainDistrictOptVisual.json'),('TomskT7Roads.t5r','TomskT7RoadsDistrictOpt.t5r')]:
 p=res/dst;assert not p.exists();shutil.copyfile(variant/src,p)
f=res/'TomskT7PatchRuntime.gd';t=f.read_text('utf8');old='"res://game/world/tomsk/TomskT7TerrainDistrictR075.json" if OS.get_cmdline_user_args().has("--tomsk-t7-district-r075")';assert t.count(old)==1;t=t.replace(old,'"res://game/world/tomsk/TomskT7TerrainDistrictOpt.json" if OS.get_cmdline_user_args().has("--tomsk-t7-district-opt") else '+old);old='"res://game/world/tomsk/TomskT7TerrainDistrictR075Visual.json" if OS.get_cmdline_user_args().has("--tomsk-t7-district-r075")';assert t.count(old)==1;t=t.replace(old,'"res://game/world/tomsk/TomskT7TerrainDistrictOptVisual.json" if OS.get_cmdline_user_args().has("--tomsk-t7-district-opt") else '+old);f.write_text(t,encoding='utf8')
f=res/'TomskRoads.gd';t=f.read_text('utf8');old='path="res://game/world/tomsk/TomskT7RoadsDistrictR075.t5r" if OS.get_cmdline_user_args().has("--tomsk-t7-district-r075")';assert t.count(old)==1;t=t.replace(old,'path="res://game/world/tomsk/TomskT7RoadsDistrictOpt.t5r" if OS.get_cmdline_user_args().has("--tomsk-t7-district-opt") else "res://game/world/tomsk/TomskT7RoadsDistrictR075.t5r" if OS.get_cmdline_user_args().has("--tomsk-t7-district-r075")');f.write_text(t,encoding='utf8');print('Nakhimova optimized variant installed')
