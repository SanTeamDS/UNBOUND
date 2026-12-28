extends RefCounted

# Small-angle linkage approximations. The compression fraction is signed.
# Values at full bump, per model (Sport, Hatch, Offroad).
const CAMBER := Vector3(1.35, 1.10, 0.65)
const TOE := Vector3(0.10, 0.09, 0.065)
const ANTI_DIVE := Vector3(0.14, 0.11, 0.08)
const ANTI_SQUAT := Vector3(0.10, 0.05, 0.09)

static func geometry(kind: int, front: bool, side: float, fraction: float) -> Vector2:
	var stroke := clampf(fraction, -1.0, 1.0)
	# Top of each wheel moves inward. Rear toe-in supports stability.
	var camber := -side * deg_to_rad(CAMBER[kind]) * stroke
	var toe := side * deg_to_rad(TOE[kind]) * stroke * (0.55 if front else -1.0)
	return Vector2(camber, toe)

static func pitch_support(wheels: Array, height: float, base: float, speed: float) -> void:
	# A portion of longitudinal reaction goes through the suspension links.
	# Equal and opposite changes let springs settle at a smaller pitch angle.
	var force := 0.0
	for w in wheels:
		if not w.grounded or w.load_n <= 0 or w.normal.dot(wheels[0].normal) < 0.999:
			return
		force += w.force.x
	var kind: int = wheels[0].tire_kind
	var share := ANTI_DIVE[kind] if force * speed < 0 else ANTI_SQUAT[kind]
	var delta := -force * height / base * 0.5 * share * smoothstep(0.5, 3.0, absf(speed))
	var cap := minf(minf(wheels[0].load_n, wheels[1].load_n), minf(wheels[2].load_n, wheels[3].load_n))
	delta = clampf(delta, -0.25 * cap, 0.25 * cap)
	for i in 4:
		wheels[i].load_n += delta if i < 2 else -delta
