extends RefCounted
## Original, texture-free door art. All dimensions in metres. Assets are cached
## per dimension/style combination; no per-frame mesh work or external models.
const WOOD := 0
const GLASS := 1
static var _cache: Dictionary = {}
static var _materials: Dictionary = {}

static func _mat(key: String) -> StandardMaterial3D:
	if _materials.has(key):
		return _materials[key] as StandardMaterial3D
	var m := StandardMaterial3D.new()
	m.resource_name = "Door_" + key
	match key:
		"oak":
			m.albedo_color = Color("#80563c")
			m.roughness = 0.58
		"oak_panel":
			m.albedo_color = Color("#986b4a")
			m.roughness = 0.62
		"oak_recess":
			m.albedo_color = Color("#543b2b")
			m.roughness = 0.82
		"alloy":
			m.albedo_color = Color("#a6aeb2")
			m.metallic = 0.80
			m.roughness = 0.34
		"dark_frame":
			m.albedo_color = Color("#394246")
			m.metallic = 0.48
			m.roughness = 0.47
		"glass":
			m.albedo_color = Color(0.54, 0.76, 0.80, 0.25)
			m.metallic = 0.04
			m.roughness = 0.16
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_materials[key] = m
	return m

static func _surface(material: String) -> SurfaceTool:
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	s.set_material(_mat(material))
	return s

# Godot's front face is clockwise, so enforce outward normals independently of
# the traversal order. Flat bevel faces are intentional, not smoothed boxes.
static func _tri(s: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, n: Vector3) -> void:
	var bb := b
	var cc := c
	if (b - a).cross(c - a).dot(n) > 0.0:
		bb = c
		cc = b
	s.set_normal(n)
	s.add_vertex(a)
	s.set_normal(n)
	s.add_vertex(bb)
	s.set_normal(n)
	s.add_vertex(cc)

static func _quad(s: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, outward: Vector3) -> void:
	var n := (b - a).cross(c - a).normalized()
	if n.dot(outward) < 0.0:
		n = -n
	_tri(s, a, b, c, n)
	_tri(s, a, c, d, n)

static func _ring(center: Vector3, hx: float, hy: float, cut: float, z: float) -> PackedVector3Array:
	var pts := PackedVector2Array([
		Vector2(-hx + cut, -hy), Vector2(hx - cut, -hy),
		Vector2(hx, -hy + cut), Vector2(hx, hy - cut),
		Vector2(hx - cut, hy), Vector2(-hx + cut, hy),
		Vector2(-hx, hy - cut), Vector2(-hx, -hy + cut)])
	var out := PackedVector3Array()
	for p in pts:
		out.append(center + Vector3(p.x, p.y, z))
	return out

# A small eight-sided chamfer makes the edge catch light without a normal map.
# Geometry remains inside the requested rectangular envelope.
static func _plate(s: SurfaceTool, center: Vector3, size: Vector3, bevel: float = 0.002) -> void:
	var h := size * 0.5
	var b := minf(bevel, minf(h.x, minf(h.y, h.z)) * 0.40)
	var rings: Array[PackedVector3Array] = [
		_ring(center, h.x - b, h.y - b, b * 0.5, -h.z),
		_ring(center, h.x, h.y, b, -h.z + b),
		_ring(center, h.x, h.y, b, h.z - b),
		_ring(center, h.x - b, h.y - b, b * 0.5, h.z)]
	for i in range(1, 7):
		_tri(s, rings[0][0], rings[0][i], rings[0][i + 1], Vector3.FORWARD)
		_tri(s, rings[3][0], rings[3][i], rings[3][i + 1], Vector3.BACK)
	for j in range(3):
		for i in range(8):
			var k := (i + 1) % 8
			var a := rings[j][i]
			var bb := rings[j][k]
			var c := rings[j + 1][k]
			var d := rings[j + 1][i]
			_quad(s, a, bb, c, d, (a + bb + c + d) * 0.25 - center)

