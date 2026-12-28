extends RefCounted
## Hub-space, original door-contact animation. Primary joints retain the
## character's actual bone segment lengths. No duplicated character or hide/show.
var p:CharacterBody3D
var car:Node3D
var rig:Node3D
var sk:Skeleton3D
var ids:Dictionary={}
var base:Dictionary={}
var start_pose:Dictionary={}
var start_hip:=Vector3.ZERO
var start_yaw:=0.
var last:=-1.
var exit_floor_world:=Vector3.INF
const STEERING_FRAME=preload("res://game/interaction/steering_contact_frame.gd")
var _sole_contact=preload("res://game/interaction/seat_ground_contact.gd").new()
var last_grip:=Vector3.INF
var last_right_grip:=Vector3.INF
var sport_lean:=.045
var _cabin=preload("res://tests/integration/NativeSeatCabinLayoutCandidate.gd").new()
var p24_cabin:=false # compact B salon; A test mule keeps its accepted choreography
const KEYS=[0.,.12,.28,.40,.52,.65,.76,.88,1.]
const HIP=[Vector3(-1.55,.95,.64),Vector3(-1.34,.86,.76),Vector3(-1.53,.91,.78),Vector3(-1.23,.77,.31),Vector3(-.92,.70,.19),Vector3(-.60,.666,.16),Vector3(-.42,.646,.13),Vector3(-.40,.625,.10),Vector3(-.40,.627,.10)]
const YAW=[-1.42,-1.27,-1.08,-.58,-.06,.08,.04,.02,0.]
const LEAN=[0.,.18,.15,.37,.53,.42,.28,.20,.18]
const LEFT=[Vector3(-1.54,.13,.73),Vector3(-1.54,.13,.73),Vector3(-1.57,.13,.75),Vector3(-1.55,.13,.15),Vector3(-1.50,.13,.13),Vector3(-1.25,.36,-.03),Vector3(-.96,.707,-.31),Vector3(-.56,.60,-.46),Vector3(-.54,.552,-.525)]
const RIGHT=[Vector3(-1.49,.13,1.08),Vector3(-1.49,.13,1.08),Vector3(-1.48,.13,1.02),Vector3(-1.22,.47,.035),Vector3(-.89,.721,-.22),Vector3(-.48,.59,-.48),Vector3(-.33,.553,-.56),Vector3(-.34,.555,-.573),Vector3(-.34,.555,-.573)]
func setup(actor:CharacterBody3D,v:Node3D)->void:
 p=actor;car=v;rig=p.rig;sk=rig.skeleton
 _sole_contact.setup(rig)
 p24_cabin=true # compact Sport97 retarget preserves former R4 motion structure
 for i in sk.get_bone_count():ids[sk.get_bone_name(i)]=i
 _cabin.setup(self)
func world(n:String)->Vector3:return sk.to_global(sk.get_bone_global_pose(ids[n]).origin)
func set_validated_exit_floor(feet:Vector3)->void:
 exit_floor_world=feet

func begin()->void:
 _sole_contact.begin(p)
 exit_floor_world=Vector3.INF
 # The avatar stops walking during approach handoff. Old world-space shoe
 # anchors must not survive a standstill enter/exit; gait phase is untouched.
 if rig._gait.has_method("reset_support"):rig._gait.reset_support()
 var pp:Array[Vector3]=[];var qq:Array[Quaternion]=[];var ss:Array[Vector3]=[]
 for i in sk.get_bone_count():
  pp.append(sk.get_bone_pose_position(i));qq.append(sk.get_bone_pose_rotation(i));ss.append(sk.get_bone_pose_scale(i))
 # Capture the source-local rotations for interpolation, not last frame's
 # cosmetic wrist redistribution. Its equal/opposite compensation preserves
 # the same hand endpoint but need not commute with the subsequent slerp.
 var art=rig.get("_articulation")
 if art!=null and art.has_method("remove_from_capture"):art.remove_from_capture(qq)
 start_pose={"positions":pp,"rotations":qq,"scales":ss}
 var g=preload("res://game/player/native_gait.gd").new();g.configure(sk,rig.GROUND_BANK);base=g.sample(0.,Vector3.ZERO)
 start_hip=car.to_local(world("Hips"));start_yaw=angle_difference(car.global_rotation.y,p.global_rotation.y);last=-1.
func door(t:float)->float:return smoothstep(.10,.31,t)*(1.-smoothstep(.845,.995,t))
func key(t:float,series:Array)->Variant:
 for i in range(KEYS.size()-1):
  if t<=KEYS[i+1]:return lerp(series[i],series[i+1],smoothstep(KEYS[i],KEYS[i+1],t))
 return series.back()
