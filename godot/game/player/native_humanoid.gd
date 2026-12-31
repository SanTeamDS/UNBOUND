extends Node3D
## Native Kevin Iglesias model + original game-ready animation tracks.
## Authored source poses plus bounded, procedural wrist, stance and airborne corrections.
## The collision capsule owns translation; native geometry and animation resources stay intact.
const NATIVE_BODY=preload("res://native_assets/native_body.scn")
const GROUND_BANK=preload("res://native_assets/kevin_ground_native.res")
const GROUND_DRIVER=preload("res://game/player/native_gait.gd")
const FLOOR_SUPPORT=preload("res://game/player/native_floor_support.gd")
const LEDGE_GRIP=preload("res://game/player/native_ledge_grip.gd")
const AIR_CONTACT=preload("res://game/player/native_air_contact.gd")
const JUMP_BANK_PATH="res://native_assets/jump_native.res"
const PARK_BANK_PATH="res://native_assets/parkour_native.res"
const EQUIP_BANK_PATH="res://native_assets/equipment_native.res"
const JUMP_SELECTOR_PATH="res://game/player/jump_clip_state.gd"
const EQUIP_PROPS_PATH="res://game/player/native_equipment_props.gd"

var _courier_support:RefCounted
var body:Node3D
var skeleton:Skeleton3D
var character_mesh:MeshInstance3D
var bones:Dictionary={}
var props:Array[Node3D]=[null,null,null,null]
var sockets:Dictionary={}
var equipment_socket:Node3D
var _equipment_adapter:RefCounted
var _equipment_gesture:Node
var _gait=GROUND_DRIVER.new()
var _upper_motion=preload("res://game/player/native_upper_motion.gd").new()
var _articulation=preload("res://game/player/native_articulation.gd").new()
var _floor=FLOOR_SUPPORT.new()
var _ledge_grip=LEDGE_GRIP.new()
var _air_contact=AIR_CONTACT.new()
var _base_offset:=Vector3.ZERO
var _jump_selector:RefCounted
var _clip_map:Dictionary={}
var _rest_p:Array[Vector3]=[]
var _rest_q:Array[Quaternion]=[]
var _rest_s:Array[Vector3]=[]
var _upper:PackedByteArray=PackedByteArray()
var _root_bone:=-1
var _hips_bone:=-1
var _park_origin:Dictionary={}
var _native_anchor_active:=false
var _native_anchor_local:=Vector3.ZERO
var _native_anchor_scale:=1.0
var _phase:=0.0
var _jump_kind:=""
var _jump_phase:=0.0
var _jump_vy:=0.0
var _jump_takeoff:=0.0
var _on_ground:=true
var _park_progress:=0.0
var _park_active:=false
var _park_height:=0.0
var _park_depth:=0.0
var _park_entry_speed:=0.0
var _park_airborne:=false
var _ledge_local:=Vector3.ZERO
var _terrain_recent:=false
var _ground_delta:=0.0
var _terrain_sole_offset:=0.0
var _terrain_lift:Array[float]=[0.0,0.0]
var _leg_chain:Array=[]
# One range per unique shoe vertex. Preserve skin influence order for both
# stair probes and the post-exit contact correction.
class Shoe:
	var starts:=PackedInt32Array([0])
	var bones:=PackedInt32Array()
	var local_points:=PackedVector3Array()
	var weights:=PackedFloat32Array()

	func add(influences:Array)->void:
		for influence in influences:
			bones.append(influence[0])
			local_points.append(influence[1])
			weights.append(influence[2])
		starts.append(bones.size())

	func point(index:int,poses:Array[Transform3D])->Vector3:
		var result:=Vector3.ZERO
		for j in range(starts[index],starts[index+1]):
			result+=(poses[bones[j]]*local_points[j])*weights[j]
		return result

var _terrain_verts:Array[Shoe]=[Shoe.new(),Shoe.new()]
var _terrain_poses:Array[Transform3D]=[]

func _sample_terrain_pose()->void:
	_terrain_poses.resize(skeleton.get_bone_count())
	for i in _terrain_poses.size():
		_terrain_poses[i]=skeleton.get_bone_global_pose(i)

var _terrain_vertex_count:=0
var _terrain_grace:=0.0
var _terrain_was_air:=false
var terrain_ray_count:=0
var _previous_yaw:=0.0
var _yaw_ready:=false
var _elapsed:=0.0
var _equip_elapsed:=0.0
var _attack_elapsed:=-1.0
var _attack_clip:=""
var _prev_attack:=0.0
var _last_mode:=0
var _state_key:=""
var _blend_elapsed:=0.0
var _blend_duration:=.12
var _leaving_parkour:=false
var _near_floor_hang:=false
var _near_floor_release:=false
var _near_floor_ray:=PhysicsRayQueryParameters3D.new()
var _landing_visual:=false
var _landing_move_weight:=0.0
var _leg_match:Array[int]=[]
var _from:Dictionary={}
var _current:Dictionary={}
var _offset_from:=Vector3.ZERO
var current_clip:="idle"
var current_clip_time:=0.0
var current_clip_source:="Kevin Iglesias native"
var current_gap:=""

