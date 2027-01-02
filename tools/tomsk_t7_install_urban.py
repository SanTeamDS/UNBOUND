from pathlib import Path
import shutil
R=Path(__file__).resolve().parents[1];O=R/'build/tomsk_t7_urban';res=R/'build/tomsk_t7_patch_world/project/game/world/tomsk'
for name in ['TomskT7BuildingsUrban.t4b','TomskT7Facades.json']:shutil.copyfile(O/name,res/name)
(res/'TomskT7UrbanFacade.gdshader').write_text((R/'tools/tomsk_t7_urban_facade.gdshader').read_text('utf-8-sig'),encoding='utf8')
f=res/'TomskBuildings.gd';t=f.read_text('utf8');o='var _material:StandardMaterial3D';assert t.count(o)==1;t=t.replace(o,o+'\nvar _facade_data:Dictionary={}\nvar _facade_material:ShaderMaterial\nvar _urban:=OS.get_cmdline_user_args().has("--tomsk-t7-urban-height")')
o='\t_header_ok=_open_pack()';assert t.count(o)==1;t=t.replace(o,'''\tif _draw and _urban and OS.get_cmdline_user_args().has("--tomsk-t7-urban-facades"):
\t\tvar data:Variant=JSON.parse_string(FileAccess.get_file_as_string("res://game/world/tomsk/TomskT7Facades.json"));assert(data is Dictionary)
\t\tfor k:String in data:_facade_data[int(k)]=data[k]
\t\t_facade_material=ShaderMaterial.new();_facade_material.shader=preload("res://game/world/tomsk/TomskT7UrbanFacade.gdshader")
\t_header_ok=_open_pack()''')
o='FileAccess.open("res://game/world/tomsk/TomskT7BuildingsSupplement.t4b" if';assert t.count(o)==1;t=t.replace(o,'FileAccess.open("res://game/world/tomsk/TomskT7BuildingsUrban.t4b" if _urban else "res://game/world/tomsk/TomskT7BuildingsSupplement.t4b" if')
o='\t\t\tvar mesh:=ArrayMesh.new();mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a)\n\t\t\tmesh.surface_set_material(0,_material);e["mesh"]=mesh;_mesh_builds+=1';assert t.count(o)==1
t=t.replace(o,'''\t\t\tvar facade:Dictionary=_facade_data.get(id,{})
\t\t\tif not facade.is_empty():
\t\t\t\tvar nv:int=dec.pts.size();assert(int(facade.vertices)==nv)
\t\t\t\tvar raw:=Marshalls.base64_to_raw(str(facade.blob)).decompress(int(facade.raw_bytes),FileAccess.COMPRESSION_DEFLATE).to_float32_array()
\t\t\t\tassert(raw.size()==nv*7)
\t\t\t\tvar uv:=PackedVector2Array();var uv2:=PackedVector2Array();var color:=PackedColorArray();uv.resize(nv);uv2.resize(nv);color.resize(nv)
\t\t\t\tfor j in nv:
\t\t\t\t\tuv[j]=Vector2(raw[j*7],raw[j*7+1]);color[j]=Color(raw[j*7+2],raw[j*7+3],raw[j*7+4],1.0);uv2[j]=Vector2(raw[j*7+5],raw[j*7+6])
\t\t\t\ta[Mesh.ARRAY_TEX_UV]=uv;a[Mesh.ARRAY_TEX_UV2]=uv2;a[Mesh.ARRAY_COLOR]=color
\t\t\tvar mesh:=ArrayMesh.new();mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a)
\t\t\tmesh.surface_set_material(0,_facade_material if not facade.is_empty() else _material);e["mesh"]=mesh;_mesh_builds+=1''');f.write_text(t,encoding='utf8');print('Urban height and facade installed only in isolated stage')
