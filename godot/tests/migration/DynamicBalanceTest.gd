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


func run():
 root.add_child(stage)
 box(Vector3(0,-.5,0),Vector3(32,1,32),1)
 var platform=box(Vector3(.94,.3,0),Vector3(2,.6,12),8)
 stage.add_child(actor)
 actor.position=Vector3(0,.64,0)
 actor.setup(RIG.new())
 display.attach(actor.rig)
 var balance=display.contact_router.balance
 var sk:=display.skeleton
 for direction in [1,-1]:
  platform.position.x=.94*direction
  actor.reset_to(Vector3(0,.6,0))
  var peak:=0.
  var span:=0.
  var last:=Vector3.INF
  var jump:=0.
  for i in 90:
   await process_frame
   peak=maxf(peak,balance.support.x*direction)
   var left:=sk.get_bone_global_pose(sk.find_bone("LeftHand")).origin
   var right:=sk.get_bone_global_pose(sk.find_bone("RightHand")).origin
   span=maxf(span,left.distance_to(right))
   if last.is_finite() and i>10:jump=maxf(jump,left.distance_to(last))
   last=left
  print("edge ",direction," peak ",peak," span ",span," steady ",balance.support," step ",jump)
  check(peak>.60 and span>1.05 and jump<.18,"edge reaction")
  check(balance.support.length()<.24,"settle")
  actor.set_controls(Vector2(0,-.25),Vector2.ZERO,false,false,false,false,false,0)
  var overhang:=0.
  for i in 55:
   await process_frame
   if i>15:
    for chain in display.contact_router._solvers[1].chains:
     var ankle:Vector3=sk.global_transform*sk.get_bone_global_pose(chain[2]).origin
     if ankle.y<.715:overhang=maxf(overhang,-.06-direction*ankle.x)
  print("walking overhang ",overhang)
  check(overhang<.005,"walking ankle inside ledge")
  check(balance.support.x*direction>.46 and actor.position.z<-.8,"walk along edge")
  actor.clear_controls()
  platform.position.x=0.
  await settle(50)
  check(balance.support.length()<.01,"recover")
 platform.position.x=8.
 var prior:=0.
 for height in [.35,1.15,2.4,0.,1.17,1.16]:
  var front=null
  if height==1.17:front=box(Vector3(0,2.5,-.51),Vector3(4,5,.2),1)
  if height==1.16:box(Vector3(0,1.25,.44),Vector3(4,2.5,.2),1)
  await settle(3)
  check(actor.reset_to(Vector3(0,height,0)),"drop spawn")
  if height==0.:
   await settle(55)
   actor.set_controls(Vector2.ZERO,Vector2.ZERO,false,true,false,false,false,0)
   await settle(2)
   actor.clear_controls()
  var peak:=0.
  var variant:=""
  var samples:=0
  var worst:=0.
  var max_step:=0.
  var prev:=Vector3.INF
  for i in 135:
   await process_frame
   if actor.action=="land":variant=actor._landing_variant
   if not actor.grounded:check(balance.compression==0.,"no airborne compression")
   if height<2. and actor.grounded and actor.rig._landing_visual and actor.rig._jump_selector._land_elapsed>=.05:
    var g=display.contact_router._solvers[1]
    var h:=sk.get_bone_global_pose(g.hips).origin
    if height==1.16:check((sk.global_transform*h).z<.175,"room behind pelvis")
    if prev.is_finite():max_step=maxf(max_step,h.distance_to(prev))
    prev=h
    for chain in g.chains:
     var shin:=sk.global_basis*(sk.get_bone_global_pose(chain[1]).origin-sk.get_bone_global_pose(chain[2]).origin)
     worst=maxf(worst,rad_to_deg(shin.angle_to(Vector3.UP)))
    var elapsed:float=actor.rig._jump_selector._land_elapsed
    if elapsed>=.13 and elapsed<=.27:
     var chest:=sk.global_transform*sk.get_bone_global_pose(balance.chest).origin
     var neck:=sk.global_transform*sk.get_bone_global_pose(balance.neck).origin
     check(rad_to_deg((neck-chest).angle_to(Vector3.UP))<40.,"upright chest")
     check(absf(neck.x-actor.position.x)<.035,"centered neck")
     for side in 2:
      var wrist:=sk.global_transform*sk.get_bone_global_pose(balance.hands[side]).origin
      check(wrist.y>actor.position.y+.70,"hands above knees")
      if front:
       var grip=display.contact_router._solvers[3].dst
       var tip:Vector3=grip._tip(side,grip.chains[side])
       check(minf(tip.z,wrist.z)>-.41,"fingers clear of wall")
    var lows=[]
    for side in 2:
     var low:=INF
     for probe in g.skin_points[side]:
      var v:=Vector3.ZERO
      for w in probe:v+=(sk.global_transform*sk.get_bone_global_pose(g.bones[w[0]])*w[1])*w[2]
      low=minf(low,v.y)
     lows.append(snappedf(low,.001))
    samples+=1
    check(lows.min()>-.004 and lows.max()<.016,"rubber sole gap")
   peak=maxf(peak,balance.compression)
  if front:front.queue_free()
  print("drop ",height," variant ",variant," compression ",peak)
  if height<2.:
   check((peak>prior+.002 or height in [0.,1.16,1.17]) and peak<=.0521,"scaled impact")
   print("max shin ",worst," hip step ",max_step)
   check(worst<43. and max_step<.095,"ankle travel and smooth hips")
   check(samples>20,"sampled loaded soles")
   prior=peak
  else:check(peak==0. and variant!="normal","dedicated heavy pose")
  check(balance.compression==0.,"recovered")
 actor.reset_to(Vector3(0,1.15,0))
 await settle(30)
 actor.set_controls(Vector2(0,-.8),Vector2.ZERO,false,false,false,false,false,0)
 await settle(70)
 check(actor.position.z< -1. and actor.velocity.is_finite(),"run out of landing")
 print("DYNAMIC BALANCE ",not failed)
 quit(int(failed))
