extends Node3D
## Native-ready animation test course (Unbound 0.1.5). Original test_world.gd preserved.
## Small, original urban training district. Nine-cell resident ring; shared unit geometry
## and immutable materials/shapes. All obstacle coordinates use a floor top of y=0.
const SPAWN := Vector3(0, 0.12, 3)
const CELL_SIZE := 40.0
const GRID_RADIUS := 1
const RING_RADIUS := 1
# Collision layers: bit 1 static, 2 player, 4 practice, 8 props,
# 16 vehicles, 32 independently filtered wheel-support surface.
const STATIC_MASK := 1
const ROAD_SUPPORT_MASK := 32
const PREFETCH_SECONDS := 0.6

# Layer 1 is static world geometry. Layer 4 is for fictional practice feedback only.
class PracticeTarget extends StaticBody3D:
	var display: MeshInstance3D
	var normal_material: StandardMaterial3D
	var hit_materials: Array[StandardMaterial3D] = []
	var hit_count := 0
	var last_kind := 0
	var flash_time := 0.0
	func _ready() -> void:
		add_to_group("test_target")
		set_process(false)
	func on_test_hit(kind: int) -> void:
		hit_count += 1
		last_kind = kind
		flash_time = 0.24
		if is_instance_valid(display) and not hit_materials.is_empty():
			display.material_override = hit_materials[clampi(kind - 1, 0, hit_materials.size() - 1)]
		set_process(true)
	func _process(delta: float) -> void:
		flash_time -= delta
		if flash_time <= 0.0:
			if is_instance_valid(display):
				display.material_override = normal_material
			set_process(false)

const DISTRICT=preload("res://game/world/slice_district/district.gd")
const PALETTE=preload("res://game/world/slice_district/palette.gd")
var district:Node3D
var world_weather:=0
var world_detail:=2
var player: Node3D
var stream_focus: Node3D
var _forecast_cell := Vector2i(999,999)
var _weather_night := false
var _wetness := 0.0
var _rain_ratio := 0.0
var _local_rain := true
var target_nodes: Array[PracticeTarget] = []
var _cells: Dictionary = {}
# This fixed district has only nine actual road slabs. Keep the exact outer slab
# collision alive across visual cell culling so a struck prop never loses its floor.
# No architecture/visual instances are retained, and the central training cell
# is intentionally excluded from this cache.
var _retained_road_support: Dictionary = {}
var _desired: Dictionary = {}
var _pending: Array[Vector2i] = []
var _cell := Vector2i(999,999)
var _materials: Dictionary = {}
var _contacts := preload("YardContact.gd").new()
var _meshes: Dictionary = {}
var _shapes: Dictionary = {}
var _wedge_mesh: ArrayMesh
var _wedge_shape: ConvexPolygonShape3D
var _hit_materials: Array[StandardMaterial3D] = []
var _initialized := false
var _stream_hold := false
var _load_count := 0
var _unload_count := 0
var _peak_cells := 0
var _max_build_ms := 0.0
var _level_name := "Riverside Works · Dock District"
var _surface_textures: Array[Texture2D] = []

func setup(owner_player: Node3D, on_course := false) -> void:
	if _initialized:
		player = owner_player
		return
	player = owner_player
	stream_focus = owner_player
	_init_resources()
	district=DISTRICT.new();add_child(district);district.setup(player,on_course)
	district.cover.plaza = _meshes.plaza
	district.cover.dry_plaza = district.cover.plaza_tiles.duplicate()
	_meshes.plaza.material = district.cover.dry_plaza
	district.cover.setup_course(_meshes,_materials)
	_initialized = true
	if on_course:
		# The surrounding track already supplies the ground and wheel support.
		_build_cell(Vector2i.ZERO)
		set_process(false)
		return
	_cell = _get_cell(player.global_position) if is_instance_valid(player) else Vector2i.ZERO
	_forecast_cell = _cell
	_request_cells(_cell,_forecast_cell)
	# Load the initial neighbourhood synchronously (before play starts).
	while not _pending.is_empty():
		_build_cell(_pending.pop_front())
	set_process(true)

func set_stream_focus(actor: Node3D) -> void:
	# Ownership is supplied by the session; NULL falls back to the pedestrian.
	stream_focus = actor if is_instance_valid(actor) else player
	if is_instance_valid(district):district.watcher = stream_focus
	_forecast_cell = Vector2i(999,999)

func _focus_velocity(actor: Node3D) -> Vector3:
	if actor is CharacterBody3D:return actor.velocity
	if actor is RigidBody3D:return actor.linear_velocity
	return Vector3.ZERO

func _process(_delta: float) -> void:
	if not _initialized or _stream_hold: return
	var owner := stream_focus if is_instance_valid(stream_focus) else player
	if not is_instance_valid(owner):return
	var current := _get_cell(owner.global_position)
	var forecast := _get_cell(owner.global_position + _focus_velocity(owner)*PREFETCH_SECONDS)
	if current != _cell or forecast != _forecast_cell:
		_cell = current
		_forecast_cell = forecast
		_request_cells(current,forecast)
		# Current floor must exist before the following simulation step. A
		# forecast ring is loaded incrementally and bounded by map limits.
		if not _cells.has(current):
			_pending.erase(current)
			_build_cell(current)
	if not _pending.is_empty():
		_build_cell(_pending.pop_front())

