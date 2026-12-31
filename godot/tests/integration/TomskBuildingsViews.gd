extends SceneTree
## Actual UnboundWorld from the production scene and radial map entry.
## Camera/overlay are diagnostic. Full overview loads same packed sectors, no
## extra near collision. No textures/facades added for these captures.
const Built=preload("res://game/world/TomskBuilt.gd")
var w
var t:Built
var cam:=Camera3D.new()
var headline:=Label.new()
var subtitle:=Label.new()
var output:=""
var top_only:=false
var metrics:Dictionary={}
var failed:=false
func _initialize()->void:run.call_deferred()
func frames(n:int)->void:
	for i in n:await process_frame
func label(at:Vector2,size:int,color:Color,text:String="")->Label:
	var l:=Label.new();l.position=at;l.text=text
	l.add_theme_font_size_override("font_size",size);l.add_theme_color_override("font_color",color);return l
func stats_frames(n:int)->Dictionary:
	var times:Array[float]=[]
	var before:=Time.get_ticks_usec()
	for i in n:
		await process_frame
		await RenderingServer.frame_post_draw
		var now:=Time.get_ticks_usec();times.append(float(now-before)/1000.0);before=now
	times.sort()
	return {"samples":n,"frame_interval_p50_ms":times[n/2],"frame_interval_p95_ms":times[mini(n-1,ceili(n*.95)-1)],"max_ms":times[-1],"engine_fps":Engine.get_frames_per_second(),"objects":int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),"primitives":int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),"calls":int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),"static_memory_bytes":int(Performance.get_monitor(Performance.MEMORY_STATIC))}
func shoot(file:String,title:String,detail:String,settle:int=18)->void:
	headline.text=title;subtitle.text=detail
	await frames(settle);await RenderingServer.frame_post_draw
	var im:=root.get_texture().get_image();var err:=im.save_png(output.path_join(file+".png"))
	print("T4_WORLD_CAPTURE ",file," ",im.get_size()," ",err)
	if err!=OK:failed=true
	metrics[file]={"visual":t.buildings.stats(),"render":await stats_frames(12)}
func pos(x:float,z:float,eye:float)->Vector3:
	var p:=Vector3(x,0,z);p.y=t.height_at(p)+eye;return p