func _ready()->void:
	body=NATIVE_BODY.instantiate()
	body.name="AuthoredCharacter"
	# Source humanoid faces +Z. Unbound physics/camera forward is -Z.
	body.rotation.y=PI
	add_child(body)
	skeleton=body.get_node("GeneralSkeleton")
	_articulation.configure(skeleton)
	character_mesh=skeleton.get_node("HumanM_BodyMesh")
	_root_bone=skeleton.find_bone("Root")
	_hips_bone=skeleton.find_bone("Hips")
	var spine:=skeleton.find_bone("Spine")
	_upper.resize(skeleton.get_bone_count())
	for i in skeleton.get_bone_count():
		var t:=skeleton.get_bone_rest(i)
		_rest_p.append(t.origin);_rest_q.append(t.basis.get_rotation_quaternion());_rest_s.append(t.basis.get_scale())
		bones[skeleton.get_bone_name(i)]=i
		var a:=i
		while a>=0:
			if a==spine:_upper[i]=1;break
			a=skeleton.get_bone_parent(a)
	# Compatibility aliases for diagnostics; map names only, never alter poses.
	for pair in [["Spine1","Chest"],["Spine2","Chest"]]:
		bones[pair[0]]=skeleton.find_bone(pair[1])
	for side in ["Left","Right"]:
		for pair in [["Arm","UpperArm"],["ForeArm","LowerArm"],["UpLeg","UpperLeg"],["Leg","LowerLeg"],["ToeBase","Toes"]]:
			bones[side+pair[0]]=skeleton.find_bone(side+pair[1])
	_gait.configure(skeleton,GROUND_BANK)
	_upper_motion.configure(skeleton)
	for side in ["Left","Right"]:
		_leg_chain.append([skeleton.find_bone(side+"UpperLeg"),skeleton.find_bone(side+"LowerLeg"),skeleton.find_bone(side+"Foot")])
	for name in ["LeftUpperLeg","LeftLowerLeg","LeftFoot","RightUpperLeg","RightLowerLeg","RightFoot"]:
		var i:=skeleton.find_bone(name)
		if i>=0:_leg_match.append(i)
	if ResourceLoader.exists("res://game/player/courier_support.gd"):
		_courier_support=load("res://game/player/courier_support.gd").new();_courier_support.init(skeleton,character_mesh)
	_floor.configure(skeleton)
	_configure_terrain_vertices()
	_ledge_grip.configure(skeleton,character_mesh)
	_air_contact.configure(skeleton,character_mesh)
	for row in [["res://native_assets/landing_motion.res","Quaternius CC0, adapted on Kevin rig"],[JUMP_BANK_PATH,"Kevin native jump"],[PARK_BANK_PATH,"KinemIQ authored parkour (Godot BoneMap)"],[EQUIP_BANK_PATH,"Kevin Iglesias native Soldier/Melee; unarmed UAL1 (Godot BoneMap)"]]:
		if ResourceLoader.exists(row[0]):_register_bank(load(row[0]),row[1])
	if ResourceLoader.exists(JUMP_SELECTOR_PATH):
		_jump_selector=load(JUMP_SELECTOR_PATH).new()
		_jump_selector.configure_rig(skeleton)
	if ResourceLoader.exists(EQUIP_PROPS_PATH):
		_equipment_adapter=load(EQUIP_PROPS_PATH).new()
		var setup:Dictionary=_equipment_adapter.build(self,skeleton)
		props.assign(setup.get("props",props));sockets=setup.get("sockets",{})
		_equipment_adapter.configure_display(skeleton)
		equipment_socket=setup.get("primary",null)
		_equipment_gesture=setup.get("gesture",null)
	update_pose(0.0,Vector3.ZERO,true,"idle",0,0.0)

func _register_bank(bank:AnimationLibrary,source:String)->void:
	for name in bank.get_animation_list():
		var a:Animation=bank.get_animation(name)
		var p:=PackedInt32Array();var r:=PackedInt32Array();var s:=PackedInt32Array()
		p.resize(_rest_p.size());r.resize(_rest_p.size());s.resize(_rest_p.size());p.fill(-1);r.fill(-1);s.fill(-1)
		for t in a.get_track_count():
			var path:=a.track_get_path(t)
			if path.get_subname_count()==0:continue
			var b:=skeleton.find_bone(path.get_subname(0))
			if b<0:continue
			match a.track_get_type(t):
				Animation.TYPE_POSITION_3D:p[b]=t
				Animation.TYPE_ROTATION_3D:r[b]=t
				Animation.TYPE_SCALE_3D:s[b]=t
		_clip_map[String(name)]={"animation":a,"p":p,"q":r,"s":s,"source":source}

func has_native_clip(name:String)->bool:return _clip_map.has(name)
func native_clip_length(name:String)->float:return _clip_map[name].animation.length if has_native_clip(name) else 0.0
func native_clip_loops(name:String)->bool:return has_native_clip(name) and _clip_map[name].animation.loop_mode!=Animation.LOOP_NONE

func _sample_clip(name:String,time:float,loop:bool=false)->Dictionary:
	if not has_native_clip(name):return {}
	var c:Dictionary=_clip_map[name];var a:Animation=c.animation
	var t:=fposmod(maxf(time,0.0),maxf(a.length,.0001)) if loop else clampf(time,0.,a.length)
	var positions:Array[Vector3]=_rest_p.duplicate();var rotations:Array[Quaternion]=_rest_q.duplicate();var scales:Array[Vector3]=_rest_s.duplicate()
	var p:PackedInt32Array=c.p;var q:PackedInt32Array=c.q;var s:PackedInt32Array=c.s
	for i in positions.size():
		if p[i]>=0:positions[i]=a.position_track_interpolate(p[i],t)*skeleton.motion_scale
		if q[i]>=0:rotations[i]=a.rotation_track_interpolate(q[i],t).normalized()
		if s[i]>=0:scales[i]=a.scale_track_interpolate(s[i],t)
	# Actual controller owns translation. Preserve the authored pelvis, spine,
	# arm/leg etc, extract ONLY duplicated character root track displacement.
	if _root_bone>=0:positions[_root_bone]=_rest_p[_root_bone]
	return {"positions":positions,"rotations":rotations,"scales":scales,"clip":name,"time":t,"phase":t/maxf(a.length,.0001),"source":c.source}

func _mix(a:Dictionary,b:Dictionary,w:float,upper_only:bool=false)->Dictionary:
	if a.is_empty():return b
	if b.is_empty():return a
	var pp:Array[Vector3]=a.positions.duplicate();var qq:Array[Quaternion]=a.rotations.duplicate();var ss:Array[Vector3]=a.scales.duplicate()
	for i in pp.size():
		if upper_only and _upper[i]==0:continue
		pp[i]=pp[i].lerp(b.positions[i],w);qq[i]=qq[i].slerp(b.rotations[i],w).normalized();ss[i]=ss[i].lerp(b.scales[i],w)
	return {"positions":pp,"rotations":qq,"scales":ss,"clip":b.get("clip",""),"phase":b.get("phase",0.0),"time":b.get("time",0.0),"source":b.get("source","")}

