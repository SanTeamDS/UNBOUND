"""Optional QA district lazy index and PC emulation of existing mobile budgets.
Does not alter collision faces, graph, physics or ordinary T6 behaviour.
"""
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1];world=ROOT/'build/tomsk_t7_patch_world/project/game/world';res=world/'tomsk'
p=res/'TomskT7PatchRuntime.gd';t=p.read_text('utf8');t=t.replace('var fast_index:=false','var fast_index:=false\nvar lazy_index:=false\nvar index_order:Array[int]=[]\nvar index_build_us:Array[int]=[]');t=t.replace('fast_index=OS.get_cmdline_user_args().has("--tomsk-t7-fast-index")','fast_index=OS.get_cmdline_user_args().has("--tomsk-t7-fast-index")\n\tlazy_index=OS.get_cmdline_user_args().has("--tomsk-t7-lazy-index")')
start=t.index('\t\tvar spatial:Dictionary={}');end=t.index('\tif OS.get_cmdline_user_args().has("--tomsk-t7-visual-compact")',start);body=t[start:end]
# Dedent block from inside the sector load loop into a standalone function.
lines=[line[1:] if line.startswith('\t') else line for line in body.splitlines()];body='\n'.join(lines)+'\n';body=body.replace('for j in range(0,count,3):','for j in range(0,points.size(),3):')
t=t[:start]+'\t\tif not lazy_index:_build_index(id)\n'+t[end:]
anchor='func height_at(id:int,p:Vector3)->float:'
new='''func _build_index(id:int)->void:
\tvar start:=Time.get_ticks_usec()
\tvar points:PackedVector3Array=faces[id]
'''+body+'''\tindex_build_us.append(Time.get_ticks_usec()-start)
func warm_sector(id:int)->void:
\tif not faces.has(id) or not lazy_index:return
\tif not refs.has(id):_build_index(id)
\tindex_order.erase(id);index_order.append(id)
\tvar limit:=3 if OS.has_feature("mobile") or OS.get_cmdline_user_args().has("--tomsk-t7-mobile-budget") else 6
\twhile index_order.size()>limit:
\t\tvar old:int=index_order.pop_front();refs.erase(old);refs_fine.erase(old)
func height_at(id:int,p:Vector3)->float:
\tif lazy_index:warm_sector(id)'''
assert t.count(anchor)==1;t=t.replace(anchor,new);p.write_text(t,encoding='utf8')
p=world/'TomskRoaded.gd';t=p.read_text('utf8');old='func prepare_focus(foot:Vector3,vehicle:Vector3)->void:\n\tsuper(foot,vehicle)';new='''func prepare_focus(foot:Vector3,vehicle:Vector3)->void:
\tif _t7_patch.lazy_index:
\t\tvar f:=tile_at(foot);var v:=tile_at(vehicle)
\t\t_t7_patch.warm_sector(f.y*COLS+f.x);_t7_patch.warm_sector(v.y*COLS+v.x)
\tsuper(foot,vehicle)''';assert t.count(old)==1;p.write_text(t.replace(old,new),encoding='utf8')
# Match existing terrain/road/building mobile policies on PC for renderer QA.
for p in (world/'TomskFlat.gd',world/'TomskIsland.gd',res/'TomskRoads.gd',res/'TomskBuildings.gd'):
 t=p.read_text('utf8');old='OS.has_feature("mobile")';assert old in t;t=t.replace(old,'(OS.has_feature("mobile") or OS.get_cmdline_user_args().has("--tomsk-t7-mobile-budget"))');p.write_text(t,encoding='utf8')
print('Lazy height index and explicit mobile budget test mode installed only in isolate')
