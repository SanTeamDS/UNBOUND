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
# Sport97 aperture path, in vehicle metres. The exterior stance, sill and
# footwell are separate supports. Keep the outside shoe down until the
# right leg has passed the sill and the seat starts taking the load.
const KEYS=[0.,.12,.235,.32,.41,.51,.61,.70,.79,.875,1.]
const HIP=[
 Vector3(-1.48,.97,.81),Vector3(-1.37,.935,.79),Vector3(-1.62,.94,1.055),
 Vector3(-1.57,.925,.91),Vector3(-1.30,.855,.57),Vector3(-1.035,.737,.40),
 Vector3(-.805,.632,.345),Vector3(-.55,.60,.339),Vector3(-.38,.569,.32),
 Vector3(-.347,.585,.365),Vector3(-.347,.585,.365)]
const YAW=[-1.42,-1.34,-1.19,-1.07,-.83,-.47,-.22,-.09,-.03,0.,0.]
const LEAN=[0.,.18,.09,.13,.32,.53,.56,.44,.32,.30,.30]
const LEFT=[
 Vector3(-1.55,.098,.67),Vector3(-1.55,.098,.67),Vector3(-1.55,.098,.67),
 Vector3(-1.53,.145,.55),Vector3(-1.40,.099,.31),Vector3(-1.40,.099,.31),
 Vector3(-1.265,.221,.208),Vector3(-.99,.498,.038),Vector3(-.732,.516,-.072),
 Vector3(-.548,.422,-.196),Vector3(-.473,.415,-.269)]
const RIGHT=[
 Vector3(-1.46,.098,.985),Vector3(-1.46,.098,.985),Vector3(-1.55,.105,1.155),
 Vector3(-1.54,.102,1.15),Vector3(-1.19,.314,.695),Vector3(-.866,.536,.103),
 Vector3(-.54,.478,-.105),Vector3(-.282,.418,-.191),Vector3(-.246,.415,-.245),
 Vector3(-.246,.415,-.245),Vector3(-.246,.415,-.245)]
func setup(actor:CharacterBody3D,v:Node3D)->void:
 p=actor;car=v;rig=p.rig;sk=rig.skeleton
 _sole_contact.setup(rig)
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
  if t>KEYS[i+1]:continue
  # Hermite tangents carry velocity through intermediate markers. A held
  # foot or a reversing component has zero tangent, so it cannot overshoot.
  var span:float=KEYS[i+1]-KEYS[i]
  var u:=clampf((t-KEYS[i])/span,0.,1.)
  var a=series[i];var b=series[i+1]
  var v=(b-a)/span
  var m0=v*0.;var m1=v*0.
  if i>0:m0=_tangent((a-series[i-1])/(KEYS[i]-KEYS[i-1]),v)
  if i+2<KEYS.size():m1=_tangent(v,(series[i+2]-b)/(KEYS[i+2]-KEYS[i+1]))
  return lerp(a,b,u*u*(3.-2.*u))+span*u*(1.-u)*((1.-u)*m0-u*m1)
 return series.back()
func _slope(a:float,b:float)->float:
 return 2.*a*b/(a+b) if a*b>0. else 0.
