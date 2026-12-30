extends SceneTree

# --headless --fixed-fps 60 --script res://tests/lights/RearLampsTest.gd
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
	lab.vehicle_audio.set_levels(0, 0, 0)
	lab.driver.set_enabled(false)
	var view = lab.view
	var car = lab.car
	var fill = lab.get_node("Night").fill
	var stop_glow := car.get_node("VisualBody/StopGlow") as Node3D
	lab.menu.state.weather = 0
	lab.menu.state.night = 1
	lab.apply_weather()
	check(view.reverse_beams.size() == 2, "Pair of reverse beams")
	for beam: SpotLight3D in view.reverse_beams:
		check(beam.shadow_enabled, "Reverse light respects obstacles")
		var axis := -beam.basis.z
		check(beam.position.z > 2 and axis.z > 0.8 and axis.y < -0.1, "Behind bumper, directed at road")
		check(beam.spot_range > 5 and not view.beams.has(beam), "Independent from headlights")
	var tail: float = view.rear.emission_energy_multiplier
	check(tail > 0, "Night turns on tail lights")
	lab.lights()
	check(view.rear.emission_energy_multiplier == 0 and not fill.get_child(1).visible, "Night manual off, including halo")
	for gear in [1, -1, 0]:
		for brake in [false, true, false]:
			for lamps in [false, true, false]:
				view.update_lamps({"gear":gear, "braking":brake}, lamps)
				var red: float = view.rear.emission_energy_multiplier
				check(red > tail * 2 if brake else red == (tail if lamps else 0.0), "Stop takes priority over tail")
				check(fill.get_child(2).is_visible_in_tree() == (brake or lamps), "Halo follows red lights")
				check(stop_glow.is_visible_in_tree() == brake, "Extra stop glow only during braking")
				check((view.reverse.emission_energy_multiplier > 0) == (gear == -1), "White only in R")
				for beam in view.reverse_beams:
					check(beam.is_visible_in_tree() == (gear == -1), "Road illumination follows R")
	lab.menu.state.night = 0
	lab.apply_weather()
	for i in 65: await physics_frame
	lab.toggle_signal(2)
	car.set_command(0, 0, 1, 0)
	await process_frame
	await process_frame
	check(car.gear == -1 and not car.braking and view.rear.emission_energy_multiplier == 0, "Reverse drive is not braking")
	check(view.reverse.emission_energy_multiplier > 0 and view.reverse_beams[0].visible, "R engages white lights")
	for i in 60: await physics_frame
	check(car.linear_velocity.z > 0.5, "Actually reversing")
	car.set_command(0, 1, 0, 0)
	await process_frame
	await process_frame
	check(car.gear == -1 and car.braking and view.rear.emission_energy_multiplier > tail, "Braking in R")
	for phase in [true, false]:
		if lab.road_lights.blink != phase:
			lab.road_lights._process(1.0 / 3.0)
		check(lab.road_lights.signal_mode == 2 and lab.road_lights.blink == phase, "Hazard phase")
		check(view.reverse.emission_energy_multiplier > 0 and view.reverse_beams[1].visible and view.rear.emission_energy_multiplier > tail, "Red and white stay on")
	car.set_command(0, 0, 0, 0)
	await process_frame
	await process_frame
	check(car.gear == -1 and view.rear.emission_energy_multiplier == 0 and view.reverse_beams[1].visible, "Release brake while still in R")
	car.set_command(0, 1, 0, 0)
	for i in 100: await physics_frame
	check(car.linear_velocity.z < 0 and not car.braking, "Holding forward clears brake and reverses direction")
	await process_frame
	await process_frame
	check(car.gear == 1 and view.reverse.emission_energy_multiplier == 0 and not view.reverse_beams[0].visible, "Leaving R extinguishes white lamps and beams")
	lab.queue_free()
	await process_frame
	await process_frame
	print("Rear lamp checks: ", checks, ", failures: ", failures)
	quit(int(failures > 0))
