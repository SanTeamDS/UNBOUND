extends StaticBody3D
const RuntimeFlags=preload("res://game/world/tomsk/TomskRuntimeFlags.gd")
## Metric Tomsk terrain; the T1 flat mode shares the revised physical city contour.
const SIZE := Vector2(19827.137455, 21293.931121)
const CENTER_E := -695.647442169
const CENTER_N := 0.156517623
const DATUM := 60.0 # EGM2008 m, NOT the level of a water surface.
const TILE := 500.0
const SIDE := 32
const COLS := 40
const ROWS := 43
const DATA = preload("res://game/world/tomsk/TomskElevationSmooth.tres")
const BOUNDARY = preload("res://game/world/tomsk/TomskBoundarySmooth.tres")
const SHADER = preload("res://game/world/tomsk/Relief.gdshader")
const GROUND = preload("res://game/world/tomsk/GroundNoise.png")
const SOIL_COLOR = preload("res://game/world/tomsk/SoilColor.jpg")
const SOIL_NORMAL = preload("res://game/world/tomsk/SoilNormal.png")
const SOIL_ARM = preload("res://game/world/tomsk/SoilARM.jpg")
const RingIndex = preload("res://game/world/tomsk/PrecisionRingIndex.gd")
static var _city_ring_index:RingIndex

var flat_preview := false
var heights: PackedFloat32Array
var _rim: PackedVector3Array
var _support: Dictionary = {}
var _shape_cache: Dictionary = {}
var _shape_cache_order: Array[Vector2i] = []
var _last_cells: Array = []
var _renderers: Array[MultiMesh] = []
var _t20_visual_slots:RefCounted
var _t20_incremental:=RuntimeFlags.args().has("--unbound-t20-terrain-slots")
var _material: ShaderMaterial
var _rim_material: ShaderMaterial

static func from_projected(easting: float, northing: float) -> Vector3:
	return Vector3(easting - CENTER_E, 0, CENTER_N - northing)

static func outside(point: Vector3) -> bool:
	if absf(point.x) > SIZE.x*0.5 or absf(point.z) > SIZE.y*0.5: return true
	var cell := tile_at(point)
	match BOUNDARY.flags[cell.y*COLS+cell.x]:
		0: return true
		1: return false
	if _city_ring_index==null:_city_ring_index=RingIndex.new(BOUNDARY.ring)
	return not _city_ring_index.contains(Vector2(point.x,point.z))

static func tile_at(point: Vector3) -> Vector2i:
	return (Vector2i(((Vector2(point.x,point.z) + SIZE/2.0) / TILE).floor())
		.clamp(Vector2i.ZERO,Vector2i(COLS-1,ROWS-1)))

static func corner(cell: Vector2i) -> Vector2:
	return Vector2(cell)*TILE - SIZE/2.0

static func span(cell: Vector2i) -> Vector2:
	return (SIZE-Vector2(cell)*TILE).min(Vector2(TILE,TILE))

func sample_at(ix: int, iz: int) -> float:
	return heights[iz * DATA.width + ix] - DATUM

## Triangular interpolation, exactly the diagonal used by Jolt AND the nearby visible mesh.
func height_at(point: Vector3) -> float:
	var cell := tile_at(point)
	var uv := ((Vector2(point.x,point.z)-corner(cell))/span(cell)*SIDE).clamp(Vector2.ZERO,Vector2(SIDE,SIDE))
	var q := Vector2i(uv.floor()).min(Vector2i(SIDE-1,SIDE-1))
	var f := uv-Vector2(q)
	q += cell*SIDE
	var a := sample_at(q.x,q.y)
	var b := sample_at(q.x+1,q.y)
	var c := sample_at(q.x,q.y+1)
	var d := sample_at(q.x+1,q.y+1)
	if f.x+f.y <= 1.0: return a+(b-a)*f.x+(c-a)*f.y
	return d+(c-d)*(1.0-f.x)+(b-d)*(1.0-f.y)

func _init(flat := false) -> void:
	flat_preview = flat
	name = "TomskTerrain"
	collision_layer = 33
	collision_mask = 2
	set_meta("surface","dry")
	heights = DATA.unpack()
	_rim = BOUNDARY.points()
	if flat_preview:
		heights.fill(DATUM)
		for i in _rim.size(): _rim[i].y = 0.0
	assert(heights.size() == DATA.width*DATA.height and DATA.width == COLS*SIDE+1 and DATA.height == ROWS*SIDE+1)

