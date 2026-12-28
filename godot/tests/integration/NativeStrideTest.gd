extends SceneTree
## Actual native bank and armature. No World, editor import, GPU, physics casts or file writes.
const NativeBody = preload("res://native_assets/native_body.scn")
const GroundBank = preload("res://native_assets/kevin_ground_native.res")
const Gait = preload("res://game/player/native_gait.gd")
var failures := 0
var count := 0

func _initialize() -> void: call_deferred("_run")

func check(pass_condition: bool, label: String) -> void:
	count += 1
	if not pass_condition:
		failures += 1
		printerr("FAIL: ", label)

func _run() -> void:
	var started := Time.get_ticks_msec()
	for fps in [30, 60, 120]:
		_rate(fps)
		_directions_and_terrain(fps)
		_transitions(fps)
	print("NATIVE_STRIDE checks=", count, " failures=", failures, " wall_ms=", Time.get_ticks_msec()-started)
	quit(0 if failures == 0 else 1)

func _rate(fps: int) -> void:
	var body := NativeBody.instantiate() as Node3D
	root.add_child(body)
	body.rotation.y = PI
	var sk := body.get_node("GeneralSkeleton") as Skeleton3D
	var g := Gait.new()
	g.configure(sk,GroundBank)
	var dt := 1.0 / float(fps)
	var strong := 0
	var corrected := 0
	var worst_change := 0.0
	var worst_y := 0.0
	var worst_q := 0.0
	var error_raw := 0.0
	var error_fixed := 0.0
	var samples := 0
	var max_lean := 0.0
	var motion_accumulator := 0.0
	var peak_idle_lean := 0.0
	var phase_dist := 0.0
	var contact_ticks := 0
	var probes_clean := true
	var finite_ok := true
	for k in range(fps*7):
		var t := k*dt
		var speed := 0.0
		var turn := 0.0
		if t<1.: speed = minf(1.52, t*3.04)
		elif t<3.: speed = 1.52
		elif t<4.: speed = lerpf(1.52, 4.0, t-3.)
		elif t<4.75: speed = 4.0
		elif t<5.25: speed = lerpf(4., 0., (t-4.75)*2.)
		elif t<6.: turn = 1.0
		var speed_vec := Vector3(0,0,-speed)
		# On a 120 Hz display render two poses for each 60 Hz root step.
		motion_accumulator += speed*dt
		if fps<=60 or k%2==1:
			body.position.z -= motion_accumulator
			motion_accumulator=0.0
		body.rotation.y += turn*dt
		var old_phase := g.phase
		var pose := g.sample(dt,speed_vec,false,turn)
		if t>=1. and t<3.: phase_dist += fposmod(g.phase-old_phase,1.)
		if k % fps == 0:
			var pre := [g.phase,g._lean,g.turn_phase,g.idle_time,g.dir_angle,g.walk_activation,g.direction_ready]
			g.sample(0., Vector3.RIGHT, true, -2.)
			var post := [g.phase,g._lean,g.turn_phase,g.idle_time,g.dir_angle,g.walk_activation,g.direction_ready]
			probes_clean = probes_clean and pre == post
		g.apply(sk,pose)
		max_lean = maxf(max_lean,g._lean.length())
		if t>6.75: peak_idle_lean = maxf(peak_idle_lean,g._lean.length())
		var before := [Transform3D(), Transform3D()]
		for i in 2:
			var f = g._contact.feet[i]
			before[i] = sk.get_bone_global_pose(f.ankle)
		g.refine_support(sk,dt,speed_vec,turn,true)
		var contacts := g.contact_weights()
		if contacts.max()>.6: contact_ticks+=1
		for i in 2:
			var f = g._contact.feet[i]
			var ankle := sk.get_bone_global_pose(f.ankle)
			var original: Transform3D = before[i]
			var movement := ankle.origin-original.origin
			finite_ok = finite_ok and movement.is_finite() and ankle.is_finite()
			worst_change=maxf(worst_change,movement.length())
			worst_y=maxf(worst_y,absf(movement.y))
			var q0:=original.basis.orthonormalized().get_rotation_quaternion()
			var q1:=ankle.basis.orthonormalized().get_rotation_quaternion()
			worst_q=maxf(worst_q,q0.angle_to(q1))
			if f.locked and f.confidence>.75 and speed>1.0:
				strong+=1
				var raw:Vector3=f.last_ball if f.ball else f.last_heel
				var after:Vector3=sk.global_transform*(sk.get_bone_global_pose(f.toe if f.ball else f.ankle)*(f.ball_local if f.ball else f.heel_local))
				var raw_distance:=Vector2(raw.x-f.anchor.x,raw.z-f.anchor.z).length()
				var post_distance:=Vector2(after.x-f.anchor.x,after.z-f.anchor.z).length()
				error_raw+=raw_distance
				error_fixed+=post_distance
				samples+=1
				if movement.length()>.0004: corrected+=1
	g.refine_support(sk,dt,Vector3.ZERO,0.,false)
	var cleared := g.contact_weights()
	check(probes_clean, "zero-time candidate queries mutate gait state @"+str(fps))
	check(finite_ok and worst_change<=.0555 and worst_y<.00075 and worst_q<.002, "bounded horizontal correction owns no vertical/rotation @"+str(fps))
	check(strong>fps/5 and corrected>fps/8 and contact_ticks>0, "observed support from native tracks @"+str(fps))
	check(error_raw>.015 and error_fixed<error_raw*.82, "measured planted-mark drift reduction @"+str(fps))
	check(cleared.max()==0.0, "contact immediately released off ground @"+str(fps))
	check(absf(phase_dist-1.9)<.004 and max_lean>.012 and peak_idle_lean<.003, "distance-locked fixed walk and inertia decays @"+str(fps))
	print("NATIVE_STRIDE fps=",fps," phases/3.04m=",snappedf(phase_dist,.0001)," support_samples=",samples,
		" corrected=",corrected," anchor_error_mm(before/after)=",snappedf(1000.*error_raw/maxi(1,samples),.01),"/",snappedf(1000.*error_fixed/maxi(1,samples),.01),
		" max_y_mm=",snappedf(1000.*worst_y,.001)," max_correction_mm=",snappedf(1000.*worst_change,.01)," max_rot_deg=",snappedf(rad_to_deg(worst_q),.001))
	body.free()

