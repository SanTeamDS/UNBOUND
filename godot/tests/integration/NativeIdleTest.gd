extends SceneTree
## Paired samples of the captured idle and bounded procedural neutral pose.
const Gait=preload("res://game/player/native_gait.gd")
const Body=preload("res://native_assets/native_body.scn")
const Bank=preload("res://native_assets/kevin_ground_native.res")
var sk:Skeleton3D
var rig:Node3D
var gait
var articulation=preload("res://game/player/native_articulation.gd").new()
var count:=0
var failures:=0
func _initialize()->void:call_deferred("run")
func pos(name:String)->Vector3:return sk.get_bone_global_pose(sk.find_bone(name)).origin
func check(ok:bool,label:String)->void:
 count+=1
 if not ok:failures+=1;printerr("FAIL: ",label)
func foot(name:String)->Transform3D:return sk.get_bone_global_pose(sk.find_bone(name))
func angles()->Array[float]:
 var a:Array[float]=[]
 for side in ["Left","Right"]:
  a.append(rad_to_deg((pos(side+"LowerLeg")-pos(side+"UpperLeg")).angle_to(pos(side+"Foot")-pos(side+"LowerLeg"))))
  a.append(rad_to_deg((pos(side+"LowerArm")-pos(side+"UpperArm")).angle_to(pos(side+"Hand")-pos(side+"LowerArm"))))
 a.append(rad_to_deg((pos("Head")-pos("Neck")).angle_to(Vector3.UP)))
 return a
func put_pose(pose:Dictionary)->void:
 gait.apply(sk,pose);articulation.apply(sk);sk.force_update_all_bone_transforms()
func run()->void:
 rig=Body.instantiate();root.add_child(rig)
 sk=rig.get_node("GeneralSkeleton");articulation.configure(sk);gait=Gait.new();gait.configure(sk,Bank)
 var smallest:=180.
 var largest:=0.
 var elbow_low:=180.
 var elbow_high:=0.
 var foot_pos_error:=0.
 var foot_rot_error:=0.
 var hip_min:=INF
 var hip_max:=-INF
 var ankle_heading_error:=0.
 var head_error:=0.
 for n in range(162):
  gait.idle_time=float(n)/60.
  gait.idle_relaxation=0.
  var base:Dictionary=gait.sample(0.,Vector3.ZERO)
  put_pose(base)
  if n==15:_capture("before.bin")
  var before:=angles()
  var contacts:Array[Transform3D]=[]
  for name in ["LeftFoot","RightFoot","LeftToes","RightToes"]:
   contacts.append(foot(name))
  var head_q:=foot("Head").basis.orthonormalized().get_rotation_quaternion()
  gait.idle_relaxation=1.
  var after:Dictionary=gait.sample(0.,Vector3.ZERO)
  put_pose(after)
  if n==15:_capture("after.bin")
  var ang:=angles()
  var y:=pos("Hips").y
  hip_min=minf(hip_min,y);hip_max=maxf(hip_max,y)
  smallest=minf(smallest,minf(ang[0],ang[2]));largest=maxf(largest,maxf(ang[0],ang[2]))
  elbow_low=minf(elbow_low,minf(ang[1],ang[3]));elbow_high=maxf(elbow_high,maxf(ang[1],ang[3]))
  for k in 4:
   var name:String=["LeftFoot","RightFoot","LeftToes","RightToes"][k]
   var now:=foot(name)
   foot_pos_error=maxf(foot_pos_error,now.origin.distance_to(contacts[k].origin))
   foot_rot_error=maxf(foot_rot_error,rad_to_deg(now.basis.orthonormalized().get_rotation_quaternion().angle_to(contacts[k].basis.orthonormalized().get_rotation_quaternion())))
  head_error=maxf(head_error,rad_to_deg(foot("Head").basis.orthonormalized().get_rotation_quaternion().angle_to(head_q)))
  if n%40==0:print("IDLE pair frame=",n," angles before=",before," after=",ang," hip=",y)
 check(smallest>=7. and largest<=15.,"soft knees, no squat or extension lock")
 check(elbow_low>10. and elbow_high<32.,"natural elbow relaxation")
 check(foot_pos_error<.001 and foot_rot_error<.13,"preserve original four contact transforms")
 check(hip_max-hip_min>.0004 and hip_max-hip_min<.025,"retain source breathing/weight micro-motion")
 check(head_error<.16,"preserve head gaze direction")
 print("IDLE paired 162 frames knee range=",smallest,"..",largest," elbow range=",elbow_low,"..",elbow_high,
 " foot_error_mm=",1000.*foot_pos_error," foot_orientation_deg=",foot_rot_error," hip_breath_mm=",1000.*(hip_max-hip_min)," gaze_deg=",head_error)
 for fps in [30,60,120]:
  gait.reset()
  var dt:float=1./float(fps)
  var peak_step:=0.
  var prev:=Vector3.ZERO
  var gate_error:=0.
  var settled:=false
  for k in range(fps*5):
   var t:float=float(k)/float(fps)
   var speed:=0.
   var turn:=0.
   if t<1.:speed=1.52
   elif t<1.6:speed=lerpf(1.52,0.,(t-1.)/.6)
   elif t>3.1 and t<3.6:turn=1.2
   elif t>4.0:speed=1.52*smoothstep(4.,4.7,t)
   var pose:Dictionary=gait.sample(dt,Vector3(0,0,-speed),false,turn,true)
   put_pose(pose)
   var y:=pos("Hips")
   if k>0 and speed<.035 and absf(turn)<.1:
    peak_step=maxf(peak_step,absf(y.y-prev.y))
   prev=y
   if t>2.7 and t<3.:settled=settled or gait.idle_relaxation>.999
  gait.reset()
  for k in range(fps):
   var off:Dictionary=gait.sample(dt,Vector3.ZERO,false,0.,false)
   var base_relax:float=gait.idle_relaxation
   gate_error=maxf(gate_error,base_relax)
   put_pose(off)
  check(settled and peak_step<.025,"settled idle with bounded transition "+str(fps))
  check(gate_error==0.,"special-action gate never enables idle "+str(fps))
  print("IDLE transition fps=",fps," max idle pelvis step_mm=",1000.*peak_step," gate=",gate_error)
 print("NATIVE_IDLE checks=",count," failures=",failures)
 rig.free();quit(0 if failures==0 else 1)
