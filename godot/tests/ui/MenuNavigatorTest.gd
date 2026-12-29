extends SceneTree

const MenuNavigator := preload("res://game/ui/shell/MenuNavigator.gd")

var failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		failed += 1


func _screen(navigator: Control) -> VBoxContainer:
	var screen := VBoxContainer.new()
	screen.hide()
	navigator.add_child(screen)
	return screen


func _button(screen: Control, label: String) -> Button:
	var button := Button.new()
	button.text = label
	screen.add_child(button)
	return button


func _run() -> void:
	var navigator := MenuNavigator.new()
	root.add_child(navigator)
	var main := _screen(navigator)
	var play := _button(main, "Play")
	var options := _button(main, "Options")
	var preferences := _screen(navigator)
	var graphics := _button(preferences, "Graphics")
	var sound := _button(preferences, "Sound")
	var picker := _screen(navigator)
	var resolution := _button(picker, "Resolution")

	await process_frame
	_check(navigator.push_screen(main, play) and play.has_focus(), "Root opens with initial focus")
	_check(not navigator.request_back() and navigator.depth() == 1, "Fresh back at root belongs to the caller")
	options.grab_focus()
	_check(navigator.push_screen(preferences, graphics) and graphics.has_focus() and not main.visible,
		"Push hides the root and focuses the new screen")
	_check(not navigator.push_screen(main) and navigator.depth() == 2, "Duplicate screens are rejected")
	sound.grab_focus()
	_check(navigator.push_screen(picker) and resolution.has_focus() and not preferences.visible,
		"Default focus is the first focusable control")
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	root.push_input(escape)
	escape.pressed = false
	root.push_input(escape)
	_check(navigator.current_screen() == picker, "Raw back input leaves routing to the input owner")
	_check(navigator.request_back() and navigator.current_screen() == preferences and sound.has_focus(),
		"Back restores the previous screen and its last focus")
	_check(navigator.request_back() and navigator.depth() == 2, "Duplicate back in one frame is consumed")
	await process_frame
	_check(navigator.request_back() and options.has_focus() and navigator.depth() == 1,
		"Back on the next frame restores root focus")
	_check(navigator.request_back() and navigator.depth() == 1, "Duplicate back cannot fall through to root")

	_check(navigator.push_screen(preferences, graphics), "Popped screen can reopen")
	options.free()
	_check(navigator.pop_screen() and play.has_focus(), "Freed focus target falls back to initial focus")
	play.disabled = true
	var quit_button := _button(main, "Quit")
	_check(navigator.push_screen(preferences), "Screen can open over a disabled focus target")
	preferences.queue_free()
	await process_frame
	_check(navigator.depth() == 1 and quit_button.has_focus(), "Removing current screen restores eligible focus")
	navigator.clear()
	_check(navigator.depth() == 0 and navigator.current_screen() == null and not main.visible,
		"Clear hides the active screen and empties the stack")
	quit(1 if failed else 0)
