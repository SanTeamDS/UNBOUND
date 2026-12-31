extends RefCounted
## Kevin Iglesias - Human Basic Motions FREE; native model, authored clip tracks.
## Distance-driven authored stride, layered with procedural inertia and bounded contact IK.
## Every new correction is presentation-only; the capsule still owns movement.
const DIRECTIONS:Array[String]=['forward','forwardright','right','backwardright','backward','backwardleft','left','forwardleft']
var sk:Skeleton3D
var bank:AnimationLibrary
var clips:Dictionary={}
var rest_p:Array[Vector3]=[]
var rest_q:Array[Quaternion]=[]
var rest_s:Array[Vector3]=[]
var _all_bones:Array[int]=[]
var phase:=0.0
var idle_time:=0.0
var turn_phase:=0.0
var dir_angle:=0.0
var direction_ready:=false
var motion_scale:=1.0
var idle_clip:="idle"
var walk_activation:=0.0
const StrideContact = preload("res://game/player/native_stride_contact.gd")
const RelaxedIdle = preload("res://game/player/native_relaxed_idle.gd")
var _idle = RelaxedIdle.new()
var idle_relaxation := 0.0
var _contact = StrideContact.new()
var _spine := -1
var _spine_parent_rest := Quaternion.IDENTITY
var _last_speed := 0.0
var _motion_ready := false
var _lean := Vector3.ZERO
# Actual contact only: preserve the last displayed gait mix, not a second
# displacement/cadence velocity. Outside this transient the original choice
# dictionary is returned unchanged.
var _prop_previous:Dictionary={}
var _prop_blending:=false
var _ordinary_blending:=false

func contact_weights() -> Array[float]:
 return _contact.contacts()

func reset_support()->void:
 _contact.reset()

func refine_support(skeleton:Skeleton3D,dt:float,v:Vector3,turn_rate:float,allow:bool,pose:Dictionary={})->void:
 _contact.apply(skeleton,dt,Vector2(v.x,v.z).length(),turn_rate,allow)
 if allow and pose.has("rotations") and _contact.initialized:
  # Carry the actual six solved limb joints into the next state's blend
  # source. Duplicate the array: never mutate a shared input clip, source
  # frame, or the previous transition's cached pose.
  var rotations:Array[Quaternion]=pose.rotations.duplicate()
  for f in _contact.feet:
   for id in [f.hip,f.knee,f.ankle]:
    if id>=0:rotations[id]=skeleton.get_bone_pose_rotation(id)
  pose.rotations=rotations


func configure(skeleton:Skeleton3D,library:AnimationLibrary)->void:
 sk=skeleton;bank=library;motion_scale=sk.motion_scale
 clips.clear();rest_p.clear();rest_q.clear();rest_s.clear()
 _all_bones.clear()
 _spine=sk.find_bone("Spine")
 if _spine>=0 and sk.get_bone_parent(_spine)>=0:
  _spine_parent_rest=sk.get_bone_global_rest(sk.get_bone_parent(_spine)).basis.orthonormalized().get_rotation_quaternion()
 _contact.configure(sk)
 _idle.configure(sk)
 reset()
 for i in range(sk.get_bone_count()):
  _all_bones.append(i)
  var rest:=sk.get_bone_rest(i)
  rest_p.append(rest.origin);rest_q.append(rest.basis.get_rotation_quaternion());rest_s.append(rest.basis.get_scale())
 for name in bank.get_animation_list():
  var a:Animation=bank.get_animation(name)
  var p:=PackedInt32Array();var r:=PackedInt32Array();var s:=PackedInt32Array()
  p.resize(rest_p.size());r.resize(rest_p.size());s.resize(rest_p.size());p.fill(-1);r.fill(-1);s.fill(-1)
  for i in range(a.get_track_count()):
   var path:=a.track_get_path(i)
   if path.get_subname_count()==0:continue
   var b:=sk.find_bone(path.get_subname(0))
   if b<0:continue
   match a.track_get_type(i):
    Animation.TYPE_POSITION_3D:p[b]=i
    Animation.TYPE_ROTATION_3D:r[b]=i
    Animation.TYPE_SCALE_3D:s[b]=i
  clips[name]={'animation':a,'p':p,'q':r,'s':s}

