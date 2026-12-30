extends "res://lab/weather/WaterMap.gd"
## Same R8 height field and bilinear wheel sampling as DrivingLab, limited
## to the four asphalt strips in district._city(). No additional colliders.

var surface := ShaderMaterial.new()
# Standalone previews keep their instantaneous weather presets. World advances
# the same pool level for both tire sampling and rendering.
var gradual := false
var _receivers: Array[ShaderMaterial] = []
var level := 0.0:
	set(value):
		if level == value: return
		level = value
		surface.set_shader_parameter("wet", level)
		for material in _receivers:
			material.set_shader_parameter("pool_level", level)

var _last_wet := 0.0
var _remaining := 0.0
var _clock := 0.0
var _wakes := PackedVector4Array()
var _travel := PackedVector2Array()
var _next := 0
var _interval := 0.0

func bind_road(asphalt: ShaderMaterial, marking: ShaderMaterial) -> void:
	_receivers.assign([asphalt, marking])
	for material in _receivers:
		material.set_shader_parameter("basins", texture)
		material.set_shader_parameter("period", PERIOD)
		material.set_shader_parameter("pool_level", level)

func advance(dt: float, wet: float, rain: float, car: RigidBody3D, effects: bool) -> void:
	if not gradual or wet <= 0.0:
		return
	if rain > 0.0:
		level = move_toward(level, wet, dt * rain / 9.0)
	else:
		level = minf(level, wet)
	if not effects or not is_instance_valid(car) or (car.sleeping and _remaining == 0.0):
		_clear_wakes()
		return
	_clock += dt
	_interval -= dt
	if _interval <= 0.0 and "wheels" in car:
		_interval = maxf(0.0, _interval + 0.10)
		var emitted := false
		for wheel in car.wheels:
			if not wheel.grounded or wheel.load_n < 100.0 or wheel.depth_mm < 0.4:
				continue
			var speed: float = wheel.velocity.slide(wheel.normal).length()
			if speed < 1.0:
				continue
			var pos: Vector3 = wheel.contact_point
			var force := smoothstep(0.0,6.0,wheel.depth_mm) * smoothstep(0.5,8.0,speed)
			_wakes[_next] = Vector4(pos.x,pos.z,_clock,force)
			var axis := Vector2(wheel.velocity.x,wheel.velocity.z).normalized()
			_travel[_next] = axis * minf(speed*0.10,1.8)
			_next = (_next+1)%_wakes.size()
			emitted = true
		if emitted:
			# Bound the shader's 1.8 m per-contact test. Keep older impulses
			# until overwritten so a fading wake can never leave this box.
			var low := Vector2(INF,INF)
			var high := -low
			for impulse in _wakes:
				if impulse.w > 0.0:
					var center := Vector2(impulse.x,impulse.y)
					low = low.min(center)
					high = high.max(center)
			surface.set_shader_parameter("wake_bounds",Vector4(low.x-1.81,low.y-1.81,high.x+1.81,high.y+1.81))
			surface.set_shader_parameter("wakes",_wakes)
			surface.set_shader_parameter("travel",_travel)
			surface.set_shader_parameter("wake_active",true)
			_remaining = 0.72
	if _remaining > 0.0:
		surface.set_shader_parameter("wake_clock",_clock)
		if _remaining <= dt:
			_clear_wakes()
		else:
			_remaining -= dt

func _clear_wakes() -> void:
	if _remaining > 0.0:
		_remaining = 0.0
		_wakes.fill(Vector4.ZERO)
		surface.set_shader_parameter("wake_active",false)
		_clock = 0.0
		_interval = 0.0

func _init() -> void:
	# The inherited constructor seeds the lab course. Replace it completely.
	_wakes.resize(12)
	_travel.resize(12)
	pixels.resize(SIZE * SIZE)
	pixels.fill(0)
	# Quay Street, including a one-sided entry ahead of the parked Sport.
	_basin(Vector2(12, 11.25), Vector2(4.6, 1.4), 1.0)
	_basin(Vector2(9, 16.8), Vector2(2.5, 1.1), 0.72)
	_basin(Vector2(-12, 13.5), Vector2(5.2, 2.4), 0.95)
	_basin(Vector2(-19, 17.4), Vector2(2.7, 0.95), 0.8)
	# Goods lane and both side streets.
	_basin(Vector2(8, -20.3), Vector2(6.5, 2.7), 1.0)
	_basin(Vector2(-13, -22.6), Vector2(3.4, 1.3), 0.84)
	_basin(Vector2(24.2, -4), Vector2(1.9, 5.4), 0.98)
	_basin(Vector2(20.3, 5), Vector2(1.2, 2.1), 0.73)
	_basin(Vector2(-23.5, 2), Vector2(2.6, 5.0), 0.94)
	_basin(Vector2(-26, -11), Vector2(1.1, 3.2), 0.87)
	texture = ImageTexture.create_from_image(Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_R8, pixels))
	surface.shader = preload("RiversideWater.gdshader")
	surface.set_shader_parameter("basins", texture)
	surface.set_shader_parameter("period", PERIOD)
	surface.set_shader_parameter("wet", level)

func depth_mm(point: Vector3, wet: float) -> float:
	# The sampler wraps at PERIOD. Never repeat outside the resident district
	# or apply standing water to elevated wheel supports.
	if absf(point.x) > 44.0 or absf(point.z) > 25.0 or absf(point.y) > 0.05:
		return 0.0
	return super.depth_mm(point, minf(level,wet) if gradual else wet)

func apply_weather(asphalt: StandardMaterial3D, wet: float, rainfall: float, effects := true) -> void:
	if not effects:
		_clear_wakes()
	if not gradual:
		level = wet
	elif wet <= 0.0:
		level = 0.0
		_clear_wakes()
	elif _last_wet == 0.0 and rainfall == 0.0:
		# Explicit selection of the post-rain preset on a dry map.
		level = wet
	elif rainfall == 0.0 and _last_wet > wet:
		# Evaporate partially filled pools too, without refilling on preset changes.
		level *= wet / _last_wet
	else:
		level = minf(wet, level)
	_last_wet = wet
	surface.set_shader_parameter("rainfall", rainfall if effects else 0.0)
	asphalt.next_pass = surface if wet > 0.0 else null