# Source parkour captures carry translation on Hips (not Root). Extract
# the actual authored forward displacement plus the height of the lower
# authored foot/toe anchor; the collision-checked capsule supplies travel.
# This is a whole-body translation ONLY, never a limb correction. The
# source pelvis motion relative to the foot line, lateral movement and
# entire anatomical pose remain untouched.
# Choose the closest phase of the destination's authored cyclic locomotion.
# Only at a full-body action exit/contact, never during normal walking.
# Comparing local joint orientations omits the non-comparable world/root
# translation; the real capsule continues to control horizontal momentum.
func _ground_source(ground:Dictionary)->String:
	var name:=String(ground.get("clip",""))
	if name.begins_with("cmu_"):return "CMU motion capture + Kevin native arms" if "short" in name else "CMU motion capture"
	return "Kevin Iglesias original game clips"

func _phase_matched_ground(reference:Dictionary,velocity:Vector3,aiming:bool,turn_rate:float)->Dictionary:
	if reference.is_empty() or Vector2(velocity.x,velocity.z).length()<.24:return _gait.sample(0.0,velocity,aiming,turn_rate)
	var old:float=_gait.phase
	var best_phase:=old
	var best_cost:=INF
	for n in range(13):
		var p:=old if n==12 else float(n)/12.0
		_gait.phase=p
		var candidate:Array[Quaternion]=_gait.match_rotations(velocity,aiming,turn_rate,_leg_match)
		var cost:=.012*absf(wrapf(p-old,-.5,.5))
		for i in _leg_match:
			var a:Quaternion=reference.rotations[i];var b:Quaternion=candidate[i]
			cost+=1.0-absf(a.dot(b))
		if cost<best_cost:best_phase=p;best_cost=cost
	_gait.phase=best_phase
	return _gait.sample(0.0,velocity,aiming,turn_rate)

func _source_anchor(pose:Dictionary)->Vector2:
	var globals:Array[Transform3D]=[]
	for i in skeleton.get_bone_count():
		var f:=Transform3D(Basis(pose.rotations[i]).scaled(pose.scales[i]),pose.positions[i])
		var par:=skeleton.get_bone_parent(i)
		globals.append(globals[par]*f if par>=0 else f)
	var foot_y:=INF
	for bone in ["LeftFoot","RightFoot","LeftToes","RightToes"]:
		var i:=skeleton.find_bone(bone)
		if i>=0:foot_y=minf(foot_y,globals[i].origin.y)
	return Vector2(globals[_hips_bone].origin.z,foot_y)

func _authored_parkour_offset(name:String,pose:Dictionary)->Vector3:
	if not _park_origin.has(name):_park_origin[name]=_source_anchor(_sample_clip(name,0.0))
	var start:Vector2=_park_origin[name];var now:=_source_anchor(pose)
	# Source forward +Z, game forward -Z after the 180-degree body rotation.
	return Vector3(0.,start.y-now.y,now.x-start.x)

func set_action_context(progress:float,ledge_local:Vector3,height:float,active:bool)->void:
	_park_progress=clampf(progress,0.0,1.0);_park_active=active;_park_height=height;_ledge_local=ledge_local
	_native_anchor_active=false
func set_native_parkour_anchor(anchor_local:Vector3,motion_scale:float=1.0)->void:
	_native_anchor_active=true;_native_anchor_local=anchor_local;_native_anchor_scale=motion_scale

func get_air_grip_chains()->Array:
	return _ledge_grip.get_chains()
func set_ledge_contact_world(left:Vector3,right:Vector3,outward:Vector3,weight:float,caught:bool,edge_world:Vector3=Vector3.INF)->void:
	_ledge_grip.set_contact(left,right,outward,weight,caught,edge_world)
func set_air_wall_reach(outward_world:Vector3,weight:float,wall_world:Vector3=Vector3.INF)->void:
	_ledge_grip.set_wall(outward_world,weight,wall_world)

func set_ground_context(signed_delta:float,recent:bool)->void:
	_ground_delta=signed_delta;_terrain_recent=recent
func set_parkour_geometry(depth:float,entry_speed:float,airborne:bool)->void:
	_park_depth=depth;_park_entry_speed=entry_speed;_park_airborne=airborne
func set_jump_context(kind:String,phase:float,vertical_velocity:float,takeoff_speed:float,grounded:bool)->void:
	_jump_kind=kind;_jump_phase=phase;_jump_vy=vertical_velocity;_jump_takeoff=takeoff_speed;_on_ground=grounded

# Terrain-only visual support. Choose actual skinned sole probe extrema
# per foot (16 per side, including toe/heel extrema) and at most 32 vertical
# queries. Preserve source clips, do not bend legs or modify physics.
# On a real tread only, adjust the already-authored leg contact by the
# measured vertical error. Keep authored bend direction and shoe rotation,
# preserve segment lengths, no independent joint animation. This avoids
# translating every body part for a single toe touching a higher step.
func _set_global_bone_rotation(id:int,q:Quaternion)->void:
	var par:=skeleton.get_bone_parent(id)
	var parent_q:=skeleton.get_bone_global_pose(par).basis.get_rotation_quaternion() if par>=0 else Quaternion.IDENTITY
	var local:Quaternion=(parent_q.inverse()*q).normalized()
	skeleton.set_bone_pose_rotation(id,local)
	_current.rotations[id]=local