# Round rosettes and handle spacers, batched into the hardware surface.
static func _cyl(s: SurfaceTool, center: Vector3, axis: Vector3, radius: float, length: float) -> void:
	var rot := Basis(Quaternion(Vector3.UP, axis.normalized()))
	var a0 := center - axis.normalized() * length * 0.5
	var a1 := center + axis.normalized() * length * 0.5
	for i in range(10):
		var angle0 := float(i) * TAU / 10.0
		var angle1 := float(i + 1) * TAU / 10.0
		var r0 := rot * Vector3(cos(angle0), 0.0, sin(angle0)) * radius
		var r1 := rot * Vector3(cos(angle1), 0.0, sin(angle1)) * radius
		_quad(s, a0 + r0, a0 + r1, a1 + r1, a1 + r0, r0 + r1)
		_tri(s, a0, a0 + r0, a0 + r1, -axis.normalized())
		_tri(s, a1, a1 + r0, a1 + r1, axis.normalized())

static func _commit(s: SurfaceTool, m: ArrayMesh) -> void:
	s.index()
	s.commit(m)

static func leaf(width: float, height: float, thickness: float, style: int) -> ArrayMesh:
	var key := "leaf:%.5f:%.5f:%.5f:%d" % [width, height, thickness, style]
	if _cache.has(key):
		return _cache[key] as ArrayMesh
	var m := ArrayMesh.new()
	var a := _surface("oak" if style == WOOD else "dark_frame")
	var h := _surface("alloy")
	var stile := width * (0.117 if style == WOOD else 0.063)
	var top := height * (0.063 if style == WOOD else 0.036)
	var bottom := height * (0.087 if style == WOOD else 0.080)
	var middle := height * (0.061 if style == WOOD else 0.022)
	var split := height * 0.515
	var inner := width - 2.0 * stile
	# Full-height stiles and rails (genuine window/panel openings).
	_plate(a, Vector3(stile * 0.5, height * 0.5, 0.0), Vector3(stile, height, thickness))
	_plate(a, Vector3(width - stile * 0.5, height * 0.5, 0.0), Vector3(stile, height, thickness))
	_plate(a, Vector3(width * 0.5, bottom * 0.5, 0.0), Vector3(inner, bottom, thickness))
	_plate(a, Vector3(width * 0.5, height - top * 0.5, 0.0), Vector3(inner, top, thickness))
	_plate(a, Vector3(width * 0.5, split, 0.0), Vector3(inner, middle, thickness))
	_commit(a, m)
	if style == WOOD:
		var dark := _surface("oak_recess")
		var panel := _surface("oak_panel")
		var bands := Vector2(bottom, split - middle * 0.5)
		var upper := Vector2(split + middle * 0.5, height - top)
		for yspan: Vector2 in [bands, upper]:
			var center := Vector3(width * 0.5, (yspan.x + yspan.y) * 0.5, 0.0)
			var panel_h := yspan.y - yspan.x
			_plate(dark, center, Vector3(inner + 0.0004, panel_h + 0.0004, thickness * 0.56))
			# Raised field sits below both faces of the frame: no slab protrusions.
			_plate(panel, center, Vector3(inner - 0.037, panel_h - 0.037, thickness * 0.81), 0.004)
		_commit(dark, m)
		_commit(panel, m)
		var x := width - stile * 0.5
		var y := height * 0.495
		# Bilateral rose/lever. These small fixtures are visual-only; the moving
		# slab's conservative collider remains defined by PushDoor.
		for side: float in [-1.0, 1.0]:
			_cyl(h, Vector3(x, y, side * (thickness * 0.5 + 0.004)), Vector3.BACK, 0.026, 0.009)
			_cyl(h, Vector3(x, y, side * (thickness * 0.5 + 0.020)), Vector3.BACK, 0.0105, 0.038)
			_plate(h, Vector3(x - 0.052, y, side * (thickness * 0.5 + 0.042)), Vector3(0.122, 0.023, 0.020), 0.004)
			_cyl(h, Vector3(x, y - 0.056, side * (thickness * 0.5 + 0.002)), Vector3.BACK, 0.013, 0.005)
	else:
		# Compact vertical pull bars on both faces, at actual latch-side stile.
		var x := width - stile * 0.5
		var y := height * 0.505
		for side: float in [-1.0, 1.0]:
			for dy: float in [-0.111, 0.111]:
				_cyl(h, Vector3(x, y + dy, side * (thickness * 0.5 + 0.020)), Vector3.BACK, 0.011, 0.040)
			_cyl(h, Vector3(x, y, side * (thickness * 0.5 + 0.046)), Vector3.UP, 0.011, 0.248)
	# Double-action floor/header pivots share the *actual* hinge axis x=z=0.
	# Short collars connect to fixed frame hardware without false side hinges.
	for yy: float in [0.020, height - 0.020]:
		_cyl(h, Vector3(0.0, yy, 0.0), Vector3.UP, 0.012, 0.040)
	_commit(h, m)
	m.resource_name = "DoorLeaf_%s" % key
	_cache[key] = m
	return m

