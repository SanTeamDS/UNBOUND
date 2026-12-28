extends SceneTree

const Lighting = preload("res://lab/LightingQuality.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var lab = preload("res://lab/DrivingLab.tscn").instantiate()
	root.add_child(lab)
	var settings := Lighting.new()
	var env: Environment = lab.get_node("World").environment
	var forward := RenderingServer.get_current_rendering_method() == "forward_plus"
	var state := {"probe":1, "gi":1, "ssil":1, "fog":1, "ssr":1, "lod":3}
	lab.menu.state.weather = 0
	lab.menu.state.night = 0
	lab.apply_weather()
	settings.apply(lab, state)
	var probe = settings._probe
	settings.apply(lab, state)
	check(probe == settings._probe and not probe.visible, "Single probe, sky fallback")
	check(env.sdfgi_enabled == forward and env.ssil_enabled == forward and env.ssr_enabled == forward and env.volumetric_fog_enabled == forward, "Renderer support")
	var clear := env.volumetric_fog_density
	var cabin: OmniLight3D = lab.get_node("Night").cabin
	var day := cabin.light_energy
	lab.toggle_course()
	check(probe.visible and probe.cull_mask & lab.get_node("Floor/Grid").layers != 0, "Course capture")
	for mesh in lab.car.find_children("*", "GeometryInstance3D", true, false):
		check((probe.cull_mask & mesh.layers) == 0, "Exclude vehicle")
	check((probe.reflection_mask & lab.car.get_node("VisualBody/Shell").layers) != 0, "Paint receives reflections")
	var start: Vector3 = probe.global_position
	lab.menu.state.weather = 3
	lab.menu.state.night = 1
	lab.apply_weather()
	probe._process(1.0)
	check(start != probe.global_position and cabin.light_energy < day, "Parked weather refresh")
	check(not forward or env.volumetric_fog_density > clear, "Rain density")
	lab.car.position.z -= 30
	probe._process(0.01)
	check(probe.global_position.distance_to(lab.car.global_position) < 3, "Teleport")
	lab.toggle_course()
	check(not probe.visible, "Return to sky")
	settings.apply(lab, {})
	check(not is_instance_valid(probe) and not env.sdfgi_enabled and not env.ssil_enabled and not env.volumetric_fog_enabled and not env.ssr_enabled, "Disable")
	lab.queue_free()
	await process_frame
	await process_frame
	var preview = preload("res://game/CityPreview.tscn").instantiate()
	root.add_child(preview)
	settings.apply(preview, state)
	probe = settings._probe
	check(probe.visible and not probe.marked.is_empty(), "City capture without TestCourse")
	var tile := MeshInstance3D.new()
	var original := tile.layers
	preview.city.add_child(tile)
	check(bool(tile.layers & probe.cull_mask), "Streamed geometry joins capture")
	preview.toggle_course()
	check(tile.layers == original and probe.marked.is_empty(), "Detached city releases layers")
	preview.toggle_course()
	check(bool(tile.layers & probe.cull_mask), "City capture resumes")
	settings.apply(preview, {})
	check(tile.layers == original, "Disable restores city layers")
	preview.vehicle_audio.bind_vehicle(null)
	preview.queue_free()
	await process_frame
	await process_frame
	print("Lighting ", RenderingServer.get_current_rendering_method(), " failures ", failures)
	quit(1 if failures else 0)
