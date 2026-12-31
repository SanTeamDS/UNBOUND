extends Node
## Pure decorative game-item animation. No gameplay events, camera/target
## calculations, collision queries, operating parts or real device behavior.
## Original animation bank remains authoritative. The tiny elastic accent
## moves an attached artistic object and both authored arm branches together.
var _rig:Node3D
var _native:Skeleton3D
var _props:Array[Node3D]=[]
var _native_anchor:BoneAttachment3D
var _display_sk:Skeleton3D
var _display_anchor:Node3D
var _support:Node3D
var _chest:=-1
var _left:=-1
var _right:=-1
var _visible_primary:=-1
var _visible_active:=false
var _visible_upper:=-1
var _visible_lower:=-1
var _visible_hand:=-1
var _visible_socket:=-1
var _support_active:=false
var last_accent_degrees:=0.
var last_support_m:=0.

func setup(rig:Node3D,sk:Skeleton3D,props:Array[Node3D],anchor:BoneAttachment3D)->void:
	_rig=rig;_native=sk;_props=props;_native_anchor=anchor
	_chest=sk.find_bone("Chest");_left=sk.find_bone("LeftUpperArm");_right=sk.find_bone("RightUpperArm")
	process_priority=65 # after the actual Denim retarget and presentation
	set_process(false)
	if is_instance_valid(rig.body):rig.body.child_entered_tree.connect(_child_added)
	call_deferred("_bind_visible")

func _child_added(child:Node)->void:
	if child.name=="DenimDisplay":call_deferred("_bind_visible")

func _bind_visible()->void:
	# A map switch may detach the outgoing rig before this deferred call.
	if not is_inside_tree() or is_queued_for_deletion():return
	# Native-only laboratory/unsupported costumes retain the source socket.
	# In the World, bind the inert visuals to the actual visible rig ONCE,
	# not to a hidden hand with a different anatomical rest proportion.
	if is_instance_valid(_display_anchor) or not is_instance_valid(_rig):return
	var display:Node3D=_rig.body.get_node_or_null("DenimDisplay")
	if not is_instance_valid(display) or not "skeleton" in display:return
	var sk:Skeleton3D=display.get("skeleton")
	if not is_instance_valid(sk) or not sk.is_inside_tree() or not display.visible:return
	var socket:=sk.find_bone("B-handProp.R")
	if socket<0:return
	_display_sk=sk;_visible_primary=socket
	# BoneAttachment's skeleton-updated notification can be deferred until
	# after the display retarget's current frame. The decorative holder is
	# therefore updated once, after retarget, from the actual current pose.
	_display_anchor=Node3D.new();_display_anchor.name="VisibleItemRight"
	display.add_child(_display_anchor)
	_display_anchor.global_transform=_world_bone(_visible_primary)
	var holder:=Node3D.new();holder.name="AuthoredItemAxes"
	# Measured rest-basis conversion between the two 55-bone rigs. Retain
	# the existing art-frame axes, while the origin follows the visible hand.
	holder.basis=Basis(Vector3.RIGHT,PI*.5)
	_display_anchor.add_child(holder)
	for i in range(1,_props.size()):
		if is_instance_valid(_props[i]):_props[i].reparent(holder,false)
	_visible_upper=sk.find_bone("LeftUpperArm");_visible_lower=sk.find_bone("LeftLowerArm")
	_visible_hand=sk.find_bone("LeftHand");_visible_socket=sk.find_bone("B-handProp.L")
	if _props.size()>2 and is_instance_valid(_props[2]):_support=_props[2].find_child("GripSupport",true,false) as Node3D
	if _rig.body.child_entered_tree.is_connected(_child_added):_rig.body.child_entered_tree.disconnect(_child_added)
	set_process(true) # one cheap no-op check when the visual item is hidden

func _rotate_branch(sk:Skeleton3D,bone:int,q:Quaternion)->void:
	var p:=sk.get_bone_parent(bone)
	if p<0:return
	var base:=sk.get_bone_global_pose(p).basis.orthonormalized().get_rotation_quaternion()
	var local_delta:=base.inverse()*q*base
	sk.set_bone_pose_rotation(bone,(local_delta*sk.get_bone_pose_rotation(bone)).normalized())

