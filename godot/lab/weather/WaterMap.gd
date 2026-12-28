extends RefCounted

# 0.5 m per texel. The same quantized basins are sampled by the road shader.
const SIZE := 256
const PERIOD := 128.0
var pixels := PackedByteArray()
var texture: ImageTexture

func _init() -> void:
	pixels.resize(SIZE * SIZE)
	var rng := RandomNumberGenerator.new()
	rng.seed = 35781
	for i in 82:
		var center := Vector2(rng.randf_range(-64,64),rng.randf_range(-64,64))
		if absf(center.x) < 6.0:
			continue
		_basin(center, Vector2(rng.randf_range(1.0,4.0),rng.randf_range(2,9)),rng.randf_range(0.35,1))
	# Reproducible one-sided entry, followed by a wider pool on the straight.
	_basin(Vector2(1.35,-42), Vector2(1.8,9),1)
	_basin(Vector2(-0.15,44), Vector2(4,10),0.94)
	var image := Image.create_from_data(SIZE,SIZE,false,Image.FORMAT_R8,pixels)
	texture = ImageTexture.create_from_image(image)

func _basin(center: Vector2, radii: Vector2, depth: float) -> void:
	var scale := SIZE / PERIOD
	var lo := Vector2i(((center-radii)*scale).floor())
	var hi := Vector2i(((center+radii)*scale).ceil())
	for y in range(lo.y, hi.y):
		for x in range(lo.x, hi.x):
			var p := ((Vector2(x,y)+Vector2.ONE*0.5)/scale-center)/radii
			p.x += 0.12*sin(5*p.y)
			var i := posmod(y,SIZE)*SIZE + posmod(x,SIZE)
			pixels[i] = maxi(pixels[i],roundi(255*depth*maxf(0,1-p.length_squared())))

func depth_mm(point: Vector3, wet: float) -> float:
	var uv := Vector2(point.x,point.z)*(SIZE/PERIOD)-Vector2.ONE*0.5
	var x := floori(uv.x)
	var y := floori(uv.y)
	var a := posmod(x,SIZE)
	var b := posmod(x+1,SIZE)
	var row := posmod(y,SIZE)*SIZE
	var next := posmod(y+1,SIZE)*SIZE
	var value := lerpf(lerpf(pixels[row+a],pixels[row+b],uv.x-x),
		lerpf(pixels[next+a],pixels[next+b],uv.x-x),uv.y-y)
	return maxf(0.0, value*(16.0/255.0) - (1.0-wet)*16.0)
