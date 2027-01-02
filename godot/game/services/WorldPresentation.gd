extends Node3D
## Single owner for the city atmosphere, settings and active camera/vehicle presentation.
## The driving stage supplies the active camera, time of day and physical road film.

signal settings_changed(state: Dictionary)
signal weather_changed(night: bool, rain: float, wet: float)
const RAIN := preload("res://game/services/CityRain.gd")
const VEHICLE_NIGHT := preload("res://game/services/VehicleNightPresentation.gd")
var _vehicle_night := VEHICLE_NIGHT.new()
const DisplayEffects := preload("res://lab/DisplayEffects.gd")
const LightingQuality := preload("res://lab/LightingQuality.gd")
const SKY_SHADER := preload("res://game/sky/riverside.gdshader")
const HEMISPHERE := preload("res://game/sky/kloofendal.exr")
# Own one StandardMaterial3D reference for the lifetime of the city. Without
# it the engine drops the generated emission variant when warmup exits.
var lamp_variant: StandardMaterial3D
var _wind := 0.0
var _gust := 0.0
var _sent_gust := INF
var _sent_sun := Vector4.INF
var _glare_direction := Vector3.INF
var _glare_tint := Vector3.INF
var _glare_eye := Vector3.INF
var _atmosphere_key := Vector4.INF
var _glare: MeshInstance3D
var _glare_material := ShaderMaterial.new()
var _geographic_horizon := false
var _optics := false
var _shafts := false
var _meter: CameraAttributesPractical
var _stage_bound := false
const WetRoadRT = preload("WetRoadRT.gd")
var road_rt: WetRoadRT
var _rt_camera: Camera3D
var _rt_stack: Compositor
var _base_stack: Compositor
var _parking_warmed := false

func _warm_parking(stage: Node) -> void:
	# First visibility of the parked models can compile dozens of draw pipelines.
	# Render both once on RT activation without touching the player's camera.
	if _parking_warmed: return
	_parking_warmed = true
	var view := SubViewport.new()
	view.name = "ParkingWarmup"
	view.size = Vector2i(320,180)
	view.mesh_lod_threshold = get_viewport().mesh_lod_threshold * 0.3
	view.world_3d = get_world_3d()
	view.msaa_3d = get_viewport().msaa_3d
	view.use_taa = true # Match the motion vector attachment used by city RT.
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(view)
	var camera_node := Camera3D.new()
	view.add_child(camera_node)
	var center: Vector3 = (stage.parking.cars.Hatch.body.global_position + stage.parking.cars.Offroad.body.global_position)*0.5
	camera_node.look_at_from_position(center+Vector3(-12,2,-1),center+Vector3.UP)
	RenderingServer.frame_post_draw.connect(view.queue_free, CONNECT_ONE_SHOT)

func supports_city_rt() -> bool:
	var device := RenderingServer.get_rendering_device()
	return OS.has_feature("pc") and RenderingServer.get_current_rendering_method() == "forward_plus" \
		and RenderingServer.get_current_rendering_driver_name() == "vulkan" \
		and device != null and device.has_feature(RenderingDevice.SUPPORTS_RAY_QUERY)

func detach_road_rt() -> void:
	if road_rt and _rt_camera: road_rt.history_epoch += 1
	if RenderingServer.frame_pre_draw.is_connected(_snapshot_rt):
		RenderingServer.frame_pre_draw.disconnect(_snapshot_rt)
	if is_instance_valid(_rt_camera) and _rt_camera.compositor == _rt_stack:
		_rt_camera.compositor = _base_stack
	_rt_camera = null
	_rt_stack = null
	_base_stack = null

func _snapshot_rt() -> void:
	road_rt.actors.snapshot()
	if road_rt.shadows:
		var stage := get_parent()
		var sources: Array[Light3D] = []
		for beam: SpotLight3D in stage.view.beams:
			# Direct lighting and fog need the spot map even for casters
			# missing from the RT scene, including partially tinted glass.
			if beam.is_visible_in_tree(): sources.append(beam)
		for lamp: OmniLight3D in stage.city.district.lanterns:
			if lamp.is_visible_in_tree() and not lamp.shadow_enabled: sources.append(lamp)
		road_rt.snapshot_lights(sources)
	var direction := sun.global_basis.z.normalized()
	road_rt.sunlight = Vector4(direction.x, direction.y, direction.z, sun.light_energy)

func sync_city_rt(stage: Node) -> void:
	if not is_inside_tree(): return
	var settings: Dictionary = stage.menu.state
	var enabled := bool(settings.rt_master)
	if not road_rt and (not enabled or not (settings.rt_wet_road or settings.rt_shadows or settings.rtgi or settings.rtao)): return
	var rtao := enabled and bool(settings.rtao)
	var gi := enabled and bool(settings.rtgi)
	var active: Camera3D = stage.get_viewport().get_camera_3d()
	var shadows := enabled and bool(settings.rt_shadows)
	var reflections: bool = enabled and settings.rt_wet_road
	if not (shadows or reflections or gi or rtao) or not stage.in_city or not active \
			or not supports_city_rt() or (road_rt and road_rt.failed):
		detach_road_rt()
		if not enabled or (not settings.rt_wet_road and not shadows and not gi and not rtao): road_rt = null
		env.ssao_enabled = bool(settings.ao) and RenderingServer.get_current_rendering_method() == "forward_plus"
		env.sdfgi_enabled = bool(settings.gi)
		env.ssr_enabled = bool(settings.ssr)
		sun.shadow_enabled = settings.shadow > 0
		return
	if not road_rt:
		road_rt = WetRoadRT.new()
		road_rt.capture(stage)
		_warm_parking(stage)
	road_rt.set_weather(stage.road_water, stage.night_active, stage.city.district.enable_lamps)
	road_rt.ao_quality = int(settings.rtao_quality)
	road_rt.gi_quality = int(settings.get("rtgi_quality",1))
	road_rt.shadow_quality = int(settings.get("rt_shadow_quality",1))
	road_rt.reflection_quality = int(settings.get("rt_reflection_quality",1))
	road_rt.shadow_distance = sun.directional_shadow_max_distance * lerpf(0.82,1.12,float(road_rt.shadow_quality) / 2.0)
	if _rt_camera != active or active.compositor != _rt_stack or road_rt.shadows != shadows or road_rt.reflections != reflections or road_rt.gi != gi or road_rt.rtao != rtao:
		detach_road_rt()
		road_rt.shadows = shadows
		road_rt.gi = gi
		road_rt.rtao = rtao
		road_rt.reflections = reflections
		_rt_camera = active
		_base_stack = active.compositor
		_rt_stack = Compositor.new()
		var effects: Array[CompositorEffect] = []
		if shadows or gi or rtao: effects.append(road_rt.lighting_pass())
		if reflections: effects.append(road_rt)
		if _base_stack: effects.append_array(_base_stack.compositor_effects)
		_rt_stack.compositor_effects = effects
		active.compositor = _rt_stack
		RenderingServer.frame_pre_draw.connect(_snapshot_rt)
	sun.shadow_enabled = settings.shadow > 0 and not shadows
	env.ssao_enabled = bool(settings.ao) and not rtao
	env.sdfgi_enabled = bool(settings.gi) and not gi
	env.ssr_enabled = bool(settings.ssr) and not reflections

