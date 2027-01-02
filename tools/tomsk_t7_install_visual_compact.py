"""Optional render-only compact terrain/road in isolated T7; no physical face edits."""
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1];world=ROOT/'build/tomsk_t7_patch_world/project/game/world';res=world/'tomsk'
p=res/'TomskT7PatchRuntime.gd';t=p.read_text('utf8');t=t.replace('var refs_fine:Dictionary={}','var refs_fine:Dictionary={}\nvar visual_faces:Dictionary={}')
old='\t\trefs_fine[id]=fine\nfunc height_at'
new='''\t\trefs_fine[id]=fine
\tif OS.get_cmdline_user_args().has("--tomsk-t7-visual-compact") and DisplayServer.get_name()!="headless":
\t\tvar vis:Variant=JSON.parse_string(FileAccess.get_file_as_string("res://game/world/tomsk/TomskT7TerrainCompact.json"))
\t\tassert(vis is Dictionary and vis.size()==2)
\t\tfor key:String in vis:
\t\t\tvar count:=int(vis[key].count)
\t\t\tvar bytes:=Marshalls.base64_to_raw(str(vis[key].blob)).decompress(count*12,FileAccess.COMPRESSION_DEFLATE).to_float32_array()
\t\t\tassert(bytes.size()==count*3 and count%3==0)
\t\t\tvar points:=PackedVector3Array();points.resize(count)
\t\t\tfor j in count:points[j]=Vector3(bytes[j*3],bytes[j*3+1],bytes[j*3+2])
\t\t\tvisual_faces[int(key)]=points
func height_at'''
assert t.count(old)==1;p.write_text(t.replace(old,new),encoding='utf8')
p=world/'TomskFlat.gd';t=p.read_text('utf8');old='points.append_array(_sector_faces(id))';assert t.count(old)==1;t=t.replace(old,'points.append_array(_visual_sector_faces(id))');anchor='func _sector_faces(id: int) -> PackedVector3Array:';assert t.count(anchor)==1;t=t.replace(anchor,'func _visual_sector_faces(id: int) -> PackedVector3Array:\n\treturn _sector_faces(id)\n\n'+anchor);p.write_text(t,encoding='utf8')
p=world/'TomskRoaded.gd';t=p.read_text('utf8');anchor='func _sector_faces(id:int)->PackedVector3Array:';assert t.count(anchor)==1;t=t.replace(anchor,'func _visual_sector_faces(id:int)->PackedVector3Array:\n\tif _t7_patch.visual_faces.has(id):return _t7_patch.visual_faces[id]\n\treturn _sector_faces(id)\n'+anchor);p.write_text(t,encoding='utf8')
p=res/'TomskRoads.gd';t=p.read_text('utf8');old='or OS.get_cmdline_user_args().has("--tomsk-t7-core-compact")) else';new='or OS.get_cmdline_user_args().has("--tomsk-t7-core-compact") or OS.get_cmdline_user_args().has("--tomsk-t7-visual-compact")) else';assert t.count(old)==1;p.write_text(t.replace(old,new),encoding='utf8')
print('Render-only compact mode installed in isolated copy')
