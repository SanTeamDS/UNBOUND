extends SceneTree

const Sound := preload("res://vehicles/unbound/audio/VehicleAudio.gd")

class Tire:
	var grounded := true
	var load_n := 3600.0
	var compression := 0.0
	var slip := 0.0
	var slip_angle := 0.0
	var lateral := 0.0
	var longitudinal := 22.0
	var surface := "dry"

class Car extends RigidBody3D:
	var gear := 1
	var drive := 0.0
	var rpm := 900.0
	var handbrake := 0.0
	var service := 0.0
	var shift_time := 0.0
	var traction_control := false
	var wheels := [Tire.new(),Tire.new(),Tire.new(),Tire.new()]

var driver := Sound.new()
var car := Car.new()
var max_gain := 0.0
var peak_voices := 0
var ticks := 0

func _initialize() -> void:
	run.call_deferred()

func advance(steps: int) -> void:
	for i in steps:
		ticks += 1
		driver._physics_process(1.0/60)
		var total := 0.0
		var active := 0
		for p in driver._voices:
			if p.playing:
				total += p.volume_linear
				active += 1
		max_gain = maxf(total,max_gain)
		peak_voices = maxi(active,peak_voices)
		assert(total < 1.0)

func mixer_wait(ms: int) -> void:
	# The dummy mixer uses wall time even with --fixed-fps.
	var until := Time.get_ticks_msec()+ms
	while Time.get_ticks_msec() < until:
		OS.delay_msec(8)
		await process_frame

func peak(capture: AudioEffectCapture) -> float:
	var samples := capture.get_buffer(capture.get_frames_available())
	assert(samples.size() > 0)
	var value := 0.0
	for pair in samples:
		value = maxf(value, maxf(absf(pair.x), absf(pair.y)))
	return value

func test_pause_and_peaks() -> void:
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 1.0
	var index := AudioServer.get_bus_effect_count(0)
	AudioServer.add_bus_effect(0, capture)
	driver.set_physics_process(false)
	driver.set_levels(1,1,1)
	car.rpm = 6800
	car.drive = 1.0
	car.linear_velocity = Vector3.FORWARD*82
	for tire in car.wheels:
		tire.grounded = true
		tire.surface = "wet"
	advance(60)
	car.linear_velocity = Vector3.FORWARD*65
	car.gear += 1
	advance(1)
	await mixer_wait(240)
	var outside := peak(capture)
	assert(outside > 0.05 and outside < 1.0)
	driver.set_cabin(true)
	advance(5)
	assert(driver._inside > 0 and driver._inside < 1)
	advance(18)
	assert(driver._inside == 1)
	await mixer_wait(150)
	capture.clear_buffer()
	await mixer_wait(170)
	var inside := peak(capture)
	assert(inside > 0.01 and inside < outside)
	car.drive = 0.0
	paused = true
	assert(driver._voices[Sound.Voice.REDLINE].stream_paused)
	await mixer_wait(120)
	capture.clear_buffer()
	await mixer_wait(120)
	var silent := peak(capture)
	assert(silent < 0.00001)
	paused = false
	advance(2)
	assert(not driver._voices[Sound.Voice.REDLINE].stream_paused)
	assert(driver._voices[Sound.Voice.DRIVE_HIT].stream != Sound.POP)
	await mixer_wait(160)
	assert(peak(capture) > 0.01 and capture.get_discarded_frames() == 0)
	AudioServer.remove_bus_effect(0, index)
	print("Master peaks, outside + impact ", outside, ", cabin ", inside, ", pause ", silent)

