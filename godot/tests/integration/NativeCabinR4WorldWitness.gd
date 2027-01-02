extends "res://tests/integration/NativeCabinR4ExitWitness.gd"
## Audit only. CPU-linear-skin all footwear vertices, in the real presented
## world transform; raycast the actual static ground. The rigid-body volume
## (including the intended seat cabin) is reported separately for context.
const CANDIDATE=preload("res://tests/integration/NativeSeatSoleR4Candidate.gd")
const SURFACE_CANDIDATE=preload("res://tests/integration/NativeSeatSoleR4SurfaceCandidate.gd")
var candidate:RefCounted
var upper_delta:=0.
var upper_angle:=0.
const UPPER_MARKS=["Hips","Head","LeftHand","RightHand","B-handProp.L","B-handProp.R","LeftMiddleProximal","RightMiddleProximal"]
var probes:Array=[]
var cabin_frames:Array=[]
var worst_knee_over_hip:=[-INF,-INF]
var max_wheel_error:=0.
var seated_bones:Dictionary={}
var seated_sole_y := INF
var bone_map:=PackedInt32Array()
var boot_rows:=0
var frame_counts=[0,0]
var minimum=[INF,INF]
var min_phase=[0.,0.]
var min_vertex=[-1,-1]
var min_position=[Vector3.ZERO,Vector3.ZERO]
var min_surface=["",""]
var penetrated=[0,0]
var ray_hits=[0,0]
var cabin_hits=[0,0]
var outside_hits=[0,0]

func setup(actor:CharacterBody3D,v:Node3D)->void:
	super(actor,v)
	if OS.get_cmdline_user_args().has("--seat-sole-candidate"):
		candidate=SURFACE_CANDIDATE.new() if OS.get_cmdline_user_args().has("--seat-surface") else CANDIDATE.new()
		candidate.setup(rig)
	var mesh:MeshInstance3D=rig.character_mesh
	var skin:Skin=mesh.skin
	for j in skin.get_bind_count():
		var id:=sk.find_bone(skin.get_bind_name(j))
		if id<0:id=skin.get_bind_bone(j)
		bone_map.append(id)
	var offset:=0
	for surf in mesh.mesh.get_surface_count():
		var arr:Array=mesh.mesh.surface_get_arrays(surf)
		if arr[Mesh.ARRAY_VERTEX]==null:continue
		var vs:PackedVector3Array=arr[Mesh.ARRAY_VERTEX]
		var bs:PackedInt32Array=arr[Mesh.ARRAY_BONES];var ws:PackedFloat32Array=arr[Mesh.ARRAY_WEIGHTS]
		var mat:=mesh.mesh.surface_get_material(surf) as BaseMaterial3D
		var boot_texture:=false
		if mat!=null and mat.albedo_texture!=null:boot_texture=mat.albedo_texture.resource_path.to_lower().contains("boot")
		var n:int=int(float(bs.size())/maxi(vs.size(),1))
		for i in vs.size():
			var rows:Array=[]
			var foot_weight:=0.
			for k in n:
				var bind:=bs[i*n+k];var weight:=ws[i*n+k]
				if weight<=0.000001 or bind<0 or bind>=bone_map.size() or bone_map[bind]<0:continue
				var id:=bone_map[bind];var name:=String(sk.get_bone_name(id))
				if name.contains("Foot") or name.contains("Toes"):foot_weight+=weight
				rows.append([id,skin.get_bind_pose(bind)*vs[i],weight])
			if boot_texture or foot_weight>.00001:
				if boot_texture:boot_rows+=1
				if not rows.is_empty():probes.append([offset+i,rows])
		offset+=vs.size()
	print("Full footwear surface candidates ",probes.size()," including authored boot-material ",boot_rows," of total ",offset," vertices")

func begin()->void:
	super()
	if candidate!=null:candidate.begin(p)

func apply(t:float,exiting:bool)->void:
	super(t,exiting)
	if candidate!=null:
		var before:Array[Transform3D]=[]
		for name:String in UPPER_MARKS:before.append(sk.get_bone_global_pose(ids[name]))
		candidate.correct(self,t,exiting)
		for j in UPPER_MARKS.size():
			var after:=sk.get_bone_global_pose(ids[UPPER_MARKS[j]])
			upper_delta=maxf(upper_delta,after.origin.distance_to(before[j].origin))
			var a:=after.basis.orthonormalized().get_rotation_quaternion()
			var b:=before[j].basis.orthonormalized().get_rotation_quaternion()
			var diff:Quaternion=(a.inverse()*b).normalized()
			upper_angle=maxf(upper_angle,rad_to_deg(2.*atan2(Vector3(diff.x,diff.y,diff.z).length(),absf(diff.w))))
	measure(t,1 if exiting else 0)
	capture_cabin(t,exiting)

