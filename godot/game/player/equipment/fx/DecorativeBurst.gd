extends Node3D
## Original, inert game presentation glyph. A brief luminous star and fixed
## local accent stripe, NOT a travelling object. No world query, hit, target,
## physics body, dynamic light, particle simulation, or gameplay feedback.
## A reusable visual slot under the actual inert art marker. No world travel.

const FLASH_LIFE := .085
const ACCENT_LIFE := .14
var _flash: MeshInstance3D
var _accent: MeshInstance3D
var _flash_material: StandardMaterial3D
var _accent_material: StandardMaterial3D
var _age := ACCENT_LIFE
var _active := false
var _scale := 1.0

func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_flash_material = _material()
	_accent_material = _material()
	_flash = _instance(_make_flash(), _flash_material, "AccentStar")
	_accent = _instance(_make_stripe(), _accent_material, "DecorativeStripe")
	cancel()

func _material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	m.disable_receive_shadows = true
	return m

func _instance(mesh: ArrayMesh, material: StandardMaterial3D, label: String) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = label
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node

static func _add_tri(v: PackedVector3Array, c: PackedColorArray, a: Vector3, b: Vector3, d: Vector3, ca: Color, cb: Color, cd: Color) -> void:
	v.append(a); v.append(b); v.append(d)
	c.append(ca); c.append(cb); c.append(cd)

static func _mesh(v: PackedVector3Array, c: PackedColorArray) -> ArrayMesh:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_COLOR] = c
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return result

static func _make_flash() -> ArrayMesh:
	var v := PackedVector3Array()
	var c := PackedColorArray()
	# Angular two-layer emblem in three intersecting planes. Bright small
	# core, amber edges and longer sparse glints; no opaque cube or sprite.
	var core := Color(1.0, .96, .72, .96)
	var edge := Color(1.0, .42, .07, .16)
	var mid := Color(1.0, .79, .24, .65)
	for plane in 3:
		var u: Vector3 = [Vector3.UP, Vector3.RIGHT, Vector3.RIGHT][plane]
		var w: Vector3 = [Vector3.BACK, Vector3.UP, Vector3.BACK][plane]
		for k in 10:
			var a := TAU*float(k)/10.
			var b := TAU*float(k+1)/10.
			var outer_a := .125 if k%2==0 else .039
			var outer_b := .125 if (k+1)%2==0 else .039
			var p := u*cos(a)+w*sin(a)
			var q := u*cos(b)+w*sin(b)
			_add_tri(v,c,Vector3.ZERO,p*.027,q*.027,core,mid,mid)
			_add_tri(v,c,p*.027,p*outer_a,q*outer_b,mid,edge,edge)
			_add_tri(v,c,p*.027,q*outer_b,q*.027,mid,edge,mid)
	return _mesh(v,c)

static func _make_stripe() -> ArrayMesh:
	var v := PackedVector3Array()
	var c := PackedColorArray()
	# A fixed short, tapered decorative line along the artist's marker +X.
	# Nothing advances along this line, and it has no endpoints in the world
	# except its own authored, small local mesh dimensions.
	var warm := Color(1.0,.73,.23,.70)
	var pale := Color(1.0,.96,.62,.9)
	var transparent_tail := Color(1.0,.42,.09,0.)
	for plane in 2:
		var axis: Vector3 = Vector3.UP if plane==0 else Vector3.BACK
		var p := Vector3(.055,0,0)
		var q := Vector3(.36,0,0)
		var r := Vector3(.76,0,0)
		_add_tri(v,c,p-axis*.010,p+axis*.010,q+axis*.006,pale,pale,warm)
		_add_tri(v,c,p-axis*.010,q+axis*.006,q-axis*.006,pale,warm,warm)
		_add_tri(v,c,q-axis*.006,q+axis*.006,r,warm,warm,transparent_tail)
	return _mesh(v,c)

func present(variant: int) -> void:
	if not is_inside_tree():
		return
	# Inherit the artist's actual marker through the rendered skeletal
	# attachment. This fixed local adornment cannot travel in the world.
	_scale = 1.0 if variant == 1 else 1.12
	_age = 0.0
	_active = true
	_flash.scale = Vector3.ONE*_scale
	_accent.scale = Vector3.ONE*_scale
	_flash_material.albedo_color = Color(1,1,1,1)
	_accent_material.albedo_color = Color(1,1,1,1)
	_flash.show()
	_accent.show()

# Called after pose processing in the existing player render callback.
# No active-frame meshes/materials are created or duplicated.
func advance(delta: float) -> void:
	if not _active:
		return
	_age += maxf(0.,delta)
	if _age >= ACCENT_LIFE:
		cancel()
		return
	if _age >= FLASH_LIFE:
		_flash.hide()
	else:
		var p := clampf(_age/FLASH_LIFE,0.,1.)
		_flash.scale = Vector3.ONE * (_scale*lerpf(1.,.58,p))
		_flash_material.albedo_color = Color(1,1,1,(1.-p)*(1.-p))
	var q := clampf(_age/ACCENT_LIFE,0.,1.)
	_accent_material.albedo_color = Color(1,1,1,(1.-q)*(1.-q))

func cancel() -> void:
	_active = false
	_age = ACCENT_LIFE
	if is_instance_valid(_flash):_flash.hide()
	if is_instance_valid(_accent):_accent.hide()

func is_active() -> bool:
	return _active

func get_visual_report() -> Dictionary:
	return {
		"active":_active, "age":_age,
		"star_visible":is_instance_valid(_flash) and _flash.visible,
		"stripe_visible":is_instance_valid(_accent) and _accent.visible,
		"origin":global_position,
		"mesh_instances":2,
		"mesh_triangles":96, # 3 planes * 10 sectors *3 + 2 planes*3
		"dynamic_lights":0, "physics_objects":0,
	}