func run() -> void:
	var buses := AudioServer.bus_count
	var master_effects := AudioServer.get_bus_effect_count(0)
	driver.bind_vehicle(car)
	root.add_child(driver)
	var bytes := 0
	for clip in Sound.LOOPS + [Sound.SHIFT, Sound.POP, Sound.BUMP, Sound.CRASH]:
		assert(not clip.stereo and clip.mix_rate == 32000 and clip.format == AudioStreamWAV.FORMAT_16_BITS)
		bytes += clip.data.size()
		if clip in Sound.LOOPS:
			assert(clip.loop_mode==AudioStreamWAV.LOOP_FORWARD and clip.loop_end==clip.data.size()/2)
		else:
			assert(clip.loop_mode==AudioStreamWAV.LOOP_DISABLED)
	advance(40)
	assert(peak_voices==1)
	root.remove_child(driver)
	assert(AudioServer.bus_count == buses)
	for p in driver._voices: assert(not p.playing and p.stream == null)
	root.add_child(driver)
	assert(AudioServer.bus_count == buses + 1)
	advance(40)
	assert(driver._voices.size()==Sound.Voice.size() and driver._voices[Sound.Voice.IDLE].playing)
	car.drive = 1.0
	car.linear_velocity = Vector3.FORWARD*23
	car.rpm = 6300.0
	advance(40)
	var voices := driver._voices
	assert(voices[Sound.Voice.REDLINE].playing and not voices[Sound.Voice.IDLE].playing)
	assert(voices[Sound.Voice.EXHAUST].playing and not voices[Sound.Voice.OVERRUN].playing)
	car.gear = 2
	car.shift_time = 0.16
	advance(9)
	assert(driver._load < 0.01 and voices[Sound.Voice.OVERRUN].playing)
	car.shift_time = 0.0
	advance(18)
	assert(voices[Sound.Voice.DRIVE_HIT].stream==Sound.SHIFT)
	car.drive = 0.0
	advance(2)
	assert(voices[Sound.Voice.DRIVE_HIT].stream==Sound.POP)
	assert(voices[Sound.Voice.OVERRUN].playing)
	advance(24)
	car.gear = 1
	advance(1)
	assert(voices[Sound.Voice.DRIVE_HIT].stream == Sound.SHIFT and driver._blip > 0.5)
	car.drive = 1.0
	advance(30)
	for i in 30:
		car.drive -= 1.0/30
		advance(1)
	assert(voices[Sound.Voice.DRIVE_HIT].stream == Sound.SHIFT)
	for tire in car.wheels:
		tire.slip = -0.84
		tire.surface = "wet"
		tire.compression = 0.06
		tire.load_n = 9000.0
	advance(30)
	assert(voices[Sound.Voice.BODY_HIT].stream==Sound.BUMP)
	assert(voices[Sound.Voice.WATER].playing and voices[Sound.Voice.SCRUB].playing)
	for tire in car.wheels: tire.surface = "gravel"
	car.linear_velocity = Vector3.FORWARD*11
	advance(40)
	assert(voices[Sound.Voice.BODY_HIT].stream==Sound.CRASH)
	assert(voices[Sound.Voice.GRAVEL].playing and not voices[Sound.Voice.WATER].playing)
	for tire in car.wheels: tire.grounded = false
	advance(40)
	assert(not voices[Sound.Voice.ROAD].playing and not voices[Sound.Voice.SCRUB].playing)
	driver.set_levels(0,0,0)
	advance(10)
	for p in voices: assert(not p.playing)
	driver.set_levels(2,-1,0.5)
	assert(driver._levels==Vector3(1,0,0.5))
	driver.reset_audio()
	car.linear_velocity = Vector3.ZERO
	advance(6)
	assert(not voices[Sound.Voice.BODY_HIT].playing)
	await test_pause_and_peaks()
	driver.bind_vehicle(null)
	assert(AudioServer.bus_count == buses)
	assert(not driver.is_physics_processing())
	for p in voices: assert(not p.playing)
	for i in 8:
		driver.set_cabin(i%2==0)
		driver.bind_vehicle(car)
		advance(2)
		assert(AudioServer.bus_count == buses+1 and driver.get_child_count() == Sound.Voice.size())
		driver.bind_vehicle(null)
	driver.bind_vehicle(car)
	car.free()
	advance(1)
	assert(not driver.is_physics_processing())
	driver.free()
	assert(AudioServer.bus_count == buses and AudioServer.get_bus_effect_count(0) == master_effects)
	await mixer_wait(350)
	print("VehicleAudio PASS, ticks ",ticks,", max gain sum ",max_gain,", max voices ",peak_voices,", PCM bytes ",bytes)
	quit()
