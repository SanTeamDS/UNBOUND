extends Node3D
## A cloud lights up once, then its sound arrives after the propagation delay.
## No timers or tweens survive a weather change or run while the game is paused.
var _rng := RandomNumberGenerator.new()
var _light := OmniLight3D.new()
var _thunder := AudioStreamPlayer.new()
var _strength := 0.0
var _visual := false
var _next := 0.0
var _age := -1.0
var _delay := -1.0
var _direction := Vector3.ZERO
var _power := 0.0
var _variant := 0

func _ready() -> void:
	_rng.randomize()
	_light.hide()
	_light.light_color = Color("c4d9ff")
	_light.omni_range = 165.0
	_light.omni_attenuation = .45
	_light.light_volumetric_fog_energy = .42
	_light.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_light)
	add_child(_thunder)

func configure(strength: float, detail: int) -> void:
	if _strength <= .01: _next = _rng.randf_range(2.4,4.6)
	_strength = strength
	_visual = detail > 0
	if strength <= .01:
		_delay = -1.0
		_thunder.stop()
	if strength <= .01 or not _visual:
		_end_flash()

func _end_flash() -> void:
	if _age < 0: return
	_age = -1.0
	_light.hide()
	RenderingServer.global_shader_parameter_set(&"weather_flash",Vector4.ZERO)

func advance(dt: float, cam: Camera3D, cabin: bool) -> void:
	if dt <= 0.0 or _strength <= .01 or not cam: return
	if _strength > .45: _next -= dt
	if _next <= 0.0:
		_next = _rng.randf_range(12.0,24.0)
		var distance := _rng.randf_range(530,1650)
		_delay = distance / 343.0
		_power = _strength * lerpf(1,.52,inverse_lerp(530,1650,distance))
		var azimuth := _rng.randf_range(-PI,PI)
		_direction = Vector3(cos(azimuth),_rng.randf_range(.33,.86),sin(azimuth)).normalized()
		if _visual:
			_age = 0.0
			_light.global_position = cam.global_position + _direction*76.0
			_light.show()
	if _age >= 0.0:
		_age += dt
		if _age >= .75:
			_end_flash()
		else:
			var pulse := _power*smoothstep(0,.085,_age)*exp(-5.3*maxf(0,_age-.085))
			_light.light_energy = pulse*2.7
			RenderingServer.global_shader_parameter_set(&"weather_flash",
					Vector4(_direction.x,_direction.y,_direction.z,pulse))
	if _delay > 0.0:
		_delay -= dt
		if _delay <= 0.0 and DisplayServer.get_name() != "headless":
			_variant = 1-_variant
			_thunder.stream = [preload("thunder_far.ogg"),preload("thunder_roll.ogg")][_variant]
			_thunder.pitch_scale = _rng.randf_range(.87,1.08)
			if AudioServer.get_bus_index(&"UF Ambience") >= 0:
				_thunder.bus = &"UF Ambience"
			_thunder.play()
	if _thunder.playing:
		_thunder.volume_linear = _power*(.35 if cabin else .62)