var _beam_volume := ShaderMaterial.new()
var _beam_nodes: Array[MultiMeshInstance3D] = []
var _road_mist: FogVolume
const CYCLE_SECONDS := 180.0
const DRY_SECONDS := 150.0
const SCENERY := 1 << 15
const FORWARD_ONLY := ["gi","ssil","ssao","ssr","fog","auto_exposure","motion_blur","color_grade","ssao_quality","ssr_quality","shadow_softness","motion_blur_strength"]
const Weather := preload("WeatherProfile.gd")
var climate := Weather.new()
const StormEffects := preload("StormEffects.gd")
var _storm: StormEffects
const RainImpacts := preload("RainImpacts.gd")
var _impacts: RainImpacts
var _drift := Vector2.ZERO
var _fall_distance := 0.0
var _stage_rain: Node
var _wind_time := 0.0
var _weather_detail := 1
var _terrain: Node
var _mist_anchor := Vector3.INF
const DEFAULTS := {
	"fps":60,"vsync":true,"scale":1.0,"aa":"fxaa","filter":"bilinear","sharpness":0.5,
	"shadow":2048,"distance":55.0,"cascades":2,"af":2,
	"density":1,"detail":2,"time":0,"weather":0,"quality":1,"lamps":true,"effects":true,
	"probe":false,"gi":false,"ssil":false,"ssao":false,"ssr":false,"fog":false,"glow":false,
	"dlss":"off","dlss_mode":"quality","dlss_sharpness":0.0,"frame_generation":false,"reflex":false,
	"rtgi_quality":1,"rt_shadow_quality":1,"rt_reflection_quality":1,
	"ssao_quality":1,"ssr_quality":1,"shadow_softness":1,"motion_blur_strength":0.5,
	"auto_exposure":false,"motion_blur":false,"color_grade":false,"adaptive":false,
	"road_volume":0.7,"wipers":0,"finish":1,"dirt":0.0,"coat":true
}
const SAVE_PATH := "user://world_graphics.cfg"

var world: Node
var world_environment: WorldEnvironment
var sun: DirectionalLight3D
var camera: Camera3D
var vehicle: RigidBody3D
var vehicle_view: Node
var vehicle_windshield := true
var cabin_view := false
var road_volume := 0.7
var state := DEFAULTS.duplicate()
var renderer := ""
var mobile := false
var forward := false
var env: Environment
var sky: ShaderMaterial
var rain_module: Node
var wetness := 0.0
var rain_rate := 0.0
var dark := false
var _phase := 0.0
var _light_tick := 0.0
var _dry_tick := 0.0
var _day_rotation := Vector3(deg_to_rad(-43),deg_to_rad(-47),0)
var _day_color := Color(1,0.977,0.94)
var _day_energy := 1.74
var _ambient := Color(0.73,0.77,0.85)
var _ambient_energy := 0.72
var _sky_mix := 0.52
var _probe: ReflectionProbe
var _probe_dirty := true
var _probe_elapsed := 0.0
var _probe_pos := Vector3(INF,INF,INF)
var _probe_phase := -1.0
var _probe_bits: Dictionary = {}
var _grade: GradientTexture1D
var _exposure := CameraAttributesPractical.new()
var _compositor: Compositor
var _scale_actual := 1.0
var _last_us := 0
var _sample_ms := 0.0
var _gpu_ms := 0.0
var _frames := 0
var _slow := 0
var _fast := 0
var _settle := 1.0

func apply_stage_environment(vp: Viewport, state: Dictionary, use_forward: bool) -> void:
	LightingQuality.apply_environment(vp, sun, env, state, use_forward)

## Bind before Night caches the sky material. Isolate the inherited scene's resources.
func bind_atmosphere(node: WorldEnvironment, light: DirectionalLight3D) -> void:
	_stage_bound = true
	node.environment = node.environment.duplicate()
	env = node.environment
	sun = light
	env.sky = env.sky.duplicate()
	_install_sky()

# Two seamless, world-locked profiles. Evaluate the noise once, even on Mobile.
func _horizon() -> ImageTexture:
	var noise := FastNoiseLite.new()
	noise.seed = 719
	noise.frequency = 0.012
	noise.fractal_octaves = 5
	noise.fractal_gain = 0.52
	var image := Image.create_empty(2048,1,false,Image.FORMAT_RG8)
	for i in image.get_width():
		var p := Vector2.from_angle(TAU * i / image.get_width()) * 310.0
		var far_ridge := noise.get_noise_2dv(p)
		var near_ridge := noise.get_noise_2dv(p * 1.8 + Vector2(830,130))
		image.set_pixel(i,0,Color(0.5+0.5*far_ridge,0.5+0.5*near_ridge,0))
	return ImageTexture.create_from_image(image)

func _install_sky() -> void:
	sky = ShaderMaterial.new()
	sky.shader = SKY_SHADER
	sky.set_shader_parameter("ridges",_horizon())
	sky.set_shader_parameter("hemisphere", HEMISPHERE)
	sky.set_shader_parameter("strata", preload("res://game/world/tomsk/GroundNoise.png"))
	env.sky.sky_material = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = 12.0
	env.fog_depth_end = 145.0
	env.fog_depth_curve = 1.35
	env.fog_sky_affect = 0.0
	env.fog_aerial_perspective = 0.30
	env.fog_enabled = true

func _sync_mist(active: bool) -> void:
	var moisture := .0038*rain_rate + .011*climate.mist*climate.mist
	if not active or moisture <= 0.0:
		if _road_mist: _road_mist.hide()
		return
	if not _road_mist:
		_road_mist = FogVolume.new()
		_road_mist.name = "RoadMist"
		_road_mist.size = Vector3(144,16,144)
		_road_mist.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		var mist := ShaderMaterial.new()
		mist.shader = preload("road_mist.gdshader")
		_road_mist.material = mist
		add_child(_road_mist)
	_road_mist.material.set_shader_parameter("moisture",moisture)
	_road_mist.show()
	_place_mist()

func _place_mist() -> void:
	var cam := get_viewport().get_camera_3d()
	if not cam: return
	var eye := cam.global_position
	if _mist_anchor.distance_squared_to(eye) < 9.0: return
	_mist_anchor = eye
	var ground: float = _terrain.height_at(eye) if is_instance_valid(_terrain) else 0.0
	_road_mist.global_position = Vector3(eye.x,ground+4.0,eye.z)
	_road_mist.material.set_shader_parameter("ground",ground)

