extends SceneTree

const CAR = preload("res://vehicles/unbound/core/Sport.tscn")
const SPECS = [
	preload("res://vehicles/unbound/core/VehicleSpec.tres"),
	preload("res://vehicles/unbound/core/Hatch.tres"),
	preload("res://vehicles/unbound/core/Offroad.tres"),
]
const Model = preload("res://vehicles/unbound/core/BodyInertia.gd")
const OFFSET := Vector3(0.4, 0.5, 1.2)
const CARGO := 200.0
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func _init() -> void:
	run.call_deferred()

func run() -> void:
	for source in SPECS:
		var spec = source.duplicate()
		spec.read_geometry()
		var base := Model.calculate(spec, 0, Vector3.ZERO)
		var loaded := Model.calculate(spec, CARGO, OFFSET)
		var mu: float = spec.mass_kg * CARGO / (spec.mass_kg + CARGO)
		check((loaded - base).distance_to(mu * Vector3(1.69, 1.60, 0.41)) < 0.002, "Parallel axes")
		check(Model.calculate(spec, CARGO, Vector3.ZERO) == base, "Centered point cargo")
		var stock := Vector3.ZERO
		for mode in 3:
			var moment: Vector3 = [Vector3.ZERO, base, loaded][mode]
			var rates := Vector3.ZERO
			for axis in 3:
				var car = CAR.instantiate()
				car.spec = source
				root.add_child(car)
				car.gravity_scale = 0
				car.angular_damp = 0
				if mode == 2:
					car.mass = spec.mass_kg + CARGO
					car.center_of_mass += OFFSET * (CARGO / car.mass)
				car.inertia = moment
				await physics_frame
				await physics_frame
				if mode == 0 and axis == 0:
					print(source.resource_path, " Jolt ", car.get_inverse_inertia_tensor().inverse())
				var impulse := Vector3.ZERO
				impulse[axis] = 100.0
				car.apply_torque_impulse(impulse)
				await physics_frame
				var omega: Vector3 = car.angular_velocity
				rates[axis] = omega[axis]
				if mode != 0:
					check(omega.distance_to(impulse / moment) < 0.0001, "Impulse response %s %s" % [mode, axis])
				car.free()
			print("I ", moment, " rad/s ", rates)
			if mode == 0:
				stock = rates
			elif mode == 1:
				var delta := (rates / stock - Vector3.ONE).abs()
				check(delta.y < 0.02 and delta.x < 0.15 and delta.z < 0.15, "Stock response")
	print("Body inertia failures ", failures)
	quit(1 if failures else 0)
