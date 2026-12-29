extends RefCounted
## Aggregate distant blocks and port structures into one opaque, shadow-free batch.
## All positions are outside the playable floodwall. No bodies or additional lights.

var material := ShaderMaterial.new()
var _poses: Array[Transform3D] = []
var _colors := PackedColorArray()
var _rng := RandomNumberGenerator.new()
var _side := Basis.IDENTITY

func _box(center: Vector3, size: Vector3, tint: Color, style := 0, angle := 0.0) -> void:
	var basis := _side * Basis(Vector3.BACK,angle)
	_poses.append(Transform3D(basis.scaled_local(size),_side * center))
	_colors.append(Color(tint.r,tint.g,tint.b,style))

func _beam(a: Vector3, b: Vector3, width: float, color: Color) -> void:
	var axis := b-a
	_box((a+b)*0.5,Vector3(axis.length(),width,width),color,0,atan2(axis.y,axis.x))

func _block(x: float, z: float, w: float, depth: float, h: float, style: int) -> void:
	var stone := Color("af9885") if style == 1 else Color("7794a5")
	stone = stone.lerp(Color("646c78"),_rng.randf_range(0.0,0.68)).srgb_to_linear()
	var trim := stone.darkened(0.35)
	_box(Vector3(x,h*0.5,z),Vector3(w,h,depth),stone,style)
	_box(Vector3(x,h+0.20,z),Vector3(w+0.42,0.4,depth+0.42),trim)
	var crown := _rng.randf_range(1.0,2.4)
	if h > 36:
		_box(Vector3(x,h+2.4,z),Vector3(w*0.74,4,depth*0.74),trim,2)
		for edge in [-1,1]:
			_box(Vector3(x+w*0.44*edge,h*0.5,z+depth*0.5),Vector3(0.65,h,0.55),stone.lightened(0.14))
	else:
		_box(Vector3(x,h+0.4+crown*0.5,z),Vector3(w*0.38,crown,depth*0.42),trim)
	if h > 46:
		_box(Vector3(x,h+6.4,z),Vector3(w*0.42,4,depth*0.42),trim,2)
	if h > 40:
		_box(Vector3(x,h+9.4,z),Vector3(0.35,10,0.35),trim)
		_box(Vector3(x,h+14.5,z),Vector3(0.52,0.45,0.52),Color(1,0.07,0.02),3)

func _crane(x: float, z: float, h: float) -> void:
	var steel := Color("995436").srgb_to_linear()
	var base := Vector3(x,h,z)
	for side in [-1,1]:
		_beam(Vector3(x+side*4,0,z),base+Vector3(side,0,0),0.86,steel)
	_box(base+Vector3(0,1.3,0),Vector3(4.5,2.6,3),steel)
	_box(base+Vector3(0,5,0),Vector3(0.62,10,0.62),steel)
	var tip := base+Vector3(17,7,0)
	_beam(base+Vector3(-7,0,0),tip,0.83,steel)
	_beam(base+Vector3(0,10,0),tip,0.18,steel)
	_beam(base+Vector3(0,10,0),base+Vector3(-7,0,0),0.18,steel)
	_box(base+Vector3(-6,0.65,0),Vector3(3.4,2.2,2.4),steel)
	_box(tip-Vector3(0,4,0),Vector3(0.14,8,0.14),steel)

# One mipmapped facade lookup. R = glass, G/B = warm/cool occupied panes.
func _windows() -> ImageTexture:
	var image := Image.create_empty(256,256,false,Image.FORMAT_RGBA8)
	for row in 16:
		var occupancy := _rng.randf_range(0.1,0.84)
		for col in 32:
			var pane := Color(_rng.randf_range(0.52,1.0),0,0)
			if _rng.randf() < occupancy:
				pane[1 if _rng.randf()<0.76 else 2] = _rng.randf_range(0.34,1.0)
			image.fill_rect(Rect2i(col*8+1,row*16+3,6,9),pane)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)

func layout() -> void:
	_poses.clear()
	_colors.clear()
	_rng.seed = 12047
	# Leave a valley around sunrise and sunset. Vary main clusters by waterfront.
	var clusters := [
		{-91:34,-70:23,-49:43, 48:29,67:49,85:36},
		{-87:29,-65:43, 57:28,79:38},
		{-91:36,-72:25,-52:40,-31:32, 16:22,34:29,52:47,88:26},
		{-83:45,-55:26,-32:30,-12:38, 9:19,58:44,81:33}
	]
	for side in 4:
		_side = Basis(Vector3.UP,side*PI*0.5)
		for x in clusters[side]:
			_block(x,-_rng.randf_range(103,119),_rng.randf_range(11,16),14,
					clusters[side][x],2)
		# Foundation under the bank bridges the spaces visible between low factories.
		_box(Vector3(0,-0.5,-95),Vector3(128,1,62),Color(0.08,0.095,0.11))
		for j in range(-4,5):
			var x := 16.0*j + _rng.randf_range(-1,1)
			var height := _rng.randf_range(6.0,16.0)
			if side == 0 and j in [-2,1,2]: height = 6.0
			_block(x,-_rng.randf_range(74,82),_rng.randf_range(11,14),10,height,1)
		if side in [1,3]:
			_crane(-32,-91,17)
			_crane(-9,-94,14)
			_box(Vector3(27,4.5,-89),Vector3(23,9,13),Color(0.19,0.14,0.11),1)
			for j in 3:
				var p := Vector3(22+6*j,0,-89)
				var h := 22.0+4.0*j
				_box(p+Vector3.UP*h*0.5,Vector3(2.4,h,2.4),Color(0.24,0.105,0.066))
				_box(p+Vector3.UP*(h-2),Vector3(2.5,1.4,2.5),Color(0.54,0.49,0.42))

func build(parent: Node3D) -> int:
	layout()
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = BoxMesh.new()
	batch.use_custom_data = true
	batch.instance_count = _poses.size()
	for i in batch.instance_count:
		batch.set_instance_transform(i,_poses[i])
		batch.set_instance_custom_data(i,_colors[i])
	var node := MultiMeshInstance3D.new()
	node.name = "HarborSkyline"
	node.multimesh = batch
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	material.shader = preload("harbor_skyline.gdshader")
	material.set_shader_parameter("windows",_windows())
	node.material_override = material
	parent.add_child(node)
	_poses.clear()
	_colors.clear()
	return batch.instance_count
