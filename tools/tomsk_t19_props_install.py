"""Install T19 prop library and localized, flag-gated T9/T11 replacements.
Production main checkout is never a valid destination. Exact source hooks
fail explicitly if upstream changed; no wholesale T9 replacement (T17 safe).
"""
from pathlib import Path
import argparse,shutil,re
ROOT=Path(__file__).resolve().parents[1]
def once(s,old,new,name):
 if s.count(old)!=1:raise RuntimeError('T19 integration anchor not unique: '+name)
 return s.replace(old,new,1)
def patch9(s):
 if 'T19PropLibrary' in s:return s
 s=once(s,'extends Node3D','extends Node3D\nconst T19PropLibrary=preload("res://game/world/tomsk/t19/TomskT19Props.gd")','t9 header')
 old='\t\tvar basename:String=files[k];var m:=load_glb(ASSET+basename+".glb")'
 new='''		var basename:String=files[k]
		var m:ArrayMesh
		if RuntimeFlags.args().has("--tomsk-t19-props"):
			m=T19PropLibrary.mesh(k,false)
			var far:=T19PropLibrary.mesh(k,true)
			if far!=null:asset_mesh[k+":far"]=far
		if m==null:m=load_glb(ASSET+basename+".glb")'''
 s=once(s,old,new,'t9 asset loader')
 # Preserve T17's plant mesh_key expression, even if it is now different.
 mm=list(re.finditer(r'^\t\tvar mesh_key.*$',s,re.M))
 if len(mm)!=1:raise RuntimeError('T19 T9 mesh_key hook is not unique')
 at=mm[0].end()
 s=s[:at]+'\n\t\tif tier>0 and asset_mesh.has(kind+":far"):mesh_key=kind+":far"'+s[at:]
 return s
def patch11(s):
 if 'T19PropLibrary' in s:return s
 s=once(s,'extends Node3D','extends Node3D\nconst T19PropLibrary=preload("res://game/world/tomsk/t19/TomskT19Props.gd")','t11 header')
 a='\tfor k: String in ["signal","give_way","stop","stop_marker","bus_shelter"]:models[k]=make_model(k)'
 b='''	for k: String in ["signal","give_way","stop","stop_marker","bus_shelter"]:
		if args.has("--tomsk-t19-props"):
			models[k]=T19PropLibrary.mesh(k,false)
			models[k+":far"]=T19PropLibrary.mesh(k,true)
		else:models[k]=make_model(k)'''
 s=once(s,a,b,'t11 model init')
 s=once(s,'mm.mesh=models[k];mm.instance_count','mm.mesh=_t19_mesh(k,key);mm.instance_count','t11 model select')
 a='\tqueue.sort_custom(func(a:String,b:String)->bool:return minf(cell_distance(a,foot),cell_distance(a,other))<minf(cell_distance(b,foot),cell_distance(b,other)))'
 b=a+'''
	if RuntimeFlags.args().has("--tomsk-t19-props"):
		for key:String in active:
			for n:Node in active[key].get_children():
				if n is MultiMeshInstance3D:
					var desired:Mesh=_t19_mesh(str(n.name),key)
					if n.multimesh.mesh!=desired:n.multimesh.mesh=desired
func _t19_mesh(k:String,key:String)->Mesh:
	if models.has(k+":far") and minf(cell_distance(key,last_a),cell_distance(key,last_b))>=175.:
		return models[k+":far"]
	return models[k]
'''
 return once(s,a,b,'t11 streaming LOD selector')
def main():
 a=argparse.ArgumentParser();a.add_argument('--project',required=True,type=Path);a.add_argument('--library-only',action='store_true');v=a.parse_args();d=v.project.resolve()
 if d==(ROOT/'godot').resolve():raise SystemExit('T19 only installs to staging copies; main not modified.')
 if not (d/'project.godot').is_file():raise SystemExit('Pass an existing staging Godot project.')
 p=d/'game/world/tomsk'
 if not v.library_only:
  p9=p/'TomskT9UrbanFill.gd';p11=p/'t11/TomskT11Infrastructure.gd'
  s9=patch9(p9.read_text('utf8'));s11=patch11(p11.read_text('utf8'))
 o=p/'t19';o.mkdir(parents=True,exist_ok=True)
 shutil.copyfile(ROOT/'docs/tomsk-t19-props/TomskT19Props.gd',o/'TomskT19Props.gd')
 shutil.copyfile(ROOT/'docs/tomsk-t19-props/NOTICE.txt',o/'NOTICE.txt')
 if not v.library_only:
  p9.write_text(s9,encoding='utf8');p11.write_text(s11,encoding='utf8')
 print('T19 installed:',o)
if __name__=='__main__':main()
