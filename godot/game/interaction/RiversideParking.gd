extends Node3D
## DrivingLab builds every model from the same chassis. Select the spec before
## _ready builds collision shapes, suspension and wheel rays.
const CHASSIS = preload("res://vehicles/unbound/core/Sport.tscn")
const ADAPTER = preload("res://game/interaction/VehicleAdapter.gd")
const VIEW = preload("res://vehicles/unbound/view/VehicleView.gd")

## Parking profiles only. Steering positions are from the respective GLB nodes,
## in vehicle-local metres. Neither shell has an articulated door or validated
## driver markers. No Sport seat, pose solver or player input is assigned here.
const PROFILES := {
	"Hatch": {
		"spec": preload("res://vehicles/unbound/core/Hatch.tres"),
		"bay": Vector3(5.5, 0.12, 16.2),
		"steering": Vector3(-0.382, 1.134, -0.123),
	},
	"Offroad": {
		"spec": preload("res://vehicles/unbound/core/Offroad.tres"),
		"bay": Vector3(9.5, 0.12, 16.2),
		"steering": Vector3(-0.477, 1.728, -0.360),
	},
}
var cars: Dictionary = {}
var _wetness := -1.0

func setup() -> void:
	for model: String in PROFILES:
		var body: RigidBody3D = CHASSIS.instantiate()
		body.name = model
		body.spec = PROFILES[model].spec
		ADAPTER.configure_body(body)
		body.transform = _bay(model)
		add_child(body)
		body.reset_vehicle(body.global_transform)
		var view := VIEW.new()
		view.name = "VehicleView"
		body.add_child(view)
		view.attach(body)
		var adapter := ADAPTER.new()
		adapter.name = "VehicleAdapter"
		body.add_child(adapter)
		adapter.bind(body, null, view)
		cars[model] = adapter

func _bay(model: String) -> Transform3D:
	return Transform3D(Basis.IDENTITY, PROFILES[model].bay)

func reset_cars() -> void:
	for model: String in cars:
		cars[model].reset_at(global_transform * _bay(model))

func set_wetness(value: float) -> void:
	if is_equal_approx(value, _wetness):
		return
	_wetness = value
	for adapter in cars.values():
		adapter.body.set_road_wetness(value)
		adapter.view.paint.set_shader_parameter("wetness", value)
