extends Node
const LaunchFlags := preload("res://shared/LaunchFlags.gd")

# Mono PCM, 32 kHz. Loop boundaries are baked into the resources.
enum Voice { IDLE, MOTOR, REDLINE, INTAKE, EXHAUST, OVERRUN, ROAD, WIND, WATER, GRAVEL, SCRUB, DRIVE_HIT, BODY_HIT }
const LOOPS := [
	preload("res://vehicles/unbound/audio/idle.res"),
	preload("res://vehicles/unbound/audio/motor.res"),
	preload("res://vehicles/unbound/audio/redline.res"),
	preload("res://vehicles/unbound/audio/induction.res"),
	preload("res://vehicles/unbound/audio/exhaust.res"),
	preload("res://vehicles/unbound/audio/overrun.res"),
	preload("res://vehicles/unbound/audio/road.res"),
	preload("res://vehicles/unbound/audio/wind.res"),
	preload("res://vehicles/unbound/audio/water.res"),
	preload("res://vehicles/unbound/audio/gravel.res"),
	preload("res://vehicles/unbound/audio/scrub.res")]
const SHIFT := preload("res://vehicles/unbound/audio/shift.res")
const POP := preload("res://vehicles/unbound/audio/pop.res")
const BUMP := preload("res://vehicles/unbound/audio/bump.res")
const CRASH := preload("res://vehicles/unbound/audio/crash.res")

var _car: RigidBody3D
var _voices: Array[AudioStreamPlayer] = []
var _levels := Vector3.ONE
var _rpm := 900.0
var _load := 0.0
var _gear := 1
var _last_drive := 0.0
var _velocity := Vector3.ZERO
var _compression := PackedFloat32Array()
var _impact_wait := 0.0
var _shift_wait := 0.0
var _fade := 0.0
var _tire := 0.0
var _wet := 0.0
var _loose := 0.0
var _contact := 0.0
var _drive_gain := 0.0
var _body_gain := 0.0
var _cabin := false
var _inside := 0.0
var _bus := &""
var _filter: AudioEffectLowPassFilter
var _reflections: AudioEffectDelay
var _panner: AudioEffectPanner
var _listener_gain := 1.0
var _occlusion := 0.0
var _spatial := false
var _idle_time := 0.
var _pop_wait := 0.0
var _blip := 0.0
var _lift := 0.0

func set_cabin(active: bool) -> void:
	_cabin = active

func _open_bus() -> void:
	if _bus != &"": return
	_bus = StringName("Vehicle_%s" % get_instance_id())
	var index := AudioServer.bus_count
	AudioServer.add_bus()
	AudioServer.set_bus_name(index, _bus)
	AudioServer.set_bus_send(index, &"UF World" if LaunchFlags.audio_enabled() and AudioServer.get_bus_index(&"UF World")>0 else &"Master")
	_filter = AudioEffectLowPassFilter.new()
	_filter.resonance = 0.56
	_reflections = AudioEffectDelay.new()
	# Two short first reflections from opposite sides, no feedback tail.
	_reflections.tap1_delay_ms = 4.3
	_reflections.tap2_delay_ms = 8.7
	_reflections.tap1_pan = -0.75
	_reflections.tap2_pan = 0.75
	AudioServer.add_bus_effect(index, _filter)
	AudioServer.add_bus_effect(index, _reflections)
	for player in _voices: player.bus = _bus
	_mix_cabin(float(_cabin))

func _close_bus() -> void:
	if _bus == &"": return
	# Bus indices can change when another vehicle leaves the tree.
	var index := AudioServer.get_bus_index(_bus)
	if index > 0: AudioServer.remove_bus(index)
	_bus = &""
	_filter = null
	_reflections = null
	_panner = null
	_spatial = false
	_listener_gain = 1.
	_occlusion = 0.

