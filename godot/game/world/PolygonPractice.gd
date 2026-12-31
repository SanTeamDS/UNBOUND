extends Node3D

const Palette = preload("res://game/world/slice_district/palette.gd")
const ANGLES := [5, 10, 15, 20, 25, 30, 40, 50, 60, 70]
const STEPS := [10, 14, 17, 20, 24, 30, 40]
const LEDGES := [0.35, 0.6, 0.85, 1.1, 1.35, 1.6, 1.85, 2.0, 2.2, 2.4, 2.6, 2.8, 3.0, 3.4]
var concrete := Palette.photo("concrete", Color("c2d0d5"), .55, .55)
var brick := Palette.photo("brick", Color("e6c6ab"), .45, .6)
var paving := Palette.photo("pavers", Color.WHITE, .52, .62)
var asphalt := Palette.photo("asphalt", Color.WHITE, .29, .55)
var unit := BoxMesh.new()

# Reuse the course's exact surface geometry and batch before World tags road support.
func jumps(track) -> void:
	for i in ANGLES.size():
		var x := 100.0 + 12.0*i
		var angle := deg_to_rad(ANGLES[i])
		track._sign(x, "Вылет  %d°" % ANGLES[i], track.ORANGE, -45)
		# Tangent approach, then a straight lip. One-metre chords keep
		# the change under five degrees even on the steepest takeoff.
		var z := -80.0
		var y := 0.0
		var count := ceili(ANGLES[i]/5.0)
		for j in count + 1:
			var a := angle * minf(1.0, (j+0.5)/count)
			var length := 1.0 if j < count else 5.0
			var run := length*cos(a)
			var rise := length*sin(a)
			track._slope(x,z,run,y,y+rise)
			z -= run
			y += rise
		for d in range(10,80,5):
			for side in [-1,1]:
				track._box(Vector3(x+side*3.5,.006,-d),Vector3(.14,.012,2),track.ORANGE)
	track._batch(unit,track.boxes,track.colors)
	track.boxes.clear()
	track.colors.clear()

func block(id:String, x:float, z:float, width:float, height:float, depth:float, mat:Material, support:=false) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = id
	body.position = Vector3(x,height*.5,z)
	body.collision_layer = 33 if support else 1
	body.collision_mask = 0
	if support: body.set_meta("surface","dry")
	var shape := BoxShape3D.new()
	shape.size = Vector3(width,height,depth)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	var mesh := MeshInstance3D.new()
	mesh.mesh = unit
	mesh.scale = shape.size
	mesh.material_override = mat
	body.add_child(mesh)
	add_child(body)
	return body

func label(title:String, at:Vector3, scale_px:=.006, distance:=32.0) -> Label3D:
	var sign := Label3D.new()
	sign.text = title
	sign.position = at
	sign.font_size = 52
	sign.pixel_size = scale_px
	sign.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	sign.outline_size = 12
	sign.outline_modulate = Color("162639")
	sign.visibility_range_end = distance
	sign.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sign)
	return sign

func build() -> void:
	label("←  Уличные объекты",Vector3(-6,3,-5),.006,24)
	label("Квартал • Въезд",Vector3(-36,3.8,0),.008,55)
	label("Модели • Материалы  →",Vector3(7,3.8,-7),.007,45)
	label("Лестницы • Уступы  →",Vector3(22,4,-12),.009,65)
	label("Покрытия • Прыжки",Vector3(23,3.5,23),.007,45)
	label("Трамплины   5° – 70°  →",Vector3(54,5,-24),.014,110)
	for i in STEPS.size():
		var x := 26.0 + 5*i
		var h:float = STEPS[i]*.01
		var tread := .42 - .02*i
		for j in 10:
			block("Stair_%d_%d" % [i,j],x,-10-(j+.5)*tread,3,h*(j+1),tread,concrete)
		block("Landing_%d" % i,x,-11.5-10*tread,3,10*h,3,paving)
		label("%d см" % STEPS[i],Vector3(x,10*h+.55,-10-10*tread))
	for i in LEDGES.size():
		var x := 26.0 + 4*(i%7)
		var z := 6.0 if i < 7 else 17.0
		var h:float = LEDGES[i]
		block("Ledge_%d" % i,x,z,2.8,h,1.8,brick if i%2 else concrete)
		label("%.2f м" % h,Vector3(x,h+.42,z),.0045)
	for i in 5:
		var x := 58.0 + 5*i
		var gap := 1.0 + .5*i
		block("Run_%d" % i,x,10,3,1.2,7,concrete)
		block("Jump_%d" % i,x,4.5-gap,3,1.2,4,brick)
		label("Разрыв  %.1f м" % gap,Vector3(x,2,6.5-gap*.5),.0045)
	for i in 4:
		var x := 19.0 + i*5
		block("Surface_%d" % i,x,29,4.8,.04,14,[asphalt,paving,concrete,brick][i],true)
		label(["Асфальт","Брусчатка","Бетон","Кирпич"][i],Vector3(x,1,22))