func _directions_and_terrain(fps:int) -> void:
	var model := NativeBody.instantiate() as Node3D
	root.add_child(model)
	var sk := model.get_node("GeneralSkeleton") as Skeleton3D
	var g := Gait.new()
	g.configure(sk, GroundBank)
	var ok := true
	for speed: float in [1.52, 4.0, 6.2]:
		for i in 16:
			var a := TAU*float(i)/16.
			var v := Vector3(sin(a), 0., -cos(a))*speed
			var c := g.choose_ground(v,true,0.,1.)
			var total := 0.0
			for key in c.weights: total+=float(c.weights[key])
			ok=ok and is_equal_approx(total,1.) and float(c.rate)>0.
	check(ok,"walk/run/sprint coverage for all cardinal and oblique aim headings @"+str(fps))
	var staircase = preload("res://game/player/terrain_presentation.gd").new()
	var dt := 1./fps
	var max_view_step := 0.0
	var max_lag := 0.0
	var last := 0.0
	staircase.reset(0.)
	# Ascend, traverse the top, descend. No transform from the visual foot
	# correction can enter the independently integrated camera/pelvis support.
	for k in range(fps*5):
		var t:=float(k)/fps
		var distance:=clampf(t if t<2. else 4.5-t, 0., 2.)
		var h:=floorf(distance*4.)*.18
		var y:float=staircase.advance(h,dt,true,true,false,3.8)
		max_view_step=maxf(max_view_step,absf(y-last))
		max_lag=maxf(max_lag,absf(h-y))
		last=y
	check(max_view_step<.16 and max_lag<.21 and absf(last)<.0005,"stair presentation absorbs real risers in both directions @"+str(fps))
	var prev_h:=0.
	var max_ballistic_deviation:=0.
	for k in range(fps):
		var t:float=float(k+1)/fps
		var h:=3.6*t-4.9*t*t
		var y:float=staircase.advance(h,dt,false,false,false,4.)
		max_ballistic_deviation=maxf(max_ballistic_deviation,absf((y-last)-(h-prev_h)))
		last=y
		prev_h=h
	check(max_ballistic_deviation<.002,"running stair departure retains actual vertical displacement @"+str(fps))
	print("NATIVE_STRIDE terrain fps=",fps," max_view_increment_cm=",snappedf(100.*max_view_step,.01)," for_18cm_risers; launch_error_mm=",snappedf(1000.*max_ballistic_deviation,.01))
	model.free()