func reset()->void:
 phase=0.0;idle_time=0.0;turn_phase=0.0;direction_ready=false;walk_activation=0.0
 _last_speed=0.0;_motion_ready=false;_lean=Vector3.ZERO;idle_relaxation=0.;_contact.reset()
 _prop_previous={};_prop_blending=false;_ordinary_blending=false

func _add(weights:Dictionary,name:String,weight:float)->void:
 if weight<=.00001:return
 if not clips.has(name):return
 weights[name]=float(weights.get(name,0.0))+weight

func _directional(weights:Dictionary,gait:String,angle:float,weight:float)->void:
 if weight<=.00001:return
 var d:=fposmod(angle/TAU*8.0,8.0)
 var a:=int(floor(d));var t:=d-float(a)
 for i in range(2):
  var suffix:=DIRECTIONS[(a+i)%8];var w:=weight*(1.0-t if i==0 else t)
  var name:=gait+'_'+suffix
  # Publisher ships five sprint directions; rearward input uses the
  # genuine run-back clip rather than mirroring or inventing a sprint.
  if not clips.has(name) and gait=='sprint':name='run_'+suffix
  _add(weights,name,w)

# Extra free captured forward gait cycles; linked at matched footfall phases.
# Travel per complete cycle is measured on the retargeted clips; none of
# these is a movement-speed toggle, and directional/aim clips remain native.
func _walk_stride(weights:Dictionary,angle:float,weight:float,speed:float,aiming:bool)->float:
 # One 1.6 m native stride. Actual displacement advances its phase.
 # 1.52 m/s on level ground is 114 steps/min throughout the light-stick band.
 _directional(weights,'walk',angle,weight)
 return 1.60

func choose_ground(local_velocity:Vector3,aiming:bool=false,turn_rate:float=0.0,activation:float=-1.0)->Dictionary:
 var speed:=Vector2(local_velocity.x,local_velocity.z).length()
 var angle:float=atan2(local_velocity.x,-local_velocity.z) if aiming and speed>.025 else (dir_angle if aiming else 0.0)
 var weights:Dictionary={};var rate:=0.0
 var move_weight:=smoothstep(.025,.24,speed) if activation<0.0 else activation
 if speed<.025:
  var turn_weight:=smoothstep(.15,.55,absf(turn_rate))
  _add(weights,idle_clip,(1.0-turn_weight)*(1.0-move_weight))
  _add(weights,'turn_left' if turn_rate>0.0 else 'turn_right',turn_weight*(1.0-move_weight))
  _walk_stride(weights,angle,move_weight,speed,aiming)
 elif speed<2.0:
  # Preserve the intact authored walk at real pace; only fade near
  # start/stop. Avoid idle/walk pose mixture during steady movement.
  _add(weights,idle_clip,1.0-move_weight)
  var stride:=_walk_stride(weights,angle,move_weight,speed,aiming)
  rate=speed/stride
 elif speed<4.0:
  var t:float=smoothstep(2.0,4.0,speed)
  _directional(weights,'walk',angle,1.0-t);_directional(weights,'run',angle,t)
  rate=speed/lerpf(1.6,2.4,t)
 else:
  var t:=smoothstep(4.0,6.0,speed)
  _directional(weights,'run',angle,1.0-t);_directional(weights,'sprint',angle,t)
  rate=speed/lerpf(2.4,3.2,t)
 return {'weights':weights,'rate':rate,'speed':speed,'angle':angle}

func _time_for(name:String,a:Animation)->float:
 if name.begins_with('idle'):return fposmod(idle_time,a.length)
 if name.begins_with('turn'):return turn_phase*a.length
 return phase*a.length

func _fast_weight(weights:Dictionary)->float:
 var q:=0.
 for key in weights:
  if String(key).begins_with("run_") or String(key).begins_with("sprint_"):q+=float(weights[key])
 return q

