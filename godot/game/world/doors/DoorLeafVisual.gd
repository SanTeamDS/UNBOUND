extends Node3D
## Visual leaf only. Local origin is the physical hinge; local +X goes to latch.
## All opaque parts draw through one instance; glazing is a separate alpha pane.
const MESHES := preload("res://game/world/doors/DoorVisualMesh.gd")
@export_range(0.60, 1.25, 0.001) var width: float = 0.90
@export_range(1.70, 2.70, 0.001) var height: float = 2.04
@export_range(0.035, 0.080, 0.001) var thickness: float = 0.048
@export_enum("Wood", "Glass") var style: int = 0

func _ready() -> void:
	var shell := MeshInstance3D.new()
	shell.name = "LeafMesh"
	shell.mesh = MESHES.leaf(width, height, thickness, style)
	add_child(shell)
	if style == MESHES.GLASS:
		var glass := MeshInstance3D.new()
		glass.name = "Glazing"
		glass.mesh = MESHES.glazing(width, height, thickness)
		glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(glass)
