extends RefCounted
## Low-rate static-world probes. Audio never reports contacts to gameplay.
const WALLS := [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]
var room := AudioEffectReverb.new()
var outside := AudioEffectLowPassFilter.new()
var query := PhysicsRayQueryParameters3D.new()
var blocked := false
var shelter := 0.0
var walls := 0.0
var indoor := 0.0
var wet := 0.0
var timer := 0.0
var enabled := true

func setup(ambience: String, foley: String) -> void:
	query.collision_mask = 1
	outside.resonance = .55
	outside.cutoff_hz = 19000.
	room.dry = 1.
	room.wet = 0.
	room.predelay_msec = 23.
	room.room_size = .47
	room.damping = .64
	room.spread = .92
	AudioServer.add_bus_effect(AudioServer.get_bus_index(ambience), outside)
	AudioServer.add_bus_effect(AudioServer.get_bus_index(foley), room)

func reset() -> void:
	timer = 0.
	walls = 0.
	shelter = 0.
	indoor = 0.
	blocked = false
	wet = 0.
	room.wet = 0.
	outside.cutoff_hz = 19000.

func _hit(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3) -> bool:
	query.from = a
	query.to = b
	return not space.intersect_ray(query).is_empty()

func update(world: Node, dt: float, foot: bool, cabin: bool, mobile: bool) -> void:
	var camera: Camera3D = world.get_viewport().get_camera_3d()
	if not is_instance_valid(camera): return
	var ear := camera.global_position
	var motor: Vector3 = world.car.to_global(Vector3(0, .72, -1.05))
	var delta := motor - ear
	var distance := delta.length()
	var space := camera.get_world_3d().direct_space_state
	timer -= dt
	if timer <= 0.:
		timer = .32 if mobile else .18
		var point: Vector3 = world.player.global_position + Vector3.UP * 1.45 if foot else ear
		shelter = float(_hit(space, point, point + Vector3.UP * 7.))
		walls = 0.
		if foot and enabled:
			for side: Vector3 in WALLS:
				if _hit(space, point, point + side * 10.): walls += .25
		blocked = foot and distance > 2. and distance < 55. and _hit(space, ear, motor)
	var blend := 1. - exp(-dt * 5.)
	indoor = lerpf(indoor, 1. if cabin else shelter * .66, blend)
	outside.cutoff_hz = 19000. * pow(.105, indoor)
	wet = lerpf(wet, (.018 + .13 * walls + .09 * shelter) if enabled and foot else 0., blend)
	room.wet = wet
	# Leave the driver's own mix centered. A parked or coasting car belongs
	# at its location, even when the pedestrian turns the camera away.
	var pan := 0.
	# Reserve space for close transients at idle. Under load the motor
	# naturally becomes the foreground, without lowering road or wind.
	var gain := 1.
	var exterior: bool = foot or world.session.state in ["enter", "exit"]
	if exterior:
		pan = clampf(delta.dot(camera.global_basis.x) / maxf(distance, 2.), -.87, .87)
		gain = minf(.78, 2.85 / maxf(distance, 1.)) * (1. - smoothstep(32., 55., distance))
		if blocked: gain *= .38
	world.vehicle_audio.set_listener_mix(gain, pan, float(foot and blocked), dt)
