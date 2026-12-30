extends SceneTree
## Run with a graphical renderer and isolated settings.
var menu
var failed := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ",label)
	if not ok: failed += 1

func pad(code: JoyButton) -> void:
	for down in [true,false]:
		var event := InputEventJoypadButton.new()
		event.device = maxi(menu.lab.pad,0)
		event.button_index = code
		event.pressed = down
		root.push_input(event)

func capture(label: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("user://"+label+".png")

func run() -> void:
	var shell := preload("res://game/ui/shell/MainMenu.tscn").instantiate()
	root.add_child(shell)
	current_scene = shell
	for i in 115: await process_frame
	shell.home.get_child(1).grab_focus()
	shell.home.get_child(1).button_down.emit()
	for i in 4: await process_frame
	await capture("button")
	shell._start(true)
	for i in 6: await process_frame
	await capture("loading")
	await scene_changed
	menu = current_scene.menu
	for i in 22: await process_frame
	menu._section(1)
	pad(JOY_BUTTON_DPAD_UP)
	check(menu.tabs.get_child(1).has_focus(),"Up reaches the active tab")
	pad(JOY_BUTTON_DPAD_RIGHT)
	check(menu.tabs.get_child(2).has_focus(),"Horizontal tab navigation")
	pad(JOY_BUTTON_DPAD_LEFT)
	pad(JOY_BUTTON_A)
	check(menu.controls.scale.has_focus(),"A returns to the first field")
	check(menu.compare.text.ends_with("Y") and menu.tuning.text.ends_with("X"),"Controller hints")
	for i in 24: await process_frame
	await capture("graphics")
	if menu.controls.has("filter"):
		menu.controls.filter.grab_focus()
		menu.controls.filter.choose(1)
		var first: String = menu.info.text
		menu._accept()
		pad(JOY_BUTTON_DPAD_DOWN)
		check(menu.info.text!=first and menu.info.text.contains("FSR 2") and menu.state.filter==1,"FSR preview explains choices before applying")
		pad(JOY_BUTTON_B)
		check(menu.info.text==first,"Cancel restores FSR explanation")
		menu.controls.filter.choose(2)
		for i in 12: await process_frame
		await capture("fsr2")
		menu.controls.filter.choose(1)
	if menu.controls.has("rt_shadows"):
		var master = menu.controls.rt_master
		master.grab_focus()
		check(not menu.rt_fold.visible and not menu.controls.rtgi.is_visible_in_tree(),"RT starts collapsed")
		pad(JOY_BUTTON_DPAD_DOWN)
		check(menu.controls.lod.has_focus(),"Hidden effects skipped by controller")
		master.grab_focus()
		pad(JOY_BUTTON_A)
		for i in 4: await process_frame
		check(menu.rt_list.modulate.a>0 and menu.rt_list.modulate.a<1,"Animated RT expansion")
		for i in 22: await process_frame
		check(menu.controls.rt_shadows.selected==1 and not menu.controls.rt_shadow_quality.disabled,"RT effect enabled")
		await capture("rt")
		menu.controls.rt_shadow_quality.choose(2)
		master.choose(0)
		for i in 19: await process_frame
		check(not menu.rt_fold.visible and not current_scene.presentation.road_rt,"RT off removes compositor")
		await capture("closed")
		master.choose(1)
		master.choose(0)
		master.choose(1)
		for i in 22: await process_frame
		check(menu.rt_fold.visible and menu.controls.rt_shadow_quality.selected==2,"Rapid changes preserve quality")
		master.choose(0)
		for i in 15: await process_frame
	menu.controls.night.grab_focus()
	menu.controls.night.choose(1 if menu.before.night!=1 else 0)
	var draft: Dictionary = menu.state.duplicate()
	for i in 24: await process_frame
	await capture("tabs")
	pad(JOY_BUTTON_Y)
	pad(JOY_BUTTON_X)
	for i in 35: await process_frame
	var view = menu.preview
	check(view.split and view.reference!=null and menu.state==draft,"Split uses saved frame and draft")
	pad(JOY_BUTTON_DPAD_LEFT)
	check(is_equal_approx(view.ratio,0.45),"D-pad adjusts divider")
	await capture("split")
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	touch.position = view.size*0.7
	root.push_input(touch,true)
	check(is_equal_approx(view.ratio,0.7),"Touch adjusts divider")
	touch = touch.duplicate()
	touch.pressed = false
	root.push_input(touch,true)
	for pressed in [true,false]:
		var mouse := InputEventMouseButton.new()
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.pressed = pressed
		mouse.position = view.size*0.35
		root.push_input(mouse,true)
	check(is_equal_approx(view.ratio,0.35),"Mouse adjusts divider")
	pad(JOY_BUTTON_A)
	check(not view.split and view.before,"A returns to full reference")
	pad(JOY_BUTTON_B)
	check(not menu.comparing and menu.state==draft and view.reference==null,"B releases reference and restores draft")
	pad(JOY_BUTTON_X)
	check(current_scene.tuning.visible,"X opens physics")
	current_scene.tuning.close()
	menu._cancel()
	await scene_changed
	for i in 12: await process_frame
	quit(1 if failed else 0)
