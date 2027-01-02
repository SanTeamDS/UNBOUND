extends RefCounted

# Capture only static scenery. Leave the mirrors' temporary vehicle
# layers alone, including when quality changes from inside the cockpit.
class LocalProbe extends ReflectionProbe:
	const SCENERY := 1 << 15
	const SHELL := 1 << 17 # Night._bind_fill
	var lab: Node
	var mobile := false
	var course: Node
	var city: Node
	var marked := {}
	var elapsed := 0.0
	var dirty := true
	var phase := 0.0
	var jitter := 0.0
	var city_lighting := []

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
		if "city" in host:
			get_tree().node_added.connect(_mark_city)
			get_tree().node_removed.connect(_unmark_city)
		host.get_node("Night").weather_applied.connect(refresh)
		refresh()

	func _mark_city(part: Node) -> void:
		if not is_instance_valid(city) or not part is GeometryInstance3D or part is GPUParticles3D:
			return
		if city.is_ancestor_of(part) and part.get_meta("rank", 0) == 0 and not (part.layers & SCENERY):
			part.layers |= SCENERY
			marked[part] = true
			dirty = true

	func _unmark_city(part: Node) -> void:
		if marked.erase(part):
			part.layers &= ~SCENERY

	func _exit_tree() -> void:
		for part in marked.keys():
			_unmark_city(part)

	func refresh() -> void:
		course = lab.get_node_or_null("TestCourse")
		var active: Node = lab.city if "in_city" in lab and lab.in_city else null
		if active and active != city:
			dirty = true
			city = active
			for part in city.find_children("*", "GeometryInstance3D", true, false):
				_mark_city(part)
		city = active
		if city:
			# Settings reapplies weather even for input/UI changes. Only
			# invalidate static city reflections when capture inputs change.
			var state: Dictionary = lab.menu.state
			var lighting := [state.night, lab.night_active, state.weather,
				lab.road_water, state.weather_fx, state.city_detail, state.city_density,
				state.lod, state.get("fog", 0), state.get("gi", 0)]
			if lighting != city_lighting:
				city_lighting = lighting
				dirty = true
			set_process(true)
			_process(0.0)
			return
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
		if not is_instance_valid(course) and not is_instance_valid(city):
			hide()
			set_process(false)
			return
		var point: Vector3 = lab.car.global_position + Vector3.UP * lab.rig.eye.y
		var local := Vector3.ZERO if city else (course as Node3D).to_local(point)
		# Outside the course keep the sky shader's polished contour highlights.
		if local.x < -140 or local.x > 80 or local.z < -320 or local.z > 15:
			hide()
			return
		elapsed += dt
		var now: float = lab.get_node("Night").get_cycle_phase()
		# Give the renderer time to finish the six faces and roughness mips.
		# Large teleports need an immediate new capture.
		var distance_sq := global_position.distance_squared_to(point)
		if visible and distance_sq < 400.0:
			if elapsed < (0.95 if mobile else 0.48):
				return
			# The day cycle wraps at 1.0. A tiny change across zero is not a new sky.
			var drift := absf(wrapf(now-phase,-0.5,0.5))
			if not dirty and distance_sq < (100.0 if mobile else 25.0) and drift < 0.018:
				return
		elapsed = 0.0
		phase = now
		dirty = false
		# UPDATE_ONCE recaptures on transform change, even when parked.
		jitter = 0.004 - jitter
		global_position = point + Vector3.UP * jitter
		show()

