extends Control

var world: Node3D
var car: Node3D
var camera: Camera3D
var wheels: Array[MeshInstance3D] = []
var ui: Control
var playing := false
var speed := 0.0
var distance := 0.0
var vertical_speed := 0.0
var car_y := 0.85
var tilt := 0.0
var spin := 0.0
var time := 0.0
var fingers: Dictionary = {}
var hud: Label
var menu: Control
var gas_button: Button
var brake_button: Button

func _ready() -> void:
	_build_world()
	_build_ui()
	_show_menu()
	set_process(true)

func mat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 1.0
	return m

func box(parent: Node3D, size: Vector3, at: Vector3, color: Color) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	n.mesh = mesh
	n.position = at
	n.material_override = mat(color)
	parent.add_child(n)
	return n

func _build_world() -> void:
	world = Node3D.new()
	world.name = "Очень_трехмерный_мир"
	add_child(world)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("#5db7e7")
	sky_mat.sky_horizon_color = Color("#cfedff")
	sky_mat.ground_bottom_color = Color("#79a746")
	sky_mat.ground_horizon_color = Color("#c2d98c")
	sky.sky_material = sky_mat
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("#c4c0a3")
	e.ambient_light_energy = 0.8
	env.environment = e
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -28, 0)
	sun.light_energy = 1.1
	world.add_child(sun)
	camera = Camera3D.new()
	camera.position = Vector3(0, 6, 12)
	camera.rotation_degrees = Vector3(-19, 0, 0)
	camera.current = true
	world.add_child(camera)
	var field := box(world, Vector3(300, 0.35, 18), Vector3(100, -0.5, 0), Color("#68a83a"))
	field.name = "Плоское_поле"
	box(world, Vector3(300, 0.22, 300), Vector3(100, -0.34, 0), Color("#d0d2d3"))
	for i in range(-10, 31):
		var xgrid := float(i) * 8.0
		box(world, Vector3(0.035, 0.018, 300), Vector3(xgrid, -0.21, 0), Color("#aeb4b8"))
	for j in range(-18, 19):
		box(world, Vector3(300, 0.018, 0.035), Vector3(100, -0.205, float(j) * 8.0), Color("#aeb4b8"))
	for i in range(-1, 32):
		var x := float(i) * 8.0
		var z := 0.0
		var bump := sin(x * 0.17) * 0.28 + sin(x * 0.41) * 0.12
		var road := box(world, Vector3(8.2, 0.28, 5.2), Vector3(x, bump - 0.16, z), Color("#a3835a"))
		road.rotation.z = cos(x * 0.17) * 0.04
		box(world, Vector3(8.2, 0.18, 0.45), Vector3(x, bump + 0.025, -2.55), Color("#54a52b"))
		box(world, Vector3(8.2, 0.18, 0.45), Vector3(x, bump + 0.025, 2.55), Color("#54a52b"))
		if i % 2 == 0:
			box(world, Vector3(0.13, 0.04, 0.22), Vector3(x, bump + 0.01, 0.0), Color("#ddc58c"))
	for i in range(18):
		var tree_x := float(i) * 13.0 - 4.0
		var side := -1.0 if i % 2 == 0 else 1.0
		var tree_z := side * (5.0 + float(i % 3))
		box(world, Vector3(0.45, 1.4, 0.45), Vector3(tree_x, 0.35, tree_z), Color("#815932"))
		var crown := MeshInstance3D.new()
		var mesh := SphereMesh.new()
		mesh.radius = 1.15
		mesh.height = 2.2
		crown.mesh = mesh
		crown.position = Vector3(tree_x, 1.7, tree_z)
		crown.material_override = mat(Color("#68a53b"))
		world.add_child(crown)
	car = Node3D.new()
	car.position = Vector3(0, 0.85, 0)
	world.add_child(car)
	box(car, Vector3(2.6, 1.15, 1.7), Vector3(0, 0.14, 0), Color("#bc8343"))
	box(car, Vector3(2.66, 0.13, 1.76), Vector3(0, 0.77, 0), Color("#e1ad62"))
	box(car, Vector3(0.22, 1.19, 1.74), Vector3(0.18, 0.17, 0), Color("#e8c27e"))
	box(car, Vector3(1.15, 0.32, 0.035), Vector3(0.1, 0.1, -0.89), Color("#805121"))
	for x in [-0.88, 0.88]:
		for z in [-0.98, 0.98]:
			var tire := MeshInstance3D.new()
			var cylinder := CylinderMesh.new()
			cylinder.top_radius = 0.39
			cylinder.bottom_radius = 0.39
			cylinder.height = 0.24
			tire.mesh = cylinder
			tire.rotation_degrees.x = 90
			tire.position = Vector3(x, -0.45, z)
			tire.material_override = mat(Color("#29252b"))
			car.add_child(tire)
			wheels.append(tire)
	for i in range(12):
		var x := float(i) * 24.0 - 5.0
		box(world, Vector3(0.13, 0.04, 0.28), Vector3(x, -0.27, 0), Color("#715039"))

