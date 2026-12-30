extends SceneTree

# Run with --headless --fixed-fps 60 --script res://tests/lights/RoadLightsTest.gd
var checks := 0
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func ticks(count: int) -> void:
	for i in count:
		await physics_frame

func run() -> void:
	var lab = load("res://lab/DrivingLab.tscn").instantiate()
	root.add_child(lab)
	lab.vehicle_audio.set_levels(0, 0, 0)
	var lights = lab.road_lights
	if lights == null:
		push_error("RoadLights missing from DrivingLab")
		quit(1)
		return
	var car = lab.car
	var beams: Node3D = car.get_node("VisualBody/HighBeams")
	var left: Node3D = car.get_node("VisualBody/SignalLeft")
	var right: Node3D = car.get_node("VisualBody/SignalRight")
	lab.menu.state.weather = 0
	lab.menu.state.night = 0
	lab.apply_weather()
	check(not lights.high and not beams.visible and not lights.blink and lights.signal_mode == 0, "Startup")
	var low: SpotLight3D = lab.view.beams[0]
	for beam: SpotLight3D in lab.view.beams:
		check(beam.shadow_enabled, "Low beam respects obstacles")
	check(lab.view._glass.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA, "Tinted glass passes light")
	check(lab.view._glass.next_pass is ShaderMaterial, "Glass attenuates the beam independently of camera tint")
	var original := [low.spot_range, low.light_energy, low.spot_angle, low.transform]
	lab.toggle_high()
	check(low.visible and lab.headlights and lights.high and lab.dashboard.high, "High also enables low")
	check(lab.view.beams.size() == 2 and beams.get_child_count() == 2, "Two independent high beams")
	for beam: SpotLight3D in beams.get_children():
		check(beam.shadow_enabled, "High beam respects obstacles")
		check(beam.is_visible_in_tree() and beam.spot_range > low.spot_range and beam.spot_angle < low.spot_angle, "Longer, narrower beam")
	lab.toggle_high()
	check(not beams.visible and not lights.high and low.visible, "Return to low")
	check(original == [low.spot_range, low.light_energy, low.spot_angle, low.transform], "Low beams unchanged")
	lab.toggle_high()
	lab.lights()
	check(not lab.dashboard.high and not beams.visible and not lights.high, "Manual low off clears high immediately")
	lab.menu.state.night = 1
	lab.apply_weather()
	check(lab.headlights and not lights.high and not beams.visible, "Night does not restore high")
	lab.toggle_high()
	paused = true
	lab.menu.state.night = 0
	lab.apply_weather()
	paused = false
	check(not lab.headlights and not beams.visible and not lights.high, "Day clears high while paused")

	for group in [left, right]:
		check(group.get_child_count() == 2 and not group.visible, "One pair per side, initially dark")
		for lamp: MeshInstance3D in group.get_children():
			var center: Vector3 = group.transform * lamp.get_aabb().get_center()
			check(center.x * (-1 if group == left else 1) > 0.4, "Correct side")
			check(center.z * (-1 if lamp.get_index() == 0 else 1) > 1.7, "Front and rear")
	for mode in [-1, 1, 2]:
		lab.toggle_signal(mode)
		check(lights.blink and lab.dashboard.signal_mode == mode and lab.dashboard.blink, "First flash and HUD")
		check(left.visible == (mode != 1) and right.visible == (mode != -1), "Selected side")
		lights._process(0.35)
		check(not lights.blink and not left.visible and not right.visible, "Dark phase")
		lights._process(0.33)
		check(lights.blink and left.visible == (mode != 1) and right.visible == (mode != -1), "Second flash")
		lab.toggle_signal(mode)
		check(lights.signal_mode == 0 and not lights.blink and not left.visible and not right.visible, "Repeat cancels")
	lab.toggle_signal(1)
	lights._process(0.35)
	lab.toggle_signal(-1)
	check(left.visible and not right.visible and not lab.headlights, "Switch side during dark phase with headlights off")

	# Exercise the real steering rack, including steering while parked and countersteer.
	lab.driver.set_enabled(false)
	await ticks(60)
	car.set_command(-1, 0, 0, 0)
	await ticks(24)
	car.set_command(0, 0, 0, 0)
	await ticks(24)
	check(lights.signal_mode == -1, "Steering in place keeps the signal")
	car.set_command(0, 1, 0, 0)
	await ticks(110)
	check(car.linear_velocity.length() > 2.0, "Car is moving")
	car.set_command(0.6, 0.3, 0, 0)
	await ticks(18)
	car.set_command(0, 0.3, 0, 0)
	await ticks(24)
	check(lights.signal_mode == -1, "Opposite maneuver does not cancel")
	for mode in [-1, 1, 2]:
		if mode != -1:
			lab.toggle_signal(mode)
		car.set_command(-0.75 if mode == -1 else 0.75, 0.3, 0, 0)
		await ticks(24)
		check(lights.signal_mode == mode and absf(car.steering) > 0.025, "Signal held through maneuver")
		car.set_command(0, 0.3, 0, 0)
		await ticks(24)
		check(lights.signal_mode == (2 if mode == 2 else 0), "Return to center only cancels turn signals")
		check(lab.dashboard.signal_mode == lights.signal_mode, "HUD follows auto-cancel")
	lab.queue_free()
	await process_frame
	await process_frame
	print("RoadLights checks: ", checks, ", failures: ", failures)
	quit(int(failures > 0))