var _t22_zones:RefCounted
func zone_at_xz(point:Vector2)->Dictionary:
	return _t22_zones.call("zone_at",point) if _t22_zones!=null else {"category":"unavailable","confidence":"none","surface_hint":"none"}

func _ready() -> void:
	if RuntimeFlags.args().has("--tomsk-t22-zones"):
		var zones=preload("res://game/world/tomsk/TomskT22Zones.gd").new()
		if zones.open_zones():_t22_zones=zones
		else:push_warning("T22 zone catalog unavailable; existing map unchanged")
	if DisplayServer.get_name() != "headless":
		_setup_visuals()
	prepare_focus(Vector3.ZERO,Vector3.ZERO)

## T3 overrides sector clipping only where mapped water replaces dry land.
func _kind(id: int) -> int:
	return BOUNDARY.flags[id]

func _visual_sector_faces(id: int) -> PackedVector3Array:
	return _sector_faces(id)

func _sector_faces(id: int) -> PackedVector3Array:
	return _rim.slice(BOUNDARY.offsets[id],BOUNDARY.offsets[id+1])

func unsafe_position(point: Vector3) -> bool:
	return outside(point)

func fall_reference(point: Vector3) -> float:
	return height_at(point)

func set_water_weather(_rain: float, _night: bool) -> void:
	pass # Only T3 owns natural water materials.

func _setup_visuals() -> void:
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	if RuntimeFlags.args().has("--tomsk-t7-city-materials"):
		_material.shader=load("res://game/world/tomsk/TomskT9CityRelief.gdshader" if RuntimeFlags.args().has("--tomsk-t9-urban-fill") else ("res://game/world/tomsk/TomskT8CityRelief.gdshader" if RuntimeFlags.args().has("--tomsk-t8-city-surfaces") else "res://game/world/tomsk/TomskT7CityRelief.gdshader"))
		var city_mobile:=OS.has_feature("mobile") or RenderingServer.get_current_rendering_method()=="mobile" or RuntimeFlags.args().has("--tomsk-t7-mobile-budget")
		_material.set_shader_parameter("city_landcover",load("res://game/world/tomsk/TomskT7CityLandcoverMobile.png" if city_mobile else "res://game/world/tomsk/TomskT7CityLandcover.png"))
		for pair:Array in [["city_grass","GrassDiffuse"],["city_grass_normal","GrassNormal"],["city_grass_arm","GrassARM"],["city_sparse","SparseDiffuse"],["city_sparse_normal","SparseNormal"],["city_sparse_arm","SparseARM"]]:
			_material.set_shader_parameter(pair[0],load("res://game/world/tomsk/TomskT7City"+str(pair[1])+".png"))
		if RuntimeFlags.args().has("--tomsk-t8-city-surfaces"):
			_material.set_shader_parameter("city_landcover",load("res://game/world/tomsk/TomskT7CityLandcoverMobile.png" if city_mobile else "res://game/world/tomsk/TomskT7CityLandcover.png"))
			for pair:Array in [["city_grass","GrassDiffuse"],["city_grass_normal","GrassNormal"],["city_grass_arm","GrassARM"],["city_sparse","SparseDiffuse"],["city_sparse_normal","SparseNormal"],["city_sparse_arm","SparseARM"]]:
				_material.set_shader_parameter(pair[0],load("res://game/world/tomsk/TomskT7City"+str(pair[1])+".png"))
			_material.set_shader_parameter("city_surface_mask",ImageTexture.create_from_image(RuntimeFlags.mask_image("res://game/world/tomsk/TomskT8CitySurfacesMobile.png" if city_mobile else "res://game/world/tomsk/TomskT8CitySurfaces.png")))
			_material.set_shader_parameter("city_surface_hard",load("res://game/world/tomsk/TomskT7CityAsphaltDiffuse.png"))
			_material.set_shader_parameter("city_surface_loose",load("res://game/world/tomsk/TomskT7CityGravel.png"))
			if RuntimeFlags.args().has("--tomsk-t9-urban-fill"):
				_material.set_shader_parameter("city_t9_green",ImageTexture.create_from_image(RuntimeFlags.mask_image("res://game/world/tomsk/TomskT9GreenMobile.png" if city_mobile else "res://game/world/tomsk/TomskT9Green.png")))
				_material.set_shader_parameter("city_t9_verge",ImageTexture.create_from_image(RuntimeFlags.mask_image("res://game/world/tomsk/TomskT9VergeTintMobile.png" if city_mobile else "res://game/world/tomsk/TomskT9VergeTint.png")))
	var im := Image.create_from_data(DATA.width,DATA.height,false,Image.FORMAT_RF,heights.to_byte_array())
	_material.set_shader_parameter("elevation",ImageTexture.create_from_image(im))
	_material.set_shader_parameter("datum",DATUM)
	_material.set_shader_parameter("ground_noise",GROUND)
	_material.set_shader_parameter("soil_color",SOIL_COLOR)
	_material.set_shader_parameter("soil_normal",SOIL_NORMAL)
	_material.set_shader_parameter("soil_arm",SOIL_ARM)
	_setup_rim()
	for fine in [false,true]:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = _patch_mesh(fine)
		mm.instance_count = 64 if fine else COLS*ROWS
		mm.visible_instance_count = 0
		# Vertex-shader displacement is much larger than the unit template.
		mm.custom_aabb = AABB(Vector3(-SIZE.x/2.0,-32,-SIZE.y/2.0),Vector3(SIZE.x,384,SIZE.y))
		var view := MultiMeshInstance3D.new()
		view.name = "NearSectors" if fine else "DistantSectors"
		view.multimesh = mm
		if _t20_incremental:view.physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF
		view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if fine and not (OS.has_feature("mobile") or RuntimeFlags.args().has("--tomsk-t7-mobile-budget")) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(view)
		_renderers.append(mm)

