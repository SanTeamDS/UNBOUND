extends SceneTree

var checks := 0
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func run() -> void:
	var lab = load("res://lab/DrivingLab.tscn").instantiate()
	root.add_child(lab)
	var module = lab.get_node("Night")
	lab.menu.state.weather = 0
	lab.menu.state.night = 0
	lab.apply_weather()
	var sun: DirectionalLight3D = lab.get_node("Sun")
	var env: Environment = lab.get_node("World").environment
	var sky: ShaderMaterial = env.sky.sky_material
	var emission: Color = lab.view.rear.emission
	var base := sun.light_energy
	var rotation := sun.rotation
	var ambient := env.ambient_light_color
	var exposure := env.tonemap_exposure
	var shadows := sun.shadow_enabled
	lab.menu.state.night = 1
	lab.apply_weather()
	check(module.fill.visible and module.fill.get_child_count() == 3, "Night fill without course")
	check(lab.view.rear.emission.r > emission.r, "Tail lights")
	check((module.fill.get_child(0).light_cull_mask & lab.get_node("Floor/Grid").layers) == 0, "Isolated fill")
	check(lab.headlights and lab.view.beams[0].visible, "Night turns on lights")
	check(sun.light_energy < base and sky.get_shader_parameter("night"), "Moon")
	lab.toggle_course()
	var course = lab.get_node("TestCourse")
	# Static twilight modes keep the lamps coherent with the host's night flag.
	for mode in [2, 3]:
		lab.menu.state.night = mode
		lab.apply_weather()
		check(lab.headlights and lab.view.beams[0].visible, "Twilight turns on lights")
		check(sky.get_shader_parameter("moon_weight") == 0.0 and sky.get_shader_parameter("twilight") > 0.9,
			"Twilight sky")
		check(course.has_node("StreetLights"), "Twilight street lights")
	lab.menu.state.night = 4
	lab.cycle_night = false
	lab.apply_weather()
	check(is_zero_approx(module.get_cycle_phase()) and not lab.headlights, "Cycle starts at day")
	module._process(module.CYCLE_SECONDS * 0.21)
	check(lab.cycle_night and lab.headlights and sky.get_shader_parameter("night"), "Cycle dark boundary")
	check(course.has_node("StreetLights"), "Cycle street lights")
	lab.cycle_night = false
	lab.apply_weather()
	module.restore_cycle_phase(0.1)
	check(is_zero_approx(module.get_cycle_phase() - 0.1) and not module._cycle_dark, "Cycle phase restore")
	lab.menu.state.night = 1
	lab.apply_weather()
	for quality in 3:
		module.apply_weather(true, 0.0, 0.0, quality)
		var moon := sun.light_energy
		var lights := lab.view.beams as Array
		var energy: float = lights[0].light_energy
		var batch = course.get_node("NightMarkers")
		check(batch.multimesh.instance_count >= 100, "Course lights")
		check(lights.size() == 2 and lights[0].spot_range >= 28 and lights[1].spot_range >= 28, "Range")
		module.apply_weather(true, 0.0, 1.0, quality)
		check(lights[0].light_energy > energy and sun.light_energy == moon, "Independent wet surface")
		module.apply_weather(true, 1.0, 0.0, quality)
		check(sun.light_energy < moon and lights[0].light_energy == energy, "Independent clouds")
		check(course.get_node("NightMarkers") == batch, "Reuse marker batch")
	lab.lights()
	lab.apply_weather()
	check(not lab.view.beams[1].visible, "Manual override")
	lab.toggle_course()
	lab.toggle_course()
	check(lab.has_node("TestCourse/NightMarkers"), "Rebuilt course")
	module.apply_weather(false, 1.0, 0.0, 0)
	check(not lab.has_node("TestCourse/NightMarkers") and sun.light_energy < base, "Overcast day")
	module.apply_weather(false, 0.0, 0.0, 2)
	check(not module.fill.visible and lab.view.rear.emission == emission, "Fill and lights restored")
	check(sun.light_energy == base and sun.rotation.is_equal_approx(rotation), "Sun restored")
	check(env.ambient_light_color == ambient and not sky.get_shader_parameter("night"), "Day sky restored")
	check(env.tonemap_exposure == exposure and sun.shadow_enabled == shadows, "Settings unchanged")
	lab.queue_free()
	await process_frame
	await process_frame
	print("Night checks: ", checks, ", failures: ", failures)
	quit(int(failures > 0))

