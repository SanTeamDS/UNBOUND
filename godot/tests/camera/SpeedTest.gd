extends SceneTree

const Rig = preload("res://lab/camera/DriveCamera.gd")
var arm := Node3D.new()
var camera := Camera3D.new()
var failures := 0
var checks := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func sample(rig: Rig, mode: int, speed: float, dt: float, motion := 1.0, snap := false) -> Vector3:
	rig.update(camera, arm, Transform3D.IDENTITY, Vector3.FORWARD * speed, 0.0,
		mode, false, Vector2.ZERO, 47.0, motion, dt, snap)
	var neutral := 59.0 if mode >= Rig.HOOD else 47.0
	var angle := -0.10 if mode >= Rig.HOOD else -0.30
	return Vector3(camera.fov - neutral, arm.rotation.x - angle, arm.position.z)

func drive(mode: int, fps: int) -> Array[Vector3]:
	var rig := Rig.new()
	var dt := 1.0 / fps
	var samples: Array[Vector3] = []
	var prev := sample(rig, mode, 0, dt, 1.0, true)
	var peak := Vector3.ZERO
	for frame in range(1, fps * 7 + 1):
		# Two rendered frames per physics sample at 120 FPS.
		var t := floorf(frame * 60.0 / fps) / 60.0
		var speed := minf(10.0 * t, 20.0) if t <= 3.0 else maxf(0.0, 20.0 - 10.0 * (t - 3.0))
		var now := sample(rig, mode, speed, dt)
		peak = peak.max((now - prev).abs() / dt)
		prev = now
		if frame % (fps / 30) == 0:
			samples.append(now)
	check(samples[29].y > 0.006 and samples[119].y < -0.006, "Acceleration and braking pitch")
	check(samples[89].x > samples[29].x and samples[89].x > samples[119].x, "Speed builds and falls")
	check(peak.x < 2.0 and peak.y < 0.10 and peak.z < 1.2, "Smooth camera rates")
	check(prev.x < 0.01 and absf(prev.y) < 0.0001, "Settles after braking")
	return samples

func run() -> void:
	root.add_child(arm)
	arm.add_child(camera)
	await physics_frame
	var rig := Rig.new()
	for mode in 4:
		var reference := drive(mode, 60)
		for fps in [30, 120]:
			var data := drive(mode, fps)
			var error := Vector3.ZERO
			for i in reference.size():
				error = error.max((reference[i] - data[i]).abs())
			print("mode ", mode, " @ ", fps, " peak delta (deg, rad, m) ", error)
			check(error.x < 0.02 and error.y < 0.0008 and error.z < 0.005, "Matches 60 FPS")
		var entry := sample(rig, mode, 80.0, 0.0, 1.0, true)
		check(entry.x > 0 and entry.x <= Rig.ZOOM_LIMIT[mode] and absf(entry.y) < 0.0001, "View entry")
		check(sample(rig, mode, 80.0, 1.0/60).is_equal_approx(entry), "No kick after switching")
		sample(rig, mode, 30.0, 1.0/60)
		var off := sample(rig, mode, 0, 1.0/60, 0.0)
		check(absf(off.x) < 0.0001 and absf(off.y) < 0.0001 and is_equal_approx(off.z, entry.z), "Motion off")
		check(sample(rig, mode, 0, 1.0/60).is_equal_approx(off), "No residual motion")
		for i in 30:
			sample(rig, mode, -i / 6.0, 1.0/60)
		check(arm.rotation.x < (-0.10 if mode >= Rig.HOOD else -0.30), "Reverse loads forward")
		var next := (mode + 1) % 4
		var switched := sample(rig, next, -5, 1.0/60)
		var fresh := sample(Rig.new(), next, -5, 1.0/60, 1.0, true)
		check(switched.is_equal_approx(fresh), "Changing view clears the previous load")
	print("Speed checks: ", checks, ", failures: ", failures)
	quit(int(failures > 0))