func _setup_rim() -> void:
	# The revised perimeter is true clipped geometry, shared with Jolt. Spatial
	# chunks cull distant banks, and native indexing avoids repeated vertices.
	var baked := _material.duplicate() as ShaderMaterial
	baked.set_shader_parameter("baked",true)
	_rim_material = baked
	const GROUP := 4
	for gz in range(0,ROWS,GROUP):
		for gx in range(0,COLS,GROUP):
			var points := PackedVector3Array()
			for z in range(gz,mini(gz+GROUP,ROWS)):
				for x in range(gx,mini(gx+GROUP,COLS)):
					var id := z*COLS+x
					if _kind(id) == 2:
						points.append_array(_visual_sector_faces(id))
			if points.is_empty(): continue
			var normals := PackedVector3Array()
			normals.resize(points.size())
			normals.fill(Vector3.UP)
			var arr := []
			arr.resize(Mesh.ARRAY_MAX)
			arr[Mesh.ARRAY_VERTEX] = points
			arr[Mesh.ARRAY_NORMAL] = normals
			var raw := ArrayMesh.new()
			raw.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arr)
			var indexed := SurfaceTool.new()
			indexed.create_from(raw,0)
			indexed.index()
			var mesh := indexed.commit()
			mesh.surface_set_material(0,baked)
			var view := MeshInstance3D.new()
			view.name = "ClippedBoundary_%s_%s"%[gx,gz]
			view.mesh = mesh
			view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if not (OS.has_feature("mobile") or RuntimeFlags.args().has("--tomsk-t7-mobile-budget")) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(view)

## Deliberate opt-in for the QA height overview only, not the live game material.
func set_cartographic_preview(enabled: bool) -> void:
	if _material: _material.set_shader_parameter("qa_hypsometry",enabled)
	if _rim_material: _rim_material.set_shader_parameter("qa_hypsometry",enabled)

func _patch_mesh(fine: bool) -> ArrayMesh:
	var uv := PackedVector2Array()
	for z in range(SIDE+1):
		for x in range(SIDE+1):
			# Near and far templates share every sector-edge sample, so LOD seams cannot open.
			if fine or z in [0,SIDE] or x in [0,SIDE] or (x%8==0 and z%8==0):
				uv.append(Vector2(x,z)/SIDE)
	var indices := PackedInt32Array()
	if fine:
		for z in SIDE:
			for x in SIDE:
				var a := z*(SIDE+1)+x
				indices.append_array(PackedInt32Array([a,a+1,a+SIDE+1,a+1,a+SIDE+2,a+SIDE+1]))
	else:
		indices = Geometry2D.triangulate_delaunay(uv)
		for i in range(0,indices.size(),3):
			var a := uv[indices[i]]
			if (uv[indices[i+1]]-a).cross(uv[indices[i+2]]-a) < 0:
				var tmp := indices[i+1]
				indices[i+1] = indices[i+2]
				indices[i+2] = tmp
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	for u in uv:
		vertices.append(Vector3(u.x,0,u.y))
		normals.append(Vector3.UP)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = vertices
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_NORMAL] = normals
	arr[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arr)
	mesh.surface_set_material(0,_material)
	return mesh

