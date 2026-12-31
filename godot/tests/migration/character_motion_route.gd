extends SceneTree
## Isolated original controller, native skin and actual Jolt collisions.
## --headless --path godot --fixed-fps 30|60|120 --script res://tests/migration/character_motion_route.gd
const PLAYER = preload("res://game/player/player_controller.gd")
const RIG = preload("res://game/player/native_humanoid.gd")
var actor: CharacterBody3D
var sk: Skeleton3D
var stage: Node3D
var failures: Array[String] = []
var count := 0
var frames_read := 0
var bone_reads := 0
var bad_basis := 0
var broken_links := 0
var max_link_delta := 0.0
var previous: Dictionary = {}
var clips: Dictionary = {}
var gaps: Dictionary = {}
var region := "settle"
var metrics: Dictionary = {}
var ids := PackedInt32Array()
var lengths := PackedFloat32Array()

func _initialize() -> void: call_deferred("run")

func ck(value: bool, label: String) -> void:
	count += 1
	print(("PASS " if value else "FAIL "), label)
	if not value: failures.append(label)

func box(pos: Vector3, size: Vector3) -> void:
	var b := StaticBody3D.new()
	b.collision_layer = 33
	var c := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	c.shape = shape
	b.add_child(c)
	b.position = pos
	stage.add_child(b)

func bounds() -> Dictionary:
	return {"frames":0,"max_y":-INF,"min_y":INF,"max_speed":0.0,"max_camera_dy":0.0,"hand_step":0.0,"min_heel":INF,"touches":0,"drift_sq":0.0,"drift_n":0}

func sample() -> void:
	var rig = actor.rig
	frames_read += 1
	var mt: Dictionary = metrics[region]
	mt.frames += 1
	mt.max_y = maxf(mt.max_y, actor.position.y)
	mt.min_y = minf(mt.min_y, actor.position.y)
	mt.max_speed = maxf(mt.max_speed, Vector2(actor.velocity.x,actor.velocity.z).length())
	clips[rig._state_key] = 1
	if not String(rig.current_gap).is_empty(): gaps[rig.current_gap] = 1
	var cam_y: float = actor.get_camera().global_position.y
	if previous.has("cam"): mt.max_camera_dy = maxf(mt.max_camera_dy, absf(cam_y - float(previous.cam)))
	previous.cam = cam_y
	for j in ids.size():
		var b := ids[j]
		var pose := sk.get_bone_global_pose(b)
		var parent := sk.get_bone_parent(b)
		bone_reads += 1
		if not pose.is_finite() or pose.basis.determinant() <= 0.0: bad_basis += 1
		var scaled := pose.basis.get_scale()
		if minf(scaled.x, minf(scaled.y, scaled.z)) < 0.55 or maxf(scaled.x, maxf(scaled.y, scaled.z)) > 1.65: bad_basis += 1
		if lengths[j] > 0.0 and parent >= 0:
			var segment := pose.origin.distance_to(sk.get_bone_global_pose(parent).origin)
			var dev := absf(segment - lengths[j])
			max_link_delta = maxf(max_link_delta, dev)
			if dev > maxf(0.06, 0.16 * lengths[j]): broken_links += 1
	for side in ["Left","Right"]:
		var hand:Vector3 = sk.to_global(sk.get_bone_global_pose(sk.find_bone(side+"Hand")).origin)
		var foot:Vector3 = sk.to_global(sk.get_bone_global_pose(sk.find_bone(side+"Foot")).origin)
		mt.min_heel = minf(mt.min_heel, foot.y)
		if previous.has(side+"Hand"): mt.hand_step=maxf(mt.hand_step,hand.distance_to(previous[side+"Hand"]))
		previous[side+"Hand"] = hand
		# Only horizons across two consecutive fully weighted contact samples.
		# Ankle is a proxy, not the sole; this is reported, not used as a surface-contact proof.
		var weights=rig.get_foot_contacts()
		var locked:bool=weights.size()==2 and float(weights[0 if side=="Left" else 1])>=0.9
		if locked: mt.touches+=1
		if locked and previous.get(side+"locked",false):
			var old:Vector3=previous[side+"Foot"]
			mt.drift_sq+=Vector2(foot.x-old.x,foot.z-old.z).length_squared()
			mt.drift_n+=1
		previous[side+"Foot"]=foot
		previous[side+"locked"]=locked

func section(label: String) -> void:
	region=label
	metrics[region]=bounds()
	previous.clear()

func ticks(n: int) -> void:
	for i in n:
		await physics_frame
		sample()

func input(move:Vector2,jump:bool=false,aim:bool=false,tap:bool=false,mode:int=0) -> void:
	actor.set_controls(move,Vector2.ZERO,move.length()>.8,jump,false,aim,tap,mode)

func reset(pos:Vector3) -> void:
	actor.clear_controls()
	ck(actor.reset_to(pos), "free reset "+str(pos))
	previous.clear()