# Shared by the settings menu and the standalone presentation controller.
# Preserve temporal history on no-op settings changes. FSR2 owns its own AA.
static func apply_sampling(vp: Viewport, scale_3d: float, temporal: bool, spatial: bool,
		taa: bool, msaa: int, fxaa: bool, sharpness: float, native_detail: bool) -> void:
	var mode := Viewport.SCALING_3D_MODE_BILINEAR
	if temporal:
		mode = Viewport.SCALING_3D_MODE_FSR2
	elif spatial:
		mode = Viewport.SCALING_3D_MODE_FSR
	var use_taa := taa and not temporal
	var samples := 0 if temporal or use_taa else msaa
	var post := int(fxaa and not temporal and not use_taa)
	if vp.use_taa != use_taa: vp.use_taa = use_taa
	if vp.msaa_3d != samples: vp.msaa_3d = samples
	if vp.screen_space_aa != post: vp.screen_space_aa = post
	if not is_equal_approx(vp.scaling_3d_scale,scale_3d): vp.scaling_3d_scale = scale_3d
	if vp.scaling_3d_mode != mode: vp.scaling_3d_mode = mode
	if (temporal or spatial) and not is_equal_approx(vp.fsr_sharpness,sharpness):
		vp.fsr_sharpness = sharpness
	# Offset part of the automatic negative LOD bias for temporal sampling.
	var bias := float(ProjectSettings.get_setting("rendering/textures/default_filters/texture_mipmap_bias",0.0))
	if use_taa or temporal:
		bias += 0.18 + 0.32*maxf(0.0,1.0-scale_3d)
	elif native_detail and is_equal_approx(scale_3d,1.0):
		# Keep oblique detail at native resolution without sharpening upscalers.
		bias -= 0.35
	if not is_equal_approx(vp.texture_mipmap_bias,bias): vp.texture_mipmap_bias = bias

static func apply_environment(vp: Viewport, sun: DirectionalLight3D, env: Environment,
		state: Dictionary, forward: bool) -> void:
	const rows = preload("res://shared/SettingsCatalog.gd").ROWS
	vp.mesh_lod_threshold = [4.0,2.0,1.0,0.5][state.lod]
	sun.shadow_enabled = state.shadow>0
	configure_local_shadows(vp,forward,rows.shadow[1][state.shadow] if state.shadow else 0)
	if sun.shadow_enabled:
		RenderingServer.directional_shadow_atlas_set_size(rows.shadow[1][state.shadow],true)
	sun.directional_shadow_max_distance = rows.distance[1][state.distance]
	sun.directional_shadow_mode = state.split
	sun.directional_shadow_split_1 = 0.18 if state.split==2 else 0.32
	sun.directional_shadow_split_2 = 0.36
	sun.directional_shadow_split_3 = 0.64
	sun.directional_shadow_blend_splits = state.split>0
	sun.light_angular_distance = 0.6 if state.soft else 0.0
	env.tonemap_exposure = rows.exposure[1][state.exposure]
	env.glow_enabled = bool(state.glow)
	configure_contrast(env, sun, forward)
	if forward:
		env.ssao_enabled = state.ao>0
		env.ssao_intensity = 2.4 if state.ao==2 else 1.4
		env.ssr_enabled = bool(state.ssr)

static func configure_local_shadows(vp: Viewport, forward: bool, shadow_size: int) -> void:
	# The first two quadrants each hold a low beam. Leave space for high
	# beams and reverse lamps, and restore the project budget on downgrade.
	var size := int(ProjectSettings.get_setting("rendering/lights_and_shadows/positional_shadow/atlas_size",2048))
	if forward and shadow_size >= 4096:
		size = maxi(size,4096)
	if vp.positional_shadow_atlas_size != size:
		vp.positional_shadow_atlas_size = size

static func configure_contrast(env: Environment, sun: DirectionalLight3D, forward: bool) -> void:
	# Keep HDR highlights on the emitter while preventing a broad veil over
	# storefronts and headlight receivers.
	env.glow_intensity = 0.08 if forward else 0.12
	if not forward:
		return
	env.glow_hdr_threshold = 2.20
	# Keep the nearest cascade dense around the car even at 150 m.
	if sun.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS:
		sun.directional_shadow_split_1 = minf(0.18, 12.0 / sun.directional_shadow_max_distance)
		sun.directional_shadow_split_2 = 0.25
		sun.directional_shadow_split_3 = 0.53
	sun.shadow_blur = 0.9

var _probe: LocalProbe

func apply(lab: Node, state: Dictionary) -> void:
	var env: Environment = lab.get_node("World").environment
	var forward := RenderingServer.get_current_rendering_method() == "forward_plus"
	if forward:
		env.sdfgi_cascades = 4
		env.sdfgi_min_cell_size = 0.35
		env.sdfgi_energy = 0.45
		env.sdfgi_read_sky_light = true
		env.sdfgi_enabled = bool(state.get("gi", 0))
		env.ssil_radius = 1.8
		env.ssil_intensity = 0.26 if env.sdfgi_enabled else 0.7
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
