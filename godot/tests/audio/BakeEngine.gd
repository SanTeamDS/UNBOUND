extends SceneTree

# Offline synthesis. Run with --headless --script res://tests/audio/BakeEngine.gd
# The game only plays the resulting mono PCM clips.
const RATE := 32000
const DIR := "res://vehicles/unbound/audio/"
var rng := RandomNumberGenerator.new()

func _initialize() -> void:
	rng.seed = 73421
	_bank("exhaust", false)
	_bank("overrun", true)
	quit()

func _write(clip: String, samples: PackedFloat32Array, loop: bool) -> void:
	var sound := AudioStreamWAV.new()
	sound.format = AudioStreamWAV.FORMAT_16_BITS
	sound.mix_rate = RATE
	if loop:
		sound.loop_mode = AudioStreamWAV.LOOP_FORWARD
		sound.loop_end = samples.size()
	var peak := 0.001
	var mean := 0.0
	for v in samples: mean += v
	mean = mean / samples.size() if loop else 0.0
	for v in samples: peak = maxf(peak, absf(v - mean))
	var pcm := PackedByteArray()
	pcm.resize(samples.size() * 2)
	for i in samples.size():
		pcm.encode_s16(i * 2, roundi((samples[i] - mean) * 29500.0 / peak))
	sound.data = pcm
	if ResourceSaver.save(sound, DIR + clip + ".res") != OK:
		push_error("Cannot save " + clip)
		quit(1)

func _bank(clip: String, coast: bool) -> void:
	# 52 complete four-stroke cycles at 3,360 rpm. Uneven firing intervals
	# in one bank (90/180/270/180 crank degrees) give it a lower growl.
	var samples := PackedFloat32Array()
	samples.resize(roundi(RATE * 52.0 / 28.0))
	var noise := PackedFloat32Array()
	noise.resize(samples.size())
	# Periodic coloured noise keeps the loop seam deterministic. It is
	# synthesized from inharmonic partials and contains no recorded material.
	for i in samples.size():
		var phase := TAU * i / float(samples.size() - 1)
		noise[i] = 0.51*sin(37*phase+0.4) + 0.31*sin(83*phase+1.9) + 0.18*sin(191*phase+4.1)
	var slow := 0.0
	var fast := 0.0
	var air := 0.0
	for j in range(-1024, samples.size()):
		var i := posmod(j, samples.size())
		var u := TAU * i / float(samples.size() - 1)
		var cycle := 52.0 * u + 0.031*sin(7*u) + 0.013*sin(23*u) + 0.006*sin(61*u)
		var pulse := fposmod(cycle * 8.0, TAU) / TAU
		var strength := 1.0 + 0.20*sin(11*u) + 0.09*sin(32*u)
		slow += 0.048 * (noise[i] - slow)
		fast += (0.13 if coast else 0.25) * (noise[i] - fast)
		air += 0.63 * (noise[i] - air)
		var gas := (fast - slow) + 0.13 * (air - fast)
		var bass := 0.36*sin(3*cycle) + 0.21*sin(5*cycle + 0.6) + 0.15*sin(2*cycle + 1.2)
		var rasp := 0.21*sin(11*cycle + 0.4) + 0.16*sin(13*cycle) + 0.12*sin(19*cycle + 2.1)
		var pressure := 0.24 + exp(-4.0*pulse)
		if coast:
			var flutter := 0.5 + 0.24*sin(9*u) + 0.17*sin(17*u) + 0.09*sin(37*u)
			samples[i] = tanh((bass + 0.17*rasp + 3.8*gas*pressure)*flutter + 0.35*slow)
		else:
			samples[i] = tanh((bass + rasp + 1.85*gas*pressure)*strength)
	_write(clip, samples, true)
