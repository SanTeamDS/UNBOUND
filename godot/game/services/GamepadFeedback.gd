extends RefCounted
## Mixes gameplay cues into the standard weak and strong gamepad motors.
## Times are in seconds. Each keyframe contains time, weak motor, strong motor.
const CUES := {
	&"unarmed": [Vector3(0, .30, .12), Vector3(.045, .18, .07), Vector3(.085, 0, 0)],
	&"one_hand": [Vector3(0, .92, .36), Vector3(.036, .58, .24), Vector3(.09, .12, .06), Vector3(.13, 0, 0)],
	&"two_hands": [Vector3(0, .71, .91), Vector3(.05, .40, .78), Vector3(.11, .13, .40), Vector3(.19, 0, 0)],
	&"blade": [Vector3(0, .19, .04), Vector3(.035, .46, .10), Vector3(.10, 0, 0)],
	&"target": [Vector3(0, .48, .16), Vector3(.055, .1, .07), Vector3(.092, 0, 0)],
	&"land": [Vector3(0, .57, .93), Vector3(.055, .30, .63), Vector3(.16, .08, .27), Vector3(.23, 0, 0)],
	&"roll": [Vector3(0, .63, .85), Vector3(.07, .20, .30), Vector3(.145, .27, .49), Vector3(.27, 0, 0)],
	&"grab": [Vector3(0, .50, .58), Vector3(.045, .16, .36), Vector3(.125, 0, 0)],
	&"vault": [Vector3(0, .39, .16), Vector3(.055, .21, .10), Vector3(.115, 0, 0)],
	&"shift": [Vector3(0, .46, .30), Vector3(.055, .16, .12), Vector3(.105, 0, 0)],
	&"bump": [Vector3(0, .55, .67), Vector3(.055, .21, .43), Vector3(.15, 0, 0)],
	&"car_landing": [Vector3(0, .50, .86), Vector3(.075, .34, .60), Vector3(.23, 0, 0)],
	&"crash": [Vector3(0, .93, 1.0), Vector3(.09, .49, .85), Vector3(.19, .20, .46), Vector3(.34, 0, 0)],
}
const ATTACKS := [&"unarmed", &"one_hand", &"two_hands", &"blade"]

# A short watchdog stops the hardware if the main thread blocks. Steady
# effects are refreshed only as needed and textures are capped at 30 updates/s.
const COMMAND_TTL := .12
const OUTPUT_PERIOD := 1.0 / 30.0
const HEARTBEAT := .075
const OUTPUT_FLOOR := .012

var device := -1
var _candidate := -1
var intensity := .75
var _time := 0.0
var _pulses := {}
var _next_command := 0.0
var _last_command := -1.0
var _last_output := Vector2.ZERO
var _road := Vector2.ZERO
var _car_id := 0
var _velocity := Vector3.ZERO
var _compression := PackedFloat32Array()
var _gear := 0
var _air_time := 0.0
var _next_crash := 0.0
var _next_bump := 0.0
var _native_pipe: FileAccess
var _native_pad := -1
var _native_ready := false
var _native_deadline := 0
var _trigger_output := Vector2.ZERO # LT, RT
var _last_trigger_output := Vector2.ZERO

func select_device(candidate: int) -> void:
	if candidate == _candidate: return
	clear()
	_candidate = candidate
	device = candidate if candidate >= 0 and _supports_pad(candidate) else -1
	if device >= 0: prepare_device(device)

func prepare_device(candidate: int) -> void:
	if candidate == _native_pad: return
	_native_pad = candidate
	_native_pipe = null
	_native_ready = false
	if candidate >= 0: _open_native()

func shutdown() -> void:
	select_device(-1)
	prepare_device(-1)

func clear() -> void:
	_silence()
	_pulses.clear()
	_next_command = _time
	_road = Vector2.ZERO
	_trigger_output = Vector2.ZERO
	_car_id = 0
	_air_time = 0.0
	_next_crash = _time
	_next_bump = _time

func pulse(cue: StringName, strength := 1.0, delay := 0.0) -> void:
	if device < 0 or intensity <= 0.0 or strength <= 0.0: return
	_pulses[cue] = [_time + delay, clampf(strength, 0.0, 1.0)]
	_next_command = minf(_next_command, _time + delay)

func attack(mode: int) -> void:
	if mode >= 0 and mode < ATTACKS.size():
		pulse(ATTACKS[mode])

func land(speed: float, drop: float, variant: String) -> void:
	var strength := clampf(.13 + .63 * smoothstep(2.0, 9.0, speed) + .24 * smoothstep(.5, 3.2, drop), 0.0, 1.0)
	pulse(&"roll" if variant == "roll" else &"land", strength)

