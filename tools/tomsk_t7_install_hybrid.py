"""Hybrid T7: dense road core collision, compact shoulders and render-only road.
Two-level height lookup is opt-in and does not change any collision faces.
"""
from pathlib import Path
import shutil
ROOT=Path(__file__).resolve().parents[1];stage=ROOT/'build/tomsk_t7_patch_world';res=stage/'project/game/world/tomsk';variant=stage/'patch-core-compact'
assert (res/'TomskT7TerrainCompact.json').is_file()
p=res/'TomskT7TerrainCoreCompact.json';assert not p.exists();shutil.copyfile(variant/'TomskT7Terrain.json',p)
helper=res/'TomskT7PatchRuntime.gd';road=res/'TomskRoads.gd';t=helper.read_text('utf-8-sig')
old='"res://game/world/tomsk/TomskT7TerrainCompact.json" if OS.get_cmdline_user_args().has("--tomsk-t7-compact")'
new='"res://game/world/tomsk/TomskT7TerrainCoreCompact.json" if OS.get_cmdline_user_args().has("--tomsk-t7-core-compact") else '+old
assert t.count(old)==1;t=t.replace(old,new)
t=t.replace('const BIN:float=8.0','const BIN:float=8.0\nconst FINE:float=2.0\nvar refs_fine:Dictionary={}\nvar fast_index:=false')
t=t.replace('var data:Variant=JSON.parse_string','fast_index=OS.get_cmdline_user_args().has("--tomsk-t7-fast-index")\n\tvar data:Variant=JSON.parse_string')
t=t.replace('var spatial:Dictionary={}\n\t\tfor j','var spatial:Dictionary={}\n\t\tvar fine:Dictionary={}\n\t\tfor j')
old='var lo:=Vector2i((a.min(b).min(c)/BIN).floor())\n\t\t\tvar hi:=Vector2i((a.max(b).max(c)/BIN).floor())'
new='var low:=a.min(b).min(c)\n\t\t\tvar high:=a.max(b).max(c)\n\t\t\tvar small:bool=fast_index and maxf(high.x-low.x,high.y-low.y)<=BIN\n\t\t\tvar step:float=FINE if small else BIN\n\t\t\tvar bucket:Dictionary=fine if small else spatial\n\t\t\tvar lo:=Vector2i((low/step).floor())\n\t\t\tvar hi:=Vector2i((high/step).floor())'
assert t.count(old)==1;t=t.replace(old,new).replace('if not spatial.has(bin):spatial[bin]=[]\n\t\t\t\t\tspatial[bin].append(j)\n\t\trefs[id]=spatial','if not bucket.has(bin):bucket[bin]=[]\n\t\t\t\t\tbucket[bin].append(j)\n\t\trefs[id]=spatial\n\t\trefs_fine[id]=fine')
old='var f:PackedVector3Array=faces[id]\n\tvar spatial:Dictionary=refs[id]\n\tvar bin:=Vector2i((Vector2(p.x,p.z)/BIN).floor())\n\tfor j:int in spatial.get(bin,[]):'
new='var f:PackedVector3Array=faces[id]\n\tvar spatial:Dictionary=refs[id]\n\tvar bin:=Vector2i((Vector2(p.x,p.z)/BIN).floor())\n\tif fast_index:\n\t\tvar fine:Dictionary=refs_fine[id]\n\t\tvar h:float=_query(f,fine.get(Vector2i((Vector2(p.x,p.z)/FINE).floor()),[]),p)\n\t\tif is_finite(h):return h\n\treturn _query(f,spatial.get(bin,[]),p)\nfunc _query(f:PackedVector3Array,candidates:Array,p:Vector3)->float:\n\tfor j:int in candidates:'
assert t.count(old)==1;t=t.replace(old,new);helper.write_text(t,encoding='utf8')
t=road.read_text('utf-8-sig');old='OS.get_cmdline_user_args().has("--tomsk-t7-compact") else';new='(OS.get_cmdline_user_args().has("--tomsk-t7-compact") or OS.get_cmdline_user_args().has("--tomsk-t7-core-compact")) else';assert t.count(old)==1;road.write_text(t.replace(old,new),encoding='utf8')
print('Hybrid installed; exact road core collision, compact road skin, optional fast index')
