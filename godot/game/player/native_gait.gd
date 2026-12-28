extends RefCounted
## Kevin Iglesias - Human Basic Motions FREE; native model, authored clip tracks.
## Pure ready track playback/blending. CMU short and relaxed walks complement the native fast gait.
## Their source cycles share the same left-foot strike; no procedural joint targets or IK.
const DIRECTIONS:Array[String]=['forward','forwardright','right','backwardright','backward','backwardleft','left','forwardleft']
var sk:Skeleton3D
var bank:AnimationLibrary
var clips:Dictionary={}
var rest_p:Array[Vector3]=[]
var rest_q:Array[Quaternion]=[]
var rest_s:Array[Vector3]=[]
var phase:=0.0
var idle_time:=0.0
var turn_phase:=0.0
var dir_angle:=0.0
var direction_ready:=false
var motion_scale:=1.0
var idle_clip:="idle"
var walk_activation:=0.0

func configure(skeleton:Skeleton3D,library:AnimationLibrary)->void:
 sk=skeleton;bank=library;motion_scale=sk.motion_scale
 clips.clear();rest_p.clear();rest_q.clear();rest_s.clear()
 for i in range(sk.get_bone_count()):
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
  rate=speed/stride/maxf(.35,move_weight)
 elif speed<4.0:
  var t:float=(speed-2.0)/2.0
  _directional(weights,'walk',angle,1.0-t);_directional(weights,'run',angle,t)
  rate=speed/lerpf(1.6,2.4,t)
 else:
  var t:=clampf((speed-4.0)/2.0,0.0,1.0)
  _directional(weights,'run',angle,1.0-t);_directional(weights,'sprint',angle,t)
  rate=speed/lerpf(2.4,3.2,t)
 return {'weights':weights,'rate':rate,'speed':speed,'angle':angle}

func _time_for(name:String,a:Animation)->float:
 if name.begins_with('idle'):return fposmod(idle_time,a.length)
 if name.begins_with('turn'):return turn_phase*a.length
 return phase*a.length

func sample(dt:float,local_velocity:Vector3,aiming:bool=false,turn_rate:float=0.0)->Dictionary:
 if sk==null:return {}
 var velocity:=local_velocity
 var speed:=Vector2(velocity.x,velocity.z).length()
 if aiming and speed>.025:
  var goal:=atan2(velocity.x,-velocity.z)
  if not direction_ready:dir_angle=goal;direction_ready=true
  else:dir_angle=lerp_angle(dir_angle,goal,1.0-exp(-dt*12.0))
  velocity.x=sin(dir_angle)*speed;velocity.z=-cos(dir_angle)*speed
 elif not aiming:
  direction_ready=false;dir_angle=0.0
 walk_activation=move_toward(walk_activation,smoothstep(.025,.24,speed),dt*8.5)
 var choice:=choose_ground(velocity,aiming,turn_rate,walk_activation)
 var weights:Dictionary=choice.weights
 phase=fposmod(phase+float(choice.rate)*dt,1.0)
 idle_time+=dt
 if speed<.025:turn_phase=fposmod(turn_phase+dt*absf(turn_rate)/(PI*.5),1.0)
 else:turn_phase=0.0
 var positions:Array[Vector3]=rest_p.duplicate();var rotations:Array[Quaternion]=rest_q.duplicate();var scales:Array[Vector3]=rest_s.duplicate()
 var done:=0.0;var max_weight:=0.0;var dominant:=idle_clip
 for name in weights:
  var w:float=weights[name];if w<=0.0:continue
  if w>max_weight:dominant=name;max_weight=w
  var c:Dictionary=clips[name];var a:Animation=c.animation;var time:=_time_for(name,a)
  var p:PackedInt32Array=c.p;var q:PackedInt32Array=c.q;var s:PackedInt32Array=c.s
  var t:=w/(done+w)
  for i in range(rest_p.size()):
   var pp:Vector3=rest_p[i] if p[i]<0 else a.position_track_interpolate(p[i],time)*motion_scale
   var qq:Quaternion=rest_q[i] if q[i]<0 else a.rotation_track_interpolate(q[i],time)
   var ss:Vector3=rest_s[i] if s[i]<0 else a.scale_track_interpolate(s[i],time)
   positions[i]=positions[i].lerp(pp,t);rotations[i]=rotations[i].slerp(qq,t).normalized();scales[i]=scales[i].lerp(ss,t)
  done+=w
 return {'rotations':rotations,'positions':positions,'scales':scales,'clip':dominant,'phase':phase,'weights':weights,'cadence':choice.rate}

func apply(skeleton:Skeleton3D,pose:Dictionary)->void:
 for i in range(skeleton.get_bone_count()):
  skeleton.set_bone_pose_position(i,pose.positions[i]);skeleton.set_bone_pose_rotation(i,pose.rotations[i]);skeleton.set_bone_pose_scale(i,pose.scales[i])