func sample_car(car: RigidBody3D, dt: float) -> void:
	var wheels: Array = car.get("wheels")
	var gear: int = car.get("gear")
	var velocity := car.linear_velocity
	var speed := Vector2(velocity.x, velocity.z).length()
	var fresh := _car_id != car.get_instance_id() or _compression.size() != wheels.size()
	if fresh:
		_car_id = car.get_instance_id()
		_compression.resize(wheels.size())
		_air_time = 0.0
	var contact_count := 0
	var texture := Vector2.ZERO
	var slide := 0.0
	var anti_lock := 0.0
	var bump := 0.0
	for i in wheels.size():
		var wheel: RefCounted = wheels[i]
		var stroke: float = wheel.compression
		var stroke_rate := (stroke - _compression[i]) / dt
		_compression[i] = stroke
		if not wheel.grounded or wheel.load_n < 100.0: continue
		contact_count += 1
		var load := smoothstep(100.0, maxf(1200.0, wheel.reference_n), wheel.load_n)
		texture += _surface(wheel.surface, speed, i) * load
		var water := smoothstep(.4, 5.0, wheel.depth_mm) * smoothstep(3.0, 19.0, speed)
		texture += Vector2(.27 + wheel.hydro * .14, .11) * water * load
		var sideways := smoothstep(.09, .34, absf(wheel.slip_angle)) * smoothstep(.7, 4.5, absf(wheel.lateral))
		var spinning := smoothstep(.12, .48, absf(wheel.slip)) * smoothstep(1.1, 7.0, wheel.slip * wheel.longitudinal)
		slide = maxf(slide, maxf(sideways, spinning) * load)
		if wheel.abs_active: anti_lock = maxf(anti_lock, load)
		if not fresh and wheel.load_n > maxf(2500.0, wheel.reference_n * 1.22):
			bump = maxf(bump, stroke_rate)
	# Give lateral scrub a low-heavy texture and leave room for the
	# faster, mostly weak-motor ABS pulses during combined braking.
	var scrub := Vector2(.19, .29) * slide * _wave(6.0, .15, .55) * (1.0 - anti_lock * .65)
	var abs_beat := smoothstep(.40, .80, _wave(9.0, 0.0, 0.0))
	var braking := anti_lock * abs_beat * smoothstep(1.8, 7.0, speed)
	_trigger_output = Vector2(.72 * braking, 0.0)
	var road := (texture / float(maxi(1, wheels.size())) + scrub).min(Vector2(.72, .62))
	_road = _road.lerp(road, 1.0 - exp(-27.0 * dt))
	if not fresh:
		_car_impacts(velocity, speed, contact_count, bump)
		if gear != _gear and gear > 0 and _gear > 0 and speed > 2.0 and float(car.get("service")) < .35:
			pulse(&"shift", lerpf(.35, .76, smoothstep(2.0, 23.0, speed)))
	_velocity = velocity
	_gear = gear
	_air_time = _air_time + dt if contact_count == 0 else 0.0

func _surface(surface: String, speed: float, wheel: int) -> Vector2:
	var speed_gain := smoothstep(.7, 20.0, speed)
	# Keep the pulse distinct even with four loaded tyres.
	# Front and rear axles have a small offset, so partial contact still blends.
	var offset := .07 if wheel >= 2 else 0.0
	match surface:
		"gravel": return Vector2(.34, .18) * sqrt(speed_gain) * _wave(8.0, offset, .20)
		"grass": return Vector2(.064, .39) * sqrt(speed_gain) * _wave(3.3, offset, .42)
		_: return Vector2.ZERO

func _wave(rate: float, offset: float, floor_gain: float) -> float:
	return lerpf(floor_gain, 1.0, .5 + .5 * sin(TAU * (_time * rate + offset)))

func _car_impacts(velocity: Vector3, speed: float, contacts: int, bump: float) -> void:
	var change := velocity - _velocity
	var previous_planar := Vector2(_velocity.x, _velocity.z)
	var planar_change := Vector2(change.x, change.z)
	# Ignore kicks along the prior direction of travel. A sudden loss of
	# forward speed or deflection across that direction can be an impact.
	var heading := previous_planar.normalized()
	var lost_speed := maxf(0.0, -planar_change.dot(heading))
	var deflection := absf(heading.cross(planar_change)) * smoothstep(1.0, 3.0, previous_planar.length())
	var impact := maxf(lost_speed, deflection)
	if contacts > 0 and _air_time >= .12 and _velocity.y < -1.7:
		pulse(&"car_landing", lerpf(.31, .94, smoothstep(1.7, 8.0, -_velocity.y)))
		_next_bump = _time + .24
	elif _time >= _next_crash and (impact > 1.65 or absf(change.y) > 4.8):
		var magnitude := maxf(impact, absf(change.y))
		pulse(&"crash", lerpf(.44, 1.0, smoothstep(1.65, 10.0, magnitude)))
		_next_crash = _time + .38
		_next_bump = _time + .20
	elif _time >= _next_bump and bump > .68 and speed > 1.1:
		pulse(&"bump", lerpf(.20, .84, smoothstep(.68, 3.5, bump)))
		_next_bump = _time + .17