func run() -> void:
	stage=Node3D.new();root.add_child(stage)
	box(Vector3(0,-.5,0),Vector3(120,1,160))
	for i in 8:
		var h:=.16*(i+1)
		box(Vector3(12.0,h/2.,-i*.48),Vector3(2.,h,.48))
	box(Vector3(12.,.64,-4.08),Vector3(2.,1.28,1.92))
	actor=PLAYER.new()
	actor.position=Vector3(0,.12,3)
	stage.add_child(actor)
	actor.setup(RIG.new())
	sk=actor.rig.skeleton
	for b in sk.get_bone_count():
		ids.append(b)
		var parent:=sk.get_bone_parent(b)
		var name:=String(sk.get_bone_name(b))
		var limb:=name.ends_with("LowerArm") or name.ends_with("Hand") or name.ends_with("Foot") or name.ends_with("LowerLeg")
		lengths.append(sk.get_bone_global_rest(b).origin.distance_to(sk.get_bone_global_rest(parent).origin) if limb and parent>=0 else 0.)
	section("idle");await ticks(30)
	ck(actor.grounded and sk.get_bone_count()==55,"ground + 55 bone native rig")
	section("walk");input(Vector2(0,-.28));await ticks(110)
	ck(absf(Vector2(actor.velocity.x,actor.velocity.z).length()-1.52)<.06,"fixed light-stick walking velocity")
	section("sprint");input(Vector2.UP);await ticks(75)
	ck(Vector2(actor.velocity.x,actor.velocity.z).length()>5.7,"full-stick sprint")
	section("run_jump");input(Vector2.UP,true);await ticks(90)
	ck(metrics.run_jump.max_y>.6 and actor.grounded,"running jump takes off and lands")
	section("stop");input(Vector2.ZERO);await ticks(60)
	section("stand_jump");input(Vector2.ZERO,true);await ticks(120)
	ck(metrics.stand_jump.max_y>.6 and actor.grounded,"standing jump takes off and lands")
	for mode in 4:
		section("gear"+str(mode));input(Vector2.ZERO,false,false,false,mode);await ticks(20)
		input(Vector2.ZERO,false,false,true,mode);await ticks(60)
		input(Vector2(.32,0),false,true,false,mode);await ticks(55)
	section("brace");reset(Vector3(0,2.4,15));input(Vector2.ZERO);await ticks(120)
	ck(actor.grounded and actor._landing_variant=="brace","measured drop selects brace")
	# A high airborne reset with full stick is not a running takeoff.
	# Verify measured impact momentum instead of classifying button strength.
	section("low_momentum_drop");reset(Vector3(-2,3.8,15));input(Vector2.UP);await ticks(155)
	ck(actor.grounded and actor._last_drop>=3.65 and actor._jump_impact<=-10.0 and actor._impact_entry_speed<3.0 and actor._landing_variant=="moving", "high low-momentum drop chooses moving recovery, not roll")
	# Real elevated runway gives a physically reached forward velocity before
	# an actual supported fall. No injected velocity, impact or animation state.
	box(Vector3(-10,2.1,30),Vector3(3.2,4.2,8.0))
	section("roll");reset(Vector3(-10,4.2,33.5));input(Vector2.ZERO);await ticks(24);input(Vector2.UP);await ticks(220)
	ck(actor.grounded and actor._last_drop>=3.65 and actor._jump_impact<=-10.0 and actor._impact_entry_speed>=3.0 and actor._landing_variant=="roll", "genuine supported running fall selects roll")
	# Repeat the exact runway with a low side wall outside the .32m upright
	# capsule but inside the checked visible rolling-body swept envelope.
	box(Vector3(-9.42,.65,20.0),Vector3(.12,1.30,7.0))
	section("blocked_roll");reset(Vector3(-10,4.2,33.5));input(Vector2.ZERO);await ticks(24);input(Vector2.UP);await ticks(220)
	ck(actor.grounded and actor._last_drop>=3.65 and actor._jump_impact<=-10.0 and actor._impact_entry_speed>=3.0 and actor._landing_variant!="roll", "actual narrow side-wall corridor denies otherwise eligible roll")
	section("stairs_up");reset(Vector3(12,0,2));await ticks(18);input(Vector2.UP);await ticks(90)
	ck(metrics.stairs_up.max_y>1.16 and actor._step_up_count>=4,"real tread ascent reaches top")
	section("stairs_down");reset(Vector3(12,1.28,-4.1));await ticks(15);input(Vector2.DOWN);await ticks(72)
	ck(actor.global_position.y<.3 and actor.global_position.z>0. and actor.grounded,"descends and clears the same treads")
	ck(bad_basis==0 and broken_links==0,"all sampled rig bases finite/proper and limb lengths stay bounded")
	ck(gaps.is_empty(),"no missing motion source")
	for mode in 4:
		var found:=false
		for k in clips:
			if String(k).begins_with("gear/action/prop"+str(mode)): found=true
		ck(found,"observed actual action for mode "+str(mode))
	for m in metrics:
		var mt:Dictionary=metrics[m]
		print("METRIC ",m," y ",snappedf(mt.min_y,.001),"..",snappedf(mt.max_y,.001)," cam_dy ",snappedf(mt.max_camera_dy,.001)," hand_step ",snappedf(mt.hand_step,.001)," ankle_proxy_rms_m_per_physics_sample ",snappedf(sqrt(mt.drift_sq/maxf(1,mt.drift_n)),.0001)," n ",mt.drift_n)
	print("MOTION_ROUTE ",count-failures.size(),"/",count," frame_samples=",frames_read," bone_samples=",bone_reads," max_segment_delta_m=",max_link_delta," invalid_bases=",bad_basis," bad_lengths=",broken_links," states=",clips.keys()," gaps=",gaps.keys()," failures=",failures)
	quit(0 if failures.is_empty() else 1)