func _build_ui() -> void:
	ui = Control.new()
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(ui)
	hud = Label.new()
	hud.position = Vector2(18, 10)
	hud.add_theme_font_size_override("font_size", 26)
	hud.add_theme_color_override("font_color", Color("#39223b"))
	ui.add_child(hud)
	var menu_button := _button("МЕНЮ", Vector2(824, 12), Vector2(120, 55))
	menu_button.pressed.connect(_show_menu)
	var reset_button := _button("СБРОС", Vector2(14, 12), Vector2(115, 55))
	reset_button.pressed.connect(_reset_car)
	for i in range(5):
		var tab := _button(["Спорт", "Площадка", "Фары", "Вид", "Пауза"][i], Vector2(320 + i * 105, 12), Vector2(101, 55))
		if i == 4: tab.pressed.connect(func(): playing = not playing)
	brake_button = _button("◀ СТОП", Vector2(715, 393), Vector2(155, 115))
	gas_button = _button("ГАЗ", Vector2(836, 330), Vector2(108, 178))
	brake_button.button_down.connect(func(): fingers["brake"] = true)
	brake_button.button_up.connect(func(): fingers.erase("brake"))
	gas_button.button_down.connect(func(): fingers["gas"] = true)
	gas_button.button_up.connect(func(): fingers.erase("gas"))
	brake_button.visible = false
	gas_button.visible = false
	menu = Control.new()
	menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu.mouse_filter = Control.MOUSE_FILTER_STOP
	ui.add_child(menu)

func _button(text: String, at: Vector2, size: Vector2) -> Button:
	var b := Button.new()
	b.text = text
	b.position = at
	b.size = size
	b.add_theme_font_size_override("font_size", 23)
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color("#ffdb34")
	normal.border_color = Color("#74286b")
	normal.set_border_width_all(4)
	normal.set_corner_radius_all(2)
	b.add_theme_stylebox_override("normal", normal)
	var pressed := StyleBoxFlat.new()
	pressed.bg_color = Color("#ff852c")
	pressed.border_color = Color("#74286b")
	pressed.set_border_width_all(4)
	b.add_theme_stylebox_override("pressed", pressed)
	ui.add_child(b)
	return b

func _label(text: String, size: int, color: Color, at: Vector2, parent: Control = menu) -> Label:
	var l := Label.new()
	l.text = text
	l.position = at
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l

func _show_menu() -> void:
	playing = false
	brake_button.visible = false
	gas_button.visible = false
	for c in menu.get_children(): c.queue_free()
	var shade := ColorRect.new()
	shade.color = Color(0.2, 0.1, 0.25, 0.62)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu.add_child(shade)
	var panel := ColorRect.new()
	panel.color = Color("#f5e9ae")
	panel.position = Vector2(174, 53)
	panel.size = Vector2(612, 350)
	menu.add_child(panel)
	_label("UNBOUND", 67, Color("#c72756"), Vector2(235, 82), menu)
	_label("КОРОБКА 2000", 40, Color("#59266e"), Vector2(273, 166), menu)
	_label("ТРИДЭ! С ОБЪЁМНЫМИ КОЛЁСАМИ", 19, Color("#227744"), Vector2(242, 219), menu)
	var start := _button("НАЧАТЬ ИГРУ!!!", Vector2(319, 303), Vector2(322, 72))
	start.pressed.connect(_start_game)

func _start_game() -> void:
	for c in menu.get_children(): c.queue_free()
	menu.mouse_filter = Control.MOUSE_FILTER_IGNORE
	playing = true
	_reset_car()
	brake_button.visible = true
	gas_button.visible = true

func _reset_car() -> void:
	speed = 0.0
	distance = 0.0
	vertical_speed = 0.0
	car_y = 0.85
	tilt = 0.0
	spin = 0.0
	if is_instance_valid(car):
		car.position = Vector3(0, car_y, 0)
		car.rotation = Vector3.ZERO

func _process(dt: float) -> void:
	time += dt
	if playing:
		var gas := Input.is_key_pressed(KEY_RIGHT) or Input.is_key_pressed(KEY_D) or fingers.has("gas")
		var brake := Input.is_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_A) or fingers.has("brake")
		speed += (3.4 if gas else 0.0) * dt
		speed -= (5.5 if brake else 0.0) * dt
		speed -= speed * 0.14 * dt
		speed = clampf(speed, 0.0, 15.0)
		distance += speed * dt
		var road_bump := sin(distance * 0.75) * 0.2 + sin(distance * 1.8) * 0.08
		vertical_speed += (-2.0 * (car_y - 0.85 + road_bump) + (2.4 if gas else 0.0)) * dt
		vertical_speed -= 1.2 * dt
		car_y += vertical_speed * dt
		if car_y < 0.85 + road_bump:
			car_y = 0.85 + road_bump
			vertical_speed *= -0.48
		spin += (randf() - 0.5) * 0.55 * dt + (1.0 if gas else 0.0) * dt
		spin = clampf(spin, -3.0, 3.0)
		tilt = lerpf(tilt, spin * 0.22, dt * 2.0)
		car.position = Vector3(distance, car_y, 0)
		car.rotation.z = tilt
		for tire in wheels: tire.rotate_object_local(Vector3.RIGHT, speed * dt * 2.1)
		camera.position = Vector3(distance, 4.1 + car_y * 0.12, 9.0)
		camera.look_at(Vector3(distance + 1.0, 0.25, 0), Vector3.UP)
		hud.text = "%d м   %d км/ч" % [int(distance * 8), int(speed * 8)]
	else:
		car.rotation.y = sin(time * 0.45) * 0.12
		camera.position = Vector3(0.0, 4.1, 9.0)
		camera.look_at(Vector3(1.0, 0.25, 0), Vector3.UP)

