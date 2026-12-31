extends Control

const Motion := preload("res://game/ui/shell/MenuMotion.gd")

const WORLD := "res://game/World.tscn"
# Keep script initialization on the main thread. Only stream scene assets in the worker.
const WorldScript := preload("res://game/World.gd")
const ART := preload("res://game/ui/shell/Breakout.png")
const INK := Color("#141310")
const ORANGE := Color("#ff4815")
const LOGO := Rect2(14, 58, 850, 157)
var navigator := preload("MenuNavigator.gd").new()
var controls := preload("MenuInput.gd").new()
const Style := preload("BreakoutStyle.gd")
var return_focus := -1
var home: VBoxContainer
var credits: VBoxContainer
var confirm_exit: VBoxContainer
var hint := Label.new()
var intro: Tween
var loading := false
var previous_back := true
var wordmark := TextureRect.new()
var face := Style.font(true)
var poster := TextureRect.new()
var print_material := ShaderMaterial.new()
var control_settings: Control

func _ready() -> void:
	previous_back = get_tree().quit_on_go_back
	get_tree().quit_on_go_back = false
	poster.texture = ART
	poster.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	poster.mouse_filter = MOUSE_FILTER_IGNORE
	print_material.shader = preload("Poster.gdshader")
	poster.material = print_material
	add_child(poster)
	poster.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(navigator)
	navigator.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(controls)
	control_settings = preload("res://game/ui/ControlSettingsPanel.gd").new()
	add_child(control_settings)
	control_settings.closed.connect(func(): controls.set_process_input(true))
	controls.cancel_requested.connect(_back)
	controls.device_changed.connect(_hint)
	navigator.screen_changed.connect(_screen_changed)
	home = _page()
	_button(home, "Запуск", _start)
	_button(home, "Настройки", _start.bind(true))
	_button(home, "Моды (скоро)")
	_button(home, "Лаборатория (скоро)")
	_button(home, "Авторы", func(): navigator.push_screen(credits))
	_button(home, "Выход", func(): navigator.push_screen(confirm_exit))
	_button(home, "Настройки управления", func(): controls.set_process_input(false); control_settings.open())
	credits = _page()
	_label(credits, "Авторы", 36)
	_label(credits, "TeamDS   /   Разработка UNBOUND\nGodot Engine   /   Jolt Physics\n\nПерсонаж   /   MakeHuman\nАнимации   /   Kevin Iglesias\nQuaternius   /   KinemIQ\n\nШрифты   /   Golos Text\nRoboto Condensed   ·   SIL OFL", 20)
	_button(credits, "Назад", _back)
	confirm_exit = _page()
	_label(confirm_exit, "Выйти из игры?", 34)
	_button(confirm_exit, "Остаться", _back)
	_button(confirm_exit, "Выйти", get_tree().quit)
	add_child(hint)
	hint.add_theme_font_override("font", Style.font())
	hint.add_theme_color_override("font_color", INK)
	hint.add_theme_font_size_override("font_size", 17)
	_hint(controls.last_device)
	var atlas := AtlasTexture.new()
	atlas.atlas = ART
	atlas.region = LOGO
	wordmark.texture = atlas
	wordmark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	wordmark.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(wordmark)
	resized.connect(_layout)
	_layout()
	if OS.get_cmdline_user_args().has("--merge-smoke") or get_tree().has_meta("resume_map"):
		_start()
	elif return_focus >= 0:
		_show_home()
		home.get_child(return_focus).grab_focus()
	else:
		_intro()

func _exit_tree() -> void:
	get_tree().quit_on_go_back = previous_back

func _page() -> VBoxContainer:
	var page := VBoxContainer.new()
	page.hide()
	page.add_theme_constant_override("separation", 3)
	navigator.add_child(page)
	return page

func _label(page: VBoxContainer, title: String, px: int) -> void:
	var label := Label.new()
	label.text = title
	label.add_theme_font_override("font", face if px >= 30 else Style.font())
	label.add_theme_color_override("font_color", INK)
	label.add_theme_font_size_override("font_size", px)
	page.add_child(label)

func _button(page: VBoxContainer, title: String, action := Callable()) -> Button:
	var b := Button.new()
	b.text = title
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(410, 62)
	b.add_theme_font_override("font", face)
	b.add_theme_font_size_override("font_size", 38 if page == home else 31)
	for state in ["normal", "hover", "pressed", "focus", "disabled", "hover_pressed"]:
		var style := StyleBoxFlat.new()
		style.content_margin_left = 25
		style.content_margin_right = 22
		style.skew = Vector2(0.32, 0)
		style.bg_color = ORANGE if state in ["focus", "pressed", "hover_pressed"] else Color.TRANSPARENT
		b.add_theme_stylebox_override(state, style)
	for suffix in ["", "_focus", "_hover", "_pressed", "_hover_pressed", "_disabled"]:
		b.add_theme_color_override("font" + suffix + "_color", Color("#736960") if suffix == "_disabled" else INK)
	page.add_child(b)
	if action.is_valid():
		Motion.new().attach(b)
		b.pressed.connect(action)
		b.mouse_entered.connect(func():
			if controls.last_device == controls.KEYBOARD_MOUSE:
				b.grab_focus())
		controls.register_touch_button(b)
	else:
		b.disabled = true
		b.focus_mode = FOCUS_NONE
		b.mouse_filter = MOUSE_FILTER_IGNORE
	return b