func set_listener_mix(gain: float, pan: float, obstruction: float, dt: float) -> void:
	if _bus == &"": return
	if not _panner:
		_panner = AudioEffectPanner.new()
		AudioServer.add_bus_effect(AudioServer.get_bus_index(_bus), _panner)
		_spatial = true
	var response := 1. - exp(-dt * 11.)
	_listener_gain = lerpf(_listener_gain, gain, response)
	_panner.pan = lerpf(_panner.pan, pan, response)
	_occlusion = lerpf(_occlusion, obstruction, response)
	if _occlusion < .001: _occlusion = 0.
	_mix_cabin(_inside)

func _mix_cabin(amount: float) -> void:
	_inside = amount
	var index := AudioServer.get_bus_index(_bus)
	if index < 1: return
	var filtered := maxf(amount, _occlusion)
	_filter.cutoff_hz = 18500.0 * pow(0.078, filtered)
	_reflections.dry = 1.0 - 0.12 * amount
	_reflections.tap1_level_db = linear_to_db(maxf(0.001, 0.15 * amount))
	_reflections.tap2_level_db = linear_to_db(maxf(0.001, 0.095 * amount))
	AudioServer.set_bus_volume_db(index, -3.2 * amount + linear_to_db(maxf(.00001, _listener_gain)))
	if AudioServer.is_bus_effect_enabled(index, 0) != (filtered > 0.0):
		AudioServer.set_bus_effect_enabled(index, 0, filtered > 0.0)
	if AudioServer.is_bus_effect_enabled(index, 1) != (amount > 0.0):
		AudioServer.set_bus_effect_enabled(index, 1, amount > 0.0)

func _notification(what: int) -> void:
	# The pause menu releases the pedal while all players are suspended.
	if what == NOTIFICATION_UNPAUSED and is_instance_valid(_car):
		_last_drive = _car.drive
		_load = minf(_load, _last_drive)
		_lift = 0.0

func _enter_tree() -> void:
	# A detached node can be reattached without another _ready call.
	if not _voices.is_empty():
		for i in LOOPS.size():
			_voices[i].stream = LOOPS[i]
		reset_audio()

func _exit_tree() -> void:
	set_physics_process(false)
	for player in _voices:
		player.stop()
		player.stream = null
	_close_bus()

func _ready() -> void:
	for i in Voice.size():
		var player := AudioStreamPlayer.new()
		player.name = Voice.keys()[i]
		player.volume_linear = 0.0
		if i < LOOPS.size():
			player.stream = LOOPS[i]
		add_child(player)
		_voices.append(player)
	reset_audio()

func bind_vehicle(car: RigidBody3D) -> void:
	_car = car
	reset_audio()

func set_levels(engine: float, road: float, effects: float) -> void:
	_levels = Vector3(engine,road,effects).clamp(Vector3.ZERO,Vector3.ONE)
	if _voices.is_empty(): return
	# Muting must also silence a one-shot that is already playing.
	for i in _voices.size():
		var level := _levels.x if i <= Voice.OVERRUN or i == Voice.DRIVE_HIT else (
			_levels.y if i <= Voice.GRAVEL else _levels.z)
		if level == 0.0: _voices[i].stop()
	_voices[Voice.DRIVE_HIT].volume_linear = _drive_gain*_levels.x
	_voices[Voice.BODY_HIT].volume_linear = _body_gain*_levels.z

func reset_audio() -> void:
	for player in _voices:
		player.stop()
	_fade = 0.0
	_tire = 0.0
	_wet = 0.0
	_loose = 0.0
	_contact = 0.0
	_load = 0.0
	_blip = 0.0
	_lift = 0.0
	_pop_wait = 0.12
	_shift_wait = 0.12
	_impact_wait = 0.32
	_compression.clear()
	var bound := is_instance_valid(_car)
	set_physics_process(bound)
	if is_inside_tree() and not _voices.is_empty():
		if bound: _open_bus()
		else: _close_bus()
	if bound:
		_gear = _car.gear
		_rpm = _car.rpm
		_last_drive = _car.drive
		_velocity = _car.linear_velocity

