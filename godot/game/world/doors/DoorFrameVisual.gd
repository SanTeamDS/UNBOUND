extends Node3D
## Static frame visual only. Parent frame colliders use the exact same envelope.
const MESHES := preload("res://game/world/doors/DoorVisualMesh.gd")
@export var opening_width: float = 0.96
@export var opening_height: float = 2.10
@export var jamb_width: float = 0.095
@export var depth: float = 0.16
@export_enum("Wood", "Glass") var style: int = 0
@export_range(1, 2) var hinge_count: int = 1

func _ready() -> void:
	var shell := MeshInstance3D.new()
	shell.name = "FrameMesh"
	shell.mesh = MESHES.frame(opening_width, opening_height, jamb_width, depth, style, hinge_count)
	add_child(shell)
