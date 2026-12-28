extends RefCounted

const PASSENGER_KG := 75.0

# Local coordinates at curb ride height, +Z towards the rear axle.
# Suspension displacement is returned separately from the body-local centre.
static func calculate(spec, passengers: int, cargo_kg: float) -> Dictionary:
	var seats := 3 if spec.offroad or spec.hatch else 1
	var capacity := 300.0 if spec.offroad else (150.0 if spec.hatch else 60.0)
	var count := clampi(passengers, 0, seats)
	var cargo := clampf(cargo_kg, 0.0, capacity) if not is_nan(cargo_kg) else 0.0
	var payload := count * PASSENGER_KG + cargo
	var mass: float = spec.mass_kg + payload
	var base: float = spec.wheelbase
	var share: float = spec.front_share
	var curb := Vector3(0, spec.com_height, base * (0.5 - share))
	var offset := Vector3.ZERO
	var center := curb
	var sag := Vector2.ZERO
	var inertia := Vector3.ZERO
	if payload > 0.0:
		# Approximate seat and luggage centroids, mirrored across the centreline.
		var seat_y: float = spec.com_height + (0.24 if spec.offroad else 0.18)
		var front := Vector3(0, seat_y, 0.0 if seats == 1 else -0.07 * base)
		var rear := Vector3(0, seat_y, 0.23 * base)
		var boot := Vector3(0, spec.com_height + 0.08, 0.46 * base)
		var moment := boot * cargo
		if count > 0:
			moment += (front + rear * (count - 1)) * PASSENGER_KG
		var centroid := moment / payload
		offset = centroid - curb
		# Only internal moments about the payload centroid, in kg m².
		# BodyInertia accounts for the shift to the combined vehicle CG.
		if count > 0 and (count > 1 or cargo > 0.0):
			var q := (front - centroid) * (front - centroid) * PASSENGER_KG
			q += (rear - centroid) * (rear - centroid) * ((count - 1) * PASSENGER_KG)
			q += (boot - centroid) * (boot - centroid) * cargo
			# A lone occupant stays centred. Two rear occupants sit symmetrically.
			if count == 3:
				q.x = 2.0 * PASSENGER_KG * pow(0.24 * spec.rear_track, 2)
			inertia = Vector3(q.y + q.z, q.x + q.z, q.x + q.y)
		center += offset * (payload / mass)
		# Balance moments about the rear axle. Keep the original spring rates.
		var added_front := payload * 0.5 - moment.z / base
		var added_rear := payload - added_front
		sag.x = added_front * 9.81 / (spec.mass_kg * share * pow(TAU * spec.frequency.x, 2))
		sag.y = added_rear * 9.81 / (spec.mass_kg * (1.0 - share) * pow(TAU * spec.frequency.y, 2))
		share = (spec.mass_kg * share + added_front) / mass
	return {
		"mass_kg": mass, "center": center, "front_share": share,
		"payload_kg": payload, "payload_offset": offset, "axle_sag": sag,
		"payload_inertia": inertia,
	}
