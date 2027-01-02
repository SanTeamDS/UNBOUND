extends RefCounted
## Observe accepted state only. No inputs, timers that predict a door, or writes to the car.
var car_id := 0
var door_open := false
var phase := 0.
var blink := false
var high := false
var sweep := -1
var cranking := false
var running := false
var brake := false

func update(mix: Node, world: Node, cabin: bool) -> void:
	var session: Node = world.session
	var car: RigidBody3D = world.car
	var lights: Node = world.road_lights
	var rain: Node = world.get_node_or_null("Rain")
	if not rain or not rain.is_processing(): rain = world.presentation.rain_module
	var stroke := -1
	if cabin and is_instance_valid(rain) and rain._travel > 0. and rain._parked <= 0.:
		stroke = int(rain._phase >= .5)
	var ratio: float = session.car.get_door_ratio()
	var starting: bool = car.starter > 0.
	var on: bool = car.engine_running
	var held: bool = car.handbrake > .65
	var flash: bool = is_instance_valid(lights) and lights.blink
	var beam: bool = is_instance_valid(lights) and lights.high
	if car_id != car.get_instance_id():
		car_id = car.get_instance_id()
		door_open = ratio >= .04
		phase = session.phase
		blink = flash
		high = beam
		cranking = starting
		running = on
		brake = held
		sweep = stroke
	if session.state in ["enter", "exit"] and not session.uses_static_transfer() and not session.moving_exit:
		if not door_open and ratio >= .04:
			door_open = true
			mix.cue("latch", session.anchor("handle_left"), .64, "open")
		elif door_open and ratio < .035:
			door_open = false
			mix.cue("shut", session.anchor("handle_left"), .92, "close")
		if (phase < .64 and session.phase >= .64) or (phase > .64 and session.phase <= .64):
			mix.cue("seat", session.anchor("seat_driver"), .55, "seat")
	else:
		door_open = false
	phase = session.phase
	var dash := car.to_global(Vector3(-.32, 1., -.33))
	if starting and not cranking:
		mix.cue("crank", car.to_global(Vector3(0, .64, -1.18)), .68, "starter", mix.ENGINE)
	if not on and running:
		mix.cue("latch", dash, .12, "ignition", mix.ENGINE, .75, -6.)
	if session.state == "drive":
		if flash != blink:
			mix.cue("relay", dash, .34, "signal", mix.MECH, 1.15 if flash else .88, 0. if cabin else -6.)
		if beam != high or held != brake:
			mix.cue("relay", dash, .23, "switch", mix.MECH, .72)
		if stroke >= 0 and sweep != stroke:
			mix.cue("wipe", car.to_global(Vector3(0, 1., -.64)), .5, "wiper", mix.MECH,
				clampf(rain._rate / 1.25, .6, 1.1))
	blink = flash
	high = beam
	brake = held
	sweep = stroke
	cranking = starting
	running = on