func _sync_visibility() -> void:
	# Depth fog is available on both renderers. Preserve the near field around
	# the avatar and cockpit. The distant Tomsk terrain has a kilometre-scale sky.
	var fog := climate.mist
	var far_range := lerpf(145,87,rain_rate)
	if _geographic_horizon:
		far_range += 3150.0 * pow(1.0-rain_rate,4) * pow(1.0-fog,7)
	env.fog_depth_begin = lerpf(12,2.4,fog)
	env.fog_depth_end = lerpf(far_range,47,smoothstep(.18,1,fog))
	env.fog_depth_curve = lerpf(lerpf(1.35,1.08,rain_rate),.77,fog)
	env.fog_aerial_perspective = lerpf(lerpf(.30,.52,rain_rate),.06,fog)
	_atmosphere_key = Vector4.INF
	RenderingServer.global_shader_parameter_set(&"weather_surface", Vector4(wetness,rain_rate,climate.mist,_weather_detail))
	if rain_rate > 0 and _weather_detail > 0 and not _impacts and DisplayServer.get_name() != "headless":
		_impacts = RainImpacts.new()
		add_child(_impacts)
	if _impacts:
		var roofs: Texture2D
		if is_instance_valid(world) and world.is_inside_tree() and "district" in world:
			roofs = world.district.cover.texture
		_impacts.configure(rain_rate,_weather_detail,dark,roofs)
	if climate.storm > .01 and not _storm:
		_storm = StormEffects.new()
		add_child(_storm)
	if _storm:
		_storm.configure(climate.storm,_weather_detail)
	_update_atmosphere(0.0)

func _sync_beams(stage: Node, forward_fog: bool) -> void:
	var outdoors: bool = stage.in_city or _geographic_horizon
	_sync_mist(outdoors and forward_fog)
	# Use native scattering where available. Otherwise integrate over a short
	# headlight volume. Visibility follows the actual light, including manual L.
	var use_slices: bool = outdoors and not forward_fog and stage.menu.state.weather_fx > 0
	var active := use_slices and (dark or climate.mist > .4)
	if use_slices and _beam_nodes.is_empty() and (dark or climate.mist > .4 or RenderingServer.get_current_rendering_method() == "forward_plus"):
		_beam_volume.shader = preload("beam_volume.gdshader")
		# Overlapping soft sections with denser spacing near the light.
		# Ordinary depth testing handles occlusion without a screen copy.
		var slices := MultiMesh.new()
		slices.transform_format = MultiMesh.TRANSFORM_3D
		slices.mesh = QuadMesh.new()
		slices.instance_count = 18
		for i in slices.instance_count:
			var u := (float(i)+0.5)/slices.instance_count
			var z := 0.06 + 2.3*u + 7.5*u*u
			var pose := Transform3D(Basis.IDENTITY, Vector3(0,0,-z))
			slices.set_instance_transform(i,pose)
		for beam: SpotLight3D in vehicle_view.beams:
			var volume := MultiMeshInstance3D.new()
			volume.name = "HeadlightMist"
			volume.multimesh = slices
			volume.extra_cull_margin = 2.5
			volume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			volume.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
			volume.material_override = _beam_volume
			volume.visibility_range_end = 32
			beam.add_child(volume)
			_beam_nodes.append(volume)
	if active:
		_beam_volume.set_shader_parameter("scattering",lerpf(0.045,0.15,rain_rate)+.16*climate.mist)
	for volume in _beam_nodes:
		volume.visible = active

## One shared sky; Tomsk uses measured terrain rather than decorative mountain ridges.
func set_geographic_horizon(enabled: bool) -> void:
	if _geographic_horizon == enabled: return
	_geographic_horizon = enabled
	if sky: sky.set_shader_parameter("use_ridges",not enabled)
	if _glare: _glare_material.set_shader_parameter("use_ridges",not enabled)

## Share the driving stage sky, weather and night cycle.
func sync_driving_stage(stage: Node) -> void:
	world = stage.city
	vehicle = stage.car
	vehicle_view = stage.view
	camera = stage.get_viewport().get_camera_3d()
	dark = stage.night_active
	wetness = stage.road_water
	rain_rate = stage.current_rain()
	_stage_rain = stage.get_node("Rain")
	stage.view.rain_rate = rain_rate
	if _terrain != stage.tomsk:
		_terrain = stage.tomsk
		_mist_anchor = Vector3.INF
	env.fog_enabled = stage.in_city or _geographic_horizon or climate.mist > .35
	_weather_detail = stage.menu.state.weather_fx
	# Settings applies weather before LightingQuality updates the environment.
	var use_forward := RenderingServer.get_current_rendering_method() == "forward_plus"
	_optics = (stage.in_city or _geographic_horizon) and use_forward and stage.menu.state.weather_fx > 0
	_shafts = use_forward and stage.menu.state.weather_fx == 2
	_sync_visibility()
	if _glare: _glare_material.set_shader_parameter("shafts",_shafts)
	_sync_beams(stage,use_forward and bool(stage.menu.state.get("fog",0)))
	if _stage_bound and use_forward:
		# Night owns fog density throughout the cycle. Scale scattering separately
		# from illumination so road exposure stays stable with fog disabled.
		sun.light_volumetric_fog_energy = lerpf(1.6, 2.8, rain_rate)
		for beam: SpotLight3D in vehicle_view.beams:
			beam.light_volumetric_fog_energy = lerpf(1.25, 3.65, rain_rate) if env.fog_enabled else 1.0
		if stage.in_city:
			for lamp in stage.city.district.lanterns:
				lamp.light_volumetric_fog_energy = lerpf(1.0,2.1,rain_rate)+1.2*climate.mist
	if stage.in_city:
		if world.district.density != stage.menu.state.city_density:
			world.set_density(stage.menu.state.city_density)
		if world.district.detail != stage.menu.state.city_detail:
			world.set_detail_level(stage.menu.state.city_detail)
		world.set_weather_state(dark,rain_rate,wetness,stage.menu.state.weather_fx)
		vehicle.water_map = world.district.water_map
	else:
		vehicle.water_map = stage.get_node("WetRoad").basins
	weather_changed.emit(dark,rain_rate,wetness)