# 0 = special/terrain/gear context (clear), 1 = ordinary grounded gait,
# 2 = ordinary gait with recent real eligible prop contact. No extra ray,
# physical displacement or phase changes. Do not start a blend on a swing
# foot or merely on clip chatter between two high-speed clips.
func _prop_pose_weights(goal:Dictionary,dt:float,context:int,hard_stop:bool=false)->Dictionary:
 if context==0:
  _prop_blending=false;_prop_previous={};_ordinary_blending=false
  return goal
 if _prop_previous.is_empty():
  _prop_previous=goal;return goal
 var keys:=_prop_previous.keys()
 for key in goal:
  if not keys.has(key):keys.append(key)
 var raw_difference:=0.
 for key in keys:raw_difference+=absf(float(_prop_previous.get(key,0.))-float(goal.get(key,0.)))
 if raw_difference>.58 and absf(_fast_weight(_prop_previous)-_fast_weight(goal))>.25:
  if context==2:
   for foot in _contact.feet:
    if foot.confidence>=.55:_prop_blending=true;_ordinary_blending=false;break
  elif context==1 and hard_stop and not _prop_blending:
   # Ordinary acceleration/deceleration can instantaneously change speed
   # families at a collision or input boundary. Keep phase tied to actual
   # travel while decaying only the displayed clip weights.
   _prop_blending=true;_ordinary_blending=true
 if not _prop_blending or raw_difference<.035:
  _prop_blending=false;_ordinary_blending=false;_prop_previous=goal;return goal
 var alpha:=1.-exp(-dt*(21. if context==2 else (16. if _ordinary_blending else 34.)))
 var mix:Dictionary={};var total:=0.
 for key in keys:
  var target:=float(goal.get(key,0.))
  var now:=lerpf(float(_prop_previous.get(key,0.)),target,alpha)
  if now>.00005:mix[key]=now;total+=now
 if total>0.00001:
  for key in mix:mix[key]=float(mix[key])/total
  _prop_previous=mix
  return mix
 _prop_previous=goal
 return goal

const FULL_POSE:Array[int]=[]

func sample(dt:float,local_velocity:Vector3,aiming:bool=false,turn_rate:float=0.0,idle_allowed:bool=false,prop_context:int=0)->Dictionary:
 return _sample(dt,local_velocity,aiming,turn_rate,idle_allowed,FULL_POSE,prop_context)

# Candidate search reads only local leg rotations. Never publish this partial
# pose to the skeleton. The winning phase goes through sample() as usual.
func match_rotations(velocity:Vector3,aiming:bool,turn_rate:float,bones:Array[int])->Array[Quaternion]:
 return _sample(0.0,velocity,aiming,turn_rate,false,bones).rotations

