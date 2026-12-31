extends SceneTree

const PLAYER=preload("res://game/player/player_controller.gd")
const RIG=preload("res://game/player/native_humanoid.gd")
const DISPLAY=preload("res://game/player/denim_display.gd")
var stage:=Node3D.new()
var actor:=PLAYER.new()
var display:=DISPLAY.new()
var failed:=false

func _initialize():
 call_deferred("run")

func box(pos:Vector3,size:Vector3,layer:int):
 var body:=StaticBody3D.new()
 body.collision_layer=layer
 var cs:=CollisionShape3D.new()
 cs.shape=BoxShape3D.new()
 cs.shape.size=size
 body.add_child(cs)
 stage.add_child(body)
 body.position=pos
 return body

func settle(n:=65):
 for i in n:await physics_frame
 await process_frame

func check(ok:bool,label:String):
 if not ok:
  failed=true
  printerr("FAIL ",label)

# Sample the actual weighted rubber sole, not just the ankle pivot.
func soles(ground,edge:float,sign_x:int,top:float):
 var sk:=display.skeleton
 for side in 2:
  var nearest:=INF
  for probe in ground.skin_points[side]:
   var point:=Vector3.ZERO
   for w in probe:
    var bone:int=ground.bones[w[0]]
    point+=(sk.global_transform*sk.get_bone_global_pose(bone)*w[1])*w[2]
   var surface:=top if point.x*sign_x>=edge else 0.
   nearest=minf(nearest,point.y-surface)
  print("sole ",side," gap ",nearest)
  check(nearest>=-.008 and nearest<.016,"sole contact")

func run():
 root.add_child(stage)
 box(Vector3(0,-.5,0),Vector3(24,1,24),1)
 var prop=box(Vector3(.94,.25,0),Vector3(2,.5,2),8)
 stage.add_child(actor)
 actor.position=Vector3(0,.54,0)
 actor.setup(RIG.new())
 display.attach(actor.rig)
 var ground=display.contact_router._solvers[1]
 var sk:=display.skeleton
 for sign_x in [1,-1]:
  prop.position.x=.94*sign_x
  actor.reset_to(Vector3(0,.5,0))
  var peak:=0.
  for i in 65:
   await physics_frame
   peak=maxf(peak,ground.lift.max())
  await process_frame
  check(peak>.025 and ground.lift.max()<.005,"lift and plant")
  print("root ",actor.position," shift ",ground.weight_shift," steps ",ground.steps," rays ",ground.ray_count)
  check(absf(actor.position.y-.5)<.02,"physical height")
  soles(ground,-.06,sign_x,.5)
  for chain in ground.chains:
   var foot:Vector3=sk.global_transform*sk.get_bone_global_pose(chain[2]).origin
   print("foot ",foot)
   check(foot.x*sign_x>-.06,"ankle above ledge")
 prop.position=Vector3(.94,-.15,0)
 actor.reset_to(Vector3(0,.1,0))
 await settle()
 soles(ground,-.06,1,.1)
 print("low shift ",ground.weight_shift)
 check(absf(ground.weight_shift.y+.10)<.015,"low step")
 prop.position.x=5.
 actor.reset_to(Vector3.ZERO)
 await settle()
 check(ground.weight_shift.is_zero_approx(),"flat reset")
 var wall=box(Vector3(0,1.5,.65),Vector3(4,3,.1),1)
 await settle(10)
 check(display._close_view,"close wall")
 wall.position.z=8.
 await settle()
 check(not display._close_view,"restore skin")
 print("EDGE ",not failed)
 quit(int(failed))