## Apply after inherited presets. Standalone DrivingLab keeps its own tuning.
func tune_lighting(ao: int, detailed: bool, probe: ReflectionProbe, meter: CameraAttributesPractical = null) -> void:
	_meter = meter
	_atmosphere_key = Vector4.INF
	if is_instance_valid(probe):
		probe.intensity = 0.88
		probe.blend_distance = 3.0
	# Keep the near split dense at long view distances, including Mobile.
	if sun.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS:
		sun.directional_shadow_split_1 = minf(0.32,16.0/maxf(1.0,sun.directional_shadow_max_distance))
		sun.directional_shadow_blend_splits = true
	if RenderingServer.get_current_rendering_method() != "forward_plus":
		return
	# Allocate more texels to the walking radius. Preserve the requested
	# atlas and far distance, including custom profiles and disabled shadows.
	if sun.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS:
		var reach := maxf(sun.directional_shadow_max_distance,1.0)
		# PCSS has a very narrow contact penumbra. Reserve the nearest
		# cascade for the vehicle and distribute the remaining range gradually.
		var soft := sun.light_angular_distance > 0.0
		var first := 4.5 if soft else clampf(reach*0.1,9.0,12.0)
		sun.directional_shadow_split_1 = minf(0.15,first/reach)
		sun.directional_shadow_split_2 = minf(0.32,(14.0 if soft else 20.0)/reach)
		sun.directional_shadow_split_3 = minf(0.59,(42.0 if soft else 52.0)/reach)
		sun.shadow_blur = 1.60 if soft else 0.90
	# Match sheltered brick to the outdoor sky reference at fixed exposure.
	env.sdfgi_energy = 1.22
	env.ssil_radius = 1.45
	env.ssil_intensity = 0.32 if env.sdfgi_enabled else 0.52
	# Occlude a fraction of direct light too. Keep open pavement and sky unchanged.
	env.ssao_radius = 1.05 if ao == 2 else 0.75
	env.ssao_intensity = 2.15 if ao == 2 else 1.35
	env.ssao_detail = 0.82 if ao == 2 else 0.58
	env.ssao_light_affect = 0.38 if ao == 2 else 0.24
	env.ssr_max_steps = 64 if detailed else 40
	env.ssr_depth_tolerance = 0.12
	env.ssr_fade_in = 0.10
	env.ssr_fade_out = 1.25

func setup(world_node: Node, environment_node: WorldEnvironment, sun_node: DirectionalLight3D, current_camera: Camera3D) -> void:
	if world != world_node:
		_clear_probe_bits()
	world = world_node
	world_environment = environment_node
	sun = sun_node
	camera = current_camera
	renderer = RenderingServer.get_current_rendering_method()
	# Headless boot retains the chosen renderer configuration even when no RD exists.
	if renderer.is_empty() or renderer == "dummy":
		renderer = str(ProjectSettings.get_setting("rendering/renderer/rendering_method","mobile"))
	mobile = OS.has_feature("mobile") or renderer == "mobile"
	forward = renderer == "forward_plus" and not mobile
	env = world_environment.environment
	if env == null:
		env = Environment.new()
		world_environment.environment = env
	# Keep one Environment and one Sun, never create a second WorldEnvironment node.
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	_install_sky()
	env.sky.process_mode = Sky.PROCESS_MODE_QUALITY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.12
	env.tonemap_white = 4.8
	sun.rotation = _day_rotation
	sun.light_energy = _day_energy
	sun.light_color = _day_color
	sun.shadow_bias = 0.06
	sun.shadow_normal_bias = 0.65
	sun.shadow_blur = 1.35
	if not is_instance_valid(rain_module):
		rain_module = RAIN.new()
		rain_module.name = "CityRain"
		add_child(rain_module)
		rain_module.bind(self)
		if is_instance_valid(vehicle):
			rain_module.set_vehicle(vehicle)
	if is_instance_valid(_probe) and _probe_bits.is_empty() and is_instance_valid(world):
		for node in world.find_children("*", "GeometryInstance3D", true, false):
			_mark_probe_geometry(node)
		_probe_dirty = true
	if not get_tree().node_added.is_connected(_node_added):
		get_tree().node_added.connect(_node_added)
	if not get_tree().node_removed.is_connected(_node_removed):
		get_tree().node_removed.connect(_node_removed)
	apply_settings(state)
	set_process(true)

func supported(key: String) -> bool:
	if not DEFAULTS.has(key): return false
	if key in ["rtgi_quality","rt_shadow_quality","rt_reflection_quality"]:
		return _stage_bound and supports_city_rt()
	if key in FORWARD_ONLY: return forward
	if key == "filter" or key == "sharpness": return forward
	if key == "probe": return renderer in ["mobile","forward_plus"]
	if key in ["dlss","dlss_mode","dlss_sharpness","frame_generation","reflex"]: return forward and not mobile
	return true

func is_feature_available(key: String) -> bool:
	# Godot's stock 4.8 renderer has no NVIDIA DLSS or frame-generation backend.
	# Keep the rows in the PC menu so a future plugin can expose them cleanly.
	return key not in ["dlss","dlss_mode","dlss_sharpness","frame_generation","reflex"]

func available(key: String) -> bool:
	if not supported(key): return false
	if key in ["finish","dirt","coat"]: return is_instance_valid(vehicle_view)
	if key == "wipers": return is_instance_valid(vehicle) and vehicle_windshield
	return true

func allowed_values(key: String) -> Array:
	match key:
		"aa": return ["off","fxaa","msaa2","msaa4","taa"] if forward else ["off","fxaa","msaa2","msaa4"]
		"filter": return ["bilinear","fsr1","fsr2"] if forward else ["bilinear"]
		"dlss": return ["off","quality","balanced","performance","ultra_performance"]
		"dlss_mode": return ["quality","balanced","performance","ultra_performance"]
		"dlss_sharpness": return [0.0,0.25,0.5,0.75,1.0]
		"fps": return [30,45,60,90,120,0]
		"shadow": return [0,1024,2048,4096]
		"cascades": return [1,2,4]
		"time": return [0,1,2,3,4]
		"weather": return range(Weather.LABELS.size())
		"rtgi_quality","rt_shadow_quality","rt_reflection_quality": return [0,1,2]
		"ssao_quality","ssr_quality","shadow_softness": return [0,1,2]
		"density","detail","quality","finish": return [0,1,2]
		"af": return [0,1,2,3,4]
		"wipers": return [0,1,2,3]
	return []

func settings_snapshot() -> Dictionary:
	return state.duplicate(true)

func effective_scale() -> float:
	return _scale_actual

