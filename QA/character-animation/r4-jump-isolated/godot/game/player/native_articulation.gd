extends RefCounted
## Procedural redistribution of wrist roll. Preserves the hand's matrix, all
## finger bones and attachments. Operates on each fresh authored pose only.
## No added bones, vertices, rays, memory allocations or bone-global lookups.
const DEAD_RAD := 0.174533 # 10 degrees
const MAX_SHARE := 0.558505 # 32 degrees per forearm
const SHARE := 0.45
const FIT := preload("res://native_assets/slice_human/courier_fit_data.gd")
# Prepared once, shared by every matching courier instance. Never edit the original.
static var _reference_source: WeakRef
static var _reference_mesh: ArrayMesh
const FINISH := {
	"skin.webp": preload("res://native_assets/slice_human/skin_rough.tres"),
	"outfit.webp": preload("res://native_assets/slice_human/outfit_rough.tres"),
	"boot.webp": preload("res://native_assets/slice_human/boot_rough.tres"),
}
var _arms := PackedInt32Array()
var _rest_inverse: Array[Quaternion] = []
var _last_roll: Array[Quaternion] = []

func configure(sk: Skeleton3D) -> void:
	var character := sk.get_node_or_null("HumanM_BodyMesh") as MeshInstance3D
	if character != null:
		apply_surface_finish(character)
	_arms.clear()
	_rest_inverse.clear()
	_last_roll.clear()
	for side in ["Left", "Right"]:
		var forearm := sk.find_bone(side + "LowerArm")
		var hand := sk.find_bone(side + "Hand")
		if forearm < 0 or hand < 0 or sk.get_bone_parent(hand) != forearm:
			continue
		var rest := sk.get_bone_rest(hand).basis
		if rest.determinant() <= 0.0:
			continue
		_last_roll.append(Quaternion.IDENTITY)
		_arms.append(forearm)
		_arms.append(hand)
		_rest_inverse.append(rest.orthonormalized().get_rotation_quaternion().inverse())

func apply(sk: Skeleton3D) -> void:
	for i in _rest_inverse.size():
		_last_roll[i] = Quaternion.IDENTITY
		var elbow := _arms[2 * i]
		var hand := _arms[2 * i + 1]
		var scale_v := sk.get_bone_pose_scale(elbow)
		# A rotation cannot commute with non-uniform scale. Never compromise sockets.
		if scale_v.x <= 0.0 or absf(scale_v.x - scale_v.y) > 0.00001 or absf(scale_v.x - scale_v.z) > 0.00001:
			continue
		var axis := sk.get_bone_pose_position(hand)
		if axis.length_squared() < 0.000001:
			continue
		axis = axis.normalized()
		var wrist := sk.get_bone_pose_rotation(hand).normalized()
		var relative := (wrist * _rest_inverse[i]).normalized()
		# q and -q encode the same pose. The taper at pi removes the sign seam.
		if relative.w < 0.0:
			relative = -relative
		var projection := Vector3(relative.x, relative.y, relative.z).dot(axis)
		var reliability := relative.w * relative.w + projection * projection
		if reliability < 0.0001:
			continue
		var signed_twist := 2.0 * atan2(projection, relative.w)
		var angle := absf(signed_twist)
		var excess := maxf(angle - DEAD_RAD, 0.0)
		if excess <= 0.0:
			continue
		var share := minf(MAX_SHARE, SHARE * excess) * smoothstep(0.0, 0.15, excess)
		share *= 1.0 - smoothstep(deg_to_rad(145.0), PI, angle)
		share *= smoothstep(0.0001, 0.03, reliability)
		if share < 0.00001:
			continue
		var roll := Quaternion(axis, signf(signed_twist) * share)
		_last_roll[i] = roll
		sk.set_bone_pose_rotation(elbow, (sk.get_bone_pose_rotation(elbow) * roll).normalized())
		sk.set_bone_pose_rotation(hand, (roll.inverse() * wrist).normalized())

