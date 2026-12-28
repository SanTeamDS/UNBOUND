extends RefCounted
## Kevin Iglesias Human Basic Motions 2.4 FREE authored jump; Quaternius landing motion.
## Native authored jump/impact sources with a bounded stride-preserving flight layer.
## The controller owns all motion and contact decisions; this selector only samples poses.
const SOURCE_APEX := 0.5000
const SOURCE_CONTACT := 0.933333333333333
const SOURCE_END := 1.533333333333333
const FALL_LEN := 1.0
const LAND_CONTACT := 0.0666666666666667
const LAND_END := 0.666666666666667
const SOURCE_RATE := 60.0
const FULL_SOLE = [0.0003, -0.2012, -0.3483, -0.4078, -0.4155, -0.4075, -0.3932, -0.3678, -0.3295, -0.2953, -0.2533, -0.2188, -0.1823, -0.1517, -0.1204, -0.0865, -0.0517, -0.016, 0.0209, 0.0565, 0.0931, 0.1258, 0.1591, 0.1862, 0.2137, 0.2333, 0.2531, 0.2646, 0.2762, 0.2799, 0.2835, 0.281, 0.2785, 0.2707, 0.263, 0.2497, 0.2368, 0.2186, 0.2012, 0.1796, 0.1591, 0.136, 0.1143, 0.0917, 0.0708, 0.0503, 0.0315, 0.014, -0.0018, -0.0149, -0.0256, -0.0354, -0.0429, -0.0626, -0.0762, -0.0445, 0.0003, -0.0126, 0.0003, -0.0096, 0.0003, -0.0002, 0.0003, 0.0002, 0.0003, 0.0003, 0.0003, 0.0003, 0.0003, 0.0003, 0.0003, 0.0002, 0.0003, 0.0001, 0.0003, 0.0001, 0.0003, 0.0, 0.0003, 0.0, 0.0003, 0.0, 0.0003, 0.0001, 0.0003, -0.0001, 0.0003, -0.0008, 0.0003, -0.0011, 0.0003, 0.0, 0.0003]
const LAND_SOLE = [-0.0429, -0.0626, -0.0763, -0.0445, 0.0003, -0.0126, 0.0003, -0.0096, 0.0003, -0.0002, 0.0003, 0.0002, 0.0003, 0.0003, 0.0003, 0.0003, 0.0003, 0.0003, 0.0003, 0.0002, 0.0003, 0.0001, 0.0003, 0.0001, 0.0003, 0.0, 0.0003, -0.0, 0.0003, 0.0, 0.0003, 0.0001, 0.0003, -0.0001, 0.0003, -0.0008, 0.0003, -0.0011, 0.0003, 0.0, 0.0003]
var _land_variant := "normal"
var _mode := "none"
var _land_elapsed := 0.0
var _fall_elapsed := 0.0
var _land_duration := .23
var _land_from_full := false
var _last_action := ""

# Only rotations of these seven bones may be modified. Masks intentionally
# exclude the root, hips, feet, hands, twist, prop sockets and facial bones.
const AIR_BONES := [&"LeftUpperLeg",&"RightUpperLeg",&"LeftLowerLeg",&"RightLowerLeg",&"LeftUpperArm",&"RightUpperArm",&"Chest"]
var _skeleton:Skeleton3D
var _channels:=PackedInt32Array()
var _axes:=PackedVector3Array()
var _feet:=PackedInt32Array()
var _lead:=1.0
var _last_air_time:=0.0
var _different_contact:=false

func configure_rig(rig:Skeleton3D)->void:
	_skeleton=rig
	_channels.clear()
	_axes.clear()
	_feet.clear()
	_segments.clear()
	_roll_ids.clear()
	if rig==null:return
	for channel in AIR_BONES:
		var b:=rig.find_bone(channel)
		_channels.append(b)
		var axis:=Vector3.RIGHT
		if b>=0:
			# Source faces +Z. Express its lateral axis in this bone's
			# rest frame; mirroring bind axes must not flip the knee.
			var bind:=rig.get_bone_global_rest(b).basis.orthonormalized()
			axis=(bind.inverse()*Vector3.RIGHT).normalized()
		_axes.append(axis)
	_feet.append(rig.find_bone(&"LeftFoot"))
	_feet.append(rig.find_bone(&"RightFoot"))
	for n in ["Hips","Spine","Chest","Neck"]:_roll_ids.append(rig.find_bone(n))
	for side in ["Left","Right"]:
		for n in ["UpperArm","LowerArm","Hand","UpperLeg","LowerLeg","Foot"]:_segments.append(rig.find_bone(side+n))