func apply_settings(request: Dictionary) -> Dictionary:
	var rejected := {}
	var old_weather: int = state.weather
	var old_time: int = state.time
	var old_adaptive: bool = state.adaptive
	var old_scale: float = state.scale
	var old_fps: int = state.fps
	var old_vsync: bool = state.vsync
	for key in request:
		if not DEFAULTS.has(key):
			rejected[key] = "unknown"
			continue
		var value: Variant = request[key]
		if not is_feature_available(key):
			state[key] = DEFAULTS[key]
			if not is_same(value,state[key]): rejected[key] = "backend_unavailable"
			continue
		if not supported(key):
			# Keep sliders numeric and switches boolean when loading PC settings
			# on Mobile. A boolean in a quality slot aborts the whole load.
			state[key] = DEFAULTS[key]
			if not is_same(value,state[key]): rejected[key] = "renderer_unsupported"
			continue
		var allowed := allowed_values(key)
		if not allowed.is_empty():
			if value in allowed: state[key] = value
			elif value is float and int(value) == value and int(value) in allowed: state[key] = int(value)
			else: rejected[key] = "invalid_value"
		elif key in ["scale","distance","sharpness","road_volume","dirt","motion_blur_strength"]:
			if not (value is int or value is float) or not is_finite(float(value)):
				rejected[key] = "invalid_number"
				continue
			match key:
				"scale": state.scale = clampf(float(value),0.5,1.0 if mobile else 1.5)
				"distance": state.distance = clampf(float(value),20,150)
				"sharpness": state.sharpness = clampf(float(value),0,2)
				_: state[key] = clampf(float(value),0,1)
		elif DEFAULTS[key] is bool:
			if value is bool: state[key] = value
			elif value in [0,1]: state[key] = bool(value)
			else: rejected[key] = "invalid_bool"
	if not is_instance_valid(world_environment): return rejected
	if old_weather != state.weather or rain_module == null:
		_dry_tick = 0.0
		var rates := Weather.rates(state.weather)
		wetness = rates.y
		rain_rate = rates.x
	if old_time != state.time:
		_phase = 0.0
		_light_tick = 0.0
		_probe_dirty = true
	env.sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL if state.time == 4 else Sky.PROCESS_MODE_QUALITY
	Engine.max_fps = int(state.fps)
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if state.vsync else DisplayServer.VSYNC_DISABLED)
	if old_adaptive != state.adaptive or old_scale != state.scale or old_fps != state.fps or old_vsync != state.vsync:
		_reset_sampler()
		if DisplayServer.get_name() != "headless":
			RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(),state.adaptive)
		_apply_scale(state.scale)
	elif not state.adaptive:
		_apply_scale(state.scale)
	else:
		_apply_scale(_scale_actual)
	get_viewport().anisotropic_filtering_level = int(state.af)
	get_viewport().mesh_lod_threshold = [4.0,2.0,1.0][state.detail]
	sun.shadow_enabled = state.shadow > 0
	LightingQuality.configure_local_shadows(get_viewport(),forward,state.shadow)
	if sun.shadow_enabled:
		RenderingServer.directional_shadow_atlas_set_size(int(state.shadow),true)
	sun.directional_shadow_max_distance = state.distance
	sun.directional_shadow_mode = [1,2,4].find(int(state.cascades))
	sun.directional_shadow_split_1 = 0.18 if state.cascades == 4 else 0.32
	sun.directional_shadow_split_2 = 0.36
	sun.directional_shadow_split_3 = 0.64
	sun.directional_shadow_blend_splits = state.cascades > 1
	env.glow_enabled = bool(state.glow)
	LightingQuality.configure_contrast(env, sun, forward)
	env.ssao_enabled = forward and bool(state.ssao) and int(state.ssao_quality) > 0
	env.ssr_enabled = forward and bool(state.ssr) and int(state.ssr_quality) > 0
	env.sdfgi_enabled = forward and bool(state.gi)
	env.sdfgi_cascades = 4
	env.sdfgi_min_cell_size = 0.35
	env.sdfgi_read_sky_light = true
	env.ssil_enabled = forward and bool(state.ssil)
	env.volumetric_fog_enabled = forward and bool(state.fog)
	env.volumetric_fog_length = 72.0
	env.volumetric_fog_sky_affect = 0.22
	env.volumetric_fog_anisotropy = 0.38
	env.volumetric_fog_temporal_reprojection_amount = 0.72
	_apply_camera()
	road_volume = state.road_volume
	if is_instance_valid(world):
		if world.has_method("set_density"): world.set_density(state.density)
		if world.has_method("set_detail_level"): world.set_detail_level(state.detail)
		if world.has_method("set_lamps_enabled"): world.set_lamps_enabled(state.lamps)
		if world.has_method("set_effects_enabled"): world.set_effects_enabled(state.effects)
	_apply_vehicle_finish()
	_update_weather()
	_configure_probe()
	tune_lighting(int(state.ssao), state.detail == 2, _probe, _meter)
	# Explicit controls take precedence over shared scene defaults.
	if forward:
		sun.shadow_blur = [0.55,0.95,1.35][int(state.shadow_softness)]
		env.ssao_radius = [0.48,0.72,1.0][int(state.ssao_quality)]
		env.ssao_intensity = [0.65,0.85,1.05][int(state.ssao_quality)]
		env.ssr_max_steps = [24,40,64][int(state.ssr_quality)]
	settings_changed.emit(settings_snapshot())
	return rejected

func set_quality(option: String, value: Variant) -> Dictionary:
	return apply_settings({option:value})

func set_time_mode(mode: int) -> void:
	set_quality("time",mode)

func set_weather_mode(mode: int) -> void:
	set_quality("weather",mode)

func set_camera(next: Camera3D) -> void:
	if is_instance_valid(camera) and camera != next:
		if camera.attributes == _exposure: camera.attributes = null
		if camera.compositor == _compositor: camera.compositor = null
	camera = next
	_apply_camera()

func set_cabin_view(active: bool) -> void:
	cabin_view = active

func set_vehicle(body: RigidBody3D, view: Node = null, sport_windshield: bool = true) -> void:
	if is_instance_valid(world) and "district" in world and is_instance_valid(world.district) and "water_map" in world.district:
		var basins: RefCounted = world.district.water_map
		if is_instance_valid(vehicle) and "water_map" in vehicle and vehicle.water_map == basins:
			vehicle.water_map = null
		if is_instance_valid(body) and "water_map" in body:
			body.water_map = basins
	vehicle = body
	vehicle_view = view
	vehicle_windshield = sport_windshield
	_vehicle_night.bind(body,view)
	if rain_module: rain_module.set_vehicle(vehicle)
	_apply_vehicle_finish()
	_update_weather()

func _apply_scale(value: float) -> void:
	_scale_actual = clampf(value,.5,1.0 if mobile else 1.5)
	var vp := get_viewport()
	var temporal: bool = forward and state.filter == "fsr2" and _scale_actual <= 1.0
	var spatial: bool = forward and state.filter == "fsr1" and _scale_actual < 1.0
	LightingQuality.apply_sampling(vp,_scale_actual,temporal,spatial,forward and state.aa=="taa",
			1 if state.aa=="msaa2" else (2 if state.aa=="msaa4" else 0),state.aa=="fxaa",state.sharpness,
			forward and state.af == 4 and state.detail == 2 and state.aa == "msaa4")

