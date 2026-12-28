extends SceneTree
## Inventory actual loader dependencies and clip bank contents; run after import.
const NATIVE=["native_body.scn","kevin_ground_native.res","jump_native.res","parkour_native.res","landing_motion.res","equipment_native.res"]
func _initialize()->void:
 var passed:=true
 for name in NATIVE:
  var path:="res://native_assets/"+str(name)
  var r=ResourceLoader.load(path)
  if r==null:passed=false
  var deps=ResourceLoader.get_dependencies(path)
  print("ASSET ",path," type=",r.get_class() if r!=null else "MISSING"," dependencies=",deps)
  if r is AnimationLibrary:print("CLIPS ",r.get_animation_list())
  for dep in deps:
   # Godot may return uid::type::fallback_path or path; actual path is last field.
   var file:=String(dep).split("::")[-1]
   if file.begins_with("res://") and not ResourceLoader.exists(file):passed=false;printerr("Missing ",file)
 print("CHARACTER ASSET INVENTORY ","PASS" if passed else "FAIL")
 quit(0 if passed else 1)
