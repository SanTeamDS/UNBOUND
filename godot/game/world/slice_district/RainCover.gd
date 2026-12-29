extends RefCounted

# A single world-space roof height field for falling drops, paving and walls.
const SIZE := Vector2i(768,512)
const SCALE := 8.0
var image := Image.create_empty(SIZE.x,SIZE.y,false,Image.FORMAT_R8)
var texture: ImageTexture
var paving: Array[MultiMeshInstance3D] = []
var plaza: BoxMesh
var dry_plaza: ShaderMaterial
var runway: ShaderMaterial
var blocks: Array[ShaderMaterial] = []
var plaza_tiles: ShaderMaterial
var tiles := ShaderMaterial.new()

func add(pose: Transform3D, size: Vector2) -> void:
	var center := Vector2(pose.origin.x,pose.origin.z)*SCALE+Vector2(SIZE)*0.5
	var span := (pose.basis.x*size.x).abs() + (pose.basis.z*size.y).abs()
	var extent := Vector2(span.x,span.z)*SCALE
	image.fill_rect(Rect2i(Vector2i((center-extent*0.5).round()),Vector2i(extent.round())),
			Color(pose.origin.y/4.0,0,0))

var footprints: Array[Rect2] = []

# Axis-aligned bounds of permanent plinths, tree frames and street furniture.
func footprint(pose: Transform3D, size: Vector3) -> void:
	var span := (pose.basis.x*size.x).abs() + (pose.basis.z*size.z).abs()
	var extent := Vector2(span.x,span.z)
	footprints.append(Rect2(Vector2(pose.origin.x,pose.origin.z)-extent*0.5,extent))

func finish(stone: StandardMaterial3D) -> void:
	texture = ImageTexture.create_from_image(image)
	image = null
	tiles.shader = preload("covered_pavers.gdshader")
	tiles.set_shader_parameter("roofs",texture)
	tiles.set_shader_parameter("stone",stone.albedo_texture)
	tiles.set_shader_parameter("relief",stone.normal_texture)
	tiles.set_shader_parameter("finish",stone.roughness_texture)
	plaza_tiles = tiles.duplicate()
	plaza_tiles.set_shader_parameter("plaza",true)
	tiles.set_shader_parameter("contacts",preload("../YardContact.gd").rasterize(footprints,SIZE,SCALE))

func setup_course(meshes: Dictionary, materials: Dictionary) -> void:
	runway = plaza_tiles.duplicate()
	runway.set_shader_parameter("track",true)
	for key in ["track","vault","climb","mantle","reject"]:
		var stone: StandardMaterial3D = materials[key]
		var mat := runway if key == "track" else ShaderMaterial.new()
		if mat != runway:
			mat.shader = preload("../yard_concrete.gdshader")
			blocks.append(mat)
		mat.set_shader_parameter("tint",stone.albedo_color)
		mat.set_shader_parameter("stone",stone.albedo_texture)
		mat.set_shader_parameter("relief",stone.normal_texture)
		mat.set_shader_parameter("finish",stone.roughness_texture)
		meshes[key].material = mat

func bind_contacts(texture_map: Texture2D) -> void:
	for mat: ShaderMaterial in [runway,dry_plaza,plaza_tiles]:
		mat.set_shader_parameter("contacts",texture_map)

func apply(wet: float, detail: int) -> void:
	for mat: ShaderMaterial in [tiles,plaza_tiles]:
		mat.set_shader_parameter("water",wet)
		mat.set_shader_parameter("relief_enabled",detail > 0)
	var active := wet > 0.0
	if plaza and runway:
		dry_plaza.set_shader_parameter("relief_enabled",detail > 0)
		runway.set_shader_parameter("relief_enabled",detail > 0)
		runway.set_shader_parameter("water",wet)
		for mat in blocks:
			mat.set_shader_parameter("water",wet)
			mat.set_shader_parameter("relief_enabled",detail > 0)
		var target: Material = plaza_tiles if active else dry_plaza
		if plaza.material != target:
			plaza.material = target