func _apply_camera() -> void:
	if env == null: return
	_meter = _exposure if forward and bool(state.auto_exposure) else null
	_atmosphere_key = Vector4.INF
	var grading := forward and bool(state.color_grade)
	if grading and not _grade:
		_grade = DisplayEffects.grade_curve()
	env.adjustment_enabled = grading
	env.adjustment_color_correction = _grade if grading else null
	if not is_instance_valid(camera): return
	if forward and bool(state.auto_exposure):
		DisplayEffects.configure_meter(_exposure)
		camera.attributes = _exposure
	elif camera.attributes == _exposure:
		camera.attributes = null
	var blur := forward and bool(state.motion_blur)
	if blur and not _compositor:
		_compositor = Compositor.new()
		var velocity_blur = preload("res://lab/VelocityBlur.gd").new()
		velocity_blur.strength = float(state.motion_blur_strength)
		_compositor.compositor_effects = [velocity_blur]
	elif blur and _compositor and not _compositor.compositor_effects.is_empty():
		_compositor.compositor_effects[0].strength = float(state.motion_blur_strength)
	if blur: camera.compositor = _compositor
	elif camera.compositor == _compositor: camera.compositor = null

func _apply_vehicle_finish() -> void:
	if not is_instance_valid(vehicle_view): return
	if vehicle_view.has_method("apply_finish"): vehicle_view.apply_finish(state.finish,state.dirt)
	if "paint" in vehicle_view and vehicle_view.paint is ShaderMaterial:
		vehicle_view.paint.set_shader_parameter("detailed",forward and state.detail == 2)
		vehicle_view.paint.set_shader_parameter("coat",0.85 if state.coat else 0.0)
		vehicle_view.paint.set_shader_parameter("beads",state.effects and state.quality > 0)

func _update_weather() -> void:
	if env == null: return
	climate.sample(state.weather)
	_weather_detail = state.quality if state.effects else 0
	dark = state.time == 1 or state.time in [2,3] or (state.time == 4 and _phase >= .20 and _phase < .80)
	_update_light()
	_sync_visibility()
	_sync_mist(env.volumetric_fog_enabled)
	if is_instance_valid(world):
		if world.has_method("set_weather_state"):
			world.set_weather_state(dark,rain_rate,wetness,state.quality)
		elif world.has_method("set_weather_mode"):
			world.set_weather_mode(1 if dark else (2 if wetness>0.0 else 0))
	if is_instance_valid(vehicle) and vehicle.has_method("set_road_wetness"):
		vehicle.set_road_wetness(wetness)
	if is_instance_valid(vehicle_view) and "paint" in vehicle_view and vehicle_view.paint is ShaderMaterial:
		vehicle_view.paint.set_shader_parameter("wetness",wetness)
	if rain_module:
		rain_module.set_wiper_mode(state.wipers)
		rain_module.apply_weather(dark,rain_rate if state.effects else 0.0,wetness if state.effects else 0.0,state.quality)
	_probe_dirty = true
	weather_changed.emit(dark,rain_rate,wetness)

func _update_light() -> void:
	# Same procedural sky, calibrated atmosphere and time curve as original Night.
	var morning: bool = state.time == 2 or (state.time == 4 and _phase > .5)
	var t := minf(_phase,1.0-_phase)
	if state.time != 4:
		t = .25 if state.time in [2,3] else (.5 if dark else 0.0)
	var evening := smoothstep(.02,.25,t)
	var moon := smoothstep(.25,.40,t)
	var lamps := smoothstep(.20,.28,t)
	var low_sun := Vector3(deg_to_rad(-5.0),deg_to_rad(-161 if morning else -199),0)
	var moon_rot := Vector3(deg_to_rad(-24),deg_to_rad(-152),0)
	sun.rotation = _day_rotation.lerp(low_sun,evening).lerp(moon_rot,moon)
	var warm := Color("ffbe91") if morning else Color("ff8545")
	var twilight := Color("9096c3") if morning else Color("aa7d9e")
	var direct := _day_color.lerp(warm,evening).lerp(Color("d4e4ff"),climate.cloud)
	sun.light_color = direct.lerp(Color("99bcff"),moon)
	sun.light_energy = lerpf(lerpf(_day_energy,1.10,evening),0.23,moon)*(1.0-0.84*climate.cloud)
	var diffuse := _ambient.lerp(twilight,evening).lerp(Color("b2c2d4"),climate.cloud*(1.0-0.5*evening))
	env.ambient_light_color = diffuse.lerp(Color("68789b"),moon)
	env.ambient_light_energy = lerpf(lerpf(_ambient_energy,.44,evening)+climate.cloud*.11,.29,moon)
	env.ambient_light_sky_contribution = lerpf(lerpf(_sky_mix,.40,evening),.32,moon)
	_vehicle_night.apply(diffuse,lamps,rain_rate,dark)
	if env.volumetric_fog_enabled:
		env.volumetric_fog_density = 0.00022+0.00055*evening+0.0032*rain_rate
		env.volumetric_fog_albedo = Color("e4edff").lerp(twilight,.24*evening)
	sky.set_shader_parameter("night",dark)
	sky.set_shader_parameter("cloud_cover",climate.cloud)
	sky.set_shader_parameter("detail",state.quality)
	sky.set_shader_parameter("morning",morning)
	sky.set_shader_parameter("twilight",evening*(1.0-moon))
	sky.set_shader_parameter("moon_weight",moon)
	if is_instance_valid(vehicle_view) and "beams" in vehicle_view:
		for beam: SpotLight3D in vehicle_view.beams:
			beam.light_color = Color("fff3dc")
			beam.rotation_degrees = Vector3(-5.0,signf(beam.position.x)*1.8,0)
			beam.spot_angle = 26.0 if forward else 23.0
			beam.spot_angle_attenuation = 1.25 if forward else 1.65
			if forward: beam.shadow_blur = 1.35
			beam.spot_range = [28.0,32.0,34.0][state.quality]
			beam.spot_attenuation = 0.56
			beam.light_energy = lerpf(5.0,11.0,lamps)*(1.0+0.04*wetness)

func _configure_probe() -> void:
	if not state.probe or not supported("probe"):
		if is_instance_valid(_probe): _probe.queue_free();_probe=null
		_clear_probe_bits()
		return
	if is_instance_valid(_probe): return
	_probe = ReflectionProbe.new()
	_probe.name = "CityLocalReflection"
	_probe.update_mode = ReflectionProbe.UPDATE_ONCE
	_probe.cull_mask = SCENERY
	_probe.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
	_probe.enable_shadows = false
	_probe.box_projection = false
	_probe.size = Vector3(44,12,44)
	_probe.max_distance = 56.0 if mobile else 88.0
	_probe.mesh_lod_threshold = 5.0 if mobile else 2.5
	_probe.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_probe)
	if is_instance_valid(world):
		for n in world.find_children("*","GeometryInstance3D",true,false): _mark_probe_geometry(n)
	_probe_dirty = true
	_probe_elapsed = 1.0
	_update_probe(0.0)

