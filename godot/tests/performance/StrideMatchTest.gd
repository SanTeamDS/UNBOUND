extends SceneTree
## Compare the selected pose against the original full-skeleton search.
const Rig := preload("res://game/player/native_humanoid.gd")

func _initialize() -> void:
	_run.call_deferred()

func _reference(rig: Rig, pose: Dictionary, velocity: Vector3, aim: bool, turn: float) -> Dictionary:
	var gait = rig._gait
	var old: float = gait.phase
	var best := old
	var minimum := INF
	for n in 13:
		var phase := old if n == 12 else float(n) / 12.0
		gait.phase = phase
		var candidate: Dictionary = gait.sample(0.0, velocity, aim, turn)
		var cost := .012 * absf(wrapf(phase - old, -.5, .5))
		for i in rig._leg_match:
			var q: Quaternion = pose.rotations[i]
			cost += 1.0 - absf(q.dot(candidate.rotations[i]))
		if cost < minimum:
			best = phase
			minimum = cost
	gait.phase = best
	return gait.sample(0.0, velocity, aim, turn)

func _run() -> void:
	var rig := Rig.new()
	root.add_child(rig)
	var gait = rig._gait
	var original := PackedInt64Array()
	var current := PackedInt64Array()
	var failures := 0
	var joint_checks := 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 8321
	for i in 512:
		var aim := i % 3 != 0
		var velocity := Vector3.FORWARD.rotated(Vector3.UP, rng.randf_range(-PI, PI)) * rng.randf_range(.25, 7.0)
		var turn := rng.randf_range(-3.0, 3.0)
		if i % 16 == 0:
			gait.reset()
			for tick in 12:
				gait.sample(1.0 / 30.0, Vector3.ZERO, false, 0.0, true)
		var pose: Dictionary = gait.sample(1.0 / 60.0, velocity, aim, turn)
		gait.phase = rng.randf()
		var old: float = gait.phase
		var start := Time.get_ticks_usec()
		var expected := _reference(rig, pose, velocity, aim, turn)
		var mid := Time.get_ticks_usec()
		gait.phase = old
		var actual := rig._phase_matched_ground(pose, velocity, aim, turn)
		var end := Time.get_ticks_usec()
		original.append(mid - start)
		current.append(end - mid)
		if expected != actual or actual.rotations.size() != 55:
			failures += 1
		# A wrong candidate can still pick the same winner. Compare every
		# scored quaternion too, outside the measured interval.
		var selected: float = gait.phase
		for n in 13:
			gait.phase = old if n == 12 else float(n) / 12.0
			var full: Dictionary = gait.sample(0.0, velocity, aim, turn)
			var joints: Array[Quaternion] = gait.match_rotations(velocity, aim, turn, rig._leg_match)
			for bone in rig._leg_match:
				joint_checks += 1
				if full.rotations[bone] != joints[bone]:
					failures += 1
		gait.phase = selected
	original.sort()
	current.sort()
	print("STRIDE cases=", current.size(), " joints=", joint_checks, " failures=", failures, " reference_us=", original[255],
			"/", original[486], " current_us=", current[255], "/", current[486])
	rig.free()
	quit(int(failures > 0 or joint_checks != 512 * 13 * 6))
