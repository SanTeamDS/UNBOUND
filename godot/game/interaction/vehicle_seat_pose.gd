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
var sport_lean:=.38
var sport_foot_z:=-.12
var sport_foot_y:=.45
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
 var lean:float=lerpf(key(t,LEAN)+.14*tuck+.18*duck,sport_lean,smoothstep(.72,1.,t));var ax:=sk.global_basis.inverse()*p.global_basis.x
 var lateral_ax:=sk.global_basis.inverse()*car.global_basis.z
 for n in [["Spine",.58],["Chest",.34],["Neck",-.16]]:
  var i:int=ids[n[0]];rotate_joint(i,Quaternion(lateral_ax.normalized(),-.85*duck*float(n[1]))*Quaternion(ax.normalized(),-lean*float(n[1]))*q(i))
 var w:=smoothstep(0.,.12,t)
 var forward:Vector3=-p.global_basis.z;var right:Vector3=p.global_basis.x
 var kup:=smoothstep(.42,.68,t)*.43
 var seated:=smoothstep(.76,1.,t)
 var la:Vector3=key(t,LEFT);var ra:Vector3=key(t,RIGHT)
 la+=driver*Vector3(.018,-.022,.059);ra+=driver*Vector3(-.036,-.018,.085)
 var lf:Vector3=car.to_global(la+offset).lerp(car.get_anchor("seat_driver").origin+root*(la-Vector3(-.4,.66,.1)),seated)
 var rf:Vector3=car.to_global(ra+offset).lerp(car.get_anchor("seat_driver").origin+root*(ra-Vector3(-.4,.66,.1)),seated)
 # Travel through the physical aperture at aft-of-hinge Z, one foot at a time.
 if t>=.28:
  var lp:Vector3=key(t,[Vector3(-1.54,.13,.73),Vector3(-1.54,.13,.73),Vector3(-1.57,.13,.75),Vector3(-1.52,.13,.43),Vector3(-1.47,.13,.38),Vector3(-1.17,.65,.32),Vector3(-.70,.65,.25),Vector3(-.448,.48,.06),Vector3(-.448,sport_foot_y,sport_foot_z)])
  var rp:Vector3=key(t,[Vector3(-1.49,.13,1.08),Vector3(-1.49,.13,1.08),Vector3(-1.48,.13,1.02),Vector3(-1.16,.63,.40),Vector3(-.78,.67,.29),Vector3(-.30,.53,.10),Vector3(-.245,sport_foot_y,sport_foot_z-.025),Vector3(-.245,sport_foot_y,sport_foot_z-.025),Vector3(-.245,sport_foot_y,sport_foot_z-.025)])
  var route_weight:=smoothstep(.28,.35,t)
  lf=lf.lerp(car.to_global(lp),route_weight)
  rf=rf.lerp(car.to_global(rp),route_weight)
 chain("Left",true,lf,forward-right*(.57-.47*driver+1.15*smoothstep(.62,.76,t)*(1.-smoothstep(.84,.94,t)))+Vector3.UP*kup,w)
 chain("Right",true,rf,forward+right*(.57-.13*driver-.29*smoothstep(.72,.91,t))+Vector3.UP*kup,w)
 _sole_contact.correct(self,t,exiting)
 # Exterior pull is released before the door's rear edge passes the actor;
 # inertia completes opening while the actor steps back. Keep the spare arm
 # beside the body, not at an idle target inside the rising thigh.
 var xworld:=world("Hips")
 var lfree:=xworld+(-right*.35+forward*.11+Vector3.UP*(.13+.20*smoothstep(.115,.187,t)*(1.-smoothstep(.24,.42,t))))
 lfree+=aside*(right*.11-forward*.04-Vector3.UP*.15)
 var rfree:=xworld+(right*.35+forward*.11+Vector3.UP*.14)
 var right_t:=rfree.lerp(car.to_global(rim[1]),smoothstep(.35,.68,t))
 var arm_open:=smoothstep(.022,.113,t)*(1.-smoothstep(.117,.173,t))
 var left_t:=lfree.lerp(car.get_anchor("handle_left").origin+root*Vector3(-.118,.035,.01),arm_open)
 var hinge:=car.to_local(car.get_anchor("hinge_left").origin)
 var pull:=hinge+Basis(Vector3.UP,-deg_to_rad(68.)*door(t))*(Vector3(-.55,.824,.010)-hinge)
 var balanced:=xworld+(-right*.18+forward*.19+Vector3.UP*.26)
 left_t=left_t.lerp(balanced,smoothstep(.31,.44,t))
 # Start moving the left hand toward the inside pull only after the knees clear.
 var wheel_target:Vector3=car.to_global(rim[0])
 var close_grip:=smoothstep(.86,.95,t)*(1.-smoothstep(.95,.995,t))
 var pull_t:=wheel_target.lerp(car.to_global(pull)+root*Vector3(.095,.02,.02),close_grip*.65)
 left_t=left_t.lerp(pull_t,smoothstep(.75,.94,t))
 var ldir:=(-Vector3.UP*.86+forward*.47-right*.10).normalized().lerp(root*rim[2],smoothstep(.42,.65,t)).normalized()
 var rdir:=(-Vector3.UP*.84+forward*.51+right*.10).normalized().lerp(root*rim[3],smoothstep(.32,.68,t)).normalized()
 hand("Left",left_t,-right*lerpf(.74,.12,seated)-Vector3.UP*.45-forward*.50,w,ldir)
 hand("Right",right_t,right*.74-Vector3.UP*.38-forward*.50,w,rdir)
 for prop in rig.props:
  if prop!=null:prop.visible=false
 sk.force_update_all_bone_transforms()
 rig.current_clip="vehicle/driver" if t>=1 else ("vehicle/exit" if exiting else "vehicle/enter")
 rig.current_clip_source="Sport97 door contacts / measured palms / procedural rim regrip"
