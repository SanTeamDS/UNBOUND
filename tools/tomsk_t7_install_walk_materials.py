from pathlib import Path
import shutil
R=Path(__file__).resolve().parents[1];O=R/'build/tomsk_t7_pedestrian';res=R/'build/tomsk_t7_patch_world/project/game/world/tomsk'
for src,dst in [(O/'walk-materials.json',res/'TomskT7WalkMaterials.json'),(R/'tools/tomsk_t7_walk_surface.gdshader',res/'TomskT7WalkSurface.gdshader')]:
 dst.write_text(src.read_text('utf-8-sig'),encoding='utf8')
for name in ['Gravel','Earth','Concrete','Grass']:shutil.copyfile(O/'path-material-assets'/(name.lower()+'.png'),res/('TomskT7'+name+'.png'))
f=res/'TomskRoads.gd';t=f.read_text('utf8')
old='var _surface_masks:Dictionary={}';assert t.count(old)==1;t=t.replace(old,old+'\nvar _walk_surface:=OS.get_cmdline_user_args().has("--tomsk-t7-walk-materials")')
old='if OS.get_cmdline_user_args().has("--tomsk-t7-materials"):';assert t.count(old)==1;t=t.replace(old,'if _walk_surface or OS.get_cmdline_user_args().has("--tomsk-t7-materials"):')
old='"res://game/world/tomsk/TomskT7MaterialsContinuous.json" if';assert t.count(old)==1;t=t.replace(old,'"res://game/world/tomsk/TomskT7WalkMaterials.json" if _walk_surface else "res://game/world/tomsk/TomskT7MaterialsContinuous.json" if')
old='m.shader=preload("res://game/world/tomsk/TomskT7Surface.gdshader")';assert t.count(old)==1;t=t.replace(old,'m.shader=preload("res://game/world/tomsk/TomskT7WalkSurface.gdshader") if _walk_surface else preload("res://game/world/tomsk/TomskT7Surface.gdshader")')
old='\t\t\t_surface_mats.append(m)';assert t.count(old)==1
extra='\t\t\tif _walk_surface:\n'+''.join('\t\t\t\tm.set_shader_parameter("'+n.lower()+'_tex",preload("res://game/world/tomsk/TomskT7'+n+'.png"))\n' for n in ['Gravel','Earth','Concrete','Grass'])
t=t.replace(old,extra+old)
old='''\t\t\tvar bytes:=Marshalls.base64_to_raw(str(mask_group.blob)).decompress(pts.size()*2,FileAccess.COMPRESSION_DEFLATE)
\t\t\tassert(bytes.size()==pts.size()*2)
\t\t\tvar colors:=PackedColorArray();colors.resize(pts.size())
\t\t\tfor j in pts.size():colors[j]=Color(float(bytes[2*j])/255.0,float(bytes[2*j+1])/255.0,0.0,1.0)
\t\t\ta[Mesh.ARRAY_COLOR]=colors'''
new='''\t\t\tvar stride:=6 if _walk_surface else 2
\t\t\tvar bytes:=Marshalls.base64_to_raw(str(mask_group.blob)).decompress(pts.size()*stride,FileAccess.COMPRESSION_DEFLATE)
\t\t\tassert(bytes.size()==pts.size()*stride)
\t\t\tvar colors:=PackedColorArray();colors.resize(pts.size())
\t\t\tif _walk_surface:
\t\t\t\tvar extras:=PackedVector2Array();extras.resize(pts.size())
\t\t\t\tfor j in pts.size():
\t\t\t\t\tcolors[j]=Color(float(bytes[6*j])/255.0,float(bytes[6*j+1])/255.0,float(bytes[6*j+2])/255.0,float(bytes[6*j+3])/255.0)
\t\t\t\t\textras[j]=Vector2(float(bytes[6*j+4])/255.0,float(bytes[6*j+5])/255.0)
\t\t\t\ta[Mesh.ARRAY_TEX_UV2]=extras
\t\t\telse:
\t\t\t\tfor j in pts.size():colors[j]=Color(float(bytes[2*j])/255.0,float(bytes[2*j+1])/255.0,0.0,1.0)
\t\t\ta[Mesh.ARRAY_COLOR]=colors'''
assert t.count(old)==1;t=t.replace(old,new);f.write_text(t,encoding='utf8');print('Installed 6-channel visual surface masks only')
