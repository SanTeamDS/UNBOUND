extends SceneTree
var fails:Array[String]=[]
var checks:=0
var report:={}
var graphics:=false
var out:String
func _initialize()->void:
	call_deferred("_run")
func check(v:bool,s:String)->void:
	checks+=1
	print(("PASS " if v else "FAIL ")+s)
	if not v:fails.append(s)
func frames(n:int)->void:
	for i in n:await process_frame
func push_key(k:int)->void:
	for down in [true,false]:
		var e:=InputEventKey.new()
		e.keycode=k
		e.physical_keycode=k
		e.pressed=down
		root.push_input(e,true)
func joy(b:int)->void:
	for down in [true,false]:
		var e:=InputEventJoypadButton.new()
		e.device=0
		e.button_index=b
		e.pressed=down
		root.push_input(e,true)
func tap(p:Vector2)->void:
	for down in [true,false]:
		var e:=InputEventScreenTouch.new()
		e.index=0
		e.position=p
		e.pressed=down
		root.push_input(e,true)
func shot(name:String)->void:
	if graphics:
		await RenderingServer.frame_post_draw
		var im:=root.get_texture().get_image()
		check(im and not im.is_empty() and im.save_png(out+name+".png")==OK,"real renderer snapshot "+name)
func _run()->void:
	out=ProjectSettings.globalize_path("res://../docs/tomsk-t17-t20-integration/qa-main-map/")
	graphics=DisplayServer.get_name()!="headless"
	if not ProjectSettings.globalize_path("user://").contains("T21"):
		push_error("Isolated profile required")
		quit(2)
		return
	var cfg:=ConfigFile.new()
	cfg.set_value("hud","visible",true)
	cfg.set_value("hud","zoom",1)
	cfg.save("user://tomsk-map-v1.cfg")
	change_scene_to_file("res://game/ui/shell/MainMenu.tscn")
	await frames(9)
	var shell=current_scene
	shell._show_home()
	shell.home.get_child(0).pressed.emit()
	var watchdog:=Time.get_ticks_msec()+90000
	while (not current_scene or current_scene.name!="World" and not "city_navigation" in current_scene) and Time.get_ticks_msec()<watchdog:await process_frame
	var w=current_scene
	if not w or not "city_navigation" in w:
		check(false,"Main menu launches World")
		quit(1)
		return
	await frames(20)
	var n=w.city_navigation
	check(n!=null and not n.enabled,"no overlay in Riverside")
	w.open_maps()
	w.radial.choose(w.MAPS.find("Томск"))
	for i in 65:await physics_frame
	check(w.map_index==3 and n.enabled and n.db.loaded,"existing selector enters Tomsk")
	check(n.mini_panel.visible and n.mini.visible,"minimap on Tomsk HUD")
	report.spawn=[w.player.global_position.x,w.player.global_position.y,w.player.global_position.z]
	var positions=[[Vector2(-2369.8536,37.3295),"проспект Ленина"],[Vector2(5546.9641,-5270.4245),"Иркутский тракт"],[Vector2(-2539.9383,-3182.1584),"улица Карла Маркса"],[Vector2(-624.1754,-123.0802),"проспект Фрунзе"]]
	var samples:=[]
	for p in positions:
		var q:Vector2=p[0]
		var at:=Vector3(q.x,0,q.y)
		at.y=w.tomsk.height_at(at)+1.
		var v=n.db.pick(at,Vector2.UP,0)
		var ss:String=n.db.names[v]
		samples.append([q.x,q.y,ss])
		check(ss==p[1],"OSM street "+p[1]+" -> "+ss)
	report.lookup=samples
	var at:=Vector3(-2369.8536,0,37.3295)
	at.y=w.tomsk.height_at(at)+.6
	w.player.global_position=at
	w.player.velocity=Vector3.ZERO
	w.player.reset_physics_interpolation()
	for i in 26:await physics_frame
	n._process(.4)
	n._process(.4)
	check(n.mini_title.text=="проспект Ленина","HUD resolves walked position using game body")
	await shot("T21-HUD")
	var initial:Vector3=w.player.global_position
	w.player.global_position=Vector3(initial.x+1.5,initial.y,initial.z+.5)
	n._process(.3)
	check(n.street!=0,"minor movement keeps street stable")
	check(n.db.pick(Vector3(9800,20,10400),Vector2.UP,0)==0,"unmapped margins never invent a street")
	var old_t=n.mini.turn
	var old_key:int=w.controls.bindings.keys.forward
	w.controls.bindings.keys.forward=KEY_J
	push_key(KEY_J)
	check(not n.opened,"A rebound walking key takes priority over atlas shortcut")
	w.controls.bindings.keys.forward=old_key
	push_key(KEY_J)
	await frames(2)
	check(n.opened and w.modal and paused,"J opens exclusive atlas modal")
	var frozen:Vector3=w.player.global_position
	await frames(12)
	check(frozen.is_equal_approx(w.player.global_position),"physics stays frozen in atlas")
	check(n.full.to_screen(n.full.subject).distance_to(n.full.size*.5)<1,"location projection centered")
	var z:float=n.full.mpp
	push_key(KEY_EQUAL)
	check(n.full.mpp<z,"keyboard zoom")
	var old:Vector2=n.full.map_center
	push_key(KEY_RIGHT)
	check(n.full.map_center.x>old.x,"arrow pans east")
	push_key(KEY_HOME)
	check(n.full.follow and n.full.map_center.distance_to(n.full.subject)<1,"recenter")
	n.full.set_zoom(2.5,n.full.size*.5)
	await frames(4)
	await shot("T21-Map")
	var scale_before:float=n.full.scale_m
	check(is_equal_approx(n.full.scale_m,n.full.scale_px*n.full.mpp) and n.full.scale_px>10.,"district ruler matches world metres")
	var safe_labels:=true
	for k in range(3,n.full._used.size()):safe_labels=safe_labels and Rect2(Vector2.ZERO,n.full.size).encloses(n.full._used[k])
	check(safe_labels,"street labels stay within district frame")
	var b0:float=n.full.mpp
	var s0:Vector2=n.full.get_global_rect().get_center()
	for ix in 2:
		var f:=InputEventScreenTouch.new()
		f.index=ix
		f.position=s0+Vector2(-55 if ix==0 else 55,0)
		f.pressed=true
		root.push_input(f,true)
	var move:=InputEventScreenDrag.new()
	move.index=1
	move.position=s0+Vector2(105,10)
	root.push_input(move,true)
	for ix in 2:
		var f:=InputEventScreenTouch.new()
		f.index=ix
		f.position=s0
		f.pressed=false
		root.push_input(f,true)
	check(n.full.mpp<b0 and n.touch.is_empty(),"two-finger pinch zoom and clean release")
	check(not n.full.destination.is_finite(),"Pinch does not set a marker")
	var target:Vector2=s0+Vector2(120,-30)
	tap(target)
	check(n.full.destination.distance_to(n.full.to_world(target-n.full.position))<.1 and n.mini.destination==n.full.destination,"Touch waypoint at projected city coordinates")
	push_key(KEY_DELETE)
	check(not n.mini.destination.is_finite(),"Delete clears both maps")
	var click:=InputEventMouseButton.new()
	click.button_index=MOUSE_BUTTON_RIGHT
	click.pressed=true
	click.position=target
	root.push_input(click,true)
	check(n.full.destination.is_finite(),"Right click sets waypoint")
	await frames(2)
	await shot("T21-Target")
	push_key(KEY_END)
	check(absf(n.full.map_center.length())<1 and n.full.mpp>19,"whole city fits map")
	await frames(4)
	await shot("T21-City")
	check(n.full.scale_m>scale_before and is_equal_approx(n.full.scale_m,n.full.scale_px*n.full.mpp),"city ruler changes to kilometres")
	var edge=n.full.limit_center(Vector2(1e10,-1e10))
	check(absf(edge.x)<=n.db.DIM.x*.5 and absf(edge.y)<=n.db.DIM.y*.5,"pan clamps at atlas bounds")
	tap(n.mode.get_global_rect().get_center())
	tap(n.mini_zoom.get_global_rect().get_center())
	tap(n.map_visible.get_global_rect().get_center())
	check(n.heading_up and n.zoom_idx==2 and not n.mini_on,"raw touchscreen settings")
	push_key(KEY_ESCAPE)
	await frames(2)
	check(not n.opened and not paused and not w.modal and not w.pause_panel.visible,"Escape restores gameplay without second pause")
	check(not n.mini.visible and n.mini_btn.visible,"hide minimap retains compact map opener")
	tap(n.mini_btn.get_global_rect().get_center())
	check(n.opened,"raw touch reopens from collapsed HUD")
	tap(n.map_visible.get_global_rect().get_center())
	tap(n.close_btn.get_global_rect().get_center())
	await frames(2)
	check(not n.opened,"raw touch closes")
	n._process(.25)
	await shot("T21-MiniTarget")
	w.open_pause()
	await frames(4)
	n.pause_entry.grab_focus()
	joy(JOY_BUTTON_A)
	await frames(3)
	check(n.opened and not w.pause_panel.visible and paused,"gamepad opens from native pause")
	joy(JOY_BUTTON_DPAD_DOWN)
	check(n.options.is_ancestor_of(root.gui_get_focus_owner()),"Down reaches map options")
	joy(JOY_BUTTON_DPAD_UP)
	check(n.actions.is_ancestor_of(root.gui_get_focus_owner()),"Up returns to actions")
	joy(JOY_BUTTON_X)
	check(n.mini.destination==n.full.map_center,"Pad marks center")
	n.pad_pan=Vector2.RIGHT
	w.driver.pad_changed.emit(-1)
	check(n.pad_pan==Vector2.ZERO,"Unplug stops panning")
	joy(JOY_BUTTON_RIGHT_SHOULDER)
	check(n.full.mpp<1.4,"bumper zoom")
	joy(JOY_BUTTON_B)
	await frames(2)
	check(not n.opened and paused and w.pause_panel.visible,"gamepad Back returns to native pause")
	w._resume()
	await frames(4)
	n.heading_up=false
	n.zoom_idx=0
	n._load_prefs()
	check(n.heading_up and n.zoom_idx==2 and n.mini_on,"persisted settings reload")
	w.player.rotation.y=1.2
	n._process(.25)
	check(absf(n.mini.turn-old_t)>.1 and n.mini.direction.distance_to(Vector2(-w.player.global_basis.z.x,-w.player.global_basis.z.z).normalized())<.01,"heading-up follows character, not free camera")
	push_key(KEY_T)
	await frames(3)
	check(w.radial.visible and not n.opened,"T still opens locations")
	w.radial.choose(1)
	await frames(8)
	check(not n.visible and not n.pause_entry.visible and not paused,"switch away removes map and releases input")
	# Layout-only stress: smallest supported landscape canvas and a tall narrow layout.
	# Re-enable Tomsk to exercise real HUD hierarchy and saved configuration.
	w.open_maps()
	w.radial.choose(w.MAPS.find("Томск"))
	for i in 12:await physics_frame
	n.open_chart()
	for dims in [Vector2(640,360),Vector2(400,720)]:
		n.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		n.size=dims
		n._layout()
		await frames(4)
		var fits:=true
		var view:=Rect2(Vector2.ZERO,dims).grow(2.)
		for button in n.btns:fits= fits and view.encloses(button.get_global_rect())
		check(fits and n.full.size.y>95 and n.full.position.y>=60,"all touch actions reachable in "+str(dims))
	n.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	n.request_close()
	# Exercise the existing approach/entry, not an assignment to drive state.
	for i in 36:await physics_frame
	w.reset_player()
	for i in 90:await physics_frame
	var feet:Vector3=w.session.exit_floor()
	if feet.is_finite():
		w.tomsk.prepare_focus(feet,w.car.position)
		w.player.reset_to(feet+Vector3.UP*.08)
		for i in 50:await physics_frame
	report.seat_preconditions={"feet":str(feet),"can_board":w.session.can_board(),"door_clear":w.session.door_clear(),"grounded":w.player.grounded}
	if w.session.can_board() and feet.is_finite():w.session.enter()
	for i in 360:
		await physics_frame
		if w.session.state=="drive":break
	report.vehicle_state=w.session.state
	check(w.session.state=="drive","existing Sport entry completes before vehicle navigation")
	if w.session.state=="drive":
		n._process(.4)
		check(n.actor_at.distance_to(w.car.global_position)<1. and n.head.distance_to(Vector2(-w.car.global_basis.z.x,-w.car.global_basis.z.z).normalized())<.05,"car marker uses chassis position and heading")
		push_key(KEY_J)
		check(w.modal and n.opened and not w.driver.enabled,"atlas blocks driving controls")
		push_key(KEY_ESCAPE)
		check(w.session.state=="drive" and not paused and w.driver.enabled,"closing restores driving, not walking")
	var micro:Array[int]=[]
	for i in 128:
		var t:=Time.get_ticks_usec()
		var q:=at+Vector3(sin(i*.17)*100.,0.,cos(i*.1)*120.)
		n.db.pick(q,Vector2.UP,0)
		micro.append(Time.get_ticks_usec()-t)
	micro.sort()
	report.warm_lookup_us={ "p50":micro[64],"p95":micro[121],"max":micro[-1] }
	report.checks=checks
	report.fails=fails
	report.renderer=DisplayServer.get_name()
	report.peak_cold_tile_us=n.db.max_reads_us
	report.mini_draw_last_us=n.mini.last_us
	report.full_draw_peak_us=n.full.peak_us
	report.profile=ProjectSettings.globalize_path("user://")
	var f:=FileAccess.open(out+("render" if graphics else "headless")+"-qa.json",FileAccess.WRITE)
	if f:f.store_string(JSON.stringify(report,"  "))
	print("T21_RESULT ",JSON.stringify(report))
	w.vehicle_audio.bind_vehicle(null)
	var audio:=root.get_node_or_null("CityAudioFX")
	if audio and audio.enabled:audio.ui.stop()
	w.queue_free()
	var deadline:=Time.get_ticks_msec()+150
	while Time.get_ticks_msec()<deadline:
		OS.delay_msec(4)
		await process_frame
	quit(0 if fails.is_empty() else 1)