func _loop(index: int, gain: float, pitch: float) -> void:
	var player := _voices[index]
	if gain < 0.0007:
		if player.playing: player.stop()
		return
	player.pitch_scale = clampf(pitch,0.42,2.1)
	player.volume_linear = gain
	if not player.playing: player.play()

func _hit(index: int, clip: AudioStreamWAV, gain: float, pitch: float) -> void:
	var player := _voices[index]
	if index == Voice.DRIVE_HIT:
		_drive_gain = gain
		gain *= _levels.x
	else:
		_body_gain = gain
		gain *= _levels.z
	if gain <= 0.0: return
	player.stream = clip
	player.volume_linear = gain
	player.pitch_scale = pitch
	player.play()

func _physics_process(dt: float) -> void:
	if not is_instance_valid(_car):
		bind_vehicle(null)
		return
	var velocity := _car.linear_velocity
	var speed := velocity.length()
	var delta_v := velocity-_velocity
	_velocity = velocity
	_fade = minf(1.0,_fade+dt*9.0)
	_shift_wait -= dt
	_pop_wait -= dt
	_impact_wait -= dt
	if _inside != float(_cabin):
		_mix_cabin(move_toward(_inside, float(_cabin), dt * 5.0))
	_engine(dt)
	_surface(dt,speed,delta_v)

func _engine(dt: float) -> void:
	var drive: float = _car.drive
	var gear: int = _car.gear
	var shifting: bool = _car.shift_time > 0.0
	var demand := drive
	if shifting or _car.service > 0.05 or _car.handbrake > 0.2:
		demand = 0.0
	elif _car.traction_control:
		demand *= 0.72
	_rpm = lerpf(_rpm,clampf(_car.rpm,750.0,7200.0),1.0-exp(-dt*29.0))
	var rev := smoothstep(900.0,6800.0,_rpm)
	_blip *= exp(-dt*12.0)
	_lift *= exp(-dt*4.8)
	if gear != _gear:
		if _shift_wait <= 0.0:
			var down := gear > 0 and gear < _gear
			_blip = 0.82 if down else 0.0
			_hit(Voice.DRIVE_HIT,SHIFT,0.052+0.046*rev+0.022*_load,0.85 if down else 1.04)
		_shift_wait = 0.14
		_lift = 0.0
	elif not shifting and _shift_wait <= 0.0 and _last_drive >= 0.25 and drive < 0.25:
		# Compare the pedal with the previous filtered load. A slow roll-off
		# or a torque cut from the transmission should not fire a backfire.
		_lift = smoothstep(0.18,0.72,_load-drive)*smoothstep(1700.0,4200.0,_rpm)
		if _lift > 0.45 and _pop_wait <= 0.0:
			_hit(Voice.DRIVE_HIT,POP,_lift*(0.07+0.05*rev),0.86+0.3*rev)
			_pop_wait = 0.38
	_gear = gear
	_last_drive = drive
	var rate := 48.0 if shifting else (23.0 if demand < _load else 13.0)
	_load = lerpf(_load,demand,1.0-exp(-dt*rate))
	var power := maxf(_load,_blip)
	var engine := _fade*_levels.x * smoothstep(0.0,750.0,_car.rpm)
	if "starter" in _car and _car.starter > 0.0:
		engine *= 0.85 + 0.15*sin(_car.starter*58.0)
		_rpm = maxf(450.0, _car.rpm)
	# Two adjacent bands at most. Their complementary gains sum to one.
	var mid := smoothstep(1570.0,2440.0,_rpm)
	var high := smoothstep(3750.0,5290.0,_rpm)
	var gain := engine*(0.099+0.018*rev+0.049*power)
	var idle_pitch := _rpm / 1200.
	if _spatial:
		_idle_time = fposmod(_idle_time + dt, TAU * 10.)
		var idle := (1.-smoothstep(960.,2100.,_rpm)) * (1.-power)
		var flutter := .007*sin(_idle_time*3.1) + .004*sin(_idle_time*8.7)
		idle_pitch *= 1. + idle*flutter
		gain *= 1. - .68*idle
	_loop(Voice.IDLE,gain*(1.0-mid),idle_pitch)
	_loop(Voice.MOTOR,gain*(mid-high),_rpm/3600.0)
	_loop(Voice.REDLINE,gain*high,_rpm/6000.0)
	var bank := engine*smoothstep(1440.0,2200.0,_rpm)
	var coast := (1.0-power)*(0.054+0.023*rev+0.043*_lift)
	_loop(Voice.EXHAUST,bank*power*(0.104+0.025*rev),_rpm/3360.0)
	_loop(Voice.OVERRUN,bank*coast,_rpm/3360.0)
	_loop(Voice.INTAKE,engine*0.038*power*power,0.55+0.87*rev)