## Existing PBR passes only; conditional smoothness for denim/leather/skin. Three
## compact linear R8 maps, with all mip levels; no shader, new pass or surface.
func apply_surface_finish(node: MeshInstance3D) -> void:
	var src := node.mesh as ArrayMesh
	if src == null or src == _reference_mesh or src.get_surface_count() != 6:
		return
	if _reference_source != null and _reference_source.get_ref() == src:
		node.mesh = _reference_mesh
		return
	var surface := FIT.SURFACE
	var arrays := src.surface_get_arrays(surface)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var hasher := HashingContext.new()
	hasher.start(HashingContext.HASH_SHA256)
	hasher.update(vertices.to_byte_array())
	if hasher.finish().hex_encode() != FIT.INPUT_SHA:
		return # Different outfit or vertex order: do not apply this tailored patch.
	var patch := Marshalls.base64_to_raw(FIT.DATA).decompress(FIT.COUNT * 14, FileAccess.COMPRESSION_DEFLATE)
	if patch.size() != FIT.COUNT * 14:
		return
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
	for i in FIT.COUNT:
		var j := i * 14
		var idx := patch.decode_u16(j)
		vertices[idx] += Vector3(patch.decode_s16(j+2), patch.decode_s16(j+4), patch.decode_s16(j+6)) * 0.00001
		var normal := Vector3(patch.decode_s16(j+8), patch.decode_s16(j+10), patch.decode_s16(j+12)).normalized()
		if tangents.size() == vertices.size() * 4:
			var start := idx * 4
			var prev := Vector3(tangents[start], tangents[start+1], tangents[start+2])
			var turn := Quaternion(normals[idx].normalized(), normal)
			var tangent := (turn * prev).normalized()
			tangents[start] = tangent.x
			tangents[start+1] = tangent.y
			tangents[start+2] = tangent.z
		normals[idx] = normal
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	if tangents.size() > 0:
		arrays[Mesh.ARRAY_TANGENT] = tangents
	# Preserve native compression, UVs, colors, weights, bind indices, index LODs
	# and material ordering. Repack the changed vertex stream only; other surfaces
	# are straight copies of the engine's serialized resource representation.
	var packed := ArrayMesh.new()
	packed.add_surface_from_arrays(src.surface_get_primitive_type(surface), arrays, [], {}, src.surface_get_format(surface))
	var new_stream: Dictionary = packed.get("_surfaces")[0]
	var all: Array = src.get("_surfaces")
	var original: Dictionary = all[surface]
	if original.get("format") != new_stream.get("format") or original.get("vertex_count") != new_stream.get("vertex_count"):
		return
	for key in ["vertex_data", "aabb", "bone_aabbs"]:
		if original.has(key) and new_stream.has(key):
			original[key] = new_stream[key]
	for i in all.size():
		var material := src.surface_get_material(i) as StandardMaterial3D
		if not material or not material.albedo_texture:
			continue
		var filename := material.albedo_texture.resource_path.get_file()
		if not FINISH.has(filename):
			continue
		var graded := material.duplicate() as StandardMaterial3D
		graded.roughness_texture = FINISH[filename]
		graded.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		graded.roughness = 1.0
		all[i]["material"] = graded
	var result := ArrayMesh.new()
	result.set("_surfaces", all)
	if result.get_surface_count() != src.get_surface_count():
		return
	result.resource_name = "Unbound courier: reference jacket"
	_reference_source = weakref(src)
	_reference_mesh = result
	node.mesh = result

## Physical transitions sometimes capture the live skeleton instead of authored
## arrays. Recover the pre-sharing local pair from that snapshot before blending.
func remove_from_capture(rotations: Array[Quaternion]) -> void:
	for i in _last_roll.size():
		var elbow := _arms[2*i]
		var hand := _arms[2*i+1]
		if elbow >= rotations.size() or hand >= rotations.size():
			continue
		var roll := _last_roll[i]
		rotations[elbow] = (rotations[elbow] * roll.inverse()).normalized()
		rotations[hand] = (roll * rotations[hand]).normalized()
