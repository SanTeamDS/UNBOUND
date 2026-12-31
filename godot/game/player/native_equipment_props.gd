extends RefCounted
## Decorative, non-functional prototype items. Camera-facing pose display only.
static func _capsule(parent:Node3D,p:Vector3,r:float,h:float,axis_x:bool,c:Color)->void:
	var mi:=MeshInstance3D.new();var shape:=CapsuleMesh.new();shape.radius=r;shape.height=h;shape.radial_segments=12;shape.rings=4;mi.mesh=shape;mi.position=p
	if axis_x:mi.rotation.z=PI*.5
	var mat:=StandardMaterial3D.new();mat.albedo_color=c;mat.roughness=.68;mi.material_override=mat;parent.add_child(mi)
static func build(rig:Node3D,sk:Skeleton3D)->Dictionary:
	var props:Array[Node3D]=[Node3D.new(),Node3D.new(),Node3D.new(),Node3D.new()]
	var sockets:Dictionary={}
	var anchor:=BoneAttachment3D.new();anchor.name="NativeVisualItemRight";sk.add_child(anchor);anchor.bone_name="B-handProp.R";anchor.bone_idx=sk.find_bone("B-handProp.R")
	for mode in 4:
		props[mode].name="VisualItem%d"%mode
		if mode>0:anchor.add_child(props[mode]);sockets[mode]=anchor
		else:sk.add_child(props[mode])
		props[mode].visible=false
	# Short and long abstract tokens share the source actor's native item
	# socket. The long token spans the source-authored support hand contact.
	# No real-world operating parts or functional details.
	var cosmetics=preload("res://game/player/cosmetic_field_props.gd").new()
	for mode in range(1,4):cosmetics.build(props[mode],mode)
	var gesture:=preload("res://game/player/native_equipment_gesture.gd").new()
	gesture.name="EquipmentDisplayGesture";rig.add_child(gesture)
	gesture.setup(rig,sk,props,anchor)
	return {"props":props,"sockets":sockets,"gesture":gesture}

# Cosmetic display composition. The reference is a fixed point in the center of the
# camera's image; this code never queries the world, samples collisions, or emits events.
# Both hands keep their authored grip: yaw is shared by the trunk; pitch rotates
# both upper arms around the line joining their two shoulder joints, a rigid motion
# for which *both* shoulder origins are fixed. Wrists remain wholly source-authored.
var _spine:=-1
var _chest:=-1
var _left:=-1
var _right:=-1
var _item:=-1
var _support:=-1
var _weight:=0.
var _mode:=0
var _carry:=0.

var _clearance:=preload("res://game/player/native_gesture_clearance.gd").new()

func configure_display(sk:Skeleton3D)->void:
	_clearance.setup(sk)
	_spine=sk.find_bone("Spine");_chest=sk.find_bone("Chest");_left=sk.find_bone("LeftUpperArm");_right=sk.find_bone("RightUpperArm");_item=sk.find_bone("B-handProp.R");_support=sk.find_bone("B-handProp.L")

func _rotate_branch(sk:Skeleton3D,bone:int,q:Quaternion)->void:
	var pb:=sk.get_bone_global_pose(sk.get_bone_parent(bone)).basis.orthonormalized().get_rotation_quaternion()
	var delta_q:=pb.inverse()*q*pb
	sk.set_bone_pose_rotation(bone,(delta_q*sk.get_bone_pose_rotation(bone)).normalized())

func _display_swing(sk:Skeleton3D,pivot:Vector3,target:Vector3,mode:int)->Quaternion:
	var held:=sk.get_bone_global_pose(_item)
	var item_center:=held*Vector3(0.,.072 if mode==1 else .063,0.)
	var axis:=-held.basis.x.normalized()
	var d:=target-pivot;var v:=item_center-pivot
	var a:=v.dot(axis)
	var length_on_glyph:=-a+sqrt(maxf(.0001,a*a+d.length_squared()-v.length_squared()))
	var ref:=(v+axis*length_on_glyph).normalized()
	return Quaternion(ref,d.normalized()).normalized()

func _axis_angle(sk:Skeleton3D,pivot:Vector3,target:Vector3,axis:Vector3,mode:int)->float:
	var held:=sk.get_bone_global_pose(_item)
	var base:=held*Vector3(0.,.072 if mode==1 else .063,0.)
	var f:=-held.basis.x.normalized();var delta:=base-pivot;var d:=target-pivot
	var a:=delta.dot(f)
	var vector:=delta+f*(-a+sqrt(maxf(.0001,a*a+d.length_squared()-delta.length_squared())))
	var from:=vector.slide(axis).normalized();var to:=d.slide(axis).normalized()
	if from.length_squared()<.5 or to.length_squared()<.5:return 0.
	return atan2(axis.dot(from.cross(to)),clampf(from.dot(to),-1.,1.))

var _exchange:=preload("res://game/player/native_item_exchange.gd").new()

func get_display_mode(requested:int)->int:
	return _exchange.displayed if _exchange.selected == requested else requested

