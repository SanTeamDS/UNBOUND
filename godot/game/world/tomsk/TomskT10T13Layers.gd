extends Node3D
const RuntimeFlags=preload("res://game/world/tomsk/TomskRuntimeFlags.gd")
## Integration-only optional late layers, no traffic or physics changes.
const ROOT="res://game/world/tomsk/"
const SPECS={
 "streets":["--tomsk-t10-streets",ROOT+"TomskT10Streets.gd"],
 "yards":["--tomsk-t10-yards",ROOT+"TomskT10Yards.gd"],
 "infrastructure":["--tomsk-t11-infrastructure",ROOT+"t11/TomskT11Infrastructure.gd"],
 "geometry":["--tomsk-t15-geometry",ROOT+"TomskT15Geometry.gd"],
 "markings":["--tomsk-t15-visual",ROOT+"t15/TomskT15LaneVisual.gd"],
 "yards_detail":["--tomsk-t18-yards",ROOT+"TomskT18Yards.gd"]
}
var layers:Dictionary={}
var errors:=0
func _ready()->void:
 name="TomskT10T13Layers"
 for id:String in SPECS:
  var spec:Array=SPECS[id]
  if not RuntimeFlags.args().has(spec[0]):continue
  var path:String=spec[1]
  if not ResourceLoader.exists(path):errors+=1;push_error("Late layer missing "+path);continue
  var s:Script=load(path)
  if s==null or not s.can_instantiate():errors+=1;push_error("Late layer uninstantiable "+path);continue
  var n:Node=s.new()
  if not n is Node3D or not n.has_method("prepare_focus"):errors+=1;n.free();continue
  layers[id]=n;add_child(n)
func prepare_focus(foot:Vector3,other:Vector3)->void:
 for n:Node in layers.values():n.call("prepare_focus",foot,other)
func stats()->Dictionary:
 var result:Dictionary={}
 for id:String in layers:
  var n:Node=layers[id];var s:Dictionary={}
  if n.has_method("stats"):
   var r:Variant=n.call("stats");if r is Dictionary:s=r.duplicate()
  else:
   s["enabled"]=true
  s["physical_nodes"]=n.find_children("*","CollisionObject3D",true,false).size();result[id]=s
 return {"errors":errors,"layers":result}
