extends RefCounted

# Capture only the course and floor. Leave the mirrors' temporary vehicle
# layers alone, including when quality changes from inside the cockpit.
class LocalProbe extends ReflectionProbe:
	const SCENERY := 1 << 15
	const SHELL := 1 << 17 # Night._bind_fill
	var lab: Node
	var mobile := false
	var course: Node
	var elapsed := 0.0
	var dirty := true
	var phase := 0.0
	var jitter := 0.0

	func configure(host: Node, low_cost: bool) -> void:
		lab = host
		mobile = low_cost
		name = "LocalReflection"
		hide()
		update_mode = ReflectionProbe.UPDATE_ONCE
		cull_mask = SCENERY
		reflection_mask = SHELL
		ambient_mode = ReflectionProbe.AMBIENT_DISABLED
		enable_shadows = false
		box_projection = false # Open track, no enclosing walls.
		size = Vector3(44, 12, 44)
		max_distance = 56.0 if mobile else 88.0
		mesh_lod_threshold = 5.0 if mobile else 2.5
		physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		host.add_child(self)
		host.get_node("Night").weather_applied.connect(refresh)
		refresh()

	func refresh() -> void:
		course = lab.get_node_or_null("TestCourse")
		if not course:
			hide()
			set_process(false)
			return
		lab.get_node("Floor/Grid").layers |= SCENERY
		for part in course.find_children("*", "GeometryInstance3D", true, false):
			part.layers |= SCENERY
		dirty = true
		set_process(true)
		_process(0.0)

	func _process(dt: float) -> void:
		if not is_instance_valid(course):
			hide()
			set_process(false)
			return
		var point: Vector3 = lab.car.global_position + Vector3.UP * lab.rig.eye.y
		var local := (course as Node3D).to_local(point)
		# Outside the course keep the sky shader's polished contour highlights.
		if local.x < -140 or local.x > 80 or local.z < -320 or local.z > 15:
			hide()
			return
		elapsed += dt
		var now: float = lab.get_node("Night").get_cycle_phase()
		# Give the renderer time to finish the six faces and roughness mips.
		# Large teleports need an immediate new capture.
		var distance := global_position.distance_to(point)
		if visible and distance < 20.0:
			if elapsed < (0.95 if mobile else 0.48):
				return
			if not dirty and distance < (10.0 if mobile else 5.0) and absf(now - phase) < 0.018:
				return
		elapsed = 0.0
		phase = now
		dirty = false
		# UPDATE_ONCE recaptures on transform change, even when parked.
		jitter = 0.004 - jitter
		global_position = point + Vector3.UP * jitter
		show()

var _probe: LocalProbe

func apply(lab: Node, state: Dictionary) -> void:
	var env: Environment = lab.get_node("World").environment
	var forward := RenderingServer.get_current_rendering_method() == "forward_plus"
	if forward:
		env.sdfgi_cascades = 4
		env.sdfgi_min_cell_size = 0.35
		env.sdfgi_energy = 0.72
		env.sdfgi_read_sky_light = true
		env.sdfgi_enabled = bool(state.get("gi", 0))
		env.ssil_radius = 1.8
		env.ssil_intensity = 0.42 if env.sdfgi_enabled else 0.7
		env.ssil_enabled = bool(state.get("ssil", 0))
		env.ssr_max_steps = 80 if state.get("lod", 1) >= 3 else 48
		env.ssr_depth_tolerance = 0.16
		env.ssr_fade_in = 0.12
		env.ssr_fade_out = 1.6
		env.ssr_enabled = bool(state.get("ssr", 0))
		env.volumetric_fog_length = 72.0
		env.volumetric_fog_sky_affect = 0.22
		env.volumetric_fog_anisotropy = 0.38
		env.volumetric_fog_temporal_reprojection_amount = 0.72
		env.volumetric_fog_enabled = bool(state.get("fog", 0))
		if env.volumetric_fog_enabled:
			lab.get_node("Night")._update_light()
	if is_instance_valid(_probe) and (not state.get("probe", 0) or _probe.lab != lab):
		_probe.free()
		_probe = null
	if state.get("probe", 0) and not is_instance_valid(_probe):
		_probe = LocalProbe.new()
		_probe.configure(lab, not forward)
