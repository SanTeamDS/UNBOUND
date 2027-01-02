extends RefCounted

var foot_seconds := 0.0
var drive_seconds := 0.0
var foot_meters := 0.0
var drive_meters := 0.0
var peak_kmh := 0.0

# Integrate horizontal velocity so respawning never adds teleport distance.
func sample(dt: float, driving: bool, velocity: Vector3) -> void:
	var speed := Vector2(velocity.x, velocity.z).length()
	if speed < 0.05:
		speed = 0.0
	if driving:
		drive_seconds += dt
		drive_meters += speed * dt
		peak_kmh = maxf(peak_kmh, speed * 3.6)
	else:
		foot_seconds += dt
		foot_meters += speed * dt