func _layout() -> void:
	var inset := 0.0
	if OS.has_feature("mobile"):
		var safe := DisplayServer.get_display_safe_area()
		inset = safe.position.x * size.x / maxf(1, DisplayServer.window_get_size().x)
	var x := maxf(44, inset + 18)
	for page in navigator.get_children():
		page.position = Vector2(x, size.y * 0.305)
		page.size = Vector2(420, 0)
	hint.position = Vector2(x + 22, size.y - 54)
	print_material.set_shader_parameter("canvas", size)
	print_material.set_shader_parameter("margin", x + 420)
	var width := clampf(size.x - size.y * 0.93 - x, 480, 578)
	wordmark.size = Vector2(width, width * LOGO.size.y / LOGO.size.x)
	wordmark.position = Vector2(x - 15, size.y * 0.072)

func _intro() -> void:
	hint.hide()
	wordmark.pivot_offset = wordmark.size / 2
	wordmark.position = (size - wordmark.size) / 2
	wordmark.scale = Vector2(1.35, 1.35)
	wordmark.modulate.a = 0
	intro = create_tween()
	intro.tween_property(wordmark, "modulate:a", 1.0, 0.18)
	intro.parallel().tween_property(wordmark, "scale", Vector2.ONE, 0.48).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	intro.tween_interval(0.48)
	intro.tween_property(wordmark, "position", Vector2(home.position.x - 15, size.y * 0.072), 0.32).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	intro.tween_callback(_show_home)

func _input(event: InputEvent) -> void:
	if loading:
		get_viewport().set_input_as_handled()
	elif navigator.depth() == 0 and event.is_pressed() and not event.is_echo() and (event is InputEventKey or event is InputEventJoypadButton or event is InputEventScreenTouch or event is InputEventMouseButton):
		get_viewport().set_input_as_handled()
		_show_home()

func _show_home() -> void:
	if intro and intro.is_valid():
		intro.kill()
	wordmark.scale = Vector2.ONE
	wordmark.modulate.a = 1
	_layout()
	hint.show()
	navigator.push_screen(home)
	create_tween().tween_method(_reveal, 0.0, 1.0, 0.32)

func _reveal(amount: float) -> void:
	print_material.set_shader_parameter("reveal", amount)

func _screen_changed(screen: Control) -> void:
	controls.clear_touch()
	if not screen or not is_inside_tree():
		return
	_hint(controls.last_device)
	Motion.cascade(screen)

func _hint(device: StringName) -> void:
	hint.text = {&"touch":"", &"gamepad":"A   Выбрать     B   Назад", &"keyboard_mouse":"Enter   Выбрать     Esc   Назад"}[device]

func _back() -> void:
	if loading:
		return
	if navigator.depth() == 0:
		_show_home()
	elif not navigator.request_back():
		navigator.push_screen(confirm_exit)

func _start(settings_only := false) -> void:
	if loading:
		return
	loading = true
	controls.set_process_input(false)
	controls.clear_touch()
	navigator.hide()
	hint.hide()
	_reveal(1.0)
	var screen := preload("LoadingScreen.gd").new()
	screen.settings_only = settings_only
	add_child(screen)
	var scene: PackedScene
	if ResourceLoader.load_threaded_request(WORLD, "PackedScene") == OK:
		var progress := []
		while is_inside_tree():
			var status := ResourceLoader.load_threaded_get_status(WORLD, progress)
			if status == ResourceLoader.THREAD_LOAD_LOADED:
				screen.progress = 1.0
				scene = ResourceLoader.load_threaded_get(WORLD) as PackedScene
				break
			if status != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				break
			if not progress.is_empty():
				screen.progress = maxf(screen.progress, progress[0])
			await get_tree().process_frame
	if scene:
		# Present a completed rail before synchronous scene instantiation.
		while screen.elapsed < 0.16:
			await get_tree().process_frame
		await get_tree().process_frame
	var world := scene.instantiate() as WorldScript if scene else null
	if world:
		world.preview_settings = settings_only
	if not world or get_tree().change_scene_to_node(world) != OK:
		if world:
			world.free()
		screen.queue_free()
		loading = false
		hint.show()
		if navigator.depth() == 0:
			_show_home()
		navigator.show()
		controls.set_process_input(true)
		home.get_child(1 if settings_only else 0).grab_focus()
		hint.text = "Ошибка загрузки города"
