extends SceneTree
## Actual Godot Forward+/Mobile-capable terrain; capture T1 and T2 separately:
## --script res://tests/integration/TomskRefinedViews.gd -- <output dir> T1|T2
const Terrain=preload("res://game/world/TomskFlat.gd")
var terrain: Terrain
var cam := Camera3D.new()
var text_box: Label
var scale_caption: Label
var stage:=Node3D.new()
var output: String
var tag: String
var flat: bool
var failed:=false

func _initialize() -> void: run.call_deferred()

func label_at(parent: Node,pos: Vector2,caption: String,size: int,color: Color) -> Label:
	var l:=Label.new()
	l.text=caption
	l.position=pos
	l.add_theme_font_size_override("font_size",size)
	l.add_theme_color_override("font_color",color)
	l.add_theme_color_override("font_outline_color",Color(0.06,0.09,0.10,0.86))
	l.add_theme_constant_override("outline_size",5)
	parent.add_child(l)
	return l

func shoot(filename: String,title: String,detail: String) -> void:
	text_box.text=title
	scale_caption.text=detail
	for i in 12: await process_frame
	await RenderingServer.frame_post_draw
	var im:=root.get_texture().get_image()
	var err:=im.save_png(output.path_join(tag+"_"+filename+".png"))
	print("SHOT ",tag,"_",filename," ",im.get_size()," saved=",err)
	if err != OK: failed=true