func _sample(dt:float,local_velocity:Vector3,aiming:bool,turn_rate:float,idle_allowed:bool,bones:Array[int],prop_context:int=0)->Dictionary:
 if sk==null:return {}
 var velocity:=local_velocity
 var speed:=Vector2(velocity.x,velocity.z).length()
 var hard_stop:=_motion_ready and _last_speed>4.0 and speed<3.2 and _last_speed-speed>2.5
 # Phase matching and seat-pose queries sample candidate times with dt=0.
 # They must not reset direction/turn state or inject artificial acceleration.
 if dt>0.0:
  if aiming and speed>.025:
   var goal:=atan2(velocity.x,-velocity.z)
   if not direction_ready:dir_angle=goal;direction_ready=true
   else:dir_angle=lerp_angle(dir_angle,goal,1.0-exp(-dt*12.0))
  elif not aiming:
   direction_ready=false;dir_angle=0.0
  walk_activation=move_toward(walk_activation,smoothstep(.025,.24,speed),dt*8.5)
  idle_time+=dt
  if speed<.025:turn_phase=fposmod(turn_phase+dt*absf(turn_rate)/(PI*.5),1.0)
  else:turn_phase=0.0
  # The source rig faces +Z (its wrapper faces -Z). Positive local X pitch
  # leans into forward acceleration, a left turn leans toward native +X.
  # The acceleration is limited before filtering to reject discrete physics
  # tick/teleport spikes. Keep aim compensation independent of arm posing.
  var accel:float=clampf((speed-_last_speed)/dt,-7.0,7.0) if _motion_ready else 0.0
  var along:=clampf(-velocity.z/maxf(speed,.05),-1.,1.)
  var pitch:=deg_to_rad(accel*.62*along)
  var roll:=deg_to_rad(clampf(-turn_rate*speed*1.35,-5.5,5.5))
  var twist:=deg_to_rad(clampf(turn_rate*1.55,-4.,4.))*smoothstep(.15,1.2,speed)
  var wanted:=Vector3(pitch,twist,roll)*(.38 if aiming else 1.)
  _lean=_lean.lerp(wanted,1.-exp(-dt*9.5))
  _last_speed=speed;_motion_ready=true
  var relax_target:=1.0 if idle_allowed and not aiming and speed<.035 and absf(turn_rate)<.10 else 0.0
  idle_relaxation=move_toward(idle_relaxation,relax_target,dt*(3.25 if relax_target>idle_relaxation else 5.5))
 if aiming and speed>.025 and direction_ready:
  velocity.x=sin(dir_angle)*speed;velocity.z=-cos(dir_angle)*speed
 var choice:=choose_ground(velocity,aiming,turn_rate,walk_activation)
 var weights:Dictionary=choice.weights
 if dt>0.:
  weights=_prop_pose_weights(weights,dt,prop_context,hard_stop)
  phase=fposmod(phase+float(choice.rate)*dt,1.0)
 var idle_weight:=float(weights.get(idle_clip,0.0))*idle_relaxation
 # Relaxed idle also requires positions and scales up to the pelvis.
 var matching:=not bones.is_empty()
 var rotations_only:=matching and idle_weight<=.00001
 var joints:Array[int]=_idle.leg_bones if matching else _all_bones
 var positions:Array[Vector3]
 var scales:Array[Vector3]
 var rotations:Array[Quaternion]=rest_q.duplicate()
 if not rotations_only:
  positions=rest_p.duplicate()
  scales=rest_s.duplicate()
 var done:=0.0;var max_weight:=0.0;var dominant:=idle_clip
 for name in weights:
  var w:float=weights[name];if w<=0.0:continue
  if w>max_weight:dominant=name;max_weight=w
  var c:Dictionary=clips[name];var a:Animation=c.animation;var time:=_time_for(name,a)
  var p:PackedInt32Array=c.p;var q:PackedInt32Array=c.q;var s:PackedInt32Array=c.s
  var t:=w/(done+w)
  if rotations_only:
   for i in bones:
    var joint:Quaternion=rest_q[i] if q[i]<0 else a.rotation_track_interpolate(q[i],time)
    rotations[i]=rotations[i].slerp(joint,t).normalized()
   done+=w
   continue
  for i in joints:
   var pp:Vector3=rest_p[i] if p[i]<0 else a.position_track_interpolate(p[i],time)*motion_scale
   var qq:Quaternion=rest_q[i] if q[i]<0 else a.rotation_track_interpolate(q[i],time)
   var ss:Vector3=rest_s[i] if s[i]<0 else a.scale_track_interpolate(s[i],time)
   positions[i]=positions[i].lerp(pp,t);rotations[i]=rotations[i].slerp(qq,t).normalized();scales[i]=scales[i].lerp(ss,t)
  done+=w
 if idle_weight>.00001:_idle.apply(positions,rotations,scales,smoothstep(0.,1.,idle_weight),matching)
 if matching:return {"rotations":rotations}
 if _spine>=0 and _lean.length_squared()>.00000001:
  # Conjugate through the parent rest frame (no Euler assumptions about the
  # imported pelvis). Skin bind data and leg articulation remain unchanged.
  var dq:=_spine_parent_rest.inverse()*Quaternion.from_euler(_lean)*_spine_parent_rest
  rotations[_spine]=(dq*rotations[_spine]).normalized()
 return {'rotations':rotations,'positions':positions,'scales':scales,'clip':dominant,'phase':phase,'weights':weights,'cadence':choice.rate}

func apply(skeleton:Skeleton3D,pose:Dictionary)->void:
 for i in range(skeleton.get_bone_count()):
  skeleton.set_bone_pose_position(i,pose.positions[i]);skeleton.set_bone_pose_rotation(i,pose.rotations[i]);skeleton.set_bone_pose_scale(i,pose.scales[i])