func _raise_authored_foot(side:int,lift:float)->float:
	if lift<=.0005:return 0.0
	var ids:Array=_leg_chain[side]
	if ids[0]<0 or ids[1]<0 or ids[2]<0:return 0.0
	var h:=skeleton.get_bone_global_pose(ids[0]);var k:=skeleton.get_bone_global_pose(ids[1]);var f:=skeleton.get_bone_global_pose(ids[2])
	var a:=h.origin;var b:=k.origin;var c:=f.origin
	var l1:=a.distance_to(b);var l2:=b.distance_to(c)
	if minf(l1,l2)<.01:return 0.0
	var target:=c
	var knee:=b
	var accepted:=false
	# The source sprint already brings the leading knee high. Never raise
	# it above the authored high knee/hip line just to fit a higher tread;
	# use the bounded remaining body support instead. This prevents a knee
	# from entering the torso during an especially high running stride.
	var knee_limit:=maxf(b.y+.003,a.y+.012)
	var lower_bound:=0.0;var upper_bound:=lift
	var best_target:=c;var best_knee:=b
	for attempt in range(7):
		target=c+Vector3.UP*lift
		var ray:=target-a
		var reach:=clampf(ray.length(),absf(l1-l2)+.002,l1+l2-.001)
		var axis:=ray.normalized();target=a+axis*reach
		var bend:Vector3=b-a-axis*(b-a).dot(axis)
		if bend.length_squared()<.000004:bend=Vector3(0.,0.,1.)-axis*axis.z
		if bend.length_squared()<.000001:return 0.0
		var along:float=(l1*l1-l2*l2+reach*reach)/(2.0*reach)
		var off:=sqrt(maxf(0.,l1*l1-along*along))
		knee=a+axis*along+bend.normalized()*off
		if knee.y<=knee_limit+.001:
			accepted=true;best_target=target;best_knee=knee;lower_bound=lift
			if attempt==0:break
		else:upper_bound=lift
		lift=(lower_bound+upper_bound)*.5
	if not accepted:return 0.0
	target=best_target;knee=best_knee
	var upper_q:=Quaternion((b-a).normalized(),(knee-a).normalized())*h.basis.get_rotation_quaternion()
	var lower_q:=Quaternion((c-b).normalized(),(target-knee).normalized())*k.basis.get_rotation_quaternion()
	_set_global_bone_rotation(ids[0],upper_q)
	_set_global_bone_rotation(ids[1],lower_q)
	_set_global_bone_rotation(ids[2],f.basis.get_rotation_quaternion())
	skeleton.force_update_all_bone_transforms()
	return skeleton.get_bone_global_pose(ids[2]).origin.y-c.y

# Surface points for stair probing need heel/toe perimeter as well as
# the lowest flat sole. Precache exact bind-weighted shoe vertices once.
# Runtime uses at most sixteen spatially distributed rays per shoe.
func _configure_terrain_vertices()->void:
	var skin:Skin=character_mesh.skin
	var seen:Array=[{},{}]
	var bind_ids:Array[int]=[]
	for b in skin.get_bind_count():
		var idx:=skeleton.find_bone(skin.get_bind_name(b)) if skin.get_bind_name(b)!=&"" else skin.get_bind_bone(b)
		bind_ids.append(idx)
	for surf in character_mesh.mesh.get_surface_count():
		var arrays:Array=character_mesh.mesh.surface_get_arrays(surf)
		var vv:PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
		var bb:PackedInt32Array=arrays[Mesh.ARRAY_BONES];var ww:PackedFloat32Array=arrays[Mesh.ARRAY_WEIGHTS]
		var count:int=bb.size()/vv.size()
		for n in vv.size():
			var best:=0
			for k in range(1,count):
				if ww[n*count+k]>ww[n*count+best]:best=k
			var bone:=skeleton.get_bone_name(bind_ids[bb[n*count+best]])
			if not bone.ends_with("Foot") and not bone.ends_with("Toes"):continue
			var weights:Array=[]
			for k in count:
				var idx:=n*count+k;var weight:=ww[idx]
				if weight>.0001:
					var bind:=bb[idx];weights.append([bind_ids[bind],skin.get_bind_pose(bind)*vv[n],weight])
			var side:=0 if bone.begins_with("Left") else 1
			var key:=str(weights)
			if not seen[side].has(key):
				seen[side][key]=true;_terrain_verts[side].add(weights);_terrain_vertex_count+=1

func _terrain_candidates(side:Array)->Array[Vector3]:
	var result:Array[Vector3]=[]
	if side.is_empty():return result
	var front:Vector3=side[0];var back:Vector3=side[0];var right:Vector3=side[0];var left:Vector3=side[0]
	for point:Vector3 in side:
		if point.z>front.z:front=point
		if point.z<back.z:back=point
		if point.x>right.x:right=point
		if point.x<left.x:left=point
	for point:Vector3 in [front,back,right,left]:
		if not result.has(point):result.append(point)
	var bins:Array=[];bins.resize(12);bins.fill(null)
	for point:Vector3 in side:
		var x:=clampi(floori(3.*(point.x-left.x)/maxf(.001,right.x-left.x)),0,2)
		var z:=clampi(floori(4.*(point.z-back.z)/maxf(.001,front.z-back.z)),0,3)
		var k:=z*3+x
		if bins[k]==null or point.y<Vector3(bins[k]).y:bins[k]=point
	for point in bins:
		if point!=null and not result.has(point):result.append(point)
	return result