# Optional local review export of the exact posed, skinned mesh and UVs.
# Uses the same private software-view schema as character_visual_probe.gd.
func _capture(name:String)->void:
 var dir:=OS.get_environment("UNBOUND_IDLE_REVIEW_DIR")
 if dir.is_empty():return
 var file:=FileAccess.open(dir.path_join(name),FileAccess.WRITE)
 if file==null:return
 var node:MeshInstance3D=sk.get_node("HumanM_BodyMesh")
 var binds:Array[Transform3D]=[]
 for b in node.skin.get_bind_count():
  var id:=sk.find_bone(node.skin.get_bind_name(b))
  if id<0:id=node.skin.get_bind_bone(b)
  binds.append(sk.get_bone_global_pose(id)*node.skin.get_bind_pose(b))
 file.store_32(node.mesh.get_surface_count())
 for surf in node.mesh.get_surface_count():
  var a:=node.mesh.surface_get_arrays(surf)
  var m:=node.get_active_material(surf) as BaseMaterial3D
  file.store_pascal_string(m.albedo_texture.resource_path if m and m.albedo_texture else "")
  var verts:PackedVector3Array=a[Mesh.ARRAY_VERTEX]
  var normals:PackedVector3Array=a[Mesh.ARRAY_NORMAL]
  var bones:PackedInt32Array=a[Mesh.ARRAY_BONES]
  var weights:PackedFloat32Array=a[Mesh.ARRAY_WEIGHTS]
  var slots:=int(weights.size()/verts.size())
  for i in verts.size():
   var p:=Vector3.ZERO
   var normal:=Vector3.ZERO
   for j in slots:
    var k:=i*slots+j
    var wt:=weights[k]
    if wt<=.00001:continue
    var transform:=binds[bones[k]]
    p+=(transform*verts[i])*wt
    normal+=(transform.basis*normals[i])*wt
   verts[i]=p;normals[i]=normal.normalized()
  var uv:PackedVector2Array=a[Mesh.ARRAY_TEX_UV]
  var idx:PackedInt32Array=a[Mesh.ARRAY_INDEX]
  for block:PackedByteArray in [verts.to_byte_array(),normals.to_byte_array(),uv.to_byte_array(),idx.to_byte_array()]:
   file.store_32(block.size());file.store_buffer(block)
 file.close()