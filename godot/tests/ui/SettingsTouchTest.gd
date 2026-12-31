extends SceneTree

var failed := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok: failed += 1

func tap(start: Vector2, delta := Vector2.ZERO) -> void:
	var press := InputEventScreenTouch.new()
	press.pressed = true
	press.position = start
	root.push_input(press,true)
	if delta != Vector2.ZERO:
		var drag := InputEventScreenDrag.new()
		drag.position = start+delta
		drag.relative = delta
		root.push_input(drag,true)
	press.pressed = false
	press.position = start+delta
	root.push_input(press,true)

func run() -> void:
	var w := preload("res://game/World.tscn").instantiate()
	w.preview_settings = true
	root.add_child(w)
	current_scene = w
	var m = w.menu
	for i in 4: await process_frame
	check(m.backdrop.size == root.get_visible_rect().size and m.tabs.get_child_count()==6,"Full viewport with six tabs")
	for tab in m.tabs.get_children():
		check(tab.is_visible_in_tree() and m.safe_rect.encloses(tab.get_global_rect()),tab.text)
	check(m.controls.vsync.binary and not m.controls.fps.binary,"Switch and stepped field")
	var initial: int = m.state.vsync
	tap(m.controls.vsync.get_global_rect().get_center())
	check(m.state.vsync!=initial and not m.picker.visible,"Tap toggles without popup")
	var e := InputEventMouseButton.new()
	e.position = m.controls.vsync.get_global_rect().get_center()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	root.push_input(e,true)
	e.pressed = false
	root.push_input(e,true)
	check(m.state.vsync==initial and not m.controls.vsync.get_popup().visible,"Mouse toggles exactly once")
	var sound: int = m.CATEGORIES.keys().find("Звук")
	tap(m.tabs.get_child(sound).get_global_rect().get_center())
	for i in 3: await process_frame
	check(m.pages[sound].visible and m.tabs.get_child(sound).button_pressed,"Tap changes tab")
	var width: float = m.pages[sound].size.x
	for section in ["Автомобиль", "Управление"]:
		var index: int = m.CATEGORIES.keys().find(section)
		tap(m.tabs.get_child(index).get_global_rect().get_center())
		for i in 4: await process_frame
		check(m.pages[index].size.x == width, "Stable list width " + section)
		if section == "Автомобиль":
			var viewport_rect: Rect2 = m.scroll.get_global_rect()
			m.controls.drive.grab_focus()
			for i in 4: await process_frame
			check(m.scroll.get_global_rect() == viewport_rect, "Drive help keeps list height")
	check(not m.GROUPS["Управление"].has("Геймпад"),"No duplicate gamepad block")
	var panel = m.assignments_panel
	for device in 4:
		tap(m.device_buttons[device].get_global_rect().get_center())
		await process_frame
		check(panel.is_visible_in_tree() and panel.mode == [1,3,2,0][device] and not m.sheet.visible,"Device editor " + str(device))
		if device==0:
			check(panel.is_ancestor_of(m.bindings.buttons.jump),"Foot bindings live in keyboard editor")
		if device==2:
			var pad_buttons = panel.body.find_children("*","Button",true,false)
			check(pad_buttons.any(func(b): return b.text=="RT") and pad_buttons.any(func(b): return b.text=="Левый стик ←"),"Gamepad shows named controls")
		if device in [0,2]:
			check(panel.body.get_child_count() >= panel.profile.ACTIONS.size()+1,"Full action list")
		tap(panel.back_button.get_global_rect().get_center())
		await process_frame
		check(m.sheet.is_visible_in_tree() and m.device_buttons[device].has_focus(),"Return to device button")
	tap(m.tabs.get_child(sound).get_global_rect().get_center())
	for i in 3: await process_frame
	var area: Rect2 = m.controls.engine_volume.get_global_rect()
	tap(area.get_center(),Vector2(-area.size.x*.47,0))
	check(m.state.engine_volume==0 and not m.picker.visible,"Horizontal drag sets volume")
	tap(area.get_center(),Vector2(0,-55))
	check(m.state.engine_volume==0,"Vertical drag preserves volume")
	tap(m.tabs.get_child(0).get_global_rect().get_center())
	for i in 3: await process_frame
	var fps: Rect2 = m.controls.fps.get_global_rect()
	tap(fps.get_center()+Vector2.LEFT*(fps.size.x*.44))
	var low: String = m.info.text
	tap(fps.get_center()+Vector2.RIGHT*(fps.size.x*.44))
	check(m.state.fps==5 and low!=m.info.text and m.info.text.contains("CPU"),"Help reflects specific value")
	tap(Vector2(fps.position.x+9,fps.get_center().y))
	check(m.state.fps==4, "Arrow steps down without jumping to minimum")
	if m.mobile:
		check(not m.controls.has("rtgi") and not m.controls.has("ssr") and m.controls.scale.steps().size()==4,"Mobile filters unsupported options")
	m._request_exit()
	for i in 2: await process_frame
	check(m.choices.size()==2 and m.choices[1].has_focus(),"Yes selected")
	tap(m.choices[0].get_global_rect().get_center())
	await scene_changed
	check(not paused and current_scene.home.get_child(1).has_focus(),"No returns to Settings in main menu")
	quit(1 if failed else 0)