static func glazing(width: float, height: float, thickness: float) -> ArrayMesh:
	var key := "glazing:%.5f:%.5f:%.5f" % [width, height, thickness]
	if _cache.has(key):
		return _cache[key] as ArrayMesh
	var m := ArrayMesh.new()
	var s := _surface("glass")
	var stile := width * 0.063
	var top := height * 0.036
	var bottom := height * 0.080
	var middle := height * 0.022
	var split := height * 0.515
	# Two flush two-sided panes, no screen texture/refraction and no extra
	# interior face sorting. A single pane is not two piled transparent layers.
	for span: Vector2 in [Vector2(bottom, split - middle * 0.5), Vector2(split + middle * 0.5, height - top)]:
		var l := stile - 0.0003
		var r := width - stile + 0.0003
		_quad(s, Vector3(l, span.x, 0.0), Vector3(r, span.x, 0.0), Vector3(r, span.y, 0.0), Vector3(l, span.y, 0.0), Vector3.BACK)
	_commit(s, m)
	m.resource_name = "DoorGlazing"
	_cache[key] = m
	return m

static func frame(opening: float, head: float, jamb: float, depth: float, style: int, hinge_count: int) -> ArrayMesh:
	var key := "frame:%.5f:%.5f:%.5f:%.5f:%d:%d" % [opening, head, jamb, depth, style, hinge_count]
	if _cache.has(key):
		return _cache[key] as ArrayMesh
	var m := ArrayMesh.new()
	var s := _surface("oak_recess" if style == WOOD else "dark_frame")
	for side: float in [-1.0, 1.0]:
		_plate(s, Vector3(side * (opening * 0.5 + jamb * 0.5), head * 0.5, 0.0), Vector3(jamb, head, depth), 0.003)
	_plate(s, Vector3(0.0, head + jamb * 0.5, 0.0), Vector3(opening + jamb * 2.0, jamb, depth), 0.003)
	_commit(s, m)
	var pivots := _surface("alloy")
	var hinge_zones: Array[float] = [-opening * 0.5 + 0.030]
	if hinge_count == 2:
		hinge_zones.append(opening * 0.5 - 0.030)
	for x in hinge_zones:
		# Fixed pins close the visual air gap between the leaf and its support.
		# Tiny mounting pads are visual-only and flush to the walking surface.
		_cyl(pivots, Vector3(x, 0.0075, 0.0), Vector3.UP, 0.010, 0.015)
		_cyl(pivots, Vector3(x, 2.055 + (head - 2.055) * 0.5, 0.0), Vector3.UP, 0.010, head - 2.055)
		_plate(pivots, Vector3(x, 0.003, 0.0), Vector3(0.050, 0.006, 0.060), 0.001)
		_plate(pivots, Vector3(x, head - 0.003, 0.0), Vector3(0.050, 0.006, 0.060), 0.001)
	_commit(pivots, m)
	m.resource_name = "DoorFrame_%s" % key
	_cache[key] = m
	return m