func _terrain_support(dt:float,allow_air:bool=false,floor_bound:float=0.)->float:
	terrain_ray_count=0
	if (not _terrain_recent and _terrain_grace<=0.0 and not allow_air) or not is_inside_tree() or get_world_3d()==null:
		_terrain_sole_offset=move_toward(_terrain_sole_offset,0.0,dt*1.6)
		for i in range(2):
			_terrain_lift[i]=move_toward(_terrain_lift[i],0.0,dt*3.0)
			if not allow_air:_raise_authored_foot(i,_terrain_lift[i])
		return _terrain_sole_offset
	var space:=get_world_3d().direct_space_state
	if space==null:return _terrain_sole_offset
	var sides:Array=[[],[]]
	_sample_terrain_pose()
	for i in range(2):
		var shoe:=_terrain_verts[i]
		for vertex in shoe.starts.size()-1:
			sides[i].append(shoe.point(vertex,_terrain_poses))
	var required:Array[float]=[0.0,0.0]
	var parent_body:=get_parent() as CollisionObject3D
	var exclude:Array[RID]=[]
	if parent_body:exclude.append(parent_body.get_rid())
	for i in range(2):
		var side:Array=sides[i]
		if side.is_empty():continue
		var candidates:=_terrain_candidates(side)
		for point in candidates:
			var world:=skeleton.to_global(point)
			var q:=PhysicsRayQueryParameters3D.create(world+Vector3.UP*.44,world-Vector3.UP*.44,1,exclude)
			var hit:=space.intersect_ray(q);terrain_ray_count+=1
			if hit.is_empty() or float(hit.normal.y)<.58:continue
			var relative_height:=float(hit.position.y)-(parent_body.global_position.y if parent_body else global_position.y)
			if relative_height<-.44 or relative_height>(.36 if allow_air else .60):continue
			required[i]=maxf(required[i],body.position.y+float(hit.position.y)-world.y+.012)
	if allow_air:
		# Retain the original airborne clearance bound; do not alter jump legs.
		for i in range(2):_terrain_lift[i]=0.
		_terrain_sole_offset=minf(.17,maxf(clampf(maxf(required[0],required[1]),0.,.17),move_toward(_terrain_sole_offset,0.,dt*3.2)))
		return _terrain_sole_offset
	var both:=minf(required[0],required[1]);var largest:=maxf(required[0],required[1])
	# A smoothed whole-body support handles simultaneous feet or residual
	# beyond the modest .22m permitted ankle correction.
	var root_target:=clampf(maxf(both,largest-.22),0.,.36)
	_terrain_sole_offset=move_toward(_terrain_sole_offset,root_target,dt*(3.3 if root_target>_terrain_sole_offset else 2.4))
	var support:=maxf(maxf(floor_bound,body.position.y),_terrain_sole_offset)
	for i in range(2):
		var needed:=clampf(required[i]-support,0.,.22)
		_terrain_lift[i]=maxf(needed,move_toward(_terrain_lift[i],0.,dt*3.4))
		var applied:=_raise_authored_foot(i,_terrain_lift[i])
		# Preserve actual visible clearance if the source leg cannot reach.
		# The bounded residual is whole body; no second ray query or IK pass.
		support=maxf(support,minf(.36,required[i]-applied))
	_terrain_sole_offset=maxf(_terrain_sole_offset,support)
	return support

# Flat ground can arrest the shoe before a vault-to-gait blend has straightened the leg.
# Resolve only an observed residual after the normal root support cap; never move the camera/capsule.
func _recover_exit_shoe_ground()->void:
	var carrier:=get_parent() as CharacterBody3D
	if carrier==null or not carrier.is_on_floor():return
	for side in 2:
		var low:=Vector3.INF
		# The first correction can change the second foot's global pose.
		_sample_terrain_pose()
		var shoe:=_terrain_verts[side]
		for vertex in shoe.starts.size()-1:
			var p:=shoe.point(vertex,_terrain_poses)
			var world:=skeleton.to_global(p)
			if world.y<low.y:low=world
		if not low.is_finite():continue
		var support:=PhysicsRayQueryParameters3D.create(low+Vector3.UP*.13,low-Vector3.UP*.11,1,[carrier.get_rid()])
		var hit:=get_world_3d().direct_space_state.intersect_ray(support)
		if hit.is_empty() or Vector3(hit.normal).y<.85:continue
		var overlap:=float(hit.position.y)+.001-low.y
		if overlap>.0005 and overlap<.12:_raise_authored_foot(side,overlap)


# Gait composition may react to a real light-object contact already collected
# by the player physics step. Never create a contact, query an object, or
# change terrain, landing, parkour, seating, aim or held equipment.
func _prop_gait_context(parent:Node3D,grounded:bool,action:String,aiming:bool,mode:int)->int:
	if not is_instance_valid(parent) or not parent is CharacterBody3D or not "_foot_prop_contacts" in parent:return 0
	if not grounded or action not in ["free","idle"] or parent._jump_active or parent._land_remaining>0. or parent._roll_elapsed>=0. or parent._post_parkour_grace>0. or not parent._parkour_points.is_empty() or parent._air_hanging or parent._terrain_step_near or parent._step_recent>0. or aiming or mode!=0:return 0
	if not parent._foot_prop_contacts.is_empty():
		var frame:=Engine.get_physics_frames()
		for record in parent._foot_prop_contacts.values():
			if frame-record.x<=ceili(.075*Engine.physics_ticks_per_second):return 2
	return 1

