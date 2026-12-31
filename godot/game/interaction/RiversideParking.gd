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
var _settled: Dictionary[String, int] = {}

# The suspension applies forces every tick, preventing automatic sleep.
# Only rest on the permanent, level parking slab after a full quiet second.
# Keep the dynamic collider in Jolt so any contact impulse can wake it.
func _physics_process(_dt: float) -> void:
	for model: String in cars:
		var adapter = cars[model]
		var body: RigidBody3D = adapter.body
		if adapter.is_occupied():
			if body.sleeping: body.sleeping = false
			_settled[model] = 0
			continue
		if body.sleeping:
			continue
		if not _at_rest(body, PROFILES[model].bay):
			_settled[model] = 0
			continue
		var ticks: int = _settled.get(model, 0) + 1
		_settled[model] = ticks
		if ticks >= 60:
			_settled[model] = 0
			body.sleeping = true

func _at_rest(body: RigidBody3D, bay: Vector3) -> bool:
	if body.position.distance_squared_to(bay) > 0.09 or body.global_basis.y.y < 0.999:
		return false
	if body.linear_velocity.length_squared() > 0.000001 or body.angular_velocity.length_squared() > 0.000001:
		return false
	if body.wheels.size() != 4:
		return false
	for wheel in body.wheels:
		if not wheel.grounded or wheel.normal.y < 0.999 or wheel.load_n <= 0.0:
			return false
	return true

func setup() -> void:
	for model: String in PROFILES:
		var body: RigidBody3D = CHASSIS.instantiate()
		body.name = model
		body.can_sleep = true
		body.spec = PROFILES[model].spec
		ADAPTER.configure_body(body)
		body.transform = _bay(model)
		add_child(body)
		body.reset_vehicle(body.global_transform)
		var view := VIEW.new()
		view.name = "VehicleView"
		body.add_child(view)
		view.attach(body)
		# Secondary vehicles use the imported screen-space LODs. Keep the
		# player's chase camera, cabin and all collision meshes untouched.
		var shell := body.get_node("VisualBody/Shell") as MeshInstance3D
		var mobile := RenderingServer.get_current_rendering_method() == "mobile"
		shell.lod_bias = 0.24 if mobile else 1.0
		_use_shadow_lod(shell, mobile)
		for hub in view.hubs:
			for part in hub.get_children():
				if part is MeshInstance3D and part.name.begins_with("Rim"):
					part.lod_bias = 0.30 if mobile else 0.85
		var adapter := ADAPTER.new()
		adapter.name = "VehicleAdapter"
		body.add_child(adapter)
		adapter.bind(body, null, view)
		cars[model] = adapter

func _use_shadow_lod(shell: MeshInstance3D, mobile: bool) -> void:
	# Keep the live glass material, including its fractional shadow pass.
	var caster := MeshInstance3D.new()
	caster.name = "ShellShadow"
	if shell.mesh.has_meta("parking_depth") and shell.mesh.has_meta("parking_sources"):
		caster.mesh = shell.mesh.get_meta("parking_depth")
		var sources: PackedInt32Array = shell.mesh.get_meta("parking_sources")
		for i in sources.size():
			if sources[i] >= 0:
				caster.set_surface_override_material(i,shell.get_active_material(sources[i]))
	else:
		caster.mesh = shell.mesh
		for i in shell.mesh.get_surface_count():
			caster.set_surface_override_material(i, shell.get_surface_override_material(i))
	caster.lod_bias = 0.08 if mobile else 0.15
	caster.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	caster.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shell.add_child(caster)

func _bay(model: String) -> Transform3D:
	return Transform3D(Basis.IDENTITY, PROFILES[model].bay)

func reset_cars() -> void:
	_settled.clear()
	for model: String in cars:
		cars[model].body.sleeping = false
		cars[model].reset_at(global_transform * _bay(model))

func set_wetness(value: float) -> void:
	if is_equal_approx(value, _wetness):
		return
	_wetness = value
	for adapter in cars.values():
		adapter.body.set_road_wetness(value)
		adapter.view.paint.set_shader_parameter("wetness", value)