func _transitions(fps:int) -> void:
	var model := NativeBody.instantiate() as Node3D
	root.add_child(model)
	model.rotation.y=PI
	var sk := model.get_node("GeneralSkeleton") as Skeleton3D
	var g := Gait.new()
	g.configure(sk,GroundBank)
	var dt := 1.0/float(fps)
	var settled := false
	var seam_error := INF
	var legacy_error := 0.0
	var max_pivot_delta := INF
	var turn_released := false
	var no_false_lock := true
	var immutable_source := true
	var final_reset := false
	# Find a real frame whose planted marker corrects the ankle by >5 mm.
	# Preserve contact while translating the model along its usual gait.
	for n in range(fps*5):
		model.position.z-=1.52*dt
		var generated:=g.sample(dt,Vector3(0,0,-1.52))
		var source := generated.duplicate(true)
		var borrowed : Array[Quaternion] = generated.rotations
		g.apply(sk,generated)
		var before:Array[Vector3]=[]
		for f in g._contact.feet:before.append(sk.get_bone_global_pose(f.ankle).origin)
		g.refine_support(sk,dt,Vector3(0,0,-1.52),0.,true,generated)
		immutable_source=immutable_source and borrowed==source.rotations
		for i in 2:
			var foot=g._contact.feet[i]
			var corrected:=sk.get_bone_global_pose(foot.ankle).origin
			if corrected.distance_to(before[i])>.005 and foot.confidence>.75:
				settled=true
				legacy_error=corrected.distance_to(before[i])
				# At t=0 of a state blend, restoring the captured pose must
				# produce the exact last solved frame, not the uncorrected clip.
				var next_from:=generated.duplicate(true)
				g.apply(sk,source)
				g.apply(sk,next_from)
				seam_error=sk.get_bone_global_pose(foot.ankle).origin.distance_to(corrected)
				# A quick pivot releases offsets instead of teleporting the
				# knee. Bound per-frame decay independent of refresh rate.
				max_pivot_delta=0.0
				for k in range(ceili(.18*fps)):
					var old:Vector3=foot.applied
					model.rotation.y+=6.0*dt
					var pivot:=g.sample(dt,Vector3.ZERO,false,6.0)
					g.apply(sk,pivot)
					g.refine_support(sk,dt,Vector3.ZERO,6.0,true,pivot)
					max_pivot_delta=maxf(max_pivot_delta,old.distance_to(foot.applied))
					no_false_lock=no_false_lock and not foot.locked
				turn_released=foot.applied.length()<.00001
				# A false gate represents traversal, early landing/flight or
				# steep/stepped support; no residual offsets affect either leg.
				var disabled:=g.sample(dt,Vector3.ZERO)
				g.apply(sk,disabled)
				var disabled_before:Array[Quaternion]=[]
				for f in g._contact.feet:disabled_before.append(sk.get_bone_pose_rotation(f.knee))
				g.refine_support(sk,dt,Vector3.ZERO,0.,false,disabled)
				final_reset=g.contact_weights().max()==0.
				for j in 2:final_reset=final_reset and disabled_before[j].is_equal_approx(sk.get_bone_pose_rotation(g._contact.feet[j].knee))
				break
		if settled:break
	check(settled and immutable_source and seam_error<.0005,"actual contact pose snapshot gives seamless transition @"+str(fps))
	check(no_false_lock and turn_released and max_pivot_delta<=.85*dt+.0001,"fast pivot releases no new footprints @"+str(fps))
	check(final_reset,"special and rough-terrain gates leave pose unchanged @"+str(fps))
	print("NATIVE_STRIDE transition fps=",fps," legacy_start_error_mm=",1000.*legacy_error,
		" snapshot_error_mm=",1000.*seam_error," pivot_delta_mm/frame=",1000.*max_pivot_delta)
	model.free()