func _tangent(a:Variant,b:Variant)->Variant:
 if a is Vector3:return Vector3(_slope(a.x,b.x),_slope(a.y,b.y),_slope(a.z,b.z))
 return _slope(a,b)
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
 var dsill:=car.to_local(car.get_anchor("sill_left").origin)-Vector3(-.83,.35,.08)
 var dseat:=car.to_local(car.get_anchor("seat_driver").origin)-Vector3(-.347,.58,.24)
 var offset:=dsill.lerp(dseat,smoothstep(.45,.81,t))
 var hip:Vector3=key(t,HIP)+offset;var yaw:float=key(t,YAW)
 if not exiting and t<.12:
  var fade:=1.-smoothstep(0.,.12,t)
  hip+=(start_hip-HIP[0]-dsill)*fade
  yaw+=angle_difference(YAW[0],start_yaw)*fade
 var duck:=smoothstep(.366,.531,t)*(1.-smoothstep(.66,.825,t))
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
 var lean:float=key(t,LEAN)+.26*duck+.16*smoothstep(.39,.485,t)*(1.-smoothstep(.49,.57,t));var ax:=sk.global_basis.inverse()*p.global_basis.x
 var lateral_ax:=sk.global_basis.inverse()*car.global_basis.z
 for n in [["Spine",.58],["Chest",.34],["Neck",-.16]]:
  var i:int=ids[n[0]];rotate_joint(i,Quaternion(lateral_ax.normalized(),-.58*duck*float(n[1]))*Quaternion(ax.normalized(),-lean*float(n[1]))*q(i))
 var w:=smoothstep(0.,.12,t)
 var forward:Vector3=-p.global_basis.z;var right:Vector3=p.global_basis.x
 var lf:=car.to_global(Vector3(key(t,LEFT))+offset)
 var rf:=car.to_global(Vector3(key(t,RIGHT))+offset)
 # When a boot rises, its knee must remain in front of the hip. The
 # upward pole prevents a flip when foot travel parallels the thigh.
 var front:Vector3=-root.z
 var up:Vector3=root.y
 var lp:=forward.lerp(front,smoothstep(.30,.64,t))-right*.22+up*(1.15*smoothstep(.52,.72,t))
 var rp:=forward.lerp(front,smoothstep(.29,.48,t))+right*.14+up*(1.15*smoothstep(.32,.49,t))
 # Clear the wheel after crossing the sill. Fade out before either shoe
 # returns to street support on exit. Axes follow the tilting car.
 var settled := smoothstep(.72,.93,t)
 lp -= right * (.66 * settled)
 rp += right * (.76 * settled)
 chain("Left",true,lf,lp,w)
 chain("Right",true,rf,rp,w)
 if settled>0.:
  var toe_lift := Quaternion((sk.global_basis.inverse()*root.x).normalized(),deg_to_rad(34.)*settled)
  for foot in [ids.LeftFoot,ids.RightFoot]:
   rotate_joint(foot,toe_lift*q(foot))
 _sole_contact.correct(self,t,exiting)
 # Exterior pull is released before the door's rear edge passes the actor;
 # inertia completes opening while the actor steps back. Keep the spare arm
 # beside the body, not at an idle target inside the rising thigh.
 var xworld:=world("Hips")
 var lfree:=xworld-right*.34+forward*.16-up*.045

 var rfree:=xworld+right*.325+forward*.15-up*.055
 var right_t:=rfree.lerp(car.to_global(rim[1]),smoothstep(.35,.68,t))
 right_t+=up*.19*smoothstep(.32,.44,t)*(1.-smoothstep(.44,.67,t))
 var arm_open:=smoothstep(.005,.102,t)*(1.-smoothstep(.143,.267,t))
 var left_t:=lfree.lerp(car.get_anchor("handle_left").origin+root*Vector3(-.038,.014,.006),arm_open)
 var hinge:=car.to_local(car.get_anchor("hinge_left").origin)
 var pull:=hinge+Basis(Vector3.UP,-deg_to_rad(68.)*door(t))*(Vector3(-.55,.824,.010)-hinge)
 var balanced:=xworld-right*.40+forward*.29+up*.235
 left_t=left_t.lerp(balanced,smoothstep(.29,.50,t))
 # Start moving the left hand toward the inside pull only after the knees clear.
 var wheel_target:Vector3=car.to_global(rim[0])
 var close_grip:=smoothstep(.79,.895,t)*(1.-smoothstep(.917,1.,t))
 var pull_t:=wheel_target.lerp(car.to_global(pull)+root*Vector3(.095,.02,.02),close_grip*.65)
 left_t=left_t.lerp(pull_t,smoothstep(.71,.89,t))
 var ldir:=(-up*.91+forward*.38-right*.10).normalized().slerp(root*Vector3(.88,-.35,.04).normalized(),arm_open)
 ldir=ldir.slerp(forward,smoothstep(.29,.49,t)*(1.-smoothstep(.71,.86,t)))
 ldir=ldir.slerp(root*rim[2],smoothstep(.72,.965,t))
 var rdir:=(-Vector3.UP*.84+forward*.51+right*.10).normalized().lerp(root*rim[3],smoothstep(.41,.70,t)).normalized()
 var seated:=smoothstep(.48,.74,t)
 var elbow:=right*lerpf(.48,.78,seated)-up*.88-forward*lerpf(1.1,.42,seated)
 hand("Left",left_t,elbow-right*2.*elbow.dot(right),w,ldir)
 hand("Right",right_t,elbow,w,rdir)
 for prop in rig.props:
  if prop!=null:prop.visible=false
 sk.force_update_all_bone_transforms()
 rig.current_clip="vehicle/driver" if t>=1 else ("vehicle/exit" if exiting else "vehicle/enter")
 rig.current_clip_source="Sport97 door contacts / measured palms / procedural rim regrip"