func update_pose(dt:float,local_velocity:Vector3,grounded:bool,action:String,weapon_mode:int,attack_phase:float)->void:
	if skeleton==null:return
	dt=clampf(dt,0.,.05);_elapsed+=dt
	var parent:=get_parent() as Node3D
	var yaw:=parent.rotation.y if parent else rotation.y
	var turn_rate:=angle_difference(_previous_yaw,yaw)/maxf(dt,.001) if _yaw_ready else 0.
	_previous_yaw=yaw;_yaw_ready=true
	var aiming:=false
	if parent and "_aim" in parent:aiming=bool(parent.get("_aim"))
	var mode:=clampi(weapon_mode,0,3)
	if mode!=_last_mode:_equip_elapsed=0.;_attack_elapsed=-1.;_attack_clip="";_last_mode=mode
	_equip_elapsed+=dt
	if attack_phase>0.0 and (_prev_attack<=0.0 or attack_phase+0.12<_prev_attack):
		_attack_elapsed=0.
		var aimed_name:="prop%d_aim_action"%mode
		_attack_clip=aimed_name if aiming and has_native_clip(aimed_name) else "prop%d_action"%mode
	elif _attack_elapsed>=0.0:_attack_elapsed+=dt
	_prev_attack=attack_phase
	var ground:Dictionary=_gait.sample(dt,local_velocity,aiming,turn_rate,grounded and action=="idle" and mode==0 and not _park_active,_prop_gait_context(parent,grounded,action,aiming,mode))
	if ground.is_empty():return
	ground["source"]=_ground_source(ground)
	ground["time"]=float(ground.get("phase",0.0))
	var desired:Dictionary=ground
	var target_offset:=Vector3.ZERO
	var key:="ground"
	var speed:=Vector2(local_velocity.x,local_velocity.z).length()
	current_gap=""
	var special:=false
	var landed_visual:=false
	var jump_choice:Dictionary={}
	if _jump_selector!=null:jump_choice=_jump_selector.choose(action,_jump_kind,_jump_phase,_jump_vy,_jump_takeoff,grounded,dt,String(parent.get("_landing_variant")) if parent and "_landing_variant" in parent else "normal",float(parent.get("_impact_elapsed")) if parent and "_impact_elapsed" in parent else -1.,float(parent.get("_impact_duration")) if parent and "_impact_duration" in parent else 0.)
	# A real low hang can release only a few centimetres above actual ground.
	# Its already-supported feet need a short fade into the real idle/gait,
	# not the full deep landing source which sweeps sleeves through the lip.
	if _near_floor_release and grounded and parent is CharacterBody3D and not parent._release_face.is_empty() and parent._last_drop>=0. and parent._last_drop<=.25 and absf(parent._jump_impact)<=3.2 and jump_choice.has("recovery_progress"):
		_jump_selector.reset();jump_choice={}
	# Gameplay never waits for the extra visual recovery. A newly triggered
	# prepared mock action may blend directly from the current landing pose.
	if grounded and jump_choice.has("recovery_progress") and _attack_elapsed>=0.0 and not jump_choice.has("impact_variant"):
		_jump_selector.reset();jump_choice={}
	if _park_active and action in ["vault","mantle","climb"]:
		special=true;_attack_elapsed=-1.
		var name:=action
		if _park_airborne and action=="climb":
			if has_native_clip("catch"):name="catch"
			elif not _native_anchor_active:current_gap="No aligned air-catch source; climb continuation"
		if has_native_clip(name):
			var start_time:=.32 if _park_airborne and name=="climb" and not _native_anchor_active else 0.0
			desired=_sample_clip(name,lerpf(start_time,native_clip_length(name),_park_progress));key="parkour/"+name
			if parent and "_air_hanging" in parent and bool(parent.get("_air_hanging")):key+="/hold"
			target_offset=_native_anchor_local if _native_anchor_active else _authored_parkour_offset(name,desired)
		else:current_gap="Missing ready "+name;key="missing/"+name
	elif not jump_choice.is_empty() or action in ["jump","fall"]:
		special=true;_attack_elapsed=-1.
		var name:=String(jump_choice.get("clip",""))
		if has_native_clip(name):
			desired=_sample_clip(name,float(jump_choice.get("time",0.0)),bool(jump_choice.get("loop",false)));key="jump/"+name
			_jump_selector.adapt_sample(desired,jump_choice,1.0-maxf(_ledge_grip.overhead_request,_ledge_grip.requested),local_velocity)
			if jump_choice.has("flight_epoch"):key+="/"+str(int(jump_choice.flight_epoch))
			if jump_choice.get("contact_blend",false):key+="/contact"
			if jump_choice.get("impact_variant","") in ["moving","settle"]:key+="/"+String(jump_choice.impact_variant)
			target_offset.y=float(jump_choice.get("root_offset_y",0.0))
			landed_visual=grounded and jump_choice.has("recovery_progress")
			if landed_visual:
				if not _landing_visual:
					_landing_move_weight=smoothstep(.20,2.2,speed)
					ground=_phase_matched_ground(desired,local_velocity,aiming,turn_rate)
					ground["source"]=_ground_source(ground);ground["time"]=float(ground.get("phase",0.0))
				var moving:=_landing_move_weight
				var w:=smoothstep(lerpf(.63,0.0,moving),lerpf(1.0,.30,moving),float(jump_choice.recovery_progress))
				if jump_choice.has("impact_variant"):
					match String(jump_choice.impact_variant):
						"moving":w=smoothstep(.08,.38,float(jump_choice.recovery_progress))
						"settle":w=smoothstep(.52,.90,float(jump_choice.recovery_progress))
						_:w=smoothstep(.74,.98,float(jump_choice.recovery_progress))
				# Keep the original compression/recovery, blend over the
				# matching moving gait instead of forcing a stationary pose.
				if w>0.0:
					var land_source:Dictionary=desired
					desired=_mix(desired,ground,w);target_offset.y*=1.0-w
					if w<.5:
						for metadata in ["clip","phase","time","source"]:desired[metadata]=land_source[metadata]
				if w>=1.0:_jump_selector.reset()
		else:current_gap="Missing ready jump phase: "+action;key="missing/"+action
	else:
		if _state_key.begins_with("parkour/"):
			ground=_phase_matched_ground(_current,local_velocity,aiming,turn_rate)
			ground["source"]=_ground_source(ground);ground["time"]=float(ground.get("phase",0.0));desired=ground
		var action_name:=_attack_clip if not _attack_clip.is_empty() else "prop%d_action"%mode
		var active_action:=_attack_elapsed>=0.0 and has_native_clip(action_name) and _attack_elapsed<native_clip_length(action_name)
		if _attack_elapsed>=0.0 and not active_action:
			if not has_native_clip(action_name):current_gap="Missing verified ready action for mode %d"%mode
			_attack_elapsed=-1.
		if active_action:
			var e:=_sample_clip(action_name,_attack_elapsed)
			# Compose untouched upper-body source action over the lower-body
			# native gait while moving. This is clip layering, not synthesized joints.
			var moving:=smoothstep(.10,.85,speed)
			desired=_mix(e,_mix(ground,e,1.0,true),moving);key="gear/action/"+action_name
		elif mode!=0:
			var name:="prop%d_aim"%mode if aiming and has_native_clip("prop%d_aim"%mode) else "prop%d_idle"%mode
			if has_native_clip(name):
				var e:=_sample_clip(name,_equip_elapsed,native_clip_loops(name))
				var moving:=smoothstep(.10,.85,speed)
				var moving_hold:=e
				if mode==2 and not aiming and has_native_clip("prop2_hold"):
					moving_hold=_sample_clip("prop2_hold",_equip_elapsed,native_clip_loops("prop2_hold"))
				desired=_mix(e,_mix(ground,moving_hold,1.0,true),moving);key="gear/hold/"+name
				if moving<.5:
					for metadata in ["clip","phase","time","source"]:desired[metadata]=e[metadata]
			else:current_gap="Missing verified ready hold for mode %d"%mode
	_landing_visual=landed_visual
	if desired.is_empty():desired=ground
	var free_motion:=key=="ground" and grounded and action in ["idle","free"] and mode==0 and not aiming and not _park_active
	if free_motion and parent and "_door_camera_left" in parent and parent._door_camera_left>0.0:
		free_motion=false
	_upper_motion.apply(desired,dt,speed,turn_rate,_gait,free_motion)
	if _state_key!=key:
		_leaving_parkour=_state_key.begins_with("parkour/") and not key.begins_with("parkour/")
		_from=_current.duplicate(true);_offset_from=_base_offset;_blend_elapsed=0.;_state_key=key
		# A close-entry source anchor starts part-way through preparation; the
		# brief authored pose transition must not carry a gait foot through wall.
		_blend_duration=.065 if key.begins_with("parkour/") and _native_anchor_active and _park_progress>.08 else (.10 if key.begins_with("jump/") or key.begins_with("parkour/") else .13)
		# The airborne entry has a separate contact-synchronized preparation
		# phase, never the shorter wall-adjacent standing blend.
		if key.begins_with("parkour/") and _native_anchor_active and (_park_airborne or (parent and "_native_height_adapted" in parent and bool(parent.get("_native_height_adapted")))):_blend_duration=.13
		# A distant standing climb may begin near the authored contact phase.
		# Lengthen only the accepted visual entry, not the pre-grip sensor pose.
		if key=="parkour/climb" and _native_anchor_active and not _park_airborne and parent is CharacterBody3D and _park_progress>.32 and not parent._parkour_points.is_empty():
			var entry_gap:float=(parent.global_position-parent._parkour_contact_world).slide(Vector3.UP).length()
			if entry_gap>.65:_blend_duration=maxf(_blend_duration,.18)
		# Heavy brace starts from a high fall pose; a longer entry spreads
		# the measured shoulder/hip compression without retiming the contact
		# clock. The display solver still owns true floor and palm support.
		# Give the planted knee and hip time to fold together on a stationary drop.
		if key=="jump/jump_land" and landed_visual and speed<.35:_blend_duration=.16
		if key=="jump/land_brace" and landed_visual and dt<.04:_blend_duration=.16
		if _leaving_parkour:_blend_duration=.18
	_blend_elapsed=minf(_blend_elapsed+dt,_blend_duration)
	var blend:=smoothstep(0.0,maxf(_blend_duration,.0001),_blend_elapsed)
	if key=="jump/land_brace" and landed_visual and _blend_duration==.16:blend=lerpf(blend,clampf(_blend_elapsed/maxf(_blend_duration,.0001),0.,1.),.45)
	_current=_mix(_from,desired,blend) if not _from.is_empty() and blend<1.0 else desired
	_base_offset=_offset_from.lerp(target_offset,blend)
	body.position=_base_offset
	gait_apply(_current)
	# Horizontal stance correction; vertical clearance remains the terrain/floor layers' job.
	_gait.refine_support(skeleton,dt,local_velocity,turn_rate,grounded and not special and not _park_active and not _leaving_parkour and not _terrain_recent and (key=="ground" or speed>=.85),_current)
	var grounded_landing:=landed_visual
	_terrain_grace=.38 if _terrain_recent else maxf(0.0,_terrain_grace-dt)
	var terrain_air:=not grounded and action in ["jump","fall"] and _terrain_grace>0.0 and (_jump_phase<.40 or _jump_phase>.76)
	if terrain_air and not _terrain_was_air:_terrain_sole_offset=0.0;_terrain_lift=[0.0,0.0]
	_terrain_was_air=terrain_air
	if _leaving_parkour and blend<1.0 and grounded:
		# The authored Hips translation remains in the source pose during
		# exit blending. Its compensating NEGATIVE root offset must remain
		# synchronized; clamping the model root against zero double-counts
		# source height and visibly jumps the character by the obstacle height.
		# Instead compute the true composed sole world height relative to capsule.
		var actual_sole:=body.position.y+_floor.lowest_sole(skeleton)
		body.position.y+=clampf(.002-actual_sole,0.0,.115)
		if actual_sole < -.113:_recover_exit_shoe_ground()
		_floor.release(dt);terrain_ray_count=0
	elif grounded and (not special or grounded_landing):
		# The native landing curve and sole bound are both whole-root shifts.
		# Use the larger lower bound, never sum them twice.
		var sole_offset:float=_floor.offset_for(skeleton,dt)
		if grounded_landing:
			# Crossfading two independently planted original clips can move
			# the support plane; recompute the composed sole lower bound.
			sole_offset=maxf(sole_offset,clampf(.002-_floor.last_min_y,0.0,.20))
		body.position.y=maxf(maxf(body.position.y,sole_offset),_terrain_support(dt,false,sole_offset))
	else:
		body.position.y+=_floor.release(dt)
		if _native_anchor_active and key.begins_with("parkour/") and _park_progress<.30:
			# Before the authored lift, keep the blended whole model above
			# source origin ground. Never solve or edit an individual limb.
			var origin_ground:=to_global(_native_anchor_local).y
			var sole_world:=skeleton.global_position.y+_floor.lowest_sole(skeleton)
			body.position.y+=clampf(origin_ground+.002-sole_world,0.0,.10)
		if terrain_air:body.position.y=maxf(body.position.y,_terrain_support(dt,true))
		else:
			_terrain_sole_offset=move_toward(_terrain_sole_offset,0.0,dt*4.0);terrain_ray_count=0;_terrain_lift=[0.0,0.0]
	if _native_anchor_active and key.begins_with("parkour/") and action in ["climb","mantle","vault"] and (blend<1.0 or ((_park_airborne or _park_height>2.16) and _park_progress<.58) or (_air_contact.is_releasing() and (action!="vault" or _park_progress<.35))):
		var wall_forward:=Vector3.FORWARD
		if parent and "_parkour_facing" in parent:wall_forward=to_local(global_position+Vector3(parent.get("_parkour_facing")))
		body.position+=_air_contact.correction(self,skeleton,_ledge_local,wall_forward,dt)
	elif not _park_active and parent and parent.has_method("get_native_wall_contact"):
		var wall:Dictionary=parent.call("get_native_wall_contact")
		if not wall.is_empty():
			body.position+=_air_contact.correction(self,skeleton,to_local(wall.point),to_local(global_position+Vector3(wall.into)),dt,true)
		else:_air_contact.reset()
	else:_air_contact.reset()
	_near_floor_hang_support(parent)
	_ledge_grip.apply(dt,_park_progress)
	if _courier_support!=null and parent is CharacterBody3D:
		_courier_support.apply(self,skeleton,body,parent,grounded,landed_visual and not _park_active,dt)
	# Compose after body positioning. No changes to the authored wrists, feet,
	# item attachments, camera, or any in-world interaction.
	if _equipment_adapter!=null and parent and parent.has_method("get_camera"):
		var view_cam:=parent.call("get_camera") as Camera3D
		var presented:=aiming or (_attack_elapsed>=0.0 and key.begins_with("gear/action/"))
		var carry:=smoothstep(.10,.85,speed) if mode==2 and not presented and key.begins_with("gear/hold/") else 0.
		_equipment_adapter.compose_display(dt,skeleton,view_cam,mode,presented,special,carry)
	if is_instance_valid(_equipment_gesture):
		_equipment_gesture.apply_accent(mode,attack_phase,blend,grounded and not special and key.begins_with("gear/action/") and _attack_elapsed>=0.)
	if blend>=1.0:_leaving_parkour=false
	_phase=float(desired.get("phase",0.0));current_clip=String(desired.get("clip","idle"));current_clip_time=float(desired.get("time",0.0));current_clip_source=String(desired.get("source",""))
	var shown_mode:int=_equipment_adapter.get_display_mode(mode) if _equipment_adapter!=null else mode
	for n in range(1,props.size()):
		if props[n]!=null:props[n].visible=shown_mode==n and not special and current_gap.is_empty()
	if is_instance_valid(_equipment_gesture):
		_equipment_gesture.set_display_context(shown_mode,not special and current_gap.is_empty(),grounded and not special and key.begins_with("gear/") and mode==2 and current_gap.is_empty())