func q(i:int)->Quaternion:return sk.get_bone_global_pose(i).basis.orthonormalized().get_rotation_quaternion()
func rotate_joint(i:int,rot:Quaternion)->void:
 var par:=sk.get_bone_parent(i);sk.set_bone_pose_rotation(i,(q(par).inverse()*rot).normalized() if par>=0 else rot.normalized())
func aim(i:int,d:Vector3,w:Vector3)->void:
 if minf(d.length_squared(),w.length_squared())>.0000001:rotate_joint(i,Quaternion(d.normalized(),w.normalized())*q(i))
func chain(side:String,leg:bool,target:Vector3,pole:Vector3,w:float)->void:
 if w<.001:return
 var a:int=ids[side+("UpperLeg" if leg else "UpperArm")];var b:int=ids[side+("LowerLeg" if leg else "LowerArm")];var c:int=ids[side+("Foot" if leg else "Hand")]
 var pa:=sk.get_bone_global_pose(a).origin;var pb:=sk.get_bone_global_pose(b).origin;var pc:=sk.get_bone_global_pose(c).origin;var endq:=q(c)
 var d:=pc.lerp(sk.to_local(target),w)-pa
 if d.length_squared()<.0000001:return
 var axis:=d.normalized()
 var l1:=pa.distance_to(pb);var l2:=pb.distance_to(pc);var n:=clampf(d.length(),absf(l1-l2)+.002,l1+l2-.002)
 var bend:=sk.global_basis.inverse()*pole;bend-=axis*bend.dot(axis)
 if bend.length_squared()<.000001:
  # Retain this fresh base pose's actual elbow/knee side at singularity.
  bend=(pb-pa).slide(axis)
  if bend.length_squared()<.000001:
   var least:=Vector3.RIGHT if absf(axis.x)<.7 else Vector3.UP
   bend=least.slide(axis)
 var u:=(l1*l1-l2*l2+n*n)/(2.*n);var joint:=pa+axis*u+bend.normalized()*sqrt(maxf(0.,l1*l1-u*u))
 aim(a,pb-pa,joint-pa);pb=sk.get_bone_global_pose(b).origin;pc=sk.get_bone_global_pose(c).origin;aim(b,pc-pb,pa+axis*n-pb)
 if leg:rotate_joint(c,endq)
func hand(side:String,target:Vector3,pole:Vector3,w:float,dir:Vector3)->void:
 if w<.001:return
 var i:int=ids[side+"Hand"];var k:int=ids[side+"MiddleProximal"]
 # Contact is the native middle-knuckle landmark, not a hard-coded hand
 # length. Measure in world space so the retarget also respects model scale.
 var palm:=sk.to_global(sk.get_bone_global_pose(i).origin).distance_to(sk.to_global(sk.get_bone_global_pose(k).origin))
 if not is_finite(palm) or palm<.0001:return
 chain(side,false,target-dir.normalized()*palm,pole,w)
 var cur:=sk.get_bone_global_pose(k).origin-sk.get_bone_global_pose(i).origin;var old:=q(i)
 aim(i,cur,sk.global_basis.inverse()*dir);rotate_joint(i,old.slerp(q(i),w))
func align_shoe(side:String,w:float)->void:
 if w<.0001:return
 var foot:int=ids[side+"Foot"]
 var up:Vector3=car.global_basis.y.normalized()
 var have:Vector3=(world(side+"Toes")-world(side+"Foot")).slide(up).normalized()
 var si:=0 if side=="Left" else 1
 # Use the actual shoe's neutral orientation, then the small natural
 # yaw/pitch from exact footwell search. It must not inherit pelvis roll.
 var local:Basis=Basis(Vector3.UP,_cabin.shoe_yaw[si])*Basis(Vector3.RIGHT,_cabin.shoe_pitch[si])*_cabin.sole_basis[si]
 var want:Quaternion=(sk.global_basis.inverse()*car.global_basis.orthonormalized()*local).orthonormalized().get_rotation_quaternion()
 rotate_joint(foot,q(foot).slerp(want,w).normalized())
