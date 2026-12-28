extends SceneTree

const Wheel = preload("res://vehicles/unbound/core/Wheel.gd")
var failures := 0
var peak_load := 0.0
var peak_step := 0.0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func box(at: Vector3, size: Vector3, surface: String) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	body.position = at
	body.set_meta("surface", surface)
	body.add_child(shape)
	root.add_child(body)

func run() -> void:
	box(Vector3.DOWN * 0.5, Vector3(20, 1, 20), "dry")
	for side in [-1, 1]:
		# 55 mm wide strips entirely outside the center ray.
		box(Vector3(side * 2.0925, 0.04, 0), Vector3(0.055, 0.08, 1.2), "wet")
		# A rut with a flat floor and two independent raised banks.
		box(Vector3(side * 0.65, 0.03, 3), Vector3(1, 0.06, 1), "gravel")
	var body := RigidBody3D.new()
	body.gravity_scale = 0.0
	root.add_child(body)
	var wheel := Wheel.new(Node3D.new(), Vector3(0, 0.34, 0), body.get_rid(), 1)
	await physics_frame
	await physics_frame
	var state := PhysicsServer3D.body_get_direct_state(body.get_rid())
	var baseline := 350.0 * 9.81
	var reference := PackedFloat32Array()
	for side in [-1, 1]:
		for direction in [-1, 1]:
			# Teleport between independent tracks without carrying hub motion.
			wheel.hub.reset()
			var last := 0.0
			var first := reference.is_empty()
			for i in 401:
				var z: float = direction * (1.0 - i * 0.005)
				state.transform = Transform3D(Basis.IDENTITY, Vector3(side * 2.0, 0, z))
				wheel.probe(state, 0.09, 350, 1.8, 0.7)
				check(wheel.grounded and wheel.load_n >= baseline - 1.0, "Continuous support")
				if i == 0 or i == 400:
					check(absf(wheel.load_n - baseline) < 1 and wheel.surface == "dry", "Flat road")
				if absf(z) < 0.70:
					check(wheel.surface == "wet" and wheel.compression > 0.005, "Shoulder arc")
					check(absf(wheel.contact_point.y - 0.08) < 0.001, "Real contact")
					check(side * wheel.contact_point.x > 2.06, "Correct shoulder")
				if first:
					reference.append(wheel.compression)
				else:
					check(absf(wheel.compression - reference[i]) < 0.002, "Mirrored crossing")
				peak_step = maxf(peak_step, absf(wheel.compression - last))
				peak_load = maxf(peak_load, wheel.load_n)
				last = wheel.compression
		wheel.hub.reset()
		var previous := 0.0
		for i in 101:
			state.transform = Transform3D(Basis.IDENTITY, Vector3(side * i * 0.002, 0, 3))
			wheel.probe(state, 0.09, 350, 1.8, 0.7)
			check(wheel.compression >= previous - 0.0001, "Progressive bank support")
			peak_step = maxf(peak_step, absf(wheel.compression - previous))
			previous = wheel.compression
		check(absf(previous - 0.06) < 0.001, "Bank top")
	check(peak_step < 0.009 and peak_load < 6500, "Bounded steps and loads")
	wheel.node.free()
	print("Tread failures ", failures, " peak N ", peak_load, " max step m ", peak_step)
	quit(1 if failures else 0)
