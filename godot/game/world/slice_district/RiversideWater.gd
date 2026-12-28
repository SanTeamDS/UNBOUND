extends "res://lab/weather/WaterMap.gd"
## Same R8 height field and bilinear wheel sampling as DrivingLab, limited
## to the four asphalt strips in district._city(). No additional colliders.

var surface := ShaderMaterial.new()

func _init() -> void:
	# The inherited constructor seeds the lab course. Replace it completely.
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

func depth_mm(point: Vector3, wet: float) -> float:
	# The sampler wraps at PERIOD. Never repeat outside the resident district
	# or apply standing water to elevated wheel supports.
	if absf(point.x) > 44.0 or absf(point.z) > 25.0 or absf(point.y) > 0.05:
		return 0.0
	return super.depth_mm(point, wet)

func apply_weather(asphalt: StandardMaterial3D, wet: float, rainfall: float) -> void:
	surface.set_shader_parameter("wet", wet)
	surface.set_shader_parameter("rainfall", rainfall)
	asphalt.next_pass = surface if wet > 0.0 else null
