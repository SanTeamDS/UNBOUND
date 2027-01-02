"""Install only into a TEST COPY under build/. Refuses main/foreign paths; bounded guarded textual hooks."""
import argparse,pathlib,shutil,re,difflib,hashlib
D=pathlib.Path(__file__).resolve().parent
R=D.parents[1]
A=argparse.ArgumentParser()
A.add_argument('--project',required=True,type=pathlib.Path)
arg=A.parse_args()
p=arg.project.resolve()
if not p.is_relative_to((R/'build').resolve()) or not (p/'project.godot').is_file():raise SystemExit('Refusing non-stage path')
pack=D/'module'
for f in ('Atlas.gd','MapPane.gd','Navigation.gd','Ground.png','Overview.png','Streets.t21','District.t21','GroundMobile.png','OverviewMobile.png','NOTICE.txt'):
 if not (pack/f).is_file():raise SystemExit('Run bake first, missing '+f)
def rd(path):return path.read_bytes().decode('utf-8-sig').replace('\r\n','\n')
def one(text,a,b):
 if text.count(a)!=1:raise SystemExit('Guard failed: expected unique '+a[:90])
 return text.replace(a,b)
edits={}
def stage(path,s):edits[path]=(rd(path),s)
w=p/'game/World.gd';s=rd(w)
if 'var city_navigation' not in s:
 s=one(s,'var map_index := 0','var map_index := 0\nvar city_navigation')
 s=one(s,'\tvar first := int(get_tree().get_meta("resume_map",0))','\tif preload("res://game/world/tomsk/TomskRuntimeFlags.gd").args().has("--tomsk-t21-map"):\n\t\tcity_navigation=preload("res://game/ui/tomsk_navigation/Navigation.gd").new()\n\t\tcity_navigation.world=self\n\t\thud.get_parent().add_child(city_navigation)\n\tvar first := int(get_tree().get_meta("resume_map",0))')
 s=one(s,'\tif what != NOTIFICATION_WM_GO_BACK_REQUEST: return','\tif what != NOTIFICATION_WM_GO_BACK_REQUEST: return\n\tif city_navigation and city_navigation.opened:\n\t\tcity_navigation.request_close.call_deferred()\n\t\treturn')
# Repeated installs and a deliberate opt-out keep the old experience available without disabling T7..T20.
old='if preload("res://game/world/tomsk/TomskRuntimeFlags.gd").args().has("--tomsk-t21-map"):'
new='if not OS.get_cmdline_user_args().has("--no-city-navigation") and preload("res://game/world/tomsk/TomskRuntimeFlags.gd").args().has("--tomsk-t21-map"):'
if old in s:s=one(s,old,new)
if new not in s:raise SystemExit('Guard failed: map setup')
stage(w,s)
flags=p/'game/world/tomsk/TomskRuntimeFlags.gd';s=rd(flags)
parts=s.splitlines(keepends=True)
for i,l in enumerate(parts):
 if l.startswith('const CITY_DEFAULTS:') and '"--tomsk-t21-map"' not in l:
  parts[i]=one(l,']\n',', "--tomsk-t21-map"]\n')
if not any(l.startswith('const CITY_DEFAULTS:') and '"--tomsk-t21-map"' in l for l in parts):raise SystemExit('Guard failed: flags')
s=''.join(parts)
if '"--tomsk-t21-map", "--tomsk-t15-lane-proposals"' not in s:
 s=one(s,'a not in ["--tomsk-t15-lane-proposals"','a not in ["--tomsk-t21-map", "--tomsk-t15-lane-proposals"')
stage(flags,s)
ex=p/'export_presets.cfg';parts=rd(ex).splitlines(keepends=True); n=0
for i,l in enumerate(parts):
 if l.startswith('include_filter="'):
  n+=1
  for asset in ('Streets.t21','District.t21','NOTICE.txt'):
   if 'game/ui/tomsk_navigation/'+asset not in parts[i]:parts[i]=one(parts[i],'"\n',',game/ui/tomsk_navigation/'+asset+'"\n')
if not n:raise SystemExit('Guard failed: export filters')
stage(ex,''.join(parts))
dest=p/'game/ui/tomsk_navigation';dest.mkdir(parents=True,exist_ok=True)
for f in pack.iterdir():
 if f.suffix not in ('.uid','.import') and f.is_file():shutil.copy2(f,dest/f.name)
out=''
for path,(before,after) in edits.items():
 k=path.relative_to(p).as_posix()
 if before!=after:
  out+=''.join(difflib.unified_diff(before.splitlines(True),after.splitlines(True),'a/'+k,'b/'+k))
  path.write_bytes(after.encode())
if p==(R/'build/tomsk_t21_map/project').resolve():
 full=''
 for path,(_,s) in edits.items():
  k=path.relative_to(p).as_posix()
  full+=''.join(difflib.unified_diff(rd(R/'godot'/k).splitlines(True),s.splitlines(True),'a/'+k,'b/'+k))
 (D/'main-hooks.patch').write_text(full,encoding='utf8')
print('Installed guarded module into',p)