func _get_lead()->float:
	if not is_instance_valid(_skeleton) or _feet.size()!=2 or _feet[0]<0 or _feet[1]<0:return 1.
	var l:=_skeleton.get_bone_global_pose(_feet[0]).origin.z
	var r:=_skeleton.get_bone_global_pose(_feet[1]).origin.z
	if absf(l-r)<.025:return _lead
	return 1. if l>r else -1.

func _add_rotation(q:Array,i:int,degrees:float)->void:
	var b:=_channels[i]
	if b<0 or b>=q.size() or absf(degrees)<.00001:return
	var input:Quaternion=q[b]
	q[b]=(input*Quaternion(_axes[i],deg_to_rad(degrees))).normalized()

## Adapt one freshly sampled source pose, BEFORE the normal action/ground
## crossfade. Never read or overwrite live bone transforms here. The jump's
## heading, horizontal momentum, capsule and animation root are unchanged.
func adapt_sample(pose:Dictionary,choice:Dictionary,wall_free:float=1.,travel_local:Vector3=Vector3.FORWARD)->void:
	if _channels.size()!=AIR_BONES.size() or not pose.has("rotations"):return
	_natural_roll(pose,choice)
	_natural_flight(pose,choice,wall_free,travel_local)
	var rot:Array=pose.rotations
	var amount:=float(choice.get("stride_air",0.))*clampf(wall_free,0.,1.)
	if amount<=.00001:return
	# Controller input is in character space (-Z forward). Do not apply a
	# forward-running silhouette when aiming and jumping sideways/backward.
	var planar_speed:=Vector2(travel_local.x,travel_local.z).length()
	if planar_speed<.02:return
	amount*=smoothstep(.15,.80,-travel_local.z/planar_speed)
	if amount<=.00001:return
	var lead:=float(choice.get("lead_leg",1.))
	# Keep the rear ankle behind the body through actual knee flexion,
	# not by extending the femur and pushing the whole leg out front.
	var l:=1. if lead>0. else 0.
	var r:=1.-l
	_add_rotation(rot,0,lerpf(4.,-10.,l)*amount)
	_add_rotation(rot,1,lerpf(4.,-10.,r)*amount)
	_add_rotation(rot,2,lerpf(12.,5.,l)*amount)
	_add_rotation(rot,3,lerpf(12.,5.,r)*amount)
	_add_rotation(rot,4,(l-r)*5.5*amount)
	_add_rotation(rot,5,(r-l)*5.5*amount)
	_add_rotation(rot,6,3.*amount)

var _segments:=PackedInt32Array()
var _roll_ids:=PackedInt32Array()
func _steer_roll_joint(pose:Dictionary,id:int,radians_value:float)->void:
	if id<0 or absf(radians_value)<.00001:return
	var q:Array=pose.rotations
	var parent:=_pose_rotation(q,_skeleton.get_bone_parent(id))
	q[id]=(parent.inverse()*Quaternion(Vector3.BACK,radians_value)*parent*q[id]).normalized()

func _natural_roll(pose:Dictionary,choice:Dictionary)->void:
	if String(choice.get("clip",""))!="land_roll" or not pose.has("positions") or _roll_ids.size()!=4:return
	var t:=float(choice.get("time",0.))
	var load_path:=smoothstep(.225,.335,t)*(1.0-smoothstep(.445,.615,t))
	if load_path<=.00001:return
	# Rotate the inverted roll onto the chosen shoulder. Distribute the
	# sideways roll over pelvis and torso instead of hinging the neck alone.
	_steer_roll_joint(pose,_roll_ids[0],deg_to_rad(26.*load_path))
	_steer_roll_joint(pose,_roll_ids[1],deg_to_rad(14.*load_path))
	_steer_roll_joint(pose,_roll_ids[2],deg_to_rad(20.*load_path))
	_steer_roll_joint(pose,_roll_ids[3],deg_to_rad(12.*load_path))
	# Keep the initial planted palm in its source pose; fold the load-side
	# arm inward only as the shoulder takes over from the hand.
	var tuck:=smoothstep(.280,.340,t)*(1.-smoothstep(.447,.525,t))
	if tuck>.0001 and _segments.size()==12:
		var upper:=_segments[6];var elbow:=_segments[7];var hand:=_segments[8]
		var d:=_direction(pose,upper,elbow)
		var upper_goal:=Vector3(d.x,maxf(d.y,.28),d.z).normalized()
		_steer(pose,upper,elbow,upper_goal,tuck,65.)
		d=_direction(pose,elbow,hand)
		var lower_goal:=Vector3(d.x,maxf(d.y,.55),d.z).normalized()
		_steer(pose,elbow,hand,lower_goal,tuck,76.)