func _surface(dt: float, speed: float, delta_v: Vector3) -> void:
	var wheels: Array = _car.wheels
	var initialize := _compression.size()!=wheels.size()
	if initialize: _compression.resize(wheels.size())
	var count := 0
	var wet := 0
	var loose := 0
	var scrub := 0.0
	var bump := 0.0
	for i in wheels.size():
		var w: RefCounted = wheels[i]
		var stroke: float = w.compression
		var change := stroke-_compression[i]
		_compression[i] = stroke
		if not w.grounded or w.load_n < 100.0: continue
		count += 1
		if not initialize and w.load_n > 5200.0:
			bump = maxf(bump,change/dt)
		var friction := 1.0
		match w.surface:
			"wet":
				wet += 1
				friction = 0.52
			"gravel","grass":
				loose += 1
				friction = 0.18
			"ice": friction = 0.08
		var slip := absf(w.slip)*maxf(2.5,absf(w.longitudinal))
		var slide := smoothstep(0.08,0.30,absf(w.slip_angle))*smoothstep(0.7,4.0,absf(w.lateral))
		var spin := smoothstep(0.1,0.38,absf(w.slip))*smoothstep(0.8,4.3,slip)
		scrub = maxf(scrub,maxf(slide,spin)*friction*minf(1.0,w.load_n/2100.0))
	var smooth := 1.0-exp(-dt*12.0)
	var total := float(maxi(1,wheels.size()))
	_contact = lerpf(_contact,count/total,smooth)
	_wet = lerpf(_wet,wet/total,smooth)
	_loose = lerpf(_loose,loose/total,smooth)
	_tire = lerpf(_tire,scrub,smooth)
	var rolling := _fade*_levels.y*smoothstep(0.6,10.0,speed)*(1.0-0.18*_inside)
	var fast := smoothstep(0.0,62.0,speed)
	_loop(Voice.ROAD,rolling*_contact*(0.036+0.042*fast),0.66+0.73*fast)
	_loop(Voice.WIND,_fade*_levels.y*0.05*smoothstep(6.0,62.0,speed)*(1.0-0.48*_inside),0.76+0.48*fast)
	_loop(Voice.WATER,rolling*_wet*0.07,0.78+0.42*fast)
	_loop(Voice.GRAVEL,rolling*_loose*0.07,0.71+0.67*fast)
	_loop(Voice.SCRUB,_fade*_levels.z*_tire*0.113,0.75+0.32*_tire+0.15*fast)
	if _impact_wait > 0: return
	# Chassis impulse is inferred without enabling continuous contact reporting.
	var impulse := delta_v.slide(Vector3.UP).length()
	if impulse > 1.45 or absf(delta_v.y)>4.8:
		var force := smoothstep(1.45,12.0,maxf(impulse,absf(delta_v.y)))
		_hit(Voice.BODY_HIT,CRASH,0.10+force*0.105,1.12-force*0.34)
		_impact_wait = 0.36
	elif bump > 0.78:
		var force := smoothstep(0.78,4.6,bump)
		_hit(Voice.BODY_HIT,BUMP,0.055+force*0.10,1.18-force*0.32)
		_impact_wait = 0.18