func prepare_spawn() -> Vector3:
	# Synchronously install central neighbourhood and hold focus while the parent
	# waits for PhysicsServer to publish its static bodies. No player mutation.
	if not _initialized:
		setup(player)
	_stream_hold = true
	_cell = Vector2i.ZERO
	_forecast_cell = _cell
	_request_cells(_cell,_forecast_cell)
	while not _pending.is_empty():
		_build_cell(_pending.pop_front())
	return SPAWN

func resume_streaming() -> void:
	# Parent moves player to the verified spawn first, then releases the hold.
	_stream_hold = false

func _get_cell(pos: Vector3) -> Vector2i:
	return Vector2i(clampi(floori((pos.x + CELL_SIZE * 0.5) / CELL_SIZE), -GRID_RADIUS, GRID_RADIUS),
		clampi(floori((pos.z + CELL_SIZE * 0.5) / CELL_SIZE), -GRID_RADIUS, GRID_RADIUS))

func _request_cells(center: Vector2i, forecast: Vector2i) -> void:
	_desired.clear()
	for c in [center,forecast]:
		for z in range(c.y-RING_RADIUS,c.y+RING_RADIUS+1):
			for x in range(c.x-RING_RADIUS,c.x+RING_RADIUS+1):
				if absi(x) <= GRID_RADIUS and absi(z) <= GRID_RADIUS:
					_desired[Vector2i(x,z)] = true
	# Detach stale cells before adding new ones; never exceed the nine-cell ring.
	for id in _cells.keys():
		if not _desired.has(id):
			var item: Dictionary = _cells[id]
			var node: Node3D = item.node
			for t in item.targets: target_nodes.erase(t)
			if id != Vector2i.ZERO:
				var slab := node.get_node("RoadSupport") as StaticBody3D
				slab.reparent(self,true)
				slab.name = "RetainedRoadSupport_%d_%d" % [id.x,id.y]
				_retained_road_support[id] = slab
			remove_child(node)
			node.queue_free()
			_cells.erase(id)
			_unload_count += 1
	_pending.clear()
	for id in _desired:
		if not _cells.has(id): _pending.append(id)
	_pending.sort_custom(func(a: Vector2i,b: Vector2i) -> bool:
		var da := mini((a-center).length_squared(),(a-forecast).length_squared())
		var db := mini((b-center).length_squared(),(b-forecast).length_squared())
		return da < db or (da == db and (a.y < b.y or (a.y == b.y and a.x < b.x))))

func get_stats() -> Dictionary:
	var geometry := 0
	var mesh_instances := 0
	var collisions := 0
	for entry in _cells.values():
		geometry += int(entry.geometry)
		mesh_instances += int(entry.instances)
		collisions += int(entry.shapes)
	return {
		"level": _level_name, "district_batches":district.batches, "district_instances":district.pieces, "district_shapes":district.touches, "loose_props":district.props, "resident_cells": _cells.size(),
		"registered_cells": (GRID_RADIUS * 2 + 1) * (GRID_RADIUS * 2 + 1),
		"retained_road_slabs":_retained_road_support.size(),"physical_road_slabs":_cells.size()+_retained_road_support.size(),
		"pending_cells": _pending.size(), "peak_resident_cells": _peak_cells,
		"geometry_nodes": geometry, "logical_mesh_instances": mesh_instances,
		"collision_shapes": collisions, "shared_meshes": _meshes.size()+1,
		"shared_shapes": _shapes.size()+1, "shared_materials": _materials.size(),
		"player_cell": [_cell.x,_cell.y], "forecast_cell": [_forecast_cell.x,_forecast_cell.y], "loaded_total": _load_count,
		"unloaded_total": _unload_count, "max_cell_build_ms": _max_build_ms,
		"practice_targets": target_nodes.size()
	}