func _pose_rotation(q:Array,i:int)->Quaternion:
	var b:=i
	var result:=Quaternion.IDENTITY
	while b>=0:
		result=q[b]*result
		b=_skeleton.get_bone_parent(b)
	return result.normalized()

func _direction(pose:Dictionary,b:int,child:int)->Vector3:
	var d:Vector3=pose.positions[child]
	return (_pose_rotation(pose.rotations,b)*d.normalized()).normalized()

func _steer(pose:Dictionary,b:int,child:int,want:Vector3,w:float,cap_deg:float)->void:
	if b<0 or child<0 or w<=.00001:return
	var q:Array=pose.rotations
	var before:=_pose_rotation(q,b)
	var old:Vector3=before*Vector3(pose.positions[child]).normalized()
	var goal:=want.normalized()
	var angle:=old.angle_to(goal)
	if angle<=.00001:return
	var limited:=old.slerp(goal,minf(w,deg_to_rad(cap_deg)/angle)).normalized()
	var p:=_pose_rotation(q,_skeleton.get_bone_parent(b))
	q[b]=(p.inverse()*Quaternion(old,limited)*before).normalized()

# Correct the sampled local directions (source +Z forward), not root travel
# or limb length. Never impose the ordinary jump posture on a wall reach.
func _natural_flight(pose:Dictionary,choice:Dictionary,wall_free:float,travel:Vector3)->void:
	if not pose.has("positions") or _segments.size()!=12:return
	var arm_w:=float(choice.get("posture_air",0.))*clampf(wall_free,0.,1.)
	if arm_w<=.00001:return
	var run:=float(choice.get("motion_ratio",0.))
	var planar:=Vector2(travel.x,travel.z).length()
	if planar>.05:run*=smoothstep(.15,.80,-travel.z/planar)
	else:run=0.
	var lead:=float(choice.get("lead_leg",1.))
	for side in range(2):
		var sign_side:=1. if side==0 else -1.
		var arm_sign:=-sign_side*lead
		var b:=side*6
		var u:=_segments[b+0];var e:=_segments[b+1];var h:=_segments[b+2]
		if mini(u,mini(e,h))<0:continue
		var upper:=Vector3(sign_side*.40,-.56,.74).normalized().slerp(Vector3(sign_side*.25,-.82,arm_sign*.54).normalized(),run)
		var lower:=Vector3(sign_side*.16,.18,.97).normalized().slerp(Vector3(sign_side*.12,.34,.93).normalized(),run)
		_steer(pose,u,e,upper,arm_w,76.)
		_steer(pose,e,h,lower,arm_w,92.)
		var leg_w:=float(choice.get("leg_posture",0.))*clampf(wall_free,0.,1.)
		if leg_w<=.001:continue
		var hip:=_segments[b+3];var knee:=_segments[b+4];var foot:=_segments[b+5]
		if mini(hip,mini(knee,foot))<0:continue
		var thigh:=_direction(pose,hip,knee)
		if thigh.y>-.57:
			var planar_thigh:=Vector3(thigh.x,0.,thigh.z).normalized()
			if planar_thigh.length_squared()>.9:
				_steer(pose,hip,knee,planar_thigh*sqrt(1.-.57*.57)+Vector3.DOWN*.57,leg_w,34.)
		thigh=_direction(pose,hip,knee)
		var shin:=_direction(pose,knee,foot)
		var flex:=shin.angle_to(thigh)
		if flex>deg_to_rad(92.):
			# Reduce only excessive flex, keeping the authored knee plane.
			var extension:=minf(flex-deg_to_rad(92.),deg_to_rad(42.))
			var goal:=shin.slerp(thigh,extension/flex).normalized()
			_steer(pose,knee,foot,goal,leg_w,42.)

func reset() -> void:
	_mode="none"
	_land_elapsed=0.0
	_fall_elapsed=0.0
	_last_action=""
	_last_air_time=0.0
	_different_contact=false

## Sample a published source at its native time base. Calibration is measured
## on the actual normalized Kevin skin at 60Hz, after removing Root position.
func _sole_at(table:Array,t:float)->float:
	var frame:=clampf(t*SOURCE_RATE,0.0,float(table.size()-1))
	var a:=floori(frame)
	return lerpf(float(table[a]),float(table[mini(a+1,table.size()-1)]),frame-float(a))

