extends SceneTree
## Actual World entry. QA-only camera and untextured fragment substitution.
const Roaded=preload("res://game/world/TomskRoaded.gd")
var w:Node3D
var t:Roaded
var cam:Camera3D
var headline:Label
var subtitle:Label
var output:=""
var metrics:Dictionary={}
var failed:=false
func _initialize()->void:run.call_deferred()
func frames(n:int)->void:
	for i in n:await process_frame
func label(at:Vector2,size:int,color:Color,txt:String)->Label:
	var l:=Label.new();l.position=at;l.text=txt;l.add_theme_font_size_override("font_size",size);l.add_theme_color_override("font_color",color);return l
func stats_frames(n:int)->Dictionary:
	var times:Array[float]=[]
	var before:=Time.get_ticks_usec()
	for i in n:
		await process_frame
		await RenderingServer.frame_post_draw
		var now:=Time.get_ticks_usec();times.append(float(now-before)/1000.0);before=now
	times.sort()
	return {"samples":n,"p50_ms":times[n/2],"p95_ms":times[mini(n-1,ceili(n*.95)-1)],"engine_fps":Engine.get_frames_per_second(),"objects":int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),"primitives":int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),"calls":int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),"static_memory":int(Performance.get_monitor(Performance.MEMORY_STATIC))}
func shoot(file:String,title:String,detail:String,settle:=40)->void:
	headline.text=title;subtitle.text=detail
	await frames(settle);await RenderingServer.frame_post_draw
	var im:=root.get_texture().get_image();var err:=im.save_png(output.path_join(file+".png"))
	print("T6 WHITEBOX QA CAPTURE ",file," ",im.get_size()," ",err)
	if err!=OK:failed=true
	metrics[file]={"road":t.roads.stats(),"building":t.buildings.stats(),"render":await stats_frames(12)}
func pos(x:float,z:float,eye:float)->Vector3:
	var p:=Vector3(x,0,z);p.y=t.height_at(p)+eye;return p

## T6 QA-only material substitution. Preserve every vertex displacement and
## normal calculation; changing MultiMesh terrain to StandardMaterial would
## incorrectly flatten the entire map to Y=0.
func qa_matte(mat:ShaderMaterial,color:Color,names:Array[StringName])->void:
	if mat==null:return
	var src:String=mat.shader.code
	var cut:int=src.find("void fragment()")
	assert(cut>0)
	var saved:Dictionary={}
	for n:StringName in names:saved[n]=mat.get_shader_parameter(n)
	var shader:=Shader.new()
	shader.code=src.substr(0,cut)+"void fragment(){ ALBEDO=vec3(%.5f,%.5f,%.5f); ROUGHNESS=1.0; SPECULAR=0.0; METALLIC=0.0; }\n"%[color.r,color.g,color.b]
	mat.shader=shader
	for n:StringName in saved:
		if saved[n]!=null:mat.set_shader_parameter(n,saved[n])
	print("T6_QA_MATTE vertex_prefix_preserved_chars=",cut)
func apply_qa_whitebox(world:Roaded)->void:
	var ground_names:Array[StringName]=[&"elevation",&"ground_noise",&"soil_color",&"soil_normal",&"soil_arm",&"baked",&"qa_hypsometry",&"physical_normals",&"shore_damp",&"bank_damp",&"coast_level",&"datum"]
	var water_names:Array[StringName]=[&"ocean",&"night",&"rain",&"shore_distance",&"wave_noise"]
	# Gray natural terrain, slightly darker bank, plain matte blue water.
	qa_matte(world._material,Color(0.66,0.66,0.66),ground_names)
	qa_matte(world._rim_material,Color(0.66,0.66,0.66),ground_names)
	qa_matte(world._coast_material,Color(0.65,0.65,0.65),ground_names)
	qa_matte(world._bank_material,Color(0.59,0.59,0.59),ground_names)
	qa_matte(world._water_material,Color(0.24,0.34,0.40),water_names)
	qa_matte(world._ocean_material,Color(0.24,0.34,0.40),water_names)
	if world.buildings and world.buildings._material:
		world.buildings._material.albedo_color=Color(0.88,0.88,0.88)
		world.buildings._material.roughness=1.0
	# Existing road group materials are already monochromatic non-textured;
	# preserve their distinctions (motor/walk/review/structure).
	for m:StandardMaterial3D in world.roads._mats:
		m.roughness=1.0
	print("T6_WHITEBOX_QA materials_override_only=true")

