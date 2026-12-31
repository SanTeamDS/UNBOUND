extends SceneTree
## Actual World entry. Only QA camera, no fake terrain or road texture.
const Roaded=preload("res://game/world/TomskRoaded.gd")
var w:Node3D
var t:Roaded
var cam:=Camera3D.new()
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
	print("T5 WORLD CAPTURE ",file," ",im.get_size()," ",err)
	if err!=OK:failed=true
	metrics[file]={"road":t.roads.stats(),"building":t.buildings.stats(),"render":await stats_frames(12)}
func pos(x:float,z:float,eye:float)->Vector3:
	var p:=Vector3(x,0,z);p.y=t.height_at(p)+eye;return p
func run()->void:
	if DisplayServer.get_name()=="headless" or not OS.get_cmdline_user_args().has("--t5-render-views"):quit(2);return
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--output="):output=a.trim_prefix("--output=")
	if output.is_empty():quit(2);return
	w=preload("res://game/World.tscn").instantiate();root.add_child(w);current_scene=w
	await frames(60)
	w.open_maps();w.radial.choose(w.MAPS.find("Томск"))
	await frames(150)
	t=w.tomsk as Roaded
	if not t or not t.roads.stats().ready or not t.buildings.stats().ready:printerr("T5 actual World map entry failed");quit(3);return
	metrics["live_spawn"]={"road":t.roads.stats(),"buildings":t.buildings.stats(),"render":await stats_frames(60),"grounded":w.player.grounded,"four_wheels":w.car.wheels.all(func(q):return q.grounded)}
	w.set_process(false);w.set_physics_process(false);w.player.set_process(false);w.player.set_physics_process(false)
	for n in w.find_children("*","CanvasLayer",true,false):n.visible=false
	w.hud.hide();w.controls.hide();w.pause_panel.hide()
	w.add_child(cam);cam.current=true;cam.far=75000.0;cam.near=.20
	var world_env:WorldEnvironment=w.get_node("World");var env:Environment=world_env.environment
	var fog0:=env.fog_enabled;var vol0:=env.volumetric_fog_enabled
	var sun:DirectionalLight3D=w.get_node("Sun");var shadow0:=sun.shadow_enabled;var sunrot0:=sun.rotation_degrees
	var ui:=CanvasLayer.new();ui.layer=120;root.add_child(ui)
	var size:=root.get_visible_rect().size
	var band:=ColorRect.new();band.color=Color(0.055,0.075,0.09,.94);band.size=Vector2(size.x,118);ui.add_child(band)
	ui.add_child(label(Vector2(24,12),15,Color("#9bd6c0"),"UNBOUND / ТОМСК 1:1     •     T5 — ДОРОЖНАЯ ГЕОМЕТРИЯ В РЕАЛЬНОМ WORLD"))
	headline=label(Vector2(22,33),34,Color("#f5f5ec"),"");ui.add_child(headline)
	subtitle=label(Vector2(25,82),18,Color("#dce8df"),"");ui.add_child(subtitle)
	var foot:=ColorRect.new();foot.color=Color(0.055,0.075,0.09,.94);foot.position=Vector2(0,size.y-41);foot.size=Vector2(size.x,41);ui.add_child(foot)
	ui.add_child(label(Vector2(24,size.y-32),14,Color("#c1d9cf"),"© OpenStreetMap contributors (ODbL);  Copernicus GLO-30  |  Серые — белая геометрия; охра — проверка. Непроверенные мостовые высоты не выданы за реальные."))
	env.fog_enabled=false;env.volumetric_fog_enabled=false;sun.shadow_enabled=false;sun.rotation_degrees=Vector3(-39,-45,0)
	if not t.buildings.load_overview_for_qa() or not t.roads.load_overview_for_qa():printerr("overview load failed");quit(4);return
	cam.projection=Camera3D.PROJECTION_ORTHOGONAL;cam.size=31900.0;cam.position=Vector3(0,29000,-600);cam.look_at(Vector3(0,0,-600),Vector3.FORWARD)
	await shoot("T5_WORLD_01_top","01   Весь Томск 1:1 сверху","Все дорожные визуальные сектора; отдельные мостовые отметки остаются на проверке. Снимок реальной карты.",65)
	if OS.get_cmdline_user_args().has("--t5-top-only"):
		var report:=FileAccess.open(output.path_join("top-recapture-metrics.json"),FileAccess.WRITE);report.store_string(JSON.stringify(metrics,"\t"));report.close()
		w.vehicle_audio.bind_vehicle(null);w.queue_free();await frames(30);quit(1 if failed else 0);return
	var street:=pos(-2110.56316,-1935.52393,1.70)
	t.roads.clear_overview_for_qa(street,street);t.buildings.clear_overview_for_qa(street,street);t.prepare_focus(street,street)
	env.fog_enabled=fog0;env.volumetric_fog_enabled=vol0;sun.shadow_enabled=shadow0;sun.rotation_degrees=sunrot0
	cam.projection=Camera3D.PROJECTION_PERSPECTIVE;cam.fov=65;cam.position=street
	cam.look_at(Vector3(-2079.65673,street.y,-1986.95147),Vector3.UP)
	await shoot("T5_WORLD_02_ground","02   Улица Бакунина, 1,70 м","Камера горизонтальна. Белая геометрия дороги на единственной существующей опоре T3; без текстур и новой физики.",60)
	cam.fov=57;cam.position=Vector3(-2840,475,-2090);cam.look_at(Vector3(-2150,55,-1690),Vector3.UP)
	t.prepare_focus(Vector3(-2470,0,-1930),Vector3(-2200,0,-1500))
	await shoot("T5_WORLD_03_oblique","03   Уклон и улицы под углом","Масштаб местности 1:1; вид на район центральной части, без изменения реального перепада высот.",60)
	var bridge:=Vector3(-1845,23,-1128)
	t.prepare_focus(bridge,bridge)
	cam.fov=52;cam.position=Vector3(-1792,79,-1058);cam.look_at(bridge,Vector3.UP)
	await shoot("T5_WORLD_04_bridge","04   Аптекарский мост — предварительный профиль","Инженерный T5: реальная ось, опора из T3, высота палубы расчётная; мост проверен Jolt в обоих направлениях.",55)
	metrics["success"]=not failed
	var f:=FileAccess.open(output.path_join("render-metrics.json"),FileAccess.WRITE);f.store_string(JSON.stringify(metrics,"\t"));f.close()
	print("T5 WORLD RENDER ",JSON.stringify(metrics))
	w.vehicle_audio.bind_vehicle(null);w.queue_free();await frames(30);quit(1 if failed else 0)
