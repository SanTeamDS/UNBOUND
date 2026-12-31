extends Node3D
## DrivingLab builds every model from the same chassis. Select the spec before
## _ready builds collision shapes, suspension and wheel rays.
const CHASSIS = preload("res://vehicles/unbound/core/Sport.tscn")
const ADAPTER = preload("res://game/interaction/VehicleAdapter.gd")
const VIEW = preload("res://vehicles/unbound/view/VehicleView.gd")

## Every model is represented exactly once; non-primary cars retain their body.
const PROFILES := {
	"Sport": {"spec": preload("res://vehicles/unbound/core/VehicleSpec.tres"), "bay": Vector3(1.5, 0.12, 16.2)},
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

func setup(primary: String = "Sport") -> void:
	for model: String in PROFILES:
		if model == primary: continue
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
		adapter.bind(body, profile_for(body), view)
		cars[model] = adapter

func update_presentation(adapter:Node3D, active:bool)->void:
	var shell:=adapter.body.get_node_or_null("VisualBody/Shell") as MeshInstance3D
	if shell==null:return
	var mobile:=RenderingServer.get_current_rendering_method()!="forward_plus"
	shell.lod_bias=(.32 if mobile else 3.) if active else (.24 if mobile else 1.)
	var proxy:=shell.get_node_or_null("ShellShadow") as MeshInstance3D
	if not active and proxy==null:
		_use_shadow_lod(shell,mobile)
		proxy=shell.get_node_or_null("ShellShadow") as MeshInstance3D
	if proxy:
		proxy.visible=not active
		shell.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON if active else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for hub in adapter.view.hubs:
		for part in hub.get_children():
			if part is MeshInstance3D and part.name.begins_with("Rim"):
				part.lod_bias=(.42 if mobile else 2.) if active else (.30 if mobile else .85)

func _use_shadow_lod(shell: MeshInstance3D, mobile: bool) -> void:
	# Cascade passes need the silhouette, not full panel tessellation.
	# Share the mesh and surface overrides so windows stay transparent.
	var caster := MeshInstance3D.new()
	caster.name = "ShellShadow"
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

static func profile_for(body:RigidBody3D)->RefCounted:
	if body.spec.hatch or body.spec.offroad:
		return preload("res://game/interaction/StaticCabinProfile.gd").new()
	var profile=preload("res://game/interaction/SportFadeProfile.gd").new()
	profile.allow_unvalidated=true
	return profile

func reset_cars(active:Node3D=null) -> void:
	for model: String in cars:
		if cars[model]!=active and cars[model].body.is_inside_tree():
			cars[model].reset_at(global_transform * _bay(model))


func set_wetness(value: float) -> void:
	if is_equal_approx(value, _wetness):
		return
	_wetness = value
	for adapter in cars.values():
		adapter.body.set_road_wetness(value)
		adapter.view.paint.set_shader_parameter("wetness", value)
