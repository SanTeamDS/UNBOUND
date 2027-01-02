extends SceneTree
const Flags=preload("res://game/world/tomsk/TomskRuntimeFlags.gd")
func _initialize()->void:
 var count:=0
 var fail:=0
 for base:String in ["TomskT8CitySurfaces","TomskT9Green","TomskT9VergeTint","TomskT10T13Green"]:
  for suffix:String in ["","Mobile"]:
   var p:String="res://game/world/tomsk/"+base+suffix+".png"
   var old:=Image.load_from_file(p);var new:=Flags.mask_image(p)
   if not old.is_empty() and not new.is_empty():
    old.convert(Image.FORMAT_RGBA8);new.convert(Image.FORMAT_RGBA8)
    if old.get_size()==new.get_size() and old.get_data()==new.get_data():count+=1
    else:fail+=1;printerr("MASK DIFF ",p)
   else:fail+=1;printerr("MASK MISSING ",p)
 print("MASK EXACT ",count,"/8 failures=",fail);quit(fail)