# A low real lip can be gripped while the physical capsule remains just
# above a floor. The long-ladder source has a fixed two-metre visual anchor;
# never translate its boots below the actual floor. Align only the rendered
# source, then let the existing real-ledger hand IK solve the genuine grips.
func _near_floor_hang_support(parent:Node)->void:
	var hanging:=parent is CharacterBody3D and "_air_hanging" in parent and bool(parent.get("_air_hanging"))
	if not hanging and (not _near_floor_hang or not _leaving_parkour):
		_near_floor_hang=false
		if not (_near_floor_release and (_landing_visual or _blend_elapsed<_blend_duration) and parent is CharacterBody3D and not parent._release_face.is_empty()):_near_floor_release=false
		return
	if not parent is CharacterBody3D:return
	var actor:=parent as CharacterBody3D
	var root:=actor.global_position
	_near_floor_ray.from=root+Vector3.UP*.13;_near_floor_ray.to=root-Vector3.UP*.82
	_near_floor_ray.collision_mask=1;_near_floor_ray.exclude=[actor.get_rid()]
	var floor_hit:=actor.get_world_3d().direct_space_state.intersect_ray(_near_floor_ray)
	if floor_hit.is_empty() or Vector3(floor_hit.normal).y<.85:
		_near_floor_hang=false;return
	var floor_y:=float(floor_hit.position.y)
	if hanging:
		var edge:Vector3=parent.get("_parkour_contact_world")
		_near_floor_hang=edge.y-floor_y>0.42 and edge.y-floor_y<1.91 and root.y-floor_y<.80
		_near_floor_release=_near_floor_hang
	if not _near_floor_hang:return
	var sole_world:=skeleton.global_position.y+_floor.lowest_sole(skeleton)
	# Body-only shift is limited, uses actual measured imported sole support.
	# Applied AFTER authored contact offset and BEFORE the bilateral arm IK
	# so neither collider, physical root nor the real ledge target is moved.
	body.position.y+=clampf(floor_y+.005-sole_world,0.,.85)

func gait_apply(pose:Dictionary)->void:
	for i in skeleton.get_bone_count():
		skeleton.set_bone_pose_position(i,pose.positions[i]);skeleton.set_bone_pose_rotation(i,pose.rotations[i]);skeleton.set_bone_pose_scale(i,pose.scales[i])
	_articulation.apply(skeleton)
	skeleton.force_update_all_bone_transforms()

func get_motion_phase()->float:return _phase
# Estimated contact confidence from measured shoe motion, not source clip markers.
func get_foot_contacts()->Array[float]:return _gait.contact_weights()
func get_rig_report()->Dictionary:
	var triangles:=0
	for i in character_mesh.mesh.get_surface_count():
		var a=character_mesh.mesh.surface_get_arrays(i)
		triangles+=int((a[Mesh.ARRAY_INDEX].size() if a[Mesh.ARRAY_INDEX]!=null else a[Mesh.ARRAY_VERTEX].size())/3)
	return {"bones":skeleton.get_bone_count(),"surfaces":character_mesh.mesh.get_surface_count(),"triangles":triangles,"skin_binds":character_mesh.skin.get_bind_count(),"sockets":sockets.keys(),"weapon_mode":_last_mode,"clip":current_clip,"source":current_clip_source,"gap":current_gap}