func apply(t:float,exiting:bool)->void:
 var root:=car.global_basis.orthonormalized().slerp(car.get_anchor("seat_driver").basis.orthonormalized(),smoothstep(.73,1.,t))
 var dsill:=car.to_local(car.get_anchor("sill_left").origin)-Vector3(-.91,.36,.12)
 var dseat:=car.to_local(car.get_anchor("seat_driver").origin)-Vector3(-.40,.66,.10)
 var offset:=dsill.lerp(dseat,smoothstep(.40,.81,t))
 var hip:Vector3=key(t,HIP)+offset;var yaw:float=key(t,YAW)
 if t<.12:
  var k:=smoothstep(0.,.12,t);hip=(HIP[0]+dsill if exiting else start_hip).lerp(HIP[1]+dsill,k);yaw=lerp_angle(-1.42 if exiting else start_yaw,YAW[1],k)
 var aside:=smoothstep(.115,.19,t)*(1.-smoothstep(.28,.39,t)) if p24_cabin else 0.
 var tuck:=smoothstep(.49,.59,t)*(1.-smoothstep(.64,.74,t)) if p24_cabin else 0.
 var driver:=smoothstep(.68,.92,t) if p24_cabin else 0.
 var duck:=smoothstep(.38,.53,t)*(1.-smoothstep(.66,.80,t))
 hip+=Vector3(-.28,0,.39)*aside+Vector3(.012,-.052,.008)*tuck+Vector3(0,.01,.095)*duck+Vector3(0,.055,0)*smoothstep(.50,.57,t)*(1.-smoothstep(.69,.78,t))+Vector3(0,.026,0)*driver
 if _cabin.ready:
  hip+=Vector3(0,-.055,.10)*duck
  hip=hip.lerp(_cabin.hip_target,smoothstep(.70,1.,t))
 p.global_transform=Transform3D(root*Basis(Vector3.UP,yaw),car.to_global(hip));rig.position=Vector3.ZERO;rig.body.position=Vector3.ZERO
 var local_grip:Vector3=car.to_local(car.get_anchor("wheel_grip_l").origin)
 var local_right:Vector3=car.to_local(car.get_anchor("wheel_grip_r").origin)
 if t==1. and last==1. and local_grip.distance_squared_to(last_grip)<.00000004 and local_right.distance_squared_to(last_right_grip)<.00000004:
  p.global_position+=car.to_global(hip)-world("Hips");return
 last=t;last_grip=local_grip;last_right_grip=local_right
 var rim:=STEERING_FRAME.sample(local_grip,local_right)
 var blend:=smoothstep(0.,.16,t)
 rig.gait_apply(base if exiting or blend>=.999 else rig._mix(start_pose,base,blend))
 p.global_position+=car.to_global(hip)-world("Hips")
 # Both feet are outside the sill here. Finish the step on the surface
 # the session has already swept for this capsule, instead of snapping
 # the body to that surface AFTER the last authored pose.
 if exiting and exit_floor_world.is_finite() and t<.255:
  p.global_position=p.global_position.lerp(exit_floor_world,1.-smoothstep(0.,.255,t))
 var lean:float=lerpf(key(t,LEAN)*.34+.055*tuck+.025*duck,sport_lean,smoothstep(.72,1.,t));var ax:=sk.global_basis.inverse()*p.global_basis.x
 var lateral_ax:=sk.global_basis.inverse()*car.global_basis.z
 # Natural posterior pelvic tilt in the actual bucket seat; rotate the
 # pelvis around its own joint, not the capsule or a scaled animation.
 # The cushion is sloped and the measured seatback reclines about 15deg.
 var sit:=smoothstep(.72,1.,t)
 if sit>.0001:rotate_joint(ids["Hips"],Quaternion(ax.normalized(),deg_to_rad(5.)*sit)*q(ids["Hips"]))
 for n in [["Spine",.58],["Chest",.34],["Neck",-.16]]:
  var i:int=ids[n[0]];rotate_joint(i,Quaternion(lateral_ax.normalized(),-.58*duck*float(n[1]))*Quaternion(ax.normalized(),-lean*float(n[1]))*q(i))
 if sit>.0001:rotate_joint(ids["Neck"],Quaternion(ax.normalized(),deg_to_rad(-12.)*sit)*q(ids["Neck"]))
 var w:=smoothstep(0.,.12,t)
 var forward:Vector3=-p.global_basis.z;var right:Vector3=p.global_basis.x
 var kup:=smoothstep(.42,.68,t)*.43
 var seated:=smoothstep(.76,1.,t)
 var la:Vector3=key(t,LEFT);var ra:Vector3=key(t,RIGHT)
 la+=driver*Vector3(.018,-.022,.059);ra+=driver*Vector3(-.036,-.018,.085)
 var lf:Vector3=car.to_global(la+offset).lerp(car.get_anchor("seat_driver").origin+root*(la-Vector3(-.4,.66,.1)),seated)
 var rf:Vector3=car.to_global(ra+offset).lerp(car.get_anchor("seat_driver").origin+root*(ra-Vector3(-.4,.66,.1)),seated)
 # Travel through the real forward footwell aperture, not over cushion.
 var lpole:=forward-right*.57+Vector3.UP*kup
 var rpole:=forward+right*.57+Vector3.UP*kup
 if _cabin.ready and t>=.28:
  var route_weight:=smoothstep(.28,.35,t)
  lf=lf.lerp(car.to_global(_cabin.path(0,t)),route_weight)
  rf=rf.lerp(car.to_global(_cabin.path(1,t)),route_weight)
  lpole=lpole.lerp(_cabin.knee_pole(0,lf,t),smoothstep(.38,.60,t))
  rpole=rpole.lerp(_cabin.knee_pole(1,rf,t),smoothstep(.32,.54,t))
 chain("Left",true,lf,lpole,w)
 chain("Right",true,rf,rpole,w)
 align_shoe("Left",smoothstep(.36,.79,t))
 align_shoe("Right",smoothstep(.30,.63,t))
 if _cabin.ready and t>.78:
  for side in 2:
   var name:="Left" if side==0 else "Right"
   # Plant the real weighted shoe on the measured carpet, once inside.
   var floor:float=car.to_global(Vector3(_cabin.final_targets[side].x,_cabin.foot_floor,_cabin.final_targets[side].z)).y
   var delta:=clampf(floor+.005-_cabin.sole_min(side),-.065,.065)*smoothstep(.78,.98,t)
   if absf(delta)>.0005:
    var bend:=world(name+"LowerLeg")-world(name+"UpperLeg")
    chain(name,true,world(name+"Foot")+Vector3.UP*delta,bend,1.)
 _sole_contact.correct(self,t,exiting)
 # Exterior pull is released before the door's rear edge passes the actor;
 # inertia completes opening while the actor steps back. Keep the spare arm
 # beside the body, not at an idle target inside the rising thigh.
 var xworld:=world("Hips")
 var shoulder_l:=world("LeftUpperArm")
 var shoulder_r:=world("RightUpperArm")
 var lfree:=shoulder_l-right*.255+forward*.10-Vector3.UP*.36
 var rfree:=shoulder_r+right*.255+forward*.10-Vector3.UP*.36
 var lbrace:=shoulder_l-right*.19+forward*.22-Vector3.UP*.30
 var rbrace:=shoulder_r+right*.19+forward*.22-Vector3.UP*.30
 lfree=lfree.lerp(lbrace,smoothstep(.43,.69,t))
 rfree=rfree.lerp(rbrace,smoothstep(.43,.69,t))
 var right_t:=rfree.lerp(car.to_global(rim[1]),smoothstep(.80,.98,t))
 var arm_open:=smoothstep(.022,.113,t)*(1.-smoothstep(.117,.173,t))
 var left_t:=lfree.lerp(car.get_anchor("handle_left").origin+root*Vector3(-.118,.035,.01),arm_open)
 var hinge:=car.to_local(car.get_anchor("hinge_left").origin)
 var pull:=hinge+Basis(Vector3.UP,-deg_to_rad(68.)*door(t))*(Vector3(-.55,.824,.010)-hinge)
 var balanced:=shoulder_l-right*.16+forward*.24-Vector3.UP*.26
 left_t=left_t.lerp(balanced,smoothstep(.31,.44,t))
 # Start moving the left hand toward the inside pull only after the knees clear.
 var wheel_target:Vector3=car.to_global(rim[0])
 var close_grip:=smoothstep(.86,.95,t)*(1.-smoothstep(.95,.995,t))
 var pull_t:=car.to_global(pull)+root*Vector3(.095,.02,.02)
 left_t=left_t.lerp(pull_t,smoothstep(.74,.88,t)*(1.-smoothstep(.94,1.,t)))
 left_t=left_t.lerp(wheel_target,smoothstep(.91,1.,t))
 var ldir:=(-Vector3.UP*.86+forward*.47-right*.10).normalized().lerp(root*rim[2],smoothstep(.72,.97,t)).normalized()
 var rdir:=(-Vector3.UP*.84+forward*.51+right*.10).normalized().lerp(root*rim[3],smoothstep(.76,.98,t)).normalized()
 var elbow_l:=(-right*.74-Vector3.UP*.45-forward*.50).lerp(-right*.28-Vector3.UP*.89+forward*.36,smoothstep(.64,.94,t))
 var elbow_r:=(right*.74-Vector3.UP*.38-forward*.50).lerp(right*.28-Vector3.UP*.89+forward*.36,smoothstep(.64,.94,t))
 hand("Left",left_t,elbow_l,w,ldir)
 hand("Right",right_t,elbow_r,w,rdir)
 for prop in rig.props:
  if prop!=null:prop.visible=false
 sk.force_update_all_bone_transforms()
 rig.current_clip="vehicle/driver" if t>=1 else ("vehicle/exit" if exiting else "vehicle/enter")
 rig.current_clip_source="R4 isolated actual seat/footwell layout + anatomical local IK"
