"""Install original tag-based material prototype on existing road mesh vertices.
No duplicate road mesh, no collision changes; source review colors preserved
outside explicitly tagged accepted asphalt/paving polygons.
"""
from pathlib import Path
import shutil,sys,json
ROOT=Path(__file__).resolve().parents[1];stage=ROOT/'build/tomsk_t7_patch_world';res=stage/'project/game/world/tomsk';detail=stage/('district-details-'+sys.argv[1]);assets=stage/'district-material-assets';assert (detail/'materials.json').is_file() and (assets/'sources.json').is_file()
for src,dst in [(detail/'materials.json',res/'TomskT7Materials.json'),(ROOT/'tools/tomsk_t7_surface.gdshader',res/'TomskT7Surface.gdshader'),(assets/'asphalt.png',res/'TomskT7Asphalt.png'),(assets/'paving_stones.png',res/'TomskT7Paving.png')]:assert not dst.exists();shutil.copyfile(src,dst)
f=res/'TomskRoads.gd';t=f.read_text('utf8');old='var _mats:Array[StandardMaterial3D]=[]';assert t.count(old)==1;t=t.replace(old,old+'\nvar _surface_masks:Dictionary={}\nvar _surface_mats:Array[ShaderMaterial]=[]')
old='\t_ready_mesh=_open_mesh();_ready_graph=_open_graph()';new='''\tif OS.get_cmdline_user_args().has("--tomsk-t7-materials"):
\t\tvar masks:Variant=JSON.parse_string(FileAccess.get_file_as_string("res://game/world/tomsk/TomskT7Materials.json"));assert(masks is Dictionary)
\t\tfor k:String in masks:_surface_masks[int(k)]=masks[k]
\t\tfor i in GROUPS:
\t\t\tvar m:=ShaderMaterial.new();m.shader=preload("res://game/world/tomsk/TomskT7Surface.gdshader")
\t\t\tm.set_shader_parameter("base_color",_mats[i].albedo_color)
\t\t\tm.set_shader_parameter("asphalt_tex",preload("res://game/world/tomsk/TomskT7Asphalt.png"))
\t\t\tm.set_shader_parameter("paving_tex",preload("res://game/world/tomsk/TomskT7Paving.png"))
\t\t\t_surface_mats.append(m)
\t_ready_mesh=_open_mesh();_ready_graph=_open_graph()''';assert t.count(old)==1;t=t.replace(old,new)
old='\t\tmesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a)\n\t\tmesh.surface_set_material(mesh.get_surface_count()-1,_mats[i])';new='''\t\tvar mask_group:Dictionary=_surface_masks.get(id,{}).get(str(i),{})
\t\tif not mask_group.is_empty():
\t\t\tassert(int(mask_group.vertices)==pts.size())
\t\t\tvar bytes:=Marshalls.base64_to_raw(str(mask_group.blob)).decompress(pts.size()*2,FileAccess.COMPRESSION_DEFLATE)
\t\t\tassert(bytes.size()==pts.size()*2)
\t\t\tvar colors:=PackedColorArray();colors.resize(pts.size())
\t\t\tfor j in pts.size():colors[j]=Color(float(bytes[2*j])/255.0,float(bytes[2*j+1])/255.0,0.0,1.0)
\t\t\ta[Mesh.ARRAY_COLOR]=colors
\t\tmesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a)
\t\tmesh.surface_set_material(mesh.get_surface_count()-1,_surface_mats[i] if not mask_group.is_empty() else _mats[i])''';assert t.count(old)==1;t=t.replace(old,new);f.write_text(t,encoding='utf8');print('Source material masks and original shader installed')