func choose(action:String,kind:String,phase:float,vy:float,takeoff_speed:float,grounded:bool,dt:float=1.0/60.0,variant:String="normal")->Dictionary:
	var delta:=clampf(dt,0.,.10)
	var p:=clampf(phase,0.,1.)
	if action in ["climb","mantle","vault"]:
		reset()
		return {}
	if not grounded and action in ["jump","fall"]:
		# Controller phase is monotone across a real ballistic jump and 0
		# for an unpowered ledge fall. An extended drop outlasts the clip.
		# A catch/release may occur entirely between two rendered frames.
		# Prior jump_full is not proof of a new positive physics flight phase.
		if action=="jump" or p>0.0:
			# The source ends at the original takeoff plane. Render and
			# physics ticks need not coincide: don't guess contact from a
			# render-frame timer. Physics distinguishes an overextended drop
			# once downward speed exceeds its same-level return speed.
			var impulse:=5.95 if kind=="run" else 5.35
			if p<1.0 or (_mode=="jump_full" and vy>=-impulse-.10):
				if _mode!="jump_full":_lead=_get_lead()
				_mode="jump_full"
				var t:=lerpf(0.0,SOURCE_APEX,p*2.0) if p<=.5 else lerpf(SOURCE_APEX,SOURCE_CONTACT,(p-.5)/.5)
				# Physical root follows the collision body, not the clip's root.
				# Normalized source sole is negative during the first push-off.
				# Only the minimum support offset needed to avoid floor clipping
				# is returned, preserving all authored bones and their motion.
				var ballistic_height:=maxf(0.0,4.0*(impulse*impulse/30.0)*p*(1.0-p))
				var offset:=maxf(0.0,-_sole_at(FULL_SOLE,t)-ballistic_height+.008)
				_last_action=action
				_last_air_time=t
				# Smooth envelope has zero value and velocity at launch and
				# touchdown. No overlay near sole contact or at the raised ledge.
				var a:=smoothstep(.10,.43,p)*(1.0-smoothstep(.57,.84,p))
				a*=smoothstep(.65,4.4,maxf(0.,takeoff_speed))
				return {"clip":"jump_full","time":t,"root_offset_y":offset,"stride_air":a,"lead_leg":_lead,"motion_ratio":smoothstep(.65,4.4,maxf(0.,takeoff_speed)),"posture_air":smoothstep(.055,.20,p),"leg_posture":smoothstep(.12,.40,p)*(1.0-smoothstep(.62,.85,p))}
		if _mode!="fall":_fall_elapsed=0.0
		_mode="fall"
		_fall_elapsed+=delta
		_last_action=action
		return {"clip":"fall","time":fposmod(_fall_elapsed,FALL_LEN),"root_offset_y":0.0}
	if grounded and ((action=="land" and _mode in ["jump_full","fall","land"]) or (_mode=="land" and _land_elapsed<_land_duration)):
		if _mode=="land" and _land_variant=="roll" and variant!="roll":
			reset();return {}
		if _mode!="land":
			_land_variant=variant
			_land_from_full=_mode=="jump_full"
			# A raised platform may interrupt the source early. Give the
			# normal action compositor a contact transition in this case
			# only; ordinary same-height contact should remain continuous.
			_different_contact=_land_from_full and SOURCE_CONTACT-_last_air_time>.075
			_land_elapsed=0.0
			# Recovery continues visually after the short physical contact
			# window, without imposing a movement lock. Blend to native gait
			# during this interval, rather than playing 0.60s at triple speed.
			_land_duration=clampf(.55+maxf(0.0,absf(vy)-4.5)*.025,.55,.65)
			if variant=="brace":_land_duration=lerpf(.78,.93,smoothstep(6.25,10.5,absf(vy)))
			elif variant=="roll":_land_duration=1.08
		else:_land_elapsed+=delta
		_mode="land"
		var w:=clampf(_land_elapsed/maxf(_land_duration,.001),0.,1.)
		if _land_variant in ["brace","roll"]:
			var t:=w*_land_duration
			if _land_variant=="brace":
				# Preserve the actual time of the source hand plant. Only the
				# rise after contact relaxes more slowly on a harder impact.
				t+=(.82-_land_duration)*smoothstep(.34,_land_duration,t)
			return {"clip":"land_"+_land_variant,"time":t,"root_offset_y":0.0,"recovery_progress":w,"impact_variant":_land_variant}
		var clip:="jump_full" if _land_from_full else "jump_land"
		var t:=lerpf(SOURCE_CONTACT,SOURCE_END,w) if _land_from_full else lerpf(LAND_CONTACT,LAND_END,w)
		var offset:=maxf(0.0,-_sole_at(FULL_SOLE if _land_from_full else LAND_SOLE,t)+.002)
		_last_action=action
		return {"clip":clip,"time":t,"root_offset_y":offset,"recovery_progress":w,"contact_blend":_different_contact,"lead_leg":_lead,"motion_ratio":smoothstep(.65,4.4,maxf(0.,takeoff_speed)),"posture_air":(1.-smoothstep(0.,.26,w)) if _land_from_full else 0.}
	# Parkour's own authored recovery is not replaced by a jump landing.
	reset()
	return {}