func apply_accent(mode:int,phase:float,blend:float,active:bool)->void:
	last_accent_degrees=0.
	if not active or mode not in [1,2] or phase<=0. or phase>=1. or mini(_chest,mini(_left,_right))<0:return
	# A short, stylized elastic overshoot synced only to the existing
	# accepted animation phase. Same timing at every render frequency.
	var pulse:=smoothstep(.01,.17,phase)*(1.-smoothstep(.17,.70,phase))
	var settle:=.18*smoothstep(.35,.52,phase)*(1.-smoothstep(.52,.84,phase))
	var amount:float=(pulse-settle)*clampf(blend,0.,1.)
	if absf(amount)<.0001:return
	var line:=_native.get_bone_global_pose(_right).origin-_native.get_bone_global_pose(_left).origin
	if line.length_squared()<.0001:return
	var axis:=line.normalized()
	if axis.dot(Vector3.RIGHT)<0.:axis=-axis
	# The chest and both arms respond together. The shared shoulder line
	# fixes both branch origins, maintaining authored hand-to-item spacing.
	_rotate_branch(_native,_chest,Quaternion(axis,-deg_to_rad(2.2)*amount))
	line=_native.get_bone_global_pose(_right).origin-_native.get_bone_global_pose(_left).origin
	axis=line.normalized()
	if axis.dot(Vector3.RIGHT)<0.:axis=-axis
	var arc:float=deg_to_rad(3.8 if mode==1 else 4.5)*amount
	var shared:=Quaternion(axis,-arc)
	_rotate_branch(_native,_left,shared);_rotate_branch(_native,_right,shared)
	_native.force_update_all_bone_transforms()
	last_accent_degrees=rad_to_deg(arc)+2.2*amount

func set_display_context(shown:int,visible:bool,support:bool)->void:
	_visible_active=shown>0 and visible
	_support_active=shown==2 and support
	if not _support_active:last_support_m=0.
	# Keep the already-bound late display callback scheduled: enabling an
	# idle node during the source's _process can miss the FIRST visible
	# frame after a jump or switch. Hidden/unarmed frames return immediately.
	set_process(is_instance_valid(_display_sk) and is_instance_valid(_display_anchor))

func _world_bone(i:int)->Transform3D:
	return _display_sk.global_transform*_display_sk.get_bone_global_pose(i)

func _world_rotation(i:int,q:Quaternion)->void:
	var p:=_display_sk.get_bone_parent(i)
	if p<0:return
	var base:=(_display_sk.global_basis*_display_sk.get_bone_global_pose(p).basis).orthonormalized().get_rotation_quaternion()
	_display_sk.set_bone_pose_rotation(i,(base.inverse()*q).normalized())

func _orient_segment(i:int,child:int,want:Vector3)->void:
	var t:=_world_bone(i);var old:=_world_bone(child).origin-t.origin;var dest:=want-t.origin
	if old.length_squared()<.000001 or dest.length_squared()<.000001:return
	var q:=t.basis.orthonormalized().get_rotation_quaternion()
	_world_rotation(i,(Quaternion(old.normalized(),dest.normalized())*q).normalized())

func _process(_delta:float)->void:
	last_support_m=0.
	if not _visible_active or not is_instance_valid(_display_sk) or not is_instance_valid(_display_anchor) or _visible_primary<0:return
	_display_anchor.global_transform=_world_bone(_visible_primary)
	if not _support_active or not is_instance_valid(_support) or not is_instance_valid(_props[2]) or not _props[2].visible:return
	if mini(mini(_visible_upper,_visible_lower),mini(_visible_hand,_visible_socket))<0:return
	# Only the already-near authored support hand of the long artistic
	# item. Do not recruit the freely moving hand of a different mode or
	# stretch a limb across a transition. Preserve the actual elbow bend
	# and current wrist orientation; no translations/scales of any bone.
	var diff:=_support.global_position-_world_bone(_visible_socket).origin
	var gap:=diff.length()
	if gap<.003 or gap>.09:return
	var shift:=diff.limit_length(.055)*(1.-smoothstep(.057,.09,gap))
	if shift.length_squared()<.000001:return
	var h:=_world_bone(_visible_hand);var a:=_world_bone(_visible_upper).origin;var e:=_world_bone(_visible_lower).origin
	var b:=a.distance_to(e);var d:=e.distance_to(h.origin)
	var goal:=h.origin+shift;var reach:=goal.distance_to(a)
	if reach<.001 or b<.01 or d<.01:return
	var axis:Vector3=(goal-a)/reach
	var length:=clampf(reach,absf(b-d)+.001,b+d-.001)
	var pole:Vector3=(e-a).slide(axis)
	if pole.length_squared()<.00003:return
	var k:=clampf((b*b-d*d+length*length)/(2.*length),-b,b)
	_orient_segment(_visible_upper,_visible_lower,a+axis*k+pole.normalized()*sqrt(maxf(0.,b*b-k*k)))
	_orient_segment(_visible_lower,_visible_hand,a+axis*length)
	_world_rotation(_visible_hand,h.basis.orthonormalized().get_rotation_quaternion())
	_display_sk.force_update_all_bone_transforms()
	last_support_m=shift.length()
