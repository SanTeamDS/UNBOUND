extends SceneTree

const BodyLoad := preload("res://vehicles/unbound/core/BodyLoad.gd")
var checks := 0
var failures := 0

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func verify(model: String, seats: int, capacity: float) -> void:
	var spec = load("res://vehicles/unbound/core/" + model + ".tres").duplicate()
	spec.read_geometry()
	var original := inst_to_dict(spec)
	var curb := Vector3(0, spec.com_height, spec.wheelbase * (0.5 - spec.front_share))
	var empty := BodyLoad.calculate(spec, 0, 0)
	check(empty.center == curb and empty.front_share == spec.front_share and empty.mass_kg == spec.mass_kg, model + " curb")
	check(empty.axle_sag == Vector2.ZERO and empty.payload_offset == Vector3.ZERO, model + " ride height")
	check(BodyLoad.calculate(spec, -1, -1) == empty, model + " lower bounds")
	check(BodyLoad.calculate(spec, 0, NAN) == empty, model + " invalid cargo")
	var full := BodyLoad.calculate(spec, seats, capacity)
	# Two point masses about their centroid have inertia μ times separation².
	var pair := BodyLoad.calculate(spec, 1, capacity)
	var reduced := 75.0 * capacity / (75.0 + capacity)
	var dz: float = spec.wheelbase * (0.46 if seats == 1 else 0.53)
	var dy := 0.16 if spec.offroad else 0.10
	var expected_pair := Vector3(dz * dz + dy * dy, dz * dz, dy * dy) * reduced
	check(pair.payload_inertia.is_equal_approx(expected_pair), model + " passenger and cargo inertia")
	if seats == 3:
		var row := BodyLoad.calculate(spec, 3, 0)
		var pitch := 50.0 * pow(0.30 * spec.wheelbase, 2)
		var roll := 150.0 * pow(0.24 * spec.rear_track, 2)
		check(row.payload_inertia.is_equal_approx(Vector3(pitch, pitch + roll, roll)), model + " rear pair")
		check(full.payload_inertia.y > row.payload_inertia.y, model + " cargo increases yaw inertia")
	check(BodyLoad.calculate(spec, 99, 9999) == full, model + " upper bounds")
	check(full.front_share < spec.front_share and full.axle_sag.y > full.axle_sag.x, model + " rear bias")
	for n in range(seats + 1):
		for kg in [0.0, 12.5, capacity]:
			var data := BodyLoad.calculate(spec, n, kg)
			var label := "%s %d passengers %s kg " % [model, n, kg]
			check(data.payload_kg == n * 75 + kg and data.mass_kg == spec.mass_kg + data.payload_kg, label + "mass")
			check(data.center.x == 0 and data.payload_offset.x == 0, label + "symmetry")
			if n + int(kg > 0) <= 1:
				check(data.payload_inertia == Vector3.ZERO, label + "single point inertia")
			else:
				var inertia: Vector3 = data.payload_inertia
				check(inertia.is_finite() and inertia.x > 0 and inertia.y > 0 and inertia.z >= 0, label + "distributed inertia")
			var expected: Vector3 = curb + data.payload_offset * (data.payload_kg / data.mass_kg)
			check(data.center.is_equal_approx(expected), label + "centroid")
			var reactions := Vector2.ZERO
			for i in 2:
				var sag: float = data.axle_sag[i]
				check(sag >= 0 and sag < spec.travel, label + "travel")
				var axle: float = spec.mass_kg * (spec.front_share if i == 0 else 1 - spec.front_share)
				reactions[i] = axle * (9.81 + sag * pow(TAU * spec.frequency[i], 2))
			check(absf(reactions.x + reactions.y - data.mass_kg * 9.81) < 0.01, label + "vertical balance")
			check(absf(reactions.x - data.front_share * data.mass_kg * 9.81) < 0.01, label + "front reaction")
			var pitch: float = (reactions.y - reactions.x) * spec.wheelbase * 0.5
			check(absf(pitch - data.center.z * data.mass_kg * 9.81) < 0.01, label + "pitch balance")
	check(original == inst_to_dict(spec), model + " unchanged spec")
	print(model, " full load sag (mm) ", full.axle_sag * 1000)

func _initialize() -> void:
	verify("VehicleSpec", 1, 60)
	verify("Hatch", 3, 150)
	verify("Offroad", 3, 300)
	print("BodyLoad checks ", checks, ", failures ", failures)
	quit(1 if failures else 0)
