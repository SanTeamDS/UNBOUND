extends SceneTree
var fails:=0
var checks:=0
var w:Node
var r:Control

func _initialize()->void:
	run.call_deferred()

func check(ok:bool,title:String)->void:
	checks+=1
	if not ok:
		fails+=1
		push_error(title)
	else:print("PASS ",title)

func key(code:int,down:=true)->void:
	var e:=InputEventKey.new()
	e.keycode=code
	e.physical_keycode=code
	e.pressed=down
	root.push_input(e,true)

func tap(code:int)->void:
	key(code)
	key(code,false)

func joy(code:int)->void:
	for down in [true,false]:
		var e:=InputEventJoypadButton.new()
		e.button_index=code
		e.pressed=down
		root.push_input(e,true)

func axis(code:int,v:float)->void:
	var e:=InputEventJoypadMotion.new()
	e.axis=code
	e.axis_value=v
	root.push_input(e,true)

func touch(point:Vector2,hold:=false)->void:
	for down in [true,false]:
		var event:=InputEventScreenTouch.new()
		event.position=point
		event.pressed=down
		root.push_input(event,true)
		if down and hold:r.pressed_at-=650

func shot(id:String)->void:
	for i in 17:await process_frame
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://../wheel-"+id+".png")

func run()->void:
	if not ProjectSettings.globalize_path("user://").contains("T21-wheel"):
		quit(2)
		return
	change_scene_to_file("res://game/World.tscn")
	await scene_changed
	w=current_scene
	r=w.radial
	r.favorites.clear()
	r.speed=0
	for i in 45:await process_frame
	tap(KEY_TAB)
	check(r.visible and paused and "views" not in r.items,"Foot context")
	tap(KEY_UP)
	check(r.selected==0,"Up selects north")
	await shot("foot")
	tap(KEY_R)
	check("locate" in r.favorites,"Pin locator")
	tap(KEY_F)
	check(r.page==11 and r.items==["locate"],"Open favorites")
	tap(KEY_UP)
	tap(KEY_ENTER)
	check(not paused and w.hud.track_car,"Locate without moving player")
	key(KEY_TAB)
	r.opened_at-=350
	tap(KEY_UP)
	key(KEY_TAB,false)
	check(not w.hud.track_car and not paused,"Hold and release quick action")
	w.open_radial()
	var top:Vector2=r.size*.5+Vector2.UP*200*r._scale_factor()
	touch(top,true)
	check(r.visible and not w.hud.track_car and not "locate" in r.favorites,"Touch hold unpins without activating")
	touch(r._tool_rect(1).get_center())
	touch(top)
	check("locate" in r.favorites and not w.hud.track_car,"Footer pin picks an action without activating")
	touch(r.size*.5)
	check(not w.modal,"Touch center closes")
	w.open_radial()
	r.choose(r.items.find("stats"))
	check(w.pause_panel.visible and w.pause_panel._statistics.visible and paused,"Statistics owns input")
	w.pause_panel._back()
	w._resume()
	tap(KEY_TAB)
	axis(JOY_AXIS_LEFT_X,1.)
	joy(JOY_BUTTON_A)
	check(r.page==4,"Stick enters weather")
	axis(JOY_AXIS_LEFT_X,.95)
	check(r.selected==-1,"No inherited selection")
	axis(JOY_AXIS_LEFT_X,0)
	axis(JOY_AXIS_LEFT_Y,1)
	check(r.selected==3,"Down selects southern sector")
	axis(JOY_AXIS_LEFT_Y,0)
	check(r.selected==-1,"Neutral cancels stick selection")
	joy(JOY_BUTTON_DPAD_RIGHT)
	axis(JOY_AXIS_LEFT_X,.03)
	check(r.selected==2,"Stick noise preserves D-pad focus")
	joy(JOY_BUTTON_B)
	check(r.page==-1,"Back returns to root")
	r.close()
	w.open_maps()
	tap(KEY_RIGHT)
	tap(KEY_ENTER)
	check(r.page==13 and w.map_index==0,"Map change waits")
	tap(KEY_ENTER)
	check(r.page==13,"No implicit confirmation")
	tap(KEY_ESCAPE)
	tap(KEY_ESCAPE)
	check(not paused and w.map_index==0,"Cancel returns to play")
	for mode in [1,2]:
		r.speed=mode
		w.open_radial()
		await process_frame
		check(w.modal and not paused and is_equal_approx(Engine.time_scale,.25 if mode==1 else 1.),"Optional time mode "+str(mode))
		r.close()
		check(Engine.time_scale==1. and not w.modal,"Restore time")
	r.speed=0
	for i in 6:await process_frame
	w.interact()
	for i in 360:
		if w.session.state=="drive":break
		await process_frame
	check(w.session.state=="drive","Enter Sport")
	w.open_radial()
	check(r.items.size()==8 and "locate" not in r.items,"Eight driving actions")
	tap(KEY_RIGHT)
	await shot("drive")
	tap(KEY_ENTER)
	check(r.page==2,"East opens lights")
	var previous:bool=w.headlights
	tap(KEY_UP)
	tap(KEY_ENTER)
	check(r.visible and paused and w.headlights!=previous,"Lights toggle without closing")
	var saved:=ConfigFile.new()
	check(saved.load(r.PREFS)==OK and "locate" in saved.get_value("wheel","items",[]),"Favorites persist")
	tap(KEY_R)
	tap(KEY_E)
	await shot("lights")
	tap(KEY_ESCAPE)
	tap(KEY_Q)
	tap(KEY_ENTER)
	check(r.page==5,"Vehicle")
	tap(KEY_DOWN)
	tap(KEY_ENTER)
	check(r.page==13 and not w.resetting,"Reset guarded")
	tap(KEY_ESCAPE)
	tap(KEY_ESCAPE)
	tap(KEY_ESCAPE)
	check(not paused and w.driver.enabled,"Driver control restored")
	tap(KEY_TAB)
	tap(KEY_F)
	check(r.items==["head"],"Favorites filtered for current context")
	tap(KEY_UP)
	tap(KEY_R)
	check(r.page==-1 and r.visible,"Unpinning last relevant item returns to root")
	tap(KEY_TAB)
	r.favorites.clear()
	r._save()
	w.vehicle_audio.bind_vehicle(null)
	var audio:=root.get_node_or_null("CityAudioFX")
	if audio and audio.enabled:audio.ui.stop()
	w.queue_free()
	await process_frame
	var deadline:=Time.get_ticks_msec()+180
	while Time.get_ticks_msec()<deadline:
		OS.delay_msec(4)
		await process_frame
	print("WHEEL ",checks," checks, ",fails," failures")
	quit(1 if fails else 0)