func run()->void:
	if DisplayServer.get_name()=="headless" or not OS.get_cmdline_user_args().has("--t4-render-views"):quit(2);return
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--output="):output=a.trim_prefix("--output=")
	if output.is_empty():quit(2);return
	top_only=OS.get_cmdline_user_args().has("--t4-top-only")
	w=preload("res://game/World.tscn").instantiate()
	root.add_child(w);current_scene=w
	await frames(60)
	w.open_maps();w.radial.choose(w.MAPS.find("Томск"))
	await frames(150)
	t=w.tomsk as Built
	if not t or not t.buildings.stats().ready:printerr("T4 actual map entry failed");quit(3);return
	# Frame intervals with the real game still active on the grounded spawn.
	metrics["live_spawn"]={"render":await stats_frames(90),"buildings":t.buildings.stats(),"player_grounded":w.player.grounded,"car_wheels_grounded":w.car.wheels.all(func(q):return q.grounded)}
	print("T4_WORLD_LIVE ",JSON.stringify(metrics.live_spawn))
	# Keep World geometry, sky, sun and materials. Disable only active controls
	# and switch to a camera which cannot be moved by the player controller.
	w.set_process(false);w.set_physics_process(false)
	w.player.set_process(false);w.player.set_physics_process(false)
	for n in w.find_children("*","CanvasLayer",true,false):n.visible=false
	w.hud.hide();w.controls.hide();w.pause_panel.hide()
	w.add_child(cam);cam.current=true;cam.far=75000.0;cam.near=.20
	var world_env:WorldEnvironment=w.get_node("World")
	var env:Environment=world_env.environment
	var fog0:=env.fog_enabled;var vol0:=env.volumetric_fog_enabled
	var sun:DirectionalLight3D=w.get_node("Sun")
	var shadow0:=sun.shadow_enabled
	var sunrot0:=sun.rotation_degrees
	# Fixed camera and repeatable adjacent streaming measurements with renderer.
	var a:=pos(-1980,603,1.7);var b:=pos(-1875,603,1.7)
	cam.position=a;cam.look_at(a+Vector3(0,0,-1),Vector3.UP)
	t.prepare_focus(a,a);await frames(40)
	metrics["before_adjacent"]=t.buildings.stats()
	var times:Array[float]=[]
	for i in 12:
		var p:Vector3=b if i%2==0 else a
		var tick:=Time.get_ticks_usec();t.prepare_focus(p,p);times.append(float(Time.get_ticks_usec()-tick)/1000.0)
		await frames(8)
	var warm:=times.slice(1);warm.sort()
	metrics["rendered_adjacent"]={"first_full_prepare_ms":times[0],"warm_p50_ms":warm[warm.size()/2],"warm_p95_ms":warm[mini(warm.size()-1,ceili(warm.size()*.95)-1)],"all_ms":times,"after":t.buildings.stats()}
	print("T4_WORLD_ADJACENT ",JSON.stringify(metrics.rendered_adjacent))
	var ui:=CanvasLayer.new();ui.layer=120;root.add_child(ui)
	var size:=root.get_visible_rect().size
	var band:=ColorRect.new();band.color=Color(0.055,0.075,0.09,.94);band.size=Vector2(size.x,119);ui.add_child(band)
	ui.add_child(label(Vector2(24,12),15,Color("#9bd6c0"),"UNBOUND / ТОМСК 1:1    •    T4 — БЕЛАЯ ЗАСТРОЙКА В ИГРОВОМ WORLD"))
	headline=label(Vector2(22,33),34,Color("#f5f5ec"));ui.add_child(headline)
	subtitle=label(Vector2(25,82),18,Color("#dce8df"));ui.add_child(subtitle)
	var foot:=ColorRect.new();foot.color=Color(0.055,0.075,0.09,.94);foot.position=Vector2(0,size.y-41);foot.size=Vector2(size.x,41);ui.add_child(foot)
	ui.add_child(label(Vector2(24,size.y-32),14,Color("#c1d9cf"),"© OpenStreetMap contributors; © how-old-is-this.house, 2024 (ODbL)   ·   Рельеф Copernicus GLO-30   ·   Без вертикального преувеличения"))
	# Full-city inspection view, true north up, same 626 meshes as live runtime.
	env.fog_enabled=false;env.volumetric_fog_enabled=false
	sun.shadow_enabled=false
	sun.rotation_degrees=Vector3(-39,-45,0)
	if not t.buildings.load_overview_for_qa():printerr("T4 overview load failed");quit(4);return
	cam.projection=Camera3D.PROJECTION_ORTHOGONAL;cam.size=31900.0;cam.position=Vector3(0,29000,-500);cam.look_at(Vector3(0,0,-500),Vector3.FORWARD)
	await shoot("T4_WORLD_01_top","01   Весь Томск сверху","36 600 реальных записей; север сверху. Диагностический обзор: все 626 визуальных секторов, коллизии только у игрока.")
	if top_only:
		var f:=FileAccess.open(output.path_join("top-recapture-metrics.json"),FileAccess.WRITE);f.store_string(JSON.stringify(metrics,"\t"));f.close()
		w.vehicle_audio.bind_vehicle(null);w.queue_free();await frames(12);quit(1 if failed else 0);return
	# Street view from true eye height; forward vector is horizontal, not aimed uphill.
	var street:=pos(-2155.93775,-1828.46330,1.7)
	t.buildings.clear_overview_for_qa(street,street);t.prepare_focus(street,street)
	env.fog_enabled=fog0;env.volumetric_fog_enabled=vol0;sun.shadow_enabled=shadow0;sun.rotation_degrees=sunrot0
	cam.projection=Camera3D.PROJECTION_PERSPECTIVE;cam.fov=65;cam.position=street
	cam.look_at(Vector3(-2138.50711,street.y,-1887.96265),Vector3.UP)
	await shoot("T4_WORLD_02_ground","02   Улица Бакунина с земли","Камера строго горизонтальна, 1,70 м над текущим игровым рельефом. Дороги и фасады ещё не строились.",40)
	cam.fov=49;cam.position=Vector3(-2342.64,162.658,-1742.485);cam.look_at(Vector3(-2140.475,45.658,-1881.245),Vector3.UP)
	await shoot("T4_WORLD_03_oblique","03   Квартал на Воскресенской горе","Крупный наклонный ракурс: реальные пятна, разная этажность и горизонтальные кровли. Масштаб и перепады высот 1:1.")
	var dense:=Vector3(3885.01,0,-5042.742)
	t.prepare_focus(dense,dense)
	cam.fov=50;cam.position=Vector3(3618,285,-4760);cam.look_at(Vector3(3885,140,-5043),Vector3.UP)
	await shoot("T4_WORLD_04_dense","04   Плотный жилой квартал","Улица Ивана Черных 66 и окружение: различие частной и многоэтажной застройки, без фасадной детализации.",40)
	metrics["success"]=not failed
	var f:=FileAccess.open(output.path_join("render-metrics.json"),FileAccess.WRITE);f.store_string(JSON.stringify(metrics,"\t"));f.close()
	print("T4_WORLD_RENDER ",JSON.stringify(metrics))
	w.vehicle_audio.bind_vehicle(null);w.queue_free()
	await frames(30)
	quit(1 if failed else 0)
