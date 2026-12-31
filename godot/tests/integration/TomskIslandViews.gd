extends SceneTree
## Actual T3 island, same geometry and actor physics as World. Run with:
## --script res://tests/integration/TomskIslandViews.gd -- <output dir>
const Island=preload("res://game/world/TomskIsland.gd")
var terrain:Island
var cam:=Camera3D.new()
var text_box:Label
var scale_caption:Label
var stage:=Node3D.new()
var output:String
var failed:=false
func _initialize()->void:run.call_deferred()

func label_at(parent:Node,pos:Vector2,caption:String,size:int,color:Color)->Label:
	var l:=Label.new();l.text=caption;l.position=pos
	l.add_theme_font_size_override("font_size",size)
	l.add_theme_color_override("font_color",color)
	l.add_theme_color_override("font_outline_color",Color(0.06,0.09,0.10,0.90))
	l.add_theme_constant_override("outline_size",5)
	parent.add_child(l);return l

func shoot(filename:String,title:String,details:String)->void:
	text_box.text=title;scale_caption.text=details
	for i in 16:await process_frame
	await RenderingServer.frame_post_draw
	var im:=root.get_texture().get_image()
	var err:=im.save_png(output.path_join(filename+".png"))
	print("SHOT ",filename," ",im.get_size()," saved=",err)
	if err!=OK:failed=true