func _mark_probe_geometry(node: Node) -> void:
	if node is GeometryInstance3D and not node is GPUParticles3D and node.get_meta("rank",0) == 0:
		var id := node.get_instance_id()
		if not _probe_bits.has(id):
			_probe_bits[id] = node.layers
			node.layers |= SCENERY

func _node_added(node: Node) -> void:
	if is_instance_valid(_probe) and is_instance_valid(world) and world.is_ancestor_of(node):
		_mark_probe_geometry(node)

func _node_removed(node: Node) -> void:
	var id:=node.get_instance_id()
	if _probe_bits.has(id):
		if node is GeometryInstance3D:
			node.layers=(node.layers & ~SCENERY) | (_probe_bits[id] & SCENERY)
		_probe_bits.erase(id)

func _clear_probe_bits() -> void:
	for id in _probe_bits:
		var node := instance_from_id(id)
		if is_instance_valid(node): node.layers = (node.layers & ~SCENERY) | (_probe_bits[id] & SCENERY)
	_probe_bits.clear()

func _update_probe(dt: float) -> void:
	if not is_instance_valid(_probe) or not is_instance_valid(camera): return
	_probe_elapsed += dt
	var at := vehicle.global_position + Vector3.UP*2 if cabin_view and is_instance_valid(vehicle) else camera.global_position
	if _probe_elapsed < 1.0: return
	if not _probe_dirty and at.distance_squared_to(_probe_pos) < 100.0 and absf(wrapf(_phase-_probe_phase,-0.5,0.5)) < .02: return
	_probe_elapsed=0.0
	_probe_dirty=false
	_probe_pos=at
	_probe_phase=_phase
	# Jitter re-triggers the one-shot probe when stationary weather changes.
	_probe.global_position = at + Vector3.UP*(.002 if _probe.global_position.is_equal_approx(at) else 0.0)

func _reset_sampler() -> void:
	_last_us=0
	_sample_ms=0.0
	_gpu_ms=0.0
	_frames=0
	_slow=0
	_fast=0
	_settle=1.0

func _adaptive(dt: float) -> void:
	if not state.adaptive or DisplayServer.get_name()=="headless": return
	var now := Time.get_ticks_usec()
	var prev := _last_us
	_last_us=now
	if prev==0: return
	var ms := (now-prev)*.001
	if ms>250.0: _reset_sampler(); return
	if _settle>0.0: _settle-=dt;return
	var target := float(state.fps) if state.fps>0 else 60.0
	if state.vsync:
		var hz := DisplayServer.screen_get_refresh_rate(get_window().current_screen)
		if hz>0: target=minf(target,hz)
	var budget:=1000.0/target
	var gpu:=RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())
	_sample_ms+=ms
	_gpu_ms+=clampf(gpu,0.0,budget*2)
	_frames+=1
	if _sample_ms<750:return
	var wall:=_sample_ms/_frames
	var gpu_avg:=_gpu_ms/_frames
	_sample_ms=0;_gpu_ms=0;_frames=0
	_slow=_slow+1 if wall>budget*1.06 and gpu_avg>budget*.96 else 0
	_fast=_fast+1 if wall<budget*1.05 and gpu_avg>0 and gpu_avg<budget*.72 else 0
	var floor_scale:=minf(.8,float(state.scale))
	if _slow>=2 and _scale_actual>floor_scale:
		_apply_scale(maxf(floor_scale,_scale_actual-.05));_reset_sampler()
	elif _fast>=5 and _scale_actual<float(state.scale):
		_apply_scale(minf(state.scale,_scale_actual+.05));_reset_sampler()

func _update_atmosphere(dt: float) -> void:
	if _road_mist and _road_mist.visible: _place_mist()
	_wind_time += dt
	var pulse := .84 + .11*sin(_wind_time*1.35) + .05*sin(_wind_time*3.1)
	_gust = move_toward(_gust, climate.wind*pulse, dt * 0.4)
	if _storm and climate.storm > .01:
		var inside := cabin_view
		if _stage_bound:
			var stage := get_parent()
			inside = stage.camera_mode == stage.rig.CABIN and stage._driving()
		_storm.advance(dt,get_viewport().get_camera_3d(),inside)
	if rain_rate > 0.0:
		# Integrate the offset. Multiplying elapsed time by a changing gust
		# would teleport every raindrop whenever the wind changes.
		var speed := Vector2(.94,.34)*(1.0+5.2*_gust+2.3*climate.storm)
		var fall_speed := lerpf(6.0,14.0,smoothstep(.04,.48,rain_rate))
		_fall_distance += fall_speed*dt
		_drift += speed*dt
		var drops: Node = _stage_rain if _stage_bound else rain_module
		if drops and drops._fall:
			var material: ShaderMaterial = drops._fall.material_override
			material.set_shader_parameter("drift",Vector4(_drift.x,_drift.y,speed.x,speed.y))
			material.set_shader_parameter("descent",Vector2(_fall_distance,fall_speed))
	_wind = fposmod(_wind + dt * (0.0015 + _gust * 0.002), 1.0)
	RenderingServer.global_shader_parameter_set(&"riverside_wind", _wind)
	# Keep global shader writes out of the steady, calm path.
	if _gust != _sent_gust:
		RenderingServer.global_shader_parameter_set(&"riverside_gust", _gust)
		_sent_gust = _gust
	var direction := sun.global_basis.z.normalized()
	# Night updates the same sky during the cycle. Fade out the projection
	# before the directional light switches from the sun to the moon.
	var moon := clampf(float(sky.get_shader_parameter("moon_weight")),0.0,1.0)
	var shade := 0.24 * smoothstep(0.10,0.40,direction.y) * (1.0-moon) * (1.0-climate.cloud)
	var sunlight := Vector4(direction.x,direction.y,direction.z,shade)
	if sunlight != _sent_sun:
		RenderingServer.global_shader_parameter_set(&"riverside_sun", sunlight)
		_sent_sun = sunlight
	var dusk := float(sky.get_shader_parameter("twilight"))
	var morning := bool(sky.get_shader_parameter("morning"))
	_update_glare(direction,moon,dusk)
	var key := Vector4(moon,rain_rate,float(env.volumetric_fog_enabled),-dusk if morning else dusk)
	# Elevation varies even when the sky colour key stays constant.
	var depth := lerpf(20.0,110.0,1.0-smoothstep(0.10,0.44,direction.y))
	if not is_equal_approx(sun.directional_shadow_pancake_size,depth):
		sun.directional_shadow_pancake_size = depth
	if key == _atmosphere_key: return
	_atmosphere_key = key
	if is_instance_valid(world) and "district" in world and is_instance_valid(world.district):
		world.district.skyline.material.set_shader_parameter("cycle",Vector3(dusk,moon,climate.cloud))
	var warm := dusk * (1.0 - climate.cloud)
	if env.volumetric_fog_enabled:
		env.volumetric_fog_anisotropy = lerpf(0.38,0.26,rain_rate)
		env.volumetric_fog_temporal_reprojection_amount = lerpf(0.72,0.55,rain_rate)
	var haze := Color("f6c6ab") if morning else Color("ef9e79")
	env.fog_light_color = Color("b0c8db").lerp(haze,warm).lerp(Color("445475"),moon)
	var fog := climate.mist
	var bank := Color("c3cfda").lerp(haze,.32*dusk).lerp(Color("526489"),moon)
	env.fog_light_color = env.fog_light_color.lerp(bank,fog)
	env.fog_light_energy = lerpf(.78-.24*climate.cloud,.18+.12*rain_rate,moon)
	var tint := env.fog_light_color.srgb_to_linear() * env.fog_light_energy
	RenderingServer.global_shader_parameter_set(&"weather_air",Vector4(tint.r,tint.g,tint.b,fog))
	# Reserve highlight range for overlapping beams on pale receivers.
	env.tonemap_white = lerpf(4.8,16.0,moon)
	# Keep manual exposure independent. Native metering remains per viewport.
	if _meter:
		# Prevent dark pavement from driving the night meter into lamp clipping.
		_meter.auto_exposure_min_sensitivity = lerpf(78.0,140.0,moon)
		_meter.auto_exposure_speed = lerpf(1.35,0.90,moon)
		_meter.auto_exposure_max_sensitivity = 205.0 - 25.0*moon
		_meter.auto_exposure_scale = 0.245 - 0.045*warm - 0.055*moon
	if env.adjustment_enabled:
		env.adjustment_contrast = lerpf(1.025 + 0.035*warm,1.0,moon)
		env.adjustment_saturation = 1.0 - 0.08*warm - 0.10*rain_rate - .15*fog
	env.fog_sun_scatter = warm * 0.32
	var base := (lerpf(.19,.46,rain_rate) + .10*warm) * (.58 if env.volumetric_fog_enabled else 1.0)
	env.fog_density = lerpf(base,.985,pow(fog,1.18))

