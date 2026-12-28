extends "res://lab/DrivingLab.gd"
## Standalone driving preview. No pedestrian or seat dependencies.
const Adapter := preload("res://game/interaction/VehicleAdapter.gd")
var city := preload("res://game/world/native_test_world.gd").new()
var in_city := true

func _ready() -> void:
	add_child(city)
	$Floor.hide()
	$Floor.collision_layer = 0
	super()
	city.setup(car)
	city.set_stream_focus(car)
	_sync_surface()

func _vehicle_spawn() -> Transform3D:
	if not car.is_inside_tree():
		Adapter.configure_body(car)
	return city.get_vehicle_spawn() if in_city else SPAWN

func _sync_surface() -> void:
	if not is_instance_valid(city.district):
		return
	city.set_weather_state(night_active, RAIN_RATE[menu.state.weather], road_water, menu.state.weather_fx)
	if in_city:
		car.water_map = city.district.water_map

func apply_weather() -> void:
	super()
	_sync_surface()

func _dry_road(dt: float) -> void:
	var before := road_water
	super(dt)
	if before != road_water:
		_sync_surface()

func toggle_course() -> void:
	# Keep city colliders separate from the laboratory course.
	if in_city:
		remove_child(city)
		$Floor.show()
		$Floor.collision_layer = 1
		car.water_map = $WetRoad.basins
	else:
		$Floor.hide()
		$Floor.collision_layer = 0
		add_child(city)
	in_city = not in_city
	car.road_mask = Adapter.SUPPORT_LAYER if in_city else 1
	for wheel in car.wheels:
		wheel.ray.collision_mask = car.road_mask
	super()

func _exit_tree() -> void:
	super()
	if not city.get_parent():
		city.free()
