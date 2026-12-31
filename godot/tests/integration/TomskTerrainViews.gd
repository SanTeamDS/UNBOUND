extends SceneTree
## Actual Forward+ render of the same runtime terrain class. Run with:
## --resolution 1280x900 --script res://tests/integration/TomskTerrainViews.gd -- <output directory>
const Terrain = preload("res://game/world/TomskFlat.gd")
var terrain: Terrain
var cam := Camera3D.new()
var text_box: Label
var scale_caption: Label
var stage := Node3D.new()
var output: String
var failed := false
func _initialize() -> void: run.call_deferred()

func label_at(parent: Node, pos: Vector2, text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.add_theme_font_size_override("font_size",size)
	l.add_theme_color_override("font_color",color)
	l.add_theme_color_override("font_outline_color",Color(0.06,0.09,0.10,0.86))
	l.add_theme_constant_override("outline_size",5)
	parent.add_child(l)
	return l

func shoot(filename: String, title: String, detail: String) -> void:
	text_box.text = title
	scale_caption.text = detail
	for i in 8: await process_frame
	await RenderingServer.frame_post_draw
	var im := root.get_texture().get_image()
	var err := im.save_png(output.path_join(filename))
	print("SHOT ",filename," ",im.get_size()," saved=",err)
	if err != OK: failed=true

func run() -> void:
	if OS.get_cmdline_user_args().size()!=1 or DisplayServer.get_name()=="headless":
		printerr("Needs a rendered viewport and one output directory.")
		quit(2); return
	output=OS.get_cmdline_user_args()[0]
	root.add_child(stage)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode=Environment.BG_COLOR
	env.background_color=Color("#182a34")
	env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color=Color("#d6e0e6")
	env.ambient_light_energy=0.56
	env.tonemap_mode=Environment.TONE_MAPPER_FILMIC
	we.environment=env
	stage.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees=Vector3(-30,-45,0)
	sun.light_energy=1.35
	sun.light_color=Color("#fff0d6")
	stage.add_child(sun)
	terrain=Terrain.new()
	stage.add_child(terrain)
	stage.add_child(cam)
	cam.far=65000.0
	cam.current=true
	var hud:=CanvasLayer.new()
	root.add_child(hud)
	hud.layer=110
	label_at(hud,Vector2(30,18),"UNBOUND    /    ТОМСК     ·     T2",18,Color("#a8d7ce"))
	text_box=label_at(hud,Vector2(28,48),"",32,Color("#ffffff"))
	scale_caption=label_at(hud,Vector2(30,96),"",16,Color("#e0e6de"))
	var footer:=label_at(hud,Vector2.ZERO,"Рельеф 1:1   ·   Высоты EGM2008   ·   Цвет по высоте   ·   OpenStreetMap / Copernicus GLO-30",14,Color("#d0d7d4"))
	footer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	footer.offset_left=30; footer.offset_top=-38

	cam.projection=Camera3D.PROJECTION_ORTHOGONAL
	cam.size=25200
	cam.position=Vector3(0,12000,0)
	cam.look_at(Vector3.ZERO,Vector3.FORWARD)
	await shoot("T2_01_top.png","Вид сверху","Север ↑\n19,83 × 21,29 км\nПлощадь 176,80 км²")
	cam.near=1.0; cam.projection=Camera3D.PROJECTION_ORTHOGONAL
	cam.position=Vector3(9000,11600,18000)
	cam.look_at(Vector3(0,55,0),Vector3.UP)
	cam.size=17800
	await shoot("T2_03_oblique.png","Вид под углом","Обзор с юго-востока   ·   Вертикальный масштаб не увеличен   ·   Без воды и застройки")
	stage.queue_free()
	await process_frame
	await process_frame
	# Ground-level view invokes the actual gameplay scene, car and character as scale references.
	set_meta("resume_map",3)
	var w=preload("res://game/World.tscn").instantiate()
	root.add_child(w); current_scene=w
	for i in 80: await physics_frame
	if w.map_index!=3: w.select_map(3)
	for i in 50: await physics_frame
	terrain=w.tomsk
	if not terrain: quit(3); return
	var eye:=Vector3(2368,0,1509)
	var forward:=Vector3(-0.45,0,-0.893).normalized()
	var right:=forward.cross(Vector3.UP)
	eye.y=terrain.height_at(eye)+1.70
	var car_pos:=eye+forward*11.0+right*3.1
	car_pos.y=terrain.height_at(car_pos)+0.15
	var foot:=eye+forward*8.6-right*2.7
	foot.y=terrain.height_at(foot)+0.15
	terrain.prepare_focus(foot,car_pos)
	w.car.reset_vehicle(Transform3D(Basis(Vector3.UP,0.65),car_pos))
	w.player.reset_to(foot)
	for i in 80: await physics_frame
	for ui in w.find_children("*","CanvasLayer",true,false): ui.visible=false
	for ui in w.find_children("*","Control",true,false):
		if not ui.get_parent() is Control: ui.visible=false
	cam=Camera3D.new()
	w.add_child(cam); cam.near=0.1; cam.far=24000; cam.fov=65; cam.position=eye
	cam.look_at(eye+forward,Vector3.UP); cam.make_current()
	await shoot("T2_02_ground.png","Вид с земли","У подножия склона\nВысота камеры 1,70 м; оптическая ось горизонтальна")
	print("GROUND actual eye=",cam.global_position," foot=",w.player.position," car=",w.car.position," grounded=",w.player.grounded)
	w.vehicle_audio.bind_vehicle(null); w.queue_free(); hud.queue_free()
	for i in 10: await process_frame
	quit(int(failed))
