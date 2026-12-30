extends SceneTree

var failed := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok: failed += 1

func frames(count: int) -> void:
	for i in count: await process_frame

func run() -> void:
	var world := preload("res://game/World.tscn").instantiate()
	world.preview_settings = true
	root.add_child(world)
	current_scene = world
	var m = world.menu
	await frames(24)
	var toggle = m.controls.vsync
	var initial: int = toggle.selected
	toggle.choose(1-initial)
	await frames(2)
	check(toggle.selected != initial and toggle._position > 0 and toggle._position < 1,"Toggle changes immediately and moves while paused")
	var sound: int = m.CATEGORIES.keys().find("Звук")
	m.tabs.get_child(sound).pressed.emit()
	await frames(2)
	var effect = m.tabs.get_child(sound).get_node("Motion")
	check(effect.sweep < 1 and effect.punch > 0,"Tab responds to activation")
	await frames(22)
	var volume = m.controls.engine_volume
	volume.choose(0)
	await frames(2)
	check(volume.selected == 0 and volume._position > 0 and volume._position < 0.8,"Slider interpolates")
	volume.choose(10)
	await frames(1)
	volume.choose(3)
	await frames(16)
	check(is_equal_approx(volume._position,0.3) and m.state.engine_volume == 3,"Latest input wins")
	m._section(1)
	m._section(sound)
	m._section(1)
	await frames(24)
	for row in m.pages[1].get_children():
		if row.modulate.a != 1.0: failed += 1
	check(m.pages[1].visible and effect.punch == 0 and effect.sweep == 1,"Rapid changes settle")
	m._request_exit()
	await frames(24)
	check(m.confirmation.visible and m.confirmation.modulate.a == 1 and m.choices[1].has_focus(),"Confirm keeps Yes focused")
	m._continue_editing()
	check(not m.confirmation.visible,"Cancel returns immediately")
	var done := InputEventKey.new()
	done.keycode = KEY_F10
	done.pressed = true
	root.push_input(done)
	check(m.confirmation.visible and m.actions.get_child(2).text.contains("F10"),"F10 opens save prompt")
	m._continue_editing()
	var reset := InputEventKey.new()
	reset.keycode = KEY_F1
	reset.pressed = true
	root.push_input(reset)
	check(m.state.engine_volume==m.DEFAULTS.engine_volume and m.actions.get_child(1).text.contains("F1"),"F1 restores defaults")
	m._change(3,"engine_volume")
	var stick := InputEventJoypadButton.new()
	stick.device = maxi(m.lab.pad,0)
	stick.button_index = JOY_BUTTON_LEFT_STICK
	stick.pressed = true
	root.push_input(stick)
	check(m.state.engine_volume==m.DEFAULTS.engine_volume and m.actions.get_child(1).text.contains("L3"),"L3 restores defaults")
	quit(1 if failed else 0)