func run()->void:
	if DisplayServer.get_name()=="headless" or not (OS.get_cmdline_user_args().has("--t6-render-views") or OS.get_cmdline_user_args().has("--t5-render-views")):quit(2);return
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--output="):output=a.trim_prefix("--output=")
	if output.is_empty():quit(2);return
	w=preload("res://game/World.tscn").instantiate();root.add_child(w);current_scene=w
	await frames(60)
	w.open_maps();w.radial.choose(w.MAPS.find("Томск"))
	await frames(150)
	t=w.tomsk as Roaded
	if not t or not t.roads.stats().ready or not t.buildings.stats().ready:printerr("T6 actual World map entry failed");quit(3);return
	apply_qa_whitebox(t)
	metrics["live_spawn"]={"road":t.roads.stats(),"buildings":t.buildings.stats(),"render":await stats_frames(60),"grounded":w.player.grounded,"four_wheels":w.car.wheels.all(func(q):return q.grounded)}
	w.set_process(false);w.set_physics_process(false);w.player.set_process(false);w.player.set_physics_process(false)
	for n in w.find_children("*","CanvasLayer",true,false):n.visible=false
	w.hud.hide();w.controls.hide();w.pause_panel.hide()
	cam=Camera3D.new();w.add_child(cam);cam.current=true;cam.far=75000.0;cam.near=.20
	var world_env:WorldEnvironment=w.get_node("World");var env:Environment=world_env.environment
	var fog0:=env.fog_enabled;var vol0:=env.volumetric_fog_enabled
	var sun:DirectionalLight3D=w.get_node("Sun");var shadow0:=sun.shadow_enabled;var sunrot0:=sun.rotation_degrees
	var ui:=CanvasLayer.new();ui.layer=120;root.add_child(ui)
	var size:=root.get_visible_rect().size
	var band:=ColorRect.new();band.color=Color(0.055,0.075,0.09,.94);band.size=Vector2(size.x,118);ui.add_child(band)
	ui.add_child(label(Vector2(24,12),15,Color("#9bd6c0"),"UNBOUND / ТОМСК 1:1     •     T6 QA — ОДНОТОННАЯ ГЕОМЕТРИЯ, БЕЗ ТЕКСТУР"))
	headline=label(Vector2(22,33),34,Color("#f5f5ec"),"");ui.add_child(headline)
	subtitle=label(Vector2(25,82),18,Color("#dce8df"),"");ui.add_child(subtitle)
	var foot:=ColorRect.new();foot.color=Color(0.055,0.075,0.09,.94);foot.position=Vector2(0,size.y-41);foot.size=Vector2(size.x,41);ui.add_child(foot)
	ui.add_child(label(Vector2(24,size.y-32),14,Color("#c1d9cf"),"© OpenStreetMap contributors (ODbL);  Copernicus GLO-30  |  Диагностика: изменён только цвет фрагментов, реальные высоты/коллизии/геометрия сохранены."))
	if OS.get_cmdline_user_args().has("--t6-extra-only"):
		# Side-lit measured valley: lower viewing height and more legible relief.
		cam.projection=Camera3D.PROJECTION_PERSPECTIVE;cam.far=9000.0;cam.fov=52.0
		env.ambient_light_energy=0.25;env.fog_enabled=true;env.fog_mode=Environment.FOG_MODE_DEPTH
		env.fog_depth_begin=2100;env.fog_depth_end=6200;env.fog_density=.9;env.fog_light_color=Color("#b7c8d6");env.fog_sky_affect=0.0
		sun.rotation_degrees=Vector3(-9,-85,0);sun.light_energy=2.1;sun.shadow_enabled=true
		cam.position=Vector3(2400,245,1400);cam.look_at(Vector3(2750,45,450),Vector3.UP)
		t.prepare_focus(Vector3(2400,0,1400),Vector3(2750,45,450))
		await shoot("T6_QA_04_valley","04   Долина Ушайки — боковой свет","Высота камеры порядка 200 м над целью. Исходная геометрия 1:1, без вертикального усиления и текстур.",85)
		# Tight actual canopy diagnostic; the known source top survives and no
		# invented ground walls/structural columns are shown.
		var roof:=Vector3(3040.531,67.5,-1227.053)
		t.prepare_focus(roof,roof)
		cam.fov=55;cam.position=Vector3(3070,82,-1260);cam.look_at(Vector3(3040.531,65,-1227.053),Vector3.UP)
		sun.rotation_degrees=Vector3(-26,-55,0);sun.light_energy=1.3
		await shoot("T6_QA_05_roof","05   Проверка навеса OSM w166604072","Сохранена верхняя поверхность и её физическая опора; ложные стены удалены. Реальный нижний просвет не измерен.",65)
		metrics["success"]=not failed
		var extra:=FileAccess.open(output.path_join("extra-render-metrics.json"),FileAccess.WRITE);extra.store_string(JSON.stringify(metrics,"\t"));extra.close()
		w.vehicle_audio.bind_vehicle(null);w.queue_free();await frames(30);quit(1 if failed else 0);return
	env.fog_enabled=false;env.volumetric_fog_enabled=false;sun.shadow_enabled=false;sun.rotation_degrees=Vector3(-39,-45,0)
	if not t.buildings.load_overview_for_qa() or not t.roads.load_overview_for_qa():printerr("overview load failed");quit(4);return
	cam.projection=Camera3D.PROJECTION_ORTHOGONAL;cam.size=31900.0;cam.position=Vector3(0,29000,-600);cam.look_at(Vector3(0,0,-600),Vector3.FORWARD)
	await shoot("T6_QA_01_top","01   Весь Томск 1:1 сверху","Все дорожные визуальные сектора; отдельные мостовые отметки остаются на проверке. Снимок реальной карты.",65)
	if OS.get_cmdline_user_args().has("--t5-top-only"):
		var report:=FileAccess.open(output.path_join("top-recapture-metrics.json"),FileAccess.WRITE);report.store_string(JSON.stringify(metrics,"\t"));report.close()
		w.vehicle_audio.bind_vehicle(null);w.queue_free();await frames(30);quit(1 if failed else 0);return
	var street:=pos(-2110.56316,-1935.52393,1.70)
	t.roads.clear_overview_for_qa(street,street);t.buildings.clear_overview_for_qa(street,street);t.prepare_focus(street,street)
	env.fog_enabled=fog0;env.volumetric_fog_enabled=vol0;sun.shadow_enabled=shadow0;sun.rotation_degrees=sunrot0
	cam.projection=Camera3D.PROJECTION_PERSPECTIVE;cam.fov=65;cam.position=street
	cam.look_at(Vector3(-2079.65673,street.y,-1986.95147),Vector3.UP)
	await shoot("T6_QA_02_ground","02   Улица Бакунина, 1,70 м","Камера горизонтальна. Белая геометрия дороги на единственной существующей опоре T3; без текстур и новой физики.",60)
	cam.fov=57;cam.position=Vector3(-2840,475,-2090);cam.look_at(Vector3(-2150,55,-1690),Vector3.UP)
	t.prepare_focus(Vector3(-2470,0,-1930),Vector3(-2200,0,-1500))
	await shoot("T6_QA_03_oblique","03   Уклон и улицы под углом","Масштаб местности 1:1; вид на район центральной части, без изменения реального перепада высот.",60)
	metrics["success"]=not failed
	var f:=FileAccess.open(output.path_join("render-metrics.json"),FileAccess.WRITE);f.store_string(JSON.stringify(metrics,"\t"));f.close()
	print("T6 WORLD RENDER ",JSON.stringify(metrics))
	w.vehicle_audio.bind_vehicle(null);w.queue_free();await frames(30);quit(1 if failed else 0)