func _mat(key: String, color: Color, roughness: float=0.85, emission: float=0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = key
	m.albedo_color = color
	m.roughness = roughness
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission
	_materials[key] = m
	return m

# Original, tileable single-channel detail. Generated once, no external art or
# high-frequency shader noise. Shared 128px mipmapped textures keep memory small.
func _surface_texture(seed_value: int, rough: float) -> ImageTexture:
	var img := Image.create_empty(128,128,false,Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var coarse: Array[float] = []
	for i in range(64): coarse.append(rng.randf_range(-1,1))
	for y in range(128):
		for x in range(128):
			var gx := float(x)/16.0
			var gy := float(y)/16.0
			var ix:=floori(gx)%8; var iy:=floori(gy)%8
			var tx:=smoothstep(0.0,1.0,gx-floorf(gx)); var ty:=smoothstep(0.0,1.0,gy-floorf(gy))
			var v:=lerpf(lerpf(coarse[iy*8+ix],coarse[iy*8+(ix+1)%8],tx),lerpf(coarse[((iy+1)%8)*8+ix],coarse[((iy+1)%8)*8+(ix+1)%8],tx),ty)
			var luminance:=clampf(0.90+v*rough*0.55+rng.randf_range(-rough,rough)*0.45,0.64,1.0)
			img.set_pixel(x,y,Color(luminance,luminance,luminance))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

func _apply_surface(key: String, tex: Texture2D, repeats: float) -> void:
	var mat: StandardMaterial3D = _materials[key]
	mat.albedo_texture = tex
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3.ONE*repeats
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	mat.texture_repeat = true

func _init_resources() -> void:
	# Quiet warm-concrete/brick industrial palette with desaturated blue-green
	# course landmarks and restrained yellow edge paint.
	_mat("ground",Color("#8e9694")); _mat("plaza",Color("#c1bbad"))
	_mat("walk",Color("#d1c9b8")); _mat("road",Color("#606b70"))
	_mat("track",Color("#798c8b")); _mat("line",Color("#e4dabe")); _mat("white",Color("#f1f0e2"))
	_mat("joint",Color("#a9a69c")); _mat("concrete",Color("#a2aca9")); _mat("sand",Color("#b9aa90"))
	_mat("brick",Color("#a4765e")); _mat("facade",Color("#d6c6ab"))
	_mat("blue",Color("#789197")); _mat("frame",Color("#34494f"))
	_mat("glass",Color("#72939d"),0.35); _mat("darkglass",Color("#455e63"),0.38)
	_mat("roof",Color("#5c7072")); _mat("rail",Color("#44585a"),0.58)
	_mat("green",Color("#6f884f")); _mat("green_dark",Color("#526f44"))
	_mat("soil",Color("#7e7960")); _mat("trunk",Color("#71634d")); _mat("stripe",Color("#deb65e"))
	_mat("vault",Color("#658d89")); _mat("mantle",Color("#7295a1")); _mat("climb",Color("#507782"))
	_mat("reject",Color("#a66e54")); _mat("target",Color("#d6aa59"))
	_mat("target_base",Color("#42616d")); _mat("hit1",Color("#f3f5cb"),0.65,0.65)
	_mat("hit2",Color("#91d8ff"),0.65,0.65); _mat("hit3",Color("#f4aa88"),0.65,0.65)
	_hit_materials = [_materials.hit1,_materials.hit2,_materials.hit3]
	# Four photoscanned CC0 material sets, consistently scaled in world metres.
	for k in ["plaza","walk"]: _materials[k]=PALETTE.photo("pavers",Color("#cfcbba"),.52,.62)
	for k in ["concrete","track","vault","climb","mantle","reject","sand","facade","blue","ground"]:
		var col:Color=_materials[k].albedo_color
		_materials[k]=PALETTE.photo("concrete",col.lerp(Color.WHITE,.23),.58,.53)
	_materials.brick=PALETTE.photo("brick",Color("#dfcbb1"),.40,.64)
	_materials.road=PALETTE.photo("asphalt",Color("#b1b1b4"),.29,.55)
	for key in _materials.keys():
		var mesh := BoxMesh.new()
		mesh.size = Vector3.ONE
		mesh.material = _materials[key]
		_meshes[key] = mesh
	# Shared faceted genuinely rounded vegetation/lamps, rather than stacked boxes.
	var cylinder:=CylinderMesh.new()
	cylinder.top_radius=0.5; cylinder.bottom_radius=0.5; cylinder.height=1.0
	cylinder.radial_segments=10; cylinder.rings=1; cylinder.material=_materials.trunk
	_meshes["trunk"]=cylinder
	for key in ["green","green_dark"]:
		var crown:=SphereMesh.new()
		crown.radius=0.5; crown.height=1.0; crown.radial_segments=9; crown.rings=4
		crown.material=_materials[key]
		_meshes[key]=crown
	# Shared wedge mesh/shape (4m wide, 4m run, 1.2m high). The walk surface
	# rises towards -Z, with an actual inclined collision plane.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var a:=Vector3(-2,0,2); var b:=Vector3(2,0,2)
	var c:=Vector3(-2,0,-2); var d:=Vector3(2,0,-2)
	var e:=Vector3(-2,1.2,-2); var f:=Vector3(2,1.2,-2)
	# Godot clockwise front faces. Each projection has a nondegenerate UV basis.
	st.set_smooth_group(-1)
	var faces := [a,e,f,a,f,b,c,d,f,c,f,e,a,c,e,b,f,d,a,b,d,a,d,c]
	for i in range(faces.size()):
		var point: Vector3 = faces[i]
		if i >= 6 and i < 12:
			st.set_uv(Vector2(point.x, -point.y))
		elif i >= 12 and i < 18:
			st.set_uv(Vector2(point.z, -point.y))
		else:
			st.set_uv(Vector2(point.x, point.z))
		st.add_vertex(point)
	st.generate_normals()
	st.generate_tangents()
	_wedge_mesh = st.commit()
	_wedge_mesh.surface_set_material(0,_materials.concrete)
	_wedge_shape = ConvexPolygonShape3D.new()
	_wedge_shape.points = PackedVector3Array([a,b,c,d,e,f])
	# Precache the two perimeter collision shapes so streaming never allocates resources.
	for size in [Vector3(0.3,2.6,40),Vector3(40,2.6,0.3)]:
		var shape := BoxShape3D.new(); shape.size=size; _shapes[size]=shape

func _build_cell(id: Vector2i) -> void:
	if _cells.has(id): return
	var start := Time.get_ticks_usec()
	var cell := Node3D.new()
	cell.name = "Cell_%d_%d" % [id.x,id.y]
	cell.position = Vector3(id.x * CELL_SIZE,0,id.y * CELL_SIZE)
	add_child(cell)
	var body := StaticBody3D.new()
	body.name = "StaticCollisions"; body.collision_layer = 1; body.collision_mask = 0
	cell.add_child(body)
	var road: StaticBody3D
	var reuse_slab := _retained_road_support.has(id)
	if reuse_slab:
		road = _retained_road_support[id]
		_retained_road_support.erase(id)
		road.reparent(cell,true)
		road.name = "RoadSupport"
	else:
		road = StaticBody3D.new()
		road.name = "RoadSupport";road.collision_layer = STATIC_MASK|ROAD_SUPPORT_MASK;road.collision_mask=0
		road.set_meta("surface","dry")
		cell.add_child(road)
	var batch: Dictionary = {}
	var targets: Array = []
	# Shared unit box, exactly abutting floor slabs. Collision top y=0.
	_box(batch,road,"plaza" if id == Vector2i.ZERO else "road",Vector3(0,-0.2,0),Vector3(CELL_SIZE,0.4,CELL_SIZE),not reuse_slab)
	if id == Vector2i.ZERO:
		_training(batch,body,cell,targets,road)
		_contacts.bake(batch,targets,district.cover.footprints)
		district.cover.bind_contacts(_contacts.mask)
	var logical := 0
	var batches := 0
	for key in batch.keys():
		var transforms: Array = batch[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _meshes[key]
		mm.instance_count = transforms.size()
		for i in range(transforms.size()): mm.set_instance_transform(i,transforms[i])
		var inst := MultiMeshInstance3D.new()
		inst.name = key; inst.multimesh = mm
		if "--capture-layout" in OS.get_cmdline_user_args():inst.set_meta("qa_cpu_layout",transforms)
		cell.add_child(inst)
		logical += transforms.size()
		batches += 1
	var extra := 0
	for child in cell.get_children():
		if child is MeshInstance3D or child is Label3D: extra += 1
	for target in targets:
		for child in target.get_children():
			if child is MeshInstance3D: extra += 1
	_cells[id] = {"node":cell,"geometry":batches+extra,"instances":logical+extra,
		"shapes":body.get_child_count()+road.get_child_count()+targets.size(),"targets":targets}
	_load_count += 1
	_peak_cells = maxi(_peak_cells,_cells.size())
	_max_build_ms = maxf(_max_build_ms,(Time.get_ticks_usec()-start)/1000.0)

func _box(batch: Dictionary, body: StaticBody3D, key: String, center: Vector3, size: Vector3, solid: bool=false) -> void:
	if not batch.has(key): batch[key] = []
	batch[key].append(Transform3D(Basis.from_scale(size),center))
	if solid: _collider(body,center,size)

func _collider(body: StaticBody3D,center:Vector3,size:Vector3) -> void:
	var shape: BoxShape3D
	if _shapes.has(size): shape = _shapes[size]
	else:
		shape = BoxShape3D.new(); shape.size = size; _shapes[size] = shape
	var collider := CollisionShape3D.new()
	collider.shape = shape; collider.position = center
	body.add_child(collider)

func _visual_rotated(batch: Dictionary, key: String, center: Vector3, size: Vector3, yaw: float) -> void:
	if not batch.has(key): batch[key] = []
	batch[key].append(Transform3D(Basis(Vector3.UP,yaw).scaled_local(size),center))

func _building(batch: Dictionary, body: StaticBody3D, x: float, z: float, sx: float, sz: float, h: float, wall: String) -> void:
	_box(batch,body,wall,Vector3(x,h/2,z),Vector3(sx,h,sz),true)
	# Roof cap, lighter foundation and horizontal façade bands create clear massing.
	_box(batch,body,"roof",Vector3(x,h+0.12,z),Vector3(sx+0.30,0.24,sz+0.30))
	_box(batch,body,"concrete",Vector3(x,0.26,z),Vector3(sx+0.10,0.32,sz+0.10))
	var count_x := maxi(2,floori(sx/2.5))
	var count_z := maxi(2,floori(sz/2.5))
	var floors:=floori(h/2.8)
	for level in range(floors):
		var y := 1.65+level*2.7
		for side in [-1,1]:
			# Narrow sills and floor trim extend across whole facade rather than
			# adding a separate object to every window.
			_box(batch,body,"concrete",Vector3(x,y-0.90,z+side*(sz/2+0.035)),Vector3(sx+0.12,0.11,0.12))
			_box(batch,body,"concrete",Vector3(x+side*(sx/2+0.035),y-0.90,z),Vector3(0.12,0.11,sz+0.12))
			for i in range(count_x):
				var wx := x-sx/2+(i+0.5)*sx/count_x
				var entry:bool=level==0 and i==count_x/2 and side==1
				var wy:=1.22 if entry else y
				var ht:=2.40 if entry else 1.70
				_box(batch,body,"frame",Vector3(wx,wy,z+side*(sz/2+0.045)),Vector3(1.38,ht,0.12))
				_box(batch,body,"darkglass" if entry or (i+level)%3==0 else "glass",Vector3(wx,wy,z+side*(sz/2+0.116)),Vector3(1.19,ht-0.20,0.025))
				if entry:
					_box(batch,body,"roof",Vector3(wx,2.52,z+sz/2+0.36),Vector3(1.85,0.14,0.72))
			for i in range(count_z):
				var wz := z-sz/2+(i+0.5)*sz/count_z
				_box(batch,body,"frame",Vector3(x+side*(sx/2+0.045),y,wz),Vector3(0.12,1.70,1.38))
				_box(batch,body,"glass" if (i+level)%3!=0 else "darkglass",Vector3(x+side*(sx/2+0.116),y,wz),Vector3(0.025,1.50,1.19))
	# Roof parapet and contrasting vertical edge strips. No exaggerated geometry.
	for side in [-1,1]:
		_box(batch,body,"concrete",Vector3(x+side*(sx/2-0.13),h+0.30,z),Vector3(0.25,0.32,sz))
		_box(batch,body,"concrete",Vector3(x,h+0.30,z+side*(sz/2-0.13)),Vector3(sx-0.45,0.32,0.25))

func _tree(batch: Dictionary, body: StaticBody3D, x: float, z: float) -> void:
	_box(batch,body,"trunk",Vector3(x,1.05,z),Vector3(0.24,2.1,0.24),true)
	_box(batch,body,"green_dark",Vector3(x,2.25,z),Vector3(1.8,1.55,1.55))
	_box(batch,body,"green",Vector3(x-0.42,2.88,z+0.23),Vector3(1.50,1.18,1.30))
	_box(batch,body,"green",Vector3(x+0.52,2.75,z-0.27),Vector3(1.55,1.46,1.42))
	_box(batch,body,"green_dark",Vector3(x+0.06,3.35,z+0.08),Vector3(1.3,1.12,1.2))

func _planter(batch: Dictionary, body: StaticBody3D, x: float, z: float, length: float=2.2) -> void:
	_box(batch,body,"concrete",Vector3(x,0.22,z),Vector3(length,0.44,1.05),true)
	_box(batch,body,"soil",Vector3(x,0.441,z),Vector3(length-0.14,0.025,0.91))
	for i in [-1.0,0.0,1.0]:
		_box(batch,body,"green_dark",Vector3(x+i*length/3.5,0.66,z),Vector3(0.72,0.42,0.72))

func _lamp(batch: Dictionary, body: StaticBody3D, x: float, z: float, inward: float) -> void:
	_box(batch,body,"rail",Vector3(x,1.72,z),Vector3(0.115,3.44,0.115),true)
	_box(batch,body,"rail",Vector3(x+inward*0.42,3.40,z),Vector3(0.84,0.095,0.095))
	_box(batch,body,"frame",Vector3(x+inward*0.83,3.38,z),Vector3(0.35,0.14,0.42))
	_box(batch,body,"white",Vector3(x+inward*0.83,3.302,z),Vector3(0.29,0.025,0.35))

func add_street_samples(practice: Node3D) -> void:
	# Earlier street kit, displayed alongside the current Riverside models.
	var body := StaticBody3D.new()
	body.name = "StreetSamples"
	body.collision_layer = STATIC_MASK
	body.collision_mask = 0
	practice.add_child(body)
	var batch := {}
	_planter(batch,body,-27,-6)
	_lamp(batch,body,-30,-6,1)
	_tree(batch,body,-30,-12)
	for key in batch:
		for pose:Transform3D in batch[key]:
			var visual := MeshInstance3D.new()
			visual.mesh = _meshes[key]
			visual.transform = pose
			body.add_child(visual)
	practice.label("Клумба",Vector3(-27,1.35,-6),.004,16)
	practice.label("Столб",Vector3(-30,2,-6),.004,16)

func _street(batch: Dictionary, body: StaticBody3D, id: Vector2i) -> void:
	# Two traversable streets cross every cell; curb is paint rather than a collision seam.
	_box(batch,body,"road",Vector3(0,0.005,0),Vector3(10,0.01,40))
	_box(batch,body,"road",Vector3(0,0.006,0),Vector3(40,0.012,10))
	for sign in [-1,1]:
		# Sidewalk sections stop at intersecting road rather than crossing it.
		for section in [-13.0,13.0]:
			_box(batch,body,"walk",Vector3(sign*6.2,0.009,section),Vector3(2.3,0.018,14))
			_box(batch,body,"walk",Vector3(section,0.009,sign*6.2),Vector3(14,0.018,2.3))
		for t in [-12.5,12.5]:
			_box(batch,body,"line",Vector3(sign*4.85,0.018,t),Vector3(0.11,0.018,15.0))
			_box(batch,body,"line",Vector3(t,0.018,sign*4.85),Vector3(15.0,0.018,0.11))
	for i in range(-3,4):
		if i != 0:
			_box(batch,body,"line",Vector3(0,0.015,i*5.5),Vector3(0.13,0.012,2.5))
			_box(batch,body,"line",Vector3(i*5.5,0.015,0),Vector3(2.5,0.012,0.13))
	var variant := posmod(id.x*3+id.y*5,3)
	for x in [-1,1]:
		for z in [-1,1]:
			var h := 5.7 if posmod(x+z+variant,3)==0 else 8.3
			_building(batch,body,x*13.4,z*13.3,9.0,9.1,h,"brick" if posmod(x+z+variant,2)==0 else "facade")
	for x in [-8.0,8.0]:
		for z in [-9.0,9.0]:
			_tree(batch,body,x,z)
		_lamp(batch,body,x,14.4,-signf(x))

func _sign(cell: Node3D,text: String,pos: Vector3, scale_px: float=0.008, ground: bool=false) -> void:
	# Fixed signs on the physical surface, never large floating billboards.
	var label := Label3D.new()
	label.text = text
	label.position = pos
	label.font_size = 58
	label.pixel_size = scale_px
	label.shaded = true
	label.modulate = Color("#eee8d7")
	label.outline_size = 0
	label.outline_modulate = Color("#283f43")
	label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	label.no_depth_test = false
	if ground: label.rotation.x=-PI/2
	cell.add_child(label)

func _arrow(batch: Dictionary, body: StaticBody3D, x: float, z: float, h:float=0.027) -> void:
	_box(batch,body,"white",Vector3(x,h,z+0.24),Vector3(0.13,0.02,0.60))
	_visual_rotated(batch,"white",Vector3(x-0.15,h,z-0.18),Vector3(0.12,0.02,0.42),-PI/4)
	_visual_rotated(batch,"white",Vector3(x+0.15,h,z-0.18),Vector3(0.12,0.02,0.42),PI/4)

func _obstacle(batch: Dictionary,body: StaticBody3D,cell:Node3D,key:String,center:Vector2,size:Vector3,tag:String) -> void:
	_collider(body,Vector3(center.x,size.y*0.5,center.y),size)
	# Continuous concrete lip exactly matches the physical landing surface.
	# The two visible pieces share a seam, without overlapping faces.
	var cap := 0.045
	_box(batch,body,key,Vector3(center.x,(size.y-cap)*0.5,center.y),Vector3(size.x,size.y-cap,size.z))
	_box(batch,body,"concrete",Vector3(center.x,size.y-cap*0.5,center.y),Vector3(size.x,cap,size.z))
	_box(batch,body,"stripe",Vector3(center.x,size.y-0.075,center.y+size.z*0.5+0.006),Vector3(size.x-0.05,0.10,0.012))
	_box(batch,body,"stripe",Vector3(center.x,size.y-0.075,center.y-size.z*0.5-0.006),Vector3(size.x-0.05,0.10,0.012))
	for side in [-1,1]:
		_box(batch,body,"stripe",Vector3(center.x+side*(size.x*0.5+0.006),size.y-0.075,center.y),Vector3(0.012,0.10,size.z-0.05))
	# Fitted steel corner guards end below the actual catch lip. Shallow stencil
	# backing, anchor heads and skirting break up tall cast surfaces without
	# introducing an unseen shelf in front of the hand targets.
	for side in [-1,1]:
		var px:float=center.x+side*(size.x*.5-.07)
		_box(batch,body,"frame",Vector3(px,size.y*.42,center.y+size.z*.5+.008),Vector3(.066,size.y*.68,.014))
		for y in [.21,.66]:_box(batch,body,"roof",Vector3(px,size.y*y,center.y+size.z*.5+.02),Vector3(.039,.039,.015))
	_box(batch,body,"frame",Vector3(center.x,.062,center.y+size.z*.5+.003),Vector3(size.x*.95,.075,.006))
	_sign(cell,tag,Vector3(center.x,size.y*0.52,center.y+size.z*0.5+0.008),minf(0.0058,(size.x-0.44)/(tag.length()*34.0)))

func _training(batch: Dictionary, body: StaticBody3D, cell: Node3D, targets: Array, road: StaticBody3D) -> void:
	# Clearly structured 40 m yard. Spawn (0,0,3) faces the low barrier; all
	# parkour levels have broad walkable approach/bypass and visible edges.
	_box(batch,body,"track",Vector3(0,0.012,-4.1),Vector3(5.5,0.022,22.0))
	for x in [-2.7,2.7]:
		_box(batch,body,"white",Vector3(x,0.026,-4.1),Vector3(0.10,0.013,22.0))
	for x in [-13.0,-6.5,6.5,13.0]:
		_box(batch,body,"joint",Vector3(x,0.012,-3.0),Vector3(0.055,0.012,27.0))
	for z in [-15.5,-11.5,-7.5,-3.5,0.5,4.5,8.5]:
		for x in [-9.75,9.75]:
			_box(batch,body,"joint",Vector3(x,0.012,z),Vector3(6.5,0.012,0.055))
	for z in [6.8,4.5,0.2,-4.1,-9.6]:
		_arrow(batch,body,0.0,z)
	# Source-aligned real geometry for publisher SafetyVault / 1m / 2m.
	_obstacle(batch,body,cell,"vault",Vector2(0,-1.7),Vector3(3.2,1.10,0.64),"01   /   VAULT")
	_obstacle(batch,body,cell,"mantle",Vector2(0,-6.8),Vector3(3.7,1.0,2.0),"02   /   DECK")
	_obstacle(batch,body,cell,"climb",Vector2(0,-13.7),Vector3(4.4,2.0,3.2),"03   /   LOADING")
	# Preserve the original real 2.5m-return staircase as a rear practice deck,
	# reached by two 25cm steps from the native 2m landing.
	_box(batch,body,"concrete",Vector3(0,1.125,-13.925),Vector3(4.4,2.25,0.35),true)
	_box(batch,body,"concrete",Vector3(0,1.25,-14.70),Vector3(4.4,2.5,1.20),true)
	# Low-profile descent on the right, attached to the platform's rear half.
	# Every tread has its own real collider, and remains clear above and in front.
	for i in range(9):
		var h:=2.25-float(i)*0.25
		var sx:=2.2+0.225+float(i)*0.45
		_box(batch,body,"concrete",Vector3(sx,h*0.5,-14.45),Vector3(0.45,h,1.60),true)
		_box(batch,body,"white",Vector3(sx+0.16,h+0.005,-14.45),Vector3(0.055,0.012,1.55))
	_sign(cell,"EXIT",Vector3(6.8,0.035,-14.45),0.009,true)
	_sign(cell,"03",Vector3(0,0.034,-10.65),0.014,true)
	_sign(cell,"02",Vector3(0,0.034,-4.85),0.014,true)
	_sign(cell,"01",Vector3(0,0.034,1.0),0.014,true)
	# Left-side practice terrain; genuine free approach to steps/ramp.
	for i in range(4):
		var h := (i+1)*0.25
		_box(batch,body,"concrete",Vector3(-10,h/2,-1-i*0.68),Vector3(3,h,0.68),true)
		_box(batch,body,"white",Vector3(-10,h+0.006,-0.72-i*0.68),Vector3(2.95,0.012,0.065))
	# Flat landing has space to stop and turn without stepping off the back.
	# Visible and physical tread surfaces remain identical.
	_box(batch,body,"concrete",Vector3(-10,0.5,-4.115),Vector3(3,1.0,1.47),true)
	_box(batch,body,"stripe",Vector3(-10,1.006,-4.81),Vector3(2.94,0.012,0.055))
	_sign(cell,"TURN",Vector3(-10,1.034,-4.10),0.008,true)
	_sign(cell,"STEPS",Vector3(-10,0.035,0.15),0.009,true)
	var ramp:=MeshInstance3D.new()
	ramp.name="PracticeRamp"; ramp.mesh=_wedge_mesh; ramp.position=Vector3(-10,0,-8)
	cell.add_child(ramp)
	var ramp_collision:=CollisionShape3D.new()
	ramp_collision.shape=_wedge_shape; ramp_collision.position=ramp.position
	road.add_child(ramp_collision)
	_box(batch,body,"concrete",Vector3(-10,0.6,-11.5),Vector3(4,1.2,3.0),true)
	_box(batch,body,"stripe",Vector3(-10,1.21,-11.5),Vector3(4.0,0.02,0.12))
	_sign(cell,"RAMP",Vector3(-10,0.035,-5.15),0.009,true)
	# Airborne catch branch, beyond a standing reach but within jump-assisted
	# reach. Its broad landing is independent of the adjacent walking route.
	_obstacle(batch,body,cell,"climb",Vector2(-5.8,-5.9),Vector3(2.8,3.0,2.0),"04   /   HIGH BAY")
	_box(batch,body,"track",Vector3(-5.8,0.014,-2.8),Vector3(3.0,0.022,4.0))
	for x in [-7.25,-4.35]:
		_box(batch,body,"white",Vector3(x,0.028,-2.8),Vector3(0.07,0.013,4.0))
	for z in [-0.9,-2.2,-3.7]: _arrow(batch,body,-5.8,z,0.031)
	_sign(cell,"04",Vector3(-5.8,0.04,-1.45),0.013,true)
	# Preserve the accepted native 2 m branch, and add two further
	# standing-climb heights. Taller geometry is separate, not a resized
	# accepted obstacle. The 3 m jump-grab remains on the opposite side.
	_obstacle(batch,body,cell,"climb",Vector2(5.6,-.3),Vector3(2.8,2.50,2.0),"05  CLIMB 2.5m")
	_obstacle(batch,body,cell,"climb",Vector2(10.4,-3.0),Vector3(2.8,2.60,2.0),"06  CLIMB 2.6m")
	_obstacle(batch,body,cell,"climb",Vector2(5.6,-5.7),Vector3(2.8,2.0,2.0),"04  2m JUMP + CLIMB")
	for i in range(7):
		var h2:=1.75-float(i)*0.25
		_box(batch,body,"concrete",Vector3(5.6,h2*.5,-6.9-float(i)*.40),Vector3(2.2,h2,.40),true)
	_sign(cell,"04",Vector3(5.6,.04,-2.5),.013,true)
	# Full real steps down at the rear (no ramp hidden below the artwork).
	for i in range(11):
		var h:=2.75-float(i)*0.25
		var sz:=-7.10-float(i)*0.40
		_box(batch,body,"concrete",Vector3(-5.8,h*0.5,sz),Vector3(2.2,h,0.40),true)
		_box(batch,body,"white",Vector3(-5.8,h+0.006,sz-0.155),Vector3(2.14,0.012,0.055))
	# EXIT marking on the actual lowest tread; the adjacent blocked approach stays clear.
	_sign(cell,"EXIT",Vector3(-5.8,0.285,-11.08),0.0045,true)
	# Same edge, two approach heights. The middle/right lane remains level.
	# There is no intrinsic "reject" classification in the reach solver.
	_obstacle(batch,body,cell,"climb",Vector2(10.4,-15.0),Vector3(3.0,3.45,1.5),"07   /   QUAY WALL")
	# A short staged curb on the left permits a +0.50 m launch; a grounded
	# approach on the right remains available as the negative control.
	for tier in [[0.,.17,.55],[-.68,.34,.81],[-2.08,.50,1.99]]:
		var h:float=tier[1]
		_box(batch,body,"concrete",Vector3(9.38,h*.5,-10.65+float(tier[0])),Vector3(1.02,h,float(tier[2])),true)
	_sign(cell,"+0.50",Vector3(9.38,.526,-12.63),.007,true)
	_obstacle(batch,body,cell,"reject",Vector2(-5.8,-13.9),Vector3(2.5,1.25,2.0),"BLOCKED")
	for side in [-1,1]:
		_box(batch,body,"frame",Vector3(-5.8+side*1.35,1.175,-14.2),Vector3(0.12,2.35,0.16),true)
	# Set the overhead fixture back: the first top ray sees the 1.25m ledge,
	# but a full body would intersect the overhead slab near the destination.
	# Its own 3.1m top is beyond the high-climb cap.
	_box(batch,body,"roof",Vector3(-5.8,2.60,-14.35),Vector3(2.86,1.0,1.38),true)
	# Abstract feedback plates and a discrete floor marking, not floating UI.
	_sign(cell,"PRACTICE",Vector3(10,0.035,-5.7),0.011,true)
	for i in range(3):
		_create_target(cell,targets,Vector3(7.5+i*2.5,0,-8.0-0.8*i))
	# Local workshop structures are now fully bespoke district buildings.
	# Entry mark + original yard name on ground. Spawn remains entirely clear.
	_box(batch,body,"vault",Vector3(0,0.025,3.0),Vector3(2.0,0.018,1.6))
	_arrow(batch,body,0.0,3.0,0.049)
	_sign(cell,"RIVERSIDE   /   GOODS YARD",Vector3(0,0.042,5.65),0.013,true)

func _create_target(cell: Node3D, targets: Array, pos: Vector3) -> void:
	var target := PracticeTarget.new()
	target.name = "PracticeTile_%d" % targets.size()
	target.position = pos
	target.collision_layer = 4; target.collision_mask = 0
	cell.add_child(target)
	# Simple small square feedback plate and its stand: purely fictional props.
	for info in [["target_base",Vector3(0,0.20,0),Vector3(0.55,0.40,0.45)],
		["target_base",Vector3(0,0.75,0),Vector3(0.16,0.72,0.16)],
		["target",Vector3(0,1.36,0),Vector3(0.76,0.76,0.14)]]:
		var mesh:=MeshInstance3D.new()
		mesh.mesh=_meshes[info[0]]
		mesh.position=info[1]; mesh.scale=info[2]
		target.add_child(mesh)
		if info[0] == "target": target.display=mesh
	target.normal_material=_materials.target
	target.hit_materials=_hit_materials
	var shape := CollisionShape3D.new()
	var shape_size := Vector3(0.76,0.76,0.2)
	if not _shapes.has(shape_size):
		var s:=BoxShape3D.new(); s.size=shape_size; _shapes[shape_size]=s
	shape.shape=_shapes[shape_size]
	shape.position=Vector3(0,1.36,0)
	target.add_child(shape)
	targets.append(target); target_nodes.append(target)

func get_vehicle_spawn()->Transform3D:
	return Transform3D(Basis(Vector3.UP,-PI/2),Vector3(4,.12,12))
func set_density(v:int)->void:
	if is_instance_valid(district):district.set_density(v)
func set_detail_level(v:int)->void:
	world_detail=clampi(v,0,2)
	for key in _materials:
		if _materials[key].normal_texture != null:
			PALETTE.set_detail(_materials[key], world_detail)
	if is_instance_valid(district):district.set_detail_level(v)
func set_weather_mode(v:int)->void:
	world_weather=clampi(v,0,2)
	apply_weather_state(world_weather == 1,1.0 if world_weather==2 else 0.0,1.0 if world_weather==2 else 0.0,true)

func apply_weather_state(night:bool,wetness:float,rain_ratio:float,local_rain:bool=false)->void:
	# New host owns world environment and global precipitation. District
	# keeps its actual local fixtures and photo materials; local rain optional.
	_weather_night=night;_wetness=clampf(wetness,0.0,1.0);_rain_ratio=clampf(rain_ratio,0.0,1.0);_local_rain=local_rain
	if _initialized:
		PALETTE.wet_asphalt(_materials.road, _wetness)
		for key in ["plaza", "walk"]:
			PALETTE.wet_pavers(_materials[key], _wetness)
		if is_instance_valid(district):district.apply_weather_state(_weather_night,_wetness,_rain_ratio,_local_rain)
func set_lamps_enabled(v:bool)->void:
	if is_instance_valid(district):district.set_lamps_enabled(v)
func set_effects_enabled(v:bool)->void:
	if is_instance_valid(district):district.set_effects_enabled(v)

# Car visuals are owned by the new repository's vehicle module.
# Compatibility for the migrated host; no dependency on the old mock car.
func get_vehicle_visual()->Node3D:
	return null

func set_weather_state(night:bool,rain:float,wet:float,_quality:int)->void:
	apply_weather_state(night,wet,rain,false)
