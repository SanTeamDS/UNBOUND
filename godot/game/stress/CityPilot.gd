extends RefCounted
## VehicleCityRouteTest route in the XZ plane, closed through the Sport spawn.
const ROUTE: Array[Vector2] = [
	Vector2(4,12), Vector2(17,12.25), Vector2(19.2,12.25), Vector2(21.3,11.55),
	Vector2(22.8,9.7), Vector2(23.4,7.2), Vector2(23.4,-14.5), Vector2(22.7,-17.4),
	Vector2(20.8,-19.45), Vector2(18.2,-20.3), Vector2(-18.2,-20.3), Vector2(-20.9,-19.55),
	Vector2(-22.8,-17.5), Vector2(-23.4,-14.7), Vector2(-23.4,8.6), Vector2(-22.7,11.1),
	Vector2(-20.9,12.65), Vector2(-18.4,13.4), Vector2(-3,13.4), Vector2(4,12)
]

var laps: int = 0
var progress: float = 0.0
var distance: float = 0.0
var _next := 1
var _last := Vector3.INF
var _lengths := PackedFloat64Array([0.0])

func _init() -> void:
	for i in range(1, ROUTE.size()):
		_lengths.append(_lengths[-1] + ROUTE[i - 1].distance_to(ROUTE[i]))

func _guide(point: Vector2) -> Vector2:
	var remaining := 3.8
	var i := _next
	while true:
		var span := point.distance_to(ROUTE[i])
		if span >= remaining:
			return point.lerp(ROUTE[i], remaining / span)
		remaining -= span
		point = ROUTE[i]
		i = 1 if i == ROUTE.size() - 1 else i + 1
	return point

func step(world: Node, dt: float) -> void:
	if dt <= 0.0:
		return
	var car: RigidBody3D = world.car
	var position := car.global_position
	if _last.is_finite():
		distance += position.distance_to(_last)
	_last = position
	var pos := Vector2(position.x, position.z)
	var point := pos
	for i in range(ROUTE.size() - 1):
		var start := ROUTE[_next - 1]
		var segment := ROUTE[_next] - start
		var t := (pos - start).dot(segment) / segment.length_squared()
		if t < 0.97 and pos.distance_to(ROUTE[_next]) >= 0.70:
			point = start + segment * maxf(t, 0.0)
			progress = (_lengths[_next - 1] + start.distance_to(point)) / _lengths[-1]
			break
		_next += 1
		if _next == ROUTE.size():
			_next = 1
			laps += 1
	var heading := _guide(point) - pos
	var err := angle_difference(car.global_rotation.y, atan2(-heading.x, -heading.y))
	var wanted := 5.6 if absf(err) < 0.30 else 4.0
	if absf(err) < 0.08 and point.distance_to(ROUTE[_next]) > 12.0 and car.road_wetness <= 0.001:
		wanted = 7.0
	var speed := car.linear_velocity.length()
	var steer := clampf(-err * 1.6, -1.0, 1.0)
	var gas := clampf((wanted - speed) * 0.32, 0.0, 0.62)
	var brake := clampf((speed - wanted) * 0.18, 0.0, 0.55)
	world._drive(steer, gas, brake, 0.0)