func _shape_for(cell: Vector2i) -> CollisionShape3D:
	if _shape_cache.has(cell):
		var cached:Array=_shape_cache[cell]
		_shape_cache.erase(cell);_shape_cache_order.erase(cell)
		var part:=CollisionShape3D.new()
		part.shape=cached[0];part.position=cached[1]
		add_child(part)
		return part
	var id := cell.y*COLS+cell.x
	if _kind(id) == 2:
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(_sector_faces(id))
		var rim_part := CollisionShape3D.new()
		rim_part.shape = shape
		add_child(rim_part)
		return rim_part
	# The baked clipped cells use nominal metric world coordinates. Use the
	# same scalar nominal origin before casting to float32 for full-cell
	# physics; translating two independently rounded local shapes can leave
	# an exact boundary ray uncovered even when both sides support the wheel.
	const NOMINAL_X:float=19827.137455
	const NOMINAL_Z:float=21293.931121
	var ox:float=float(cell.x)*TILE-NOMINAL_X*0.5
	var oz:float=float(cell.y)*TILE-NOMINAL_Z*0.5
	var dx:float=minf(TILE,NOMINAL_X-float(cell.x)*TILE)/SIDE
	var dz:float=minf(TILE,NOMINAL_Z-float(cell.y)*TILE)/SIDE
	var faces := PackedVector3Array()
	faces.resize(6*SIDE*SIDE)
	var idx := 0
	for z in SIDE:
		for x in SIDE:
			var ix := cell.x*SIDE+x
			var iz := cell.y*SIDE+z
			var a := Vector3(ox+x*dx,sample_at(ix,iz),oz+z*dz)
			var b := Vector3(ox+(x+1)*dx,sample_at(ix+1,iz),oz+z*dz)
			var c := Vector3(ox+x*dx,sample_at(ix,iz+1),oz+(z+1)*dz)
			var d := Vector3(ox+(x+1)*dx,sample_at(ix+1,iz+1),oz+(z+1)*dz)
			faces[idx]=a; faces[idx+1]=b; faces[idx+2]=c
			faces[idx+3]=b; faces[idx+4]=d; faces[idx+5]=c
			idx += 6
	var tri := ConcavePolygonShape3D.new()
	tri.set_faces(faces)
	var part := CollisionShape3D.new()
	part.shape = tri
	# Vertices are already in the terrain body's shared world-local frame.
	add_child(part)
	return part

## Call synchronously before a teleport and on each physics tick. Two sectors of
## lead (>=1 km in the interior) also cover continuous movement in every direction.
func prepare_focus(foot: Vector3, vehicle: Vector3) -> void:
	var pair := [tile_at(foot),tile_at(vehicle)]
	if pair == _last_cells: return
	_last_cells = pair
	var wanted := {}
	for center: Vector2i in pair:
		for z in range(maxi(0,center.y-2),mini(ROWS,center.y+3)):
			for x in range(maxi(0,center.x-2),mini(COLS,center.x+3)):
				if _kind(z*COLS+x) != 0: wanted[Vector2i(x,z)] = true
	# Add before removal; no frame without support during a focus change.
	for cell: Vector2i in wanted:
		if not _support.has(cell): _support[cell] = _shape_for(cell)
	for cell: Vector2i in _support.keys():
		if not wanted.has(cell):
			var old: CollisionShape3D = _support[cell]
			_shape_cache[cell]=[old.shape,old.position]
			_shape_cache_order.append(cell)
			var limit:=12 if (OS.has_feature("mobile") or RuntimeFlags.args().has("--tomsk-t7-mobile-budget")) else 24
			while _shape_cache_order.size()>limit:_shape_cache.erase(_shape_cache_order.pop_front())
			remove_child(old)
			old.queue_free()
			_support.erase(cell)
	if _renderers.is_empty(): return
	if _t20_incremental:
		if _t20_visual_slots==null:_t20_visual_slots=load("res://game/world/tomsk/TomskT20TerrainSlots.gd").new()
		_t20_visual_slots.sync(self,_renderers,wanted,COLS,ROWS)
		return
	var counts := [0,0]
	for z in ROWS:
		for x in COLS:
			if _kind(z*COLS+x) != 1: continue
			var cell := Vector2i(x,z)
			var tier := int(wanted.has(cell))
			var origin := corner(cell)
			var mm: MultiMesh = _renderers[tier]
			mm.set_instance_transform(counts[tier],Transform3D(Basis.IDENTITY,Vector3(origin.x,0,origin.y)))
			mm.set_instance_custom_data(counts[tier],Color(float(x)/255,float(z)/255,0,1))
			counts[tier] += 1
	for tier in 2: _renderers[tier].visible_instance_count = counts[tier]
