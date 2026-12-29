extends Node3D
## World-only visual. The native mesh remains the contact solver's reference.
const MODEL = preload("res://native_assets/denim/Denim.glb")
const SCATTERING = preload("res://game/services/SkinScattering.gd")
var retarget := preload("res://game/player/denim_retarget.gd").new()
var skeleton: Skeleton3D

func attach(rig: Node3D) -> void:
	name = "DenimDisplay"
	# Inherit the authored facing, terrain correction and ledge displacement once.
	rig.body.add_child(self)
	var model := MODEL.instantiate()
	add_child(model)
	var rigs := model.find_children("*", "Skeleton3D", true, false)
	if rigs.size() == 1:
		skeleton = rigs[0]
	if not skeleton or skeleton.get_bone_count() != 55 or not retarget.configure(rig.skeleton, skeleton):
		push_error("Denim R4 bind mismatch. Keeping native character visible.")
		hide()
		set_process(false)
		queue_free()
		return
	var local_bind := global_transform.affine_inverse() * skeleton.global_transform
	transform = rig.skeleton.transform * local_bind.affine_inverse()
	for mesh in model.find_children("*", "MeshInstance3D", true, false):
		SCATTERING.apply(mesh)
	# VehicleSession poses in physics. On foot the player finishes IK in _process.
	process_priority = 50
	retarget.apply()
	rig.character_mesh.hide()

func _process(_delta: float) -> void:
	retarget.apply()