func advance(dt: float, driving: bool) -> void:
	_poll_native()
	if device < 0: return
	if intensity <= 0.0:
		clear()
		return
	var foreground := Vector2.ZERO
	var trigger := _trigger_output if driving and _native_ready else Vector2.ZERO
	if not _pulses.is_empty():
		for cue in _pulses.keys():
			var state: Array = _pulses[cue]
			var frames: Array = CUES[cue]
			var elapsed: float = _time - state[0]
			if elapsed >= frames.back().x:
				_pulses.erase(cue)
			elif elapsed >= 0.0:
				var effect := _envelope(frames, elapsed) * float(state[1])
				if _native_ready and cue in [&"one_hand", &"two_hands"]:
					trigger.y = maxf(trigger.y, effect.x)
					effect *= Vector2(.18, .42)
				foreground = foreground.max(effect)
	var background := _road if driving else Vector2.ZERO
	if driving and not _native_ready:
		background += Vector2(.49, .10) * (_trigger_output.x / .72)
	var output := (foreground + background * (1.0 - maxf(foreground.x, foreground.y))).min(Vector2.ONE) * intensity
	trigger *= intensity
	if maxf(output.length_squared(), trigger.length_squared()) < OUTPUT_FLOOR * OUTPUT_FLOOR:
		_silence()
	elif _time >= _next_command and (output.distance_squared_to(_last_output) >= .0001 or trigger.distance_squared_to(_last_trigger_output) >= .0001 or _time - _last_command >= HEARTBEAT):
		if not _native_ready or not _send_native(output, trigger):
			_vibrate(device, output, COMMAND_TTL)
		_last_output = output
		_last_trigger_output = trigger
		_last_command = _time
		_next_command = _time + OUTPUT_PERIOD
	_time += dt

func _envelope(frames: Array, elapsed: float) -> Vector2:
	for i in range(1, frames.size()):
		var end: Vector3 = frames[i]
		if elapsed <= end.x:
			var start: Vector3 = frames[i - 1]
			return Vector2(start.y, start.z).lerp(Vector2(end.y, end.z), inverse_lerp(start.x, end.x, elapsed))
	return Vector2.ZERO

func _silence() -> void:
	if not _last_output.is_zero_approx() or not _last_trigger_output.is_zero_approx():
		if not _native_ready or not _send_native(Vector2.ZERO, Vector2.ZERO):
			_stop_pad(device)
		_last_output = Vector2.ZERO
		_last_trigger_output = Vector2.ZERO
		_next_command = _time

func _open_native() -> void:
	if not OS.has_feature("windows") or DisplayServer.get_name() == "headless": return
	if Input.get_connected_joypads().size() != 1: return
	var directory := OS.get_executable_path().get_base_dir()
	if OS.has_feature("editor"):
		directory = ProjectSettings.globalize_path("res://../build/pad-feedback-native").simplify_path()
	var helper := directory.path_join("UnboundPadFeedback.exe")
	if not FileAccess.file_exists(helper) or not FileAccess.file_exists(directory.path_join("SDL3.dll")): return
	var process := OS.execute_with_pipe(helper, [str(OS.get_process_id())], false)
	_native_pipe = process.get("stdio")
	_native_deadline = Time.get_ticks_msec() + 1500

func _poll_native() -> void:
	if not _native_pipe: return
	if Input.get_connected_joypads().size() != 1:
		if _native_ready: _send_native(Vector2.ZERO, Vector2.ZERO)
		_native_pipe = null
		_native_ready = false
		return
	if _native_ready: return
	if _native_pipe.get_8() == 82: # ASCII R, helper can address body and trigger motors.
		if device >= 0: _stop_pad(device)
		_native_ready = true
		_next_command = _time
	elif Time.get_ticks_msec() > _native_deadline:
		_native_pipe = null

func _send_native(body: Vector2, triggers: Vector2) -> bool:
	var packet := PackedFloat32Array([body.y, body.x, triggers.x, triggers.y]).to_byte_array()
	if _native_pipe.store_buffer(packet): return true
	_native_pipe = null
	_native_ready = false
	return false

func _supports_pad(candidate: int) -> bool:
	return Input.has_joy_vibration(candidate)

func _vibrate(target: int, output: Vector2, duration: float) -> void:
	Input.start_joy_vibration(target, output.x, output.y, duration)

func _stop_pad(target: int) -> void:
	Input.stop_joy_vibration(target)