func run() -> void:
	var args:=OS.get_cmdline_user_args()
	if args.size()!=2 or args[1] not in ["T1","T2"] or DisplayServer.get_name()=="headless":
		printerr("Needs a rendered viewport, output dir, and T1 or T2.");quit(2);return
	output=args[0];tag=args[1];flat=tag=="T1"
	root.msaa_3d=Viewport.MSAA_4X
	root.add_child(stage)
	var we:=WorldEnvironment.new()
	var env:=Environment.new()
	env.background_mode=Environment.BG_COLOR
	env.background_color=Color("#172a34")
	env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color=Color("#d5e0e6")
	env.ambient_light_energy=0.46
	env.tonemap_mode=Environment.TONE_MAPPER_FILMIC
	we.environment=env
	stage.add_child(we)
	var sun:=DirectionalLight3D.new()
	sun.rotation_degrees=Vector3(-30,-45,0)
	sun.light_energy=1.45
	sun.light_color=Color("#fff0d6")
	stage.add_child(sun)
	terrain=Terrain.new(flat)
	stage.add_child(terrain)
	stage.add_child(cam)
	cam.far=65000.0
	cam.current=true
	var hud:=CanvasLayer.new()
	root.add_child(hud);hud.layer=110
	label_at(hud,Vector2(30,18),"UNBOUND    /    Томск    /    "+tag+" · ревизия",19,Color("#c5dbb2"))
	text_box=label_at(hud,Vector2(28,48),"",32,Color("#ffffff"))
	scale_caption=label_at(hud,Vector2(30,98),"",16,Color("#f1e7d6"))
	var credits:="Масштаб 1:1 · OSM · вода, здания, дороги отсутствуют" if flat else "Масштаб 1:1  ·  Copernicus GLO-30 / EGM2008  ·  OSM  ·  без воды и зданий"
	var footer:=label_at(hud,Vector2.ZERO,credits,14,Color("#d9e3df"))
	footer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	footer.offset_left=30;footer.offset_top=-38
	# True north-up orthographic overall view, no horizontal warping.
	cam.projection=Camera3D.PROJECTION_ORTHOGONAL
	cam.size=25200.0
	cam.position=Vector3(0,12000,0)
	cam.look_at(Vector3.ZERO,Vector3.FORWARD)
	await shoot("01_top","Вид строго сверху","Север ↑\nРамка 19,83 × 21,29 км · 176,80 км²\n"+("Плоская форма" if flat else "Реальные отметки 68–207 м"))
	if not flat:
		terrain.set_cartographic_preview(true)
		await shoot("05_hypsometry","Высоты · карта контроля","Цвет передаёт отметки DEM, а не растительность\nТёмные низины 68 м  ·  светлые высоты до 207 м")
		terrain.set_cartographic_preview(false)
	if flat:
		# Close view of the southern narrow connecting strip; identical outline
		# and clipping to T2, with no elevation yet.
		terrain.prepare_focus(Vector3(5350,0,8700),Vector3(5350,0,8700))
		cam.projection=Camera3D.PROJECTION_ORTHOGONAL
		cam.near=0.2
		cam.position=Vector3(7700,2700,11000)
		cam.look_at(Vector3(5200,0,8550),Vector3.UP)
		cam.size=4200
		await shoot("03_oblique","Высокий косой вид","Южная перемычка · крупный план края\nБез искусственных обрывов, воды и рельефа")
	else:
		# Close measured Ushayka-area slope (not a scaled-up view of the island).
		# Focus ensures fine physical grid in the whole foreground.
		var target:=Vector3(2750,45,450)
		terrain.prepare_focus(target,target)
		env.background_color=Color("#b7c8d6")
		env.ambient_light_energy=0.25
		env.fog_enabled=true
		env.fog_mode=Environment.FOG_MODE_DEPTH
		env.fog_depth_begin=2100
		env.fog_depth_end=6200
		env.fog_density=0.9
		env.fog_light_color=Color("#b7c8d6")
		env.fog_sky_affect=0.0
		sun.rotation_degrees=Vector3(-9,-85,0)
		sun.light_energy=2.1
		sun.shadow_enabled=true
		sun.directional_shadow_max_distance=2600.0
		sun.directional_shadow_blend_splits=true
		sun.shadow_blur=1.55
		RenderingServer.directional_shadow_atlas_set_size(4096,true)
		cam.projection=Camera3D.PROJECTION_PERSPECTIVE
		cam.near=0.3
		cam.fov=46.0
		cam.far=9000.0
		cam.position=Vector3(2400,245,1400)
		cam.look_at(target,Vector3.UP)
		await shoot("03_oblique","Высокий косой вид","Окрестность долины Ушайки  ·  ширина кадра порядка 1–2 км\nКамера ~200 м над целью  ·  перепад в окрестности 98,8 м  ·  вертикаль 1:1")
		# Extra verification shot of the same southern neck, rendered close.
		env.background_color=Color("#172a34")
		env.fog_enabled=false
		env.ambient_light_energy=0.46
		sun.rotation_degrees=Vector3(-31,-45,0)
		sun.shadow_enabled=false
		terrain.prepare_focus(Vector3(5350,0,8700),Vector3(5350,0,8700))
		cam.projection=Camera3D.PROJECTION_ORTHOGONAL
		cam.position=Vector3(7700,2700,11000)
		cam.look_at(Vector3(5200,45,8550),Vector3.UP)
		cam.size=4200
		await shoot("04_edge","Проверка южного края","Геометрический край · без маски или скрытого прямоугольника")
	stage.queue_free()
	await process_frame
	await process_frame
	# Eye-level view in the real gameplay scene with actual player and Sport.
	set_meta("resume_map",1)
	var w=preload("res://game/World.tscn").instantiate()
	root.add_child(w);current_scene=w
	for i in 80:await physics_frame
	w.select_map(3,flat,true)
	for i in 70:await physics_frame
	terrain=w.tomsk
	if not terrain or terrain.flat_preview!=flat: quit(3);return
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
	for i in 80:await physics_frame
	for ui in w.find_children("*","CanvasLayer",true,false):ui.visible=false
	for ui in w.find_children("*","Control",true,false):
		if not ui.get_parent() is Control:ui.visible=false
	cam=Camera3D.new()
	w.add_child(cam);cam.near=0.1;cam.far=24000;cam.fov=65;cam.position=eye
	cam.look_at(eye+forward,Vector3.UP);cam.make_current()
	await shoot("02_ground","Вид с земли","Камера 1,70 м; оптическая ось горизонтальна\n"+("Плоский этап · реальные персонаж и Sport" if flat else "Метрическая фактура · реальные персонаж и Sport"))
	print("GROUND ",tag," eye=",cam.global_position," foot=",w.player.position," car=",w.car.position," grounded=",w.player.grounded)
	if not w.player.grounded: failed=true
	w.vehicle_audio.bind_vehicle(null);w.queue_free();hud.queue_free()
	for i in 10:await process_frame
	quit(int(failed))