func compose_display(dt:float,sk:Skeleton3D,cam:Camera3D,mode:int,wanted:bool,special:bool,carry:float)->void:
	var dip:float=_exchange.suspend(mode) if special else _exchange.advance(mode,dt,wanted)
	if wanted and not special and mode in [0,3]:_clearance.apply(sk)
	# Body-local pitch lowers the attached item at the transition midpoint;
	# never twist the wrist/socket, move the feet, or delay input. Both
	# shoulders rotate about their shared axis to preserve two-hand spacing.
	if dip>0.0 and _left>=0 and _right>=0:
		var line:=sk.get_bone_global_pose(_right).origin-sk.get_bone_global_pose(_left).origin
		if line.length_squared()>.00001:
			var axle:=line.normalized()
			if axle.dot(Vector3.RIGHT)<0.:axle=-axle
			var swing:=Quaternion(axle,deg_to_rad(8.)*dip)
			_rotate_branch(sk,_right,swing)
			if mode==2 or _exchange.displayed==2:_rotate_branch(sk,_left,swing)
	if special or mode not in [1,2] or not is_instance_valid(cam) or mini(mini(_left,_right),mini(_spine,mini(_chest,_item)))<0:
		_mode=0;_weight=0.;_carry=0.;return
	if mode!=_mode:_weight=0.;_carry=0.;_mode=mode
	_carry=move_toward(_carry,carry,dt*11.)
	if mode==2 and _carry>.001:
		# The running gait pitches the body toward a low carried item. Give
		# the two arms clearance together without detaching either palm.
		var arc_axis:=(sk.get_bone_global_pose(_right).origin-sk.get_bone_global_pose(_left).origin).normalized()
		var arc:=Quaternion(arc_axis,.33*smoothstep(0.,1.,_carry))
		_rotate_branch(sk,_left,arc);_rotate_branch(sk,_right,arc)
	_weight=move_toward(_weight,float(wanted),dt*(10. if wanted else 7.))
	if _weight<=.0001:return
	var w:=smoothstep(0.,1.,_weight)
	var target:=sk.to_local(cam.global_position-cam.global_basis.z.normalized()*10.)
	var up:=(sk.global_basis.inverse()*Vector3.UP).normalized()
	for row in [[_spine,.45,38.],[_chest,1.,39.]]:
		var bone:int=row[0]
		var y:=_axis_angle(sk,sk.get_bone_global_pose(bone).origin,target,up,mode)
		_rotate_branch(sk,bone,Quaternion(up,clampf(y*float(row[1]),-deg_to_rad(row[2]),deg_to_rad(row[2]))*w))
	var a:=sk.get_bone_global_pose(_left).origin;var b:=sk.get_bone_global_pose(_right).origin
	var axis:=(b-a).normalized()
	# The long token's authored near hand is beside the chest, not
	# extended. Let the trunk bend with it, rather than pulling that hand
	# into the torso during downward camera sweeps.
	if mode==2:
		var s:=sk.get_bone_global_pose(_spine).origin
		var screen_right:=(sk.global_basis.inverse()*cam.global_basis.x).normalized()
		_rotate_branch(sk,_spine,Quaternion(screen_right,clampf(_axis_angle(sk,s,target,screen_right,mode)*.45,-.49,.49)*w))
		a=sk.get_bone_global_pose(_left).origin;b=sk.get_bone_global_pose(_right).origin;axis=(b-a).normalized()
	var chest:=sk.get_bone_global_pose(_chest).origin
	var trunk_axis:=(sk.global_basis.inverse()*cam.global_basis.x).normalized() if mode==2 else axis
	var pitch:=_axis_angle(sk,chest,target,trunk_axis,mode)
	var torso_pitch:=clampf(pitch*.85,-.68,.68) if mode==2 else clampf(pitch*.27,-.32,.32)
	_rotate_branch(sk,_chest,Quaternion(trunk_axis,torso_pitch*w))
	a=sk.get_bone_global_pose(_left).origin;b=sk.get_bone_global_pose(_right).origin
	axis=(b-a).normalized()
	pitch=_axis_angle(sk,(a+b)*.5,target,axis,mode)
	var arms:=Quaternion(axis,clampf(pitch,-1.20,1.20)*w)
	_rotate_branch(sk,_left,arms);_rotate_branch(sk,_right,arms)
	# The original short support pose interleaves the two hands on this
	# model. A small shoulder swing separates the two hand meshes without
	# twisting the wrist or altering the grip hand/attachment.
	if mode==1 and _support>=0:
		var left_socket:=sk.get_bone_global_pose(_support).origin
		var right_socket:=sk.get_bone_global_pose(_item).origin
		var separation:=left_socket-right_socket
		if separation.length()<.115 and separation.length_squared()>.00001:
			var arm_vector:=left_socket-sk.get_bone_global_pose(_left).origin
			_rotate_branch(sk,_left,Quaternion(arm_vector.normalized(),(arm_vector+separation.normalized()*clampf(.116-separation.length(),0.,.074)*w).normalized()))
	# On the far/down corner of a sideways stride, the authored hip yaw
	# can be large. Distribute this final correction over two trunk joints
	# only after the whole character has turned toward the view.
	# This native model faces local +Z (the actor rotates it by PI).
	var forward:=sk.global_basis.z
	var front_cam:=-cam.global_basis.z;forward.y=0.;front_cam.y=0.
	if forward.normalized().dot(front_cam.normalized())>.92:
		var s:=sk.get_bone_global_pose(_spine).origin
		var shared:=_display_swing(sk,s,target,mode)
		if shared.w<0.:shared=-shared
		var arc:=shared.get_angle()
		if arc>.0001:_rotate_branch(sk,_spine,Quaternion.IDENTITY.slerp(shared,minf(.5,.32/arc)*w).normalized())
		chest=sk.get_bone_global_pose(_chest).origin
	var residual:=_display_swing(sk,chest,target,mode)
	if residual.w<0.:residual=-residual
	var angle:=residual.get_angle()
	if angle>.0001:_rotate_branch(sk,_chest,Quaternion.IDENTITY.slerp(residual,minf(1.,.32/angle)*w).normalized())
	sk.force_update_all_bone_transforms()
