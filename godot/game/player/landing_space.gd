extends RefCounted
## Reuse the clearance shapes for one actor. Only the controller chooses a landing.
var _blockers: int
var _probe := PhysicsRayQueryParameters3D.new()
var _brace_room_shape := BoxShape3D.new()
var _brace_room_query := PhysicsShapeQueryParameters3D.new()
var _roll_room_shape := BoxShape3D.new()
var _roll_room_query := PhysicsShapeQueryParameters3D.new()

func _init(blockers: int, floor_mask: int) -> void:
	_blockers = blockers
	_probe.collision_mask = floor_mask
	_probe.collide_with_areas = false

func exclude_actor(rid: RID) -> void:
	_probe.exclude = [rid]

func _ray(actor: CharacterBody3D, start: Vector3, end: Vector3) -> Dictionary:
	_probe.from = start
	_probe.to = end
	return actor.get_world_3d().direct_space_state.intersect_ray(_probe)

func corridor_clear(actor: CharacterBody3D, axis:Vector3, distance:float, min_floor:float, tolerance:float)->bool:
	if not actor.is_on_floor() or actor.get_floor_normal().y < min_floor: return false
	var origin := actor.global_position
	var floor := actor.get_floor_normal()
	var test := actor.global_transform
	test.origin += Vector3.UP * .04
	# Sweep along the measured support plane, not horizontally into an
	# uphill ramp. The sampled floor below validates the same path.
	var travel := axis * distance
	travel.y -= floor.dot(travel) / maxf(floor.y, .001)
	if actor.test_move(test, travel, null, .003): return false
	for fraction in [.18, .38, .60, .82, 1.0]:
		var place := origin + axis * (distance * float(fraction))
		# A real continuous gentle slope is not a step or unsupported drop.
		place.y -= floor.dot(place-origin) / maxf(floor.y,.001)
		var floor_hit := _ray(actor, place + Vector3.UP * .25, place - Vector3.UP * .25)
		if floor_hit.is_empty() or Vector3(floor_hit.normal).y < min_floor or absf(Vector3(floor_hit.position).y - place.y) > tolerance:
			return false
	return true

func roll_clear(actor: CharacterBody3D, axis:Vector3, distance:float=2.35)->bool:
	if not corridor_clear(actor, axis, distance, .93, .13):return false
	# The actual Denim tucked shoulder/leg envelope is wider than the
	# .32m upright capsule (measured lateral extrema ~.55m in the tuck).
	# Reject a narrow side-wall corridor and unsupported shoulder path
	# before selecting a roll. The player still uses its original capsule.
	var n := actor.get_floor_normal()
	var tangent := axis.slide(n).normalized()
	var right := tangent.cross(n).normalized()
	_roll_room_shape.size = Vector3(1.30, 1.35, 1.0)
	_roll_room_query.shape = _roll_room_shape
	_roll_room_query.collision_mask = _blockers
	_roll_room_query.exclude = [actor.get_rid()]
	_roll_room_query.margin = .001
	_roll_room_query.transform = Transform3D(Basis(right, n, -tangent), actor.global_position + n * .695)
	var space := actor.get_world_3d().direct_space_state
	_roll_room_query.motion = Vector3.ZERO
	if not space.intersect_shape(_roll_room_query, 1).is_empty():return false
	_roll_room_query.motion = tangent * (distance / maxf(.001, Vector2(tangent.x,tangent.z).length()))
	var fractions := space.cast_motion(_roll_room_query)
	if fractions.size() == 2 and fractions[0] < .999:return false
	# Both sides of the actual shoulder track need floor, not merely a
	# centre-line ray on a narrow lip.
	for fraction in [.20, .50, .80]:
		for side in [-.48, .48]:
			var p := actor.global_position + tangent * (distance * float(fraction)) + right * float(side)
			var floor_hit := _ray(actor, p + Vector3.UP * .25, p - Vector3.UP * .25)
			if floor_hit.is_empty() or Vector3(floor_hit.normal).y < .93 or absf(Vector3(floor_hit.position).y-p.y) > .13:return false
	return true

func brace_clear(actor: CharacterBody3D)->bool:
	if not actor.is_on_floor() or actor.get_floor_normal().y < .88:return false
	var n := actor.get_floor_normal()
	var forward := (-actor.global_basis.z).slide(n).normalized()
	if forward.length_squared() < .9:return false
	var right := forward.cross(n).normalized()
	var anchor := actor.global_position + right * .28 + forward * .49
	var hit := _ray(actor, anchor + Vector3.UP * .25, anchor - Vector3.UP * .32)
	if hit.is_empty() or Vector3(hit.normal).y < .88 or absf((Vector3(hit.position) - anchor).dot(n)) > .10:
		return false
	# Cover the actual support palm/finger envelope, not a fictional wall
	# plane. This is a one-off clearance check on the real surface.
	_brace_room_shape.size = Vector3(.34, .235, .43)
	_brace_room_query.shape = _brace_room_shape
	_brace_room_query.collision_mask = _blockers
	_brace_room_query.exclude = [actor.get_rid()]
	_brace_room_query.margin = .001
	_brace_room_query.transform = Transform3D(Basis(right, n, -forward), Vector3(hit.position) + n * .135)
	return actor.get_world_3d().direct_space_state.intersect_shape(_brace_room_query, 1).is_empty()