func _update_glare(direction: Vector3, moon: float, dusk: float) -> void:
	var cam := get_viewport().get_camera_3d()
	var active := _optics and moon < 0.08 and climate.cloud < .90 and climate.mist < .8 and is_instance_valid(cam)
	if active:
		active = cam.is_position_in_frustum(cam.global_position + direction * 10.0)
	if not active:
		if _glare and _glare.visible: _glare.hide()
		return
	if not _glare:
		_glare = MeshInstance3D.new()
		_glare.name = "SolarGlare"
		_glare.mesh = QuadMesh.new()
		_glare_material.shader = preload("solar_glare.gdshader")
		_glare_material.set_shader_parameter("shafts",_shafts)
		_glare_material.set_shader_parameter("hemisphere",HEMISPHERE)
		_glare_material.set_shader_parameter("ridges",sky.get_shader_parameter("ridges"))
		_glare_material.set_shader_parameter("use_ridges",not _geographic_horizon)
		_glare.material_override = _glare_material
		_glare.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_glare.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		_glare.ignore_occlusion_culling = true
		add_child(_glare)
	var eye := cam.global_position
	if eye != _glare_eye or direction != _glare_direction or not _glare.visible:
		_glare.global_position = eye + direction * 2.0
	if direction != _glare_direction:
		_glare_material.set_shader_parameter("direction",direction)
		_glare_direction = direction
	if eye != _glare_eye:
		_glare_material.set_shader_parameter("eye",eye)
		_glare_eye = eye
	var tint := Vector3(1.0,0.86,0.65).lerp(Vector3(1.0,0.43,0.16),dusk)
	tint = tint * (1.0-climate.cloud) * (1.0-climate.mist) * (1.0-smoothstep(0.0,0.08,moon))
	if tint != _glare_tint:
		_glare_material.set_shader_parameter("tint",tint)
		_glare_tint = tint
	if not _glare.visible: _glare.show()

func _process(dt: float) -> void:
	if env == null:return
	if _stage_bound and road_rt and _rt_stack:
		if road_rt.failed or _rt_camera != get_viewport().get_camera_3d():
			sync_city_rt(get_parent())
	_update_atmosphere(dt)
	if _stage_bound: return
	if state.time==4:
		var was_dark:=dark
		_phase=fposmod(_phase+dt/CYCLE_SECONDS,1.0)
		dark=_phase>=.20 and _phase<.80
		if dark!=was_dark: _update_weather()
		_light_tick+=dt
		if _light_tick>=1.0/15.0:
			_light_tick=fmod(_light_tick,1.0/15.0)
			_update_light()
	if state.weather==1 and wetness>0:
		_dry_tick+=dt
		# Sub-percent wetness change: throttle presentation and material changes
		# to avoid updating all city batches on every render frame.
		if _dry_tick>=1.0:
			wetness=maxf(0.0,wetness-_dry_tick*Weather.rates(Weather.WET).y/DRY_SECONDS)
			_dry_tick=0.0
			if is_instance_valid(world) and world.has_method("set_weather_state"):
				world.set_weather_state(dark,rain_rate,wetness,state.quality)
			if is_instance_valid(vehicle) and vehicle.has_method("set_road_wetness"):vehicle.set_road_wetness(wetness)
			if is_instance_valid(vehicle_view) and "paint" in vehicle_view:vehicle_view.paint.set_shader_parameter("wetness",wetness)
			_sync_visibility()
			if rain_module: rain_module.set_wetness(wetness if state.effects else 0.0)
	_update_probe(dt)
	_adaptive(dt)

func save_settings() -> Error:
	var cfg:=ConfigFile.new()
	cfg.set_value("city","version",1)
	for key in state: cfg.set_value("city",key,state[key])
	return cfg.save(SAVE_PATH)

func load_settings() -> Error:
	var cfg:=ConfigFile.new()
	var result:=cfg.load(SAVE_PATH)
	if result!=OK:return result
	if cfg.get_value("city","version",0)!=1:return ERR_FILE_UNRECOGNIZED
	var values:={}
	for key in DEFAULTS:
		values[key]=cfg.get_value("city",key,DEFAULTS[key])
	apply_settings(values)
	return OK

func _exit_tree() -> void:
	for key in [&"weather_air",&"weather_surface",&"weather_flash"]:
		RenderingServer.global_shader_parameter_set(key,Vector4.ZERO)
	# Another world may own the global uniforms before this node re-enters.
	_sent_gust = INF
	_sent_sun = Vector4.INF
	detach_road_rt()
	road_rt = null
	if get_tree().node_added.is_connected(_node_added):
		get_tree().node_added.disconnect(_node_added)
	if get_tree().node_removed.is_connected(_node_removed):
		get_tree().node_removed.disconnect(_node_removed)
	_vehicle_night.clear()
	_clear_probe_bits()
	if state.adaptive and DisplayServer.get_name()!="headless":
		RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(),false)
