extends SceneTree

# Use --headless --max-fps 120 --script res://tests/audio/Preview.gd
# Real-time mixer capture, without --fixed-fps. Same telemetry for both cameras.
const Test := preload("res://tests/audio/TestVehicleAudio.gd")
const RATE := 60
const FRAMES := 396
const OUTPUT := "res://.godot/audio-sport/UNBOUND.wav"

var car := Test.Car.new()
var driver := Test.Sound.new()
var capture := AudioEffectCapture.new()
var audio := PackedVector2Array()

func _initialize() -> void:
	run.call_deferred()

func collect() -> void:
	var count := capture.get_frames_available()
	if count > 0: audio.append_array(capture.get_buffer(count))

func drive(frame: int) -> void:
	var speed: float
	car.drive = 1.0 if frame >= 27 and frame < 249 else 0.0
	car.gear = 2 if frame >= 147 and frame < 342 else 1
	car.shift_time = maxf(0.0, 0.16 - (frame - (342 if frame >= 342 else 147)) / float(RATE)) if frame >= 147 else 0.0
	if frame < 147:
		speed = 16.8 * clampf((frame - 27) / 120.0, 0.0, 1.0)
		var clutch := 900.0 + 2200.0 * smoothstep(27, 49, frame)
		car.rpm = maxf(clutch, speed * 390.0)
	elif frame < 342:
		speed = 16.8 + 6.4 * clampf((frame - 157) / 92.0, 0.0, 1.0) - 12.7 * maxf(0.0, (frame - 249) / 93.0)
		car.rpm = move_toward(car.rpm, speed * 250.0, 22000.0 / RATE)
	else:
		speed = 10.5 - (frame - 342) / 20.0
		car.rpm = move_toward(car.rpm, speed * 390.0, 22000.0 / RATE)
	car.linear_velocity = Vector3.FORWARD * speed
	var fade := 1.0 - smoothstep(FRAMES - 24, FRAMES - 3, frame)
	driver.set_levels(fade, fade, fade)

func run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var slot := AudioServer.get_bus_effect_count(0)
	AudioServer.add_bus_effect(0, capture)
	root.add_child(driver)
	for cabin in [false, true]:
		drive(0)
		driver.set_cabin(cabin)
		driver.bind_vehicle(car)
		driver.set_physics_process(false)
		print("Cabin ", cabin, " starts at sample ", audio.size())
		for frame in FRAMES:
			drive(frame)
			driver._physics_process(1.0 / RATE)
			await physics_frame
			collect()
		driver.bind_vehicle(null)
	await create_timer(0.1).timeout
	collect()
	AudioServer.remove_bus_effect(0, slot)
	driver.free()
	car.free()
	var pcm := PackedByteArray()
	pcm.resize(audio.size()*4)
	var peak := 0.0
	for i in audio.size():
		var pair := audio[i]
		peak = maxf(peak, maxf(absf(pair.x), absf(pair.y)))
		pcm.encode_s16(i*4, roundi(32767.0*pair.x))
		pcm.encode_s16(i*4+2, roundi(32767.0*pair.y))
	print("PCM frames ", audio.size(), ", peak ", linear_to_db(peak), " dBFS, dropped ", capture.get_discarded_frames())
	if peak >= 1.0 or peak < 0.02 or capture.get_discarded_frames() > 0:
		quit(1)
		return
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.stereo = true
	wav.mix_rate = int(AudioServer.get_mix_rate())
	wav.data = pcm
	quit(wav.save_to_wav(ProjectSettings.globalize_path(OUTPUT)))
