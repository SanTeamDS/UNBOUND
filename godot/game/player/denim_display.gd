extends Node3D
## World-only visual. The native mesh remains the contact solver's reference.
const MODEL = preload("res://native_assets/denim/Denim.glb")
const SCATTERING = preload("res://game/services/SkinScattering.gd")
const DOOR_CONTACT = preload("res://game/player/denim_door_contact.gd")
var retarget := preload("res://game/player/denim_retarget.gd").new()
var _skin_meshes: Array[MeshInstance3D] = []
var _shadow_modes: Array[int] = []
var _close_view := false
var skeleton: Skeleton3D
var _door_contact: RefCounted
var _door_rig: Node3D
var _door_session: Node
var contact_router := preload("res://game/player/denim_contact_router.gd").new()

func attach(rig: Node3D, session = null) -> void:
	name = "DenimDisplay"
	_door_rig=rig;_door_session=session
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
		_skin_meshes.append(mesh)
		_shadow_modes.append(mesh.cast_shadow)
	# VehicleSession poses in physics. On foot the player finishes IK in _process.
	process_priority = 50
	retarget.apply()
	rig.character_mesh.hide()
	contact_router.configure(self, rig, rig.get_parent(), session,
		preload("res://game/player/denim_ground_support.gd").new(),
		preload("res://game/player/denim_jump_contact.gd").new(),
		preload("res://game/player/denim_ledge_contact.gd").new(),
		preload("res://game/player/denim_seat_contact.gd").new())

func _process(_delta: float) -> void:
	retarget.apply()
	contact_router.apply(_delta)
	_update_close_view()
	# No display solver allocations or pose writes on ordinary/no-door maps.
	# Lazily bind exact skin probes only when an actual live door exists.
	if get_tree().has_group("push_door_leaf") and is_instance_valid(_door_rig):
		if _door_contact==null:
			_door_contact=DOOR_CONTACT.new()
			_door_contact.configure(skeleton,_door_rig.get_parent(),_door_rig,_door_session)
		_door_contact.apply()

# Preserve the silhouette in shadows and keep the contact solver running.
# Hysteresis prevents flicker as a door swings past the camera sphere.
func _update_close_view() -> void:
	var actor = _door_rig.get_parent()
	var close: bool = actor.camera_control_enabled and actor.camera.current and actor._camera_offset < (1.12 if _close_view else .94)
	if close == _close_view:
		return
	_close_view = close
	for i in _skin_meshes.size():
		_skin_meshes[i].cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if close else _shadow_modes[i]
