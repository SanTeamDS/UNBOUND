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


func contact(side:int,point:Vector3,n:Vector3,shelf:=false):
 var guard=display.contact_router._solvers[3]
 var grip=guard.dst
 var c=grip.chains[side]
 var near:=INF
 for v in guard._palm_points(side):
  if shelf and v.z>-.36:continue
  near=minf(near,(v-point).dot(n))
 var finger:=INF
 for group in grip.probes[side]:
  var t:Transform3D=grip._bone(group[0])
  for v in group[1]:
   if shelf and (t*v).z>-.36:continue
   finger=minf(finger,(t*v-point).dot(n))
 print("side ",side," palm ",near," fingers ",finger," wrist ",grip._bone(c.Hand).origin," elbow ",grip._bone(c.LowerArm).origin)
 check(minf(near,finger)>=-.005 and minf(near,finger)<.036,"skin clearance")
 check(display.contact_router.reach.weight[side]>.95,"reach")

func run():
 root.add_child(stage)
 box(Vector3(0,-.5,0),Vector3(24,1,24),1)
 stage.add_child(actor)
 actor.position=Vector3(0,.04,0)
 actor.setup(RIG.new())
 display.attach(actor.rig)
 await settle()
 var reach=display.contact_router.reach
 check(reach.weight.max()==0.,"empty")
 var wall=box(Vector3(0,1,-.46),Vector3(3,2,.2),1)
 await settle(30)
 for side in 2:contact(side,Vector3(0,0,-.36),Vector3.BACK)
 wall.position.z=-5.
 await settle(25)
 check(reach.weight.max()==0.,"release")
 var prop=box(Vector3(-.235,.5,-.46),Vector3(.22,1.,.2),8)
 await settle(25)
 contact(0,Vector3(0,1,0),Vector3.UP,true)
 check(reach.weight[1]==0.,"right free")
 prop.position.z=-4.
 var flank=box(Vector3(.46,1,0),Vector3(.2,2,2),1)
 await settle(30)
 contact(1,Vector3(.36,0,0),Vector3.LEFT)
 check(reach.weight[0]==0.,"left free")
 flank.add_to_group("push_door_leaf")
 await settle(30)
 check(reach.weight.max()==0.,"door excluded")
 flank.remove_from_group("push_door_leaf")
 actor.set_controls(Vector2.ZERO,Vector2.ZERO,false,false,false,true,false,0)
 await settle(15)
 check(reach.weight.max()==0.,"aim excluded")
 check(actor.global_position.length()<.01,"unchanged capsule")
 # Walk into a fixed wall and turn away using the player controller.
 flank.position.x=5.
 prop.position.x=6.
 wall.position.z=-1.85
 actor.reset_to(Vector3.ZERO)
 await settle(30)
 actor.set_controls(Vector2(0,-.25),Vector2.ZERO,false,false,false,false,false,0)
 var early:=false
 var peak_step:=0.
 var hand=display.skeleton.find_bone("LeftHand")
 var last:Vector3=display.skeleton.get_bone_global_pose(hand).origin
 for i in 100:
  await process_frame
  var now:Vector3=display.skeleton.get_bone_global_pose(hand).origin
  if reach.weight[0]>0.:
   if actor.position.z> -1.35:early=true
   peak_step=maxf(peak_step,last.distance_to(now))
  last=now
 print("approach ",actor.position," peak wrist step ",peak_step)
 check(early and reach.weight.min()>.95,"anticipate before capsule stops")
 check(peak_step<.22,"no wrist teleport")
 actor.set_controls(Vector2(0,.25),Vector2.ZERO,false,false,false,false,false,0)
 await settle(55)
 check(reach.weight.max()==0.,"walk away")
 print("WALL REACH ",not failed)
 quit(int(failed))