func measure(t:float,phase:int)->void:
	var transforms:Array[Transform3D]=[]
	for i in sk.get_bone_count():transforms.append(sk.global_transform*sk.get_bone_global_pose(i))
	var space:=p.get_world_3d().direct_space_state
	var skip:Array[RID]=[p.get_rid(),car.get_rid()]
	var rq:=PhysicsRayQueryParameters3D.create(Vector3.ZERO,Vector3.DOWN,1,skip)
	var pq:=PhysicsPointQueryParameters3D.new();pq.collision_mask=16;pq.exclude=[p.get_rid()]
	var low:=INF;var car_count:=0;var hits:=0
	var seated := t>=.9999
	var car_inverse := car.global_transform.affine_inverse()
	for r in probes:
		var point:=Vector3.ZERO
		for influence in r[1]:point+=(transforms[influence[0]]*Vector3(influence[1]))*float(influence[2])
		if seated:seated_sole_y=minf(seated_sole_y,(car_inverse*point).y)
		rq.from=point+Vector3.UP*.38;rq.to=point-Vector3.UP*.38
		var hit:Dictionary=space.intersect_ray(rq)
		if not hit.is_empty():
			hits+=1
			var y:=point.y-Vector3(hit.position).y
			low=minf(low,y)
			if y<minimum[phase]:
				minimum[phase]=y;min_phase[phase]=t;min_vertex[phase]=r[0]
				min_position[phase]=point;min_surface[phase]=str(hit.collider.get_path())
		pq.position=point
		if not space.intersect_point(pq,1).is_empty():car_count+=1
	ray_hits[phase]+=hits;frame_counts[phase]+=1
	if low<-.012:
		penetrated[phase]+=1
		print("deep penetration actual phase=",phase," t=",t," min=",low," m")
	if car_count>0:
		if t<.24:outside_hits[phase]+=1
		else:cabin_hits[phase]+=1
func capture_cabin(t:float,exiting:bool)->void:
	var names:=["Hips","LeftUpperLeg","LeftLowerLeg","LeftFoot","LeftToes","RightUpperLeg","RightLowerLeg","RightFoot","RightToes","LeftUpperArm","LeftLowerArm","LeftHand","RightUpperArm","RightLowerArm","RightHand","Head","LeftMiddleProximal","RightMiddleProximal"]
	var phase:=1 if exiting else 0
	var joints:Dictionary={}
	for name:String in names:
		var v:=car.to_local(world(name))
		joints[name]=[v.x,v.y,v.z]
	if t>.97:
		for side:String in ["Left","Right"]:
			var height:float=joints[side+"LowerLeg"][1]-joints["Hips"][1]
			worst_knee_over_hip[phase]=maxf(worst_knee_over_hip[phase],height)
	if not exiting and t>=.9999:
		seated_bones=joints
		var rim:=STEERING_FRAME.sample(car.to_local(car.get_anchor("wheel_grip_l").origin),car.to_local(car.get_anchor("wheel_grip_r").origin))
		max_wheel_error=maxf(car.to_local(world("LeftMiddleProximal")).distance_to(rim[0]),car.to_local(world("RightMiddleProximal")).distance_to(rim[1]))
	if not OS.get_cmdline_user_args().has("--seat-cabin-json"):return
	var matrices:Array=[]
	var car_from_skin:=car.global_transform.affine_inverse()*sk.global_transform
	for i in sk.get_bone_count():
		var f:=car_from_skin*sk.get_bone_global_pose(i)
		matrices.append([f.basis.x.x,f.basis.y.x,f.basis.z.x,f.origin.x,f.basis.x.y,f.basis.y.y,f.basis.z.y,f.origin.y,f.basis.x.z,f.basis.y.z,f.basis.z.z,f.origin.z,0.,0.,0.,1.])
	cabin_frames.append({"t":t,"exiting":exiting,"door":car.get_door_ratio(),"joints":joints,"matrices":matrices})

func report_cabin(output:String)->void:
	print("Cabin actual final hip/knee/feet/arms ",seated_bones)
	print("Seated knee over hip ",worst_knee_over_hip,"m; wheel knot error ",max_wheel_error,"m; sole y ",seated_sole_y)
	if not output.is_empty():
		var names:Array=[]
		for i in sk.get_bone_count():names.append(String(sk.get_bone_name(i)))
		var file:=FileAccess.open(output,FileAccess.WRITE)
		if file!=null:file.store_string(JSON.stringify({"bone_names":names,"frames":cabin_frames,"seated":seated_bones}));file.close()