func run()->void:
	var args:=OS.get_cmdline_user_args()
	if args.size() not in [1,2] or (args.size()==2 and args[1]!="top-only") or DisplayServer.get_name()=="headless":
		printerr("Needs a rendered viewport and output directory.");quit(2);return
	output=args[0];root.msaa_3d=Viewport.MSAA_4X
	root.add_child(stage)
	var we:=WorldEnvironment.new();var env:=Environment.new()
	env.background_mode=Environment.BG_COLOR;env.background_color=Color("#b7c8d6")
	env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color=Color("#cddbe5");env.ambient_light_energy=0.58
	env.tonemap_mode=Environment.TONE_MAPPER_FILMIC
	we.environment=env;stage.add_child(we)
	var sun:=DirectionalLight3D.new()
	sun.rotation_degrees=Vector3(-18,50,0);sun.light_energy=1.45;sun.light_color=Color("#fff0d6")
	stage.add_child(sun)
	terrain=Island.new();stage.add_child(terrain)
	stage.add_child(cam);cam.far=75000.0;cam.current=true
	var hud:=CanvasLayer.new();root.add_child(hud);hud.layer=110
	label_at(hud,Vector2(30,18),"UNBOUND    /    Томск    /    T3 · вода",19,Color("#c5dbb2"))
	text_box=label_at(hud,Vector2(28,48),"",32,Color("#ffffff"))
	scale_caption=label_at(hud,Vector2(30,98),"",16,Color("#f1e7d6"))
	var footer:=label_at(hud,Vector2.ZERO,"Масштаб 1:1 · OSM / Copernicus GLO-30 · внешняя вода — игровой уровень · без зданий и дорог",14,Color("#d9e3df"))
	footer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT);footer.offset_left=30;footer.offset_top=-38
	# All of the island, actual water polygons and the synthetic exterior ocean.
	cam.projection=Camera3D.PROJECTION_ORTHOGONAL;cam.size=25800.0
	cam.position=Vector3(0,12000,0);cam.look_at(Vector3.ZERO,Vector3.FORWARD)
	sun.light_specular=0.0 # diffuse cartographic light avoids a blown-out water glint
	await shoot("T3_01_top","Вид строго сверху","Север ↑ · реки и озёра OSM\nВнешняя вода: условные 65 м EGM2008")
	if args.size()==2: quit(int(failed));return
	sun.light_specular=0.5
	# Tighter elevated view across the real large Tom bend and rising right bank.
	var target:=Vector3(-1600,45,2820)
	terrain.prepare_focus(target,target)
	env.ambient_light_energy=0.33
	env.fog_enabled=true;env.fog_mode=Environment.FOG_MODE_DEPTH
	env.fog_depth_begin=2100;env.fog_depth_end=6200;env.fog_density=0.86
	env.fog_light_color=Color("#b7c8d6");env.fog_sky_affect=0.0
	sun.rotation_degrees=Vector3(-14,-90,0);sun.light_energy=1.85
	sun.shadow_enabled=true;sun.directional_shadow_max_distance=2600.0
	sun.directional_shadow_blend_splits=true;sun.shadow_blur=1.55
	RenderingServer.directional_shadow_atlas_set_size(4096,true)
	cam.projection=Camera3D.PROJECTION_PERSPECTIVE;cam.near=0.3;cam.fov=46
	cam.far=9000.0;cam.position=Vector3(-2900,320,3500);cam.look_at(target,Vector3.UP)
	await shoot("T3_04_tom","Долина Томи","Реальная геометрия большого русла и правобережный склон\nВертикальный масштаб не увеличен")
	# Supplemental Ushaika: same close T2 valley, now with actual mapped channel.
	target=Vector3(2750,45,450)
	terrain.prepare_focus(target,target)
	sun.rotation_degrees=Vector3(-9,-85,0);sun.light_energy=2.1
	cam.position=Vector3(2400,245,1400);cam.look_at(target,Vector3.UP)
	await shoot("T3_03_oblique","Высокий косой вид","Долина Ушайки · крупный вид ~200 м над целью\nПерепад 98,8 м; реальное русло, вертикаль 1:1")
	# Full-shape oblique check, shoreline remains geographically recognizable.
	env.fog_enabled=false;env.ambient_light_energy=0.58
	sun.shadow_enabled=false;sun.rotation_degrees=Vector3(-32,-45,0);sun.light_energy=1.45
	cam.projection=Camera3D.PROJECTION_ORTHOGONAL;cam.near=1.0;cam.far=75000.0
	cam.position=Vector3(9500,12500,17000);cam.look_at(Vector3(0,45,0),Vector3.UP);cam.size=17800
	await shoot("T3_05_overall","Общий облик острова","Реальная форма города, внешняя полоса берега и отдельная гидрография")
	stage.queue_free()
	await process_frame;await process_frame
	# Actual entry/runtime gameplay, shared atmospheric owner, actual actors.
	set_meta("resume_map",3)
	var w=preload("res://game/World.tscn").instantiate()
	root.add_child(w);current_scene=w
	for i in 100:await physics_frame
	terrain=w.tomsk as Island
	if not terrain:quit(3);return
	# Low mapped west edge, gentle 112m synthetic transition out to water.
	var base:=Vector3(-5357.2,0,39.0)
	var outward:=Vector3(-0.886,0,0.464).normalized()
	var tangent:=Vector3(-outward.z,0,outward.x)
	var eye:=base+outward*82.0
	var forward:=(outward*0.68+tangent*0.733).normalized()
	var right:=forward.cross(Vector3.UP)
	eye.y=terrain.height_at(eye)+1.70
	var car_pos:=eye+forward*11.0+right*3.1
	car_pos.y=terrain.height_at(car_pos)+0.15
	var foot:=eye+forward*8.6-right*2.7
	foot.y=terrain.height_at(foot)+0.15
	terrain.prepare_focus(foot,car_pos)
	w.car.reset_vehicle(Transform3D(Basis(Vector3.UP,0.65),car_pos))
	w.player.reset_to(foot)
	for i in 90:await physics_frame
	for ui in w.find_children("*","CanvasLayer",true,false):ui.visible=false
	for ui in w.find_children("*","Control",true,false):
		if not ui.get_parent() is Control:ui.visible=false
	cam=Camera3D.new();w.add_child(cam);cam.near=0.1;cam.far=24000;cam.fov=65;cam.position=eye
	cam.look_at(eye+forward,Vector3.UP);cam.make_current()
	await shoot("T3_02_ground","Вид с земли у воды","Камера 1,70 м; оптическая ось горизонтальна\nПлавный внешний берег, игровой персонаж и Sport")
	print("GROUND eye=",cam.global_position," foot=",w.player.position," car=",w.car.position," grounded=",w.player.grounded," wheels=",w.car.wheels.all(func(a):return a.grounded))
	if not w.player.grounded or not w.car.wheels.all(func(a):return a.grounded) or w.player.position.distance_to(foot)>15 or w.car.position.distance_to(car_pos)>15:failed=true
	w.vehicle_audio.bind_vehicle(null);w.queue_free();hud.queue_free()
	for i in 10:await process_frame
	quit(int(failed))

